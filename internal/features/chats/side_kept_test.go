package chats

import (
	"errors"
	"slices"
	"strings"
	"testing"

	acp "github.com/afrase/acp-go/unstable"

	"github.com/afrase/nushi/internal/model"
	"github.com/afrase/nushi/internal/testcheck"
	"github.com/afrase/nushi/internal/transcripts"
)

// keptSide is a chat on Claude's fake, with Nushi's copy, that had a turn,
// and its side chat, asked something there (said) and on Sonnet.
func keptSide(t *testing.T, said bool) (*Service, *fakeAgent, *chat, *chat) {
	t.Helper()
	svc, agent, c, _, _ := newCopyingChat(t)
	agent.deletes = true
	turn(t, svc, c, "How are the loaves counted?")
	id, err := svc.Fork(t.Context(), c.id)
	testcheck.NoErr(t, err)
	side := svc.chats[id]
	testcheck.NoErr(t, svc.SetConfig(t.Context(), id, "model", "sonnet"))
	if said {
		turn(t, svc, side, "Why four each?")
	}
	return svc, agent, c, side
}

// records is the chats' records as svc last stored each, but those it
// deleted.
func records(svc *Service) []model.ChatRecord {
	mem := svc.sessions.(*memSessions)
	mem.mu.Lock()
	defer mem.mu.Unlock()
	var out []model.ChatRecord
	for _, r := range slices.Concat(mem.stored, mem.saved) {
		out = slices.DeleteFunc(out, func(o model.ChatRecord) bool { return o.ID == r.ID })
		if !slices.Contains(mem.deleted, r.ID) {
			out = append(out, r)
		}
	}
	return out
}

// shownSide waits for chat c's status to name its side chat, and returns
// it.
func shownSide(t *testing.T, svc *Service, c *chat) *chat {
	t.Helper()
	eventually(t, c, func() bool { return c.statusLocked().Side != "" })
	c.mu.Lock()
	defer c.mu.Unlock()
	return svc.chats[c.statusLocked().Side]
}

// A side chat open as the daemon stops comes back after the restart, once
// its chat reopens: its session loaded on the chat's agent, its own part
// of the replay as its transcript, its picks put back; and it isn't
// deleted from the agent's history.
func TestASideChatComesBackAfterARestart(t *testing.T) {
	svc, agent, c, side := keptSide(t, true)
	svc.Close()
	saved := svc.chats[c.id].record
	if saved.Side == nil || saved.Side.SessionID != side.id || saved.Side.Empty || slices.Contains(saved.Throwaway, side.id) {
		t.Fatalf("the record doesn't keep the side chat: %+v, throwaway %v", saved.Side, saved.Throwaway)
	}
	agent.mu.Lock()
	agent.set, agent.setIn = nil, nil
	agent.mu.Unlock()

	svc2 := restartedFromSaved(t, agent, svc, c.id, svc.copies.(*transcripts.Store))
	testcheck.NoErr(t, svc2.Reopen(c.id))
	c2 := svc2.chats[c.id]
	back := shownSide(t, svc2, c2)
	if back == nil || back.id != side.id {
		t.Fatalf("the side chat isn't back: %v", back)
	}
	if got := texts(back); !slices.Equal(got, []string{"user:Why four each?"}) {
		t.Errorf("the side chat shows %q, want its own part only", got)
	}
	back.mu.Lock()
	base := len(back.base)
	back.mu.Unlock()
	if base == 0 {
		t.Error("the side chat lost the chat's part it forked with (Keep as chat keeps it)")
	}
	agent.mu.Lock()
	set, setIn, deleted := slices.Clone(agent.set), slices.Clone(agent.setIn), slices.Clone(agent.deleted)
	agent.mu.Unlock()
	if i := slices.Index(set, `model="sonnet"`); i < 0 || setIn[i] != acp.SessionID(side.id) {
		t.Errorf("its pick wasn't put back on its session: %v on %v", set, setIn)
	}
	if slices.Contains(deleted, acp.SessionID(side.id)) {
		t.Error("the side chat's session was deleted from the agent's history")
	}
	// Brought back once: shown again, it's the same side chat.
	testcheck.NoErr(t, svc2.Reopen(c.id))
	if svc2.chats[side.id] != back {
		t.Error("showing the chat again opened the side chat a second time")
	}
}

