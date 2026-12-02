package terminals

import (
	"encoding/json"
	"errors"
	"io/fs"
	"log/slog"
	"slices"
	"sync"
	"unicode/utf8"

	"github.com/afrase/nushi/internal/atomicfile"
	"github.com/afrase/nushi/internal/model"
	"github.com/afrase/nushi/internal/regularfile"
)

// A daemon restart (an update's, ADR 0056) ends the terminals' shells;
// their tabs come back (ADR 0027's amendment of 2026-12-02). The daemon
// keeps on disk only each tab's chat, id, name and folder, in order:
// never its output, a command line, an environment or a history. After a
// restart each remembered tab is listed as before, with its id, so the
// app's chosen tab still names it, and starts a new shell in its folder
// only when a client first attaches or types to it, that shell's output
// led by a dim line saying so (restoredNote).

// tab is a terminal as kept on disk.
type tab struct {
	Chat   string `json:"chat"`
	ID     string `json:"id"`
	Name   string `json:"name,omitempty"` // only the name the user gave it
	Folder string `json:"folder"`
}

// The bounds of what is kept: a chat's first tabs, a name's first bytes,
// the tabs of the chats changed last, and the file read back.
const (
	maxChatTabs = 20
	maxTabs     = 200
	maxName     = 256
	maxKept     = 256 << 10
)

// restoredNote leads a restored tab's new shell's output, dim.
const restoredNote = "\x1b[2mRestored after Nushi restarted. Earlier output wasn't kept.\x1b[0m\r\n"

// kept is the tabs on disk. Its own lock is held across a write, so the
// writes land in the order they were made; it is never taken under the
// service's.
type kept struct {
	path string

	mu     sync.Mutex
	chats  []string         // by the last change, oldest first
	tabs   map[string][]tab // by chat
	sealed bool             // the daemon stops: its shells' ends change nothing
}

// Keep keeps the tabs in the file at path and lists the ones it held,
// each to start a new shell when first used. A tab whose chat is gone,
// archived or has lost its folder is dropped; one whose own folder is
// gone opens in its chat's. It is called once, before the service is
// used.
func (s *Service) Keep(path string) {
	k := &kept{path: path, tabs: map[string][]tab{}}
	b, err := regularfile.Read(path, maxKept)
	var tabs []tab
	if err == nil {
		err = json.Unmarshal(b, &tabs)
	}
	if err != nil && !errors.Is(err, fs.ErrNotExist) {
		slog.Warn("terminals: the kept tabs didn't read", "err", err)
	}
	var restored []*term
	for _, tb := range tabs {
		home, err := s.chats.Folder(tb.Chat)
		if err != nil || checkFolder(home) != nil || len(k.tabs[tb.Chat]) == maxChatTabs || tb.ID == "" ||
			slices.ContainsFunc(restored, func(t *term) bool { return t.ID == tb.ID }) {
			continue
		}
		tb.Name = cut(tb.Name)
		if checkFolder(tb.Folder) != nil {
			tb.Folder = home
		}
		if !slices.Contains(k.chats, tb.Chat) {
			k.chats = append(k.chats, tb.Chat)
		}
		k.tabs[tb.Chat] = append(k.tabs[tb.Chat], tb)
		restored = append(restored, &term{
			ID: tb.ID, ChatID: tb.Chat, Folder: tb.Folder, Name: tb.Name, Shell: s.shell,
			shell: &asleep{start: s.start, folder: tb.Folder, home: home, changed: func() { s.changed(tb.Chat) }, sh: unstarted{}},
		})
	}
	s.mu.Lock()
	s.terms = append(s.terms, restored...)
	s.kept = k
	s.mu.Unlock()
	k.mu.Lock()
	k.write()
	k.mu.Unlock()
}

// keep notes a chat's terminals as listed, writing the file when its tabs
// changed (a program's start or end changes none).
func (k *kept) keep(chatID string, list []model.Terminal) {
	if k == nil {
		return
	}
	k.mu.Lock()
	defer k.mu.Unlock()
	if k.set(chatID, list) && !k.sealed {
		k.write()
	}
}

// set puts a chat's tabs in place, and says whether they changed. Under
// k.mu.
func (k *kept) set(chatID string, list []model.Terminal) bool {
	if k.sealed {
		return false
	}
	var tabs []tab
	for _, t := range list[:min(len(list), maxChatTabs)] {
		tabs = append(tabs, tab{Chat: chatID, ID: t.ID, Name: cut(t.Name), Folder: t.Folder})
	}
	if slices.Equal(tabs, k.tabs[chatID]) {
		return false
	}
	k.chats = slices.DeleteFunc(k.chats, func(c string) bool { return c == chatID })
	if len(tabs) == 0 {
		delete(k.tabs, chatID)
	} else {
		k.tabs[chatID] = tabs
		k.chats = append(k.chats, chatID)
	}
	return true
}

// write puts the tabs on disk, 0600, of the chats changed last first
// while they fit maxTabs. Under k.mu.
func (k *kept) write() {
	out := []tab{}
	n := 0
	for _, c := range slices.Backward(k.chats) {
		if n += len(k.tabs[c]); n > maxTabs {
			break
		}
		out = slices.Concat(k.tabs[c], out)
	}
	b, _ := json.Marshal(out)
	if err := atomicfile.Replace(k.path, b, 0o600); err != nil {
		slog.Warn("terminals: the tabs weren't kept", "err", err)
	}
}

