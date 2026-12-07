//go:build darwin || linux

package servers

import (
	"path/filepath"
	"slices"
	"sync"
	"testing"

	"github.com/afrase/nushi/internal/launchwatch"
	"github.com/afrase/nushi/internal/model"
	"github.com/afrase/nushi/internal/testcheck"
)

// events are the folders servers_changed named.
type events struct {
	mu      sync.Mutex
	folders []string
}

func (e *events) publish(ev model.Event) {
	e.mu.Lock()
	defer e.mu.Unlock()
	if ev.Servers != "" {
		e.folders = append(e.folders, ev.Servers)
	}
}

func (e *events) has(folder string) bool {
	e.mu.Lock()
	defer e.mu.Unlock()
	return slices.Contains(e.folders, folder)
}

// A folder listed has its launch files watched: an agent's edit of one
// tells the menu, which lists them again, with no start or stop.
func TestAListedFoldersLaunchFileChangeIsPublished(t *testing.T) {
	s, _, folder := setup(t, entry("web", freePort(t)))
	var ev events
	s.Publish = ev.publish
	s.LaunchFiles = launchwatch.New(func(f string) { s.changed(f) })
	_, err := s.List("c")
	testcheck.NoErr(t, err)
	testcheck.Write(t, filepath.Join(folder, ".agents", "launch.json"), `{"configurations": []}`)
	testcheck.Wait(t, "the change published", func() bool { return ev.has(folder) })
}

// watchedFolders is a Watcher that notes what it was asked.
type watchedFolders struct {
	mu      sync.Mutex
	folders []string
	closed  bool
}

func (w *watchedFolders) Watch(folder, _ string) {
	w.mu.Lock()
	defer w.mu.Unlock()
	w.folders = append(w.folders, folder)
}

func (w *watchedFolders) Keep(keep func(string) bool) {
	w.mu.Lock()
	defer w.mu.Unlock()
	w.folders = slices.DeleteFunc(w.folders, func(f string) bool { return !keep(f) })
}

func (w *watchedFolders) Close() {
	w.mu.Lock()
	defer w.mu.Unlock()
	w.closed = true
}

func (w *watchedFolders) now() ([]string, bool) {
	w.mu.Lock()
	defer w.mu.Unlock()
	return slices.Clone(w.folders), w.closed
}

// A folder no chat is left in is watched no more, and the daemon's stop
// ends the watching.
func TestAFolderLeftIsWatchedNoMore(t *testing.T) {
	s, chats, folder := setup(t, entry("web", freePort(t)))
	w := &watchedFolders{}
	s.LaunchFiles = w
	_, err := s.List("c")
	testcheck.NoErr(t, err)
	if got, _ := w.now(); !slices.Equal(got, []string{folder}) {
		t.Fatalf("watching %d folders after a list", len(got))
	}
	c, _ := chats.Session("c")
	c.Archived = true
	chats.set(c)
	s.release()
	if got, _ := w.now(); len(got) != 0 {
		t.Error("a folder with no chat still watched")
	}
	s.CloseAll()
	if _, closed := w.now(); !closed {
		t.Error("the daemon's stop left the watching on")
	}
}
