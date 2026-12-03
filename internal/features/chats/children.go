package chats

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"slices"
	"time"

	acp "github.com/afrase/acp-go/unstable"

	"github.com/afrase/nushi/internal/model"
)

// An agent that shows its subagents as sessions of their own (ACP's
// subagents RFD; model.HarnessInfo.SubagentSessions) announces each on the
// session that started it (subagent_update), sends the subagent's work on the
// child's session, and says when it runs and when it ends, and why. The child's
// first message names the tool call that started it. Its updates are the
// chat's, as the subagent's steps; its end is the subagent's state; and
// cancelling the child's session stops the subagent alone.

// child is one of those sessions, as the chat that owns the agent's
// connection keeps it: the chat (or side chat) the subagent works for,
// the tool call its first message named (or that ChildSessions read it
// from), its title, and what the agent last said of its state ("" before
// it said; see model.Subagent.Said).
type child struct {
	owner         *chat
	launch, title string
	said          model.RunState
}

// childUpdate takes an update about a child session: its announcement or
// state (on the session it works for), or its first message. It says
// whether it took n.
func (c *chat) childUpdate(n *acp.SessionNotification) bool {
	u := n.Update
	var sid acp.SessionID
	switch {
	case u.SubagentUpdate != nil:
		sid = u.SubagentUpdate.SessionID
	case u.SessionMessage != nil:
		sid = n.SessionID
	default:
		return false
	}
	c.mu.Lock()
	ch := c.children[string(sid)]
	if ch == nil && u.SubagentUpdate != nil {
		if owner, _ := c.routeLocked(n.SessionID); owner != nil {
			ch = &child{owner: owner}
			c.children[string(sid)] = ch
		}
	}
	if ch == nil {
		c.mu.Unlock()
		return true
	}
	if m := u.SessionMessage; m != nil && ch.launch == "" {
		ch.launch = string(m.MessageID)
	}
	if su := u.SubagentUpdate; su != nil {
		if said, ok := saidOf(su.State); ok {
			ch.said = said
		}
		if t := su.Title.Value; t != nil {
			ch.title = *t
		}
	}
	got := *ch
	c.mu.Unlock()
	got.owner.mu.Lock()
	got.owner.childSaidLocked(got, string(sid))
	got.owner.mu.Unlock()
	return true
}

// saidOf reads a child's state: "running" while it works or waits on the
// user, its end once idle ("done", "stopped" when cancelled, "failed"; an
// end the agent can't explain, as when its process went, is "stopped").
// An unknown or cleared state says nothing.
func saidOf(st acp.Nullable[acp.StateUpdate]) (model.RunState, bool) {
	s := st.Value
	switch {
	case s == nil:
		return "", false
	case s.Running != nil, s.RequiresAction != nil:
		return model.RunRunning, true
	case s.Idle == nil:
		return "", false
	}
	switch s.Idle.StopReason {
	case "end_turn":
		return model.RunDone, true
	case "cancelled", "":
		return model.RunStopped, true
	}
	return model.RunFailed, true
}

// subagentCallLocked is the subagent call a child session works for: the
// call its first message named; or, when that is a call that passed it a
// message (and so ran it again), or the session never named one, the
// subagent call with the agent's id for it; or, while no call is named
// (an agent that names it only as the call ends, ChildSessions), the
// latest running subagent call titled as the session.
func (c *chat) subagentCallLocked(ch child, sid string) *model.Item {
	id := sid
	if it := c.itemLocked(ch.launch); it != nil && it.Agent != "" {
		return it
	} else if it != nil && it.AgentID != "" {
		id = it.AgentID
	}
	if i := slices.IndexFunc(c.items, func(it model.Item) bool { return it.Agent != "" && it.AgentID == id }); i >= 0 {
		return &c.items[i]
	}
	if ch.launch != "" || ch.title == "" {
		return nil
	}
	for i := len(c.items) - 1; i >= 0; i-- {
		if it := &c.items[i]; it.Agent != "" && callRunning(it.Status) && it.Title == ch.title {
			return it
		}
	}
	return nil
}

