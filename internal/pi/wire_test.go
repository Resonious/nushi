package pi

import (
	"bytes"
	"io"
	"regexp"
	"slices"
	"strings"
	"sync"
	"testing"

	acp "github.com/afrase/acp-go/unstable"

	"github.com/afrase/nushi/internal/pi/pitest"
	"github.com/afrase/nushi/internal/testcheck"
)

// lockedLines keeps the lines written to it.
type lockedLines struct {
	mu sync.Mutex
	b  bytes.Buffer
}

func (l *lockedLines) Write(p []byte) (int, error) {
	l.mu.Lock()
	defer l.mu.Unlock()
	return l.b.Write(p)
}

// piIDs are the ids in a command that differ each run: its own, and the
// entry a fork starts from.
var piIDs = regexp.MustCompile(`"(id|entryId)":"[^"]*"`)

// distinct are the lines written, their ids made "X", sorted, each once:
// pi's processes and a session's own calls (its commands, its state, its
// usage) run side by side, so neither their order nor how often each
// runs is the bytes'.
func (l *lockedLines) distinct() []string {
	l.mu.Lock()
	defer l.mu.Unlock()
	var out []string
	for line := range strings.Lines(l.b.String()) {
		out = append(out, piIDs.ReplaceAllString(strings.TrimSuffix(line, "\n"), `"${1}":"X"`))
	}
	slices.Sort(out)
	return slices.Compact(out)
}

