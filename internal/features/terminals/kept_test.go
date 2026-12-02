package terminals

import (
	"encoding/json"
	"errors"
	"maps"
	"os"
	"path/filepath"
	"runtime"
	"slices"
	"strings"
	"sync"
	"testing"

	"github.com/afrase/nushi/internal/model"
	"github.com/afrase/nushi/internal/testcheck"
)

// homes are chats' folders; a chat not in it is gone.
type homes map[string]string

func (h homes) Folder(chatID string) (string, error) {
	if f, ok := h[chatID]; ok {
		return f, nil
	}
	return "", errors.New("no such chat")
}

// printingShell prints out as its first output.
type printingShell struct {
	fakeShell
	out   string
	wrote []byte
}

func (p *printingShell) FollowAt(_ <-chan struct{}, fn func(model.TerminalOutput) bool) bool {
	fn(model.TerminalOutput{At: 0, Data: []byte(p.out), Cleared: -1})
	return true
}

func (p *printingShell) Write(b []byte) error {
	p.wrote = append(p.wrote, b...)
	return nil
}

// pidShell is a shell that says it is this process, whose folder the
// test's is.
type pidShell struct{ fakeShell }

func (*pidShell) Pid() int { return os.Getpid() }

// daemon is one run of a daemon on the data folder data: its terminals,
// kept there, and the folders its shells started in, in order.
type daemon struct {
	s       *Service
	started []string
	shells  []*printingShell
	mu      sync.Mutex
}

func run(data string, chats homes) *daemon {
	d := &daemon{}
	d.s = New(func(folder, command string, _, _ int, _ func()) (Shell, error) {
		if command != "" {
			return nil, errors.New("a restored tab ran a command")
		}
		d.mu.Lock()
		defer d.mu.Unlock()
		sh := &printingShell{out: "$ "}
		d.started = append(d.started, folder)
		d.shells = append(d.shells, sh)
		return sh, nil
	}, "zsh", chats, func(model.Event) {})
	d.s.Keep(filepath.Join(data, "terminals.json"))
	return d
}

func (d *daemon) open(t *testing.T, chat, folder string) string {
	t.Helper()
	m, err := d.s.Open(chat, folder, "", 80, 24)
	testcheck.NoErr(t, err)
	return m.ID
}

func (d *daemon) startedIn() []string {
	d.mu.Lock()
	defer d.mu.Unlock()
	return slices.Clone(d.started)
}

func mkdir(t *testing.T, parts ...string) string {
	t.Helper()
	dir := filepath.Join(parts...)
	testcheck.NoErr(t, os.MkdirAll(dir, 0o700))
	return dir
}

// A daemon built anew on the same data folder lists each chat's tabs as
// they were, ids, names, order and folders, and starts no shell until one
// is attached to: then a new shell in the tab's folder, its output led by
// the note.
func TestTabsComeBackAfterARestart(t *testing.T) {
	data, home := t.TempDir(), t.TempDir()
	sub := mkdir(t, home, "web")
	chats := homes{"c1": home, "c2": home}
	first := run(data, chats)
	a, b := first.open(t, "c1", ""), first.open(t, "c1", sub)
	other := first.open(t, "c2", "")
	testcheck.NoErr(t, first.s.Rename(b, "dev server"))
	first.s.Arrange("c1", []string{b, a})
	first.s.CloseAll()

	second := run(data, chats)
	list := second.s.ListNow("c1")
	if got := ids(list); !slices.Equal(got, []string{b, a}) {
		t.Fatalf("listed %v, want %v", got, []string{b, a})
	}
	if list[0].Name != "dev server" || list[0].Folder != sub || list[1].Name != "" || list[1].Folder != home {
		t.Errorf("listed %+v", list)
	}
	if got := ids(second.s.List("c2")); !slices.Equal(got, []string{other}) {
		t.Errorf("the other chat's %v", got)
	}
	if s := second.startedIn(); len(s) != 0 || second.s.Busy() {
		t.Fatalf("started %v before any was used", s)
	}

	var out []byte
	exited, _, err := second.s.Attach(b, nil, func(o model.TerminalOutput) bool {
		out = append(out, o.Data...)
		return true
	})
	testcheck.NoErr(t, err)
	if exited || string(out) != restoredNote+"$ " || !strings.Contains(restoredNote, "Restored after Nushi restarted.") {
		t.Errorf("attached: exited %v, %q", exited, out)
	}
	testcheck.NoErr(t, second.s.Write(a, []byte("ls\r")))
	if s := second.startedIn(); !slices.Equal(s, []string{sub, home}) {
		t.Errorf("started in %v, want the tabs' folders", s)
	}
	if string(second.shells[1].wrote) != "ls\r" {
		t.Errorf("typed %q", second.shells[1].wrote)
	}
}

