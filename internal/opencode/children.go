package opencode

import (
	"encoding/json"

	acp "github.com/afrase/acp-go/unstable"
)

// childUpdate is opencode's notification of a subagent's session, which
// initialize's _meta asks for (Info). Its method has no extension's
// leading "_".
const childUpdate = "opencode/session/child_update"

// ChildUpdate reads opencode's child update as ACP's subagents RFD says
// it, so the chats feature follows a subagent as it follows one of an
// agent that has the RFD (docs/facts/opencode.md): an update of the
// child's comes on the child's session; its status, with its title (the
// description its call gave it), as a subagent_update on the session it
// works for, which is a subagent's own for a subagent's subagent.
// "created" only announces it; "running" is running, and "completed",
// "interrupted" and "failed" end it done, stopped and failed. An unknown
// status announces it too.
func (Harness) ChildUpdate(method string, params json.RawMessage) (*acp.SessionNotification, bool) {
	if method != childUpdate {
		return nil, false
	}
	var p struct {
		Child  acp.SessionID   `json:"childSessionId"`
		Parent acp.SessionID   `json:"parentSessionId"`
		Title  string          `json:"title"`
		Type   string          `json:"type"`
		Status string          `json:"status"`
		Update json.RawMessage `json:"update"`
	}
	if json.Unmarshal(params, &p) != nil || p.Child == "" {
		return nil, false
	}
	switch p.Type {
	case "update":
		var u acp.SessionUpdate
		if json.Unmarshal(p.Update, &u) != nil {
			return nil, false
		}
		return &acp.SessionNotification{SessionID: p.Child, Update: u}, true
	case "status":
		if p.Parent == "" {
			return nil, false
		}
		su := &acp.SubagentUpdate{SessionID: p.Child, State: childState(p.Status)}
		if p.Title != "" {
			su.Title = acp.Nullable[string]{Value: &p.Title, Present: true}
		}
		return &acp.SessionNotification{SessionID: p.Parent, Update: acp.SessionUpdate{SessionUpdate: "subagent_update", SubagentUpdate: su}}, true
	}
	return nil, false
}

// childState is a child update's status as the RFD's state; absent for
// "created" and any status not known.
func childState(status string) acp.Nullable[acp.StateUpdate] {
	var s acp.StateUpdate
	switch status {
	case "running":
		s = acp.StateUpdate{State: "running", Running: &acp.RunningStateUpdate{}}
	case "completed":
		s = acp.StateUpdate{State: "idle", Idle: &acp.IdleStateUpdate{StopReason: "end_turn", EndTurn: true}}
	case "interrupted":
		s = acp.StateUpdate{State: "idle", Idle: &acp.IdleStateUpdate{StopReason: "cancelled", Cancelled: true}}
	case "failed":
		s = acp.StateUpdate{State: "idle", Idle: &acp.IdleStateUpdate{StopReason: "error", Error: &acp.ErrorStopReason{}}}
	default:
		return acp.Nullable[acp.StateUpdate]{}
	}
	return acp.Nullable[acp.StateUpdate]{Value: &s, Present: true}
}

// ChildSession reads the session of the subagent a subagent call started
// from its raw output, {"metadata": {"sessionID": …}}: since 2.4 as the
// call completes at once, the subagent working on in the background.
func (Harness) ChildSession(output json.RawMessage) string {
	var out struct {
		Metadata struct {
			SessionID string `json:"sessionID"`
		} `json:"metadata"`
	}
	if json.Unmarshal(output, &out) != nil {
		return ""
	}
	return out.Metadata.SessionID
}
