// Package skills shows the skills each agent uses in a folder and changes
// them the ways the agent documents (ADRs 0051, 0052). The agents' own
// files are the source of truth; Nushi keeps no copy. Each agent has a
// Reader (internal/claudeskills, codexskills, piskills); the skills in a
// repository's .agents/skills, which several agents read, are "shared":
// listed once, with the agents that load them, each agent's switch its
// own.
package skills

import (
	"cmp"
	"context"
	"errors"
	"fmt"
	"os"
	"path/filepath"
	"slices"

	"github.com/afrase/nushi/internal/logs"
	"github.com/afrase/nushi/internal/model"
	"github.com/afrase/nushi/internal/realpath"
)

// Reader is one agent's skills.
type Reader interface {
	// List is the agent's skills in folder, the shared ones it loads
	// among them (Source "shared"; or would load once the folder is
	// trusted: State "untrusted"), each with its state for the agent.
	List(ctx context.Context, folder string) (model.Skills, error)
	// SetSkillOn turns one of its skills on or off, found by its source
	// and name among those it lists for folder.
	SetSkillOn(ctx context.Context, folder, source, name string, on bool) error
	// Own are the places its own skills' folders are in for folder, the
	// project's and yours: Trash takes one of its skills (and a link of
	// its to a shared one) only from right in one of them.
	Own(folder string) (project, yours []string)
}

// Refuser is an agent with reasons of its own a skill in one of its
// places stays out of the Trash (opencode's skills in a group or in one
// file), said before the place's check.
type Refuser interface {
	Refuse(folder, path string) error
}

// SharedReader is an agent that loads shared skills it doesn't list as
// shared (Claude, through links of its own until it reads .agents/skills).
// Shared is those skills in folder, each with its state for the agent and
// the link as its one Agents entry's Via. For any other agent the shared
// skills are those its List gives.
type SharedReader interface {
	Shared(ctx context.Context, folder string) []model.Skill
}

// Plugins is an agent's plugins (Claude's).
type Plugins interface {
	SetPluginOn(ctx context.Context, folder, id string, on bool) error
	Uninstall(ctx context.Context, folder, id string) error
	// PluginScope is where SetPluginOn changes a plugin for folder:
	// "user" (everywhere) or "local" (this project).
	PluginScope(folder string, p model.Plugin) string
}

// BuiltIn is an agent whose built-in skills go on and off together
// (Claude's).
type BuiltIn interface {
	SetBuiltInOn(ctx context.Context, folder string, on bool) error
}

// Linker is an agent that can be given a shared skill it doesn't read by
// a link of its own (Claude, until it reads .agents/skills).
type Linker interface {
	// CanLink says why Link wouldn't make the link, and makes nothing.
	CanLink(ctx context.Context, folder, path string) error
	// Link makes the link to the shared skill at path: only where CanLink
	// passes.
	Link(ctx context.Context, folder, path string) error
}

// Service is the skills of every agent Nushi runs.
type Service struct {
	readers map[string]Reader
	order   []string // the agents' names, as the app lists them
	// trash moves a skill's folder to the Trash, only right in one of the
	// project's roots or yours (skillfile.Trash); canTrash says why it
	// wouldn't, and moves nothing (skillfile.CanTrash).
	trash    func(ctx context.Context, project, yours []string, path string) error
	canTrash func(project, yours []string, path string) error
}

// New takes each agent's reader, in the order the agents are listed, what
// says why a skill's folder wouldn't go to the Trash
// (skillfile.CanTrash) and what moves it there (skillfile.Trash).
func New(order []string, readers map[string]Reader, canTrash func(project, yours []string, path string) error,
	trash func(ctx context.Context, project, yours []string, path string) error) *Service {
	return &Service{readers: readers, order: order, canTrash: canTrash, trash: trash}
}

func absolute(folder string) error {
	if !filepath.IsAbs(folder) || filepath.Clean(folder) != folder {
		return fmt.Errorf("%q is not an absolute folder", folder)
	}
	return nil
}

// named is the agent a request names: "" is the first agent listed (an
// app before API 67 sent none, meaning Claude, which is first in the
// table), and stays "" when none is, which no reader has.
func (s *Service) named(agent string) string {
	if agent == "" && len(s.order) > 0 {
		return s.order[0]
	}
	return agent
}

// reader is agent's reader.
func (s *Service) reader(agent string) (Reader, error) {
	if r, ok := s.readers[s.named(agent)]; ok {
		return r, nil
	}
	return nil, fmt.Errorf("Nushi doesn't know %q's skills", agent)
}