// A restored tab's places count the note: a clear at the note's end is
// the new shell's start, and the next attach clears after the note.
func TestARestoredTabsPlacesCountTheNote(t *testing.T) {
	a := &asleep{start: func(string, string, int, int, func()) (Shell, error) { return &placedShell{}, nil }, sh: unstarted{}}
	a.Clear(noteLen + 3) // before it starts: nothing to mark
	var got []model.TerminalOutput
	a.FollowAt(nil, func(o model.TerminalOutput) bool {
		got = append(got, o)
		return true
	})
	a.Clear(noteLen + 3)
	if sh := a.now().(*placedShell); !slices.Equal(sh.clears, []int64{3}) {
		t.Errorf("cleared the shell at %v, want [3]", sh.clears)
	}
	if len(got) != 2 || got[0].At != 0 || string(got[0].Data) != restoredNote+"ab" || got[0].Cleared != noteLen+1 ||
		got[1].At != noteLen+2 || got[1].Cleared != -1 {
		t.Errorf("pieces %+v", got)
	}
}

// placedShell has printed "ab", cleared after "a", then prints "c".
type placedShell struct{ fakeShell }

func (*placedShell) FollowAt(_ <-chan struct{}, fn func(model.TerminalOutput) bool) bool {
	fn(model.TerminalOutput{At: 0, Data: []byte("ab"), Cleared: 1})
	fn(model.TerminalOutput{At: 2, Data: []byte("c"), Cleared: -1})
	return true
}

// A tab closed, or a chat deleted or archived, is forgotten: none comes
// back. So is a chat gone while the daemon was stopped, or whose folder
// went; a tab whose own folder went comes back in its chat's.
func TestClosedTabsAndGoneChatsAreForgotten(t *testing.T) {
	data, home := t.TempDir(), t.TempDir()
	sub := mkdir(t, home, "gone")
	elsewhere := t.TempDir()
	chats := homes{"c1": home, "c2": home, "c3": home, "c4": elsewhere}
	first := run(data, chats)
	closed, kept := first.open(t, "c1", ""), first.open(t, "c1", sub)
	first.open(t, "c2", "")
	first.open(t, "c3", "")
	first.open(t, "c4", "")
	testcheck.NoErr(t, first.s.Close(closed))
	first.s.Follow(model.Event{ChatID: "c2", Removed: true})
	first.s.CloseAll()
	testcheck.NoErr(t, os.Remove(sub))
	testcheck.NoErr(t, os.Remove(elsewhere))
	delete(chats, "c3")

	second := run(data, chats)
	list := second.s.List("c1")
	if len(list) != 1 || list[0].ID != kept || list[0].Folder != home {
		t.Errorf("c1 listed %+v, want only %s, in the chat's folder", list, kept)
	}
	for _, c := range []string{"c2", "c3", "c4"} {
		if l := second.s.List(c); len(l) != 0 {
			t.Errorf("%s listed %+v", c, l)
		}
	}
	if got := readKept(t, data); len(got) != 1 || got[0]["id"] != kept {
		t.Errorf("kept %v", got)
	}
}

