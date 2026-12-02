package chats

import (
	"encoding/json"
	"sync"
	"testing"
	"time"

	"github.com/afrase/nushi/internal/model"
	"github.com/afrase/nushi/internal/testcheck"
)

// quiets holds the waits for an own turn's quiet a service starts
// (Timing.QuietAfter): none ends by a clock, and pass ends those still
// running, as their timers would.
type quiets struct {
	mu    sync.Mutex
	begun []heldWait
}

type heldWait struct {
	timer *time.Timer
	run   func()
}

func (q *quiets) after(_ time.Duration, f func()) *time.Timer {
	q.mu.Lock()
	defer q.mu.Unlock()
	timer := time.AfterFunc(time.Hour, func() {}) // only to be stopped: pass runs f
	q.begun = append(q.begun, heldWait{timer, f})
	return timer
}

// pass ends every wait begun and not stopped since, and says how many.
func (q *quiets) pass() int {
	q.mu.Lock()
	begun := q.begun
	q.begun = nil
	q.mu.Unlock()
	n := 0
	for _, w := range begun {
		if w.timer.Stop() {
			w.run()
			n++
		}
	}
	return n
}

// quietChat is a chat no client shows, after a first turn, of an agent
// whose own turn ends by its quiet (none: by usage only), the waits for it
// held in q.
func quietChat(t *testing.T, quiet time.Duration) (*chat, *follower, *quiets) {
	t.Helper()
	agent, f, q := &fakeAgent{}, &follower{}, &quiets{}
	testcheck.NoErr(t, json.Unmarshal([]byte(`{"sessionId":"s1"}`), &agent.session))
	svc := newService(t, []Kind{{Harness: model.HarnessInfo{Name: "quiet", OwnTurnQuiet: quiet}, Launch: agent.launch}},
		Options{Publish: f.event, Viewers: &viewers{shown: map[string]bool{}}, Timing: Timing{QuietAfter: q.after}})
	t.Cleanup(svc.Close)
	c := startChat(t, svc, t.TempDir())
	turn(t, svc, c, "build it")
	return c, f, q
}

func ownTurnOf(c *chat) bool {
	c.mu.Lock()
	defer c.mu.Unlock()
	return c.ownTurn
}

func ownNotices(c *chat) int {
	c.mu.Lock()
	defer c.mu.Unlock()
	n := 0
	for _, it := range c.items {
		if it.Kind == model.Notice && it.Status == model.NoticeOwnTurn {
			n++
		}
	}
	return n
}

// An own turn of an agent that sends nothing to end one (opencode 2.4)
// is over once its quiet has passed, with no verdict, as an own turn
// without a Transcript ends; one ended early goes on under the same
// notice when the agent does.
func TestAnOwnTurnEndsByItsQuiet(t *testing.T) {
	c, f, q := quietChat(t, time.Second)
	n := f.count()
	send(c, chunk("m2", "The tests passed."))
	if !ownTurnOf(c) {
		t.Fatal("no own turn")
	}
	if ran := q.pass(); ran != 1 || ownTurnOf(c) {
		t.Fatalf("after its quiet (%d waits ended): own turn %v", ran, ownTurnOf(c))
	}
	send(c, chunk("m3", "And the lint."))
	if !ownTurnOf(c) || ownNotices(c) != 1 {
		t.Errorf("going on: own turn %v, %d notices", ownTurnOf(c), ownNotices(c))
	}
	q.pass()
	if ownTurnOf(c) {
		t.Error("still working on its own")
	}
	if got := f.ends(c.id, n); len(got) != 0 {
		t.Errorf("verdicts %v, want none", got)
	}
}

// The quiet waits for what still goes on: an update since the wait began,
// a call of the agent's own that runs, a permission it asks.
func TestAnOwnTurnsQuietWaitsForItsWork(t *testing.T) {
	c, _, q := quietChat(t, time.Second)
	send(c, chunk("m2", "Looking."), toolCall("t9", "in_progress"))
	for range 2 {
		q.pass()
		if !ownTurnOf(c) {
			t.Fatal("ended while its call ran")
		}
	}
	send(c, toolDone("t9"))
	release := askAlone(t, c)
	for range 2 {
		q.pass()
		if !ownTurnOf(c) {
			t.Fatal("ended while it asked")
		}
	}
	release()
	q.pass()
	if ownTurnOf(c) {
		t.Error("still working on its own")
	}
}

// An agent whose own turn ends only by usage (Claude, Codex, the rest)
// waits for no quiet, and usage ends a quiet's wait with the turn.
func TestOnlyAQuietAgentWaitsForTheQuiet(t *testing.T) {
	c, _, q := quietChat(t, 0)
	send(c, chunk("m2", "The tests passed."))
	if ran := q.pass(); ran != 0 || !ownTurnOf(c) {
		t.Errorf("%d waits ended; own turn %v", ran, ownTurnOf(c))
	}

	c, _, q = quietChat(t, time.Second)
	send(c, chunk("m2", "The tests passed."), ownResult())
	if ran := q.pass(); ran != 0 || ownTurnOf(c) {
		t.Errorf("after its usage: %d waits ended; own turn %v", ran, ownTurnOf(c))
	}
}
