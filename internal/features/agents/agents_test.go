package agents

import (
	"context"
	"errors"
	"os"
	"path/filepath"
	"slices"
	"strings"
	"testing"

	"github.com/afrase/nushi/internal/shellenv"
	"github.com/afrase/nushi/internal/testcheck"
)

// fakeCLI writes a program into dir that prints out for --version.
func fakeCLI(t *testing.T, dir, name, out string) string {
	t.Helper()
	p := filepath.Join(dir, name)
	script := "#!/bin/sh\n[ \"$1\" = auth ] && { echo '{\"loggedIn\": true}'; exit 0; }\nprintf '%s' '" + out + "'\n"
	if err := os.WriteFile(p, []byte(script), 0o755); err != nil {
		t.Fatal(err)
	}
	return p
}

// Agents found on a PATH of fakes: installed with a version, missing,
// odd version output, found off PATH, too old.
func TestList(t *testing.T) {
	bin, other := t.TempDir(), t.TempDir()
	fakeCLI(t, bin, "claude", "2.1.310 (Claude Code)\n")
	fakeCLI(t, bin, "codex", "codex-cli 0.163.0-alpha.2\nmore\n")
	fakeCLI(t, bin, "odd", "Odd, no version here\n")
	off := fakeCLI(t, other, "ante", "ante 0.2.9")
	fakeCLI(t, bin, "omp", "18.12.6")
	fakeCLI(t, bin, "pig", "0.5.3+1.4.0.74f46864")
	t.Setenv("PATH", bin) // the fakes alone: a system folder may hold a real node, as on Linux
	signedIn := func(run func(...string) ([]byte, error)) string {
		out, err := run("auth", "status")
		if err != nil || !strings.Contains(string(out), `"loggedIn": true`) {
			return "no"
		}
		return "yes"
	}
	svc := newService([]Agent{
		{Name: "claude", CLI: "claude", SignedIn: signedIn},
		{Name: "codex", CLI: "codex"},
		{Name: "odd", CLI: "odd"},
		{Name: "ante", CLI: "ante", Also: []string{filepath.Join(other, "nope"), off}, Min: "0.2.14"},
		{Name: "omp", CLI: "omp"},
		{Name: "pig", CLI: "pig"},
		{Name: "gone", CLI: "gone"},
	}, &fakeChats{})
	want := []Status{
		{Path: bin + "/claude", Version: "2.1.310", SignedIn: "yes"},
		{Path: bin + "/codex", Version: "0.163.0-alpha.2"},
		{Path: bin + "/odd"},
		{Path: off, Version: "0.2.9", Problem: "Needs 0.2.14 or newer"},
		{Path: bin + "/omp", Version: "18.12.6"},
		{Path: bin + "/pig", Version: "0.5.3"},
		{Problem: "Not installed"},
	}
	for i, got := range svc.List(context.Background()) {
		w := want[i]
		if got.Path != w.Path || got.Version != w.Version || got.Problem != w.Problem || got.SignedIn != w.SignedIn {
			t.Errorf("%s: %+v, want %+v", got.Name, got, w)
		}
	}
}

// newService finds agents with Run, on the test's own PATH (made after
// its t.Setenv).
func newService(agents []Agent, chats Chats) *Service {
	s := New(agents, Run(nil), shellenv.Off(os.Environ()))
	s.UseChats(chats)
	return s
}

type fakeChats struct {
	ready []string // the agents it was told are ready, in order
}

func (f *fakeChats) AgentReady(agent string) { f.ready = append(f.ready, agent) }

// Run gives an agent's CLI and environment, or says it isn't installed;
// an agent installed meanwhile is found ready by the next List, which
// tells the chats, for those that couldn't start it.
func TestRun(t *testing.T) {
	bin := t.TempDir()
	fakeCLI(t, bin, "claude", "2.1.310")
	t.Setenv("PATH", bin) // the fakes alone
	chats := &fakeChats{}
	svc := newService([]Agent{{Name: "claude", Title: "Claude", CLI: "claude"}, {Name: "ante", Title: "Ante", CLI: "ante"}}, chats)
	if r, err := svc.Run("claude"); err != nil || r.CLI != filepath.Join(bin, "claude") || len(r.Env) == 0 {
		t.Errorf("Run: %+v, %v", r, err)
	}
	if _, err := svc.Run("ante"); err == nil || err.Error() != "Ante isn't installed: there's no ante on PATH" {
		t.Errorf("Run without its CLI: %v", err)
	}
	if found := svc.List(context.Background()); !found[0].Ready || found[1].Ready || !slices.Equal(chats.ready, []string{"claude"}) {
		t.Fatalf("found %+v, told %q", found, chats.ready)
	}
	chats.ready = nil
	fakeCLI(t, bin, "ante", "ante 0.2.14")
	svc.List(context.Background())
	if !slices.Equal(chats.ready, []string{"claude", "ante"}) {
		t.Errorf("found ante installed: told %q", chats.ready)
	}
}