// childSaidLocked brings the subagent a child works for up to date with
// what the agent said of it. During a replay the call isn't the
// transcript's yet: restoreLocked comes back to it (childrenSaidLocked).
func (c *chat) childSaidLocked(ch child, sid string) {
	if c.replaying {
		return
	}
	call := c.subagentCallLocked(ch, sid)
	if call == nil || call.Subagent == nil && call.Agent == "" {
		return
	}
	sa := model.Subagent{}
	if call.Subagent != nil {
		sa = *call.Subagent
	}
	said := ch.said
	if sa.Said.Ended() && said.Ended() {
		said = sa.Said // as first said: a replay may tell a stop otherwise
	}
	session := sid // what stops it, where cancelling the session does
	if !c.kind.SubagentSessions {
		session = ""
	}
	if sa.Said == said && sa.Session == session {
		return
	}
	sa.Said, sa.Session = said, session
	call.Subagent = &sa
	c.subagentLocked(call)
	c.publishLocked(*call)
}

// childrenSaidLocked brings every subagent of the chat up to date with what
// the agent said of it, after its transcript was made anew.
func (c *chat) childrenSaidLocked() {
	if c.parent != nil {
		return // a side chat isn't replayed
	}
	for sid, ch := range c.children {
		if ch.owner == c {
			c.childSaidLocked(*ch, sid)
		}
	}
}

// childOfLocked is the subagent call a child session's updates are steps of,
// "" when it isn't known yet (Subagents.Parent may say).
func (c *chat) childOfLocked(ch *child, sid string) string {
	if ch == nil {
		return ""
	}
	if call := c.subagentCallLocked(*ch, sid); call != nil {
		return call.ID
	}
	return ch.launch
}

// ExtNotification takes the agent's notifications outside ACP that its
// harness reads as its subagents' sessions' (ChildSessions), as session
// updates; any other is ignored.
func (c *chat) ExtNotification(ctx context.Context, method string, params json.RawMessage) error {
	if cs := c.kind.childSessions; cs != nil {
		if n, ok := cs.ChildUpdate(method, params); ok {
			return c.SessionUpdate(ctx, n)
		}
	}
	return c.UnimplementedClient.ExtNotification(ctx, method, params)
}

// launched takes the session of the subagent a tool call started, when the
// agent names it in the call's raw output (ChildSessions): that session's
// updates are the call's steps, and what the agent says of it its state.
// n is an update the chat (or a side chat, or a subagent's session, for a
// subagent's own subagent) has taken. A replayed call links nothing: its
// subagent went with the agent that ran it, and what it said is the
// copy's.
func (c *chat) launched(n *acp.SessionNotification) {
	var call acp.ToolCallID
	var output json.RawMessage
	switch u := n.Update; {
	case c.kind.childSessions == nil:
		return
	case u.ToolCall != nil:
		call, output = u.ToolCall.ToolCallID, u.ToolCall.RawOutput
	case u.ToolCallUpdate != nil:
		call, output = u.ToolCallUpdate.ToolCallID, u.ToolCallUpdate.RawOutput
	}
	if len(output) == 0 {
		return
	}
	sid := c.kind.childSessions.ChildSession(output)
	if sid == "" {
		return
	}
	c.mu.Lock()
	if c.replaying {
		c.mu.Unlock()
		return
	}
	ch := c.children[sid]
	if ch == nil {
		owner, _ := c.routeLocked(n.SessionID)
		if owner == nil {
			c.mu.Unlock()
			return
		}
		ch = &child{owner: owner}
		c.children[sid] = ch
	}
	ch.launch = string(call)
	got := *ch
	c.mu.Unlock()
	got.owner.mu.Lock()
	got.owner.childSaidLocked(got, sid)
	got.owner.mu.Unlock()
}

