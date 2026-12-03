package opencode

import (
	"encoding/json"
	"testing"
)

// opencode's child updates, shaped as 2.4.3 sent them (its statuses read
// in its bundled ACP code), read as ACP's subagents RFD says them.
func TestChildUpdate(t *testing.T) {
	const head = `{"rootSessionId":"ses_root","childSessionId":"ses_kid","parentSessionId":"ses_root","depth":1,"title":"Tidy the notes",`
	for _, c := range []struct {
		params, session, state, stopReason string
		titled                             bool
	}{
		{head + `"type":"status","status":"created"}`, "ses_root", "", "", true},
		{head + `"type":"status","status":"running"}`, "ses_root", "running", "", true},
		{head + `"type":"status","status":"completed"}`, "ses_root", "idle", "end_turn", true},
		{head + `"type":"status","status":"interrupted"}`, "ses_root", "idle", "cancelled", true},
		{head + `"type":"status","status":"failed","error":{"message":"no model"}}`, "ses_root", "idle", "error", true},
		{head + `"type":"status","status":"paused"}`, "ses_root", "", "", true},
		// a subagent's own subagent works for that subagent's session
		{`{"rootSessionId":"ses_root","childSessionId":"ses_grandkid","parentSessionId":"ses_kid","depth":2,"type":"status","status":"running"}`, "ses_kid", "running", "", false},
	} {
		n, ok := harness.ChildUpdate(childUpdate, json.RawMessage(c.params))
		if !ok || string(n.SessionID) != c.session || n.Update.SessionUpdate != "subagent_update" {
			t.Errorf("%s: %v %+v", c.params, ok, n)
			continue
		}
		su := n.Update.SubagentUpdate
		if su.SessionID != "ses_kid" && su.SessionID != "ses_grandkid" || (su.Title.Value != nil) != c.titled {
			t.Errorf("%s: %+v", c.params, su)
		}
		st := su.State.Value
		switch {
		case c.state == "" && st != nil, c.state != "" && (st == nil || st.State != c.state):
			t.Errorf("%s: state %+v", c.params, st)
		case c.state == "idle" && st.Idle.StopReason != c.stopReason:
			t.Errorf("%s: stop reason %q", c.params, st.Idle.StopReason)
		case c.state == "running" && st.Running == nil:
			t.Errorf("%s: no running state", c.params)
		}
	}

	update := head + `"type":"update","update":{"sessionUpdate":"agent_message_chunk","messageId":"msg_1","content":{"type":"text","text":"Done."},"_meta":{"opencode/child-session":{"id":"ses_kid"}}}}`
	n, ok := harness.ChildUpdate(childUpdate, json.RawMessage(update))
	if !ok || n.SessionID != "ses_kid" || n.Update.AgentMessageChunk == nil || n.Update.AgentMessageChunk.Content.Text.Text != "Done." {
		t.Errorf("an update: %v %+v", ok, n)
	}

	for _, c := range []struct{ method, params string }{
		{"_opencode/other", update},
		{"session/update", update},
		{childUpdate, `{"type":"update"}`}, // no child
		{childUpdate, `{"childSessionId":"ses_kid","type":"status","status":"running"}`}, // no parent
		{childUpdate, `{"childSessionId":"ses_kid","type":"update","update":"text"}`},
		{childUpdate, `{"childSessionId":"ses_kid","type":"permission"}`},
		{childUpdate, `[1]`},
	} {
		if n, ok := harness.ChildUpdate(c.method, json.RawMessage(c.params)); ok {
			t.Errorf("%s %s read as %+v", c.method, c.params, n)
		}
	}
}

func TestChildSession(t *testing.T) {
	for output, want := range map[string]string{
		`{"metadata":{"sessionID":"ses_kid","status":"running","truncated":false}}`: "ses_kid",
		`{"metadata":{"count":2,"truncated":false}}`:                                "",
		`{"metadata":{"shellID":"sh_1","pid":7}}`:                                   "",
		`"a string"`: "",
		`null`:       "",
	} {
		if got := harness.ChildSession(json.RawMessage(output)); got != want {
			t.Errorf("%s: %q", output, got)
		}
	}
}
