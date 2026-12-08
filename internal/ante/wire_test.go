package ante

import (
	"io"
	"regexp"
	"strings"
	"testing"

	acp "github.com/afrase/acp-go/unstable"

	"github.com/afrase/nushi/internal/ante/antetest"
	"github.com/afrase/nushi/internal/testcheck"
)

// anteIDs are the op and session ids in a line, which differ each run.
var anteIDs = regexp.MustCompile(`\b(op|ses)_[0-9A-Z]{26}\b`)

// lines are w's lines, their ids made "op_X" and "ses_X".
func (w *wire) lines() []string {
	w.mu.Lock()
	defer w.mu.Unlock()
	var out []string
	for line := range strings.Lines(w.b.String()) {
		out = append(out, anteIDs.ReplaceAllString(strings.TrimSuffix(line, "\n"), "${1}_X"))
	}
	return out
}

// Every op the bridge writes Ante, byte for byte but for the ids: Ante
// reads them, so another field order, or an empty field written or left
// out, is another protocol.
func TestOpsOnTheWire(t *testing.T) {
	ctx := t.Context()
	ops := &wire{}
	store := &antetest.Store{Home: t.TempDir(), Waiting: make(chan string), Ops: ops}
	c, _ := startWith(t, store, io.Discard, newFakeCatalog("other"))
	s, err := c.NewSession(ctx, &acp.NewSessionRequest{Cwd: "/work"})
	if err != nil {
		t.Fatal(err)
	}
	sid := s.SessionID
	set := func(id, value string) {
		t.Helper()
		if _, err := c.SetSessionConfigOption(ctx, &acp.SetSessionConfigOptionRequest{SessionID: sid, ConfigID: acp.SessionConfigID(id),
			ValueID: &acp.SetSessionConfigOptionRequestValueID{Value: acp.SessionConfigValueID(value)}}); err != nil {
			t.Fatalf("set %s %q: %v", id, value, err)
		}
	}
	prompt(t, c, sid, "hello")
	prompt(t, c, sid, "please write") // strict: approved
	set("effort", "high")
	set("effort", "") // sent as asked
	prompt(t, c, sid, "/effort max")
	set("mode", "auto")
	set("model", "other\x1fo1")
	set("model", "o1")
	set("model", "fake\x1fm1")
	prompt(t, c, sid, "/model m2")
	prompt(t, c, sid, "/model") // says it, no op
	prompt(t, c, sid, "ask me")
	only := "Red"
	c.mu.Lock()
	c.answer = &acp.CreateElicitationResponse{Accept: &acp.ElicitationAcceptAction{Content: map[string]acp.ElicitationContentValue{"q0": {String: &only}}}}
	c.mu.Unlock()
	prompt(t, c, sid, "ask again")
	c.mu.Lock()
	c.answer = &acp.CreateElicitationResponse{Decline: true}
	c.mu.Unlock()
	prompt(t, c, sid, "ask once more")
	prompt(t, c, sid, "/compact")
	prompt(t, c, sid, "/compact keep dates")
	prompt(t, c, sid, "/review src")
	prompt(t, c, sid, "/review")
	wait := begin(t, c, store, sid, "wait")
	if ok, err := c.Steer(ctx, sid, []acp.ContentBlock{{Type: "text", Text: &acp.TextContent{Text: "turn left"}}}); !ok || err != nil {
		t.Fatalf("steer: %v %v", ok, err)
	}
	wait()
	wait = begin(t, c, store, sid, "wait")
	if err := c.Cancel(ctx, &acp.CancelNotification{SessionID: sid}); err != nil {
		t.Fatal(err)
	}
	wait()
	if err := c.Call(ctx, ContextMethod, map[string]any{"sessionId": sid}, &struct{}{}); err != nil {
		t.Fatal(err)
	}
	if _, err := c.CloseSession(ctx, &acp.CloseSessionRequest{SessionID: sid}); err != nil {
		t.Fatal(err)
	}

	c2 := start(t, store)
	if _, err := c2.LoadSession(ctx, &acp.LoadSessionRequest{SessionID: sid, Cwd: "/work"}); err != nil {
		t.Fatal(err)
	}
	first := strings.SplitN(c2.texts(sid)[1], ":", 3)[1] // the first agent message's id
	if _, err := c2.ForkSession(ctx, &acp.ForkSessionRequest{SessionID: sid, Cwd: "/work",
		Meta: harness.ForkAt(&acp.InitializeResponse{AgentInfo: &acp.Implementation{Name: AgentName}})(first)}); err != nil {
		t.Fatal(err)
	}
	if _, err := c2.ForkSession(ctx, &acp.ForkSessionRequest{SessionID: sid, Cwd: "/work"}); err != nil {
		t.Fatal(err)
	}

	got := ops.lines()
	want := []string{
		`{"id":"op_X","op":{"StartSession":{"cwd":"/work"}}}`,
		`{"id":"op_X","op":"ContextReport"}`,
		`{"id":"op_X","op":{"UserInput":"hello"}}`,
		`{"id":"op_X","op":{"UserInput":"please write"}}`,
		`{"id":"op_X","op":{"ApprovalResponse":{"responses":[{"tool_use_id":"call_w","decision":"Accept"}],"turn_id":"op_X"}}}`,
		`{"id":"op_X","op":{"UpdateSession":{"model":{"effort":"high","id":"m1"}}}}`,
		`{"id":"op_X","op":"ContextReport"}`,
		`{"id":"op_X","op":{"UpdateSession":{"model":{"effort":"","id":"m1"}}}}`,
		`{"id":"op_X","op":"ContextReport"}`,
		`{"id":"op_X","op":{"UpdateSession":{"model":{"effort":"max","id":"m1"}}}}`,
		`{"id":"op_X","op":"ContextReport"}`,
		`{"id":"op_X","op":{"UpdateSession":{"permission_mode":"auto"}}}`,
		`{"id":"op_X","op":{"UpdateSession":{"model":{"id":"o1"},"provider":"other"}}}`,
		`{"id":"op_X","op":"ContextReport"}`,
		`{"id":"op_X","op":{"UpdateSession":{"model":{"id":"o1"}}}}`,
		`{"id":"op_X","op":"ContextReport"}`,
		`{"id":"op_X","op":{"UpdateSession":{"model":{"id":"m1"},"provider":"fake"}}}`,
		`{"id":"op_X","op":"ContextReport"}`,
		`{"id":"op_X","op":{"UpdateSession":{"model":{"id":"m2"}}}}`,
		`{"id":"op_X","op":"ContextReport"}`,
		`{"id":"op_X","op":{"UserInput":"ask me"}}`,
		`{"id":"op_X","op":{"QuestionResponse":{"reply":{"Answered":[{"note":"and green","selected":["Blue"]}]},"tool_use_id":"call_q","turn_id":"op_X"}}}`,
		`{"id":"op_X","op":{"UserInput":"ask again"}}`,
		`{"id":"op_X","op":{"QuestionResponse":{"reply":{"Answered":[{"selected":["Red"]}]},"tool_use_id":"call_q","turn_id":"op_X"}}}`,
		`{"id":"op_X","op":{"UserInput":"ask once more"}}`,
		`{"id":"op_X","op":{"QuestionResponse":{"reply":"Dismissed","tool_use_id":"call_q","turn_id":"op_X"}}}`,
		`{"id":"op_X","op":{"Compact":{}}}`,
		`{"id":"op_X","op":{"Compact":{"instructions":"keep dates"}}}`,
		`{"id":"op_X","op":{"SlashCommand":{"args":"src","name":"review"}}}`,
		`{"id":"op_X","op":{"SlashCommand":{"args":"","name":"review"}}}`,
		`{"id":"op_X","op":{"UserInput":"wait"}}`,
		`{"id":"op_X","op":{"Steer":"turn left"}}`,
		`{"id":"op_X","op":{"UserInput":"wait"}}`,
		`{"id":"op_X","op":"Interrupt"}`,
		`{"id":"op_X","op":"ContextReport"}`,
		`{"id":"op_X","op":"Shutdown"}`,
		`{"id":"op_X","op":{"ResumeSession":{"session_id":"ses_X","unattended":false}}}`,
		`{"id":"op_X","op":"ContextReport"}`,
		`{"id":"op_X","op":{"ForkSession":{"at":"op_X"}}}`,
		`{"id":"op_X","op":{"ResumeSession":{"session_id":"ses_X","unattended":false}}}`,
		`{"id":"op_X","op":"ContextReport"}`,
		`{"id":"op_X","op":{"ForkSession":{}}}`,
		`{"id":"op_X","op":{"ResumeSession":{"session_id":"ses_X","unattended":false}}}`,
		`{"id":"op_X","op":"ContextReport"}`,
	}
	if strings.Join(got, "\n") != strings.Join(want, "\n") {
		t.Errorf("ops:\n%s\nwant:\n%s", strings.Join(got, "\n"), strings.Join(want, "\n"))
	}
}

