package freehand

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"os"
	"path/filepath"
	"slices"
	"sync"
	"testing"
	"time"

	acp "github.com/afrase/acp-go/unstable"
)

// fakeFreehand mimics `freehand acp` 0.1.3 over in-memory pipes, creating
// and reloading $FREEHAND_HOME/sessions/<sid>/config.json on disk.
type fakeFreehand struct {
	acp.UnimplementedAgent
	home     string
	client   *acp.ClientConn
	mu       sync.Mutex
	nextID   int
	loaded   map[string]map[string]any
	replays  int
	failLoad error
	native   bool
	blockCh  chan struct{}
	inPrompt chan struct{}
	// ask, when set, is asked of the client during a prompt, and its
	// answer kept in answer.
	ask    *acp.CreateElicitationRequest
	answer *acp.CreateElicitationResponse
	// cancelled gets each session a session/cancel names, when set.
	cancelled chan acp.SessionID
}

func (f *fakeFreehand) Cancel(_ context.Context, n *acp.CancelNotification) error {
	if f.cancelled != nil {
		f.cancelled <- n.SessionID
	}
	return nil
}

func newFakeFreehand(home string) *fakeFreehand {
	return &fakeFreehand{home: home, loaded: map[string]map[string]any{}}
}

func (f *fakeFreehand) Initialize(_ context.Context, _ *acp.InitializeRequest) (*acp.InitializeResponse, error) {
	return &acp.InitializeResponse{
		ProtocolVersion: 1,
		AgentInfo:       &acp.Implementation{Name: "freehand", Version: "0.1.3"},
		AgentCapabilities: &acp.AgentCapabilities{
			LoadSession: true,
		},
	}, nil
}

func (f *fakeFreehand) NewSession(_ context.Context, req *acp.NewSessionRequest) (*acp.NewSessionResponse, error) {
	f.mu.Lock()
	f.nextID++
	sid := fmt.Sprintf("20261208-000001-a1b2c%d", f.nextID)
	f.mu.Unlock()
	dir := filepath.Join(f.home, "sessions", sid)
	if err := os.MkdirAll(dir, 0o700); err != nil {
		return nil, err
	}
	cfg := map[string]any{
		"provider":         "openai-responses",
		"model":            "meadow-1",
		"reasoning_effort": "high",
		"api_base":         "https://api.openai.com/v1",
		"workdir":          req.Cwd,
	}
	raw, _ := json.Marshal(cfg)
	if err := os.WriteFile(filepath.Join(dir, "config.json"), raw, 0o600); err != nil {
		return nil, err
	}
	f.mu.Lock()
	f.loaded[sid] = cfg
	f.mu.Unlock()
	resp := &acp.NewSessionResponse{SessionID: acp.SessionID(sid)}
	if f.native {
		resp.ConfigOptions = []acp.SessionConfigOption{{
			ID: "model", Name: "Model", Category: acp.SessionConfigOptionCategoryModel, Type: "select",
			Select: &acp.SessionConfigSelect{
				CurrentValue: "native-1",
				Options:      acp.SessionConfigSelectOptions{Ungrouped: []acp.SessionConfigSelectOption{{Value: "native-1", Name: "Native 1"}}},
			},
		}}
	}
	return resp, nil
}

func (f *fakeFreehand) LoadSession(ctx context.Context, req *acp.LoadSessionRequest) (*acp.LoadSessionResponse, error) {
	f.mu.Lock()
	fail := f.failLoad
	f.mu.Unlock()
	if fail != nil {
		return nil, fail
	}
	sid := string(req.SessionID)
	raw, err := os.ReadFile(filepath.Join(f.home, "sessions", sid, "config.json"))
	if err != nil {
		return nil, &acp.Error{Code: acp.ErrorCodeInvalidParams, Message: "Session not found."}
	}
	var cfg map[string]any
	if err := json.Unmarshal(raw, &cfg); err != nil {
		return nil, err
	}
	f.mu.Lock()
	f.loaded[sid] = cfg
	f.replays++
	f.mu.Unlock()
	// Emit a replayed message chunk as real `freehand acp` does on session/load.
	_ = f.client.SessionUpdate(ctx, &acp.SessionNotification{
		SessionID: req.SessionID,
		Update: acp.SessionUpdate{
			SessionUpdate: "agent_message_chunk",
			AgentMessageChunk: &acp.ContentChunk{
				Content: acp.ContentBlock{Type: "text", Text: &acp.TextContent{Text: "replayed"}},
			},
		},
	})
	return &acp.LoadSessionResponse{}, nil
}

