// This file says what of the chat's background work runs, and what to
// call each, for what waits on it or refuses while it runs: the update
// restart (Holding, Rest), auto-sleep (quietLocked), Move and rewind
// (workingLocked).

package chats

import (
	"cmp"
	"fmt"
	"slices"

	"github.com/afrase/nushi/internal/model"
)

// runningWork is one of the chat's background tasks that runs: the call
// that started it (an index of the items), or, at -1, a task of a command
// the live agent has said runs with no row of the chat's for it (id).
type runningWork struct {
	at int
	id string
}

// backgroundWorkLocked is the chat's background work that runs: each call
// whose subagent, background command (a Monitor's watch too) or workflow
// runs (running); each background command whose end is unknown
// ("started") while the chat's live agent says its task runs, since it may
// well run on; and each command's task the live agent says runs that has
// no row (it came before its call's result). A workflow counts by its own
// rules only (a stalled one doesn't).
func (c *chat) backgroundWorkLocked() []runningWork {
	var out []runningWork
	var rows []string
	for i := range c.items {
		it := &c.items[i]
		sh := it.BackgroundCommand
		if sh != nil {
			rows = append(rows, sh.ID)
		}
		if running(*it) || sh != nil && sh.State == model.RunStarted && c.liveTaskLocked(sh.ID) {
			out = append(out, runningWork{at: i})
		}
	}
	var unshown []string
	for id, w := range c.tasks {
		if w.of == model.TaskCommand && c.liveTaskLocked(id) && !slices.Contains(rows, id) {
			unshown = append(unshown, id)
		}
	}
	slices.Sort(unshown) // the map's order isn't one
	for _, id := range unshown {
		out = append(out, runningWork{at: -1, id: id})
	}
	return out
}

// liveTaskLocked says the chat's running agent has said its task id runs.
func (c *chat) liveTaskLocked(id string) bool {
	t := c.tasks[id]
	return t.state == model.RunRunning && t.agent != nil && t.agent == c.agent
}

// workTitleLocked is what w is called, "" for a task with no row.
func (c *chat) workTitleLocked(w runningWork) string {
	if w.at < 0 {
		return ""
	}
	return c.taskTitle(c.items[w.at])
}

// taskTitle is what the agent calls the background task call started: a
// subagent's description (its title) or type, a command's as the harness
// reads it (BackgroundTasks.TaskTitle), else the call's title.
func (c *chat) taskTitle(call model.Item) string {
	switch {
	case call.Agent != "":
		return cmp.Or(call.Title, call.Agent)
	case call.BackgroundCommand != nil && c.kind.background != nil:
		return cmp.Or(c.kind.background.TaskTitle(call), call.Title)
	}
	return call.Title
}

// inBackgroundLocked is a chat's hold while only background work keeps it
// from rest, for the update restart's bar: "in background", and the first
// of the work it names ("in background: Watch the deploy", "… and 2
// more").
func (c *chat) inBackgroundLocked() string {
	var names []string
	for _, w := range c.backgroundWorkLocked() {
		if t := c.workTitleLocked(w); t != "" {
			names = append(names, t)
		}
	}
	switch len(names) {
	case 0:
		return "in background"
	case 1:
		return "in background: " + names[0]
	default:
		return fmt.Sprintf("in background: %s and %d more", names[0], len(names)-1)
	}
}

// commandRunsLocked says a background command of the chat's runs (or a
// Monitor's watch): background work that isn't a subagent or a workflow.
func (c *chat) commandRunsLocked() bool {
	for _, w := range c.backgroundWorkLocked() {
		if w.at < 0 || c.items[w.at].BackgroundCommand != nil {
			return true
		}
	}
	return false
}
