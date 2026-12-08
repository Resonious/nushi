package mcpserver

import (
	"bufio"
	"io"
	"net"
	"net/http"
	"path/filepath"
	"testing"
)

// escLT and escGT are < and > as encoding/json escapes them in a string.
const (
	escLT = "\\u003c"
	escGT = "\\u003e"
)

// TestAnswersOnTheWire holds each answer as the agent reads it, byte for
// byte: an agent's MCP client reads these lines, so a field's order or an
// empty field that changes is a change of protocol.
func TestAnswersOnTheWire(t *testing.T) {
	for _, tc := range []struct {
		name  string
		tools Tools
		line  string
		want  string
	}{
		{"initialize", fakeTools{}, `{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-06-18"}}`,
			`{"id":1,"jsonrpc":"2.0","result":{"capabilities":{"tools":{}},"instructions":"This chat works on ACME-12.","protocolVersion":"2025-06-18","serverInfo":{"name":"nushi","title":"Nushi","version":"1"}}}`},
		{"initialize without the daemon", noDaemon{}, `{"jsonrpc":"2.0","id":"a","method":"initialize"}`,
			`{"id":"a","jsonrpc":"2.0","result":{"capabilities":{"tools":{}},"protocolVersion":"2025-11-25","serverInfo":{"name":"nushi","title":"Nushi","version":"1"}}}`},
		{"ping", fakeTools{}, `{"jsonrpc":"2.0","id":2,"method":"ping"}`,
			`{"id":2,"jsonrpc":"2.0","result":{}}`},
		{"tools/list", fakeTools{}, `{"jsonrpc":"2.0","id":3,"method":"tools/list"}`,
			`{"id":3,"jsonrpc":"2.0","result":{"tools":[{"name":"echo","description":"","inputSchema":{"type":"object"}}]}}`},
		{"tools/list without the daemon", noDaemon{}, `{"jsonrpc":"2.0","id":4,"method":"tools/list"}`,
			`{"error":{"code":-32603,"message":"can't reach Nushi"},"id":4,"jsonrpc":"2.0"}`},
		{"tools/call", fakeTools{}, `{"jsonrpc":"2.0","id":5,"method":"tools/call","params":{"name":"echo","arguments":{"a":"<b>"}}}`,
			`{"id":5,"jsonrpc":"2.0","result":{"content":[{"text":"said {\"a\":\"` + escLT + `b` + escGT + `\"}","type":"text"}],"isError":false}}`},
		{"a failed call", fakeTools{}, `{"jsonrpc":"2.0","id":6,"method":"tools/call","params":{"name":"broken"}}`,
			`{"id":6,"jsonrpc":"2.0","result":{"content":[{"text":"can't reach Nushi","type":"text"}],"isError":true}}`},
		{"a call without a name", fakeTools{}, `{"jsonrpc":"2.0","id":7,"method":"tools/call","params":{}}`,
			`{"error":{"code":-32602,"message":"tools/call needs a tool's name"},"id":7,"jsonrpc":"2.0"}`},
		{"no such method", fakeTools{}, `{"jsonrpc":"2.0","id":8,"method":"resources/list"}`,
			`{"error":{"code":-32601,"message":"no method resources/list"},"id":8,"jsonrpc":"2.0"}`},
		{"not JSON", fakeTools{}, `not json`,
			`{"error":{"code":-32700,"message":"parse error"},"id":null,"jsonrpc":"2.0"}`},
	} {
		t.Run(tc.name, func(t *testing.T) {
			inR, inW := io.Pipe()
			outR, outW := io.Pipe()
			go func() {
				_ = Serve(t.Context(), inR, outW, tc.tools)
				_ = outW.Close()
			}()
			t.Cleanup(func() { _ = inW.Close() })
			if _, err := io.WriteString(inW, tc.line+"\n"); err != nil {
				t.Fatal(err)
			}
			lines := bufio.NewScanner(outR)
			if !lines.Scan() {
				t.Fatal("no answer")
			}
			if got := lines.Text(); got != tc.want {
				t.Errorf("\n got %s\nwant %s", got, tc.want)
			}
		})
	}
}

// TestCallOnTheWire holds the body Daemon.Call posts to the daemon's
// tools endpoint, byte for byte, with arguments and without.
func TestCallOnTheWire(t *testing.T) {
	sock := filepath.Join(t.TempDir(), "s.sock")
	ln, err := new(net.ListenConfig).Listen(t.Context(), "unix", sock)
	if err != nil {
		t.Fatal(err)
	}
	bodies := make(chan string, 2)
	srv := &http.Server{Protocols: new(http.Protocols), Handler: http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) { //nolint:gosec // a test's server
		b, _ := io.ReadAll(r.Body)
		bodies <- string(b)
		_, _ = io.WriteString(w, `{"text":"ok"}`)
	})}
	srv.Protocols.SetUnencryptedHTTP2(true)
	go func() { _ = srv.Serve(ln) }()
	t.Cleanup(func() { _ = srv.Close() })

	d := NewDaemon(sock, "k")
	for _, tc := range []struct {
		args string
		want string
	}{
		{`{"a":1}`, `{"arguments":{"a":1},"name":"which"}`},
		{"", `{"arguments":null,"name":"which"}`},
	} {
		var args []byte
		if tc.args != "" {
			args = []byte(tc.args)
		}
		if _, _, err := d.Call(t.Context(), "which", args); err != nil {
			t.Fatal(err)
		}
		if got := <-bodies; got != tc.want {
			t.Errorf("\n got %s\nwant %s", got, tc.want)
		}
	}
}
