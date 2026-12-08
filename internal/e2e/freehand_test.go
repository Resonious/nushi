package e2e

import (
	"context"
	"strings"
	"testing"

	"connectrpc.com/connect"

	"github.com/afrase/nushi/internal/acptest"
	nushiv1 "github.com/afrase/nushi/internal/gen/nushi/v1"
)

// A Freehand chat, on the fake shaped like `nushid freehand-acp` wrapping
// freehand 0.1.3 (`freehand acp`): listed after PiG with its resume and
// sign-in commands; model and reasoning effort options are offered and
// remembered across new chats; no fork, rewind, context ask, client MCP or
// session delete; prompts, tool calls, reopen via session/load and delete
// work cleanly.
func TestAFreehandChat(t *testing.T) {
	ctx := context.Background()
	dataDir := t.TempDir()
	history := &acptest.History{}
	d := startDaemon(t, dataDir, history)
	a := open(t, d)

	agents := must(a.c.ListAgents(ctx, connect.NewRequest(&nushiv1.ListAgentsRequest{}))).Agents
	// fake, claude, codex, ante, omp, opencode, pi, pig, freehand…
	if fh := agents[8]; agents[7].Name != "pig" || fh.Name != "freehand" || fh.Title != "Freehand" || fh.Resume != "freehand --resume" || fh.DeleteArchives || fh.Mcp {
		t.Fatalf("agents = %v", agents)
	}

	id := a.start(&nushiv1.StartChatRequest{Agent: "freehand", Folder: t.TempDir()})
	snap := a.get(id)
	if st := snap.Status; st.CanFork || st.CanRewind || st.CanAskContext {
		t.Errorf("status = %v, want no fork, rewind or context ask", st)
	}
	var optIDs []string
	for _, o := range snap.Config {
		optIDs = append(optIDs, o.Id+"/"+o.Category)
	}
	if got := strings.Join(optIDs, " "); got != "model/model reasoning_effort/thought_level" {
		t.Errorf("options = %q, want model and reasoning_effort", got)
	}
	must(a.c.SetConfigOption(ctx, connect.NewRequest(&nushiv1.SetConfigOptionRequest{ChatId: id, ConfigId: "model", Value: "fh-beta"})))
	second := a.start(&nushiv1.StartChatRequest{Agent: "freehand", Folder: t.TempDir()})
	if got := configValue(a.get(second).Config, "model"); got != "fh-beta" {
		t.Errorf("new Freehand chat started on model %q, want fh-beta", got)
	}

	a.say(id, "run a tool")
	if got := transcript(a.get(id).Items); got != "USER_MESSAGE:run a tool:\nTOOL_CALL:output of run a tool:completed\nAGENT_MESSAGE:Ran it.:" {
		t.Errorf("transcript:\n%s", got)
	}

	// Reopening after a daemon restart replays the saved session via session/load.
	a = d.reopen(t)
	a.say(id, "second turn")
	if last := lastItem(a.get(id)); last.Text != "You said: second turn" {
		t.Errorf("after reopen: %q", last.Text)
	}

	// Freehand has no session/delete, so DeleteChat leaves its history.
	snap = a.get(id)
	plan := must(a.c.PlanDeleteChat(ctx, connect.NewRequest(&nushiv1.PlanDeleteChatRequest{ChatId: id})))
	must(a.c.DeleteChat(ctx, connect.NewRequest(&nushiv1.DeleteChatRequest{ChatId: id})))
	if plan.DeletesHistory || history.Deleted(snap.Chat.SessionId) {
		t.Errorf("Delete should keep Freehand's session (plan %v)", plan)
	}
}

func configValue(opts []*nushiv1.ConfigOption, id string) string {
	for _, o := range opts {
		if o.Id == id {
			return o.Current
		}
	}
	return ""
}

// A session Freehand no longer has (its error is invalid params -32602
// "Session not found.", not ACP's resource not found) reads as gone when
// the chat reopens.
func TestAFreehandSessionThatIsGone(t *testing.T) {
	ctx := context.Background()
	dataDir := t.TempDir()
	d := startDaemon(t, dataDir, &acptest.History{})
	a := open(t, d)
	id := a.start(&nushiv1.StartChatRequest{Agent: "freehand", Folder: t.TempDir()})
	a.say(id, "hello")

	d.stop()
	d = startDaemon(t, dataDir, &acptest.History{}) // Freehand's store without the session
	a = open(t, d)
	a.get(id)
	until(t, "the session to read as gone", func() bool { return a.get(id).Status.SessionGone })
	snap := a.get(id)
	want := "USER_MESSAGE:hello:\nAGENT_MESSAGE:You said: hello:\nNOTICE:Freehand no longer has this session.:session_gone"
	if got := transcript(snap.Items); got != want || !snap.Status.ReopenFailed {
		t.Errorf("reopened (status %v):\n%s\nwant:\n%s", snap.Status, got, want)
	}
	must(a.c.DeleteChat(ctx, connect.NewRequest(&nushiv1.DeleteChatRequest{ChatId: id})))
}
