// Package launchwatch tells when a folder's launch files change
// (internal/launchfile, ADR 0095): created, written, saved by an editor's
// rename, or deleted, the folder's own or, for a worktree with neither,
// its main checkout's. It watches through the system's file events
// (kqueue on macOS, inotify on Linux), never by looking again on a timer,
// and only the folders asked about last: the Servers menus shown.
package launchwatch

import (
	"slices"
	"sync"
)

// Most is how many folders are watched at once: the ones Watch was
// called for last. A folder dropped is no longer told about; its menu
// reads the files afresh when it lists them again.
const Most = 8

// Watcher watches a few folders' launch files.
type Watcher struct {
	changed func(folder string)

	mu      sync.Mutex
	folders []*folder // by their last Watch, oldest first
	closed  bool
}

// New returns a watcher that calls changed, on a goroutine of its own,
// with a folder (as Watch was given it) whose launch files changed.
func New(changed func(folder string)) *Watcher {
	return &Watcher{changed: changed}
}

// Watch watches the launch files of the folder at path from now on, and
// main's (the same folder in the main checkout, "" when path isn't a
// worktree's), as launchfile.Read reads them. Called before the files are
// read, a change between the read and the watch is told too. A folder
// watched already is only marked as asked about last; past Most, the
// folder asked about longest ago is dropped.
func (w *Watcher) Watch(path, main string) {
	w.mu.Lock()
	defer w.mu.Unlock()
	if w.closed {
		return
	}
	if i := slices.IndexFunc(w.folders, func(f *folder) bool { return f.path == path }); i >= 0 {
		f := w.folders[i]
		w.folders = append(slices.Delete(w.folders, i, i+1), f)
		return
	}
	f := watch(path, main, w.changed) // opens the watches: under the lock, so two Watches of one folder make one
	if f == nil {
		return
	}
	w.folders = append(w.folders, f)
	if len(w.folders) > Most {
		w.folders[0].stop()
		w.folders = w.folders[1:]
	}
}

// Keep stops watching the folders keep says no to (no chat is left there).
func (w *Watcher) Keep(keep func(folder string) bool) {
	w.mu.Lock()
	defer w.mu.Unlock()
	w.folders = slices.DeleteFunc(w.folders, func(f *folder) bool {
		if keep(f.path) {
			return false
		}
		f.stop()
		return true
	})
}

// Close stops every watch, and watches nothing after.
func (w *Watcher) Close() {
	w.mu.Lock()
	defer w.mu.Unlock()
	for _, f := range w.folders {
		f.stop()
	}
	w.folders, w.closed = nil, true
}

// watching says which folders are watched, oldest first (for the tests).
func (w *Watcher) watching() []string {
	w.mu.Lock()
	defer w.mu.Unlock()
	var out []string
	for _, f := range w.folders {
		out = append(out, f.path)
	}
	return out
}
