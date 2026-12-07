package chats

import (
	"context"
	"encoding/json"
	"errors"
	"os"
	"slices"
	"sync"
	"testing"
	"time"

	acp "github.com/afrase/acp-go/unstable"

	"github.com/afrase/nushi/internal/model"
	"github.com/afrase/nushi/internal/testcheck"
)

// forkedAt is the message the fake was last asked to fork at ("" for the
// whole session).
func forkedAt(f *fakeAgent) string {
	f.mu.Lock()
	defer f.mu.Unlock()
	m := f.forkMeta
	for _, k := range []string{"jetbrains", "air", "fork"} {
		m, _ = m[k].(map[string]any)
	}
	id, _ := m["messageId"].(string)
	return id
}

func TestForkAsChat(t *testing.T) {
	svc, agent, c, store, _ := newCopyingChat(t)
	ctx := t.Context()
	testcheck.NoErr(t, svc.SetConfig(ctx, c.id, "mode", "plan"))
	testcheck.NoErr(t, svc.SetConfig(ctx, c.id, "model", "sonnet"))
	turn := func(text, reply string) {
		// A tool call after the agent's text: a fork at the text drops it.
		agent.updates = []acp.SessionUpdate{chunk(reply, "ok"), toolCall("t-"+reply, "completed")}
		testcheck.NoErr(t, svc.Prompt(ctx, c.id, model.Message{Text: text}, SendIdle))
		idle(t, c)
	}
	turn("one", "m1")
	turn("two", "m2")
	// While a turn runs: what has finished, cut where the agent forks. (First:
	// the fake sends every update to the agent it launched last.)
	agent.updates, agent.gate = []acp.SessionUpdate{chunk("m3", "working")}, make(chan struct{})
	testcheck.NoErr(t, svc.Prompt(ctx, c.id, model.Message{Text: "three"}, SendIdle))
	eventually(t, c, func() bool { return len(c.items) == 8 })
	id, err := svc.ForkAsChat(ctx, c.id, "")
	testcheck.NoErr(t, err)
	if got := describe(svc.chats[id].items); got != "user:one agent:m1 tool:t-m1 user:two agent:m2" || forkedAt(agent) != "m2" {
		t.Errorf("fork mid-turn: %q, forked at %q", got, forkedAt(agent))
	}
	if _, err := svc.ForkAsChat(ctx, c.id, "m3"); err == nil {
		t.Error("forked at a message still coming")
	}
	agent.release()
	idle(t, c)

	before := describe(c.items)
	launches := agent.launches

	// The whole conversation, on an agent of its own, with the chat's picks.
	id, err = svc.ForkAsChat(ctx, c.id, "")
	testcheck.NoErr(t, err)
	f := svc.chats[id]
	if got := describe(f.items); got != before || copied(t, store, id) != before {
		t.Errorf("fork's items %q, copy %q; want %q", got, copied(t, store, id), before)
	}
	if forkedAt(agent) != "" || agent.launches != launches+1 || f.agent == c.agent {
		t.Errorf("forked at %q, launches %d (was %d): the fork has an agent of its own", forkedAt(agent), agent.launches, launches)
	}
	r := f.record
	if r.Title != "one (fork)" || r.Folder != c.record.Folder || r.SessionID != "fork1" || r.Mode != "plan" || r.Picks["model"] != "sonnet" || !r.HasMessages {
		t.Errorf("fork's record %+v", r)
	}
	if current(f, "model") != "sonnet" || current(f, "mode") != "plan" {
		t.Errorf("fork's picks: model %q, mode %q", current(f, "model"), current(f, "mode"))
	}
	if describe(c.items) != before || c.sid != "s1" || copied(t, store, c.id) != before {
		t.Errorf("the original changed: %q on %s", describe(c.items), c.sid)
	}

	// From here: up to the agent's message, it included.
	id, err = svc.ForkAsChat(ctx, c.id, "m1")
	testcheck.NoErr(t, err)
	if got := describe(svc.chats[id].items); got != "user:one agent:m1" || forkedAt(agent) != "m1" || copied(t, store, id) != got {
		t.Errorf("fork at m1: %q, forked at %q", got, forkedAt(agent))
	}
	if _, err := svc.ForkAsChat(ctx, c.id, c.items[0].ID); err == nil {
		t.Error("forked at a user message")
	}
}

