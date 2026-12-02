package e2e

import (
	"context"
	"slices"
	"sync"
	"testing"
	"time"

	"connectrpc.com/connect"

	"github.com/afrase/nushi/internal/acptest"
	"github.com/afrase/nushi/internal/features/chats"
	nushiv1 "github.com/afrase/nushi/internal/gen/nushi/v1"
	"github.com/afrase/nushi/internal/testcheck"
)

// Side chats go from the agent's history when their chat's agent stops:
// here by a reload. One open as the daemon stops is kept, and comes back
// (TestASideChatOutlivesTheDaemon).
func TestSideChatsLeaveNoHistory(t *testing.T) {
	ctx := context.Background()
	history := &acptest.History{}
	dir := t.TempDir()
	d := startDaemon(t, dir, history)
	a := open(t, d)
	id := a.start(&nushiv1.StartChatRequest{Folder: t.TempDir()})
	a.say(id, "hello")
	side := func() string {
		s := must(a.c.ForkChat(ctx, connect.NewRequest(&nushiv1.ForkChatRequest{ChatId: id}))).ChatId
		if !history.Has(s) {
			t.Fatalf("the fork %s isn't in the history", s)
		}
		return s
	}
	gone := func(s string) {
		t.Helper()
		if !testcheck.Eventually(func() bool { return !history.Has(s) }) {
			t.Errorf("side chat %s is still in the agent's history", s)
		}
	}

	s1 := side()
	must(a.c.ReloadChat(ctx, connect.NewRequest(&nushiv1.ReloadChatRequest{ChatId: id})))
	gone(s1)

	a.waitFor("the reload", idle)
	if s := a.get(id).Status.SideChat; s != "" {
		t.Errorf("the chat still names side chat %s after the reload", s)
	}
}

// sideBack waits for side chat side to be open again with text in it.
func sideBack(t *testing.T, a *app, side, text string) {
	t.Helper()
	until(t, "the side chat to be back", func() bool {
		r, err := a.c.GetChat(a.t.Context(), connect.NewRequest(&nushiv1.GetChatRequest{ChatId: side}))
		return err == nil && slices.ContainsFunc(r.Msg.Items, func(it *nushiv1.Item) bool { return it.Text == text })
	})
}

// A side chat open as the daemon stops is kept in its chat's record: the
// new daemon loads it again once the chat reopens, with its own messages,
// and it stays in the agent's history.
func TestASideChatOutlivesTheDaemon(t *testing.T) {
	ctx := context.Background()
	history := &acptest.History{}
	dir := t.TempDir()
	d := startDaemon(t, dir, history)
	a := open(t, d)
	id := a.start(&nushiv1.StartChatRequest{Folder: t.TempDir()})
	a.say(id, "hello")
	side := must(a.c.ForkChat(ctx, connect.NewRequest(&nushiv1.ForkChatRequest{ChatId: id}))).ChatId
	if got := a.get(id).Status.SideChat; got != side {
		t.Fatalf("the chat's status names side chat %q, want %q", got, side)
	}
	a.say(side, "an aside")
	d.stop()

	d = startDaemon(t, dir, history)
	a = open(t, d)
	a.get(id) // shown: it reopens, and its side chat with it
	sideBack(t, a, side, "an aside")
	until(t, "the chat's status to name it", func() bool { return a.get(id).Status.SideChat == side })
	if !history.Has(side) {
		t.Error("the side chat's session was deleted")
	}
}

// The app quits with a side chat open: once the short grace has passed
// (shortSidesGrace), its session is closed, but it stays kept, and an app
// that comes back gets it again as it shows the chat.
func TestASideChatOutlivesTheAppLeaving(t *testing.T) {
	history := &acptest.History{}
	d := startDaemon(t, t.TempDir(), history, shortSidesGrace)
	a := open(t, d)
	id := a.start(&nushiv1.StartChatRequest{Folder: t.TempDir()})
	a.say(id, "hello")
	side := must(a.c.ForkChat(context.Background(), connect.NewRequest(&nushiv1.ForkChatRequest{ChatId: id}))).ChatId
	a.say(side, "an aside")
	a.quit()
	until(t, "the side chat to close", func() bool {
		_, err := d.chats.Get(side)
		return err != nil
	})
	if !history.Has(side) {
		t.Fatal("the side chat's session was deleted as the app left")
	}
	a = open(t, d)
	must(a.c.ReopenChat(context.Background(), connect.NewRequest(&nushiv1.ReopenChatRequest{ChatId: id})))
	sideBack(t, a, side, "an aside")
}

