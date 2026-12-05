package chats

import (
	"cmp"
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"log/slog"
	"slices"
	"strconv"
	"strings"
	"sync"
	"testing"
	"time"

	acp "github.com/afrase/acp-go/unstable"

	"github.com/afrase/nushi/internal/claude"
	"github.com/afrase/nushi/internal/model"
	"github.com/afrase/nushi/internal/testcheck"
)

var claudeHarness claude.Harness

// testHarness is Claude's harness, as main runs it, under a name of the
// test's and with none of Claude's other facts or the claude-only Gone, but
// for NamesSessions, left off on purpose: the fake never titles a session,
// so a worktree's branch is named after the first turn instead of waiting
// one more for a title (branch.go). Those a test wants it asks for. A test
// of another agent's shape uses a model.HarnessInfo, alone or in a struct
// with the fakes below, each of one capability.
type testHarness struct {
	claude.Harness
	Name, Title, Expires string
	ClientMCP            bool
	redelete             time.Duration // 0: Claude's
	once                 bool          // it deletes a session once
	gone                 bool          // Gone is Claude's, else it never says
	// read reads a background command's output, in Claude's place.
	read func(id, file string) (output, end, state string, err error)
}

func (h testHarness) Info() model.HarnessInfo {
	info := h.Harness.Info()
	out := model.HarnessInfo{Name: h.Name, Title: h.Title, Expires: h.Expires, ClientMCP: h.ClientMCP, SubagentSessions: info.SubagentSessions, Redelete: cmp.Or(h.redelete, info.Redelete),
		TellsUnfinished: info.TellsUnfinished,
		InitMeta:        info.InitMeta, SessionMeta: info.SessionMeta, UltracodeMeta: info.UltracodeMeta}
	if h.once {
		out.Redelete = 0
	}
	return out
}

func (h testHarness) Gone(err error) bool { return h.gone && h.Harness.Gone(err) }

func (h testHarness) ReadBackgroundCommand(id, file string) (output, end, state string, err error) {
	if h.read != nil {
		return h.read(id, file)
	}
	return h.Harness.ReadBackgroundCommand(id, file)
}

// StatBackgroundCommand fails where read stands for the file: each step
// then reads.
func (h testHarness) StatBackgroundCommand(id, file string) (int64, time.Time, error) {
	if h.read != nil {
		return 0, time.Time{}, errors.ErrUnsupported
	}
	return h.Harness.StatBackgroundCommand(id, file)
}

// Fakes of a capability each, to embed in a test's harness: a double with
// every method would have every capability.
type (
	openElsewhere func(ids []string) map[string]string
	forked        func(ids []string) map[string]bool
	historyGone   func(sid, folder string) bool
	messageTimes  func(sid, folder string) map[string]time.Time
)

func (f openElsewhere) OpenElsewhere(ids []string) map[string]string { return f(ids) }
func (f forked) Forked(ids []string) map[string]bool                 { return f(ids) }
func (f historyGone) HistoryGone(sid, folder string) bool            { return f(sid, folder) }
func (f messageTimes) MessageTimes(sid, folder string) map[string]time.Time {
	return f(sid, folder)
}

// testKind is a kind of h, for a chat a test makes itself.
func testKind(h Harness) *kind { return newKind(Kind{Harness: h}) }

// newService is New for a test: nothing remembered and no stored chats
// unless o says, and what it starts on its own ends with the test.
func newService(t *testing.T, kinds []Kind, o Options) *Service {
	t.Helper()
	if o.Remembered == nil {
		o.Remembered = &memModes{}
	}
	if o.Sessions == nil {
		o.Sessions = &memSessions{}
	}
	s := New(t.Context(), kinds, o)
	t.Cleanup(func() { // its loops end with the test, before anything a later cleanup puts back
		s.cancel()
		s.loops.Wait()
	})
	return s
}

