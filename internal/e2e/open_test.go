package e2e

import (
	"context"
	"errors"
	"io"
	"os"
	"path/filepath"
	"strings"
	"testing"

	"connectrpc.com/connect"

	acp "github.com/afrase/acp-go/unstable"

	"github.com/afrase/nushi/internal/acptest"
	nushiv1 "github.com/afrase/nushi/internal/gen/nushi/v1"
)

// inTerminal runs the fake agent on history as a terminal would, outside the
// daemon: it starts a session in dir and sends prompts; it returns the
// session's id, and what a later load of it replays (the session's
// history, as a resume in the terminal would show it).
func inTerminal(t *testing.T, history *acptest.History, dir string, prompts ...string) (string, func() []string) {
	t.Helper()
	ctx := context.Background()
	connect := func(h acp.Client) *acp.AgentConn {
		toR, toW := io.Pipe()
		fromR, fromW := io.Pipe()
		go func() { (&acptest.Agent{History: history}).Serve(toR, fromW); _ = fromW.Close() }()
		t.Cleanup(func() { _ = toW.Close() })
		c := acp.NewAgentConn(fromR, toW, func(*acp.AgentConn) acp.Client { return h })
		if _, err := c.Initialize(ctx, &acp.InitializeRequest{ProtocolVersion: acp.LatestProtocolVersion}); err != nil {
			t.Fatal(err)
		}
		return c
	}
	c := connect(&replay{})
	s, err := c.NewSession(ctx, &acp.NewSessionRequest{Cwd: dir})
	if err != nil {
		t.Fatal(err)
	}
	for _, p := range prompts {
		if _, err := c.Prompt(ctx, &acp.PromptRequest{SessionID: s.SessionID, Prompt: []acp.ContentBlock{{Type: "text", Text: &acp.TextContent{Text: p}}}}); err != nil {
			t.Fatal(err)
		}
	}
	return string(s.SessionID), func() []string {
		r := &replay{}
		if _, err := connect(r).LoadSession(ctx, &acp.LoadSessionRequest{SessionID: s.SessionID, Cwd: dir}); err != nil {
			t.Fatal(err)
		}
		return r.texts
	}
}

// replay keeps the user's messages a session/load replays.
type replay struct {
	acp.UnimplementedClient
	texts []string
}

func (r *replay) SessionUpdate(_ context.Context, n *acp.SessionNotification) error {
	if c := n.Update.UserMessageChunk; c != nil {
		r.texts = append(r.texts, c.Content.Text.Text)
	}
	return nil
}

func (*replay) RequestPermission(context.Context, *acp.RequestPermissionRequest) (*acp.RequestPermissionResponse, error) {
	return nil, errors.New("no")
}