// A failed start of a CLI version Nushi wasn't tested with says which it
// was tested with; a tested one, or one that isn't installed, doesn't.
func TestExplain(t *testing.T) {
	bin := t.TempDir()
	fakeCLI(t, bin, "codex", "codex-cli 0.170.0")
	fakeCLI(t, bin, "ante", "ante 0.2.14")
	t.Setenv("PATH", bin) // the fakes alone: a system folder may hold a real node, as on Linux
	svc := newService([]Agent{{Name: "codex", Title: "Codex", CLI: "codex", Tested: []string{"0.160.1", "0.163.0"}}, {Name: "ante", Title: "Ante", CLI: "ante", Tested: []string{"0.2.14"}},
		{Name: "claude", Title: "Claude", CLI: "claude", Tested: []string{"2.1.310"}}}, &fakeChats{})
	failed := errors.New("initialize: it quit")
	for name, want := range map[string]string{
		"codex":  "initialize: it quit (Nushi was tested with Codex 0.160.1 and 0.163.0; this is 0.170.0)",
		"ante":   "initialize: it quit",
		"claude": "initialize: it quit",
	} {
		if got := svc.Explain(name)(failed); got.Error() != want || !errors.Is(got, failed) {
			t.Errorf("%s: %v", name, got)
		}
	}
}

// An agent whose Version reads its own (PiG 0.8.0's --version names only
// the Pi it ports) shows that one, on the list and in Explain's hint. A
// bare run of it has the agents' PATH and what it was given alone, and
// the HOME it was given as its working folder.
func TestOwnVersion(t *testing.T) {
	bin := t.TempDir()
	rec := filepath.Join(bin, "env")
	script := "#!/bin/sh\ncase \"$1\" in\n--version) echo 1.6.0 ;;\nversion) /usr/bin/env > " + rec + "; pwd -P > " + rec + ".cwd; printf 'pig: 0.8.1\\nupstream pi: 1.6.0\\n' ;;\nesac\n"
	testcheck.NoErr(t, os.WriteFile(filepath.Join(bin, "pig"), []byte(script), 0o755))
	t.Setenv("PATH", bin)
	t.Setenv("FIREWORKS_API_KEY", "fw-not-a-key")
	home := t.TempDir()
	own := func(run func([]string, ...string) ([]byte, error)) string {
		out, err := run([]string{"HOME=" + home}, "version")
		if err != nil {
			return ""
		}
		v, _ := strings.CutPrefix(strings.SplitN(string(out), "\n", 2)[0], "pig: ")
		return v
	}
	svc := newService([]Agent{{Name: "pig", Title: "PiG", CLI: "pig", Tested: []string{"0.5.3", "0.8.0"}, Version: own}}, &fakeChats{})
	if got := svc.List(context.Background())[0]; got.Version != "0.8.1" {
		t.Errorf("version = %q", got.Version)
	}
	if got := svc.Explain("pig")(errors.New("it quit")); got.Error() != "it quit (Nushi was tested with PiG 0.5.3 and 0.8.0; this is 0.8.1)" {
		t.Errorf("explain = %v", got)
	}
	b, err := os.ReadFile(rec)
	testcheck.NoErr(t, err)
	for line := range strings.SplitSeq(strings.TrimSpace(string(b)), "\n") {
		switch k, v, _ := strings.Cut(line, "="); k {
		case "PATH":
			if v != bin {
				t.Errorf("PATH = %q", v)
			}
		case "HOME":
			if v != home {
				t.Errorf("HOME = %q", v)
			}
		case "PWD", "SHLVL", "OLDPWD", "_": // the shell's own
		default:
			t.Errorf("the bare run had %s", k)
		}
	}
	cwd, err := os.ReadFile(rec + ".cwd")
	testcheck.NoErr(t, err)
	if want, _ := filepath.EvalSymlinks(home); strings.TrimSpace(string(cwd)) != want {
		t.Errorf("the bare run was in %s, not its HOME %s", cwd, want)
	}
}
