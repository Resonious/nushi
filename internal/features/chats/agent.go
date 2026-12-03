package chats

import (
	"context"
	"errors"
	"fmt"
	"log/slog"
	"maps"
	"slices"
	"time"

	acp "github.com/afrase/acp-go/unstable"

	"github.com/afrase/nushi/internal/model"
)

// Agent is a connection to a running agent (an *agentproc.Agent).
type Agent interface { //nolint:interfacebloat // the ACP calls a chat makes of its agent, which each Kind fills
	Initialize(context.Context, *acp.InitializeRequest) (*acp.InitializeResponse, error)
	NewSession(context.Context, *acp.NewSessionRequest) (*acp.NewSessionResponse, error)
	LoadSession(context.Context, *acp.LoadSessionRequest) (*acp.LoadSessionResponse, error)
	// StartPrompt returns once the prompt is written; wait returns its result.
	StartPrompt(context.Context, *acp.PromptRequest) (wait func(context.Context) (*acp.PromptResponse, error), err error)
	SetSessionConfigOption(context.Context, *acp.SetSessionConfigOptionRequest) (*acp.SetSessionConfigOptionResponse, error)
	SetSessionMode(context.Context, *acp.SetSessionModeRequest) (*acp.SetSessionModeResponse, error)
	ListSessions(context.Context, *acp.ListSessionsRequest) (*acp.ListSessionsResponse, error)
	Cancel(context.Context, *acp.CancelNotification) error
	CanSteer() bool
	Steer(context.Context, acp.SessionID, []acp.ContentBlock) (bool, error)
	CanFork() bool
	ForkSession(context.Context, *acp.ForkSessionRequest) (*acp.ForkSessionResponse, error)
	CloseSession(context.Context, *acp.CloseSessionRequest) (*acp.CloseSessionResponse, error)
	DeleteSession(context.Context, *acp.DeleteSessionRequest) (*acp.DeleteSessionResponse, error)
	Close() error // kills it
	// Stop ends it gently: it gets up to grace to end its sessions, then
	// is killed.
	Stop(grace time.Duration) error
	Done() <-chan struct{} // closed when the agent's process ends
	Pid() int              // its process, the root of the processes it runs; 0 when unknown
	// Why says how its process ended and the line of its stderr that says
	// why ("exit 1: Error: …"), masked; "" when nothing is known. It may
	// wait a moment for the end.
	Why() string
	// Call sends a request for one of the agent's extensions.
	Call(ctx context.Context, method string, params, result any) error
}

// cancelTurn sends session/cancel, waiting at most grace (Timing.StopGrace)
// for the agent to read it.
//
//nolint:contextcheck // a cancel goes out on its own, as its turn ran: a stop outlives the request that asked for it
func cancelTurn(agent Agent, n *acp.CancelNotification, grace time.Duration) error {
	ctx, done := context.WithTimeout(context.Background(), grace)
	defer done()
	return agent.Cancel(ctx, n)
}

// Launch starts an agent; what it sends goes to client, and what happens
// to it to log.
type Launch func(client acp.Client, log *slog.Logger) (Agent, error)

// opened is an agent with a session open.
type opened struct {
	agent  Agent
	sid    string
	config []model.ConfigOption
	images bool                                  // the agent takes images in prompts
	load   bool                                  // and reopens sessions
	forkAt func(messageID string) map[string]any // and forks sessions at a message
}