// The file holds each tab's chat, id, name and folder and nothing else,
// never what was typed or printed, 0600.
func TestTheFileHoldsOnlyTabs(t *testing.T) {
	data, home := t.TempDir(), t.TempDir()
	d := run(data, homes{"c1": home})
	named, plain := d.open(t, "c1", ""), d.open(t, "c1", "")
	testcheck.NoErr(t, d.s.Rename(named, "logs"))
	testcheck.NoErr(t, d.s.Write(named, []byte("echo s3cr3t-typed\r")))
	_, _, err := d.s.Attach(plain, nil, func(model.TerminalOutput) bool { return true })
	testcheck.NoErr(t, err)
	d.s.CloseAll()

	b, err := os.ReadFile(filepath.Join(data, "terminals.json"))
	testcheck.NoErr(t, err)
	if strings.Contains(string(b), "s3cr3t") || strings.Contains(string(b), "$ ") || strings.Contains(string(b), "zsh") {
		t.Errorf("the file holds more than tabs: %s", b)
	}
	got := readKept(t, data)
	want := [][]string{{"chat", "folder", "id", "name"}, {"chat", "folder", "id"}}
	for i, tb := range got {
		keys := slices.Sorted(maps.Keys(tb))
		if i >= len(want) || !slices.Equal(keys, want[i]) {
			t.Errorf("tab %d's keys %v", i, keys)
		}
	}
	if len(got) != 2 || got[0]["name"] != "logs" || got[1]["id"] != plain {
		t.Errorf("kept %v", got)
	}
	if runtime.GOOS != "windows" {
		fi, err := os.Stat(filepath.Join(data, "terminals.json"))
		testcheck.NoErr(t, err)
		if fi.Mode().Perm() != 0o600 {
			t.Errorf("mode %v", fi.Mode().Perm())
		}
	}
}

// A chat's tabs past 20, a name's bytes past 256 and the tabs past 200,
// those of the chats changed least lately, are neither listed nor kept.
func TestKeptTabsAreBounded(t *testing.T) {
	data, home := t.TempDir(), t.TempDir()
	chats := homes{}
	var tabs []tab
	for i := range 12 {
		chat := "chat-" + string(rune('a'+i))
		chats[chat] = home
		for j := range 21 {
			tabs = append(tabs, tab{Chat: chat, ID: chat + "-" + string(rune('a'+j)), Folder: home})
		}
	}
	tabs[0].Name = strings.Repeat("é", 200)
	testcheck.Write(t, filepath.Join(data, "terminals.json"), testcheck.JSON(t, tabs))

	d := run(data, chats)
	if l := d.s.List("chat-a"); len(l) != 20 || l[0].Name != strings.Repeat("é", 128) {
		t.Errorf("chat-a listed %d, its first named %q", len(l), l[0].Name)
	}
	testcheck.NoErr(t, d.s.Rename("chat-a-a", "renamed")) // chat-a is the latest changed now
	perChat := map[any]int{}
	got := readKept(t, data)
	for _, tb := range got {
		perChat[tb["chat"]]++
	}
	if len(got) != 200 || perChat["chat-a"] != 20 || perChat["chat-b"] != 0 || perChat["chat-c"] != 0 || perChat["chat-d"] != 20 {
		t.Errorf("kept %d, per chat %v", len(got), perChat)
	}
}

func readKept(t *testing.T, data string) []map[string]any {
	t.Helper()
	b, err := os.ReadFile(filepath.Join(data, "terminals.json"))
	testcheck.NoErr(t, err)
	var out []map[string]any
	testcheck.NoErr(t, json.Unmarshal(b, &out))
	return out
}

// The daemon's stop keeps each tab's folder as its shell has it then,
// where that can be read without cgo (Linux), else the one it opened in;
// the shells ending after it forget none.
func TestStoppingKeepsTheShellsFolder(t *testing.T) {
	data, home := t.TempDir(), t.TempDir()
	s := New(func(string, string, int, int, func()) (Shell, error) { return &pidShell{}, nil },
		"zsh", homes{"c1": home}, func(model.Event) {})
	s.Keep(filepath.Join(data, "terminals.json"))
	_, err := s.Open("c1", "", "", 80, 24)
	testcheck.NoErr(t, err)
	s.CloseAll()
	s.changed("c1") // a shell's end, after the stop
	want := home
	if runtime.GOOS == "linux" {
		want, err = os.Getwd()
		testcheck.NoErr(t, err)
	}
	if got := readKept(t, data); len(got) != 1 || got[0]["folder"] != want {
		t.Errorf("kept %v, want its folder %s", got, want)
	}
}
