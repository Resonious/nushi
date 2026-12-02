package acptest

// What Claude's agent sends for a Monitor call and for its end, as
// claude-acp-go v0.8.3 sent it for Claude Code 2.1.334 (an investigation's
// recordings; docs/facts/claude.md): the call, its task "running" (a
// local_bash task, as a background command's), its result naming the task,
// and the turn's end. Its watch ends when the test says
// (History.EndBackground): its task "completed", and nothing more; Claude's
// own turn on that end comes at the next EndBackground, as a real claude's
// starts seconds after the end.

// monitorTask is the fake Monitor's task id.
const monitorTask = "bwatch42"

// monitor plays a Monitor call that starts a watch, then a message.
func (a *Agent) monitor(session string) {
	claudeCode := func(fields map[string]any) map[string]any { return map[string]any{"claudeCode": fields} }
	a.update(session, map[string]any{"sessionUpdate": "tool_call", "toolCallId": "watch1", "title": "Monitor", "kind": "other", "status": "pending",
		"rawInput": map[string]any{}, "_meta": claudeCode(map[string]any{"toolName": "Monitor"})})
	a.update(session, map[string]any{"sessionUpdate": "tool_call_update", "toolCallId": "watch1",
		"rawInput": map[string]any{"command": "until test -f build.done; do sleep 5; done", "description": "Watch the build"},
		"_meta":    claudeCode(map[string]any{"toolName": "Monitor"})})
	a.live(session, a.monitorUpdate("running"))
	a.update(session, map[string]any{"sessionUpdate": "tool_call_update", "toolCallId": "watch1",
		"_meta": claudeCode(map[string]any{"toolName": "Monitor", "toolResponse": map[string]any{"taskId": monitorTask, "timeoutMs": 300000, "persistent": false}})})
	a.update(session, map[string]any{"sessionUpdate": "tool_call_update", "toolCallId": "watch1", "status": "completed",
		"content": []map[string]any{{"type": "content", "content": map[string]any{"type": "text",
			"text": "Monitor started (task " + monitorTask + ", expires in 5m unless the source ends first)."}}},
		"_meta": claudeCode(map[string]any{"toolName": "Monitor"})})
	a.say(session, "Watching the build.")
	a.History.background(session, func() {
		a.live(session, a.monitorUpdate("completed"))
		a.History.background(session, func() { // Claude's own turn on the end, later
			a.update(session, map[string]any{"sessionUpdate": "agent_message_chunk", "messageId": "msg_watch_done",
				"content": map[string]any{"type": "text", "text": "The build is done."}})
			a.live(session, map[string]any{"sessionUpdate": "usage_update", "used": 140, "size": 1000, "cost": map[string]any{"amount": 0.1, "currency": "USD"}})
		})
	})
}

// monitorUpdate is an update of the Monitor's call with only its task, in
// status.
func (a *Agent) monitorUpdate(status string) map[string]any {
	return map[string]any{"sessionUpdate": "tool_call_update", "toolCallId": "watch1", "_meta": map[string]any{"claudeCode": map[string]any{
		"toolName": "Monitor", "task": map[string]any{"id": monitorTask, "type": "local_bash", "status": status}}}}
}