func TestForkRefusedWhenTheAgentCant(t *testing.T) {
	svc, agent, c := newChat(t, claudeSession, &memModes{})
	ctx := t.Context()
	if _, err := svc.ForkAsChat(ctx, c.id, ""); err == nil {
		t.Error("forked a chat without messages")
	}
	agent.updates = []acp.SessionUpdate{chunk("m1", "ok")}
	testcheck.NoErr(t, svc.Prompt(ctx, c.id, model.Message{Text: "one"}, SendIdle))
	idle(t, c)
	c.mu.Lock()
	c.forkAt = nil
	c.mu.Unlock()
	if _, err := svc.ForkAsChat(ctx, c.id, "m1"); err == nil {
		t.Error("forked at a message without the agent's way to")
	}
	c.mu.Lock()
	c.canFork = false
	c.mu.Unlock()
	launches := agent.launches
	if _, err := svc.ForkAsChat(ctx, c.id, ""); err == nil || agent.launches != launches {
		t.Errorf("forked when the agent can't (%v), or started an agent to try", err)
	}
	if len(svc.chats) != 1 {
		t.Errorf("a refused fork left a chat: %d", len(svc.chats))
	}
}

func TestKeepSideChat(t *testing.T) {
	svc, agent, c, store, _ := newCopyingChat(t)
	ctx := context.Background()
	testcheck.NoErr(t, svc.Rename(c.id, "Plans"))
	agent.updates = []acp.SessionUpdate{chunk("m1", "ok")}
	testcheck.NoErr(t, svc.Prompt(ctx, c.id, model.Message{Text: "one"}, SendIdle))
	idle(t, c)
	sideID, err := svc.Fork(ctx, c.id)
	testcheck.NoErr(t, err)
	side := svc.chats[sideID]
	agent.updates = []acp.SessionUpdate{chunk("a1", "aside")}
	testcheck.NoErr(t, svc.Prompt(ctx, sideID, model.Message{Text: "aside?"}, SendIdle))
	idle(t, side)

	// Busy, it stays a side chat.
	agent.updates, agent.gate = nil, make(chan struct{})
	testcheck.NoErr(t, svc.Prompt(ctx, sideID, model.Message{Text: "more"}, SendIdle))
	if _, err := svc.KeepSide(ctx, sideID); err == nil {
		t.Error("kept a side chat mid-turn")
	}
	agent.release()
	idle(t, side)

	id, err := svc.KeepSide(ctx, sideID)
	testcheck.NoErr(t, err)
	want := "user:one agent:m1 user:aside? agent:a1 user:more"
	k := svc.chats[id]
	if first := k.items[2]; first.ForkAt != "m1" || !first.Rewindable {
		t.Errorf("rewinding to the side chat's first message forks at %q, rewindable %v; want after the chat's last", first.ForkAt, first.Rewindable)
	}
	if got := describe(k.items); got != want || copied(t, store, id) != want {
		t.Errorf("kept chat's items %q, copy %q; want %q", got, copied(t, store, id), want)
	}
	if r := k.record; r.Name != "Plans (fork)" || r.Title != "one (fork)" || r.SessionID != sideID || r.Folder != c.record.Folder {
		t.Errorf("kept chat's record %+v", r)
	}
	if _, err := svc.Get(sideID); err == nil || svc.chats[sideID] != nil || len(c.sides) != 0 {
		t.Error("the side chat is still one")
	}
	if len(c.record.Throwaway) != 0 || slices.Contains(agent.deleted, acp.SessionID(sideID)) {
		t.Errorf("the kept session is thrown away: %v, deleted %v", c.record.Throwaway, agent.deleted)
	}
	if describe(c.items) != "user:one agent:m1" {
		t.Errorf("the chat changed: %q", describe(c.items))
	}
	if st := k.statusLocked(); k.agent != nil || k.busyLocked() || !st.Asleep || !st.Images || !st.CanFork {
		t.Errorf("the kept chat isn't waiting to reopen on its own agent, taking what it took: %+v", st)
	}
}

