package chats

import (
	"encoding/json"
	"os"
	"path/filepath"
	"slices"
	"strings"
	"testing"
	"time"

	acp "github.com/afrase/acp-go/unstable"

	"github.com/afrase/nushi/internal/model"
	"github.com/afrase/nushi/internal/testcheck"
)

// A chat put to sleep and woken shows Nushi's copy of its transcript
// merged with the agent's replay (session/load, ADR 0047). The Go
// agent's replay must merge with no divider, the copy having been made
// live with the recording's agent or with the Go agent: its ids and
// texts are the ones Nushi saw live.
//
// The adapter's arm, a copy made live with claude-agent-acp, the Node
// adapter Claude ran through until 2026-11-04 (a chat that changed agent
// between sleeps), is testdata/claude-adapter-load: the load scenario as
// recorded through that adapter, frozen so a chat last run on it still
// reopens cleanly while the parity scenarios are recorded again through
// the Go agent. It goes when that support ends (not decided yet).
//
// A scenario that loads a session is merged at its load: the copy is the
// chat until then, the replay what the load sent. Any other recorded
// scenario with claude's history at its end has the Go agent load its
// first session after the recording, from that history, and is merged
// with the whole run's chat.
func TestClaudeMerge(t *testing.T) {
	for _, dir := range append(scenarios(t), adapterLoad) {
		t.Run(filepath.Base(dir), func(t *testing.T) {
			skipUnrecorded(t, dir)
			rec, sent := readACP(t, filepath.Join(dir, "acp.jsonl"))
			recorded := "the recording's"
			if dir == adapterLoad {
				recorded = "the adapter's"
			}
			var loads []string
			for _, e := range rec {
				if e.method == "session/load" && !e.done && !slices.Contains(loads, e.session) {
					loads = append(loads, e.session)
				}
			}
			var more []acpLine
			if len(loads) == 0 {
				sid, load := loadAfter(t, dir, rec, sent)
				loads, more = []string{sid}, load
			}
			goRun := runGoAgent(t, dir, sent, more)
			copies := map[string][]event{recorded: rec, "the Go agent's": goRun}
			replays := map[string][]event{"the Go agent's": goRun}
			if more == nil {
				replays[recorded] = rec
			}
			for _, sid := range loads {
				for cname, copied := range copies {
					c := copyOf(t, copied, sid)
					for rname, replayed := range replays {
						r := replayOf(t, replayed, sid)
						if len(r) == 0 {
							t.Errorf("%s replay of %s is empty", rname, sid)
						}
						merged := merge(c, r, claudeHarness)
						if slices.ContainsFunc(merged, func(it model.Item) bool { return it.Kind == model.Notice && it.Status == model.NoticeHistoryDiffers }) {
							t.Errorf("%s copy and %s replay of %s merge with a divider:\ncopy:   %s\nreplay: %s\nmerged: %s",
								cname, rname, sid, short(c), short(r), short(merged))
						}
						// Claude's mark of a stopped turn isn't the user's.
						if slices.ContainsFunc(merged, func(it model.Item) bool {
							return it.Kind == model.UserMessage && strings.Contains(it.Text, "[Request interrupted by user")
						}) {
							t.Errorf("%s copy and %s replay of %s show claude's interrupt mark: %s", cname, rname, sid, short(merged))
						}
					}
				}
			}
		})
	}
}

// adapterLoad is the load scenario as recorded through claude-agent-acp,
// frozen (TestClaudeMerge, TestAnAdapterChatResumesOnTheGoAgent).
var adapterLoad = filepath.Join("testdata", "claude-adapter-load")