// With no app following, the side chat's session closes and it stays
// kept; shown again, its chat opens it again on the agent that still runs.
func TestAnIdleSideChatOpensAgainWhenShown(t *testing.T) {
	svc, agent, c, side := keptSide(t, true)
	svc.sideIdle(side.id)
	if svc.chats[side.id] != nil {
		t.Fatal("the side chat stays open with no app following")
	}
	c.mu.Lock()
	kept := c.record.Side
	c.mu.Unlock()
	if kept == nil || kept.SessionID != side.id {
		t.Fatalf("the idle side chat isn't kept: %+v", kept)
	}
	testcheck.NoErr(t, svc.Reopen(c.id))
	if back := shownSide(t, svc, c); back.id != side.id || !slices.Contains(texts(back), "user:Why four each?") {
		t.Errorf("the side chat came back as %v, %q", back.id, texts(back))
	}
	agent.mu.Lock()
	defer agent.mu.Unlock()
	if slices.Contains(agent.deleted, acp.SessionID(side.id)) {
		t.Error("the idle side chat's session was deleted")
	}
}

// A kept side chat that can't be loaded ends as its × does: one that may
// have messages is archived, the chat saying so once; one known to have
// none ends, its session back among those to delete.
func TestASideChatThatCantComeBack(t *testing.T) {
	for _, said := range []bool{true, false} {
		t.Run(map[bool]string{true: "with messages", false: "empty"}[said], func(t *testing.T) {
			svc, agent, c, side := keptSide(t, said)
			svc.sideIdle(side.id)
			agent.mu.Lock()
			agent.loadErr = errors.New("no conversation found")
			agent.mu.Unlock()
			testcheck.NoErr(t, svc.Reopen(c.id))
			eventually(t, c, func() bool { return c.record.Side == nil })
			noticed := func() []string {
				return slices.DeleteFunc(texts(c), func(s string) bool { return !strings.HasPrefix(s, "notice") })
			}
			kept := func() (model.ChatRecord, bool) {
				list := records(svc)
				i := slices.IndexFunc(list, func(r model.ChatRecord) bool { return r.SessionID == side.id })
				if i < 0 {
					return model.ChatRecord{}, false
				}
				return list[i], true
			}
			if said {
				// The record's Side goes before the side chat's own record is
				// archived and the notice said: wait for where it ends.
				testcheck.Wait(t, "the side chat archived and the chat saying so", func() bool {
					r, ok := kept()
					return ok && r.Archived && r.SideOf != nil && r.SideOf.Chat == c.id && len(noticed()) == 1
				})
				return
			}
			testcheck.Wait(t, "its session deleted", func() bool {
				agent.mu.Lock()
				defer agent.mu.Unlock()
				return slices.Contains(agent.deleted, acp.SessionID(side.id))
			})
			if _, ok := kept(); ok || len(noticed()) != 0 {
				t.Errorf("an empty side chat was kept (%v) or noticed (%q)", ok, noticed())
			}
		})
	}
}

// Every way a side chat ends leaves its session accounted for: deleted by
// the agent, among the chat's to delete, a chat's own (kept or archived),
// or kept in the chat's record to open again; never just forgotten.
func TestEveryWayASideChatEndsKeepsItsSession(t *testing.T) {
	exits := map[string]func(t *testing.T, svc *Service, c, side *chat){
		"× of an empty one": func(t *testing.T, svc *Service, _, side *chat) {
			t.Helper()
			_, err := svc.ArchiveSide(t.Context(), side.id)
			testcheck.NoErr(t, err)
		},
		"× of one with messages": func(t *testing.T, svc *Service, _, side *chat) {
			t.Helper()
			turn(t, svc, side, "Why four each?")
			_, err := svc.ArchiveSide(t.Context(), side.id)
			testcheck.NoErr(t, err)
		},
		"keep as chat": func(t *testing.T, svc *Service, _, side *chat) {
			t.Helper()
			_, err := svc.KeepSide(t.Context(), side.id)
			testcheck.NoErr(t, err)
		},
		"the chat archived": func(t *testing.T, svc *Service, c, _ *chat) {
			t.Helper()
			testcheck.NoErr(t, svc.Archive(c.id, true))
		},
		"the chat deleted": func(t *testing.T, svc *Service, c, _ *chat) {
			t.Helper()
			testcheck.NoErr(t, svc.Delete(t.Context(), c.id, nil))
		},
		"the chat asleep": func(t *testing.T, svc *Service, c, _ *chat) {
			t.Helper()
			testcheck.NoErr(t, svc.Sleep(c.id))
		},
		"the chat reloaded": func(t *testing.T, svc *Service, c, _ *chat) {
			t.Helper()
			testcheck.NoErr(t, svc.Reload(c.id))
		},
		"no app follows, then the chat archived": func(t *testing.T, svc *Service, c, side *chat) {
			t.Helper()
			svc.sideIdle(side.id)
			testcheck.NoErr(t, svc.Archive(c.id, true))
		},
		"no app follows": func(_ *testing.T, svc *Service, _, side *chat) {
			svc.sideIdle(side.id)
		},
		"the daemon stops": func(_ *testing.T, svc *Service, _, _ *chat) {
			svc.Close()
		},
	}
	for name, exit := range exits {
		t.Run(name, func(t *testing.T) {
			svc, agent, c, side := keptSide(t, false)
			exit(t, svc, c, side)
			testcheck.Wait(t, "the side chat's session accounted for", func() bool {
				agent.mu.Lock()
				deleted := slices.Contains(agent.deleted, acp.SessionID(side.id))
				agent.mu.Unlock()
				for _, r := range records(svc) {
					kept := r.Side != nil && r.Side.SessionID == side.id
					if r.ID == c.id && kept && slices.Contains(r.Throwaway, side.id) {
						return false // kept and to delete: both can't hold
					}
					if r.ID == c.id && !kept && r.SidePicks != nil {
						return false
					}
					if kept || slices.Contains(r.Throwaway, side.id) || r.SessionID == side.id {
						return true
					}
				}
				return deleted
			})
		})
	}
}

