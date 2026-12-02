package chats

import (
	"bufio"
	"cmp"
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"io/fs"
	"os"
	"path/filepath"
	"slices"
	"strconv"
	"strings"
	"sync"
	"testing"
	"time"

	acp "github.com/afrase/acp-go/unstable"
	"github.com/afrase/claude-acp-go/claudeacp"
	"github.com/afrase/claude-acp-go/claudeagent"
	"github.com/afrase/claude-acp-go/claudeagent/claudetest"
	"github.com/afrase/claude-acp-go/claudeagent/sessions"

	"github.com/afrase/nushi/internal/testcheck"
)

// The Go agent's side of the parity and merge tests: it runs on a
// scenario's cassettes as its claudes and is sent what the recording's
// client sent (claude_parity_test.go).

// replays are a scenario's cassettes as fake claudes, the nth for the
// nth claude the agent starts.
type replays struct {
	mu    sync.Mutex
	fakes []*claudetest.Fake
	next  int
	specs []claudeagent.Spec // how the agent started each
	// started, when set, sees the nth claude (from 1) as it starts, and
	// waiting each time the replay waits for the Go agent's updates: a
	// test's hold on what a claude writes (claude_taskwords_test.go).
	started func(n int, p *claudeagent.Proc)
	waiting func()
}

// readReplays reads dir's cli.jsonl, cli-2.jsonl and on, as claude-tee
// names them.
func readReplays(t *testing.T, dir string) *replays {
	t.Helper()
	r := &replays{}
	adapter := adapterRecording(t, dir)
	for n := 1; ; n++ {
		name := "cli.jsonl"
		if n > 1 {
			name = fmt.Sprintf("cli-%d.jsonl", n)
		}
		f, err := os.Open(filepath.Join(dir, name))
		if errors.Is(err, os.ErrNotExist) {
			return r
		}
		testcheck.NoErr(t, err)
		c, err := claudetest.ReadCassette(f)
		_ = f.Close()
		testcheck.NoErr(t, err)
		// The Go agent asks claude for a title after a turn, on a
		// goroutine of its own, so when it asks isn't in a cassette's
		// order: it is answered (with none) whenever it comes, and a
		// recording's ask isn't expected.
		fake := claudetest.Replay(forGoAgent(c, adapter))
		fake.Respond(`{"type":"control_request","request":{"subtype":"generate_session_title"}}`,
			`{"type":"control_response","response":{"subtype":"success","request_id":"$req","response":{"title":null}}}`)
		r.fakes = append(r.fakes, fake)
	}
}

// Spawn starts the next claude.
func (r *replays) Spawn(ctx context.Context, s claudeagent.Spec) (*claudeagent.Proc, error) {
	r.mu.Lock()
	defer r.mu.Unlock()
	if r.next == len(r.fakes) {
		return nil, fmt.Errorf("the Go agent started claude %d times, the recording %d", r.next+1, len(r.fakes))
	}
	r.next++
	r.specs = append(r.specs, s)
	p, err := r.fakes[r.next-1].Spawn(ctx, s)
	if err == nil && r.started != nil {
		r.started(r.next, p)
	}
	return p, err
}

// awaiting is closed once one of the claudes' scripts waits for a line
// like one of matches (claudetest.Fake.Awaiting), or ctx ends.
func (r *replays) awaiting(ctx context.Context, matches ...string) <-chan struct{} {
	out := make(chan struct{})
	var once sync.Once
	r.mu.Lock()
	defer r.mu.Unlock()
	for _, f := range r.fakes {
		for _, match := range matches {
			ch := f.Awaiting(match)
			go func() {
				select {
				case <-ch:
					once.Do(func() { close(out) })
				case <-ctx.Done():
				}
			}()
		}
	}
	return out
}

