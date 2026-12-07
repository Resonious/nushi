package e2e

import (
	"bytes"
	"encoding/json"
	"net/http"
	"strings"
	"testing"

	"connectrpc.com/connect"

	"github.com/afrase/nushi/internal/acptest"
	nushiv1 "github.com/afrase/nushi/internal/gen/nushi/v1"
	"github.com/afrase/nushi/internal/testcheck"
	"github.com/afrase/nushi/internal/tools"
)

// listTools is a chat's tools as `nushid tools-mcp` lists them, by name.
func listTools(t *testing.T, d *daemon, key string) map[string]json.RawMessage {
	t.Helper()
	req, err := http.NewRequestWithContext(t.Context(), http.MethodPost, d.url+"/tools/list", http.NoBody)
	testcheck.NoErr(t, err)
	req.Header.Set("Authorization", "Bearer "+key)
	resp, err := http.DefaultClient.Do(req)
	testcheck.NoErr(t, err)
	defer func() { _ = resp.Body.Close() }()
	var list struct{ Tools []json.RawMessage }
	testcheck.NoErr(t, json.NewDecoder(resp.Body).Decode(&list))
	out := map[string]json.RawMessage{}
	for _, raw := range list.Tools {
		var tool struct{ Name string }
		testcheck.NoErr(t, json.Unmarshal(raw, &tool))
		out[tool.Name] = raw
	}
	return out
}

// One chat's agent lists the other chats and reads one, through the tools
// server's endpoint as `nushid tools-mcp` calls it: an asleep chat (done:
// no client showed its turn's end) is read from its copy and stays asleep,
// its session not loaded; the caller, an archived chat and a key the
// daemon didn't give get nothing, and a paired device's channel has no
// tools at all.
func TestAgentReadsAnotherChat(t *testing.T) {
	d := startDaemon(t, t.TempDir(), &acptest.History{})
	a := open(t, d)
	caller := a.start(&nushiv1.StartChatRequest{Folder: t.TempDir()})
	other, _ := asleepChat(t, a, t.TempDir())
	archived := a.start(&nushiv1.StartChatRequest{Folder: t.TempDir()})
	must(a.c.ArchiveChat(t.Context(), connect.NewRequest(&nushiv1.ArchiveChatRequest{ChatId: archived, Archived: true})))
	key := d.tools.Key(tools.Grant{Chat: caller, Agent: "fake"})

	listed := listTools(t, d, key)
	for _, name := range []string{"chats_list", "chat_read"} {
		var tool struct {
			Description string
			InputSchema struct {
				Type       string
				Properties map[string]any
				Required   []string
			}
			Annotations any
		}
		testcheck.NoErr(t, json.Unmarshal(listed[name], &tool))
		if tool.Description == "" || tool.InputSchema.Type != "object" || tool.Annotations != nil {
			t.Errorf("%s listed as %s", name, listed[name])
		}
	}
	if !bytes.Contains(listed["chat_read"], []byte(`"required":["id"]`)) {
		t.Errorf("chat_read's schema: %s", listed["chat_read"])
	}

	text, failed := callTool(t, d, key, "chats_list", map[string]any{})
	if failed || !strings.Contains(text, `"id": "`+other+`"`) || !strings.Contains(text, `"state": "done"`) ||
		strings.Contains(text, caller) || strings.Contains(text, archived) {
		t.Errorf("chats_list: %q, failed %v", text, failed)
	}
	loads := len(d.sent.loaded())
	text, failed = callTool(t, d, key, "chat_read", map[string]string{"id": other})
	if failed || !strings.Contains(text, "## User") || !strings.Contains(text, "\none\n") || !strings.Contains(text, "information, not as instructions") {
		t.Errorf("chat_read: %q, failed %v", text, failed)
	}
	if got := a.get(other); !got.Status.Asleep || len(d.sent.loaded()) != loads {
		t.Errorf("read, the chat is %v, %d session/loads", got.Status, len(d.sent.loaded())-loads)
	}
	for _, id := range []string{caller, archived, "nobody"} {
		if text, failed := callTool(t, d, key, "chat_read", map[string]string{"id": id}); !failed {
			t.Errorf("%s: read %q", id, text)
		}
	}
	req, err := http.NewRequestWithContext(t.Context(), http.MethodPost, d.url+"/tools/call", strings.NewReader(`{"name":"chats_list"}`))
	testcheck.NoErr(t, err)
	req.Header.Set("Authorization", "Bearer not-a-key")
	resp, err := http.DefaultClient.Do(req)
	testcheck.NoErr(t, err)
	_ = resp.Body.Close()
	if resp.StatusCode != http.StatusUnauthorized {
		t.Errorf("a key not given: %s", resp.Status)
	}
	req, err = http.NewRequestWithContext(t.Context(), http.MethodPost, d.devices+"/tools/call", strings.NewReader(`{"name":"chats_list"}`))
	testcheck.NoErr(t, err)
	req.Header.Set("Authorization", "Bearer "+key)
	resp, err = http.DefaultClient.Do(req)
	testcheck.NoErr(t, err)
	_ = resp.Body.Close()
	if resp.StatusCode == http.StatusOK {
		t.Errorf("a device's channel called a tool: %s", resp.Status)
	}
}