// openSession launches an agent and opens a session in folder: a new one,
// or, given its id, an existing one, replayed through session/load, or with
// fork a new one that starts with a copy of it (session/fork): all of it,
// or up to and with the agent's message at (Forker). The agent
// stops if that fails.
func (c *chat) openSession(ctx context.Context, sid, folder string, fork bool, at string) (opened, error) {
	c.mu.Lock()
	clear(c.children) // the last agent's: a replay announces them again
	clear(c.tasks)    // and its word on background commands, which a replay tells again (ADR 0130)
	c.opening = true
	c.mu.Unlock()
	if err := c.svc.scratchBack(folder); err != nil { // an archived chat's, removed while empty
		c.notOpeningLocked()
		return opened{}, err
	}
	// The agent's lines name the sessions it opens (see internal/agentproc).
	agent, init, err := initialize(ctx, c.kind, c, c.logger("", folder))
	if err != nil {
		c.notOpeningLocked()
		return opened{}, c.kind.explain(err)
	}
	o := opened{agent: agent, sid: sid}
	if c.kind.forker != nil && agent.CanFork() {
		o.forkAt = c.kind.forker.ForkAt(init)
	}
	if caps := init.AgentCapabilities; caps != nil {
		o.load = caps.LoadSession
		o.images = caps.PromptCapabilities != nil && caps.PromptCapabilities.Image
	}
	c.kind.noLoad.Store(!o.load)
	switch {
	case sid == "":
		o.sid, o.config, err = c.newSession(ctx, agent, folder)
	case fork && !agent.CanFork():
		err = errors.New("the agent can't fork sessions")
	case fork && at != "" && o.forkAt == nil:
		err = errors.New("the agent can't fork at a message")
	case fork:
		var meta map[string]any
		if at != "" {
			meta = o.forkAt(at)
		}
		o.sid, o.config, err = c.forkSession(ctx, agent, sid, folder, meta)
	case init.AgentCapabilities == nil || !init.AgentCapabilities.LoadSession:
		err = errors.New("the agent can't reopen sessions")
	default:
		var resp *acp.LoadSessionResponse
		if resp, err = agent.LoadSession(ctx, &acp.LoadSessionRequest{SessionID: acp.SessionID(sid), Cwd: folder, MCPServers: c.mcpServers(), Meta: c.sessionMeta(nil)}); err == nil {
			o.config = c.configFrom(resp.ConfigOptions, resp.Modes)
		}
	}
	if err != nil {
		err = withWhy(agent, err)
		_ = agent.Close() // its start failed; that error is the one to return
		c.notOpeningLocked()
		return opened{}, c.kind.explain(c.kind.signInError(init, err))
	}
	return o, nil
}

// notOpeningLocked gives up on the session being opened, and what it sent.
func (c *chat) notOpeningLocked() {
	c.mu.Lock()
	defer c.mu.Unlock()
	c.opening, c.early = false, nil
}

// newSession has agent start a session in folder.
func (c *chat) newSession(ctx context.Context, agent Agent, folder string) (string, []model.ConfigOption, error) {
	resp, err := agent.NewSession(ctx, &acp.NewSessionRequest{Cwd: folder, MCPServers: c.mcpServers(), Meta: c.sessionMeta(nil)})
	if err != nil {
		return "", nil, err
	}
	return string(resp.SessionID), c.configFrom(resp.ConfigOptions, resp.Modes), nil
}

// forkSession has agent fork session sid with folder as the fork's cwd:
// a copy of the whole conversation, or as meta asks (see Forker).
// It goes on when ctx ends (the app went): a fork the agent made would be
// a copy of the conversation nobody knows of.
func (c *chat) forkSession(ctx context.Context, agent Agent, sid, folder string, meta map[string]any) (string, []model.ConfigOption, error) {
	ctx, cancel := context.WithTimeout(context.WithoutCancel(ctx), time.Minute)
	defer cancel()
	resp, err := agent.ForkSession(ctx, &acp.ForkSessionRequest{SessionID: acp.SessionID(sid), Cwd: folder, Meta: c.sessionMeta(meta), MCPServers: c.mcpServers()})
	if err != nil {
		return "", nil, err
	}
	return string(resp.SessionID), c.configFrom(resp.ConfigOptions, resp.Modes), nil
}

// sessionMeta is a session request's _meta: the harness's (SessionMeta,
// and UltracodeMeta merged in when the chat has Ultracode on), with also's
// keys.
func (c *chat) sessionMeta(also map[string]any) map[string]any {
	meta := c.kind.SessionMeta
	if c.ultracode.Load() {
		meta = merged(meta, c.kind.UltracodeMeta)
	}
	if meta == nil {
		return also
	}
	meta = maps.Clone(meta)
	maps.Copy(meta, also)
	return meta
}

// merged is a and b in a new map, maps in both merged key by key, b's
// values winning otherwise.
func merged(a, b map[string]any) map[string]any {
	out := maps.Clone(a)
	if out == nil {
		out = map[string]any{}
	}
	for k, v := range b {
		am, aok := out[k].(map[string]any)
		bm, bok := v.(map[string]any)
		if aok && bok {
			out[k] = merged(am, bm)
		} else {
			out[k] = v
		}
	}
	return out
}