func (f *fakeFreehand) SetSessionConfigOption(_ context.Context, req *acp.SetSessionConfigOptionRequest) (*acp.SetSessionConfigOptionResponse, error) {
	val := ""
	if req.ValueID != nil {
		val = string(req.ValueID.Value)
	}
	return &acp.SetSessionConfigOptionResponse{
		ConfigOptions: []acp.SessionConfigOption{{
			ID: req.ConfigID, Name: "Model", Category: acp.SessionConfigOptionCategoryModel, Type: "select",
			Select: &acp.SessionConfigSelect{
				CurrentValue: acp.SessionConfigValueID(val),
				Options:      acp.SessionConfigSelectOptions{Ungrouped: []acp.SessionConfigSelectOption{{Value: acp.SessionConfigValueID(val), Name: val}}},
			},
		}},
	}, nil
}

func (f *fakeFreehand) Prompt(ctx context.Context, _ *acp.PromptRequest) (*acp.PromptResponse, error) {
	if f.ask != nil {
		answer, err := f.client.CreateElicitation(ctx, f.ask)
		if err != nil {
			return nil, err
		}
		f.mu.Lock()
		f.answer = answer
		f.mu.Unlock()
	}
	if f.inPrompt != nil {
		close(f.inPrompt)
	}
	if f.blockCh != nil {
		<-f.blockCh
	}
	return &acp.PromptResponse{StopReason: acp.StopReasonEndTurn}, nil
}

type recordingClient struct {
	acp.UnimplementedClient
	mu      sync.Mutex
	updates []acp.SessionUpdate
	asked   []string // the messages of the forms asked
}

// CreateElicitation answers every form as Nushi's question card would,
// accepted with one field.
func (r *recordingClient) CreateElicitation(_ context.Context, req *acp.CreateElicitationRequest) (*acp.CreateElicitationResponse, error) {
	r.mu.Lock()
	r.asked = append(r.asked, req.Message)
	r.mu.Unlock()
	return &acp.CreateElicitationResponse{Accept: &acp.ElicitationAcceptAction{
		Content: map[string]acp.ElicitationContentValue{"color": {String: new("teal")}},
	}}, nil
}

func (r *recordingClient) SessionUpdate(_ context.Context, n *acp.SessionNotification) error {
	r.mu.Lock()
	r.updates = append(r.updates, n.Update)
	r.mu.Unlock()
	return nil
}

func (r *recordingClient) count() int {
	r.mu.Lock()
	defer r.mu.Unlock()
	return len(r.updates)
}

func startBridgeTest(t *testing.T, home string, fake *fakeFreehand, list func(context.Context) ([]modelEntry, error)) (*acp.AgentConn, *recordingClient) {
	t.Helper()
	conn, rec, _ := startBridge(t, home, fake, list)
	return conn, rec
}

// startBridge is startBridgeTest that also gives what is closed once
// Serve has returned.
func startBridge(t *testing.T, home string, fake *fakeFreehand, list func(context.Context) ([]modelEntry, error)) (*acp.AgentConn, *recordingClient, <-chan struct{}) {
	t.Helper()
	cToBReader, cToBWriter := io.Pipe()
	bToCReader, bToCWriter := io.Pipe()
	done := make(chan struct{})
	go func() {
		defer close(done)
		Serve(cToBReader, bToCWriter, Config{
			Home:       home,
			ListModels: list,
			StartChild: func(client acp.Client) (*acp.AgentConn, error) {
				bToFReader, bToFWriter := io.Pipe()
				fToBReader, fToBWriter := io.Pipe()
				fc := acp.NewClientConn(bToFReader, fToBWriter, func(c *acp.ClientConn) acp.Agent {
					fake.client = c
					return fake
				})
				ac := acp.NewAgentConn(fToBReader, bToFWriter, func(*acp.AgentConn) acp.Client { return client })
				t.Cleanup(func() {
					_ = ac.Close()
					_ = fc.Close()
					_ = bToFWriter.Close()
					_ = fToBWriter.Close()
				})
				return ac, nil
			},
		})
	}()
	rec := &recordingClient{}
	conn := acp.NewAgentConn(bToCReader, cToBWriter, func(*acp.AgentConn) acp.Client { return rec })
	t.Cleanup(func() {
		_ = conn.Close()
		_ = cToBWriter.Close()
		_ = bToCWriter.Close()
		<-done
	})
	return conn, rec, done
}