// midTurn are the lines claude's script must wait for one of before the
// Go agent is sent a client's request that writes claude one mid-turn: a
// steer, a cancel, a prompt queued while another runs. The recorded
// client sent it at that point of claude's run, which the replay plays
// at its own pace; sent sooner, the line would reach claude out of the
// recorded order (a steer ahead of the tool's hook answer, a cancel's
// interrupt ahead of the prompt queued just before). nil for the rest,
// which follow an answer the replay waits for anyway.
//
// Each is the request's own first line, never one an earlier request
// still writes: the script waiting for it has taken those. A cancel's
// isn't any control request: a prompt queued just before writes one
// first, the window's ask, and a cancel sent while the script waits for
// that can reach the Go agent before the prompt does (acp-go runs each
// handler on a goroutine of its own); the prompt is then cancelled
// before claude gets it, and the script, given the interrupt for the ask,
// ends claude and the session (cancel-queued).
func midTurn(method string, prompting bool) []string {
	switch {
	case method == "_session/steering":
		return []string{`{"type":"user"}`}
	case method == "session/prompt" && prompting: // the Go agent asks claude its window first (forGoAgent)
		return []string{`{"type":"control_request","request":{"subtype":"get_context_usage","detail":"summary"}}`}
	case method == "session/cancel": // a queued message's drop, the interrupt, or a subagent's stop (claudeacp's cancel)
		return []string{
			`{"type":"control_request","request":{"subtype":"cancel_async_message"}}`,
			`{"type":"control_request","request":{"subtype":"interrupt"}}`,
			`{"type":"control_request","request":{"subtype":"stop_task"}}`,
		}
	}
	return nil
}

// Err is what went wrong with the claudes' scripts.
func (r *replays) Err() error {
	r.mu.Lock()
	defer r.mu.Unlock()
	var errs []error
	for _, f := range r.fakes {
		errs = append(errs, f.Err())
	}
	return errors.Join(errs...)
}

// runGoAgent runs the Go agent on the cassettes in dir and sends it what
// the recording's client sent, then more's lines, waiting where the
// recording's agent answered or asked; it returns the Go agent's events,
// its sessions under the recording's ids. Before each request that reads
// claude's history (a load, resume or fork) the Go agent's config folder
// gets the history claude had then: history/1 and on, and history/end
// for one of more's.
func runGoAgent(t *testing.T, dir string, rec, more []acpLine) []event {
	t.Helper()
	return runGoAgentOn(t, readReplays(t, dir), dir, rec, more)
}

