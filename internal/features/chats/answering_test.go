package chats

import (
	"encoding/json"
	"strings"
	"testing"
	"time"

	acp "github.com/afrase/acp-go/unstable"

	"github.com/afrase/nushi/internal/model"
	"github.com/afrase/nushi/internal/testcheck"
)

// answerChat is a chat of Claude's harness running waitLoop in the
// background (as commandChat, not followed), whose waits for an answer to
// an ended task are held in q.
func answerChat(t *testing.T) (*Service, *chat, *quiets) {
	t.Helper()
	agent, q := &fakeAgent{pid: agentPid}, &quiets{}
	testcheck.NoErr(t, json.Unmarshal([]byte(claudeSession), &agent.session))
	svc := newService(t, []Kind{{Harness: testHarness{Name: "claude"}, Launch: agent.launch}}, Options{Timing: Timing{AnswerAfter: q.after}})
	t.Cleanup(svc.Close)
	c := startChat(t, svc, t.TempDir())
	c.mu.Lock()
	c.addLocked(model.Item{ID: waitCall, Kind: model.ToolCall, Tool: "Bash", Title: waitLoop, Status: "completed",
		BackgroundCommand: &model.BackgroundCommand{ID: waitTask, State: "running", Started: time.Now()}})
	c.mu.Unlock()
	feed(c, []acp.SessionNotification{taskUpdate(taskRunning)})
	return svc, c, q
}

// ownUsage is the usage report that ends Claude's own turn (one with a
// cost: claude.Harness.OwnTurnEnded).
func ownUsage(t *testing.T) acp.SessionNotification {
	t.Helper()
	return updatesOf(t, `{"sessionId":"s1","update":{"sessionUpdate":"usage_update","used":120,"size":1000,"cost":{"amount":0.5,"currency":"USD"}}}`)[0]
}

// mustHold says the chat holds the restart as working, and that Rest
// refuses for it.
func mustHold(t *testing.T, svc *Service, c *chat, when string) {
	t.Helper()
	if holds := svc.Holding(); len(holds) != 1 || holds[0].ChatID != c.id || holds[0].Why != "working" {
		t.Errorf("%s: the restart waits for %+v, want the chat working", when, holds)
	}
	if ok, holding := svc.Rest(); ok || holding != c.id {
		t.Errorf("%s: Rest = %v, %q", when, ok, holding)
		svc.Unrest()
	}
}

// mustRest says nothing holds the restart, and takes prompts again.
func mustRest(t *testing.T, svc *Service, when string) {
	t.Helper()
	if ok, holding := svc.Rest(); !ok {
		t.Errorf("%s: Rest refused for %q (%+v)", when, holding, svc.Holding())
	}
	svc.Unrest()
}

// A background command's end by itself holds the chat as working until
// Claude's own turn on it has started and ended: between the end and the
// turn's first step the agent is already answering (the race the update
// restart lost), and once the turn runs, it holds by itself. Move and
// rewind wait too.
func TestATaskEndHoldsUntilTheAgentsAnswer(t *testing.T) {
	svc, c, q := answerChat(t)
	if holds := svc.Holding(); len(holds) != 1 || !strings.HasPrefix(holds[0].Why, "in background: until test -f") {
		t.Fatalf("while the command runs the restart waits for %+v", holds)
	}
	feed(c, []acp.SessionNotification{taskUpdate(taskCompleted[0]), taskUpdate(taskCompleted[1])})
	mustHold(t, svc, c, "after the task's end")
	c.mu.Lock()
	err := c.workingLocked("move it")
	c.mu.Unlock()
	if err == nil {
		t.Error("a move didn't wait for the agent's answer")
	}

	send(c, chunk("m-own", "The command finished: all green."))
	if !ownTurnOf(c) {
		t.Fatal("the agent's answer didn't start its own turn")
	}
	mustHold(t, svc, c, "during the agent's own turn")
	feed(c, []acp.SessionNotification{ownUsage(t)})
	mustRest(t, svc, "after the own turn ended")
	if n := q.pass(); n != 0 {
		t.Errorf("%d waits for an answer still ran after the answer", n)
	}
}

