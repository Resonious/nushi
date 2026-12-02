package chats

import (
	"encoding/json"
	"io"
	"testing"
	"time"

	"github.com/afrase/claude-acp-go/claudeagent"
	"github.com/afrase/claude-acp-go/claudeagent/claudetest"

	"github.com/afrase/nushi/internal/testcheck"
)

// TestACancelWaitsForTheQueuedPrompt holds the replay's cancel to the
// point where the recorded client sent it: after claude got the prompt
// queued just before. The Go agent asks claude its window before a
// prompt's message (forGoAgent), so a script about to take a queued
// prompt waits for a control request first; a cancel let go on any
// control request was sent while the Go agent had not yet handled the
// prompt, its handler could run first, and the prompt was cancelled
// before claude got it: the script, given the interrupt for the ask,
// ended claude, and the prompt was told there was no open session
// (cancel-queued in CI, 2026-12-02).
func TestACancelWaitsForTheQueuedPrompt(t *testing.T) {
	in := func(frame string) claudetest.Frame { return claudetest.Frame{Dir: "in", Frame: json.RawMessage(frame)} }
	user := func(uuid, text string) string {
		return `{"type":"user","session_id":"","uuid":"` + uuid + `","message":{"role":"user","content":[{"type":"text","text":"` + text + `"}]},"parent_tool_use_id":null}`
	}
	ask := func(id string) string {
		return `{"type":"control_request","request_id":"` + id + `","request":{"subtype":"get_context_usage","detail":"summary"}}`
	}
	c := &claudetest.Cassette{Frames: []claudetest.Frame{
		in(user("u-1", "wait a while")),
		in(user("u-2", "queued meanwhile")),
		in(`{"type":"control_request","request_id":"req_1","request":{"subtype":"cancel_async_message","message_uuid":"u-2"}}`),
		in(`{"type":"control_request","request_id":"req_2","request":{"subtype":"interrupt"}}`),
	}}
	fake := claudetest.Replay(forGoAgent(c, false))
	r := &replays{fakes: []*claudetest.Fake{fake}}
	p, err := r.Spawn(t.Context(), claudeagent.Spec{})
	testcheck.NoErr(t, err)
	go func() { _, _ = io.Copy(io.Discard, p.Stdout) }()
	go func() { _, _ = io.Copy(io.Discard, p.Stderr) }()
	t.Cleanup(func() {
		_ = p.Stdin.Close()
		_ = p.Wait() // the script ends early: its error says nothing here
	})
	write := func(lines ...string) {
		for _, l := range lines {
			_, err := io.WriteString(p.Stdin, l+"\n")
			testcheck.NoErr(t, err)
		}
	}
	reached := func(ch <-chan struct{}, what string) {
		select {
		case <-ch:
		case <-time.After(5 * time.Second): // bounds a hang, orders nothing
			t.Fatalf("claude's script never waited for %s", what)
		}
	}

	write(ask("ask-1"), user("u-1", "wait a while"))
	// The queued prompt is sent the Go agent here, its write to claude
	// still to come.
	reached(r.awaiting(t.Context(), midTurn("session/prompt", true)...), "the queued prompt's ask")
	for _, m := range midTurn("session/cancel", true) {
		select {
		case <-fake.Awaiting(m): // met at once, as the script stands still
			t.Fatalf("a cancel would be sent before claude has the queued prompt: the script's wait for its ask is like %s", m)
		default:
		}
	}
	write(ask("ask-2"), user("u-2", "queued meanwhile"))
	reached(r.awaiting(t.Context(), midTurn("session/cancel", true)...), "the cancel's drop of the queued prompt")
}
