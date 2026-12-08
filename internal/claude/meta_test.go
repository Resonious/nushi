package claude

import (
	"encoding/json"
	"testing"
)

// The host options a session request's _meta carries reach claude-acp-go
// as written here: a key or a nesting that changes would leave Claude
// Code without its environment or its settings.
func TestSessionMetaOnTheWire(t *testing.T) {
	info := Harness{}.Info()
	for _, tc := range []struct {
		name string
		meta map[string]any
		want string
	}{
		{"SessionMeta", info.SessionMeta, `{"claudeCode":{"options":{"env":{"CLAUDE_CODE_REPORT_FINDINGS":"1"}}}}`},
		{"UltracodeMeta", info.UltracodeMeta, `{"claudeCode":{"options":{"settings":{"ultracode":true}}}}`},
	} {
		got, err := json.Marshal(tc.meta)
		if err != nil || string(got) != tc.want {
			t.Errorf("%s: %s, want %s", tc.name, got, tc.want)
		}
	}
}

// What Nushi reads of claude-acp-go's _meta.claudeCode, off the wire: each
// field as sent, one of another type left empty and the rest read, a
// toolResponse only when it is an object, and the fork and usage keys.
func TestReadClaudeCode(t *testing.T) {
	read := func(s string) meta {
		var m meta
		if err := json.Unmarshal([]byte(s), &m); err != nil {
			t.Fatal(err)
		}
		return m
	}
	full := read(`{"claudeCode":{"kind":"informational","level":"warning","parentToolUseId":"p1","timestamp":"2026-10-25T01:02:03Z",` +
		`"toolName":"Agent","task":{"id":"t1","type":"local_bash","status":"running","summary":"s"},` +
		`"toolResponse":{"agentId":"a1","backgroundTaskId":"b1","resolvedModel":"m1","runId":"r1","summary":"done","taskId":"t2",` +
		`"taskType":"workflow","totalDurationMs":1500,"totalTokens":42.5,"workflowName":"w","worktreePath":"/w","other":[1]}}}`)
	got := readClaudeCode(full)
	ms, tokens := 1500.0, 42.5
	want := claudeCodeMeta{Kind: "informational", Level: "warning", ParentToolUseID: "p1", Timestamp: "2026-10-25T01:02:03Z", ToolName: "Agent",
		Task: taskMeta{ID: "t1", Type: "local_bash", Status: "running", Summary: "s"},
		ToolResponse: &toolResponse{AgentID: "a1", BackgroundTaskID: "b1", ResolvedModel: "m1", RunID: "r1", Summary: "done", TaskID: "t2",
			TaskType: "workflow", TotalDurationMs: &ms, TotalTokens: &tokens, WorkflowName: "w", WorktreePath: "/w"}}
	if got.ToolResponse == nil || *got.ToolResponse.TotalDurationMs != ms || *got.ToolResponse.TotalTokens != tokens {
		t.Fatalf("numbers: %+v", got.ToolResponse)
	}
	got.ToolResponse.TotalDurationMs, got.ToolResponse.TotalTokens = &ms, &tokens
	if g, w := *got.ToolResponse, *want.ToolResponse; g != w {
		t.Errorf("toolResponse:\n%+v\nwant\n%+v", g, w)
	}
	got.ToolResponse, want.ToolResponse = nil, nil
	if got != want {
		t.Errorf("got\n%+v\nwant\n%+v", got, want)
	}

	odd := readClaudeCode(read(`{"claudeCode":{"kind":5,"toolName":"Bash","task":"x","toolResponse":{"agentId":7,"taskId":"t3","totalTokens":"9"}}}`))
	if odd.Kind != "" || odd.ToolName != "Bash" || odd.Task != (taskMeta{}) || odd.ToolResponse == nil ||
		odd.ToolResponse.AgentID != "" || odd.ToolResponse.TaskID != "t3" || odd.ToolResponse.TotalTokens != nil {
		t.Errorf("fields of another type: %+v %+v", odd, odd.ToolResponse)
	}
	for _, s := range []string{`{}`, `{"claudeCode":"x"}`, `{"claudeCode":{"toolResponse":"x"}}`, `{"claudeCode":{"toolResponse":null}}`, `{"claudeCode":{"toolResponse":[1]}}`} {
		if got := readClaudeCode(read(s)); got.ToolResponse != nil || got.ToolName != "" {
			t.Errorf("%s: %+v", s, got)
		}
	}

	// A string's bytes are kept as they came, invalid UTF-8 included:
	// chats refuses such a worktree path (worksInLocked), which a JSON
	// round trip would have turned into a valid one of U+FFFD.
	bad := meta{"claudeCode": meta{"toolName": "EnterWorktree", "toolResponse": meta{"worktreePath": "/wt\xff"}}}
	if got := readClaudeCode(bad); got.ToolResponse == nil || got.ToolResponse.WorktreePath != "/wt\xff" {
		t.Errorf("invalid UTF-8 read as %+v", got.ToolResponse)
	}

	if got := (Harness{}).UsageModel(read(`{"_claude/model":"opus"}`)); got != "opus" {
		t.Errorf("usage model %q", got)
	}
	if got := (Harness{}).UsageModel(read(`{"_claude/model":1}`)); got != "" {
		t.Errorf("usage model of a number %q", got)
	}
	b, err := json.Marshal(Harness{}.ForkAt(nil)("m1"))
	if err != nil || string(b) != `{"jetbrains":{"air":{"fork":{"messageId":"m1","version":1}}}}` {
		t.Errorf("fork: %s", b)
	}
}