// A fork of a chat in a scratch folder works in it too: deleting the chat
// leaves the folder to the fork.
func TestAForkKeepsTheScratchFolder(t *testing.T) {
	agent := &fakeAgent{}
	sessions := &memSessions{}
	svc := newService(t, []Kind{{Harness: testHarness{Name: "claude"}, Launch: agent.launch}}, Options{Sessions: sessions, Scratch: t.TempDir()})
	t.Cleanup(svc.Close)
	ctx := t.Context()
	c := startChat(t, svc, "")
	agent.updates = []acp.SessionUpdate{chunk("m1", "ok")}
	testcheck.NoErr(t, svc.Prompt(ctx, c.id, model.Message{Text: "one"}, SendIdle))
	idle(t, c)
	sessions.mu.Lock()
	sessions.stored = []model.ChatRecord{c.record}
	sessions.mu.Unlock()
	plan, err := svc.PlanDelete(ctx, c.id)
	if testcheck.NoErr(t, err); plan.Scratch == "" {
		t.Fatal("no scratch folder to delete without a fork") // the test proves nothing then
	}
	fork, err := svc.ForkAsChat(ctx, c.id, "")
	testcheck.NoErr(t, err)
	sessions.mu.Lock()
	sessions.stored = []model.ChatRecord{c.record, svc.chats[fork].record}
	sessions.mu.Unlock()
	if plan, err := svc.PlanDelete(ctx, c.id); err != nil || plan.Scratch != "" {
		t.Errorf("Delete would remove the fork's folder: %+v, %v", plan, err)
	}
}

// A fork of a chat with no folder has none either, as soon as it's made:
// the app lists it with the chats without a folder, not under the scratch
// folder as a project. A kept side chat likewise.
func TestAForkOfAChatWithNoFolderHasNone(t *testing.T) {
	agent := &fakeAgent{}
	svc := newService(t, []Kind{{Harness: testHarness{Name: "claude"}, Launch: agent.launch}}, Options{Sessions: &memSessions{}, Scratch: t.TempDir()})
	t.Cleanup(svc.Close)
	ctx := t.Context()
	c := startChat(t, svc, "")
	agent.updates = []acp.SessionUpdate{chunk("m1", "ok")}
	testcheck.NoErr(t, svc.Prompt(ctx, c.id, model.Message{Text: "one"}, SendIdle))
	idle(t, c)
	fork, err := svc.ForkAsChat(ctx, c.id, "")
	testcheck.NoErr(t, err)
	f := svc.chats[fork]
	f.mu.Lock()
	r := f.record
	f.mu.Unlock()
	if !r.Scratch || r.Folder != c.record.Folder {
		t.Errorf("the fork has a folder: scratch %v, folder %q, the chat's %q", r.Scratch, r.Folder, c.record.Folder)
	}
	side, err := svc.Fork(ctx, c.id)
	testcheck.NoErr(t, err)
	kept, err := svc.KeepSide(ctx, side)
	testcheck.NoErr(t, err)
	k := svc.chats[kept]
	k.mu.Lock()
	r = k.record
	k.mu.Unlock()
	if !r.Scratch {
		t.Error("the kept side chat has a folder")
	}
}

// A kept side chat is the service's before it is stored: what finds the
// new id as soon as it's saved (a GitHub poll, a sweep) gets this chat,
// not a second one made from the record, with an agent of its own.
func TestKeptSideChatIsFoundOnceStored(t *testing.T) {
	svc, agent, c := newChat(t, `{"sessionId":"s1"}`, &memModes{})
	ctx := context.Background()
	agent.updates = []acp.SessionUpdate{chunk("m1", "ok")}
	testcheck.NoErr(t, svc.Prompt(ctx, c.id, model.Message{Text: "one"}, SendIdle))
	idle(t, c)
	sideID, err := svc.Fork(ctx, c.id)
	testcheck.NoErr(t, err)
	var known []bool // for each new chat's record, whether the service had it when stored
	publish := svc.publish
	svc.publish = func(e model.Event) {
		if e.Record != nil && e.ChatID != c.id && e.ChatID != sideID {
			svc.mu.Lock()
			_, ok := svc.chats[e.ChatID]
			svc.mu.Unlock()
			known = append(known, ok)
		}
		publish(e)
	}
	_, err = svc.KeepSide(ctx, sideID)
	testcheck.NoErr(t, err)
	if len(known) == 0 || slices.Contains(known, false) {
		t.Errorf("stored before the service knew it: %v", known)
	}
}