// A session started in a terminal is listed for its folder (not the chats'
// sessions), opens as a chat with its transcript replayed, takes a turn
// that lands in the same history, and is then a chat: no longer listed,
// and opening it again gives the same chat.
func TestOpenASessionStartedElsewhere(t *testing.T) {
	ctx := context.Background()
	history := &acptest.History{}
	d := startDaemon(t, t.TempDir(), history)
	a := open(t, d)
	dir, _ := filepath.EvalSymlinks(t.TempDir())
	link := filepath.Join(t.TempDir(), "link") // Nushi's chats spell the folder so
	if err := os.Symlink(dir, link); err != nil {
		t.Fatal(err)
	}
	ours := a.start(&nushiv1.StartChatRequest{Folder: link})
	a.send(ours, "a chat of Nushi's")
	a.waitFor("its reply", turnEnded(ours))
	sid, resume := inTerminal(t, history, dir, "hello from the terminal")
	inTerminal(t, history, t.TempDir(), "another folder's")

	list := func() *nushiv1.ListAgentSessionsResponse {
		return must(a.c.ListAgentSessions(ctx, connect.NewRequest(&nushiv1.ListAgentSessionsRequest{Folder: link})))
	}
	found := list()
	if !found.CanList || len(found.Sessions) != 1 || found.Sessions[0].SessionId != sid ||
		found.Sessions[0].Title != "hello from the terminal" || found.Sessions[0].UpdatedUnixMs == 0 || found.Sessions[0].Folder != dir {
		t.Fatalf("listed %v, want the terminal's session only", found)
	}
	// Opened from every folder's list (its cwd), it joins the chats already
	// in the folder, as they spell it.
	open := func() string {
		return must(a.c.OpenAgentSession(ctx, connect.NewRequest(&nushiv1.OpenAgentSessionRequest{
			Folder: dir, SessionId: sid, Title: found.Sessions[0].Title}))).ChatId
	}
	chatID := open()
	snap := a.get(chatID)
	want := "USER_MESSAGE:hello from the terminal:\nAGENT_MESSAGE:You said: hello from the terminal:"
	if got := transcript(snap.Items); got != want || snap.Status.Busy || snap.Chat.Folder != link || snap.Chat.Title != "hello from the terminal" {
		t.Errorf("opened: %s (%v, %s, %q)\nwant:\n%s", got, snap.Status.Busy, snap.Chat.Folder, snap.Chat.Title, want)
	}

	a.send(chatID, "and from Nushi")
	a.waitFor("the reply", func(e *nushiv1.EventsResponse) bool {
		return e.ChatId == chatID && strings.Contains(e.GetItem().GetItem().GetText(), "and from Nushi") &&
			e.GetItem().GetItem().GetKind() == nushiv1.ItemKind_ITEM_KIND_AGENT_MESSAGE
	})
	a.waitFor("the turn to end", turnEnded(chatID))
	if got := strings.Join(resume(), " | "); got != "hello from the terminal | and from Nushi" {
		t.Errorf("the terminal resumes %q, want one history with both", got)
	}

	if found := list(); len(found.Sessions) != 0 {
		t.Errorf("still listed: %v", found.Sessions)
	}
	if again := open(); again != chatID {
		t.Errorf("opened again as %s, want the chat %s", again, chatID)
	}
	chats := must(a.c.ListChats(ctx, connect.NewRequest(&nushiv1.ListChatsRequest{}))).Chats
	if len(chats) != 2 {
		t.Errorf("chats = %v, want Nushi's and the opened one", chats)
	}
}

// Every folder's sessions without a folder; Codex pages through all of
// them, so a page is gathered over its pages, newest first.
func TestListAcrossFoldersAndPages(t *testing.T) {
	ctx := context.Background()
	d := startDaemon(t, t.TempDir(), &acptest.History{})
	a := open(t, d)
	dir, _ := filepath.EvalSymlinks(t.TempDir())
	var mine []string
	for _, p := range []string{"one", "elsewhere", "two", "elsewhere", "elsewhere", "three"} {
		folder := dir
		if p == "elsewhere" {
			folder = t.TempDir()
		}
		sid := d.codexes.inTerminal(folder, p)
		if folder == dir {
			mine = append([]string{sid}, mine...)
		}
	}
	found := must(a.c.ListAgentSessions(ctx, connect.NewRequest(&nushiv1.ListAgentSessionsRequest{Agent: "codex", Folder: dir})))
	var got []string
	for _, s := range found.Sessions {
		got = append(got, s.SessionId)
	}
	if strings.Join(got, " ") != strings.Join(mine, " ") || found.NextCursor != "" {
		t.Errorf("listed %v (next %q), want %v, the newest first", got, found.NextCursor, mine)
	}
	if !found.OneWriter || found.SeesOpen {
		t.Errorf("one writer %v, sees open %v: want Codex's one writer, and no look at this Mac's processes", found.OneWriter, found.SeesOpen)
	}
	all := must(a.c.ListAgentSessions(ctx, connect.NewRequest(&nushiv1.ListAgentSessionsRequest{Agent: "codex"})))
	if len(all.Sessions) != 6 || all.Sessions[0].Title != "three" {
		t.Errorf("every folder's: %v", all.Sessions)
	}
	// Without a title from the list, the chat takes its first message's.
	id := must(a.c.OpenAgentSession(ctx, connect.NewRequest(&nushiv1.OpenAgentSessionRequest{Agent: "codex", Folder: dir, SessionId: mine[0]}))).ChatId
	if c := a.get(id).Chat; c.Title != "three" {
		t.Errorf("titled %q, want its first message", c.Title)
	}
}