// List returns agent's skills and plugins in folder. Its shared skills,
// and those other agents load from the shared folders, come with every
// agent that loads each; a skill of the agent's that is a link to a shared
// one shows as that one. Each skill says whether Trash, and for a shared
// one Link, would refuse it, by the checks they refuse by.
func (s *Service) List(ctx context.Context, agent, folder string) (model.Skills, error) {
	if err := absolute(folder); err != nil {
		return model.Skills{}, err
	}
	agent = s.named(agent)
	r, err := s.reader(agent)
	if err != nil {
		return model.Skills{NoSkills: "Nushi doesn't know where this agent keeps skills."}, nil //nolint:nilerr // said in the list
	}
	out, err := r.List(ctx, folder)
	if err != nil {
		return out, err
	}
	_, out.HasBuiltIn = r.(BuiltIn)
	_, out.HasPlugins = r.(Plugins)
	shared := s.shared(ctx, folder, map[string]model.Skills{agent: out})
	vias := map[string]bool{}
	for _, sk := range shared {
		for _, a := range sk.Agents {
			vias[a.Via] = a.Via != ""
		}
	}
	out.Skills = slices.DeleteFunc(out.Skills, func(sk model.Skill) bool { return sk.Source == "shared" || vias[sk.Path] })
	for i := range out.Skills {
		err := s.canTrashOwn(r, folder, out.Skills[i].Path)
		out.Skills[i].NoTrash, out.Skills[i].TrashWhy = err != nil, said(err)
	}
	_, links := r.(Linker)
	for _, sk := range shared {
		err := s.canTrashShared(folder, sk)
		sk.NoTrash, sk.TrashWhy = err != nil, said(err)
		_, err = s.linker(ctx, r, agent, folder, sk.Path, shared)
		sk.NoLink = err != nil
		if links {
			sk.LinkWhy = said(err)
		}
		out.Skills = append(out.Skills, sk)
	}
	return out, nil
}

// said is why a check refused, as the app shows it: your home folder
// written as ~. "" when it passed.
func said(err error) string {
	if err == nil {
		return ""
	}
	home, _ := os.UserHomeDir()
	return logs.Tilde(err.Error(), home)
}

// shared is every shared skill some agent loads in folder, by path (its
// root's links resolved: agents spell the folder differently), with the
// agents that load it, in the agents' order. lists are agents' lists
// already read.
func (s *Service) shared(ctx context.Context, folder string, lists map[string]model.Skills) []model.Skill {
	var out []model.Skill
	for _, name := range s.order {
		for _, sk := range s.sharedOf(ctx, name, folder, lists) {
			sk.Path = filepath.Join(realpath.Of(filepath.Dir(sk.Path)), filepath.Base(sk.Path))
			i := slices.IndexFunc(out, func(o model.Skill) bool { return o.Path == sk.Path })
			if i < 0 {
				i = len(out)
				base := sk
				base.Source, base.State, base.SetIn, base.Agents = "shared", "on", "", nil
				out = append(out, base)
			}
			a := model.SkillAgent{Agent: name, State: sk.State, SetIn: sk.SetIn}
			if len(sk.Agents) == 1 {
				a.Via = sk.Agents[0].Via
			}
			out[i].Agents = append(out[i].Agents, a)
		}
	}
	// The project's first, nearest first, then yours; by name in a folder.
	slices.SortStableFunc(out, func(a, b model.Skill) int {
		if a.Everywhere != b.Everywhere {
			return map[bool]int{true: 1, false: -1}[a.Everywhere]
		}
		return cmp.Or(cmp.Compare(len(filepath.Dir(b.Path)), len(filepath.Dir(a.Path))), cmp.Compare(a.Name, b.Name))
	})
	return out
}

// sharedOf is the shared skills agent name loads in folder: its
// SharedReader's, else the shared ones its list has (from lists when read
// already; what a list that fails gives still counts).
func (s *Service) sharedOf(ctx context.Context, name, folder string, lists map[string]model.Skills) []model.Skill {
	r := s.readers[name]
	if sr, ok := r.(SharedReader); ok {
		return sr.Shared(ctx, folder)
	}
	l, ok := lists[name]
	if !ok {
		l, _ = r.List(ctx, folder)
	}
	var out []model.Skill
	for _, sk := range l.Skills {
		if sk.Source == "shared" {
			out = append(out, sk)
		}
	}
	return out
}

// The changes run to the end once begun, even if the app goes: a CLI
// killed while it writes an agent's settings could leave them half
// written.

// SetSkillOn turns one of agent's skills on or off: source "user",
// "project" or "shared" (by name), or "builtin" (name empty) for its
// built-in skills together.
func (s *Service) SetSkillOn(ctx context.Context, agent, folder, source, name string, on bool) error {
	ctx = context.WithoutCancel(ctx)
	if err := absolute(folder); err != nil {
		return err
	}
	r, err := s.reader(agent)
	if err != nil {
		return err
	}
	switch source {
	case "builtin":
		if b, ok := r.(BuiltIn); ok {
			return b.SetBuiltInOn(ctx, folder, on)
		}
	case "user", "project", "shared", "system":
		return r.SetSkillOn(ctx, folder, source, name, on)
	case "plugin":
		return errors.New("a plugin's skills go on and off with their plugin")
	}
	return fmt.Errorf("no skills come from %q", source)
}

