package e2e

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"net"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"sync/atomic"
	"testing"

	"connectrpc.com/connect"

	"github.com/afrase/nushi/internal/acptest"
	"github.com/afrase/nushi/internal/features/agents"
	nushiv1 "github.com/afrase/nushi/internal/gen/nushi/v1"
	"github.com/afrase/nushi/internal/knownagents"
	"github.com/afrase/nushi/internal/model"
	"github.com/afrase/nushi/internal/testcheck"
	"github.com/afrase/nushi/internal/tools"
)

// fakeServerBin builds the servers feature's fake dev server.
func fakeServerBin(t *testing.T) string {
	t.Helper()
	bin := filepath.Join(t.TempDir(), "fakeserver")
	if out, err := exec.Command("go", "build", "-o", bin, "../features/servers/testdata/fakeserver").CombinedOutput(); err != nil {
		t.Fatalf("building the fake server: %v\n%s", err, out)
	}
	return bin
}

// freePort is a port nothing listens on now, for a launch file. Another
// program may take it before the server starts (the fake server's build
// comes between), and the server then gets the next free one, so a test
// reads the port from the server's row, never from here.
func freePort(t *testing.T) int {
	t.Helper()
	ln, err := net.Listen("tcp4", "127.0.0.1:0")
	testcheck.NoErr(t, err)
	defer ln.Close() //nolint:errcheck // a probe
	return ln.Addr().(*net.TCPAddr).Port
}

// A chat's folder's launch file lists its server, which starts on the
// Mac's word, says so as an event, and stops when the folder's last chat
// is archived; a paired device can do none of it (ADR 0098).
func TestDevServers(t *testing.T) {
	ctx := context.Background()
	repo := gitRepo(t)
	port := freePort(t)
	testcheck.Write(t, filepath.Join(repo, ".agents", "launch.json"),
		fmt.Sprintf(`{"configurations": [{"name": "web", "runtimeExecutable": %q, "port": %d}]}`, fakeServerBin(t), port))
	d := startDaemon(t, t.TempDir(), nil)
	a := open(t, d)
	id := a.start(&nushiv1.StartChatRequest{Folder: repo})
	list := must(a.c.ListServers(ctx, connect.NewRequest(&nushiv1.ListServersRequest{ChatId: id})))
	if len(list.Servers) != 1 || list.Servers[0].Name != "web" || list.Servers[0].State != nushiv1.DevServerState_DEV_SERVER_STATE_STOPPED {
		t.Fatalf("ListServers = %v", list)
	}
	hash := list.Servers[0].Hash
	phone := openAt(t, d.devices)
	if _, err := phone.c.StartServer(ctx, connect.NewRequest(&nushiv1.StartServerRequest{ChatId: id, Entry: &nushiv1.StartServerRequest_Index{Index: 0}, Hash: hash})); connect.CodeOf(err) != connect.CodePermissionDenied {
		t.Errorf("a device started a server: %v", err)
	}
	if _, err := a.c.StartServer(ctx, connect.NewRequest(&nushiv1.StartServerRequest{ChatId: id, Entry: &nushiv1.StartServerRequest_Name{Name: "web"}})); connect.CodeOf(err) != connect.CodeInvalidArgument {
		t.Errorf("a start without the entry's hash: %v", err)
	}
	must(a.c.StartServer(ctx, connect.NewRequest(&nushiv1.StartServerRequest{ChatId: id, Entry: &nushiv1.StartServerRequest_Name{Name: "web"}, Hash: hash})))
	a.waitFor("the server's change", func(e *nushiv1.EventsResponse) bool { return e.GetServersChanged() == repo })
	var row *nushiv1.DevServer
	until(t, "the server to answer", func() bool {
		row = must(a.c.ListServers(ctx, connect.NewRequest(&nushiv1.ListServersRequest{ChatId: id}))).Servers[0]
		return row.State == nushiv1.DevServerState_DEV_SERVER_STATE_RUNNING
	})
	if int(row.Port) < port || row.Url != fmt.Sprintf("http://localhost:%d", row.Port) {
		t.Fatalf("the server runs at %s, port %d, want its entry's port %d or the next free one", row.Url, row.Port, port)
	}
	must(a.c.ArchiveChat(ctx, connect.NewRequest(&nushiv1.ArchiveChatRequest{ChatId: id, Archived: true})))
	until(t, "the server to stop", func() bool {
		c, err := net.Dial("tcp4", fmt.Sprintf("127.0.0.1:%d", row.Port))
		if err == nil {
			_ = c.Close()
		}
		return err != nil
	})
}