func TestBridgeOffersAndSwitchesModelAndEffort(t *testing.T) {
	home := t.TempDir()
	cacheJSON := `{"models":{"meadow-2":{"display_name":"Meadow Two","context_window":256000}},"efforts":{"openai":{"meadow-1":"low medium high","meadow-2":"low medium"}}}`
	if err := os.WriteFile(filepath.Join(home, "models.json"), []byte(cacheJSON), 0o600); err != nil {
		t.Fatal(err)
	}
	fake := newFakeFreehand(home)
	conn, rec := startBridgeTest(t, home, fake, func(context.Context) ([]modelEntry, error) {
		return []modelEntry{
			{ID: "meadow-1", Name: "Meadow One"},
			{ID: "meadow-2", Name: "Meadow Two"},
		}, nil
	})
	ctx := context.Background()
	if _, err := conn.Initialize(ctx, &acp.InitializeRequest{ProtocolVersion: 1}); err != nil {
		t.Fatal(err)
	}
	ns, err := conn.NewSession(ctx, &acp.NewSessionRequest{Cwd: t.TempDir(), MCPServers: []acp.MCPServer{}})
	if err != nil {
		t.Fatal(err)
	}
	if len(ns.ConfigOptions) != 2 || ns.ConfigOptions[0].ID != "model" || ns.ConfigOptions[0].Select.CurrentValue != "meadow-1" {
		t.Fatalf("new session configOptions = %+v", ns.ConfigOptions)
	}
	if ns.ConfigOptions[1].ID != "reasoning_effort" || ns.ConfigOptions[1].Select.CurrentValue != "high" {
		t.Fatalf("effort option = %+v", ns.ConfigOptions[1])
	}

	// Switch to meadow-2: effort ("high") should fit down to "medium", context_window to 256000,
	// and the reload's replayed update must be suppressed.
	setResp, err := conn.SetSessionConfigOption(ctx, &acp.SetSessionConfigOptionRequest{
		SessionID: ns.SessionID,
		ConfigID:  "model",
		ValueID:   &acp.SetSessionConfigOptionRequestValueID{Value: "meadow-2"},
	})
	if err != nil {
		t.Fatal(err)
	}
	if setResp.ConfigOptions[0].Select.CurrentValue != "meadow-2" {
		t.Errorf("model = %q, want meadow-2", setResp.ConfigOptions[0].Select.CurrentValue)
	}
	if setResp.ConfigOptions[1].Select.CurrentValue != "medium" {
		t.Errorf("fitted effort = %q, want medium", setResp.ConfigOptions[1].Select.CurrentValue)
	}
	if rec.count() != 0 {
		t.Errorf("reload replay leaked %d update(s) to client", rec.count())
	}
	fake.mu.Lock()
	loaded := fake.loaded[string(ns.SessionID)]
	fake.mu.Unlock()
	if loaded["model"] != "meadow-2" || loaded["reasoning_effort"] != "medium" || loaded["context_window"] != float64(256000) {
		t.Errorf("reloaded child config = %+v", loaded)
	}

	// Switch effort to low.
	setResp, err = conn.SetSessionConfigOption(ctx, &acp.SetSessionConfigOptionRequest{
		SessionID: ns.SessionID,
		ConfigID:  "reasoning_effort",
		ValueID:   &acp.SetSessionConfigOptionRequestValueID{Value: "low"},
	})
	if err != nil {
		t.Fatal(err)
	}
	if setResp.ConfigOptions[1].Select.CurrentValue != "low" {
		t.Errorf("effort = %q, want low", setResp.ConfigOptions[1].Select.CurrentValue)
	}
}

