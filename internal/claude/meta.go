package claude

import (
	"encoding/json"

	"github.com/afrase/nushi/internal/model"
)

// meta is an ACP _meta object (model.Meta says why it is an open map).
// What claude-acp-go puts under "claudeCode" is read here as one struct
// (readClaudeCode), its usage keys through usageModel and rateLimit, and
// what Nushi sends it is written from structs (hostOptionsMeta,
// model.ForkAfterMeta), never indexed in place.
type meta = model.Meta

// The _meta keys claude-acp-go writes that Nushi reads.
const (
	claudeCodeKey = "claudeCode"        // an update's claudeCode object (readClaudeCode)
	usageModelKey = "_claude/model"     // a usage_update's model (usageModel)
	rateLimitKey  = "_claude/rateLimit" // a usage_update's rate limit (rateLimit)
)

// claudeCodeMeta is what Nushi reads of the _meta.claudeCode claude-acp-go
// puts on an update (docs/facts/claude.md). A key that is missing or of
// another type is left empty.
type claudeCodeMeta struct {
	Kind            string        `json:"kind"`            // a notice's: "informational" (Notice)
	Level           string        `json:"level"`           // and its level
	ParentToolUseID string        `json:"parentToolUseId"` // the subagent call an update comes from (Parent)
	Timestamp       string        `json:"timestamp"`       // when a replayed message was sent (Sent)
	ToolName        string        `json:"toolName"`        // the call's tool
	Task            taskMeta      `json:"task"`
	ToolResponse    *toolResponse `json:"-"` // nil when the update has none (readClaudeCode)
}

// taskMeta is a task's word on itself: _meta.claudeCode.task (Task).
type taskMeta struct {
	ID      string `json:"id"`
	Type    string `json:"type"`
	Status  string `json:"status"`
	Summary string `json:"summary"`
}

// toolResponse is what Nushi reads of a call's toolResponse, its
// PostToolUse hook's answer: of an Agent call (the subagent's model,
// id, worktree and totals), a Bash or Monitor call (its background
// task), a Workflow call (the run it launched) and EnterWorktree (where
// Claude works now). Its numbers come as JSON's, float64.
type toolResponse struct {
	AgentID          string   `json:"agentId"`
	BackgroundTaskID string   `json:"backgroundTaskId"`
	ResolvedModel    string   `json:"resolvedModel"`
	RunID            string   `json:"runId"`
	Summary          string   `json:"summary"`
	TaskID           string   `json:"taskId"`
	TaskType         string   `json:"taskType"`
	TotalDurationMs  *float64 `json:"-"` // read raw (toolResponseWire)
	TotalTokens      *float64 `json:"-"`
	WorkflowName     string   `json:"workflowName"`
	WorktreePath     string   `json:"worktreePath"`
}

// claudeCodeWire is claudeCode as decoded, its toolResponse kept raw so
// one that is no object reads as none rather than as an empty one.
type claudeCodeWire struct {
	claudeCodeMeta
	ToolResponse json.RawMessage `json:"toolResponse"`
}

// readClaudeCode reads m's claudeCode key: a map as it comes off the
// wire.
func readClaudeCode(m meta) claudeCodeMeta {
	cc := model.ReadKeyed[claudeCodeWire](m, claudeCodeKey)
	out := cc.claudeCodeMeta
	if len(cc.ToolResponse) > 0 && cc.ToolResponse[0] == '{' {
		var resp toolResponseWire
		_ = json.Unmarshal(cc.ToolResponse, &resp) // a field of another type is left empty, the rest read
		out.ToolResponse = &resp.toolResponse
		out.ToolResponse.TotalDurationMs = numberOrNil(resp.TotalDurationMs)
		out.ToolResponse.TotalTokens = numberOrNil(resp.TotalTokens)
	}
	return out
}

// toolResponseWire is toolResponse as decoded, its numbers kept raw:
// decoded into a *float64, a value of another type would leave a zero
// behind where there is none.
type toolResponseWire struct {
	toolResponse
	TotalDurationMs json.RawMessage `json:"totalDurationMs"`
	TotalTokens     json.RawMessage `json:"totalTokens"`
}

// numberOrNil is raw as a number, nil when it is none (jsonNumber).
func numberOrNil(raw json.RawMessage) *float64 {
	if f, ok := jsonNumber(raw); ok {
		return &f
	}
	return nil
}

// usageModel is the model a usage_update's _meta names, "" for none.
func usageModel(m meta) string {
	s, _ := m[usageModelKey].(string)
	return s
}

// rateLimit is a usage_update's _claude/rateLimit as JSON, and whether
// it has one: a map off the wire, or json.RawMessage when the agent runs
// in the same process.
func rateLimit(m meta) ([]byte, bool) {
	v, ok := m[rateLimitKey]
	if !ok {
		return nil, false
	}
	b, err := json.Marshal(v)
	return b, err == nil
}

// hostOptions is a session request's _meta.claudeCode.options: the host
// options claude-acp-go passes Claude Code (Info).
type hostOptions struct {
	Env      map[string]string `json:"env,omitempty"`
	Settings *hostSettings     `json:"settings,omitempty"`
}

// hostSettings is Claude Code's programmatic settings, as --settings
// would give them.
type hostSettings struct {
	Ultracode bool `json:"ultracode"`
}

// sessionMeta is a session request's _meta: the host options under
// claudeCode.
type sessionMeta struct {
	ClaudeCode struct {
		Options hostOptions `json:"options"`
	} `json:"claudeCode"`
}

// hostOptionsMeta is a session request's _meta holding o.
func hostOptionsMeta(o hostOptions) meta {
	var v sessionMeta
	v.ClaudeCode.Options = o
	// As the agent reads it, so chats can merge SessionMeta and
	// UltracodeMeta object by object, both sets of options reaching the
	// agent in one.
	return model.Decoded(v)
}
