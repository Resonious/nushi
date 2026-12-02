package e2e

import (
	"context"
	"strings"
	"sync"
	"testing"
	"time"

	"connectrpc.com/connect"

	"github.com/afrase/nushi/internal/acptest"
	"github.com/afrase/nushi/internal/features/chats"
	nushiv1 "github.com/afrase/nushi/internal/gen/nushi/v1"
)

// heldAnswers holds the daemon's waits for an agent's answer to an ended
// task (chats.Timing.AnswerAfter): none passes by a clock, and begun
// counts them.
type heldAnswers struct {
	mu    sync.Mutex
	begun int
}

func (h *heldAnswers) after(time.Duration, func()) *time.Timer {
	h.mu.Lock()
	defer h.mu.Unlock()
	h.begun++
	return time.AfterFunc(time.Hour, func() {}) // only to be stopped
}

func (h *heldAnswers) count() int {
	h.mu.Lock()
	defer h.mu.Unlock()
	return h.begun
}

// A restart asked while Claude's Monitor watches waits for it, naming it;
// asked again between the watch's end and Claude's answer to it (the gap
// in which a restart once stopped the agent with the result unanswered),
// it still waits, the chat working; it comes once the answer has ended.
func TestRestartWaitsForTheAnswerToAnEndedTask(t *testing.T) {
	ctx := context.Background()
	history, answers := &acptest.History{}, &heldAnswers{}
	d := startDaemon(t, t.TempDir(), history, func(tm *chats.Timing) { tm.AnswerAfter = answers.after })
	a := open(t, d)
	id := a.start(&nushiv1.StartChatRequest{Agent: "claude-fake", Folder: t.TempDir()})
	a.say(id, "monitor the build")
	holds := must(a.c.RestartWhenIdle(ctx, connect.NewRequest(&nushiv1.RestartWhenIdleRequest{}))).Holds
	if len(holds) != 1 || holds[0].ChatId != id || holds[0].Why != "in background: Watch the build" {
		t.Errorf("while the Monitor watches the restart waits for %v", holds)
	}
	if d.due(t) {
		t.Fatal("restarted while a Monitor watched")
	}

	sid := a.get(id).Chat.SessionId
	if !history.EndBackground(sid) {
		t.Fatal("the fake agent had no watch to end")
	}
	a.waitFor("the watch's end", func(e *nushiv1.EventsResponse) bool {
		it := e.GetItem().GetItem()
		return e.ChatId == id && it.GetId() == "watch1" && it.GetBackgroundCommand().GetState() == "done"
	})
	until(t, "the wait for the answer", func() bool { return answers.count() == 1 })
	holds = must(a.c.RestartWhenIdle(ctx, connect.NewRequest(&nushiv1.RestartWhenIdleRequest{}))).Holds
	if len(holds) != 1 || holds[0].ChatId != id || holds[0].Why != "working" {
		t.Errorf("before Claude's answer the restart waits for %v", holds)
	}
	if d.due(t) {
		t.Fatal("restarted between the watch's end and Claude's answer")
	}

	if !history.EndBackground(sid) {
		t.Fatal("the fake agent had no answer to give")
	}
	<-d.restart.Due() // once the answer has ended
	if items := transcript(a.get(id).Items); !strings.Contains(items, "The build is done.") {
		t.Errorf("Claude's answer isn't in the chat:\n%s", items)
	}
}
