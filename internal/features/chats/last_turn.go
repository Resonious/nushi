// This file holds what a chat's last turn left to show across a daemon
// restart (model.ChatRecord.Last): its usage (the context's gauge, the
// cost, the turn's tokens) and the time the turn worked, kept in the
// chat's record as a turn ends (turnEndedLocked), which writes the record
// then anyway, and put back when the chat is found again after a restart.
// They are shown as they were until the agent reports again, whose first
// report replaces them: they are the truth as of that turn.

package chats

import "github.com/afrase/nushi/internal/model"

// lastTurnLocked is what the chat keeps of its last turn: its usage as it
// stands and the time the turn worked; nil while there is neither (no
// report and no turn timed).
func (c *chat) lastTurnLocked() *model.LastTurn {
	if c.usage == (model.Usage{}) && !c.clock.timed {
		return nil
	}
	return &model.LastTurn{Usage: c.usage, Worked: c.clock.worked}
}

// lastTurnBack puts back what the chat's record kept of its last turn,
// for a chat found for the first time since the daemon started (find):
// no lock, as nothing else has the chat yet. Its cost stays unmetered
// (costed is false), so the meter measures a turn's cost only from a
// figure the agent reported since.
func (c *chat) lastTurnBack() {
	last := c.record.Last
	if last == nil {
		return
	}
	c.usage = last.Usage
	c.clock = turnClock{worked: last.Worked, timed: true}
}

// lastStatus is the status a stored chat not found since the daemon
// started says of its last turn: the time it worked, as kept.
func lastStatus(st *model.Status, sess model.ChatRecord) {
	if sess.Last == nil {
		return
	}
	st.Worked, st.Timed = sess.Last.Worked, true
}