// seal keeps each terminal's folder as its shell has it now (where it
// can be read) and writes the tabs a last time: the daemon stops, and
// its shells' ends must not forget them.
func (s *Service) seal() {
	s.mu.Lock()
	k := s.kept
	var chats []string
	lists := map[string][]model.Terminal{}
	shells := map[string]Shell{}
	for _, t := range s.terms {
		if !slices.Contains(chats, t.ChatID) {
			chats = append(chats, t.ChatID)
		}
		lists[t.ChatID] = append(lists[t.ChatID], t.Terminal)
		shells[t.ID] = t.shell
	}
	s.mu.Unlock()
	if k == nil {
		return
	}
	for _, list := range lists {
		for i, t := range list {
			if f := shellFolder(shells[t.ID]); f != "" && checkFolder(f) == nil {
				list[i].Folder = f
			}
		}
	}
	k.mu.Lock()
	defer k.mu.Unlock()
	for _, c := range chats {
		k.set(c, lists[c])
	}
	k.sealed = true
	k.write()
}

// cut is a name at most maxName bytes long, cut at a whole character.
func cut(name string) string {
	for len(name) > maxName {
		_, size := utf8.DecodeLastRuneInString(name)
		name = name[:len(name)-size]
	}
	return name
}

// asleep is a restored tab's shell until it is first used: then it
// starts a new one in the tab's folder (its chat's if that went
// meanwhile), whose output it leads with restoredNote, every place after
// it moved on by the note's length. Before, it is unstarted.
type asleep struct {
	start   Start
	folder  string
	home    string // the chat's folder
	changed func()

	// mu is held while the shell starts, so it starts once, and a Close
	// meanwhile closes it.
	mu         sync.Mutex
	sh         Shell // unstarted{} until it starts, ended{} if it didn't
	closed     bool
	cols, rows int // its size, once a client gave one
}

// wake starts the shell, once and not once closed, and returns it.
func (a *asleep) wake() Shell {
	a.mu.Lock()
	defer a.mu.Unlock()
	if _, ok := a.sh.(unstarted); !ok || a.closed {
		return a.sh
	}
	cols, rows := a.cols, a.rows
	if cols == 0 { // not sized yet: as a terminal opens
		cols, rows = 80, 24
	}
	sh, err := a.start(a.folder, "", cols, rows, a.changed)
	if err != nil && a.home != a.folder {
		sh, err = a.start(a.home, "", cols, rows, a.changed)
	}
	if err != nil {
		slog.Warn("terminals: a restored tab's shell didn't start", "err", err)
		sh = ended{}
	}
	a.sh = sh
	return sh
}

// now is the shell as it is, started or not.
func (a *asleep) now() Shell {
	a.mu.Lock()
	defer a.mu.Unlock()
	return a.sh
}

var noteLen = int64(len(restoredNote))

func (a *asleep) FollowAt(stop <-chan struct{}, fn func(model.TerminalOutput) bool) bool {
	first := true
	return a.wake().FollowAt(stop, func(o model.TerminalOutput) bool {
		if first && o.At == 0 {
			o.Data = append([]byte(restoredNote), o.Data...)
		} else {
			o.At += noteLen
		}
		if first && o.Cleared >= 0 {
			o.Cleared += noteLen
		}
		first = false
		return fn(o)
	})
}

func (a *asleep) Resize(cols, rows int) error {
	a.mu.Lock()
	a.cols, a.rows = cols, rows
	sh := a.sh
	a.mu.Unlock()
	return sh.Resize(cols, rows)
}

func (a *asleep) Close() {
	a.mu.Lock()
	a.closed = true
	sh := a.sh
	a.mu.Unlock()
	sh.Close()
}

func (a *asleep) Write(b []byte) error { return a.wake().Write(b) }
func (a *asleep) Clear(at int64)       { a.now().Clear(max(at-noteLen, 0)) }
func (a *asleep) Program() string      { return a.now().Program() }
func (a *asleep) Foreground() string   { return a.now().Foreground() }
func (a *asleep) Exit() (bool, int)    { return a.now().Exit() }
func (a *asleep) Name() string         { return a.now().Name() }

// Pid is the shell's process, 0 before it starts (shellFolder reads it).
func (a *asleep) Pid() int {
	if p, ok := a.now().(interface{ Pid() int }); ok {
		return p.Pid()
	}
	return 0
}

// unstarted is a restored tab's shell before it starts: at its prompt,
// silent.
type unstarted struct{}

func (unstarted) Write([]byte) error    { return errors.New("the shell didn't start") }
func (unstarted) Resize(int, int) error { return nil }
func (unstarted) Program() string       { return "" }
func (unstarted) Foreground() string    { return "" }
func (unstarted) Exit() (bool, int)     { return false, 0 }
func (unstarted) Clear(int64)           {}
func (unstarted) Close()                {}
func (unstarted) Name() string          { return "" }
func (unstarted) FollowAt(<-chan struct{}, func(model.TerminalOutput) bool) bool {
	return true
}

// ended is one whose shell didn't start: it shows as killed, and its
// Restart tries again.
type ended struct{ unstarted }

func (ended) Exit() (bool, int) { return true, -1 }
