//go:build darwin || linux

package launchwatch

import (
	"errors"
	"log/slog"
	"os"
	"path/filepath"
	"sync/atomic"
	"syscall"
	"time"

	"github.com/afrase/nushi/internal/launchfile"
)

// settle is how long a folder waits after a file event before it looks:
// an editor's save is several events (a write, a rename, the old file's
// removal), told once.
const settle = 50 * time.Millisecond

// errStopped is a waiter's wait once its folder is no longer watched.
var errStopped = errors.New("no longer watched")

// What a watched path is: the folder (its entries come and go: a launch
// file's folder made or removed), a launch file's folder (its entries and
// what they hold), or a launch file.
const (
	isRoot = iota
	isDir
	isFile
)

// spot is a path to watch, and what it is.
type spot struct {
	path string
	kind int
}

// folder is one folder watched: a goroutine waiting on its waiter.
type folder struct {
	path, main string
	changed    func(string)
	w          *waiter
	last       stamp
	stopped    atomic.Bool
}

// watch starts watching folder (and main, when not ""), or returns nil
// when the system gives no watch (out of file handles or watches).
func watch(path, main string, changed func(string)) *folder {
	w, err := newWaiter()
	if err != nil {
		slog.Warn("dev servers: a folder's launch files aren't watched", "err", err)
		return nil
	}
	f := &folder{path: path, main: main, changed: changed, w: w}
	f.w.set(f.spots())
	f.last = f.stamp()
	go f.loop()
	return f
}

// loop waits for an event, then watches the paths as they are now (a
// file saved by rename is a new file) and tells a change of the launch
// files' stamp, until stopped.
func (f *folder) loop() {
	defer f.w.close()
	for f.w.wait() == nil {
		time.Sleep(settle)
		f.w.set(f.spots())
		if now := f.stamp(); now != f.last && !f.stopped.Load() {
			f.last = now
			f.changed(f.path)
		}
	}
}

// stop ends the watch: the loop's wait returns, and the loop lets go of
// the system's watches.
func (f *folder) stop() {
	f.stopped.Store(true)
	f.w.interrupt()
}

// spots are the paths that say a launch file changed: each folder read
// from (the folder, and main), its two launch files' folders, and the
// files.
func (f *folder) spots() []spot {
	var out []spot
	for _, root := range f.roots() {
		out = append(out, spot{root, isRoot})
		for _, rel := range []string{launchfile.AgentsFile, launchfile.ClaudeFile} {
			p := filepath.Join(root, rel)
			out = append(out, spot{filepath.Dir(p), isDir}, spot{p, isFile})
		}
	}
	return out
}

// roots are the folders the launch files are read from.
func (f *folder) roots() []string {
	if f.main == "" {
		return []string{f.path}
	}
	return []string{f.path, f.main}
}

// stamp is what the launch files are now, as launchfile.Read finds them:
// the folder's two, or main's when the folder has neither.
type stamp [2]fileStamp

// fileStamp is a file as it is: there or not, and which file, how large
// and when written.
type fileStamp struct {
	there      bool
	ino        uint64
	size, mtim int64
}

func (f *folder) stamp() stamp {
	var s stamp
	for _, root := range f.roots() {
		s = stamp{stampOf(filepath.Join(root, launchfile.AgentsFile)), stampOf(filepath.Join(root, launchfile.ClaudeFile))}
		if s[0].there || s[1].there {
			break
		}
	}
	return s
}

// stampOf is path's stamp: a link out or to nothing counts as there,
// by its own (launchfile refuses to read through it, which is a change
// to show too).
func stampOf(path string) fileStamp {
	fi, err := os.Stat(path)
	if err != nil {
		if fi, err = os.Lstat(path); err != nil {
			return fileStamp{}
		}
	}
	s := fileStamp{there: true, size: fi.Size(), mtim: fi.ModTime().UnixNano()}
	if st, ok := fi.Sys().(*syscall.Stat_t); ok {
		s.ino = st.Ino
	}
	return s
}
