package freehand

import (
	"context"
	"errors"
	"fmt"
	"io"
	"slices"
	"strings"
	"sync"
	"time"

	acp "github.com/afrase/acp-go/unstable"

	"github.com/afrase/nushi/internal/agentproc"
	"github.com/afrase/nushi/internal/model"
)

const (
	modelsCacheTTL  = 30 * time.Second
	modelsWaitLimit = 5 * time.Second
	stopChildGrace  = 5 * time.Second
)

// Config is what the bridge needs to proxy `freehand acp` and serve
// model/effort config options.
type Config struct {
	Home       string
	StartChild func(acp.Client) (*acp.AgentConn, error)
	ListModels func(context.Context) ([]modelEntry, error)
	Problem    error
}

type openSession struct {
	mu             sync.Mutex
	cwd            string
	nativeConfig   bool
	busy           bool
	configuring    bool
	suppressReplay bool
}

// bridge is Nushi's ACP wrapper for Freehand (`nushid freehand-acp`):
// it proxies ACP v1 to `freehand acp` and adds `model` and
// `reasoning_effort` config options while `freehand acp` lacks them.
type bridge struct {
	acp.UnimplementedAgent
	cfg    Config
	client *acp.ClientConn
	ctx    context.Context //nolint:containedctx // ends with the client's connection

	childMu sync.Mutex
	child   *acp.AgentConn

	modelsMu      sync.Mutex
	models        []modelEntry
	modelsAt      time.Time
	modelsDone    chan struct{} // closed when an in-flight fetch ends
	modelsWarned  bool
	modelsFetched bool

	mu       sync.Mutex
	sessions map[string]*openSession
	closed   bool
}

// Serve runs the bridge on r and w until the client disconnects or the
// child `freehand acp` exits.
func Serve(r io.Reader, w io.Writer, cfg Config) {
	ctx, cancel := context.WithCancel(context.Background())
	defer cancel()
	b := &bridge{cfg: cfg, ctx: ctx, sessions: map[string]*openSession{}}
	conn := acp.NewClientConn(
		r, w,
		func(c *acp.ClientConn) acp.Agent {
			b.client = c
			return b
		},
		acp.WithWriteLimit(model.MaxAgentMessage),
		acp.WithReadLimit(agentproc.MaxRead),
	)
	<-conn.Done()
	cancel()
	b.mu.Lock()
	b.closed = true
	b.mu.Unlock()
	b.closeChild()
}

func (b *bridge) closeChild() {
	b.childMu.Lock()
	child := b.child
	b.child = nil
	b.childMu.Unlock()
	if child == nil {
		return
	}
	stopCtx, cancel := context.WithTimeout(context.Background(), stopChildGrace)
	defer cancel()
	if err := child.Shutdown(stopCtx); err != nil {
		_ = child.Close()
	}
}

func (b *bridge) childConn() (*acp.AgentConn, error) {
	b.childMu.Lock()
	defer b.childMu.Unlock()
	if b.child != nil {
		return b.child, nil
	}
	if b.cfg.Problem != nil {
		return nil, b.cfg.Problem
	}
	if b.cfg.StartChild == nil {
		return nil, errors.New("freehand-acp: child launcher not configured")
	}
	cc := &childClient{b: b}
	child, err := b.cfg.StartChild(cc)
	if err != nil {
		return nil, err
	}
	b.child = child
	go func() {
		<-child.Done()
		b.mu.Lock()
		closed := b.closed
		b.mu.Unlock()
		if !closed && b.client != nil {
			_ = b.client.Close()
		}
	}()
	return child, nil
}

func (b *bridge) Initialize(ctx context.Context, req *acp.InitializeRequest) (*acp.InitializeResponse, error) {
	child, err := b.childConn()
	if err != nil {
		return nil, err
	}
	b.warmModels()
	return child.Initialize(ctx, req)
}