// plugins is agent's plugins, if it has any.
func (s *Service) plugins(agent string) (Plugins, error) {
	r, err := s.reader(agent)
	if err != nil {
		return nil, err
	}
	if p, ok := r.(Plugins); ok {
		return p, nil
	}
	return nil, fmt.Errorf("Nushi doesn't manage %s's plugins", agent)
}

// PluginScope is where a plugin's switch acts for folder.
func (s *Service) PluginScope(agent, folder string, p model.Plugin) string {
	if ps, err := s.plugins(agent); err == nil {
		return ps.PluginScope(folder, p)
	}
	return ""
}

func (s *Service) SetPluginOn(ctx context.Context, agent, folder, id string, on bool) error {
	if err := absolute(folder); err != nil {
		return err
	}
	p, err := s.plugins(agent)
	if err != nil {
		return err
	}
	return p.SetPluginOn(context.WithoutCancel(ctx), folder, id, on)
}

func (s *Service) Uninstall(ctx context.Context, agent, folder, id string) error {
	if err := absolute(folder); err != nil {
		return err
	}
	p, err := s.plugins(agent)
	if err != nil {
		return err
	}
	return p.Uninstall(context.WithoutCancel(ctx), folder, id)
}

// place is the folder holding a shared skill, which is the place it goes
// to the Trash from: the project's, or yours when the skill is everywhere.
func place(sk model.Skill) (project, yours []string) {
	if sk.Everywhere {
		return nil, []string{filepath.Dir(sk.Path)}
	}
	return []string{filepath.Dir(sk.Path)}, nil
}

// canTrashOwn says why Trash wouldn't move path, a skill (or a link to a
// shared one) of the agent whose reader is r, and moves nothing.
func (s *Service) canTrashOwn(r Reader, folder, path string) error {
	if rf, ok := r.(Refuser); ok {
		if err := rf.Refuse(folder, path); err != nil {
			return err
		}
	}
	project, yours := r.Own(folder)
	return s.canTrash(project, yours, path)
}

// trashOwn moves path, a skill (or a link to a shared one) of the agent
// whose reader is r, to the Trash: only one canTrashOwn passes.
func (s *Service) trashOwn(ctx context.Context, r Reader, folder, path string) error {
	if err := s.canTrashOwn(r, folder, path); err != nil {
		return err
	}
	project, yours := r.Own(folder)
	return s.trash(ctx, project, yours, path)
}

// canTrashShared says why Trash wouldn't move the shared skill sk, or a
// link to it an agent lists, and moves nothing.
func (s *Service) canTrashShared(folder string, sk model.Skill) error {
	for _, a := range sk.Agents {
		if a.Via != "" {
			if err := s.canTrashOwn(s.readers[a.Agent], folder, a.Via); err != nil {
				return err
			}
		}
	}
	project, yours := place(sk)
	return s.canTrash(project, yours, sk.Path)
}

// Trash moves a skill's folder to the Trash: one of agent's own, or a
// shared one some agent lists (with every link to it an agent lists,
// which would point at nothing after). Nothing goes unless all of it
// can.
func (s *Service) Trash(ctx context.Context, agent, folder, path string) error {
	ctx = context.WithoutCancel(ctx)
	if err := absolute(folder); err != nil {
		return err
	}
	shared := s.shared(ctx, folder, nil)
	i := slices.IndexFunc(shared, func(sk model.Skill) bool { return sk.Path == path })
	if i < 0 {
		r, err := s.reader(agent)
		if err != nil {
			return err
		}
		return s.trashOwn(ctx, r, folder, path)
	}
	if err := s.canTrashShared(folder, shared[i]); err != nil {
		return err
	}
	for _, a := range shared[i].Agents {
		if a.Via != "" {
			if err := s.trashOwn(ctx, s.readers[a.Agent], folder, a.Via); err != nil {
				return err
			}
		}
	}
	project, yours := place(shared[i])
	return s.trash(ctx, project, yours, path)
}

// linker is what links the shared skill at path for agent, whose reader
// is r, or why Link wouldn't: an agent Nushi links for, a shared skill
// some agent lists here (shared), and a link the agent can make.
func (s *Service) linker(ctx context.Context, r Reader, agent, folder, path string, shared []model.Skill) (Linker, error) {
	l, ok := r.(Linker)
	if !ok {
		return nil, fmt.Errorf("Nushi doesn't link skills for %s", agent)
	}
	if !slices.ContainsFunc(shared, func(sk model.Skill) bool { return sk.Path == path }) {
		return nil, fmt.Errorf("%s isn't a shared skill here", path)
	}
	return l, l.CanLink(ctx, folder, path)
}

// Link gives agent a shared skill it doesn't load by a link of its own
// (Claude's .claude/skills/<name>): only a shared skill some agent lists
// here.
func (s *Service) Link(ctx context.Context, agent, folder, path string) error {
	if err := absolute(folder); err != nil {
		return err
	}
	r, err := s.reader(agent)
	if err != nil {
		return err
	}
	l, err := s.linker(ctx, r, agent, folder, path, s.shared(ctx, folder, nil))
	if err != nil {
		return err
	}
	return l.Link(ctx, folder, path)
}
