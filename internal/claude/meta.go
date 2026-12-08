package claude

import (
	"encoding/json"

	"github.com/afrase/nushi/internal/model"
)

// meta is an ACP _meta object (model.Meta says why it is an open map).
// What claude-acp-go puts under "claudeCode" is read here as one struct
// (readClaudeCode), its usage keys through usageModel and rateLimit, and
// what Nushi sends it is written from structs (hostOptionsMeta,
// model.ForkAfterMeta), never indexed at the call site.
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
	Kind, Level     string // a notice's: "informational", and its level (Notice)
	ParentToolUseID string // the subagent call an update comes from (Parent)
	Timestamp       string // when a replayed message was sent (Sent)
	ToolName        string // the call's tool
	Task            taskMeta
	ToolResponse    *toolResponse // nil when the update has none
}

// taskMeta is a task's word on itself: _meta.claudeCode.task (Task).
type taskMeta struct {
	ID, Type, Status, Summary string
}

// toolResponse is what Nushi reads of a call's toolResponse, its
// PostToolUse hook's answer: of an Agent call (the subagent's model,
// id, worktree and totals), a Bash or Monitor call (its background
// task), a Workflow call (the run it launched) and EnterWorktree (where
// Claude works now). Its numbers come as JSON's, float64.
type toolResponse struct {
	AgentID          string
	BackgroundTaskID string
	ResolvedModel    string
	RunID            string
	Summary          string
	TaskID           string
	TaskType         string
	TotalDurationMs  *float64
	TotalTokens      *float64
	WorkflowName     string
	WorktreePath     string
}

// readClaudeCode reads m's claudeCode key as it comes off the wire:
// objects as encoding/json decodes them, the same type as meta. It reads
// key by key, not by encoding the object and decoding it into tagged
// structs as ante's and pi's readers do: that round trip would turn a
// string's invalid UTF-8 into U+FFFD, and chats refuses a worktree path
// of invalid UTF-8 (worksInLocked) but not one of U+FFFD.
func readClaudeCode(m meta) claudeCodeMeta {
	cc, _ := m[claudeCodeKey].(meta)
	task, _ := cc["task"].(meta)
	out := claudeCodeMeta{
		Kind: metaText(cc, "kind"), Level: metaText(cc, "level"), ParentToolUseID: metaText(cc, "parentToolUseId"),
		Timestamp: metaText(cc, "timestamp"), ToolName: metaText(cc, "toolName"),
		Task: taskMeta{ID: metaText(task, "id"), Type: metaText(task, "type"), Status: metaText(task, "status"), Summary: metaText(task, "summary")},
	}
	if resp, _ := cc["toolResponse"].(meta); resp != nil {
		out.ToolResponse = &toolResponse{
			AgentID: metaText(resp, "agentId"), BackgroundTaskID: metaText(resp, "backgroundTaskId"), ResolvedModel: metaText(resp, "resolvedModel"),
			RunID: metaText(resp, "runId"), Summary: metaText(resp, "summary"), TaskID: metaText(resp, "taskId"), TaskType: metaText(resp, "taskType"),
			TotalDurationMs: metaNumber(resp, "totalDurationMs"), TotalTokens: metaNumber(resp, "totalTokens"),
			WorkflowName: metaText(resp, "workflowName"), WorktreePath: metaText(resp, "worktreePath"),
		}
	}
	return out
}

// metaText is the string under key in a decoded object, "" when there is none.
func metaText(o meta, key string) string {
	s, _ := o[key].(string)
	return s
}

// metaNumber is the number under key in a decoded object, nil when there is
// none.
func metaNumber(o meta, key string) *float64 {
	if f, ok := o[key].(float64); ok {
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
