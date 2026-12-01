package ante

import (
	"context"
	"encoding/json"
	"errors"
	"slices"
	"strconv"
	"strings"
	"sync"

	acp "github.com/afrase/acp-go/unstable"

	"github.com/afrase/nushi/internal/toolcall"
)

// session is one ACP session: one Ante host running one of Ante's
// sessions, whose events it turns into session updates.
type session struct {
	b   *bridge
	id  string
	h   *host
	cwd string

	mu      sync.Mutex
	info    info
	turns   []string // the inputs' ids, in order: where a fork can cut
	turn    *turn    // the running turn, if any
	idle    chan struct{}
	waiters map[string]chan event // by op id: the events that answer it
	tools   map[string]string     // calls the client knows of: their tool's name
	steps   map[string]int        // running Agent calls: their subagents' calls so far
	msg     int                   // the running turn's agent messages so far
	deltas  bool                  // the message under way streamed as deltas
	thinks  bool                  // and the thought
	compact compaction            // the last compaction shown
	// compactBlock is the last compaction whose info block began: an Ante
	// before 0.4, which ends a /compact with the block's last line.
	compactBlock acp.ToolCallID
	fill         contextUse    // the context as Ante last told it
	cfgMu        sync.Mutex    // held across a send of the options: sendConfig
	ended        chan struct{} // closed once the host is gone
	// cancelSeq is where the latest session/cancel came among the
	// client's messages (acp.SequenceFromContext): a prompt from before
	// it that begins its turn after it is cancelled already.
	cancelSeq uint64
}

// contextUse is how full a session's context is, in tokens, as Ante says:
// its ContextReport, or a model call's provider-reported usage. A limit of
// 0 is one not yet known.
type contextUse struct{ used, limit int64 }

// info is Ante's SessionInfo: what SessionStart and SessionUpdated say.
type info struct {
	SessionID      string `json:"session_id"`
	Cwd            string `json:"cwd"`
	PermissionMode string `json:"permission_mode"`
	Model          struct {
		ID        string   `json:"id"`
		Effort    string   `json:"effort"`
		Supported []string `json:"supported_efforts"`
	} `json:"model"`
	Provider struct {
		Name string `json:"display_name"`
		ID   string `json:"id"`
	} `json:"provider"`
	Skills []skill `json:"skills"`
}

// turn is a running turn: Nushi's prompt (result, which nobody reads for
// a turn Ante started itself) and the tokens it used.
type turn struct {
	id      string
	started bool
	done    bool // ended: result has its answer
	result  chan turnResult
	usage   acp.Usage
	// seq is where its prompt came among the client's messages
	// (acp.SequenceFromContext); 0 for a turn Ante began itself. A Stop
	// that came before it isn't its Stop.
	seq uint64
	// noSteer marks a turn no model runs in (/model, /effort, /compact):
	// nothing would take a steer.
	noSteer bool
	// sent is closed (by wrote, once) when the turn's op has gone to the
	// host, so a Stop's Interrupt comes after it; nil for a turn Ante
	// began itself.
	sent  chan struct{}
	wrote func()
}

// errCancelled is a prompt a session/cancel that came after it stopped
// before its turn began.
var errCancelled = errors.New("cancelled before it began")

type turnResult struct {
	resp *acp.PromptResponse
	err  error
}

func newSession(b *bridge, h *host, in info) *session {
	return &session{b: b, h: h, id: in.SessionID, cwd: in.Cwd, info: in, waiters: map[string]chan event{},
		tools: map[string]string{}, steps: map[string]int{}, ended: make(chan struct{})}
}

// pump hands the host's events to the client until the host is gone.
func (s *session) pump() {
	for ev := range s.h.events {
		s.handle(ev)
	}
	stopped := s.h.stopped("stopped before the turn ended") // waits for the exit: not under the lock
	s.mu.Lock()
	if t := s.turn; t != nil {
		s.endLocked(t, nil, stopped)
	}
	s.mu.Unlock()
	close(s.ended)
	s.b.forget(s)
}

// await sends op and returns the first event answering it that want
// accepts, or an Error answering it.
func (s *session) await(ctx context.Context, op any, want ...string) (event, error) {
	id, ch := opID(), make(chan event, 64)
	s.mu.Lock()
	s.waiters[id] = ch
	s.mu.Unlock()
	defer func() {
		s.mu.Lock()
		delete(s.waiters, id)
		s.mu.Unlock()
	}()
	if err := s.h.write(id, op); err != nil {
		return event{}, err
	}
	for {
		select {
		case ev := <-ch:
			if ev.Name == "Error" {
				msg := said(ev.Payload)
				return ev, errors.New(msg)
			}
			if slices.Contains(want, ev.Name) {
				return ev, nil
			}
		case <-s.ended:
			return event{}, s.h.stopped("has stopped")
		case <-ctx.Done():
			return event{}, ctx.Err()
		}
	}
}