// fakeAgent replies to each prompt with the given updates. Like Claude, it
// keeps each prompt and what it answered, which session/load replays, and
// its process can end (quit).
type fakeAgent struct {
	h        acp.Client
	mcp      []acp.MCPServer // the last session/new's
	newMeta  map[string]any  // and its _meta
	loadMeta map[string]any  // the last session/load's _meta
	updates  []acp.SessionUpdate
	session  acp.NewSessionResponse
	set      []string            // config changes asked for, as id=value
	setIn    []acp.SessionID     // the session of each of set
	setErr   error               // config changes fail with it
	setHook  func(acp.SessionID) // when set, runs as each config change reaches it
	prompt   []acp.ContentBlock
	usage    *acp.Usage // the prompt response's
	deleted  []acp.SessionID
	// deletes makes it able to delete sessions, failing with deleteErr.
	deletes   bool
	deleteErr error
	noLoad    bool // it can't reopen sessions
	noImages  bool // it takes no images in prompts
	// notReady is why it can't start now (Kind.Ready, by ready); nil: it can.
	notReady error
	// authMethods are the ways to sign it in that initialize advertises.
	authMethods []acp.AuthMethod
	pid         int // its process, for the processes below it (fakeProcesses); 0: unknown
	// lists makes it able to list sessions: listed, listPage at a time
	// (all at once for 0), the cursor being the next one's index.
	lists    bool
	listed   []acp.SessionInfo
	listPage int
	listed1  []acp.ListSessionsRequest // the list requests it had

	mu            sync.Mutex
	gate          chan struct{} // when set, a prompt's turn runs until it is closed
	cancelled     bool
	ignoreCancel  bool          // a cancel doesn't end the turn
	sendGate      chan struct{} // when set, writing a prompt waits until it is closed
	steerGate     chan struct{} // when set, steering waits until it is closed
	deleteGate    chan struct{} // when set, deleting a session waits until it is closed
	gatedDeletes  int           // deletes waiting at deleteGate now
	silentDeletes int           // it never answers this many deletes, the first ones
	loadGate      chan struct{} // when set, session/load waits until it is closed
	forkGate      chan struct{} // when set, session/fork waits until it is closed
	// stopGate, when set, keeps a stopped process running until it is
	// closed (it takes its time ending its sessions); a kill (Close) ends
	// it at once, unless unkillable.
	stopGate    chan struct{}
	unkillable  bool
	overlaps    int  // launches while the last process still ran
	forks       int  // sessions forked
	numberForks bool // each fork is fork<n>, not always fork1
	// entered, when set (buffered), gets a gate's name ("load", "fork",
	// "delete") as a call reaches it: a test waits for it, not a while.
	entered     chan string
	forkHook    func() // when set, runs as session/fork reaches it
	loadErr     error
	forkErr     error              // session/fork fails
	turnErr     error              // a prompt's turn fails
	lastWords   *acp.SessionUpdate // sent as it stops
	launches    int
	launchErr   error  // a launch fails with it, as of an agent that won't start
	initErr     error  // initialize fails with it
	why         string // how its process ended, and why (Agent.Why)
	closed      int
	refuseSteer bool  // steering answers "no turn runs"
	steerErr    error // steering fails
	steerable   bool
	prompts     []string // every prompt's text, and every message steered in
	steered     []string
	steerBlocks []acp.ContentBlock // the last message steered in, whole
	wire        []string           // prompts and cancels, in the order they reach the agent
	forkMeta    map[string]any
	forkedFrom  []acp.SessionID           // each fork's session, in order
	history     []acp.SessionUpdate       // what session/load replays
	early       []acp.SessionUpdate       // what a new session sends ahead of its answer
	replay      []acp.SessionNotification // and then, on their sessions (s1 is the one loaded)
	subagents   []acp.SessionID           // its subagents' sessions: a cancel stops only the one
	cur         *proc                     // the last process launched
	// answers are its extensions' answers (Agent.Call), JSON by method;
	// called gets each call's params, in order; callErr fails every call.
	answers map[string]string
	called  []any
	callErr error
	// afterCall are the updates it sends, on the call's session, just after
	// it answers an extension of this method: claude's task updates for a
	// stop_task, which may reach the client after its {}
	// (claudeacp.StopTaskMethod).
	afterCall map[string][]acp.SessionUpdate
}

