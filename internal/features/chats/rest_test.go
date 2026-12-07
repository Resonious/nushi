package chats

import (
	"errors"
	"slices"
	"testing"

	acp "github.com/afrase/acp-go/unstable"

	"github.com/afrase/nushi/internal/model"
	"github.com/afrase/nushi/internal/testcheck"
)

// Rest says no while a chat works, naming it; once every chat is quiet it
// says yes and refuses prompts (ErrRestarting: nothing queued, nothing
// sent) until Unrest, after which they're taken again.
func TestRestAndUnrest(t *testing.T) {
	svc, agent, c := newChat(t, `{"sessionId":"s1"}`, &memModes{})
	agent.updates, agent.gate = []acp.SessionUpdate{chunk("m1", "ok")}, make(chan struct{})
	testcheck.NoErr(t, svc.Prompt(t.Context(), c.id, model.Message{Text: "one"}, SendIdle))
	if ok, holding := svc.Rest(); ok || holding != c.id {
		t.Errorf("Rest mid-turn = %v, %q", ok, holding)
	}
	agent.release()
	idle(t, c)

	if ok, holding := svc.Rest(); !ok || holding != "" {
		t.Fatalf("Rest when quiet = %v, %q", ok, holding)
	}
	for _, how := range []Send{SendIdle, SendQueue, SendNow} {
		if err := svc.Prompt(t.Context(), c.id, model.Message{Text: "while resting"}, how); !errors.Is(err, ErrRestarting) {
			t.Errorf("a prompt (%v) while resting: %v", how, err)
		}
	}
	c.mu.Lock()
	queued := len(c.queue)
	c.mu.Unlock()
	if got, _ := agent.texts(); queued != 0 || !slices.Equal(got, []string{"one"}) {
		t.Errorf("while resting: %d queued, the agent got %q", queued, got)
	}

	svc.Unrest()
	agent.updates = []acp.SessionUpdate{chunk("m2", "ok")}
	testcheck.NoErr(t, svc.Prompt(t.Context(), c.id, model.Message{Text: "two"}, SendIdle))
	agent.release() // each turn waits on a gate of its own
	idle(t, c)
	if got, _ := agent.texts(); !slices.Equal(got, []string{"one", "two"}) {
		t.Errorf("after Unrest, the agent got %q", got)
	}
}

// An archived chat's agent is stopped, so background work its items still
// show running (a copy written so before kept ended its chat's workflow)
// runs nowhere: it holds no restart. A queue it kept still does.
func TestAnArchivedChatsBackgroundWorkHoldsNothing(t *testing.T) {
	svc, agent, c := newChat(t, `{"sessionId":"s1"}`, &memModes{})
	agent.updates = []acp.SessionUpdate{chunk("m1", "ok")}
	turn(t, svc, c, "one")
	testcheck.NoErr(t, svc.Archive(c.id, true))
	c.mu.Lock()
	c.items = append(c.items, model.Item{ID: "toolu_wf", Kind: model.ToolCall, Status: "completed", Title: "Workflow",
		Workflow: &model.Workflow{State: model.RunRunning, RunningCount: 1, Running: []string{"map:a"}}})
	agentless := c.agent == nil
	c.mu.Unlock()
	if !agentless {
		t.Fatal("the archived chat has an agent")
	}
	if holds := svc.Holding(); len(holds) != 0 {
		t.Errorf("holding %+v", holds)
	}
	if ok, holding := svc.Rest(); !ok {
		t.Errorf("Rest = %v, %q", ok, holding)
	}
	svc.Unrest()
	c.mu.Lock()
	c.queue = append(c.queue, model.Message{Text: "later"})
	c.mu.Unlock()
	if holds := svc.Holding(); len(holds) != 1 || holds[0].Why != "a message queued" {
		t.Errorf("with a message queued, holding %+v", holds)
	}
}