// Every command the bridge writes pi, byte for byte but for the ids: pi
// reads them, so another field order, or an empty field written or left
// out, is another protocol.
func TestCommandsOnTheWire(t *testing.T) {
	ctx := t.Context()
	ops := &lockedLines{}
	store := &pitest.Store{Sessions: t.TempDir(), Waiting: make(chan string), Steered: make(chan string, 1), Ops: ops}
	c := start(t, store, io.Discard)
	cwd := t.TempDir()
	s := openNew(t, c, cwd)
	sid := s.SessionID
	prompt(t, c, sid, "hello")
	prompt(t, c, sid, "again")
	set := func(id, value string) {
		t.Helper()
		if _, err := c.SetSessionConfigOption(ctx, &acp.SetSessionConfigOptionRequest{SessionID: sid, ConfigID: acp.SessionConfigID(id),
			ValueID: &acp.SetSessionConfigOptionRequestValueID{Value: acp.SessionConfigValueID(value)}}); err != nil {
			t.Fatalf("set %s %q: %v", id, value, err)
		}
	}
	set("model", "fake/m2")
	set("thinking", "high")
	wait := begin(t, c, store, sid, "wait")
	if ok, err := c.Steer(ctx, sid, []acp.ContentBlock{{Type: "text", Text: &acp.TextContent{Text: "turn left"}}}); !ok || err != nil {
		t.Fatalf("steer = %v, %v", ok, err)
	}
	wait()
	<-store.Steered
	wait = begin(t, c, store, sid, "hold") // a steer left queued is cleared
	steered := make(chan bool)
	go func() {
		ok, _ := c.Steer(ctx, sid, []acp.ContentBlock{{Type: "text", Text: &acp.TextContent{Text: "later"}}})
		steered <- ok
	}()
	<-store.Steered
	testcheck.NoErr(t, c.Cancel(ctx, &acp.CancelNotification{SessionID: sid}))
	wait()
	<-steered
	prompt(t, c, sid, "/compact")
	prompt(t, c, sid, "/compact keep the notes")
	prompt(t, c, sid, "/name Notes")
	prompt(t, c, sid, "/ask")
	prompt(t, c, sid, "/confirm")
	yes := "Yes"
	c.mu.Lock()
	c.answer = &acp.CreateElicitationResponse{Accept: &acp.ElicitationAcceptAction{Content: map[string]acp.ElicitationContentValue{"answer": {String: &yes}}}}
	c.mu.Unlock()
	prompt(t, c, sid, "/confirm")
	c.mu.Lock()
	c.answer = &acp.CreateElicitationResponse{Decline: true}
	c.mu.Unlock()
	prompt(t, c, sid, "/ask")
	if _, err := (Harness{Pi}).Context(ctx, c.Call, string(sid)); err != nil {
		t.Fatal(err)
	}
	first := strings.Split(c.texts(sid)[0], ":")[1]
	if _, err := c.ForkSession(ctx, &acp.ForkSessionRequest{SessionID: sid, Cwd: cwd,
		Meta: Harness{Flavor: PiG}.ForkAt(&acp.InitializeResponse{AgentInfo: &acp.Implementation{Name: PiG.AgentName()}})(first)}); err != nil {
		t.Fatal(err)
	}
	if _, err := c.ForkSession(ctx, &acp.ForkSessionRequest{SessionID: sid, Cwd: cwd}); err != nil {
		t.Fatal(err)
	}
	c2 := start(t, store, io.Discard)
	if _, err := c2.LoadSession(ctx, &acp.LoadSessionRequest{SessionID: sid, Cwd: cwd}); err != nil {
		t.Fatal(err)
	}
	if u := c2.find(t, sid, "user_message_chunk", nil).UserMessageChunk; u == nil ||
		!regexp.MustCompile(`^\{"nushi.sent":"\d{4}-\d\d-\d\dT\d\d:\d\d:\d\d(\.\d+)?Z"\}$`).MatchString(testcheck.JSON(t, u.Meta)) {
		t.Errorf("a replayed message's meta: %+v", u)
	}
	if l, err := c2.ListSessions(ctx, &acp.ListSessionsRequest{Cwd: cwd}); err != nil || len(l.Sessions) != 1 ||
		!regexp.MustCompile(`^\{"messageCount":[1-9]\d*\}$`).MatchString(testcheck.JSON(t, l.Sessions[0].Meta)) {
		t.Errorf("list = %+v, %v", l, err)
	}
	if got := testcheck.JSON(t, Harness{Flavor: PiG}.ForkAt(&acp.InitializeResponse{AgentInfo: &acp.Implementation{Name: PiG.AgentName()}})("m1")); got != `{"pi":{"afterMessage":"m1"}}` {
		t.Errorf("fork meta %s", got)
	}

	got := ops.distinct()
	want := []string{
		`{"cancelled":true,"id":"X","type":"extension_ui_response"}`,
		`{"confirmed":false,"id":"X","type":"extension_ui_response"}`,
		`{"confirmed":true,"id":"X","type":"extension_ui_response"}`,
		`{"customInstructions":"keep the notes","id":"X","type":"compact"}`,
		`{"entryId":"X","id":"X","type":"fork"}`,
		`{"id":"X","images":null,"message":"/ask","type":"prompt"}`,
		`{"id":"X","images":null,"message":"/confirm","type":"prompt"}`,
		`{"id":"X","images":null,"message":"again","type":"prompt"}`,
		`{"id":"X","images":null,"message":"hello","type":"prompt"}`,
		`{"id":"X","images":null,"message":"hold","type":"prompt"}`,
		`{"id":"X","images":null,"message":"later","type":"steer"}`,
		`{"id":"X","images":null,"message":"turn left","type":"steer"}`,
		`{"id":"X","images":null,"message":"wait","type":"prompt"}`,
		`{"id":"X","level":"high","type":"set_thinking_level"}`,
		`{"id":"X","modelId":"m2","provider":"fake","type":"set_model"}`,
		`{"id":"X","name":"Notes","type":"set_session_name"}`,
		`{"id":"X","type":"abort"}`,
		`{"id":"X","type":"clear_queue"}`,
		`{"id":"X","type":"clone"}`,
		`{"id":"X","type":"compact"}`,
		`{"id":"X","type":"extension_ui_response","value":"Blue"}`,
		`{"id":"X","type":"get_available_models"}`,
		`{"id":"X","type":"get_available_thinking_levels"}`,
		`{"id":"X","type":"get_commands"}`,
		`{"id":"X","type":"get_entries"}`,
		`{"id":"X","type":"get_session_stats"}`,
		`{"id":"X","type":"get_state"}`,
	}
	if strings.Join(got, "\n") != strings.Join(want, "\n") {
		t.Errorf("commands:\n%s\nwant:\n%s", strings.Join(got, "\n"), strings.Join(want, "\n"))
	}
}