// The restart still waits for a side chat whose turn runs: kept or not,
// its turn would be cut short.
func TestTheRestartWaitsForASideChatsTurn(t *testing.T) {
	svc, agent, c, side := keptSide(t, false)
	agent.mu.Lock()
	agent.gate = make(chan struct{})
	gate := agent.gate
	agent.mu.Unlock()
	testcheck.NoErr(t, svc.Prompt(t.Context(), side.id, model.Message{Text: "Why four each?"}, SendIdle))
	eventually(t, side, func() bool { return !side.started.IsZero() })
	if ok, holding := svc.Rest(); ok || holding != c.id {
		t.Errorf("Rest = %v, %q with the side chat's turn running", ok, holding)
	}
	close(gate)
	idle(t, side)
	if ok, _ := svc.Rest(); !ok {
		t.Error("a quiet side chat holds the restart")
	}
	svc.Unrest()
}

// A side chat brought back after a restart, archived as it can't load,
// takes no running work of its chat's: its base, the chat's items as
// they stand, is kept as a fork's is, what ran ended and its state
// notices gone.
func TestASideChatThatCantComeBackHoldsNothingOfItsChat(t *testing.T) {
	svc, agent, c, side := keptSide(t, true)
	svc.sideIdle(side.id)
	c.mu.Lock()
	c.items = slices.Insert(c.items, 0, model.Item{ID: "toolu_sub", Kind: model.ToolCall, Status: "in_progress", Agent: "helper",
		Subagent: &model.Subagent{State: model.RunRunning}}, model.Item{ID: "differs", Kind: model.Notice, Status: model.NoticeHistoryDiffers})
	c.mu.Unlock()
	agent.mu.Lock()
	agent.loadErr = errors.New("no conversation found")
	agent.mu.Unlock()
	testcheck.NoErr(t, svc.Reopen(c.id))
	var archived *chat
	testcheck.Wait(t, "the side chat archived", func() bool {
		for _, a := range svc.openChats() {
			a.mu.Lock()
			ok := a.record.Archived && a.record.SessionID == side.id
			a.mu.Unlock()
			if ok {
				archived = a
				return true
			}
		}
		return false
	})
	archived.mu.Lock()
	defer archived.mu.Unlock()
	if it := archived.itemLocked("toolu_sub"); it == nil || it.Subagent == nil || running(*it) || !archived.quietLocked() {
		t.Errorf("the archived side chat runs its chat's subagent: %+v in %s", it, describe(archived.items))
	}
}

// A side chat brought back after a restart takes its chat's items raw,
// state notices and all; archived, its own part starts where the kept
// base ends, so its first message is its own and not the chat's.
func TestASideChatBackFromARestartArchivesAtItsOwnPart(t *testing.T) {
	svc, _, c, side := keptSide(t, true)
	svc.sideIdle(side.id)
	c.mu.Lock()
	c.items = slices.Insert(c.items, 0, model.Item{ID: "differs", Kind: model.Notice, Status: model.NoticeHistoryDiffers})
	c.mu.Unlock()
	testcheck.NoErr(t, svc.Reopen(c.id))
	back := shownSide(t, svc, c)
	id, err := svc.ArchiveSide(t.Context(), back.id)
	testcheck.NoErr(t, err)
	a := svc.chats[id]
	a.mu.Lock()
	defer a.mu.Unlock()
	r := a.record
	if r.SideOf == nil || r.SideOf.Base >= len(a.items) {
		t.Fatalf("it came from %+v over %s", r.SideOf, describe(a.items))
	}
	if first := a.items[r.SideOf.Base]; first.Kind != model.UserMessage || first.Text != "Why four each?" {
		t.Errorf("its own part starts at %+v in %s", first, describe(a.items))
	}
	if slices.ContainsFunc(a.items, shownOnly) {
		t.Errorf("a state notice was kept: %s", describe(a.items))
	}
}
