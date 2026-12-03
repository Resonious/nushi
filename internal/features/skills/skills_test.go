package skills

import (
	"context"
	"fmt"
	"reflect"
	"slices"
	"strings"
	"testing"

	"github.com/afrase/nushi/internal/model"
	"github.com/afrase/nushi/internal/testcheck"
)

type fakeReader struct {
	list   model.Skills
	listed int // List's calls
	calls  *[]string
	name   string
	// refused are the paths Refuse, and a linker's CanLink, refuse.
	refused []string
}

var _ Refuser = (*fakeReader)(nil)

func (f *fakeReader) List(context.Context, string) (model.Skills, error) {
	f.listed++
	return model.Skills{Skills: slices.Clone(f.list.Skills)}, nil
}
func (f *fakeReader) SetSkillOn(_ context.Context, _, source, name string, on bool) error {
	*f.calls = append(*f.calls, fmt.Sprintf("%s skill %s %s %v", f.name, source, name, on))
	return nil
}
func (f *fakeReader) Own(string) (project, yours []string) {
	return []string{"/r/." + f.name + "/skills"}, nil
}
func (f *fakeReader) Refuse(_, path string) error {
	if slices.Contains(f.refused, path) {
		return fmt.Errorf("%s refuses %s", f.name, path)
	}
	return nil
}

type fakeClaude struct {
	fakeReader
	shared []model.Skill
}

func (f *fakeClaude) Shared(context.Context, string) []model.Skill { return f.shared }
func (f *fakeClaude) SetBuiltInOn(_ context.Context, _ string, on bool) error {
	*f.calls = append(*f.calls, fmt.Sprintf("builtin %v", on))
	return nil
}
func (f *fakeClaude) CanLink(_ context.Context, folder, path string) error {
	return f.Refuse(folder, path)
}
func (f *fakeClaude) Link(ctx context.Context, folder, path string) error {
	if err := f.CanLink(ctx, folder, path); err != nil {
		return err
	}
	*f.calls = append(*f.calls, "link "+path)
	return nil
}

// Two agents: Codex reads /r/.agents/skills/a and /r/.agents/skills/b;
// Claude has b through its link /r/.claude/skills/b. A shared skill that
// is a file is no folder for the Trash.
func fakes() (*Service, *[]string) {
	svc, _, calls := fakesWithCodex()
	return svc, calls
}

func fakesWithCodex() (*Service, *fakeReader, *[]string) {
	calls := &[]string{}
	codex := &fakeReader{name: "codex", calls: calls,
		list: model.Skills{Skills: []model.Skill{{Name: "mine", Source: "user"},
			{Name: "a", Source: "shared", Path: "/r/.agents/skills/a", State: "off"},
			{Name: "b", Source: "shared", Path: "/r/.agents/skills/b", State: "on"}}}}
	claude := &fakeClaude{name: "claude", calls: calls,
		list: model.Skills{Skills: []model.Skill{{Name: "b", Source: "project", Path: "/r/.claude/skills/b", Linked: "../../.agents/skills/b"},
			{Name: "own", Source: "project", Path: "/r/.claude/skills/own"}}},
		shared: []model.Skill{{Name: "b", Source: "shared", Path: "/r/.agents/skills/b", State: "on", Agents: []model.SkillAgent{{Via: "/r/.claude/skills/b"}}}}}
	trash := func(_ context.Context, project, yours []string, path string) error {
		*calls = append(*calls, fmt.Sprintf("trash %s in %v %v", path, project, yours))
		return nil
	}
	canTrash := func(_, _ []string, path string) error {
		if strings.HasSuffix(path, ".md") {
			return fmt.Errorf("%s isn't a skill's folder", path)
		}
		return nil
	}
	return New([]string{"claude", "codex"}, map[string]Reader{"claude": claude, "codex": codex}, canTrash, trash), codex, calls
}

func show(skills []model.Skill) []string {
	var out []string
	for _, s := range skills {
		var line strings.Builder
		line.WriteString(s.Source + " " + s.Name)
		for _, a := range s.Agents {
			line.WriteString(" " + a.Agent + ":" + a.State)
			if a.Via != "" {
				line.WriteString("@" + a.Via)
			}
		}
		out = append(out, line.String())
	}
	return out
}

