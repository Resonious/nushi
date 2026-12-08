package launchwatch

import (
	"errors"
	"sync"

	"golang.org/x/sys/unix"
)

// waiter is a kqueue with a vnode watch on each path that is there, each
// opened O_EVTONLY (it holds no volume busy). An entry made, removed or
// renamed in a folder is NOTE_WRITE on it; a file written in place is
// NOTE_WRITE or NOTE_EXTEND on the file. Its wait blocks a thread: one
// for each folder watched, Most at most.
type waiter struct {
	kq  int
	fds []int // only the folder's loop touches them

	// mu is held across interrupt's kevent and close's close of kq, so a
	// late interrupt never triggers a kqueue a later open got kq's number.
	mu     sync.Mutex
	closed bool
}

// wake is the user event that interrupt triggers.
const wake = 1

func newWaiter() (*waiter, error) {
	kq, err := unix.Kqueue()
	if err != nil {
		return nil, err
	}
	unix.CloseOnExec(kq)
	ev := unix.Kevent_t{Ident: wake, Filter: unix.EVFILT_USER, Flags: unix.EV_ADD | unix.EV_CLEAR}
	if _, err := unix.Kevent(kq, []unix.Kevent_t{ev}, nil, nil); err != nil {
		_ = unix.Close(kq)
		return nil, err
	}
	return &waiter{kq: kq}, nil
}

// set watches spots in place of what it watched: closing a file handle
// ends its watch.
func (w *waiter) set(spots []spot) {
	w.closeFiles()
	for _, s := range spots {
		fd, err := unix.Open(s.path, unix.O_EVTONLY|unix.O_CLOEXEC, 0)
		if err != nil {
			continue // not there (yet): its folder's watch tells when it is
		}
		notes := uint32(unix.NOTE_WRITE | unix.NOTE_DELETE | unix.NOTE_RENAME | unix.NOTE_REVOKE)
		if s.kind == isFile {
			notes |= unix.NOTE_EXTEND | unix.NOTE_ATTRIB
		}
		ev := unix.Kevent_t{Ident: uint64(fd), Filter: unix.EVFILT_VNODE, Flags: unix.EV_ADD | unix.EV_CLEAR, Fflags: notes} //nolint:gosec // a file handle, never negative here
		if _, err := unix.Kevent(w.kq, []unix.Kevent_t{ev}, nil, nil); err != nil {
			_ = unix.Close(fd)
			continue
		}
		w.fds = append(w.fds, fd)
	}
}

// wait returns nil once a watched path changed, errStopped once
// interrupted.
func (w *waiter) wait() error {
	events := make([]unix.Kevent_t, 8)
	for {
		n, err := unix.Kevent(w.kq, nil, events, nil)
		if errors.Is(err, unix.EINTR) {
			continue
		}
		if err != nil {
			return err
		}
		for _, e := range events[:n] {
			if e.Filter == unix.EVFILT_USER {
				return errStopped
			}
		}
		if n > 0 {
			return nil
		}
	}
}

// interrupt makes wait return errStopped, now or when next called.
func (w *waiter) interrupt() {
	w.mu.Lock()
	defer w.mu.Unlock()
	if w.closed {
		return
	}
	ev := unix.Kevent_t{Ident: wake, Filter: unix.EVFILT_USER, Fflags: unix.NOTE_TRIGGER}
	_, _ = unix.Kevent(w.kq, []unix.Kevent_t{ev}, nil, nil)
}

// close lets go of the watches and the kqueue; the loop calls it once
// wait has returned.
func (w *waiter) close() {
	w.closeFiles()
	w.mu.Lock()
	defer w.mu.Unlock()
	w.closed = true
	_ = unix.Close(w.kq)
}

func (w *waiter) closeFiles() {
	for _, fd := range w.fds {
		_ = unix.Close(fd)
	}
	w.fds = nil
}