// StopTask stops one of the agent's background tasks: the subagent, the
// background command or the workflow tool call callID started. A
// subagent the agent shows as a session of its own stops when that
// session is cancelled; a command or a workflow, where the agent can,
// with no turn (TaskStopper), at once, mid-turn too; any other is stopped
// by asking the agent (BackgroundTasks.StopTask), as a message of the
// user's that waits for the agent's next chance. Either way it shows as
// stopped only once the agent says so (taskLocked).
func (s *Service) StopTask(ctx context.Context, chatID, callID string) error {
	c, err := s.chat(chatID)
	if err != nil {
		return err
	}
	c.mu.Lock()
	call := c.itemLocked(callID)
	switch {
	case call == nil:
		c.mu.Unlock()
		return errors.New("that task is no longer in the chat")
	case !running(*call) && (call.Workflow == nil || call.Workflow.State != model.RunRunning): // a stalled workflow may still run
		c.mu.Unlock()
		return errors.New("that task isn't running")
	}
	if sa := call.Subagent; sa != nil && sa.Session != "" && c.agent != nil {
		agent, sid := c.agent, sa.Session
		c.logLocked().Info("stopping a subagent", "call", callID)
		c.mu.Unlock()
		return cancelTurn(agent, &acp.CancelNotification{SessionID: acp.SessionID(sid)}, c.svc.timing.stopGrace())
	}
	if task := endableTask(*call); task != "" && c.kind.taskStopper != nil {
		agent, sid, log := c.agent, c.sid, c.logLocked()
		c.mu.Unlock()
		if agent == nil {
			return errors.New("the agent isn't running")
		}
		log.Info("stopping a task", "call", callID)
		ctx, cancel := context.WithTimeout(ctx, time.Minute) // an agent alive but silent
		defer cancel()
		if err := c.kind.taskStopper.EndTask(ctx, agent.Call, sid, task); err != nil {
			log.Warn("task not stopped", "call", callID, "err", err)
			return fmt.Errorf("the agent didn't stop the task: %w", err)
		}
		return nil
	}
	c.mu.Unlock()
	return s.Prompt(ctx, chatID, model.Message{To: callID, ToSubagent: &model.ToSubagent{Stop: true}}, SendQueue)
}

// endableTask is the agent's id for the task call started that has no
// session of its own, a background command's or a workflow's, which a
// TaskStopper stops; "" for any other.
func endableTask(call model.Item) string {
	switch {
	case call.BackgroundCommand != nil:
		return call.BackgroundCommand.ID
	case stopWorkflow(call) != nil:
		return call.TaskID
	}
	return ""
}

// stopTaskLocked finds what a message asking the agent to stop the task
// callID started is about: the subagent (its type) or the background
// command, and the agent's id for it.
func (c *chat) stopTaskLocked(callID string) (*model.ToSubagent, error) {
	call := c.itemLocked(callID)
	switch {
	case c.kind.background == nil:
		return nil, errors.New("the agent can't be asked to stop its tasks")
	case call == nil:
		return nil, errors.New("that task is no longer in the chat")
	case call.BackgroundCommand != nil:
		return &model.ToSubagent{Agent: call.Title, AgentID: call.BackgroundCommand.ID, Stop: true}, nil
	case call.Agent != "" && call.AgentID != "":
		return &model.ToSubagent{Agent: call.Agent, AgentID: call.AgentID, Stop: true}, nil
	case stopWorkflow(*call) != nil:
		return stopWorkflow(*call), nil
	}
	return nil, errors.New("the agent didn't say how to reach that task")
}

// stoppedLocked takes a tool call that stopped one of the agent's tasks, or
// found it already ended (BackgroundTasks.Stopped): a subagent the agent never said
// ended has, and so has a background command still shown running. A
// command shows running only while the agent that started it runs (a
// reopened chat's read "started"), so that agent knowing no task of its
// id means it ended too.
func (c *chat) stoppedLocked(call model.Item) {
	if c.kind.background == nil || call.Parent != "" {
		return
	}
	id, unknown := c.kind.background.Stopped(call)
	if id != "" {
		c.commandStoppedLocked(id, call.Status == "completed")
	}
	if unknown {
		return
	}
	i := slices.IndexFunc(c.items, func(it model.Item) bool { return it.Agent != "" && it.AgentID == id })
	if id == "" || i < 0 || c.items[i].Subagent == nil || c.items[i].Subagent.State != model.RunRunning {
		return
	}
	sa := *c.items[i].Subagent
	sa.Said = model.RunStopped
	c.items[i].Subagent = &sa
	c.subagentLocked(&c.items[i])
	c.publishLocked(c.items[i])
}