// The bridge's _meta, as the daemon reads it.
func TestMetaOnTheWire(t *testing.T) {
	if got := testcheck.JSON(t, usageUpdate(1, 2, "m1").UsageUpdate.Meta); got != `{"ante":{"model":"m1"}}` {
		t.Errorf("usage meta %s", got)
	}
	if got := testcheck.JSON(t, harness.ForkAt(&acp.InitializeResponse{AgentInfo: &acp.Implementation{Name: AgentName}})("op_1.0")); got != `{"ante":{"afterMessage":"op_1.0"}}` {
		t.Errorf("fork meta %s", got)
	}
	w := &wire{}
	c, _ := startOn(t, &antetest.Store{Home: t.TempDir()}, w)
	s, err := c.NewSession(t.Context(), &acp.NewSessionRequest{Cwd: "/work"})
	if err != nil {
		t.Fatal(err)
	}
	prompt(t, c, s.SessionID, "subagent")
	metas := map[string]bool{}
	for _, m := range regexp.MustCompile(`"_meta":\{"ante":\{[^}]*\}\}`).FindAllString(w.b.String(), -1) {
		metas[m] = true
	}
	for _, want := range []string{
		`"_meta":{"ante":{"parentToolUseId":"","toolName":"Agent"}}`,
		`"_meta":{"ante":{"parentToolUseId":"call_a","toolName":"Read"}}`,
		`"_meta":{"ante":{"model":"m1"}}`,
	} {
		if !metas[want] {
			t.Errorf("no %s in %v", want, metas)
		}
	}
}
