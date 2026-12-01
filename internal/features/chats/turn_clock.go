// This file holds the time a turn worked (model.Status's Worked and
// Working): its time without the user's waits on a permission prompt or a
// question, which the status line and "Done in" show.

package chats

import "time"

// turnClock counts the time a turn works: from its start, stopped while
// the chat waits on the user (waitsLocked) and started again once nothing
// does, as a subagent's time is counted (work). After the turn ends it
// keeps what the turn worked, until the next one starts.
type turnClock struct {
	worked  time.Duration // worked before working
	working time.Time     // when it began to work again; zero while it waits, and once it ended
	running bool          // a turn runs
	timed   bool          // a turn ran: worked is known
}

// start starts a turn's clock at now.
func (k *turnClock) start(now time.Time) {
	*k = turnClock{working: now, running: true, timed: true}
}

// wait stops the running turn's clock as the chat begins to wait on the
// user (waits), and starts it again once nothing waits. It is called
// wherever the chat's status is read (statusLocked), where the chat's
// waiting is said, so the clock and that word never disagree; and it is
// idempotent, so a status read twice counts nothing twice.
func (k *turnClock) wait(waits bool, now time.Time) {
	switch {
	case !k.running:
	case waits && !k.working.IsZero():
		k.worked += now.Sub(k.working)
		k.working = time.Time{}
	case !waits && k.working.IsZero():
		k.working = now
	}
}

// stop ends the turn's clock at now: worked is then all it worked, a wait
// it ended in left out.
func (k *turnClock) stop(now time.Time) {
	k.wait(true, now)
	k.running = false
}