// runGoAgentOn is runGoAgent with fake as the claudes.
func runGoAgentOn(t *testing.T, fake *replays, dir string, rec, more []acpLine) []event {
	t.Helper()
	toAgentR, toAgentW := io.Pipe()
	fromAgentR, fromAgentW := io.Pipe()
	served := make(chan struct{})
	configDir, cwd := t.TempDir(), t.TempDir()
	go func() {
		_ = claudeacp.Serve(context.Background(), toAgentR, fromAgentW, claudeacp.Config{CLIPath: "/claude", ConfigDir: configDir, Spawn: fake.Spawn})
		_ = fromAgentW.Close()
		close(served)
	}()
	msgs := make(chan rpc)
	go func() {
		defer close(msgs)
		sc := bufio.NewScanner(fromAgentR)
		sc.Buffer(nil, 64<<20)
		for sc.Scan() {
			var m rpc
			if json.Unmarshal(sc.Bytes(), &m) == nil && json.Unmarshal(sc.Bytes(), &m.whole) == nil {
				msgs <- m
			}
		}
	}()
	var events []event
	var marks []string             // each kept update's mark, in order
	updated := map[string]bool{}   // the live sessions the Go agent has sent an update
	goMeters := map[string]meter{} // the Go agent's last usage, by live session
	var whole []any                // every message of the Go agent's, whole, for waitLast
	keep := func(m rpc) bool {
		whole = append(whole, m.whole)
		if m.Method != sessionUpdate {
			return false
		}
		var n acp.SessionNotification
		testcheck.NoErr(t, json.Unmarshal(m.Params, &n))
		events = append(events, event{note: &n})
		marks = append(marks, mark(m.Params))
		updated[string(n.SessionID)] = true
		if u, ok := meterOf(&n); ok {
			goMeters[string(n.SessionID)] = u
		}
		return true
	}
	var held []rpc // what was read past, other than session updates, for next
	// next is the Go agent's next message other than a session update that
	// is what is says; the updates it reads past are kept, the rest held.
	next := func(what string, is func(rpc) bool) rpc {
		if i := slices.IndexFunc(held, is); i >= 0 {
			m := held[i]
			held = slices.Delete(held, i, i+1)
			return m
		}
		guard := time.After(5 * time.Second) // bounds a hang, orders nothing
		for {
			select {
			case m, ok := <-msgs:
				if !ok {
					t.Fatalf("the Go agent ended before %s (claude's script: %v)", what, fake.Err())
				}
				switch {
				case keep(m):
				case is(m):
					return m
				default:
					held = append(held, m)
				}
			case <-guard:
				t.Fatalf("the Go agent never sent %s", what)
			}
		}
	}
	// readUntil reads the Go agent's messages until done says so, for 10 s
	// at most: what it waits for is what the recording had. If the Go
	// agent never sends it the test fails saying what it waited for, and
	// goes on, so the chats compared also say how they differ.
	readUntil := func(what string, done func() bool) {
		if fake.waiting != nil {
			fake.waiting()
		}
		deadline := time.After(10 * time.Second)
		for !done() {
			select {
			case m, ok := <-msgs:
				if !ok {
					return
				}
				if !keep(m) {
					held = append(held, m)
				}
			case <-deadline:
				t.Errorf("waited 10 s for the Go agent to send %s, as the recording had", what)
				return
			}
		}
	}
	// sent waits until the Go agent has sent the update marked want after
	// the last one waited for: the recording had it before the client's
	// next line, which may count on it (a cancel once a subagent runs).
	seen := 0 // the marks waited past
	sent := func(want string) {
		readUntil("the update marked "+want, func() bool {
			i := slices.Index(marks[seen:], want)
			if i >= 0 {
				seen += i + 1
			}
			return i >= 0
		})
	}
	// until reads the Go agent's messages until ch is closed, as sent
	// does, so it goes on meanwhile.
	until := func(ch <-chan struct{}, what string) {
		for {
			select {
			case <-ch:
				return
			case m, ok := <-msgs:
				if !ok {
					t.Fatalf("the Go agent ended before %s (claude's script: %v)", what, fake.Err())
				}
				if !keep(m) {
					held = append(held, m)
				}
			case <-time.After(5 * time.Second): // bounds a hang, orders nothing
				t.Fatalf("never %s (claude's script: %v)", what, fake.Err())
			}
		}
	}
	pending := ""                   // the mark of the recording's last marked update since the client's last line
	ids := map[string]string{}      // the recorded sessions' ids to the live ones
	recUpdated := map[string]bool{} // the recorded sessions the recording has sent an update
	var opened []string             // those whose first update came since the client's last line
	// heard waits until the Go agent has sent each of opened an update, as
	// the recording had: a session's first update makes its chat. sent
	// doesn't wait for it: a new session's first is its commands, unmarked,
	// which the Go agent sends on a goroutine once its answer is written.
	heard := func() {
		for _, sid := range opened {
			live := cmp.Or(ids[sid], sid) // a subagent's session has claude's id
			readUntil("an update in session "+live, func() bool { return updated[live] })
		}
		opened = nil
	}
	recMeters := map[string]meter{} // the recording's last usage, by recorded session
	// metered waits until the Go agent's last usage is the recording's in
	// each session, as the client goes: the Go agent sends a usage again
	// once claude's answer says the context window, on a goroutine of its
	// own (claudeacp's askWindow), so it may come after the next update.
	metered := func() {
		for sid, want := range recMeters {
			live := cmp.Or(ids[sid], sid)
			readUntil(fmt.Sprintf("the usage %+v in session %s", want, live), func() bool { return goMeters[live] == want })
		}
	}
	// sessions is a recorded message with the live sessions' ids.
	sessions := func(msg json.RawMessage) string { return liveIDs(ids).Replace(string(msg)) }
	agentReqs := map[string]agentReq{} // the agent's requests, by the recorded id
	asked := map[string]event{}        // the marked requests, by recorded id
	prompting := map[string]bool{}     // the prompts not answered yet, by recorded id
	reads := 0                         // the requests that read claude's history so far
	// waitLast waits for what the recording's client waited for before it
	// went (a turn claude ran on its own after a background command
	// ended): the Go agent must send it, in the same order, before the
	// recording's end, as the recording's agent did. It looks from where
	// the Go agent was when it was sent the client's last line, as the
	// recorder's waits came after it: what came before can match a wait
	// too (sendmessage's first hand-back, worded as its last).
	lastSent := 0 // len(whole) as the last line went
	waitLast := func() {
		looked := lastSent
		for _, want := range trailingWaits(t, dir) {
			found := func() int { return slices.IndexFunc(whole[looked:], func(m any) bool { return like(want, m) }) }
			for found() < 0 {
				select {
				case m, ok := <-msgs:
					if !ok {
						t.Fatalf("the Go agent ended before what the recording's client waited for (claude's script: %v)", fake.Err())
					}
					if !keep(m) {
						t.Errorf("the Go agent sent %s %s after the recording ended", m.Method, m.ID)
					}
				case <-time.After(5 * time.Second): // bounds a hang, orders nothing
					t.Fatalf("the Go agent never sent what the recording's client waited for: %v", want)
				}
			}
			looked += found() + 1
		}
	}
	for i, l := range append(slices.Clone(rec), more...) {
		if i == len(rec) {
			waitLast()
		}
		var m rpc
		testcheck.NoErr(t, json.Unmarshal(l.Msg, &m))
		switch {
		case l.Dir == "in":
			heard()
			if pending != "" {
				sent(pending)
				pending = ""
			}
			if matches := midTurn(m.Method, len(prompting) > 0); matches != nil {
				until(fake.awaiting(t.Context(), matches...), fmt.Sprintf("claude's script waiting for one of %s, which %s makes", strings.Join(matches, ", "), m.Method))
			}
			if m.Method == "session/prompt" {
				prompting[string(m.ID)] = true
			}
			if slices.Contains([]string{"session/load", "session/resume", "session/fork"}, m.Method) {
				reads++
				history := strconv.Itoa(reads)
				if i >= len(rec) {
					history = "end"
				}
				installHistory(t, filepath.Join(dir, "history", history), configDir, cwd, ids)
			}
			msg, id := l.Msg, json.RawMessage(nil)
			if m.Method == "" { // an answer to the agent's request: under the Go agent's id, in its terms
				req := agentReqs[string(m.ID)]
				id = req.id
				if result := req.answer(m.Result); m.Error == nil {
					msg, _ = json.Marshal(map[string]any{"jsonrpc": "2.0", "id": m.ID, "result": result})
					events = append(events, event{reply: result, id: string(m.ID)})
				}
			}
			if marked(m.Method) {
				e := request(m)
				asked[string(m.ID)] = e
				events = append(events, e)
			}
			_, err := io.WriteString(toAgentW, rewrite(t, sessions(msg), id, cwd)+"\n")
			testcheck.NoErr(t, err)
			lastSent = len(whole)
		case m.Method == sessionUpdate: // the recording's, read by readACP
			if k := mark(m.Params); k != "" {
				pending = k
			}
			var n acp.SessionNotification
			testcheck.NoErr(t, json.Unmarshal(m.Params, &n))
			sid := string(n.SessionID)
			if !recUpdated[sid] {
				recUpdated[sid] = true
				opened = append(opened, sid)
			}
			if u, ok := meterOf(&n); ok {
				recMeters[sid] = u
			}
		case m.Method != "" && m.ID == nil: // another notification (the adapter recording's _auth/status_update): Nushi reads none
		case m.Method != "": // a request of the agent's
			got := next(m.Method, func(g rpc) bool { return g.Method != "" })
			if got.Method != m.Method {
				t.Fatalf("the Go agent sent %s %s, the recording %s", got.Method, got.Params, m.Method)
			}
			agentReqs[string(m.ID)] = agentReq{id: got.ID, method: got.Method, recorded: m.Params, live: got.Params}
			params := recordedIDs(ids).Replace(string(got.Params))
			events = append(events, event{ask: got.Method, params: json.RawMessage(params), id: string(m.ID)})
		default: // the agent's answer to the request with this id
			// Answers to requests open together come in no order: each is
			// written as its handler returns (a prompt queued during a turn
			// can end before the turn's answer is written).
			got := next("the answer to "+string(m.ID), func(g rpc) bool { return g.Method == "" && string(g.ID) == string(m.ID) })
			if string(got.ID) != string(m.ID) || (got.Error == nil) != (m.Error == nil) {
				t.Fatalf("the Go agent answered %s with %s %s, the recording with %s %s (claude's script: %v)", m.ID, got.Result, got.Error, m.Result, m.Error, fake.Err())
			}
			var recS, liveS struct {
				SessionID string `json:"sessionId"`
			}
			_, _ = json.Unmarshal(m.Result, &recS), json.Unmarshal(got.Result, &liveS)
			delete(prompting, string(m.ID))
			if recS.SessionID != "" && liveS.SessionID != "" {
				ids[recS.SessionID] = liveS.SessionID
			}
			if e, ok := asked[string(m.ID)]; ok {
				e.done = true
				events = append(events, e)
			}
		}
	}
	if len(more) == 0 {
		waitLast()
	}
	heard()
	if pending != "" { // the recording's last word came before its client went
		sent(pending)
	}
	if len(more) == 0 { // the chats compared are the recording's
		metered()
	}
	_ = toAgentW.Close() // the client goes: the agent closes its sessions, and claude ends
	for m := range msgs {
		if !keep(m) {
			t.Errorf("the Go agent sent %s %s after the recording ended", m.Method, m.ID)
		}
	}
	<-served
	_ = toAgentR.Close()
	if err := fake.Err(); err != nil {
		t.Errorf("claude's script: %v", err)
	}
	recorded := map[string]string{} // the live ids back to the recorded
	for r, l := range ids {
		recorded[l] = r
	}
	for _, e := range events {
		if e.note != nil && recorded[string(e.note.SessionID)] != "" {
			e.note.SessionID = acp.SessionID(recorded[string(e.note.SessionID)])
		}
	}
	return events
}

