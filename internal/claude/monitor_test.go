package claude

import (
	"encoding/json"
	"strings"
	"testing"

	"github.com/afrase/nushi/internal/model"
)

// A Monitor call's watch is a background command with no output file: its
// task id is its result's taskId, and its title names it by its
// description; a Monitor call with no task id yet isn't one.
func TestAMonitorIsABackgroundCommand(t *testing.T) {
	var h Harness
	it := model.Item{Title: "Monitor"}
	meta := map[string]any{"claudeCode": map[string]any{"toolName": "Monitor"}}
	input := json.RawMessage(`{"command":"until test -f build.done; do sleep 5; done","description":"Watch the build"}`)
	h.ToolCall(&it, meta, input)
	if _, _, ok := h.BackgroundCommand(it); ok || it.Title != "Monitor: Watch the build" {
		t.Errorf("before its result: %q, a background command: %v", it.Title, ok)
	}
	meta = map[string]any{"claudeCode": map[string]any{"toolName": "Monitor", "toolResponse": map[string]any{"taskId": "bwatch42", "timeoutMs": 300000.0}}}
	h.ToolCall(&it, meta, nil)
	if id, file, ok := h.BackgroundCommand(it); !ok || id != "bwatch42" || file != "" || it.Title != "Monitor: Watch the build" {
		t.Errorf("after its result: %q, %q, %v (%q)", id, file, ok, it.Title)
	}
}

// A task's title is its call's description, else its title, on one line,
// secrets masked and cut.
func TestTaskTitle(t *testing.T) {
	var h Harness
	key := "sk-ant-" + "api03-Zr8fakeFAKEfake0123456789abcdef"
	for _, tc := range []struct {
		call model.Item
		want string
	}{
		{model.Item{Title: "make test", Input: `{"command":"make test","description":"Run the tests"}`}, "Run the tests"},
		{model.Item{Title: "make\n  test", Input: `{"command":"make test"}`}, "make test"},
		{model.Item{Title: "Monitor: Watch", Input: `not json`}, "Monitor: Watch"},
	} {
		if got := h.TaskTitle(tc.call); got != tc.want {
			t.Errorf("TaskTitle(%+v) = %q, want %q", tc.call, got, tc.want)
		}
	}
	if got := h.TaskTitle(model.Item{Title: "curl -H " + key}); strings.Contains(got, key) {
		t.Errorf("a key shows: %q", got)
	}
	if got := h.TaskTitle(model.Item{Title: strings.Repeat("long words ", 40)}); len(got) > taskTitleText {
		t.Errorf("%d bytes, want at most %d", len(got), taskTitleText)
	}
}