// proc is one of the fake agent's processes: each launch starts one, and
// Stop (or quit) ends it.
type proc struct {
	*fakeAgent
	done chan struct{}
}

// launch is a Launch for f: each call starts a new process.
func (f *fakeAgent) launch(h acp.Client, _ *slog.Logger) (Agent, error) {
	f.mu.Lock()
	defer f.mu.Unlock()
	if f.launchErr != nil {
		return nil, f.launchErr
	}
	f.h = h
	f.launches++
	if f.cur != nil && !f.cur.ended() {
		f.overlaps++
	}
	f.cur = &proc{f, make(chan struct{})}
	return f.cur, nil
}

func (p *proc) ended() bool {
	select {
	case <-p.done:
		return true
	default:
		return false
	}
}

// quit ends the agent's last process.
func (f *fakeAgent) quit() {
	f.mu.Lock()
	defer f.mu.Unlock()
	f.cur.end()
}

func (p *proc) end() {
	select {
	case <-p.done:
	default:
		close(p.done)
	}
}

func (p *proc) Done() <-chan struct{} { return p.done }

// wired is what reached the agent: prompts, cancels and stops, in order.
func (f *fakeAgent) wired() []string {
	f.mu.Lock()
	defer f.mu.Unlock()
	return slices.Clone(f.wire)
}

// enter says a call has reached the gate named gate (entered).
func (f *fakeAgent) enter(gate string) {
	f.mu.Lock()
	entered := f.entered
	f.mu.Unlock()
	if entered != nil {
		entered <- gate
	}
}

// Stop ends the process, as agentproc's does: its last words, if any, come
// first, as from a pipe read to its end; one held at stopGate is killed
// (Close) after grace; and Stop returns once it has ended.
func (p *proc) Stop(grace time.Duration) error {
	_ = p.fakeAgent.Stop(grace) // the fake's Stop doesn't fail
	p.mu.Lock()
	last, h, gate := p.lastWords, p.h, p.stopGate
	p.mu.Unlock()
	if last != nil {
		_ = h.SessionUpdate(context.Background(), &acp.SessionNotification{SessionID: "s1", Update: *last})
	}
	if gate != nil {
		select {
		case <-gate:
		case <-p.done: // killed meanwhile
		case <-time.After(grace):
			_ = p.Close() // an unkillable one ends only once let go
			select {
			case <-gate:
			case <-p.done:
			}
		}
	}
	p.mu.Lock()
	defer p.mu.Unlock()
	p.end()
	return nil
}

// Close kills the process: one held at stopGate ends at once, unless it's
// unkillable.
func (p *proc) Close() error {
	_ = p.fakeAgent.Close()
	p.mu.Lock()
	defer p.mu.Unlock()
	if p.stopGate != nil && !p.unkillable {
		p.end()
	}
	return nil
}

func (p *proc) DeleteSession(ctx context.Context, req *acp.DeleteSessionRequest) (*acp.DeleteSessionResponse, error) {
	select {
	case <-p.done:
		return nil, errors.New("agent connection closed")
	default:
	}
	return p.fakeAgent.DeleteSession(ctx, req)
}

func (f *fakeAgent) Initialize(context.Context, *acp.InitializeRequest) (*acp.InitializeResponse, error) {
	if f.initErr != nil {
		return nil, f.initErr
	}
	f.mu.Lock()
	images := !f.noImages
	f.mu.Unlock()
	caps := &acp.AgentCapabilities{LoadSession: !f.noLoad, PromptCapabilities: &acp.PromptCapabilities{Image: images}}
	caps.SessionCapabilities = &acp.SessionCapabilities{}
	if f.deletes {
		caps.SessionCapabilities.Delete = &acp.SessionDeleteCapabilities{}
	}
	if f.lists {
		caps.SessionCapabilities.List = &acp.SessionListCapabilities{}
	}
	f.mu.Lock()
	methods := slices.Clone(f.authMethods)
	f.mu.Unlock()
	return &acp.InitializeResponse{ProtocolVersion: acp.LatestProtocolVersion,
		AgentCapabilities: caps, AuthMethods: methods}, nil
}