// meter is what a usage_update says that a chat shows.
type meter struct{ used, size uint64 }

// meterOf is n's meter, if n is a usage_update.
func meterOf(n *acp.SessionNotification) (meter, bool) {
	u := n.Update.UsageUpdate
	if u == nil {
		return meter{}, false
	}
	return meter{u.Used, u.Size}, true
}

// agentReq is a request of the Go agent's: its id, and what it and the
// recording's request asked.
type agentReq struct {
	id             json.RawMessage
	method         string
	recorded, live json.RawMessage
}

// answer is the recorded client's answer to the recording's request as an
// answer to the Go agent's: a permission option of the same kind, the
// options' ids being each agent's own (Nushi only passes back the one
// picked).
func (r agentReq) answer(result json.RawMessage) json.RawMessage {
	var res acp.RequestPermissionResponse
	if r.method != "session/request_permission" || json.Unmarshal(result, &res) != nil || res.Outcome.Selected == nil {
		return result
	}
	var rec, live acp.RequestPermissionRequest
	_, _ = json.Unmarshal(r.recorded, &rec), json.Unmarshal(r.live, &live)
	i := slices.IndexFunc(rec.Options, func(o acp.PermissionOption) bool { return o.OptionID == res.Outcome.Selected.OptionID })
	if i < 0 {
		return result
	}
	j := slices.IndexFunc(live.Options, func(o acp.PermissionOption) bool { return o.Kind == rec.Options[i].Kind })
	if j < 0 {
		return result
	}
	res.Outcome.Selected.OptionID = live.Options[j].OptionID
	b, err := json.Marshal(res)
	if err != nil {
		return result
	}
	return b
}

