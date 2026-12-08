package ante

import (
	"bufio"
	"context"
	"encoding/json"
	"io"
	"maps"
	"os"
	"path/filepath"
	"strings"
	"testing"
	"time"

	"github.com/afrase/nushi/internal/agentproc"
)

// A host's stderr goes where Server was told (the bridge's, which the
// daemon logs), and kill ends it.
func TestServerStderr(t *testing.T) {
	bin := filepath.Join(t.TempDir(), "ante")
	if err := os.WriteFile(bin, []byte("#!/bin/sh\necho \"$1 $2: no provider\" >&2\nexec cat\n"), 0o755); err != nil {
		t.Fatal(err)
	}
	var stderr strings.Builder
	p, err := Server(bin, nil, &stderr)(t.TempDir())
	if err != nil {
		t.Fatal(err)
	}
	if _, err := p.In.Write([]byte("{}\n")); err != nil {
		t.Fatal(err)
	}
	if line, err := bufio.NewReader(p.Out).ReadString('\n'); line != "{}\n" {
		t.Fatalf("%q, %v", line, err)
	}
	p.Kill()
	if got := stderr.String(); got != "serve --stdio: no provider\n" {
		t.Errorf("stderr %q", got)
	}
}

// TestCheckMCPLeavesEventsUnread: the check returns at "MCP ready" though
// the host has more events than the reader's buffer left to send, which
// nobody reads after.
func TestCheckMCPLeavesEventsUnread(t *testing.T) {
	out := `{"event":{"SessionStart":{"session_id":"s1"}}}` + "\n" +
		`{"event":{"InfoBlockAppend":{"id":"mcp-warmup-s1","detail":"MCP ready: 0 servers"}}}` + "\n" +
		strings.Repeat(`{"event":"Goodbye"}`+"\n", 300)
	done := make(chan error, 1)
	go func() {
		_, err := CheckMCP(t.Context(), func(string) (agentproc.Program, error) {
			return agentproc.Program{In: discard{io.Discard}, Out: strings.NewReader(out), Kill: func() {}}, nil
		})
		done <- err
	}()
	select {
	case err := <-done:
		if err != nil {
			t.Fatal(err)
		}
	case <-time.After(5 * time.Second):
		t.Fatal("the check never returned")
	}
}

// answering is a fake host: it says first, then answers each op it is
// sent with the next of answers, as Ante answers in order.
func answering(first string, answers ...string) Spawn {
	return func(string) (agentproc.Program, error) {
		opsR, opsW := io.Pipe()
		outR, outW := io.Pipe()
		go func() {
			defer outW.Close() //nolint:errcheck // a pipe
			if _, err := io.WriteString(outW, first); err != nil {
				return
			}
			ops := bufio.NewScanner(opsR)
			for _, a := range answers {
				if !ops.Scan() {
					return
				}
				if _, err := io.WriteString(outW, a); err != nil {
					return
				}
			}
			_, _ = io.Copy(io.Discard, opsR)
		}()
		kill := func() {
			_ = opsR.Close()
			_ = outR.Close()
		}
		return agentproc.Program{In: opsW, Out: outR, Kill: kill}, nil
	}
}

const (
	started = `{"event":{"SessionStart":{"session_id":"s1"}}}` + "\n" +
		`{"event":{"ExtensionRefreshed":{"session_id":"s1","mcp_servers":[]}}}` + "\n"
	report = `{"event":{"ContextReport":{"used_tokens":1}}}` + "\n"
)