// A chat's agent runs its folder's server by name through Nushi's tools:
// once it answers, the Mac is asked to show its page beside that chat;
// its log follows it on the Mac, never on a device (ADR 0100).
func TestAgentRunsADevServer(t *testing.T) {
	ctx := context.Background()
	repo := gitRepo(t)
	port := freePort(t)
	testcheck.Write(t, filepath.Join(repo, ".agents", "launch.json"),
		fmt.Sprintf(`{"configurations": [{"name": "web", "runtimeExecutable": %q, "port": %d}]}`, fakeServerBin(t), port))
	d := startDaemon(t, t.TempDir(), nil)
	a := open(t, d)
	id := a.start(&nushiv1.StartChatRequest{Folder: repo})
	key := d.tools.Key(tools.Grant{Chat: id, Agent: "fake"})
	text, failed := callTool(t, d, key, "preview_list", map[string]any{})
	var list struct {
		Servers []struct{ Name, State string }
	}
	if failed || json.Unmarshal([]byte(text), &list) != nil || len(list.Servers) != 1 || list.Servers[0].Name != "web" || list.Servers[0].State != "stopped" {
		t.Fatalf("preview_list: %q, failed %v", text, failed)
	}
	if text, failed = callTool(t, d, key, "preview_start", map[string]string{"name": "web"}); failed {
		t.Fatalf("preview_start: %q", text)
	}
	e := a.waitFor("the server's page", func(e *nushiv1.EventsResponse) bool { return e.GetShowUrl() != "" })
	row := must(a.c.ListServers(ctx, connect.NewRequest(&nushiv1.ListServersRequest{ChatId: id}))).Servers[0]
	if row.State != nushiv1.DevServerState_DEV_SERVER_STATE_RUNNING || row.LogId == "" || row.LogId != row.ServerId {
		t.Fatalf("row %v", row)
	}
	url := fmt.Sprintf("http://localhost:%d", row.Port)
	if int(row.Port) < port || row.Url != url || !strings.Contains(text, url) {
		t.Fatalf("the server runs at %s, port %d, want its entry's port %d or the next free one; preview_start said %q", row.Url, row.Port, port, text)
	}
	if e.ChatId != id || e.GetShowUrl() != url {
		t.Errorf("event %+v", e)
	}
	phone := openAt(t, d.devices)
	ps, err := phone.c.WatchServerLog(ctx, connect.NewRequest(&nushiv1.WatchServerLogRequest{ChatId: id, ServerId: row.LogId}))
	testcheck.NoErr(t, err)
	if ps.Receive() || connect.CodeOf(ps.Err()) != connect.CodePermissionDenied {
		t.Errorf("a device watched a server's log: %v", ps.Err())
	}
	_ = ps.Close()
	stream, err := a.c.WatchServerLog(ctx, connect.NewRequest(&nushiv1.WatchServerLogRequest{ChatId: id, ServerId: row.LogId}))
	testcheck.NoErr(t, err)
	defer func() { _ = stream.Close() }()
	var log strings.Builder
	for !strings.Contains(log.String(), fmt.Sprintf("listening on %d", row.Port)) {
		if !stream.Receive() {
			t.Fatalf("the log ended: %q, %v", log.String(), stream.Err())
		}
		log.Write(stream.Msg().Data)
	}
	if text, failed = callTool(t, d, key, "preview_logs", map[string]string{"name": "web"}); failed || !strings.Contains(text, "fakeserver starting") {
		t.Errorf("preview_logs: %q", text)
	}
	if text, failed = callTool(t, d, key, "preview_stop", map[string]string{"name": "web"}); failed || text != "Stopped web." {
		t.Errorf("preview_stop: %q", text)
	}
	for stream.Receive() {
		if stream.Msg().Ended {
			return
		}
	}
	t.Errorf("the log never said it ended: %v", stream.Err())
}