// An agent's list has its own skills, then every shared skill with the
// agents that load it; its own link to a shared one shows as that one.
func TestListMergesShared(t *testing.T) {
	svc, codex, _ := fakesWithCodex()
	ctx := context.Background()
	got, err := svc.List(ctx, "claude", "/r")
	if err != nil {
		t.Fatal(err)
	}
	want := []string{"project own", "shared a codex:off", "shared b claude:on@/r/.claude/skills/b codex:on"}
	if !reflect.DeepEqual(show(got.Skills), want) {
		t.Errorf("claude's:\n%q\nwant\n%q", show(got.Skills), want)
	}
	codex.listed = 0
	got, _ = svc.List(ctx, "codex", "/r")
	if want := []string{"user mine", "shared a codex:off", "shared b claude:on@/r/.claude/skills/b codex:on"}; !reflect.DeepEqual(show(got.Skills), want) {
		t.Errorf("codex's: %q", show(got.Skills))
	}
	if codex.listed != 1 {
		t.Errorf("codex's skills read %d times for its list, want once", codex.listed)
	}
	if got, err := svc.List(ctx, "gemini", "/r"); err != nil || got.NoSkills == "" {
		t.Errorf("an agent without a reader: %+v %v", got, err)
	}
	if _, err := svc.List(ctx, "claude", "rel"); err == nil {
		t.Error("a relative folder: not refused")
	}
}

type fakePlugins struct{ fakeReader }

func (*fakePlugins) SetPluginOn(context.Context, string, string, bool) error { return nil }
func (*fakePlugins) Uninstall(context.Context, string, string) error         { return nil }
func (*fakePlugins) PluginScope(string, model.Plugin) string                 { return "user" }

// What an agent has comes from its reader, with nothing installed too.
func TestListSaysWhatTheAgentHas(t *testing.T) {
	svc, calls := fakes()
	svc.readers["omp"] = &fakePlugins{fakeReader{name: "omp", calls: calls}}
	for agent, want := range map[string][2]bool{"claude": {true, false}, "codex": {false, false}, "omp": {false, true}} {
		got, err := svc.List(context.Background(), agent, "/r")
		if err != nil {
			t.Fatal(err)
		}
		if [2]bool{got.HasBuiltIn, got.HasPlugins} != want {
			t.Errorf("%s: built in %v, plugins %v, want %v", agent, got.HasBuiltIn, got.HasPlugins, want)
		}
	}
}

// A switch goes to the agent's reader by source; a plugin's and an
// unknown source are refused; built in only for an agent that has them.
func TestSetSkillOnGoesBySource(t *testing.T) {
	svc, calls := fakes()
	ctx := context.Background()
	for _, c := range [][2]string{{"claude", "user"}, {"", "project"}, {"codex", "shared"}, {"claude", "builtin"}} {
		if err := svc.SetSkillOn(ctx, c[0], "/f", c[1], "x", false); err != nil {
			t.Fatal(err)
		}
	}
	for _, c := range [][2]string{{"claude", "plugin"}, {"claude", "other"}, {"codex", "builtin"}} {
		if err := svc.SetSkillOn(ctx, c[0], "/f", c[1], "x", false); err == nil {
			t.Errorf("%v: not refused", c)
		}
	}
	if err := svc.SetSkillOn(ctx, "claude", "f/../g", "user", "x", false); err == nil {
		t.Error("a relative folder: not refused")
	}
	if want := []string{"claude skill user x false", "claude skill project x false", "codex skill shared x false", "builtin false"}; !reflect.DeepEqual(*calls, want) {
		t.Errorf("calls = %q", *calls)
	}
}

// An empty agent is the first agent listed, by place, not by name; with
// none listed it is refused, not a panic.
func TestAnEmptyAgentIsTheFirstListed(t *testing.T) {
	svc, calls := fakes()
	svc.order = []string{"codex", "claude"}
	ctx := context.Background()
	if err := svc.SetSkillOn(ctx, "", "/f", "user", "x", false); err != nil {
		t.Fatal(err)
	}
	if want := []string{"codex skill user x false"}; !reflect.DeepEqual(*calls, want) {
		t.Errorf("calls = %q", *calls)
	}
	none := New(nil, svc.readers, svc.canTrash, svc.trash)
	if err := none.SetSkillOn(ctx, "", "/f", "user", "x", false); err == nil {
		t.Error("an empty agent with no agents listed: not refused")
	}
	if got, err := none.List(ctx, "", "/f"); err != nil || got.NoSkills == "" {
		t.Errorf("List with no agents listed = %+v, %v", got, err)
	}
}

// Deleting a shared skill takes the links to it too, then its folder;
// an agent's own goes through its reader. Link only for a listed shared
// skill and an agent that links.
func TestTrashAndLink(t *testing.T) {
	svc, calls := fakes()
	ctx := context.Background()
	if err := svc.Trash(ctx, "codex", "/r", "/r/.agents/skills/b"); err != nil {
		t.Fatal(err)
	}
	if err := svc.Trash(ctx, "claude", "/r", "/r/.claude/skills/own"); err != nil {
		t.Fatal(err)
	}
	if err := svc.Link(ctx, "claude", "/r", "/r/.agents/skills/a"); err != nil {
		t.Fatal(err)
	}
	for _, c := range [][2]string{{"claude", "/r/.agents/skills/zz"}, {"codex", "/r/.agents/skills/a"}} {
		if err := svc.Link(ctx, c[0], "/r", c[1]); err == nil {
			t.Errorf("linked %v", c)
		}
	}
	want := []string{"trash /r/.claude/skills/b in [/r/.claude/skills] []", "trash /r/.agents/skills/b in [/r/.agents/skills] []",
		"trash /r/.claude/skills/own in [/r/.claude/skills] []", "link /r/.agents/skills/a"}
	if !reflect.DeepEqual(*calls, want) {
		t.Errorf("calls:\n%q\nwant\n%q", *calls, want)
	}
}