// A fork, and a kept side chat, have uploads of their own: deleting the
// chat they came from leaves the files their messages link.
func TestForksKeepTheirUploads(t *testing.T) {
	svc, agent, c := newChat(t, `{"sessionId":"s1"}`, &memModes{})
	svc.uploads = t.TempDir()
	ctx := context.Background()
	agent.updates = []acp.SessionUpdate{chunk("m1", "ok")}
	testcheck.NoErr(t, svc.Prompt(ctx, c.id, model.Message{Text: "see", Uploads: []model.Upload{{Name: "a.txt", Data: []byte("data")}}}, SendIdle))
	idle(t, c)
	sideID, err := svc.Fork(ctx, c.id)
	testcheck.NoErr(t, err)
	side := svc.chats[sideID]
	agent.updates = []acp.SessionUpdate{chunk("a1", "aside")}
	testcheck.NoErr(t, svc.Prompt(ctx, sideID, model.Message{Text: "and", Uploads: []model.Upload{{Name: "b.txt", Data: []byte("more")}}}, SendIdle))
	idle(t, side)
	fork, err := svc.ForkAsChat(ctx, c.id, "")
	testcheck.NoErr(t, err)
	kept, err := svc.KeepSide(ctx, sideID)
	testcheck.NoErr(t, err)
	files := func(id string) []string {
		k := svc.chats[id]
		k.mu.Lock()
		defer k.mu.Unlock()
		var out []string
		for _, it := range k.items {
			out = append(out, it.Files...)
		}
		return out
	}
	original := files(c.id)
	testcheck.NoErr(t, svc.Delete(ctx, c.id, nil))
	for id, want := range map[string]int{fork: 1, kept: 2} {
		got := files(id)
		if len(got) != want {
			t.Fatalf("%s links %q", id, got)
		}
		for _, f := range got {
			if slices.Contains(original, f) {
				t.Errorf("%s links the deleted chat's own %s", id, f)
			}
			if _, err := os.Stat(f); err != nil {
				t.Errorf("%s's file is gone with the chat it came from: %v", id, err)
			}
		}
	}
}

// A new chat and a fork are the service's before their records are
// stored, though their picks and mode go back on them after: what finds a
// new id once stored (a click on the row its record brings, a sweep) gets
// this chat, not a second one made from the record, with an agent of its
// own. The fork's record has the chat's mode all along, not the new
// session's default.
func TestNewChatsAreFoundOnceStored(t *testing.T) {
	agent := &fakeAgent{}
	testcheck.NoErr(t, json.Unmarshal([]byte(claudeSession), &agent.session))
	svc := newService(t, []Kind{{Harness: testHarness{Name: "claude"}, Launch: agent.launch}}, Options{Remembered: &memModes{"claude/model": "sonnet", "claude": "plan"}})
	t.Cleanup(svc.Close)
	var mu sync.Mutex
	var unknown []string           // the chats whose records were stored before the service had them
	modes := map[string][]string{} // each chat's mode, as stored
	publish := svc.publish
	svc.publish = func(e model.Event) {
		if e.Record != nil {
			svc.mu.Lock()
			_, ok := svc.chats[e.ChatID]
			svc.mu.Unlock()
			mu.Lock()
			if !ok {
				unknown = append(unknown, e.ChatID)
			}
			modes[e.ChatID] = append(modes[e.ChatID], e.Record.Mode)
			mu.Unlock()
		}
		publish(e)
	}
	ctx := t.Context()
	c := startChat(t, svc, t.TempDir())
	agent.updates = []acp.SessionUpdate{chunk("m1", "ok")}
	testcheck.NoErr(t, svc.Prompt(ctx, c.id, model.Message{Text: "one"}, SendIdle))
	idle(t, c)
	fork, err := svc.ForkAsChat(ctx, c.id, "")
	testcheck.NoErr(t, err)
	mu.Lock()
	defer mu.Unlock()
	if len(unknown) > 0 {
		t.Errorf("stored before the service knew them: %v", unknown)
	}
	if got := modes[fork]; len(got) == 0 || slices.ContainsFunc(got, func(m string) bool { return m != "plan" }) {
		t.Errorf("the fork's stored modes %v, want plan", got)
	}
}

