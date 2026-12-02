package chats

import (
	"strings"
	"testing"
	"time"

	acp "github.com/afrase/acp-go/unstable"

	"github.com/afrase/nushi/internal/model"
)

// monitorCall is a Monitor call as claude-acp-go v0.8.3 sent one for
// Claude Code 2.1.334 (the shape of the investigation's recording, with
// invented words): its input, its task "running" (local_bash, as Bash's),
// its toolResponse's taskId, then its result.
func monitorCall(t *testing.T) []acp.SessionNotification {
	t.Helper()
	return updatesOf(t,
		`{"sessionId":"s1","update":{"sessionUpdate":"tool_call","toolCallId":"toolu_watch","title":"Monitor","kind":"other","status":"pending","rawInput":{},"_meta":{"claudeCode":{"toolName":"Monitor"}}}}`,
		`{"sessionId":"s1","update":{"sessionUpdate":"tool_call_update","toolCallId":"toolu_watch","rawInput":{"command":"until test -f build.done; do sleep 5; done","description":"Watch the build"},"_meta":{"claudeCode":{"toolName":"Monitor"}}}}`,
		`{"sessionId":"s1","update":{"sessionUpdate":"tool_call_update","toolCallId":"toolu_watch","_meta":{"claudeCode":{"toolName":"Monitor","task":{"id":"bwatch42","type":"local_bash","status":"running"}}}}}`,
		`{"sessionId":"s1","update":{"sessionUpdate":"tool_call_update","toolCallId":"toolu_watch","_meta":{"claudeCode":{"toolName":"Monitor","toolResponse":{"taskId":"bwatch42","timeoutMs":300000,"persistent":false}}}}}`,
		`{"sessionId":"s1","update":{"sessionUpdate":"tool_call_update","toolCallId":"toolu_watch","status":"completed","content":[{"type":"content","content":{"type":"text","text":"Monitor started (task bwatch42, expires in 5m unless the source ends first)."}}],"_meta":{"claudeCode":{"toolName":"Monitor"}}}}`,
	)
}

// monitorTask is an update of the Monitor's task alone, in status.
func monitorTask(t *testing.T, status string) acp.SessionNotification {
	t.Helper()
	return updatesOf(t, `{"sessionId":"s1","update":{"sessionUpdate":"tool_call_update","toolCallId":"toolu_watch","_meta":{"claudeCode":{"toolName":"Monitor","task":{"id":"bwatch42","type":"local_bash","status":"`+status+`"}}}}}`)[0]
}

// A Monitor's watch is background work, as a background command is: its
// row runs while Claude says its task does, the restart waits for it by
// its name, and the chat doesn't sleep; its end by itself waits for
// Claude's answer, as a command's does.
func TestAMonitorIsBackgroundWork(t *testing.T) {
	svc, c, q := answerChat(t)
	feed(c, []acp.SessionNotification{taskUpdate(taskStopped[0])}) // the command out of the way
	feed(c, monitorCall(t))
	feed(c, []acp.SessionNotification{ownUsage(t)}) // the end of the turn that started it, here with no prompt
	c.mu.Lock()
	it := *c.itemLocked("toolu_watch")
	quiet, background := c.quietLocked(), c.statusLocked().Background
	c.mu.Unlock()
	if sh := it.BackgroundCommand; sh == nil || sh.ID != "bwatch42" || sh.State != model.RunRunning || it.Title != "Monitor: Watch the build" {
		t.Fatalf("the Monitor call: %q, %+v", it.Title, it.BackgroundCommand)
	}
	if quiet || background != 1 {
		t.Errorf("with the Monitor running: quiet %v, %d in the background", quiet, background)
	}
	if holds := svc.Holding(); len(holds) != 1 || holds[0].Why != "in background: Watch the build" {
		t.Errorf("the restart waits for %+v", holds)
	}
	feed(c, []acp.SessionNotification{monitorTask(t, "completed")})
	if sh := callCommand(c, "toolu_watch"); sh.State != model.RunDone {
		t.Fatalf("the Monitor after its end: %+v", sh)
	}
	mustHold(t, svc, c, "after the Monitor ended")
	if n := q.pass(); n != 1 {
		t.Fatalf("%d waits for an answer passed, want 1", n)
	}
	mustRest(t, svc, "once the quiet passed")
}