func TestBridgeRefusesConfigDuringPromptAndRollsBackOnReloadFailure(t *testing.T) {
	home := t.TempDir()
	fake := newFakeFreehand(home)
	fake.blockCh = make(chan struct{})
	fake.inPrompt = make(chan struct{})
	conn, _ := startBridgeTest(t, home, fake, func(context.Context) ([]modelEntry, error) {
		return []modelEntry{{ID: "meadow-1", Name: "Meadow 1"}, {ID: "meadow-2", Name: "Meadow 2"}}, nil
	})
	ctx := context.Background()
	if _, err := conn.Initialize(ctx, &acp.InitializeRequest{ProtocolVersion: 1}); err != nil {
		t.Fatal(err)
	}
	ns, err := conn.NewSession(ctx, &acp.NewSessionRequest{Cwd: t.TempDir(), MCPServers: []acp.MCPServer{}})
	if err != nil {
		t.Fatal(err)
	}
	promptDone := make(chan error, 1)
	go func() {
		_, err := conn.Prompt(ctx, &acp.PromptRequest{
			SessionID: ns.SessionID,
			Prompt:    []acp.ContentBlock{{Type: "text", Text: &acp.TextContent{Text: "hi"}}},
		})
		promptDone <- err
	}()
	<-fake.inPrompt
	if _, err := conn.SetSessionConfigOption(ctx, &acp.SetSessionConfigOptionRequest{
		SessionID: ns.SessionID,
		ConfigID:  "model",
		ValueID:   &acp.SetSessionConfigOptionRequestValueID{Value: "meadow-2"},
	}); err == nil {
		t.Fatal("expected error changing model mid-prompt")
	}
	close(fake.blockCh)
	if err := <-promptDone; err != nil {
		t.Fatal(err)
	}

	// If child session/load fails, config.json must roll back to meadow-1.
	fake.mu.Lock()
	fake.failLoad = errors.New("reload failed")
	fake.mu.Unlock()
	if _, err := conn.SetSessionConfigOption(ctx, &acp.SetSessionConfigOptionRequest{
		SessionID: ns.SessionID,
		ConfigID:  "model",
		ValueID:   &acp.SetSessionConfigOptionRequestValueID{Value: "meadow-2"},
	}); err == nil {
		t.Fatal("expected error when child reload fails")
	}
	raw, err := os.ReadFile(filepath.Join(home, "sessions", string(ns.SessionID), "config.json"))
	if err != nil {
		t.Fatal(err)
	}
	var cfg map[string]any
	if err := json.Unmarshal(raw, &cfg); err != nil || cfg["model"] != "meadow-1" {
		t.Errorf("config not rolled back: %s", raw)
	}
}

func TestBridgePassesThroughNativeConfigOptions(t *testing.T) {
	home := t.TempDir()
	fake := newFakeFreehand(home)
	fake.native = true
	conn, _ := startBridgeTest(t, home, fake, nil)
	ctx := context.Background()
	if _, err := conn.Initialize(ctx, &acp.InitializeRequest{ProtocolVersion: 1}); err != nil {
		t.Fatal(err)
	}
	ns, err := conn.NewSession(ctx, &acp.NewSessionRequest{Cwd: t.TempDir(), MCPServers: []acp.MCPServer{}})
	if err != nil {
		t.Fatal(err)
	}
	if len(ns.ConfigOptions) != 1 || ns.ConfigOptions[0].Select.CurrentValue != "native-1" {
		t.Fatalf("expected native configOptions untouched, got %+v", ns.ConfigOptions)
	}
	resp, err := conn.SetSessionConfigOption(ctx, &acp.SetSessionConfigOptionRequest{
		SessionID: ns.SessionID,
		ConfigID:  "model",
		ValueID:   &acp.SetSessionConfigOptionRequestValueID{Value: "native-2"},
	})
	if err != nil {
		t.Fatal(err)
	}
	if resp.ConfigOptions[0].Select.CurrentValue != "native-2" {
		t.Errorf("native passthrough got %q, want native-2", resp.ConfigOptions[0].Select.CurrentValue)
	}
}