func (s *session) handle(ev event) {
	olds, log := s.readOlds(ev), s.subagentLog(ev) // before the lock: they read files
	s.mu.Lock()
	if ch := s.waiters[ev.Parent]; ch != nil {
		select {
		case ch <- ev:
		default:
		}
	}
	var out []acp.SessionUpdate
	var done *turn  // a /compact's turn, ended once its updates are out
	config := false // the options changed: sendConfig after the updates
	switch ev.Name {
	case "TurnStart":
		var p struct {
			TurnID string `json:"turn_id"`
		}
		_ = json.Unmarshal(ev.Payload, &p)
		if s.turn == nil || s.turn.started { // a turn Ante started itself
			s.beginLocked(&turn{id: p.TurnID, result: make(chan turnResult, 1)})
		}
		s.turn.started, s.turn.id = true, p.TurnID
		s.turns, s.msg = append(s.turns, p.TurnID), 0
	case "MessageDelta", "AgentMessage", "ThinkingDelta", "Thinking":
		out = s.textLocked(ev)
	case "ToolStart", "ToolUpdate", "ToolEnd":
		out = s.toolLocked(ev, olds, log)
	case "TurnPause":
		out = s.pauseLocked(ev, olds)
	case "UsageUpdate":
		out = s.usageLocked(ev)
	case "ContextReport": // the Context widget's
		var c struct {
			Used  int64 `json:"used_tokens"`
			Limit int64 `json:"limit_tokens"`
		}
		if json.Unmarshal(ev.Payload, &c) == nil && c.Limit > 0 {
			s.fill = contextUse{c.Used, c.Limit}
		}
	case "TurnEnd":
		s.turnEndLocked(ev)
	case "CompactStart", "CompactEnd", "InfoBlockStart", "InfoBlockAppend", "Info", "Error":
		out, done = s.wordLocked(ev)
	case "ExtensionRefreshed":
		s.refreshedLocked(ev)
		out = []acp.SessionUpdate{s.commandsLocked()}
	case "SessionUpdated": // the whole info: a model without effort has none
		var in info
		_ = json.Unmarshal(ev.Payload, &in)
		if in.Skills == nil {
			in.Skills = s.info.Skills
		}
		s.info = in
		config = true
	}
	s.mu.Unlock()
	for _, u := range out {
		s.b.update(s.id, u)
	}
	if config {
		s.sendConfig()
	}
	if done != nil {
		s.mu.Lock()
		s.endLocked(done, &acp.PromptResponse{StopReason: "end_turn", Usage: &done.usage}, nil)
		s.mu.Unlock()
	}
}

// beginLocked makes t the running turn.
func (s *session) beginLocked(t *turn) {
	s.turn, s.idle = t, make(chan struct{})
}

// endLocked ends turn t with its result, once: a write to the host that
// fails as the host goes, and the host going, both end it.
func (s *session) endLocked(t *turn, resp *acp.PromptResponse, err error) {
	if t.done {
		return
	}
	t.done = true
	if s.turn == t {
		s.turn = nil
		close(s.idle)
	}
	t.result <- turnResult{resp, err}
}

// messageID names the running turn's agent message: the turn's input,
// then its number in the turn. A fork at it cuts after its turn.
func (s *session) messageID() acp.MessageID {
	if s.turn == nil {
		return ""
	}
	return acp.MessageID(s.turn.id + "." + strconv.Itoa(s.msg))
}

// turnOf reads the turn's input id back from a messageID.
func turnOf(messageID string) string {
	before, _, ok := strings.CutLast(messageID, ".")
	if !ok {
		return ""
	}
	return before
}

// textLocked streams the agent's text and thoughts. Ante streams deltas,
// then repeats the whole text: that's dropped once its deltas came. A
// whole message ends it.
func (s *session) textLocked(ev event) []acp.SessionUpdate {
	var text string
	_ = json.Unmarshal(ev.Payload, &text)
	id := s.messageID()
	var send bool
	thought := strings.HasPrefix(ev.Name, "Thinking")
	switch ev.Name {
	case "MessageDelta":
		send, s.deltas = true, true
	case "AgentMessage":
		send, s.deltas = !s.deltas, false
		s.msg++
	case "ThinkingDelta":
		send, s.thinks = true, true
	case "Thinking":
		send, s.thinks = !s.thinks, false
	}
	if !send || text == "" {
		return nil
	}
	return []acp.SessionUpdate{chunk(thought, text, id)}
}

