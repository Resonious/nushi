package launchwatch

import (
	"encoding/binary"
	"os"

	"golang.org/x/sys/unix"
)

// waiter is an inotify instance with a watch on each folder that is
// there: a folder's watch tells of its entries' changes and what they
// hold, so the files need none. The folder itself watches only entries
// made, removed and renamed: its other files' writes aren't a launch
// file's. Read through the runtime's poller, so a close ends a wait.
type waiter struct {
	f   *os.File
	wds []int
}

// What the folders' watches tell (IN_ONLYDIR: a file in a folder's
// place is passed over).
const (
	entries  = unix.IN_CREATE | unix.IN_DELETE | unix.IN_MOVED_FROM | unix.IN_MOVED_TO | unix.IN_DELETE_SELF | unix.IN_MOVE_SELF | unix.IN_ONLYDIR
	contents = entries | unix.IN_MODIFY | unix.IN_CLOSE_WRITE | unix.IN_ATTRIB
)

func newWaiter() (*waiter, error) {
	fd, err := unix.InotifyInit1(unix.IN_CLOEXEC | unix.IN_NONBLOCK)
	if err != nil {
		return nil, err
	}
	return &waiter{f: os.NewFile(uintptr(fd), "inotify")}, nil
}

// set watches spots' folders in place of what it watched. Through the
// file's Control, so a set after interrupt's close touches no other
// file that took the number.
func (w *waiter) set(spots []spot) {
	conn, err := w.f.SyscallConn()
	if err != nil {
		return
	}
	_ = conn.Control(func(fd uintptr) {
		for _, wd := range w.wds {
			_, _ = unix.InotifyRmWatch(int(fd), uint32(wd)) //nolint:gosec // a watch the kernel gave
		}
		w.wds = w.wds[:0]
		for _, s := range spots {
			mask := uint32(contents)
			switch s.kind {
			case isFile:
				continue
			case isRoot:
				mask = entries
			}
			if wd, err := unix.InotifyAddWatch(int(fd), s.path, mask); err == nil {
				w.wds = append(w.wds, wd)
			}
		}
	})
}

// wait returns nil once a watched folder changed, errStopped once
// interrupted. IN_IGNORED, which set's own removals give, isn't a change.
func (w *waiter) wait() error {
	buf := make([]byte, 4096)
	for {
		n, err := w.f.Read(buf)
		if err != nil {
			return errStopped
		}
		for at := 0; at+unix.SizeofInotifyEvent <= n; {
			mask := binary.NativeEndian.Uint32(buf[at+4:])
			if mask&unix.IN_IGNORED == 0 {
				return nil
			}
			at += unix.SizeofInotifyEvent + int(binary.NativeEndian.Uint32(buf[at+12:]))
		}
	}
}

// interrupt makes wait return errStopped, now or when next called: the
// close ends the poller's read.
func (w *waiter) interrupt() { _ = w.f.Close() }

// close lets go of the instance, with its watches.
func (w *waiter) close() { _ = w.f.Close() }