// ready is the fake's Kind.Ready: notReady.
func (f *fakeAgent) ready() error {
	f.mu.Lock()
	defer f.mu.Unlock()
	return f.notReady
}

func (f *fakeAgent) NewSession(ctx context.Context, req *acp.NewSessionRequest) (*acp.NewSessionResponse, error) {
	if ctx.Err() != nil {
		return nil, ctx.Err()
	}
	f.mu.Lock()
	f.mcp, f.newMeta = req.MCPServers, req.Meta
	early := slices.Clone(f.early)
	f.mu.Unlock()
	for _, u := range early {
		_ = f.h.SessionUpdate(ctx, &acp.SessionNotification{SessionID: "s1", Update: u})
	}
	resp := f.session
	resp.SessionID = "s1"
	return &resp, nil
}

func (f *fakeAgent) ListSessions(_ context.Context, req *acp.ListSessionsRequest) (*acp.ListSessionsResponse, error) {
	f.mu.Lock()
	defer f.mu.Unlock()
	f.listed1 = append(f.listed1, *req)
	from, _ := strconv.Atoi(req.Cursor)
	to := len(f.listed)
	if f.listPage > 0 {
		to = min(to, from+f.listPage)
	}
	resp := &acp.ListSessionsResponse{Sessions: slices.Clone(f.listed[from:to])}
	if to < len(f.listed) {
		resp.NextCursor = strconv.Itoa(to)
	}
	return resp, nil
}

func (f *fakeAgent) LoadSession(ctx context.Context, req *acp.LoadSessionRequest) (*acp.LoadSessionResponse, error) {
	if f.loadGate != nil {
		f.enter("load")
		select {
		case <-f.loadGate:
		case <-ctx.Done(): // as a real agent's call ends with its context
			return nil, ctx.Err()
		}
	}
	if f.loadErr != nil {
		return nil, f.loadErr
	}
	f.mu.Lock()
	history, replay, h := slices.Clone(f.history), slices.Clone(f.replay), f.h
	f.loadMeta = req.Meta
	f.mu.Unlock()
	for _, u := range history {
		_ = h.SessionUpdate(ctx, &acp.SessionNotification{SessionID: req.SessionID, Update: u})
	}
	for _, n := range replay {
		if n.SessionID == "s1" {
			n.SessionID = req.SessionID
		}
		_ = h.SessionUpdate(ctx, &n)
	}
	return &acp.LoadSessionResponse{ConfigOptions: f.session.ConfigOptions, Modes: f.session.Modes}, nil
}

func (f *fakeAgent) StartPrompt(_ context.Context, req *acp.PromptRequest) (func(context.Context) (*acp.PromptResponse, error), error) {
	if f.sendGate != nil {
		<-f.sendGate
	}
	f.mu.Lock()
	f.wire = append(f.wire, "prompt "+req.Prompt[0].Text.Text)
	f.prompt = req.Prompt
	f.prompts = append(f.prompts, req.Prompt[0].Text.Text)
	f.history = append(f.history, acp.SessionUpdate{SessionUpdate: "user_message_chunk", UserMessageChunk: &acp.ContentChunk{
		MessageID: acp.MessageID(fmt.Sprintf("u%d", len(f.prompts))), Content: req.Prompt[0]}})
	gate := f.gate
	f.mu.Unlock()
	return func(ctx context.Context) (*acp.PromptResponse, error) { return f.turn(ctx, req, gate) }, nil
}