func (b *bridge) NewSession(ctx context.Context, req *acp.NewSessionRequest) (*acp.NewSessionResponse, error) {
	child, err := b.childConn()
	if err != nil {
		return nil, err
	}
	resp, err := child.NewSession(ctx, req)
	if err != nil {
		return nil, err
	}
	sid := string(resp.SessionID)
	native := len(resp.ConfigOptions) > 0
	if !native {
		resp.ConfigOptions = b.buildOptions(ctx, sid)
	}
	b.mu.Lock()
	b.sessions[sid] = &openSession{cwd: req.Cwd, nativeConfig: native}
	b.mu.Unlock()
	return resp, nil
}

func (b *bridge) LoadSession(ctx context.Context, req *acp.LoadSessionRequest) (*acp.LoadSessionResponse, error) {
	child, err := b.childConn()
	if err != nil {
		return nil, err
	}
	resp, err := child.LoadSession(ctx, req)
	if err != nil {
		return nil, err
	}
	sid := string(req.SessionID)
	native := len(resp.ConfigOptions) > 0
	if !native {
		resp.ConfigOptions = b.buildOptions(ctx, sid)
	}
	b.mu.Lock()
	b.sessions[sid] = &openSession{cwd: req.Cwd, nativeConfig: native}
	b.mu.Unlock()
	return resp, nil
}

func (b *bridge) Prompt(ctx context.Context, req *acp.PromptRequest) (*acp.PromptResponse, error) {
	child, err := b.childConn()
	if err != nil {
		return nil, err
	}
	s := b.getSession(string(req.SessionID))
	if s != nil {
		s.mu.Lock()
		if s.configuring {
			s.mu.Unlock()
			return nil, &acp.Error{Code: -32000, Message: "Cannot start a prompt while updating session configuration."}
		}
		s.busy = true
		s.mu.Unlock()
		defer func() {
			s.mu.Lock()
			s.busy = false
			s.mu.Unlock()
		}()
	}
	return child.Prompt(ctx, req)
}

func (b *bridge) Cancel(ctx context.Context, n *acp.CancelNotification) error {
	child, err := b.childConn()
	if err != nil {
		return err
	}
	return child.Cancel(ctx, n)
}

func (b *bridge) SetSessionConfigOption(ctx context.Context, req *acp.SetSessionConfigOptionRequest) (*acp.SetSessionConfigOptionResponse, error) {
	child, err := b.childConn()
	if err != nil {
		return nil, err
	}
	sid := string(req.SessionID)
	s := b.getSession(sid)
	if s == nil {
		return nil, &acp.Error{Code: acp.ErrorCodeInvalidParams, Message: "Unknown sessionId; create or load the session first."}
	}
	if s.nativeConfig {
		return child.SetSessionConfigOption(ctx, req)
	}
	if req.ValueID == nil {
		return nil, &acp.Error{Code: acp.ErrorCodeInvalidParams, Message: "value must be a string."}
	}
	key := string(req.ConfigID)
	value := strings.TrimSpace(string(req.ValueID.Value))
	if value == "" || (key != "model" && key != "reasoning_effort") {
		return nil, &acp.Error{Code: acp.ErrorCodeInvalidParams, Message: fmt.Sprintf("unsupported config option %q", key)}
	}
	if err := validateSessionID(sid); err != nil {
		return nil, &acp.Error{Code: acp.ErrorCodeInvalidParams, Message: "Invalid sessionId."}
	}

	s.mu.Lock()
	if s.busy || s.configuring {
		s.mu.Unlock()
		return nil, &acp.Error{Code: -32000, Message: "Cannot change model or effort while a prompt is running."}
	}
	s.configuring = true
	cwd := s.cwd
	s.mu.Unlock()
	defer func() {
		s.mu.Lock()
		s.configuring = false
		s.mu.Unlock()
	}()

	file, prev, next, err := b.prepareSessionConfig(sid, key, value)
	if err != nil {
		return nil, err
	}
	defer file.close()
	if err := file.write(next); err != nil {
		return nil, fmt.Errorf("write session config: %w", err)
	}

	s.mu.Lock()
	s.suppressReplay = true
	s.mu.Unlock()
	_, loadErr := child.LoadSession(ctx, &acp.LoadSessionRequest{
		SessionID:  req.SessionID,
		Cwd:        cwd,
		MCPServers: []acp.MCPServer{},
	})
	s.mu.Lock()
	s.suppressReplay = false
	s.mu.Unlock()
	if loadErr != nil {
		_ = file.write(prev)
		return nil, loadErr
	}
	return &acp.SetSessionConfigOptionResponse{ConfigOptions: b.buildOptions(ctx, sid)}, nil
}