// Nushi's initialize says it answers forms, and the bridge passes that
// on to Freehand unchanged, so a form Freehand asks for reaches Nushi
// and its answer comes back, not a method-not-found.
func TestBridgePassesFormsThrough(t *testing.T) {
	home := t.TempDir()
	fake := newFakeFreehand(home)
	fake.ask = &acp.CreateElicitationRequest{
		Message: "Which color?",
		Form:    &acp.ElicitationFormMode{SessionID: "20261208-000001-a1b2c1"},
	}
	conn, rec := startBridgeTest(t, home, fake, nil)
	ctx := t.Context()
	if _, err := conn.Initialize(ctx, &acp.InitializeRequest{
		ProtocolVersion:    1,
		ClientCapabilities: &acp.ClientCapabilities{Elicitation: &acp.ElicitationCapabilities{Form: &acp.ElicitationFormCapabilities{}}},
	}); err != nil {
		t.Fatal(err)
	}
	ns, err := conn.NewSession(ctx, &acp.NewSessionRequest{Cwd: t.TempDir(), MCPServers: []acp.MCPServer{}})
	if err != nil {
		t.Fatal(err)
	}
	if _, err := conn.Prompt(ctx, &acp.PromptRequest{
		SessionID: ns.SessionID,
		Prompt:    []acp.ContentBlock{{Type: "text", Text: &acp.TextContent{Text: "pick one"}}},
	}); err != nil {
		t.Fatal(err)
	}
	rec.mu.Lock()
	asked := slices.Clone(rec.asked)
	rec.mu.Unlock()
	fake.mu.Lock()
	answer := fake.answer
	fake.mu.Unlock()
	if !slices.Equal(asked, []string{"Which color?"}) {
		t.Errorf("Nushi was asked %q", asked)
	}
	if answer == nil || answer.Accept == nil || *answer.Accept.Content["color"].String != "teal" {
		t.Errorf("Freehand got %+v", answer)
	}
}

// within fails the test unless ch is closed, or sends, within 10 s: a
// bound on a hang, not a wait the test leans on.
func within[T any](t *testing.T, ch <-chan T, what string) T {
	t.Helper()
	select {
	case v := <-ch:
		return v
	case <-time.After(10 * time.Second):
		t.Fatalf("no %s", what)
		var zero T
		return zero
	}
}

// startedBridge is a bridge on a fake Freehand, initialized, so the
// fake runs and fake.client is its connection to the bridge.
func startedBridge(t *testing.T, fake *fakeFreehand) (*acp.AgentConn, <-chan struct{}) {
	t.Helper()
	conn, _, served := startBridge(t, t.TempDir(), fake, nil)
	if _, err := conn.Initialize(t.Context(), &acp.InitializeRequest{ProtocolVersion: 1}); err != nil {
		t.Fatal(err)
	}
	return conn, served
}

// A session/cancel from Nushi reaches Freehand, naming the session.
func TestBridgePassesCancelThrough(t *testing.T) {
	fake := newFakeFreehand(t.TempDir())
	fake.cancelled = make(chan acp.SessionID, 1)
	conn, _ := startedBridge(t, fake)
	if err := conn.Cancel(t.Context(), &acp.CancelNotification{SessionID: "20261208-000001-a1b2c1"}); err != nil {
		t.Fatal(err)
	}
	if got := within(t, fake.cancelled, "cancel at Freehand"); got != "20261208-000001-a1b2c1" {
		t.Errorf("Freehand cancelled %q", got)
	}
}

// Freehand gone (its connection ended, as when `freehand acp` exits),
// the bridge closes Nushi's connection and Serve returns, so the chat
// sees its agent end rather than wait on a bridge with nothing behind
// it.
func TestBridgeEndsWhenFreehandExits(t *testing.T) {
	fake := newFakeFreehand(t.TempDir())
	conn, served := startedBridge(t, fake)
	_ = fake.client.Close()
	within(t, conn.Done(), "end of Nushi's connection")
	within(t, served, "return from Serve")
}

// Nushi gone (the bridge's input ended), Serve shuts Freehand down,
// ending its connection (its input closed, as Freehand takes for the
// end), and returns.
func TestBridgeShutsFreehandDownWhenNushiGoes(t *testing.T) {
	fake := newFakeFreehand(t.TempDir())
	conn, served := startedBridge(t, fake)
	_ = conn.Close()
	within(t, served, "return from Serve")
	within(t, fake.client.Done(), "end of Freehand's connection")
}
