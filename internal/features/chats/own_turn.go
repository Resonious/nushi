// This file ends the agent's own turn by its quiet, for an agent that sends
// nothing to end one (model.HarnessInfo.OwnTurnQuiet).
//
// An own turn is the agent's work after a background task of its ended,
// outside a turn of Nushi's: it starts with the agent's first step after
// Nushi's turn (updateLocked) and ends with the usage report its harness
// says ends it. opencode 2.4 sends none after one: it reports usage only as
// a prompt ends, and a turn its background subagent or shell wakes ends
// with no word to the client (docs/facts/opencode.md). The stream only goes
// quiet, so for such an agent the turn is over once nothing has come for
// its quiet, no tool call of the agent's own still runs and it waits on no
// answer of the user's. It is a guess, not the agent's word: a model step
// slower than the quiet to start ends the turn early, and its first update
// starts it again, in the same chapter of the transcript.

package chats

import (
	"time"

	"github.com/afrase/nushi/internal/model"
)

// ownQuiet is the wait for the quiet of the chat's own turn: the wait
// running, if one is, its generation (a wait of an earlier one finds
// itself stale), and whether an update came since it started, and when
// the last did. One wait runs at a time, not one an update: a stirred
// wait that passes waits again for what is left of the quiet.
type ownQuiet struct {
	timer   *time.Timer
	gen     int
	stirred bool
	last    time.Time
}

// stirOwnTurnLocked notes an update of the agent's own turn: the wait for
// its quiet starts, or, running, is put off to the quiet after this one.
func (c *chat) stirOwnTurnLocked() {
	if !c.ownTurn || c.kind.OwnTurnQuiet <= 0 {
		return
	}
	if c.ownQuiet.timer != nil {
		c.ownQuiet.stirred, c.ownQuiet.last = true, time.Now()
		return
	}
	c.waitOwnQuietLocked(c.kind.OwnTurnQuiet)
}

// waitOwnQuietLocked starts a wait of d for the own turn's quiet.
func (c *chat) waitOwnQuietLocked(d time.Duration) {
	c.ownQuiet.gen++
	gen := c.ownQuiet.gen
	c.ownQuiet.stirred = false
	c.ownQuiet.timer = c.svc.timing.quietAfter(d, func() { c.ownQuietPassed(gen) })
}

// stopOwnQuietLocked ends the wait, as the own turn ends.
func (c *chat) stopOwnQuietLocked() {
	if c.ownQuiet.timer != nil {
		c.ownQuiet.timer.Stop()
	}
	c.ownQuiet = ownQuiet{gen: c.ownQuiet.gen + 1}
}

// ownQuietPassed ends the own turn once its quiet has passed, the wait
// of generation gen: unless an update came meanwhile, a tool call of the
// agent's own runs or it waits on the user, which wait once more. The
// transcript's chapter stays open (ownNoted): a turn ended early goes on
// under the same notice.
func (c *chat) ownQuietPassed(gen int) {
	c.mu.Lock()
	defer c.mu.Unlock()
	if gen != c.ownQuiet.gen || !c.ownTurn || c.agent == nil {
		return
	}
	c.ownQuiet.timer = nil
	switch {
	case c.ownQuiet.stirred:
		c.waitOwnQuietLocked(max(c.kind.OwnTurnQuiet-time.Since(c.ownQuiet.last), 0))
		return
	case c.waitsLocked() || c.ownCallRunsLocked():
		c.waitOwnQuietLocked(c.kind.OwnTurnQuiet)
		return
	}
	noted := c.ownNoted
	c.copyLocked(true) // its items have settled
	c.endOwnTurnLocked(model.TurnDone, "")
	c.ownNoted = noted
}

// ownCallRunsLocked says a tool call of the agent's own (not a
// subagent's) runs, seen starting live and not ended.
func (c *chat) ownCallRunsLocked() bool {
	for _, it := range c.items {
		if it.Kind == model.ToolCall && it.Parent == "" && callRunning(it.Status) && !it.Started.IsZero() && it.Ended.IsZero() {
			return true
		}
	}
	return false
}
