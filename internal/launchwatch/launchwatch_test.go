//go:build darwin || linux

package launchwatch

import (
	"os"
	"path/filepath"
	"slices"
	"strconv"
	"testing"
	"time"

	"github.com/afrase/nushi/internal/testcheck"
)

// told is a watcher whose changes come on a channel.
func told(t *testing.T) (*Watcher, chan string) {
	t.Helper()
	got := make(chan string, 100)
	w := New(func(folder string) { got <- folder })
	t.Cleanup(w.Close)
	return w, got
}

// tells waits for folder to be told.
func tells(t *testing.T, got chan string, folder, what string) {
	t.Helper()
	timeout := time.After(5 * time.Second)
	for {
		select {
		case f := <-got:
			if f == folder {
				return
			}
		case <-timeout:
			t.Fatalf("%s: no change told", what)
		}
	}
}

// quiet says nothing is told for a while: a change that isn't one, or a
// folder no longer watched.
func quiet(t *testing.T, got chan string, what string) {
	t.Helper()
	select {
	case f := <-got:
		t.Fatalf("%s: %s told", what, f)
	case <-time.After(10 * settle):
	}
}

// put writes path's text in one step, through a file beside it renamed
// over it (its folder made first): a test that then says nothing more is
// told can't see a late second change from a file made empty, then
// written.
func put(t *testing.T, path, text string) {
	t.Helper()
	tmp := filepath.Join(filepath.Dir(path), ".put-"+filepath.Base(path))
	testcheck.Write(t, tmp, text)
	testcheck.NoErr(t, os.Rename(tmp, path))
}

const launch = `{"configurations": [{"name": "web", "runtimeExecutable": "npm", "port": 3000}]}`

func TestAFileMadeWrittenSavedAndRemovedIsTold(t *testing.T) {
	w, got := told(t)
	folder := t.TempDir() // no launch file, nor its folder
	w.Watch(folder, "")
	path := filepath.Join(folder, ".agents", "launch.json")

	testcheck.Write(t, path, launch) // its folder made, then the file
	tells(t, got, folder, "made")

	f, err := os.OpenFile(path, os.O_WRONLY|os.O_APPEND, 0)
	testcheck.NoErr(t, err)
	_, err = f.WriteString("\n")
	testcheck.NoErr(t, err)
	testcheck.NoErr(t, f.Close())
	tells(t, got, folder, "written in place")

	// An editor's save: a new file renamed over the old.
	tmp := filepath.Join(folder, ".agents", ".launch.json.swp")
	testcheck.Write(t, tmp, launch+"\n\n")
	testcheck.NoErr(t, os.Rename(tmp, path))
	tells(t, got, folder, "saved by rename")

	testcheck.NoErr(t, os.Remove(path))
	tells(t, got, folder, "removed")
}

func TestClaudesFileIsWatchedToo(t *testing.T) {
	w, got := told(t)
	folder := t.TempDir()
	testcheck.NoErr(t, os.Mkdir(filepath.Join(folder, ".claude"), 0o700))
	w.Watch(folder, "")
	testcheck.Write(t, filepath.Join(folder, ".claude", "launch.json"), launch)
	tells(t, got, folder, "made")
	testcheck.NoErr(t, os.RemoveAll(filepath.Join(folder, ".claude")))
	tells(t, got, folder, "its folder removed")
}

func TestOtherFilesAreNotChanges(t *testing.T) {
	w, got := told(t)
	folder := t.TempDir()
	testcheck.Write(t, filepath.Join(folder, ".claude", "launch.json"), launch)
	w.Watch(folder, "")
	testcheck.Write(t, filepath.Join(folder, "main.go"), "package main\n")
	testcheck.Write(t, filepath.Join(folder, ".claude", "settings.json"), "{}")
	testcheck.NoErr(t, os.Mkdir(filepath.Join(folder, ".agents"), 0o700))
	quiet(t, got, "other files")
	testcheck.Write(t, filepath.Join(folder, ".claude", "launch.json"), launch+"\n")
	tells(t, got, folder, "the launch file after")
}

// A worktree with no launch file reads its main checkout's (launchfile's
// main): those are watched, until the worktree has one of its own.
func TestAWorktreeFollowsItsMainCheckout(t *testing.T) {
	w, got := told(t)
	folder, main := t.TempDir(), t.TempDir()
	w.Watch(folder, main)
	put(t, filepath.Join(main, ".agents", "launch.json"), launch)
	tells(t, got, folder, "main's made")
	put(t, filepath.Join(folder, ".claude", "launch.json"), launch)
	tells(t, got, folder, "its own made")
	put(t, filepath.Join(main, ".agents", "launch.json"), launch+"\n")
	quiet(t, got, "main's, the worktree having its own")
}

func TestOnlyTheFoldersAskedAboutLastAreWatched(t *testing.T) {
	w, got := told(t)
	var folders []string
	for range Most + 1 {
		f := t.TempDir()
		folders = append(folders, f)
		w.Watch(f, "")
	}
	w.Watch(folders[1], "") // asked again: last now
	want := slices.Concat(folders[2:], folders[1:2])
	if got := w.watching(); !slices.Equal(got, want) {
		t.Fatalf("watching %d folders, want %d: %v", len(got), len(want), got)
	}
	testcheck.Write(t, filepath.Join(folders[0], ".agents", "launch.json"), launch)
	quiet(t, got, "a folder dropped")

	w.Keep(func(f string) bool { return f != folders[1] })
	testcheck.Write(t, filepath.Join(folders[1], ".agents", "launch.json"), launch)
	quiet(t, got, "a folder kept no more")

	w.Close()
	testcheck.Write(t, filepath.Join(folders[2], ".agents", "launch.json"), launch)
	quiet(t, got, "after Close")
	w.Watch(folders[3], "")
	if n := len(w.watching()); n != 0 {
		t.Errorf("watching %d folders after Close", n)
	}
}

// Many folders watched and dropped let go of their system watches: what
// leaked would run out of file handles here.
func TestDroppedFoldersLetGo(t *testing.T) {
	w, _ := told(t)
	root := t.TempDir()
	for i := range 500 {
		f := filepath.Join(root, strconv.Itoa(i))
		testcheck.NoErr(t, os.Mkdir(f, 0o700))
		w.Watch(f, "")
	}
	if n := len(w.watching()); n != Most {
		t.Errorf("watching %d folders", n)
	}
}

// watching says which folders are watched, oldest first . It lives here, as only
// the tests ask, and they build only where the watcher does.
func (w *Watcher) watching() []string {
	w.mu.Lock()
	defer w.mu.Unlock()
	var out []string
	for _, f := range w.folders {
		out = append(out, f.path)
	}
	return out
}
