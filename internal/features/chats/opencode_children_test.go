package chats

import (
	"bufio"
	"context"
	"encoding/json"
	"os"
	"path/filepath"
	"slices"
	"strings"
	"testing"

	acp "github.com/afrase/acp-go/unstable"

	"github.com/afrase/nushi/internal/model"
	"github.com/afrase/nushi/internal/opencode"
	"github.com/afrase/nushi/internal/testcheck"
)

// testdata/opencode/background_subagent.jsonl is opencode 2.4.3's side of
// a turn that ran a subagent, as a probe client that asked for child
// updates read it on 2026-12-03 (against a fake model; the sessions, ids
// and paths renamed, the command list left out): the subagent call
// completes at once, naming the child's session in its raw output; the
// child says it was created and runs; the turn ends; then the child's
// text and tool call, as opencode/session/child_update notifications,
// its end, and the parent's own reply to its result.

// opencodeNote is a line of the recording: a notification of opencode's.
type opencodeNote struct {
	Method string          `json:"method"`
	Params json.RawMessage `json:"params"`
}

// opencodeRecording reads testdata/opencode/name.
func opencodeRecording(t *testing.T, name string) []opencodeNote {
	t.Helper()
	f, err := os.Open(filepath.Join("testdata", "opencode", name))
	testcheck.NoErr(t, err)
	defer f.Close() //nolint:errcheck // read-only
	var out []opencodeNote
	sc := bufio.NewScanner(f)
	sc.Buffer(nil, 1<<20)
	for sc.Scan() {
		var n opencodeNote
		testcheck.NoErr(t, json.Unmarshal(sc.Bytes(), &n))
		out = append(out, n)
	}
	testcheck.NoErr(t, sc.Err())
	return out
}

// play hands c the notes as the agent's connection does: session/update
// to SessionUpdate, any other to ExtNotification.
func play(t *testing.T, c *chat, notes []opencodeNote) {
	t.Helper()
	ctx := context.Background()
	for _, n := range notes {
		if n.Method == "session/update" {
			var u acp.SessionNotification
			testcheck.NoErr(t, json.Unmarshal(n.Params, &u))
			testcheck.NoErr(t, c.SessionUpdate(ctx, &u))
			continue
		}
		testcheck.NoErr(t, c.ExtNotification(ctx, n.Method, n.Params))
	}
}

// opencodeChat is a chat of opencode's harness on a fake agent whose
// session is the recording's.
func opencodeChat(t *testing.T) *chat {
	t.Helper()
	agent := &fakeAgent{}
	testcheck.NoErr(t, json.Unmarshal([]byte(`{"sessionId":"s1"}`), &agent.session))
	svc := newService(t, []Kind{{Harness: opencode.Harness{}, Launch: agent.launch}}, Options{})
	t.Cleanup(svc.Close)
	return startChat(t, svc, t.TempDir())
}

// itemsUnder are the chat's items under call (its subagent's steps), as
// kind:title:text, and its own.
func itemsUnder(c *chat, call string) (steps, own []string) {
	c.mu.Lock()
	defer c.mu.Unlock()
	for _, it := range c.items {
		kind := "message"
		if it.Kind == model.ToolCall {
			kind = "tool"
		}
		line := kind + ":" + it.Title + ":" + it.Text
		switch it.Parent {
		case call:
			steps = append(steps, line)
		case "":
			own = append(own, line)
		}
	}
	return steps, own
}

// opencode's background subagent, from the recording: its call is the
// subagent's row, titled by its description, running from the child's
// word until its end; the child's text and tool call are its steps, not
// the chat's; its last words are its result; and nothing reaches it
// (no AgentID, no Session to cancel, which opencode ignores).
func TestAnOpencodeBackgroundSubagentFromARecording(t *testing.T) {
	c := opencodeChat(t)
	notes := opencodeRecording(t, "background_subagent.jsonl")
	end := len(notes) - 2 // before the child's "completed" status
	play(t, c, notes[:end])
	sa := subagentOf(t, c, "call_2")
	if sa.State != model.RunRunning || sa.Said != model.RunRunning || sa.Session != "" || sa.Result != "" {
		t.Errorf("while it runs: %+v", sa)
	}

	play(t, c, notes[end:])
	sa = subagentOf(t, c, "call_2")
	if sa.State != model.RunDone || sa.Result != "Two files: a.txt and b.txt." || sa.Session != "" || sa.Ended.IsZero() {
		t.Errorf("once ended: %+v", sa)
	}
	c.mu.Lock()
	call := *c.itemLocked("call_2")
	c.mu.Unlock()
	if call.Agent != "general" || call.Title != "Count the files" || call.AgentID != "" || call.Prompt != "Count the .txt files here and say how many." {
		t.Errorf("the call: %+v", call)
	}
	steps, own := itemsUnder(c, "call_2")
	wantSteps := []string{
		"message::Looking at the folder.",
		"tool:Count the files: glob:/work/a.txt\n/work/b.txt",
		"message::Two files: a.txt and b.txt.",
	}
	if !slices.Equal(steps, wantSteps) {
		t.Errorf("its steps:\n%q\nwant:\n%q", steps, wantSteps)
	}
	for _, line := range own {
		if line == wantSteps[0] || line == wantSteps[2] {
			t.Errorf("the chat has the subagent's %q: %q", line, own)
		}
	}

	// A new agent's replay (session/load after a restart) names the
	// subagent's session again in the call's raw output, a session that
	// agent never ran: the subagent stays as it was.
	i := slices.IndexFunc(notes, func(n opencodeNote) bool {
		return strings.Contains(string(n.Params), `"toolCallId":"call_2","status":"completed"`)
	})
	c.mu.Lock()
	clear(c.children)
	c.replaying = true
	c.mu.Unlock()
	play(t, c, notes[i:i+1])
	c.mu.Lock()
	c.replaying = false
	c.childrenSaidLocked()
	c.mu.Unlock()
	if again := subagentOf(t, c, "call_2"); again.State != model.RunDone || again.Result != sa.Result || again.Said != model.RunDone {
		t.Errorf("after a replay: %+v", again)
	}
}