func (f *fakeAgent) turn(ctx context.Context, req *acp.PromptRequest, gate chan struct{}) (*acp.PromptResponse, error) {
	for _, u := range f.updates {
		_ = f.h.SessionUpdate(ctx, &acp.SessionNotification{SessionID: req.SessionID, Update: u})
		f.mu.Lock()
		f.history = append(f.history, u)
		f.mu.Unlock()
	}
	stop := acp.StopReasonEndTurn
	if gate != nil {
		<-gate
		f.mu.Lock()
		f.gate = make(chan struct{}) // the next turn runs until closed too
		if f.cancelled {
			stop, f.cancelled = acp.StopReasonCancelled, false
		}
		f.mu.Unlock()
	}
	f.mu.Lock()
	defer f.mu.Unlock()
	if f.turnErr != nil {
		return nil, f.turnErr
	}
	return &acp.PromptResponse{StopReason: stop, Usage: f.usage}, nil
}

func (f *fakeAgent) Close() error {
	f.mu.Lock()
	defer f.mu.Unlock()
	f.closed++
	return nil
}

func (f *fakeAgent) Stop(time.Duration) error {
	f.mu.Lock()
	defer f.mu.Unlock()
	f.wire = append(f.wire, "stop")
	return nil
}

func (f *fakeAgent) Done() <-chan struct{} { return nil } // used without launch: it never ends

func (f *fakeAgent) Pid() int { return f.pid }

func (f *fakeAgent) Why() string {
	f.mu.Lock()
	defer f.mu.Unlock()
	return f.why
}

func (f *fakeAgent) Cancel(_ context.Context, n *acp.CancelNotification) error {
	f.mu.Lock()
	defer f.mu.Unlock()
	if slices.Contains(f.subagents, n.SessionID) {
		f.wire = append(f.wire, "cancel "+string(n.SessionID))
		return nil
	}
	f.wire = append(f.wire, "cancel")
	if f.gate != nil && !f.ignoreCancel {
		f.cancelled = true
		f.openGateLocked()
	}
	return nil
}

// release ends the running turn.
func (f *fakeAgent) release() {
	f.mu.Lock()
	defer f.mu.Unlock()
	f.openGateLocked()
}

// openGateLocked closes the gate unless a release or a cancel already did
// and the turn hasn't set the next one yet (the service's Close cancelling
// right after a test's release).
func (f *fakeAgent) openGateLocked() {
	select {
	case <-f.gate:
	default:
		close(f.gate)
	}
}

func (f *fakeAgent) CanSteer() bool { return f.steerable }

func (f *fakeAgent) Call(ctx context.Context, method string, params, result any) error {
	f.mu.Lock()
	defer f.mu.Unlock()
	answer, ok := f.answers[method]
	if !ok {
		return &acp.Error{Code: acp.ErrorCodeMethodNotFound, Message: "Method not found"}
	}
	f.called = append(f.called, params)
	if f.callErr != nil {
		return f.callErr
	}
	if after := f.afterCall[method]; len(after) > 0 {
		var p struct {
			SessionID acp.SessionID `json:"sessionId"`
		}
		b, _ := json.Marshal(params)
		_ = json.Unmarshal(b, &p)
		go func(ctx context.Context, h acp.Client) { // after the answer: the call's ctx may end first
			for _, u := range after {
				_ = h.SessionUpdate(ctx, &acp.SessionNotification{SessionID: p.SessionID, Update: u})
			}
		}(context.WithoutCancel(ctx), f.h)
	}
	return json.Unmarshal([]byte(answer), result)
}

func (f *fakeAgent) Steer(_ context.Context, _ acp.SessionID, prompt []acp.ContentBlock) (bool, error) {
	if f.steerGate != nil {
		<-f.steerGate
	}
	f.mu.Lock()
	defer f.mu.Unlock()
	if f.refuseSteer || f.steerErr != nil {
		return false, f.steerErr
	}
	f.steered, f.steerBlocks = append(f.steered, prompt[0].Text.Text), prompt
	return true, nil
}

func (f *fakeAgent) CanFork() bool { return true }