// A list says what Delete and Link would refuse, by the checks they
// refuse by: an agent's own skill by its reader's, a shared one by its
// place's and by the reader of each link to it, a link by the agent's
// (an agent Nushi doesn't link for has none). What is refused moves
// nothing, a link to it neither.
func TestListSaysWhatTrashAndLinkRefuse(t *testing.T) {
	svc, codex, calls := fakesWithCodex()
	claude, _ := svc.readers["claude"].(*fakeClaude)
	file := "/r/.agents/skills/lone.md"
	codex.list.Skills = append(codex.list.Skills, model.Skill{Name: "lone", Source: "shared", Path: file},
		model.Skill{Name: "c", Source: "shared", Path: "/r/.agents/skills/c"})
	codex.refused = []string{""} // mine is nowhere Codex's Trash takes from
	claude.refused = []string{"/r/.claude/skills/b", "/r/.agents/skills/c"}
	ctx := context.Background()
	can := func(agent string) []string {
		l, err := svc.List(ctx, agent, "/r")
		if err != nil {
			t.Fatal(err)
		}
		var out []string
		for _, s := range l.Skills {
			out = append(out, fmt.Sprintf("%s trash:%v link:%v", s.Name, !s.NoTrash, !s.NoLink))
		}
		return out
	}
	// b's link is refused by Claude's Trash, c's link by its Link.
	shared := []string{"a trash:true", "b trash:false", "c trash:true", "lone trash:false"}
	want := []string{"own trash:true link:true", shared[0] + " link:true", shared[1] + " link:true", shared[2] + " link:false", shared[3] + " link:true"}
	if got := can("claude"); !reflect.DeepEqual(got, want) {
		t.Errorf("claude's:\n%q\nwant\n%q", got, want)
	}
	want = []string{"mine trash:false link:true", shared[0] + " link:false", shared[1] + " link:false", shared[2] + " link:false", shared[3] + " link:false"}
	if got := can("codex"); !reflect.DeepEqual(got, want) {
		t.Errorf("codex's:\n%q\nwant\n%q", got, want)
	}
	for _, p := range []string{"/r/.agents/skills/b", file} {
		if err := svc.Trash(ctx, "codex", "/r", p); err == nil {
			t.Errorf("%s went to the Trash", p)
		}
	}
	if err := svc.Link(ctx, "claude", "/r", "/r/.agents/skills/c"); err == nil {
		t.Error("linked what Claude refuses")
	}
	if len(*calls) != 0 {
		t.Errorf("calls = %q", *calls)
	}
}

// A list says why Delete and Link would refuse, your home folder as ~,
// so the app can show it; an agent Nushi doesn't link for has no Link to
// explain.
func TestListSaysWhyTrashAndLinkRefuse(t *testing.T) {
	t.Setenv("HOME", "/r")
	svc, codex, _ := fakesWithCodex()
	claude, _ := svc.readers["claude"].(*fakeClaude)
	codex.list.Skills = append(codex.list.Skills, model.Skill{Name: "c", Source: "shared", Path: "/r/.agents/skills/c"})
	claude.refused = []string{"/r/.claude/skills/b", "/r/.agents/skills/c"}
	why := func(agent string) map[string]string {
		l, err := svc.List(context.Background(), agent, "/r")
		testcheck.NoErr(t, err)
		out := map[string]string{}
		for _, s := range l.Skills {
			out[s.Name] = fmt.Sprintf("trash %q link %q", s.TrashWhy, s.LinkWhy)
		}
		return out
	}
	want := map[string]string{
		"own": `trash "" link ""`, "a": `trash "" link ""`,
		"b": `trash "claude refuses ~/.claude/skills/b" link ""`,
		"c": `trash "" link "claude refuses ~/.agents/skills/c"`,
	}
	if got := why("claude"); !reflect.DeepEqual(got, want) {
		t.Errorf("claude's:\n%q\nwant\n%q", got, want)
	}
	want["mine"], want["c"] = `trash "" link ""`, `trash "" link ""`
	delete(want, "own")
	if got := why("codex"); !reflect.DeepEqual(got, want) {
		t.Errorf("codex's:\n%q\nwant\n%q", got, want)
	}
}
