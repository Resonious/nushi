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