func (b *bridge) getSession(sid string) *openSession {
	b.mu.Lock()
	defer b.mu.Unlock()
	return b.sessions[sid]
}

func (b *bridge) warmModels() {
	if b.cfg.ListModels == nil {
		return
	}
	b.modelsMu.Lock()
	if b.modelsDone != nil || (b.modelsFetched && time.Since(b.modelsAt) < modelsCacheTTL) {
		b.modelsMu.Unlock()
		return
	}
	done := make(chan struct{})
	b.modelsDone = done
	b.modelsMu.Unlock()

	go func() {
		defer close(done)
		models, err := b.cfg.ListModels(b.ctx)
		b.modelsMu.Lock()
		b.modelsDone = nil
		b.modelsAt = time.Now()
		b.modelsFetched = true
		if err != nil {
			if !b.modelsWarned {
				b.modelsWarned = true
				warnf("could not list models: %v", err)
			}
			b.modelsMu.Unlock()
			return
		}
		changed := !slices.Equal(b.models, models)
		b.models = models
		b.modelsWarned = false
		b.modelsMu.Unlock()
		if changed {
			b.notifyOptions()
		}
	}()
}

func (b *bridge) discoveredModels(ctx context.Context) []modelEntry {
	b.warmModels()
	b.modelsMu.Lock()
	done := b.modelsDone
	cached := b.models
	b.modelsMu.Unlock()
	if len(cached) == 0 && done != nil {
		waitCtx, cancel := context.WithTimeout(ctx, modelsWaitLimit)
		defer cancel()
		select {
		case <-done:
		case <-waitCtx.Done():
		}
		b.modelsMu.Lock()
		cached = b.models
		b.modelsMu.Unlock()
	}
	return cached
}

func (b *bridge) notifyOptions() {
	b.mu.Lock()
	if b.closed || b.client == nil {
		b.mu.Unlock()
		return
	}
	var sids []string
	for sid, s := range b.sessions {
		if !s.nativeConfig {
			sids = append(sids, sid)
		}
	}
	b.mu.Unlock()
	for _, sid := range sids {
		if opts := b.buildOptions(b.ctx, sid); len(opts) > 0 {
			_ = b.client.SessionUpdate(b.ctx, &acp.SessionNotification{
				SessionID: acp.SessionID(sid),
				Update: acp.SessionUpdate{
					SessionUpdate:      "config_option_update",
					ConfigOptionUpdate: &acp.ConfigOptionUpdate{ConfigOptions: opts},
				},
			})
		}
	}
}

type childClient struct {
	acp.UnimplementedClient
	b *bridge
}

func (c *childClient) SessionUpdate(ctx context.Context, n *acp.SessionNotification) error {
	if s := c.b.getSession(string(n.SessionID)); s != nil {
		s.mu.Lock()
		suppress := s.suppressReplay
		s.mu.Unlock()
		if suppress {
			return nil
		}
	}
	if c.b.client == nil {
		return nil
	}
	return c.b.client.SessionUpdate(ctx, n)
}

func (c *childClient) RequestPermission(ctx context.Context, req *acp.RequestPermissionRequest) (*acp.RequestPermissionResponse, error) {
	if c.b.client == nil {
		return nil, errors.New("client disconnected")
	}
	return c.b.client.RequestPermission(ctx, req)
}

// CreateElicitation passes a form Freehand asks for on to Nushi, which
// said in initialize (passed on unchanged) that it answers forms.
func (c *childClient) CreateElicitation(ctx context.Context, req *acp.CreateElicitationRequest) (*acp.CreateElicitationResponse, error) {
	if c.b.client == nil {
		return nil, errors.New("client disconnected")
	}
	return c.b.client.CreateElicitation(ctx, req)
}