// recordedIDs replaces live sessions' ids with the recorded ones, as
// liveIDs the other way.
func recordedIDs(ids map[string]string) *strings.Replacer {
	back := make(map[string]string, len(ids))
	for rec, live := range ids {
		back[live] = rec
	}
	return liveIDs(back)
}

// liveIDs replaces recorded sessions' ids with the live ones, as whole
// JSON strings, never part of one.
func liveIDs(ids map[string]string) *strings.Replacer {
	pairs := make([]string, 0, 2*len(ids))
	for rec, live := range ids {
		pairs = append(pairs, `"`+rec+`"`, `"`+live+`"`)
	}
	return strings.NewReplacer(pairs...)
}

// installHistory gives the Go agent claude's history as the recording
// had it (from, if there is one): the transcripts go into cwd's project
// folder in configDir, under the live sessions' ids.
func installHistory(t *testing.T, from, configDir, cwd string, ids map[string]string) {
	t.Helper()
	if _, err := os.Stat(from); errors.Is(err, fs.ErrNotExist) {
		return // not recorded: none
	}
	to := sessions.Store{ConfigDir: configDir}.ProjectDir(cwd)
	recorded := os.DirFS(from)
	err := fs.WalkDir(recorded, ".", func(path string, d fs.DirEntry, err error) error {
		if err != nil || d.IsDir() {
			return err
		}
		parts := strings.Split(path, "/")
		for i, p := range parts {
			base, ext := strings.CutSuffix(p, ".jsonl")
			if live := ids[base]; live != "" {
				parts[i] = live
				if ext {
					parts[i] += ".jsonl"
				}
			}
		}
		b, err := fs.ReadFile(recorded, path)
		if err != nil {
			return err
		}
		testcheck.Write(t, filepath.Join(append([]string{to}, parts...)...), liveIDs(ids).Replace(string(b)))
		return nil
	})
	testcheck.NoErr(t, err)
}