// A task that ends with no turn after it holds only until the quiet
// passes (a held timer here, not a clock): an idle chat never looks busy
// for good.
func TestATaskEndWithNoAnswerLetsGo(t *testing.T) {
	svc, c, q := answerChat(t)
	feed(c, []acp.SessionNotification{taskUpdate(taskFailed[0]), taskUpdate(taskFailed[1])})
	mustHold(t, svc, c, "after the task failed")
	if n := q.pass(); n != 1 {
		t.Fatalf("%d waits for an answer passed, want 1", n)
	}
	mustRest(t, svc, "once the quiet passed")
	c.mu.Lock()
	idle := c.quietLocked()
	c.mu.Unlock()
	if !idle {
		t.Error("the chat isn't quiet once the quiet passed")
	}
}

// A stopped task gets no turn of Claude's: its end holds nothing.
func TestAStoppedTaskHoldsNothing(t *testing.T) {
	svc, c, q := answerChat(t)
	feed(c, []acp.SessionNotification{taskUpdate(taskStopped[0]), taskUpdate(taskStopped[1])})
	mustRest(t, svc, "after the task was stopped")
	if n := q.pass(); n != 0 {
		t.Errorf("%d waits for an answer began for a stop", n)
	}
}

// A prompt of the user's takes an ended task's result to the model with
// it: once its turn has ended the chat is at rest, with no quiet to pass.
func TestAPromptAnswersAnEndedTask(t *testing.T) {
	svc, c, _ := answerChat(t)
	feed(c, []acp.SessionNotification{taskUpdate(taskCompleted[0])})
	mustHold(t, svc, c, "after the task's end")
	turn(t, svc, c, "what did it print?")
	mustRest(t, svc, "after the user's turn")
}

// A background subagent's end holds the chat as a command's does, as
// claude-acp-go told it in a recording of Claude Code 2.1.334 (its
// session's idle, end_turn); while it runs it holds as background work.
func TestABackgroundSubagentsEndHolds(t *testing.T) {
	svc, c, q := answerChat(t)
	feed(c, []acp.SessionNotification{taskUpdate(taskStopped[0])}) // the command out of the way
	const call = "toolu_helper"
	feed(c, updatesOf(t,
		`{"sessionId":"s1","update":{"sessionUpdate":"tool_call","toolCallId":"toolu_helper","title":"Tally the files","kind":"think","status":"pending",
			"rawInput":{"description":"Tally the files","subagent_type":"general-purpose","prompt":"Count them.","run_in_background":true},"_meta":{"claudeCode":{"toolName":"Agent"}}}}`,
		`{"sessionId":"s1","update":{"sessionUpdate":"subagent_update","sessionId":"child-helper-1","title":"general-purpose","description":"Tally the files","state":{"state":"running"}}}`,
		`{"sessionId":"child-helper-1","update":{"sessionUpdate":"session_message","messageId":"toolu_helper","recipientSessionId":"child-helper-1","content":[{"type":"text","text":"Count them."}]}}`,
		`{"sessionId":"s1","update":{"sessionUpdate":"tool_call_update","toolCallId":"toolu_helper","status":"completed",
			"content":[{"type":"content","content":{"type":"text","text":"Async agent launched successfully.\nagentId: child-helper-1"}}],"_meta":{"claudeCode":{"toolName":"Agent"}}}}`,
	))
	feed(c, []acp.SessionNotification{ownUsage(t)}) // the end of the turn that launched it, here with no prompt
	if sa := subagentOf(t, c, call); sa.State != model.RunRunning {
		t.Fatalf("the subagent: %+v", sa)
	}
	if holds := svc.Holding(); len(holds) != 1 || holds[0].Why != "in background: Tally the files" {
		t.Errorf("while the subagent runs the restart waits for %+v", holds)
	}
	feed(c, updatesOf(t, `{"sessionId":"s1","update":{"sessionUpdate":"subagent_update","sessionId":"child-helper-1","state":{"state":"idle","stopReason":"end_turn"}}}`))
	if sa := subagentOf(t, c, call); sa.State != model.RunDone {
		t.Fatalf("the subagent after its idle: %+v", sa)
	}
	mustHold(t, svc, c, "after the subagent ended")
	if n := q.pass(); n != 1 {
		t.Fatalf("%d waits for an answer passed, want 1", n)
	}
	mustRest(t, svc, "once the quiet passed")
}

// updatesOf reads session notifications from their JSON.
func updatesOf(t *testing.T, raw ...string) []acp.SessionNotification {
	t.Helper()
	out := make([]acp.SessionNotification, len(raw))
	for i, r := range raw {
		testcheck.NoErr(t, json.Unmarshal([]byte(r), &out[i]))
	}
	return out
}
