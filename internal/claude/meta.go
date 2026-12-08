package claude

import "encoding/json"

// meta is an ACP _meta object. acp-go's Meta fields, and so the Harness
// methods that read them, are map[string]any, the library's own type:
// _meta is open by the protocol, any agent may put any key in it. What
// claude-acp-go puts under "claudeCode" is read here as one struct
// (readClaudeCode), and what Nushi sends it is written from structs
// (hostOptionsMeta, forkAtMeta), never indexed in place.
type meta = map[string]any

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
// objects as encoding/json decodes them, map[string]any.
func readClaudeCode(m meta) claudeCodeMeta {
	cc, _ := m["claudeCode"].(map[string]any)
	task, _ := cc["task"].(map[string]any)
	out := claudeCodeMeta{
		Kind: metaText(cc, "kind"), Level: metaText(cc, "level"), ParentToolUseID: metaText(cc, "parentToolUseId"),
		Timestamp: metaText(cc, "timestamp"), ToolName: metaText(cc, "toolName"),
		Task: taskMeta{ID: metaText(task, "id"), Type: metaText(task, "type"), Status: metaText(task, "status"), Summary: metaText(task, "summary")},
	}
	if resp, _ := cc["toolResponse"].(map[string]any); resp != nil {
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
func metaText(o map[string]any, key string) string {
	s, _ := o[key].(string)
	return s
}

// metaNumber is the number under key in a decoded object, nil when there is
// none.
func metaNumber(o map[string]any, key string) *float64 {
	if f, ok := o[key].(float64); ok {
		return &f
	}
	return nil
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
	return asMeta(v)
}

// forkMeta is session/fork's _meta that cuts the fork after an agent
// message: `_meta.jetbrains.air.fork`, version 1 (ForkAt).
type forkMeta struct {
	JetBrains struct {
		AIR struct {
			Fork struct {
				MessageID string `json:"messageId"`
				Version   int    `json:"version"`
			} `json:"fork"`
		} `json:"air"`
	} `json:"jetbrains"`
}

// forkAtMeta is the forkMeta of messageID.
func forkAtMeta(messageID string) meta {
	var v forkMeta
	v.JetBrains.AIR.Fork.MessageID, v.JetBrains.AIR.Fork.Version = messageID, 1
	return asMeta(v)
}

// asMeta is a _meta Nushi sends as the agent reads it: nested maps, as
// JSON decodes them. So chats can merge a harness's SessionMeta and
// UltracodeMeta object by object, both sets of options reaching the agent
// in one, and a reader in the same process (a test's fake agent) sees
// what an agent across the pipe would.
func asMeta[T sessionMeta | forkMeta](v T) meta {
	b, _ := json.Marshal(v) //nolint:errchkjson // T is strings, a bool and a number: it encodes
	var m meta
	_ = json.Unmarshal(b, &m) // what Marshal wrote decodes
	return m
}