func chunk(thought bool, text string, id acp.MessageID) acp.SessionUpdate {
	c := &acp.ContentChunk{Content: acp.ContentBlock{Type: "text", Text: &acp.TextContent{Text: text}}, MessageID: id}
	if thought {
		return acp.SessionUpdate{SessionUpdate: "agent_thought_chunk", AgentThoughtChunk: c}
	}
	return acp.SessionUpdate{SessionUpdate: "agent_message_chunk", AgentMessageChunk: c}
}

// usageLocked adds a model call's tokens to the turn's, and reports how
// full the context is when Ante says (not for a subagent's call, whose
// tokens it counts in the parent's without a context).
//
// The figures go on as Ante gives them: its input is the whole prompt,
// the cache's tokens in it (docs/facts/ante.md), which the harness says
// of itself (HarnessInfo.CacheInInput) and the daemon takes out. Not
// here: this bridge is started by whichever daemon runs, an older one
// too between an update and its restart, and what that one keeps must
// stay as Ante reports it for the database's one repair of those rows to
// be exact.
func (s *session) usageLocked(ev event) []acp.SessionUpdate {
	var p struct {
		Usage struct {
			Input      int64 `json:"input_tokens"`
			Output     int64 `json:"output_tokens"`
			CacheRead  int64 `json:"cache_read_tokens"`
			CacheWrite int64 `json:"cache_creation_tokens"`
		} `json:"usage"`
		Context *struct {
			Used  int64 `json:"used_tokens"`
			Limit int64 `json:"limit_tokens"`
		} `json:"context"`
	}
	_ = json.Unmarshal(ev.Payload, &p)
	if t := s.turn; t != nil {
		toolcall.AddUsage(&t.usage, p.Usage.Input, p.Usage.Output, p.Usage.CacheRead, p.Usage.CacheWrite, p.Usage.Input+p.Usage.Output)
	}
	if p.Context == nil || p.Context.Limit == 0 {
		return nil
	}
	s.fill = contextUse{p.Context.Used, p.Context.Limit}
	return []acp.SessionUpdate{usageUpdate(p.Context.Used, p.Context.Limit, s.info.Model.ID)}
}

// usageUpdate tells how full the context is, and under the bridge's _meta
// the model the session is on (Harness.UsageModel): the model option's
// value names its provider too when there are several (otherProvider), and
// the Usage page counts by the model's id alone.
func usageUpdate(used, size int64, model string) acp.SessionUpdate {
	return acp.SessionUpdate{SessionUpdate: "usage_update", UsageUpdate: &acp.UsageUpdate{Used: uint64(max(used, 0)), Size: uint64(max(size, 0)),
		Meta: map[string]any{"ante": map[string]any{"model": model}}}}
}

// turnEndLocked answers the turn's prompt. ACP has no stop reason for a
// failed turn, so that is an error; a lost sign-in says how to sign in.
func (s *session) turnEndLocked(ev event) {
	t := s.turn
	if t == nil {
		return
	}
	var p struct {
		Status json.RawMessage `json:"status"`
	}
	_ = json.Unmarshal(ev.Payload, &p)
	name, payload := variant(p.Status)
	switch name {
	case "Completed":
		s.endLocked(t, &acp.PromptResponse{StopReason: "end_turn", Usage: &t.usage}, nil)
	case "Interrupted":
		s.endLocked(t, &acp.PromptResponse{StopReason: "cancelled", Usage: &t.usage}, nil)
	default:
		var e struct {
			Kind     string   `json:"kind"`
			Headline string   `json:"headline"`
			Details  []string `json:"details"`
		}
		_ = json.Unmarshal(payload, &e)
		msg := strings.Join(append([]string{e.Headline}, e.Details...), ": ")
		if e.Kind == "oauth" {
			msg += " (run `ante auth login` in a terminal)"
		}
		s.endLocked(t, nil, errors.New(msg))
	}
}