// Tools are the MCP servers of Nushi's own tools a chat's sessions get
// (internal/tools): its id, its agent, its issue.
type Tools func(chat, agent string, issue *model.ChatIssue) []acp.MCPServer

// mcpServers are the MCP servers of Nushi's own tools for the chat, if
// any; the agent's own come from its config. A harness that doesn't read
// its tool calls (ToolReader) gets none: which call is Nushi's show is its
// to say, and a show call nobody knew for one would count in Wrote, and so
// allow the file it names (ADR 0068).
func (c *chat) mcpServers() []acp.MCPServer {
	if c.kind.tools == nil || !c.kind.ClientMCP || c.kind.toolReader == nil {
		return nil
	}
	return c.kind.tools(c.id, c.kind.Name, c.issue)
}

// initialize launches k and initializes the connection, with what its
// harness asks of the client's capabilities; the agent stops if that fails.
func initialize(ctx context.Context, k *kind, h acp.Client, log *slog.Logger) (Agent, *acp.InitializeResponse, error) {
	agent, err := k.launch(h, log)
	if err != nil {
		log.Warn("agent not started", "err", err)
		return nil, nil, fmt.Errorf("start agent: %w", err)
	}
	init, err := agent.Initialize(ctx, InitializeRequest(k.HarnessInfo))
	if err != nil {
		err = withWhy(agent, err)
		_ = agent.Close() // as above
		return nil, nil, err
	}
	return agent, init, nil
}

// QuitError is a start that failed because the agent quit first: Why is
// how it ended and the line of its stderr that says why (Agent.Why).
type QuitError struct {
	Why string
	Err error // the call's, acp.ErrClosed
}

func (e *QuitError) Error() string { return e.Err.Error() + " (" + e.Why + ")" }

func (e *QuitError) Unwrap() error { return e.Err }

// withWhy is err, a call of a start that failed, with why the agent quit
// when it did (the connection ended: acp.ErrClosed). Not when Nushi ended
// it on a timeout or a refusal: its stderr then would mislead.
func withWhy(agent Agent, err error) error {
	if !errors.Is(err, acp.ErrClosed) {
		return err
	}
	if why := agent.Why(); why != "" {
		return &QuitError{Why: why, Err: err}
	}
	return err
}

// InitializeRequest is what Nushi first sends an agent of info's: forms
// it can answer, info's _meta, subagent sessions when info has them, and
// Nushi's name. claude-record sends the same.
func InitializeRequest(info model.HarnessInfo) *acp.InitializeRequest {
	caps := &acp.ClientCapabilities{
		Elicitation: &acp.ElicitationCapabilities{Form: &acp.ElicitationFormCapabilities{}},
		Meta:        info.InitMeta,
	}
	if info.SubagentSessions {
		caps.Subagents = &acp.SubagentCapabilities{}
	}
	return &acp.InitializeRequest{
		ProtocolVersion:    acp.LatestProtocolVersion,
		ClientCapabilities: caps,
		ClientInfo:         &acp.Implementation{Name: "nushi", Title: "Nushi"},
	}
}

// useLocked makes an opened session the chat's, on a new agent, whose
// record it has by now: what came ahead of the session's id goes in first.
// What the agent sends from then on is live, not a replay (kept). The
// record keeps what the agent takes (tookLocked); it says whether that
// changed, for a caller whose chat is stored already to store it.
func (s *Service) useLocked(c *chat, o opened) (tookChanged bool) {
	c.agent, c.canFork, c.steer, c.canImage, c.sid, c.config = o.agent, o.agent.CanFork(), o.agent.CanSteer(), o.images, o.sid, o.config
	c.forkAt, c.held, c.outlived, c.reopenFailed = o.forkAt, false, false, false
	if took := c.tookLocked(); c.record.Took == nil || *c.record.Took != *took {
		c.record.Took, tookChanged = took, true
	}
	c.endOwnTurnLocked(model.NotEnded, "")                  // the old agent's, which orphanLocked ended
	c.canLoad, c.asleep, c.reapplying = o.load, false, true // until reapply
	c.mcpChanged = false                                    // the new agent has the MCP servers as they are now
	c.unsendLocked(c.failure)                               // it runs: why it couldn't is stale
	c.emitLocked(model.Event{ChatID: c.id, Config: slices.Clone(c.config)})
	go s.watch(c, o.agent)
	early := c.early
	c.opening, c.early = false, nil
	for _, n := range early {
		if string(n.SessionID) == o.sid {
			c.updateLocked(n, nil)
		}
	}
	return tookChanged
}