func (f *fakeAgent) ForkSession(ctx context.Context, req *acp.ForkSessionRequest) (*acp.ForkSessionResponse, error) {
	if f.forkGate != nil {
		f.enter("fork")
		<-f.forkGate
	}
	if f.forkHook != nil {
		f.forkHook()
	}
	if ctx.Err() != nil {
		return nil, ctx.Err()
	}
	if f.forkErr != nil {
		return nil, f.forkErr
	}
	f.mu.Lock()
	f.forkMeta = req.Meta
	f.forkedFrom = append(f.forkedFrom, req.SessionID)
	f.forks++
	sid := acp.SessionID("fork1")
	if f.numberForks {
		sid = acp.SessionID(fmt.Sprintf("fork%d", f.forks))
	}
	f.mu.Unlock()
	return &acp.ForkSessionResponse{SessionID: sid, ConfigOptions: f.session.ConfigOptions, Modes: f.session.Modes}, nil
}

func (f *fakeAgent) CloseSession(context.Context, *acp.CloseSessionRequest) (*acp.CloseSessionResponse, error) {
	return &acp.CloseSessionResponse{}, nil
}

func (f *fakeAgent) DeleteSession(ctx context.Context, req *acp.DeleteSessionRequest) (*acp.DeleteSessionResponse, error) {
	if f.deleteGate != nil {
		f.mu.Lock()
		f.gatedDeletes++
		f.mu.Unlock()
		f.enter("delete")
		select {
		case <-f.deleteGate:
		case <-ctx.Done():
		}
		f.mu.Lock()
		f.gatedDeletes--
		f.mu.Unlock()
		if err := ctx.Err(); err != nil {
			return nil, err
		}
	}
	f.mu.Lock()
	defer f.mu.Unlock()
	if f.silentDeletes > 0 {
		f.silentDeletes--
		f.mu.Unlock()
		<-ctx.Done()
		f.mu.Lock()
		return nil, ctx.Err()
	}
	f.deleted = append(f.deleted, req.SessionID)
	if f.deleteErr != nil {
		return nil, f.deleteErr
	}
	return &acp.DeleteSessionResponse{}, nil
}

func (f *fakeAgent) SetSessionConfigOption(_ context.Context, req *acp.SetSessionConfigOptionRequest) (*acp.SetSessionConfigOptionResponse, error) {
	value := ""
	switch { // as it was on the wire: a JSON value
	case req.ValueID != nil:
		value = `"` + string(req.ValueID.Value) + `"`
	case req.Boolean != nil:
		value = strconv.FormatBool(req.Boolean.Value)
	}
	if f.setHook != nil {
		f.setHook(req.SessionID)
	}
	if f.setErr != nil {
		return nil, f.setErr
	}
	f.set, f.setIn = append(f.set, string(req.ConfigID)+"="+value), append(f.setIn, req.SessionID)
	return &acp.SetSessionConfigOptionResponse{}, nil
}

func (f *fakeAgent) SetSessionMode(_ context.Context, req *acp.SetSessionModeRequest) (*acp.SetSessionModeResponse, error) {
	if f.setHook != nil {
		f.setHook(req.SessionID)
	}
	if f.setErr != nil {
		return nil, f.setErr
	}
	f.set, f.setIn = append(f.set, "mode="+string(req.ModeID)), append(f.setIn, req.SessionID)
	return &acp.SetSessionModeResponse{}, nil
}

type memSessions struct {
	mu        sync.Mutex
	saved     []model.ChatRecord
	stored    []model.ChatRecord // what Sessions returns
	readErr   error              // and its error
	deleteErr error
	deleted   []string
}

func (m *memSessions) SaveSession(s model.ChatRecord) error {
	m.mu.Lock()
	defer m.mu.Unlock()
	m.saved = append(m.saved, s)
	return nil
}

func (m *memSessions) Sessions() ([]model.ChatRecord, error) {
	m.mu.Lock()
	defer m.mu.Unlock()
	return slices.Clone(m.stored), m.readErr
}

func (m *memSessions) DeleteSession(id string) error {
	m.mu.Lock()
	defer m.mu.Unlock()
	if m.deleteErr == nil {
		m.deleted = append(m.deleted, id)
		m.stored = slices.DeleteFunc(m.stored, func(s model.ChatRecord) bool { return s.ID == id })
	}
	return m.deleteErr
}