// Ante 0.4 has no warm-up notice: the servers are listed once each has
// connected or failed, a failure's words follow in an Info, and nothing
// ends it but the answer to the ContextReport the check then asks for.
func TestCheckMCPReadsAnte04(t *testing.T) {
	listed := `{"event":{"ExtensionRefreshed":{"session_id":"s1","mcp_servers":[` +
		`{"name":"good","tools":[{"name":"ping"}]},{"name":"none","tools":[]},` +
		`{"name":"it failed: twice","tools":[]},{"name":"it","tools":[]}]}}}` + "\n"
	failed := `{"event":{"Info":{"kind":"mcp_failed","headline":"MCP: 2 of 4 servers connected","details":[` +
		`"it failed: twice failed: timed out connecting to MCP server 'it failed: twice' after 15s",` +
		`"it failed: connection closed: initialize response"]}}}` + "\n"
	for name, c := range map[string]struct {
		first string
		want  map[string]string
	}{
		"all connected": {
			started + `{"event":{"ExtensionRefreshed":{"session_id":"s1","mcp_servers":[{"name":"good","tools":[]}]}}}` + "\n",
			map[string]string{"good": ""},
		},
		"some failed": {
			started + listed + failed,
			map[string]string{
				"good": "", "none": "",
				"it failed: twice": "timed out connecting to MCP server 'it failed: twice' after 15s",
				"it":               "connection closed: initialize response",
			},
		},
		"another notice is no failure": {
			started + `{"event":{"Info":{"kind":"update","headline":"A new Ante","details":["x failed: no"]}}}` + "\n" + listed,
			map[string]string{"good": "", "none": "", "it failed: twice": "", "it": ""},
		},
	} {
		t.Run(name, func(t *testing.T) {
			ctx, cancel := context.WithTimeout(t.Context(), 5*time.Second)
			defer cancel()
			got, err := CheckMCP(ctx, answering(c.first, "", report))
			if err != nil {
				t.Fatal(err)
			}
			if !maps.Equal(got, c.want) {
				t.Errorf("got %q, want %q", got, c.want)
			}
		})
	}
}

// An Ante before 0.4 ends its own notice: the check asks it nothing, and
// its ContextReport-less end is the notice's last line.
func TestCheckMCPAsksAnOlderAnteNothing(t *testing.T) {
	out := `{"event":{"SessionStart":{"session_id":"s1"}}}` + "\n" +
		`{"event":{"InfoBlockStart":{"id":"mcp-warmup-s1","header":"Warming up 2 MCP servers"}}}` + "\n" +
		`{"event":{"ExtensionRefreshed":{"session_id":"s1","mcp_servers":[{"name":"good","tools":[]},{"name":"bad","tools":[]}]}}}` + "\n"
	end := `{"event":{"InfoBlockAppend":{"id":"mcp-warmup-s1","detail":"MCP server 'bad' failed: no"}}}` + "\n" +
		`{"event":{"InfoBlockAppend":{"id":"mcp-warmup-s1","detail":"MCP ready: 1/2 servers connected, 0 tools registered."}}}` + "\n"
	var asked strings.Builder
	spawn := func(string) (agentproc.Program, error) {
		return agentproc.Program{In: discard{&asked}, Out: strings.NewReader(out + end), Kill: func() {}}, nil
	}
	got, err := CheckMCP(t.Context(), spawn)
	if err != nil {
		t.Fatal(err)
	}
	if want := map[string]string{"good": "", "bad": "no"}; !maps.Equal(got, want) {
		t.Errorf("got %q, want %q", got, want)
	}
	if strings.Contains(asked.String(), "ContextReport") {
		t.Errorf("asked %s", asked.String())
	}
	// Its StartSession is a session's (TestOpsOnTheWire).
	if first, _, _ := strings.Cut(anteIDs.ReplaceAllString(asked.String(), "${1}_X"), "\n"); !strings.HasPrefix(first, `{"id":"op_X","op":{"StartSession":{"cwd":"`) ||
		!strings.HasSuffix(first, `"}}}`) || strings.Count(first, `"`) != 12 {
		t.Errorf("the check's first op: %s", first)
	}
}

// An Error's words are its text, or from Ante 0.4 its headline and
// details.
func TestSaid(t *testing.T) {
	for payload, want := range map[string]string{
		`"Invalid OpMsg JSON"`:                                         "Invalid OpMsg JSON",
		`{"headline":"Invalid OpMsg JSON","details":[]}`:               "Invalid OpMsg JSON",
		`{"headline":"No key","details":["set one","or sign in"]}`:     "No key\nset one\nor sign in",
		`{"kind":"x","headline":"Subagent a launched","details":null}`: "Subagent a launched",
	} {
		if got := said(json.RawMessage(payload)); got != want {
			t.Errorf("said(%s) = %q, want %q", payload, got, want)
		}
	}
}