// A background command whose end is unknown ("started", as a replay
// leaves one) counts as running while the live agent says its task runs,
// and not otherwise: an agent's word from before it stopped, or none,
// keeps nothing waiting.
func TestAStartedCommandHoldsWhileItsTaskRuns(t *testing.T) {
	svc, c, _ := answerChat(t)
	c.mu.Lock()
	sh := *c.itemLocked(waitCall).BackgroundCommand
	sh.State, sh.Started = model.RunStarted, time.Time{}
	c.itemLocked(waitCall).BackgroundCommand = &sh
	c.mu.Unlock()
	if holds := svc.Holding(); len(holds) != 1 || holds[0].Why == "" {
		t.Errorf("with its task running the restart waits for %+v", holds)
	}
	c.mu.Lock()
	c.tasks[waitTask] = taskWord{state: model.RunRunning, of: model.TaskCommand, agent: &fakeAgent{}} // another agent's word
	c.mu.Unlock()
	mustRest(t, svc, "with only an earlier agent's word")
	c.mu.Lock()
	delete(c.tasks, waitTask)
	c.mu.Unlock()
	mustRest(t, svc, "with no word")
}

// A command's task the live agent says runs, with no row for it yet, holds
// too; a workflow's doesn't (its run counts by its own rules).
func TestATaskWithNoRowHolds(t *testing.T) {
	svc, c, _ := answerChat(t)
	feed(c, []acp.SessionNotification{taskUpdate(taskStopped[0])})
	feed(c, updatesOf(t, `{"sessionId":"s1","update":{"sessionUpdate":"tool_call_update","toolCallId":"toolu_other","_meta":{"claudeCode":{"toolName":"Workflow","task":{"id":"wrun7","type":"local_workflow","status":"running"}}}}}`))
	mustRest(t, svc, "with a workflow's task running")
	feed(c, []acp.SessionNotification{monitorTask(t, "running")})
	if holds := svc.Holding(); len(holds) != 1 || holds[0].Why != "in background" {
		t.Errorf("with a task and no row the restart waits for %+v", holds)
	}
}

// callCommand is call's background command, as the chat has it.
func callCommand(c *chat, call string) model.BackgroundCommand {
	c.mu.Lock()
	defer c.mu.Unlock()
	return *c.itemLocked(call).BackgroundCommand
}

// Move and rewind stop the agent, and with it its background commands and
// Monitors: they refuse while one runs, saying so, as they do for a
// subagent, and go ahead (here: reach their own checks) once it stopped.
func TestMoveAndRewindWaitForABackgroundCommand(t *testing.T) {
	for _, monitor := range []bool{false, true} {
		svc, c, _ := answerChat(t)
		if monitor {
			feed(c, []acp.SessionNotification{taskUpdate(taskStopped[0])})
			feed(c, monitorCall(t))
			feed(c, []acp.SessionNotification{ownUsage(t)})
		}
		move := svc.Move(t.Context(), c.id, t.TempDir(), false)
		_, rewind := svc.Rewind(t.Context(), c.id, "no-such-message")
		for verb, err := range map[string]error{"move the chat": move, "rewind": rewind} {
			if err == nil || !strings.Contains(err.Error(), "a background command is still running; stop it, or "+verb) {
				t.Errorf("monitor %v: %s while a command runs: %v", monitor, verb, err)
			}
		}
		if monitor {
			feed(c, []acp.SessionNotification{monitorTask(t, "killed")})
		} else {
			feed(c, []acp.SessionNotification{taskUpdate(taskStopped[0])})
		}
		if _, err := svc.Rewind(t.Context(), c.id, "no-such-message"); err == nil || err.Error() != "no such message" {
			t.Errorf("monitor %v: a rewind once it stopped: %v", monitor, err)
		}
	}
}