// prompt runs a turn (after the running one, if any) and returns how it
// ended: the user's input, a skill, or one of the bridge's own commands.
func (s *session) prompt(ctx context.Context, text string) (*acp.PromptResponse, error) {
	if name, arg, ok := slash(text); ok && (name == "model" || name == "effort") {
		return s.setting(ctx, name, arg)
	}
	op := s.opOf(text)
	name, _, ok := slash(text)
	t, err := s.next(ctx, ok && name == "compact")
	if errors.Is(err, errCancelled) {
		return &acp.PromptResponse{StopReason: "cancelled"}, nil
	}
	if err != nil {
		return nil, err
	}
	err = s.h.write(t.id, op)
	t.wrote()
	if err != nil {
		s.mu.Lock()
		s.endLocked(t, nil, err)
		s.mu.Unlock()
	}
	r := <-t.result // the turn ends, or the host does
	return r.resp, r.err
}

// next begins a turn once the running one, if any, has ended; its id is
// the op's that runs it. None, errCancelled, when a session/cancel came
// after the request ctx is for: acp-go starts a request's handler before
// it reads on, but a cancel's runs beside it, and may have found no turn
// to stop.
func (s *session) next(ctx context.Context, noSteer bool) (*turn, error) {
	s.mu.Lock()
	defer s.mu.Unlock()
	for s.turn != nil {
		idle := s.idle
		s.mu.Unlock()
		select {
		case <-idle:
		case <-s.ended:
			s.mu.Lock()
			return nil, s.h.stopped("has stopped")
		case <-ctx.Done():
			s.mu.Lock()
			return nil, ctx.Err()
		}
		s.mu.Lock()
	}
	seq, ok := acp.SequenceFromContext(ctx)
	if ok && seq < s.cancelSeq {
		return nil, errCancelled
	}
	sent := make(chan struct{})
	t := &turn{id: opID(), result: make(chan turnResult, 1), seq: seq, noSteer: noSteer, sent: sent, wrote: sync.OnceFunc(func() { close(sent) })}
	s.beginLocked(t)
	return t, nil
}

// cancel stops the running turn: Ante's Interrupt, once the turn's op has
// gone to the host (an Interrupt before it stops nothing, and the op then
// runs), and only while that turn still runs. An Interrupt with nothing
// to stop, or meant for a turn that has ended, could reach Ante after the
// next prompt's input and stop that turn; Pi's bridge refuses the same for
// the same reason (internal/pi's cancel). A turn whose prompt came after
// the cancel isn't its to stop. seq is where the cancel came among the
// client's messages: a prompt from before it whose turn hasn't begun is
// cancelled as it begins (next).
func (s *session) cancel(seq uint64) {
	s.mu.Lock()
	s.cancelSeq = max(s.cancelSeq, seq)
	t := s.turn
	s.mu.Unlock()
	if t == nil || t.seq > seq { // nothing to stop, or a later prompt's turn
		return
	}
	if t.sent != nil {
		select {
		case <-t.sent:
		case <-s.ended:
		}
	}
	s.mu.Lock()
	running := s.turn == t
	s.mu.Unlock()
	if running { // the send stays outside the lock, which event reading takes
		_ = s.h.send("Interrupt") // a dead host has no turn to stop
	}
}

// steer hands text to the running turn, which takes it at its next step;
// false when no turn runs, or one no model runs in (noSteer): the client
// then sends it as the next prompt.
func (s *session) steer(text string) (bool, error) {
	s.mu.Lock()
	running := s.turn != nil && !s.turn.noSteer
	s.mu.Unlock()
	if !running {
		return false, nil
	}
	err := s.h.send(map[string]string{"Steer": text})
	return err == nil, err
}

// wordLocked takes what Ante says of the turn the client waits on that no
// model runs in: a compaction's events, and an Error for an input it
// refused. done is that turn once it is over, to end when the updates
// are out; a refused input's is ended here, with Ante's words.
func (s *session) wordLocked(ev event) (out []acp.SessionUpdate, done *turn) {
	t := s.turn
	waits := t != nil && !t.started && t.id == ev.Parent
	switch ev.Name {
	case "Info": // 0.4's word on a /compact with nothing to compact
		if !waits || !t.noSteer {
			return nil, nil
		}
		if out, _ = s.compactionLocked(ev); out != nil {
			done = t
		}
	case "Error":
		if !waits {
			return nil, nil
		}
		// 0.4 says why a /compact failed here: its call says it, and the
		// turn ends as one that ran. Any other is an input refused.
		if t.noSteer {
			out, _ = s.compactionLocked(ev)
		}
		if out == nil {
			s.endLocked(t, nil, errors.New(said(ev.Payload)))
			return nil, nil
		}
		done = t
	default:
		var over bool
		if out, over = s.compactionLocked(ev); over && waits {
			done = t
		}
	}
	return out, done
}
