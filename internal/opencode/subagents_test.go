package opencode

import (
	"encoding/json"
	"testing"

	"github.com/afrase/nushi/internal/model"
)

// A subagent call as opencode 2.4.3 sent one: pending with no input, in
// progress with it, then completed without either; the shell call of a
// subagent's session, titled after that session, isn't one.
func TestToolCallReadsASubagentCall(t *testing.T) {
	input := json.RawMessage(`{"agent":"explore","description":"Map the parser","prompt":"List what parses the config."}`)
	it := model.Item{Title: "subagent", ToolKind: "think"}
	harness.ToolCall(&it, nil, json.RawMessage(`{}`))
	if it.Agent != "subagent" || it.Title != "subagent" {
		t.Errorf("pending: %+v", it)
	}
	it.Title = "subagent" // the update in progress names it again
	harness.ToolCall(&it, nil, input)
	harness.ToolCall(&it, nil, nil) // completed
	if it.Agent != "explore" || it.Prompt != "List what parses the config." || it.Title != "Map the parser" || it.AgentID != "" {
		t.Errorf("read as %+v", it)
	}

	nested := model.Item{Title: "Map the parser: subagent", ToolKind: "think"}
	harness.ToolCall(&nested, nil, json.RawMessage(`{"agent":"general","description":"Read one file","prompt":"Read it."}`))
	if nested.Agent != "general" || nested.Title != "Read one file" {
		t.Errorf("a subagent's own subagent call read as %+v", nested)
	}

	for _, it := range []model.Item{
		{Title: "Map the parser: shell", ToolKind: "execute"},
		{Title: "subagent", ToolKind: "other"},
		{Title: "think", ToolKind: "think"},
	} {
		harness.ToolCall(&it, nil, input)
		if it.Agent != "" || it.Prompt != "" {
			t.Errorf("%q (%s) read as a subagent's: %+v", it.Title, it.ToolKind, it)
		}
	}
}