// trustOnFake is the "fake" agent's trust record: a folder brings it
// nothing to run while trusted is set, else a hook nobody trusted.
type trustOnFake struct{ trusted *atomic.Bool }

func (f trustOnFake) Runs(string) ([]model.FolderRun, string, error) {
	if f.trusted.Load() {
		return nil, "", nil
	}
	return []model.FolderRun{{File: ".fake/hooks.json", What: "Hook on start", Command: "./setup.sh"}}, "", nil
}

func (trustOnFake) Key(string) string                      { return "" }
func (trustOnFake) Trusted(string, []string) (bool, error) { return false, nil }

// Running dev servers hold the update's restart; the user's Restart now
// (a stop while the app asks for the restart) keeps them, and the next
// daemon, as main builds it, checks each and starts it again: here once
// with the folder trusted for the chat's agent, once not, when the row
// says why. A stop with no restart asked keeps none (issue 71).
func TestDevServersComeBackAfterRestartNow(t *testing.T) {
	repo := gitRepo(t)
	testcheck.Write(t, filepath.Join(repo, ".agents", "launch.json"),
		fmt.Sprintf(`{"configurations": [{"name": "web", "runtimeExecutable": %q, "port": %d}]}`, fakeServerBin(t), freePort(t)))
	trusted := &atomic.Bool{}
	trusted.Store(true)
	known := []knownagents.Agent{{Agent: agents.Agent{Name: "fake"}, Trust: trustOnFake{trusted}}}
	data := t.TempDir()
	d := startDaemonKnowing(t, data, &acptest.History{}, known)
	kept := filepath.Join(data, "servers-kept.json")
	a := open(t, d)
	id := a.start(&nushiv1.StartChatRequest{Folder: repo})
	list := func() *nushiv1.DevServer {
		return must(a.c.ListServers(t.Context(), connect.NewRequest(&nushiv1.ListServersRequest{ChatId: id}))).Servers[0]
	}
	is := func(state nushiv1.DevServerState) func() bool {
		return func() bool { return list().State == state }
	}
	run := func() {
		must(a.c.StartServer(t.Context(), connect.NewRequest(&nushiv1.StartServerRequest{ChatId: id, Entry: &nushiv1.StartServerRequest_Name{Name: "web"}, Hash: list().Hash})))
		until(t, "the server to answer", is(nushiv1.DevServerState_DEV_SERVER_STATE_RUNNING))
	}
	// restart stops the daemon, as Restart now does when asked is set (a
	// stop while the app asks for the update's restart, as its pings do),
	// says whether it kept the servers, and starts the next.
	restart := func(asked, wantKept bool) {
		t.Helper()
		if asked {
			holds := must(a.c.RestartWhenIdle(t.Context(), connect.NewRequest(&nushiv1.RestartWhenIdleRequest{}))).Holds
			if len(holds) != 1 || holds[0].Why != "a dev server runs" || holds[0].ChatId != id {
				t.Errorf("the restart waits for %v, want the dev server", holds)
			}
		}
		d.stop()
		if _, err := os.Stat(kept); (err == nil) != wantKept || err != nil && !errors.Is(err, os.ErrNotExist) {
			t.Errorf("asked %v: the servers kept: %v, want %v", asked, err, wantKept)
		}
		*d = *startDaemonKnowing(t, data, d.history, known)
		a = open(t, d)
		if _, err := os.Stat(kept); !errors.Is(err, os.ErrNotExist) {
			t.Errorf("the kept servers' file stays once read: %v", err)
		}
	}

	run()
	restart(true, true)
	until(t, "the kept server to run again", is(nushiv1.DevServerState_DEV_SERVER_STATE_RUNNING))

	restart(false, false) // no restart asked of this daemon
	if r := list(); r.State != nushiv1.DevServerState_DEV_SERVER_STATE_STOPPED {
		t.Errorf("after a stop for no restart the server is %v", r.State)
	}

	run()
	trusted.Store(false)
	restart(true, true)
	until(t, "the kept server to be refused", func() bool {
		r := list()
		return r.State == nushiv1.DevServerState_DEV_SERVER_STATE_FAILED && strings.Contains(r.Error, "isn't trusted now")
	})
}