// memModes keeps each agent's mode under its name, and its picks under
// "<name>/<option>".
type memModes map[string]string

func (m *memModes) Mode(agent string) string { return (*m)[agent] }

func (m *memModes) Picks(agent string) map[string]string {
	var out map[string]string
	for k, v := range *m {
		if id, ok := strings.CutPrefix(k, agent+"/"); ok {
			out = withPick(out, id, v)
		}
	}
	return out
}

func (m *memModes) SetPick(agent, id, value string) error { return m.SetMode(agent+"/"+id, value) }

func (m *memModes) Commands(agent string) []model.Command {
	var out []model.Command
	_ = json.Unmarshal([]byte((*m)[agent+"#commands"]), &out)
	return out
}

func (m *memModes) SetCommands(agent string, commands []model.Command) error {
	b, err := json.Marshal(commands)
	if err != nil {
		return err
	}
	return m.SetMode(agent+"#commands", string(b))
}

func (m *memModes) SetMode(agent, mode string) error {
	if *m == nil {
		*m = memModes{}
	}
	(*m)[agent] = mode
	return nil
}

// send has the agent send updates in the chat's session, s1, in order.
func send(c *chat, updates ...acp.SessionUpdate) {
	for _, u := range updates {
		_ = c.SessionUpdate(context.Background(), &acp.SessionNotification{SessionID: "s1", Update: u})
	}
}

func chunk(id, text string) acp.SessionUpdate {
	return acp.SessionUpdate{SessionUpdate: "agent_message_chunk", AgentMessageChunk: &acp.ContentChunk{
		MessageID: acp.MessageID(id),
		Content:   acp.ContentBlock{Text: &acp.TextContent{Text: text}},
	}}
}

// startChat starts a chat of svc's default agent in folder (in a scratch
// folder of its own for "") and returns it.
func startChat(t *testing.T, svc *Service, folder string) *chat {
	t.Helper()
	id, err := svc.Start(t.Context(), "", folder, false)
	testcheck.NoErr(t, err)
	return svc.chats[id]
}

// Start opens a chat with agent ("" for the default) in folder, or in a new
// scratch folder of its own when folder is "". With worktree, the chat gets
// a new git worktree of folder's repository and runs there.
func (s *Service) Start(ctx context.Context, agent, folder string, worktree bool) (string, error) {
	return s.StartOn(ctx, agent, folder, StartOptions{Worktree: worktree})
}

// applyEvent is items with e applied as the app applies a chat's event:
// app/lib/chats/chat.dart's ChatState._apply and _applyItem (about lines
// 851-879, and the item rule after them), for a client that has the whole
// transcript (no older page). An item it has is replaced, or its text
// continued on an append; a new item goes at its index when that's inside
// what it has and it isn't an append (an append carries no index), else
// at the end. A cut drops its item and everything after it, a cut naming
// an item it lacks nothing; dropped drops its one item. Other events leave
// items. It never changes the items it's given.
func applyEvent(items []model.Item, e model.Event) []model.Item {
	items = slices.Clone(items)
	switch {
	case e.Item != nil:
		i := slices.IndexFunc(items, func(it model.Item) bool { return it.ID == e.Item.ID })
		switch {
		case i >= 0 && e.Append:
			items[i].Text += e.Item.Text
		case i >= 0:
			items[i] = *e.Item
		case !e.Append && e.Index >= 0 && e.Index < len(items):
			items = slices.Insert(items, e.Index, *e.Item)
		default:
			items = append(items, *e.Item)
		}
	case e.Cut != "":
		if i := slices.IndexFunc(items, func(it model.Item) bool { return it.ID == e.Cut }); i >= 0 {
			items = items[:i]
		}
	case e.Dropped != "":
		items = slices.DeleteFunc(items, func(it model.Item) bool { return it.ID == e.Dropped })
	}
	return items
}