// rewrite is a recorded message to send the Go agent: under id when given,
// and with cwd for a session request's folder, which must exist here.
func rewrite(t *testing.T, msg string, id json.RawMessage, cwd string) string {
	t.Helper()
	var m map[string]any
	testcheck.NoErr(t, json.Unmarshal([]byte(msg), &m))
	if id != nil {
		m["id"] = id
	}
	if p, _ := m["params"].(map[string]any); p["cwd"] != nil {
		p["cwd"] = cwd
	}
	b, err := json.Marshal(m)
	testcheck.NoErr(t, err)
	return string(b)
}

// mark names a session update that marks a point in a session: a tool
// call's first report or a status of it, a task's word on its call (any
// status: running and completed too, so every scenario with a task
// waits on its words; the reason is a stop's "killed" and "stopped",
// which claude writes before its answer to the stop and the Go agent
// may pass on after it: the replay waits for them before the client's
// next line, a close, as the recorder's pause did), a subagent's
// state, a message; "" for the rest (usage,
// commands, a call's fields), which the two agents send at points of
// their own. Its ids are claude's (calls, tasks, messages, subagents),
// the same in a recording and its replay.
func mark(params json.RawMessage) string {
	var p struct {
		Update struct {
			Kind      string `json:"sessionUpdate"`
			ToolCall  string `json:"toolCallId"`
			Message   string `json:"messageId"`
			SessionID string `json:"sessionId"`
			Status    string `json:"status"`
			State     struct {
				State string `json:"state"`
			} `json:"state"`
			Meta struct {
				ClaudeCode struct {
					Task struct {
						ID     string `json:"id"`
						Status string `json:"status"`
					} `json:"task"`
				} `json:"claudeCode"`
			} `json:"_meta"`
		} `json:"update"`
	}
	if json.Unmarshal(params, &p) != nil {
		return ""
	}
	u := p.Update
	switch u.Kind {
	case "tool_call":
		return u.Kind + " " + u.ToolCall
	case "tool_call_update":
		if u.Status != "" {
			return u.Kind + " " + u.ToolCall + " " + u.Status
		}
		if task := u.Meta.ClaudeCode.Task; task.ID != "" && task.Status != "" {
			return "task " + task.ID + " " + task.Status
		}
	case "subagent_update":
		return u.Kind + " " + u.SessionID + " " + u.State.State
	case "session_message", "agent_message_chunk", "agent_thought_chunk":
		if u.Message != "" {
			return u.Kind + " " + u.Message
		}
	}
	return ""
}
