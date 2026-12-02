package chats

import (
	"testing"

	acp "github.com/afrase/acp-go/unstable"

	"github.com/afrase/nushi/internal/model"
	"github.com/afrase/nushi/internal/testcheck"
)

// usageOf is a usage report of used tokens of the context's 1000, at a
// session cost of cost dollars.
func usageOf(used uint64, cost float64) acp.SessionUpdate {
	return acp.SessionUpdate{SessionUpdate: "usage_update", UsageUpdate: &acp.UsageUpdate{Used: used, Size: 1000,
		Cost: &acp.Cost{Amount: cost, Currency: "USD"}}}
}

// A turn's end keeps the chat's usage and the time it worked in its
// record; after a daemon restart the chat shows them as they were, listed
// and opened, before its agent has said anything, and its first report
// replaces them. A report alone writes nothing: the next turn's end does.
func TestLastTurnOutlivesARestart(t *testing.T) {
	svc, agent, c, store, _ := newCopyingChat(t)
	agent.updates = []acp.SessionUpdate{chunk("m1", "the roses are pruned"), usageOf(420, 0.25)}
	agent.usage = &acp.Usage{InputTokens: 12, OutputTokens: 34}
	turn(t, svc, c, "prune the roses")
	want := model.Usage{Used: 420, Size: 1000, Cost: 0.25, Currency: "USD", Input: 12, Output: 34}
	kept := lastSaved(t, svc.sessions.(*memSessions)).Last
	if kept == nil || kept.Usage != want {
		t.Fatalf("the record kept %+v, want usage %+v", kept, want)
	}
	if st := svc.Status(lastSaved(t, svc.sessions.(*memSessions))); st.Worked != kept.Worked || !st.Timed {
		t.Errorf("before the restart the turn worked %v (timed %v), the record says %v", st.Worked, st.Timed, kept.Worked)
	}
	svc.Close()

	// A new agent process, which replays no report of its own.
	fresh := &fakeAgent{session: agent.session}
	svc2 := restartedFromSaved(t, fresh, svc, c.id, store)
	if st := listedStatus(svc2, c.id); st.Worked != kept.Worked || !st.Timed {
		t.Errorf("listed after the restart: worked %v (timed %v), want %v", st.Worked, st.Timed, kept.Worked)
	}
	got, err := svc2.Get(c.id)
	testcheck.NoErr(t, err)
	if got.Usage != want || got.Status.Worked != kept.Worked || !got.Status.Timed {
		t.Errorf("opened after the restart: usage %+v, worked %v (timed %v); want %+v, %v", got.Usage, got.Status.Worked, got.Status.Timed, want, kept.Worked)
	}

	c2 := reopened(t, svc2, c.id)
	saves := func() int {
		mem := svc2.sessions.(*memSessions)
		mem.mu.Lock()
		defer mem.mu.Unlock()
		return len(mem.saved)
	}
	before := saves()
	send(c2, usageOf(600, 0.5))
	c2.mu.Lock()
	now := c2.usage
	c2.mu.Unlock()
	if now.Used != 600 || now.Cost != 0.5 {
		t.Errorf("the first report after the restart left usage %+v", now)
	}
	if saves() != before {
		t.Error("a usage report wrote the record")
	}
}

// A chat whose record keeps nothing of a last turn (no turn ended since
// it was kept) says no time worked, as before.
func TestNoLastTurnKept(t *testing.T) {
	svc, _, c, store, _ := newCopyingChat(t)
	svc.Close()
	svc2 := restartedFromSaved(t, &fakeAgent{}, svc, c.id, store)
	if st := listedStatus(svc2, c.id); st.Timed || st.Worked != 0 {
		t.Errorf("a chat with no turn says it worked %v (timed %v)", st.Worked, st.Timed)
	}
	if last := lastSaved(t, svc.sessions.(*memSessions)).Last; last != nil {
		t.Errorf("a chat with no turn kept %+v", last)
	}
}