// Side chats stay while any app follows, the Mac's or a phone's: the Mac
// quitting doesn't close the one a phone is using.
func TestSideChatsStayWhileAPhoneFollows(t *testing.T) {
	g := &graces{}
	ctx := context.Background()
	history := &acptest.History{}
	d := startDaemon(t, t.TempDir(), history, g.hold)
	mac, phone := open(t, d), openAt(t, d.devices)
	id := mac.start(&nushiv1.StartChatRequest{Folder: t.TempDir()})
	mac.say(id, "hello")
	side := must(phone.c.ForkChat(ctx, connect.NewRequest(&nushiv1.ForkChatRequest{ChatId: id}))).ChatId
	mac.quit()
	until(t, "the Mac's app to leave", func() bool { return d.chats.Followers() == 1 })
	g.end() // any grace the Mac's leaving began
	if !history.Has(side) {
		t.Fatal("the Mac quitting closed the side chat a phone follows")
	}
	phone.quit()
	until(t, "the side chats' grace", func() bool { return g.count() > 0 })
	g.end()
	until(t, "the side chat to close once every app had", func() bool {
		_, err := d.chats.Get(side)
		return err != nil
	})
	if !history.Has(side) {
		t.Error("the side chat's session was deleted: it's kept to open again")
	}
}

// A side chat starts in its chat's mode, the agent's permission control,
// not the agent's default; a mode picked in it is its own: the chat stays
// in its mode, and new chats start in the one picked last in a chat.
func TestASideChatStartsInItsChatsMode(t *testing.T) {
	ctx := context.Background()
	d := startDaemon(t, t.TempDir(), &acptest.History{})
	a := open(t, d)
	id := a.start(&nushiv1.StartChatRequest{Agent: "codex", Folder: t.TempDir()})
	a.say(id, "hello")
	setMode := func(chat, mode string) {
		must(a.c.SetConfigOption(ctx, connect.NewRequest(&nushiv1.SetConfigOptionRequest{ChatId: chat, ConfigId: "mode", Value: mode})))
	}
	setMode(id, "read-only")
	side := must(a.c.ForkChat(ctx, connect.NewRequest(&nushiv1.ForkChatRequest{ChatId: id}))).ChatId
	if mode := modeOf(a.get(side).Config); mode != "read-only" {
		t.Fatalf("the side chat starts in %q, want its chat's read-only", mode)
	}
	setMode(side, "agent-full-access")
	if side, chat := modeOf(a.get(side).Config), modeOf(a.get(id).Config); side != "agent-full-access" || chat != "read-only" {
		t.Errorf("side chat in %q, chat in %q; want full access, read-only", side, chat)
	}
	next := must(a.c.StartChat(ctx, connect.NewRequest(&nushiv1.StartChatRequest{Agent: "codex", Folder: t.TempDir()})))
	if mode := modeOf(a.get(next.ChatId).Config); mode != "read-only" {
		t.Errorf("a new chat starts in %q: the side chat's mode was remembered", mode)
	}
}

// shortSidesGrace makes the daemon's side chats close 10 ms after the
// last app goes (startDaemon's timing).
func shortSidesGrace(tm *chats.Timing) { tm.SidesGrace = 10 * time.Millisecond }

// graces holds the side chats' graces for one daemon (its hold, as
// startDaemon's timing): each grace begun is kept, never ended by a clock,
// and end runs those still pending, as their timers would have.
type graces struct {
	mu    sync.Mutex
	begun []grace
}

type grace struct {
	timer *time.Timer
	run   func()
}

// hold makes the daemon begin its side chats' graces in g.
func (g *graces) hold(tm *chats.Timing) { tm.SidesAfter = g.begin }

// holdQuiet makes the daemon begin its waits for an own turn's quiet in g
// (chats.Timing.QuietAfter).
func (g *graces) holdQuiet(tm *chats.Timing) { tm.QuietAfter = g.begin }

func (g *graces) begin(_ time.Duration, f func()) *time.Timer {
	g.mu.Lock()
	defer g.mu.Unlock()
	timer := time.AfterFunc(time.Hour, func() {}) // only to be stopped: end runs f
	g.begun = append(g.begun, grace{timer, f})
	return timer
}

// count is how many graces have begun.
func (g *graces) count() int {
	g.mu.Lock()
	defer g.mu.Unlock()
	return len(g.begun)
}

// end ends every grace begun and not stopped since.
func (g *graces) end() {
	g.mu.Lock()
	begun := g.begun
	g.begun = nil
	g.mu.Unlock()
	for _, gr := range begun {
		if gr.timer.Stop() {
			gr.run()
		}
	}
}