// Keeping a side chat as it's closed (Keep against Close, or the app
// going): one of them has it, never both. A kept side chat's session is
// never deleted, and one that wasn't kept is.
func TestKeepingASideChatAsItCloses(t *testing.T) {
	agent := &fakeAgent{deletes: true, numberForks: true}
	testcheck.NoErr(t, json.Unmarshal([]byte(claudeSession), &agent.session))
	svc := newService(t, []Kind{{Harness: testHarness{Name: "claude", redelete: 10 * time.Millisecond}, Launch: agent.launch}}, Options{})
	t.Cleanup(svc.Close)
	ctx := t.Context()
	c := startChat(t, svc, t.TempDir())
	turn(t, svc, c, "one")
	var kept, closed []string
	for range 40 {
		side, err := svc.Fork(ctx, c.id)
		testcheck.NoErr(t, err)
		var wg sync.WaitGroup
		var keepErr, closeErr error
		var id string
		start := make(chan struct{})
		wg.Go(func() { <-start; id, keepErr = svc.KeepSide(ctx, side) })
		wg.Go(func() { <-start; closeErr = svc.CloseSide(side) })
		close(start)
		wg.Wait()
		if keepErr == nil {
			kept = append(kept, side)
			if _, err := svc.stored(id); err != nil {
				t.Fatalf("kept %s as %s: %v", side, id, err)
			}
		} else {
			closed = append(closed, side)
		}
		if closeErr != nil && keepErr != nil {
			t.Fatalf("neither kept nor closed: %v, %v", keepErr, closeErr)
		}
		if _, err := svc.Get(side); err == nil {
			t.Fatalf("%s is still a side chat", side)
		}
	}
	t.Logf("%d kept, %d closed", len(kept), len(closed))
	if !testcheck.Eventually(func() bool {
		_, _, deleted := agent.count()
		c.mu.Lock()
		defer c.mu.Unlock()
		return len(slices.Compact(slices.Sorted(slices.Values(deleted)))) == len(closed) && len(c.record.Throwaway) == 0 && len(c.sides) == 0
	}) {
		_, _, deleted := agent.count()
		c.mu.Lock()
		throwaway, sides := c.record.Throwaway, len(c.sides)
		c.mu.Unlock()
		t.Fatalf("deleted %v, closed %v; still to throw away %v, sides %d", deleted, closed, throwaway, sides)
	}
	_, _, deleted := agent.count()
	for _, side := range closed {
		if !slices.Contains(deleted, acp.SessionID(side)) {
			t.Errorf("closed %s, not deleted", side)
		}
	}
	for _, side := range kept {
		if slices.Contains(deleted, acp.SessionID(side)) {
			t.Errorf("kept %s, deleted", side)
		}
	}
}

// A fork whose agent refuses the chat's mode runs on the agent's own, and
// its record keeps the chat's, as a reopen's does: what the user picked
// isn't overwritten by a refusal.
func TestARefusedModeLeavesTheForksRecord(t *testing.T) {
	svc, agent, c := newChat(t, claudeSession, &memModes{})
	testcheck.NoErr(t, svc.SetConfig(t.Context(), c.id, "mode", "plan"))
	turn(t, svc, c, "one")
	agent.mu.Lock()
	agent.setErr = errors.New("no")
	agent.mu.Unlock()
	id, err := svc.ForkAsChat(t.Context(), c.id, "")
	testcheck.NoErr(t, err)
	fork := svc.chats[id]
	fork.mu.Lock()
	defer fork.mu.Unlock()
	if fork.record.Mode != "plan" {
		t.Errorf("the fork's record is on %q, want plan", fork.record.Mode)
	}
}

// What runs in a chat is ended in a fork's copy of its items, and the
// chat's own items stay as they were.
func TestKeptEndsWhatRuns(t *testing.T) {
	w := &model.Workflow{State: model.RunRunning, RunningCount: 2, Running: []string{"map:a", "map:b"}, RunningPhases: []int{0}, Session: "s1"}
	items := []model.Item{
		{ID: "wf", Kind: model.ToolCall, Status: "completed", Workflow: w},
		{ID: "unread", Kind: model.ToolCall, Status: "completed", Workflow: &model.Workflow{Session: "s1"}}, // launched, its files not read yet
		{ID: "sub", Kind: model.ToolCall, Status: "in_progress", Subagent: &model.Subagent{State: model.RunRunning}},
		{ID: "sh", Kind: model.ToolCall, Status: "completed", BackgroundCommand: &model.BackgroundCommand{ID: "b1", State: model.RunRunning}},
	}
	for _, it := range kept(items) {
		if running(it) {
			t.Errorf("%s runs in the copy: %+v", it.ID, it)
		}
	}
	for _, it := range kept(items)[:2] {
		if got := it.Workflow; got.State != model.RunUnknown || got.End == "" || got.Ended.IsZero() || got.Session != "s1" || got.RunningPhases != nil {
			t.Errorf("the copy's workflow %s %+v", it.ID, got)
		}
	}
	if items[0].Workflow != w || w.State != model.RunRunning || w.RunningCount != 2 || items[1].Workflow.State != "" || !running(items[2]) || !running(items[3]) {
		t.Error("the chat's own items changed")
	}
}
