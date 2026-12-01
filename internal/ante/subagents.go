package ante

import (
	"bytes"
	"cmp"
	"encoding/json"
	"errors"
	"io/fs"
	"path/filepath"
	"regexp"
	"slices"
	"strconv"
	"strings"

	acp "github.com/afrase/acp-go/unstable"

	"github.com/afrase/nushi/internal/model"
	"github.com/afrase/nushi/internal/regularfile"
	"github.com/afrase/nushi/internal/toolcall"
)

// agentTool is the tool that starts a subagent. A subagent lives and ends
// within its call: Ante has no background subagent, no op for a stop of one
// alone and none for a message to one (docs/facts/ante.md).
const agentTool = "Agent"

// maxSubagentLog bounds a subagent's event log, read whole.
const maxSubagentLog = 64 << 20

// Ante passes a subagent's work to its parent only as ToolUpdate lines on
// the Agent call: `Tool(key="value", n=3)` for a call the subagent starts
// (a string in JSON's quotes, cut short with "…"), and the first line of
// what it says, its report's too, cut at 120. The tool names are capitalized
// (Ante's) or an MCP tool's.
var (
	stepLine = regexp.MustCompile(`(?s)^([A-Z]\w*|mcp__[\w.-]+)\((.*)\)$`)
	stepKey  = regexp.MustCompile(`^\w+$`)
	nextKey  = regexp.MustCompile(`, \w+=`)
)

// readStep reads a line about a call the subagent starts; its values are
// cut short, so what it gives shows a call only until its log is read.
func readStep(line string) (toolUse, bool) {
	m := stepLine.FindStringSubmatch(line)
	if m == nil {
		return toolUse{}, false
	}
	args, ok := stepArgs(m[2])
	if !ok {
		return toolUse{}, false
	}
	raw, _ := json.Marshal(args)
	return toolUse{Name: m[1], Args: raw}, true
}

// stepArgs reads a line's `key="value", n=3`.
func stepArgs(s string) (map[string]string, bool) {
	args := map[string]string{}
	for s != "" {
		key, rest, ok := strings.Cut(s, "=")
		if !ok || !stepKey.MatchString(key) {
			return nil, false
		}
		if end := stringEnd(rest); end > 0 {
			var value string
			if json.Unmarshal([]byte(rest[:end]), &value) != nil { // cut inside an escape
				value = rest[1 : end-1]
			}
			args[key], rest = value, rest[end:]
			if rest != "" && !strings.HasPrefix(rest, ", ") {
				return nil, false
			}
			s = strings.TrimPrefix(rest, ", ")
			continue
		}
		next := nextKey.FindStringIndex(rest)
		if next == nil {
			args[key], s = rest, ""
			continue
		}
		args[key], s = rest[:next[0]], rest[next[0]+2:]
	}
	return args, len(args) > 0
}

// stringEnd is where a JSON string that starts s ends; 0 if none does.
func stringEnd(s string) int {
	if !strings.HasPrefix(s, `"`) {
		return 0
	}
	for i := 1; i < len(s); i++ {
		switch s[i] {
		case '\\':
			i++
		case '"':
			return i + 1
		}
	}
	return 0
}

// stepID names a subagent's nth tool call: Ante's lines don't carry the
// call's id, so the nth line and the nth call of its log are one step, the
// same live and replayed.
func stepID(call string, n int) string { return call + ".step" + strconv.Itoa(n) }

// stepStartLocked shows a call the subagent of call starts: running, as the
// one before it no longer is (a line is all there is of its end).
func (s *session) stepStartLocked(call string, t toolUse) []acp.SessionUpdate {
	var out []acp.SessionUpdate
	n := s.steps[call]
	if n > 0 {
		prev := stepID(call, n)
		delete(s.tools, prev)
		out = append(out, toolcall.Update(acp.ToolCallUpdate{ToolCallID: acp.ToolCallID(prev), Status: "completed"}))
	}
	s.steps[call] = n + 1
	t.ID, t.parent = stepID(call, n+1), call
	u := s.announceLocked(t, "in_progress", nil)
	u.ToolCall.Content = nil // from values cut short
	return append(out, u)
}

// subagentEndLocked shows the steps of the subagent of call, which ended as
// status says, from its log: the whole calls, the same live and replayed.
// What the log doesn't end (or has no log to tell) ends with the subagent.
// Its text stays out: the lines have only the start of it, its log can't be
// put back between steps already shown, and its report is its result.
func (s *session) subagentEndLocked(call string, log []event, status acp.ToolCallStatus) []acp.SessionUpdate {
	var out []acp.SessionUpdate
	steps := map[string]string{}
	for _, ev := range log {
		switch ev.Name {
		case "ToolStart":
			var t toolUse
			if json.Unmarshal(ev.Payload, &t) != nil {
				continue
			}
			n := len(steps) + 1
			steps[t.ID] = stepID(call, n)
			t.ID, t.parent = stepID(call, n), call
			out = append(out, s.announceLocked(t, "in_progress", nil))
		case "ToolEnd":
			var p toolEnd
			if json.Unmarshal(ev.Payload, &p) != nil {
				continue
			}
			p.ID = cmp.Or(steps[p.ID], call+"."+p.ID) // denied before it started: no line, no number
			out = append(out, s.toolEndLocked(p, call)...)
		}
	}
	for n := range max(s.steps[call], len(steps)) {
		if id := stepID(call, n+1); s.tools[id] != "" {
			delete(s.tools, id)
			out = append(out, toolcall.Update(acp.ToolCallUpdate{ToolCallID: acp.ToolCallID(id), Status: status}))
		}
	}
	delete(s.steps, call)
	return out
}

