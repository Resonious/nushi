// This file keeps, in the chat's record, the background tasks a stop of
// its agent would cut short, and says so once as the chat reopens.
//
// Claude Code 2.1.334 kills its background commands, Monitors and
// subagents as it stops (docs/facts/claude.md), so a Sleep, a Reload, an
// Archive or a Restart now confirmed while one ran, the agent's crash, or
// the daemon's, ends them unfinished; and a task that had ended but wasn't
// answered yet (answering.go) is answered by no turn after a resume. The
// record keeps them as they change while the agent runs (a crash leaves no
// moment to write them), and the next reopen shows one notice naming them,
// kept in the transcript's copy, then clears them. Nothing is sent to the
// agent, and nothing is added to a prompt: Claude tells its model itself,
// with the user's next message.

package chats

import (
	"fmt"
	"slices"
	"strings"

	"github.com/afrase/nushi/internal/model"
)

// unfinishedLocked is the chat's background tasks a stop would cut short
// now: those that run (backgroundWorkLocked), then those that ended and
// await the agent's answer; at most model.MaxUnfinished, and how many more.
func (c *chat) unfinishedLocked() (tasks []model.UnfinishedTask, more int) {
	var seen []int
	add := func(t model.UnfinishedTask) {
		if len(tasks) < model.MaxUnfinished {
			tasks = append(tasks, t)
		} else {
			more++
		}
	}
	for _, w := range c.backgroundWorkLocked() {
		t := model.UnfinishedTask{Kind: "command"}
		if w.at >= 0 {
			seen = append(seen, w.at)
			t = c.unfinishedTask(c.items[w.at])
		}
		add(t)
	}
	for _, id := range c.answering.calls {
		if i := c.indexLocked(id); i >= 0 && !slices.Contains(seen, i) {
			t := c.unfinishedTask(c.items[i])
			t.Ended = true
			add(t)
		}
	}
	return tasks, more
}

// unfinishedTask is the task call started, as the record keeps it.
func (c *chat) unfinishedTask(call model.Item) model.UnfinishedTask {
	kind := "command"
	switch {
	case call.Agent != "":
		kind = "subagent"
	case call.Workflow != nil:
		kind = "workflow"
	}
	return model.UnfinishedTask{Kind: kind, Title: cutTitle(c.taskTitle(call))}
}

// keepUnfinishedLocked writes to the record the tasks a stop would cut
// short now, while the chat's agent runs and isn't opening its session
// (a replay's tasks aren't the agent's work, and the record still holds
// what the last agent left, for the reopen's notice). It writes only a
// change. A side chat keeps none: its agent is its chat's.
func (c *chat) keepUnfinishedLocked() {
	if c.agent == nil || c.parent != nil || c.sessionOpLocked() {
		return
	}
	c.saveUnfinishedLocked()
}

// saveUnfinishedLocked writes to the record the tasks a stop would cut
// short now, as the agent stops (orphanLocked) or once a reopen has said
// what the last stop cut (unfinishedNoticeLocked).
func (c *chat) saveUnfinishedLocked() {
	if c.parent != nil {
		return
	}
	tasks, more := c.unfinishedLocked()
	c.saveLocked(func(r *model.ChatRecord) { r.Unfinished, r.UnfinishedMore = tasks, more })
}

// unfinishedNoticeLocked shows, as the chat's session has reopened, the
// one notice of the tasks its agent's last stop cut short, if it cut any,
// and then keeps the new agent's own (none yet).
func (c *chat) unfinishedNoticeLocked() {
	if c.parent != nil {
		return
	}
	if r := c.record; len(r.Unfinished) > 0 || r.UnfinishedMore > 0 {
		c.noticeLocked(model.NoticeUnfinished, unfinishedText(r.Unfinished, r.UnfinishedMore, c.kind.TellsUnfinished))
		c.logLocked().Info("tasks cut short by the agent's last stop", "tasks", len(r.Unfinished)+r.UnfinishedMore)
	}
	c.saveUnfinishedLocked()
}

// unfinishedText is the notice's words for tasks (and more past them):
// those that ran, then those that had ended unanswered, each by name;
// told says the agent tells its model of them with the next message.
func unfinishedText(tasks []model.UnfinishedTask, more int, told bool) string {
	var running, ended []string
	for _, t := range tasks {
		name := t.Title
		if name == "" {
			name = "an unnamed " + t.Kind
		}
		if t.Ended {
			ended = append(ended, name)
		} else {
			running = append(running, name)
		}
	}
	var out []string
	if len(running) > 0 || len(ended) == 0 && more > 0 {
		out = append(out, fmt.Sprintf("%s running when the agent stopped: %s.", tasksWere(len(running)+more), names(running, more)))
		more = 0
	}
	if len(ended) > 0 {
		n := len(ended) + more
		them := "them"
		if n == 1 {
			them = "it"
		}
		out = append(out, fmt.Sprintf("%s ended, but the agent stopped before answering %s: %s.", tasksHad(n), them, names(ended, more)))
	}
	if told {
		out = append(out, "The agent is told with your next message.")
	}
	return strings.Join(out, " ")
}

// tasksWere and tasksHad are "1 background task was", "2 background tasks
// were", and the same with "had".
func tasksWere(n int) string {
	if n == 1 {
		return "1 background task was"
	}
	return fmt.Sprintf("%d background tasks were", n)
}

func tasksHad(n int) string {
	if n == 1 {
		return "1 background task had"
	}
	return fmt.Sprintf("%d background tasks had", n)
}

// names lists names, and how many more past them.
func names(names []string, more int) string {
	s := strings.Join(names, ", ")
	switch {
	case more > 0 && s == "":
		return fmt.Sprintf("%d unnamed", more)
	case more > 0:
		return fmt.Sprintf("%s and %d more", s, more)
	}
	return s
}
