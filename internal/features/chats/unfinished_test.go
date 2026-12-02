package chats

import (
	"slices"
	"strings"
	"testing"
	"time"

	acp "github.com/afrase/acp-go/unstable"

	"github.com/afrase/nushi/internal/model"
	"github.com/afrase/nushi/internal/testcheck"
)

// unfinishedNotices are the chat's notices of tasks a stop cut short.
func unfinishedNotices(c *chat) []string {
	c.mu.Lock()
	defer c.mu.Unlock()
	var out []string
	for _, it := range c.items {
		if it.Kind == model.Notice && it.Status == model.NoticeUnfinished {
			out = append(out, it.Text)
		}
	}
	return out
}

// storedRecord is chat id's record as svc's store last had it: the last
// one svc saved, else the one it read at its start.
func storedRecord(t *testing.T, svc *Service, id string) model.ChatRecord {
	t.Helper()
	mem := svc.sessions.(*memSessions)
	mem.mu.Lock()
	held := append(slices.Clone(mem.stored), mem.saved...)
	mem.mu.Unlock()
	for _, r := range slices.Backward(held) {
		if r.ID == id {
			return r
		}
	}
	t.Fatalf("chat %s isn't stored", id)
	return model.ChatRecord{}
}

// A chat put to sleep while a Monitor watched and a command's end awaited
// Claude's answer keeps both in its stored record; after a daemon restart
// its reopen shows one notice naming them, kept in the transcript's copy,
// clears the record and sends the agent nothing; asleep and reopened
// again, it still shows that one notice, not a second.
func TestAStopsUnfinishedTasksShowOnceOnReopen(t *testing.T) {
	svc, agent, c, store, _ := newCopyingChat(t)
	turn(t, svc, c, "one")
	c.mu.Lock()
	c.addLocked(model.Item{ID: waitCall, Kind: model.ToolCall, Tool: "Bash", Title: "make release", Status: "completed", Input: `{"command":"make release","description":"Build the release"}`,
		BackgroundCommand: &model.BackgroundCommand{ID: waitTask, State: "running", Started: time.Now()}})
	c.mu.Unlock()
	feed(c, []acp.SessionNotification{taskUpdate(taskRunning)})
	feed(c, monitorCall(t))
	feed(c, []acp.SessionNotification{ownUsage(t), taskUpdate(taskCompleted[0])})
	want := []model.UnfinishedTask{{Kind: "command", Title: "Watch the build"}, {Kind: "command", Title: "Build the release", Ended: true}}
	if got := storedRecord(t, svc, c.id).Unfinished; !slices.Equal(got, want) {
		t.Fatalf("stored while the agent runs: %+v, want %+v", got, want)
	}

	testcheck.NoErr(t, svc.Sleep(c.id))
	if got := storedRecord(t, svc, c.id).Unfinished; !slices.Equal(got, want) {
		t.Errorf("stored once the agent stopped: %+v, want %+v", got, want)
	}
	svc.Close()
	prompts, _ := agent.texts()
	svc2 := restartedFromSaved(t, agent, svc, c.id, store)
	c2 := reopened(t, svc2, c.id)
	const text = "1 background task was running when the agent stopped: Watch the build. " +
		"1 background task had ended, but the agent stopped before answering it: Build the release. The agent is told with your next message."
	if got := unfinishedNotices(c2); !slices.Equal(got, []string{text}) {
		t.Errorf("after the reopen the notices are %q", got)
	}
	if r := storedRecord(t, svc2, c.id); len(r.Unfinished) != 0 || r.UnfinishedMore != 0 {
		t.Errorf("the record still keeps %+v", r.Unfinished)
	}
	if after, _ := agent.texts(); len(after) != len(prompts) {
		t.Errorf("the agent was sent %q", after[len(prompts):])
	}
	if !strings.Contains(copied(t, store, c.id), "notice") {
		t.Errorf("the copy has no notice: %s", copied(t, store, c.id))
	}

	testcheck.NoErr(t, svc2.Sleep(c.id))
	svc2.Close()
	svc3 := restartedFromSaved(t, agent, svc2, c.id, store)
	if got := unfinishedNotices(reopened(t, svc3, c.id)); !slices.Equal(got, []string{text}) {
		t.Errorf("after a second reopen the notices are %q", got)
	}
}

// The notice's words: running tasks, then ended ones, each by name, an
// unnamed one by its kind, what's past the record's limit counted, and
// the agent's telling only where its harness tells.
func TestUnfinishedText(t *testing.T) {
	for _, tc := range []struct {
		tasks []model.UnfinishedTask
		more  int
		told  bool
		want  string
	}{
		{[]model.UnfinishedTask{{Kind: "command", Title: "Watch the build"}, {Kind: "subagent", Title: "Tally the files"}}, 0, true,
			"2 background tasks were running when the agent stopped: Watch the build, Tally the files. The agent is told with your next message."},
		{[]model.UnfinishedTask{{Kind: "command"}}, 2, false,
			"3 background tasks were running when the agent stopped: an unnamed command and 2 more."},
		{[]model.UnfinishedTask{{Kind: "subagent", Title: "Tally the files", Ended: true}}, 0, false,
			"1 background task had ended, but the agent stopped before answering it: Tally the files."},
	} {
		if got := unfinishedText(tc.tasks, tc.more, tc.told); got != tc.want {
			t.Errorf("unfinishedText(%+v, %d, %v) =\n%q, want\n%q", tc.tasks, tc.more, tc.told, got, tc.want)
		}
	}
}

// An agent that quits leaves the record as it last kept it (a crash has no
// moment to write it); the message that reopens the chat goes as the user
// wrote it, after the one notice.
func TestACrashKeepsUnfinishedTasks(t *testing.T) {
	svc, agent, c := newChat(t, claudeSession, &memModes{})
	turn(t, svc, c, "one")
	feed(c, monitorCall(t))
	feed(c, []acp.SessionNotification{ownUsage(t)})
	agent.quit()
	eventually(t, c, func() bool { return c.agent == nil })
	want := []model.UnfinishedTask{{Kind: "command", Title: "Watch the build"}}
	if got := storedRecord(t, svc, c.id).Unfinished; !slices.Equal(got, want) {
		t.Fatalf("stored after the crash: %+v, want %+v", got, want)
	}
	agent.updates = []acp.SessionUpdate{chunk("m2", "ok")}
	turn(t, svc, c, "two")
	if got := unfinishedNotices(c); len(got) != 1 || !strings.HasPrefix(got[0], "1 background task was running when the agent stopped: Watch the build.") {
		t.Errorf("the notices: %q", got)
	}
	if prompts, _ := agent.texts(); !slices.Equal(prompts, []string{"one", "two"}) {
		t.Errorf("the agent got %q", prompts)
	}
}