// loadAfter is the session a scenario without a load of its own has
// loaded after its recording, the first it opened, and the lines that
// load it: a session/load and its answer. It skips a scenario without
// claude's history at its end, or that ends the session.
func loadAfter(t *testing.T, dir string, rec []event, sent []acpLine) (string, []acpLine) {
	t.Helper()
	if _, err := os.Stat(filepath.Join(dir, "history", "end")); err != nil {
		t.Skip("no load, and no history of claude's to load from")
	}
	var sid string
	for _, e := range rec {
		if e.method == "session/prompt" {
			sid = e.session
			break
		}
	}
	if sid == "" {
		t.Skip("no prompt: nothing to merge")
	}
	// The load sets the session up as session/new did (its folder, MCP
	// servers and _meta): the session is still open in the Go agent,
	// which restarts claude for a load that sets it up otherwise, and
	// Nushi only loads with the same setup.
	var params map[string]json.RawMessage
	for _, l := range sent {
		var m rpc
		testcheck.NoErr(t, json.Unmarshal(l.Msg, &m))
		var p struct {
			SessionID string `json:"sessionId"`
		}
		_ = json.Unmarshal(m.Params, &p)
		if l.Dir == "in" && p.SessionID == sid && (m.Method == "session/close" || m.Method == "session/delete") {
			t.Skipf("the scenario ends session %s", sid)
		}
		if l.Dir == "in" && m.Method == "session/new" && params == nil {
			testcheck.NoErr(t, json.Unmarshal(m.Params, &params))
		}
	}
	params["sessionId"] = json.RawMessage(testcheck.JSON(t, sid))
	load, err := json.Marshal(map[string]any{"jsonrpc": "2.0", "id": "merge-load", "method": "session/load", "params": params})
	testcheck.NoErr(t, err)
	return sid, []acpLine{{Dir: "in", Msg: load}, {Dir: "out", Msg: json.RawMessage(`{"jsonrpc":"2.0","id":"merge-load","result":{}}`)}}
}

// copyOf is Nushi's copy of session sid's transcript: its chat as it
// stood before the session's first load, with the prompts it sent and
// the agent's requests (permissions, questions) it showed and answered.
func copyOf(t *testing.T, events []event, sid string) []model.Item {
	t.Helper()
	p := newPlayer(t, true)
	// A copy whose client went mid-turn (eof-mid-tool) keeps a turn no
	// answer ends, and closing its chat would wait out the agent's grace.
	p.timing.StopGrace = 10 * time.Millisecond
	for _, e := range events {
		if e.session == sid && e.method == "session/load" {
			break
		}
		p.play(e)
	}
	p.end()
	_, c, _ := p.chatOf(sid)
	return chatItems(c)
}

// replayOf is what session sid's last load replayed, as the chat sets it
// aside to merge (Service.open).
func replayOf(t *testing.T, events []event, sid string) []model.Item {
	t.Helper()
	load := loadOf(events, sid)
	if load == nil {
		return nil
	}
	_, _, c := newChat(t, claudeSession, &memModes{})
	// Set by hand, not through a reopen: what's fed is a recorded load's
	// replay, to a chat with no agent; a real reopen would need an agent
	// that replays the recording, which this fixture has none of.
	c.mu.Lock()
	c.beginOpLocked(opOpen)
	c.replaying = true
	c.mu.Unlock()
	children := map[string]bool{}
	for _, e := range load {
		if e.note != nil {
			sessionNote(c, *e.note, sid, children)
		}
	}
	c.mu.Lock()
	defer c.mu.Unlock()
	out := make([]model.Item, 0, len(c.replay))
	for _, it := range c.replay {
		out = append(out, timeless(it))
	}
	return out
}

// loadOf is what came of session sid's last load: its events from the
// load's request to its answer; nil when there was none.
func loadOf(events []event, sid string) []event {
	start, end := -1, len(events)
	for i, e := range events {
		if e.session == sid && e.method == "session/load" {
			if !e.done {
				start = i
			} else if i > start {
				end = i
			}
		}
	}
	if start < 0 {
		return nil
	}
	return events[start:end]
}

// sessionNote feeds c an update of session sid's (as its own) or of one
// of its subagents' sessions, which children keeps; others are passed
// over.
func sessionNote(c *chat, n acp.SessionNotification, sid string, children map[string]bool) {
	switch {
	case children[string(n.SessionID)]:
	case string(n.SessionID) == sid:
		if su := n.Update.SubagentUpdate; su != nil {
			children[string(su.SessionID)] = true
		}
		n.SessionID = "s1" // newChat's
	default:
		return
	}
	feed(c, []acp.SessionNotification{n})
}

// chatItems are the chat's items, without the times of this run.
func chatItems(c *chat) []model.Item {
	c.mu.Lock()
	defer c.mu.Unlock()
	out := make([]model.Item, 0, len(c.items))
	for _, it := range c.items {
		out = append(out, timeless(it))
	}
	return out
}
