package acptest

// What opencode 2.4.3 does with a task it leaves running
// (docs/facts/opencode.md): a subagent always runs in the background, and
// a shell may. The call completes at once saying so, and the prompt is
// answered. When the task ends, opencode runs a model step of its own on
// the parent session, which the client sees as the agent's updates with
// no usage report after them, nor anything else to end them. Here a task
// ends when the test says (History.EndBackground), so its updates come
// after the client has seen the turn end.

// opencodeBackgroundSubagent plays a subagent's call: it completes with
// opencode's note that the subagent works in the background, the child's
// session says a line, and the turn ends. Once ended, the child says one
// more and completes, and the parent replies to its result.
func (a *Agent) opencodeBackgroundSubagent(session string) string {
	input := map[string]any{"agent": "general", "description": subagentJob, "prompt": "Count the files."}
	id := a.opencodeTool(session, "subagent", "think", input, []map[string]any{})
	c := opencodeChild{a: a, root: session, id: "ses_child_of_" + id}
	c.status("created")
	a.update(session, map[string]any{"sessionUpdate": "tool_call_update", "toolCallId": id, "status": "in_progress", "kind": "think", "title": "subagent",
		"locations": []any{}, "rawInput": input})
	a.update(session, opencodeEnd(id, "The subagent is working in the background (sessionID: "+c.id+"). You will receive a <background-result kind=\"subagent\"> message when it goes idle.",
		false, map[string]any{"sessionID": c.id, "status": "running", "truncated": false}))
	c.status("running")
	c.say("Counting.")
	a.say(session, "It counts in the background.")
	a.opencodeUsage(session)
	a.History.background(session, func() {
		c.say("Two files.")
		c.status("completed")
		a.opencodeOwnStep(session, "bg1", "The subagent found two files.")
	})
	return "end_turn"
}

// opencodeBackgroundShell plays a shell call moved to the background: it
// completes at once with where its output goes, and the turn ends. Once
// the command has ended, the agent replies to its notice.
func (a *Agent) opencodeBackgroundShell(session string) string {
	input := map[string]any{"command": "make slow-thing", "background": true}
	id := a.opencodeTool(session, "shell", "execute", input, []map[string]any{})
	a.update(session, opencodeEnd(id, "Command moved to the background (shell ID: sh_fake1).\nPID: 4242\nOutput is streaming to: shell/sh_fake1.out",
		false, map[string]any{"status": "running", "truncated": false, "shellID": "sh_fake1", "pid": 4242}))
	a.say(session, "It runs in the background.")
	a.opencodeUsage(session)
	a.History.background(session, func() { a.opencodeOwnStep(session, "bg2", "The command printed done.") })
	return "end_turn"
}

// opencodeOwnStep is a model step opencode runs on its own: a thought and
// a message, with no usage report after them.
func (a *Agent) opencodeOwnStep(session, id, text string) {
	a.update(session, map[string]any{"sessionUpdate": "agent_thought_chunk", "messageId": "msg_" + id + ":reasoning:0",
		"content": map[string]any{"type": "text", "text": "A result came."}})
	a.update(session, map[string]any{"sessionUpdate": "agent_message_chunk", "messageId": "msg_" + id,
		"content": map[string]any{"type": "text", "text": text}})
}

// opencodeUsage is the usage report opencode sends as a prompt ends.
func (a *Agent) opencodeUsage(session string) {
	a.live(session, map[string]any{"sessionUpdate": "usage_update", "used": 1207, "size": 100000, "cost": map[string]any{"amount": 0, "currency": "USD"}})
}

// background keeps what a session's script does once a task it left
// running ends, for EndBackground.
func (h *History) background(session string, f func()) {
	h.mu.Lock()
	defer h.mu.Unlock()
	if h.ending == nil {
		h.ending = map[string][]func(){}
	}
	h.ending[session] = append(h.ending[session], f)
}

// EndBackground ends the tasks session's scripts left running in the
// background, in order: the agent sends what it does as each ends. It
// says whether there were any.
func (h *History) EndBackground(session string) bool {
	h.mu.Lock()
	ending := h.ending[session]
	delete(h.ending, session)
	h.mu.Unlock()
	for _, f := range ending {
		f()
	}
	return len(ending) > 0
}