// subagentLog reads the event log of the subagent of an Agent call that ends,
// for the steps its parent's events don't hold. Its result names it, unless
// it was cancelled: then its log's first line names the call. Ante keeps the
// log under the session that ran it, which a fork of that session isn't.
// Nothing is read for an id that isn't one of Ante's. It runs without the
// session's lock.
func (s *session) subagentLog(ev event) []event {
	if ev.Name != "ToolEnd" {
		return nil
	}
	var p struct {
		ID     string `json:"tool_use_id"`
		Name   string `json:"tool_name"`
		Result struct {
			SessionID string `json:"session_id"`
		} `json:"result_json"`
	}
	_ = json.Unmarshal(ev.Payload, &p)
	if p.Name != agentTool {
		return nil
	}
	sessions := filepath.Join(s.b.home, "sessions")
	if !isSubagentID(p.Result.SessionID) {
		logs, _ := filepath.Glob(filepath.Join(sessions, s.id, "subagents", "*", "events.jsonl"))
		for _, path := range logs {
			if log := readLog(path); launchedBy(log, p.ID) {
				return log
			}
		}
		return nil
	}
	if log := readLog(filepath.Join(sessions, s.id, "subagents", p.Result.SessionID, "events.jsonl")); log != nil {
		return log
	}
	logs, _ := filepath.Glob(filepath.Join(sessions, "*", "subagents", p.Result.SessionID, "events.jsonl"))
	if len(logs) == 0 {
		return nil
	}
	return readLog(logs[0])
}

// readLog reads a saved event log; nil if it can't.
func readLog(path string) []event {
	raw, err := regularfile.Read(path, maxSubagentLog)
	if err != nil {
		if !errors.Is(err, fs.ErrNotExist) {
			warnf("couldn't read a subagent's log: %v", err)
		}
		return nil
	}
	var out []event
	for line := range bytes.Lines(raw) {
		if ev, ok := readEvent(line); ok {
			out = append(out, ev)
		}
	}
	return out
}

// launchedBy says a subagent's log is of the subagent of call: its first
// event is Ante's Info "Subagent <id> launched by Agent call <call> in
// session <session>." (its text, or from 0.4 its headline: said).
func launchedBy(log []event, call string) bool {
	if len(log) == 0 || log[0].Name != "Info" {
		return false
	}
	return strings.Contains(said(log[0].Payload), " launched by Agent call "+call+" in session ")
}

// subagentFailed says a subagent's log ends in a failed turn: Ante then ends
// its Agent call Completed all the same, the failure in its report.
func subagentFailed(log []event) bool {
	for _, ev := range slices.Backward(log) {
		if ev.Name == "TurnEnd" {
			var p struct {
				Status json.RawMessage `json:"status"`
			}
			_ = json.Unmarshal(ev.Payload, &p)
			name, _ := variant(p.Status)
			return name != "Completed"
		}
	}
	return false
}

// bridgeMeta reads a key of the bridge's _meta of a tool call.
func bridgeMeta(meta map[string]any, key string) string {
	m, _ := meta["ante"].(map[string]any)
	s, _ := m[key].(string)
	return s
}

// UsageModel is the model a usage_update names (usageUpdate).
func (Harness) UsageModel(meta map[string]any) string { return bridgeMeta(meta, "model") }

// Limits are none: Ante reports no account limits.
func (Harness) Limits(map[string]any) []model.Limit { return nil }

// Parent reads the Agent call a step comes from. There's no SubagentOutput:
// an Agent call lasts as long as its subagent, its output is the report,
// and Ante can't reach a subagent (no id, message box or Stop for one).
func (Harness) Parent(meta map[string]any) string { return bridgeMeta(meta, "parentToolUseId") }

// ToolCall adds what the bridge tells of a call: the Agent call it is a step
// of, its tool's name, and for an Agent call the subagent's type, task and
// asked-for model.
func (h Harness) ToolCall(it *model.Item, meta map[string]any, input json.RawMessage) (ownText bool) {
	it.Parent, it.Tool = cmp.Or(it.Parent, h.Parent(meta)), cmp.Or(bridgeMeta(meta, "toolName"), it.Tool)
	if it.Tool == agentTool {
		var in struct {
			Type   string `json:"subagent_type"`
			Prompt string `json:"prompt"`
			Model  string `json:"model"`
		}
		_ = json.Unmarshal(input, &in)
		it.Agent = cmp.Or(in.Type, it.Agent, agentTool)
		it.Prompt, it.Model = cmp.Or(in.Prompt, it.Prompt), cmp.Or(in.Model, it.Model)
	}
	return false
}