// watch notices the agent's process ending on its own: the chat lets go of
// it and says so, its side chats end, and the next message (or opening the
// chat) reopens the session through session/load. An agent Nushi stopped or
// replaced is no longer the chat's by then.
func (s *Service) watch(c *chat, agent Agent) {
	<-agent.Done()
	why := agent.Why() // not under the lock: it can wait for the stderr's end
	c.mu.Lock()
	if c.agent != agent {
		c.mu.Unlock()
		return
	}
	c.agent, c.outlived = nil, true
	c.logLocked().Error("the chat's agent quit unexpectedly", "pid", agent.Pid())
	c.dropPromptsLocked()
	c.orphanLocked(false)
	quit := "The agent quit unexpectedly."
	if why != "" {
		quit = "The agent quit unexpectedly (" + why + ")."
	}
	if !s.ending() { // Close killed it
		c.noticeLocked(model.NoticeError, quit+" Your next message reopens the chat.")
	}
	c.statusChangedLocked()
	c.mu.Unlock()
	s.discard(c, s.dropSides(c))
}

// orphanLocked fails what can't finish once the agent that ran it is gone:
// tool calls still pending or running (also as a replay brings them back,
// when the agent died before their results), subagents running in the
// background, which are "stopped" when Nushi stopped the agent, and
// prompts and questions no agent waits on, "cancelled".
func (c *chat) orphanLocked(stopped bool) {
	c.pokeWorkflowsLocked() // they went with the agent
	c.answeredLocked()      // no answer can come now
	for i, it := range c.items {
		running := callRunning(it.Status) || it.Subagent != nil && it.Subagent.State == model.RunRunning
		if it.Kind == model.ToolCall && running {
			c.items[i].Status = "failed"
			if it.Ended.IsZero() { // else its turn's end ended it
				c.timeCallLocked(&c.items[i], it.Status)
			}
			if sa := c.items[i].Subagent; sa != nil && sa.Said == model.RunRunning {
				ended := *sa
				ended.Said = "" // its session went with the agent
				c.items[i].Subagent = &ended
			}
			c.subagentLocked(&c.items[i])
			if sa := c.items[i].Subagent; sa != nil && stopped {
				sa.State = model.RunStopped
			}
			c.publishLocked(c.items[i])
		}
	}
	c.endPromptsLocked()
	if stopped { // its own turn, if it ran one, ends as one of Nushi's would (run)
		c.endOwnTurnLocked(model.TurnStopped, "")
	} else {
		c.endOwnTurnLocked(model.TurnFailed, "The agent quit mid-turn.")
	}
	c.copyLocked(true) // what the agent left is as it stays
}

// disconnect stops the chat's agent, gently (Agent.Stop), and not under
// the lock: its last updates need it. The transcript stays as it is: a
// reopen doesn't replay into it (kept).
func (c *chat) disconnect() {
	c.mu.Lock()
	agent := c.disconnectLocked()
	c.mu.Unlock()
	c.stopAgent(agent)
}

// disconnectLocked is the one way an agent leaves a chat: the chat lets go
// of it, what the agent can't finish now fails (orphanLocked), and it is
// the chat's retiring agent, which the next reopen waits to have ended
// (retire). The caller stops it, outside the lock (stopAgent).
func (c *chat) disconnectLocked() Agent {
	agent := c.agent
	c.agent, c.outlived = nil, len(c.items) > 0
	if agent != nil {
		c.retiring = agent
	}
	c.dropPromptsLocked() // the agent can't take an answer once stopped
	c.orphanLocked(true)
	return agent
}

// stopAgent stops agent (nil: none), as disconnectLocked left it: it has
// StopGrace to end, and is then killed.
func (c *chat) stopAgent(agent Agent) {
	if agent != nil {
		_ = agent.Stop(c.svc.timing.stopGrace()) // its process is gone either way
	}
}
