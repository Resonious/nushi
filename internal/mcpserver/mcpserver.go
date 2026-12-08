// Package mcpserver is `nushid tools-mcp`: a small MCP server over stdio
// that a chat's agent starts (Nushi names it in session/new's mcpServers),
// which lists and runs the tools the daemon grants the chat (ADR 0043).
// It knows no tool itself: it asks the daemon over its socket, with the
// chat's key from its environment.
package mcpserver

import (
	"bufio"
	"bytes"
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"net"
	"net/http"
	"slices"
	"sync"
	"time"
)

// Command is the subcommand of nushid that runs it.
const Command = "tools-mcp"

// The environment the daemon gives it: its socket, and the chat's key.
const (
	SocketEnv = "NUSHI_SOCKET"
	KeyEnv    = "NUSHI_TOOLS_KEY"
)

// ServeDaemon is the Command: it serves MCP on in and out (the process's
// stdin and stdout) until in ends, with the tools of the daemon on socket
// that key grants (SocketEnv's and KeyEnv's values, which the daemon
// gives it). It says on errOut (its stderr) why it stopped short, and
// returns the process's exit code: 2 without a socket or a key, 1 when
// serving failed, else 0.
func ServeDaemon(ctx context.Context, socket, key string, in io.Reader, out, errOut io.Writer) int {
	if socket == "" || key == "" {
		_, _ = fmt.Fprintln(errOut, "nushid tools-mcp: Nushi starts this for an agent, with its socket and a key")
		return 2
	}
	if err := Serve(ctx, in, out, NewDaemon(socket, key)); err != nil {
		_, _ = fmt.Fprintln(errOut, "nushid tools-mcp:", err)
		return 1
	}
	return 0
}

// Tools is where the tools come from: the daemon (or a test's fake).
type Tools interface {
	// List is the tools, and what they're for in this chat (MCP's
	// instructions, which agents put beside their system prompt).
	List(ctx context.Context) (json.RawMessage, string, error)
	Call(ctx context.Context, name string, args json.RawMessage) (text string, failed bool, err error)
}

// versions are the MCP versions it speaks; a client asking another gets
// the newest.
var versions = []string{"2024-11-05", "2025-03-26", "2025-06-18", "2025-11-25"}

type message struct {
	JSONRPC string          `json:"jsonrpc"`
	ID      json.RawMessage `json:"id,omitempty"`
	Method  string          `json:"method,omitempty"`
	Params  json.RawMessage `json:"params,omitempty"`
}

// response is the answer to a request: its result, or its error. The
// fields are in the order the answers have always had on the wire.
type response struct {
	Error   *rpcError       `json:"error,omitempty"`
	ID      json.RawMessage `json:"id"` // null when the request couldn't be read
	JSONRPC string          `json:"jsonrpc"`
	Result  any             `json:"result,omitempty"`
}

type rpcError struct {
	Code    int    `json:"code"`
	Message string `json:"message"`
}

// initializeResult is initialize's answer: the version agreed, the tools
// capability, who Nushi is, and the chat's instructions when there are any.
type initializeResult struct {
	Capabilities    capabilities `json:"capabilities"`
	Instructions    string       `json:"instructions,omitempty"`
	ProtocolVersion string       `json:"protocolVersion"`
	ServerInfo      serverInfo   `json:"serverInfo"`
}

// capabilities says the server has tools, with none of their options.
type capabilities struct {
	Tools struct{} `json:"tools"`
}

// serverInfo is who the server is, as initialize tells it.
type serverInfo struct {
	Name    string `json:"name"`
	Title   string `json:"title"`
	Version string `json:"version"`
}

// listResult is tools/list's answer: the tools as the daemon lists them.
type listResult struct {
	Tools json.RawMessage `json:"tools"`
}

// callResult is tools/call's answer: the tool's text, and whether it failed.
type callResult struct {
	Content []textContent `json:"content"`
	IsError bool          `json:"isError"`
}

// textContent is a piece of a call's answer that is text.
type textContent struct {
	Text string `json:"text"`
	Type string `json:"type"`
}

// callRequest is the body of a call posted to the daemon.
type callRequest struct {
	Arguments json.RawMessage `json:"arguments"`
	Name      string          `json:"name"`
}

// Serve answers MCP requests from in on out, a JSON-RPC message a line,
// each request in a goroutine of its own (a slow tool doesn't hold up a
// ping).
func Serve(ctx context.Context, in io.Reader, out io.Writer, tools Tools) error {
	var mu sync.Mutex
	send := func(v any) {
		b, err := json.Marshal(v)
		if err != nil {
			return
		}
		mu.Lock()
		defer mu.Unlock()
		_, _ = out.Write(append(b, '\n')) // a closed stdout ends the agent's side too
	}
	var wg sync.WaitGroup
	defer wg.Wait()
	sc := bufio.NewScanner(in)
	sc.Buffer(make([]byte, 64<<10), 16<<20)
	for sc.Scan() {
		line := bytes.TrimSpace(sc.Bytes())
		if len(line) == 0 {
			continue
		}
		var m message
		if err := json.Unmarshal(line, &m); err != nil {
			send(response{JSONRPC: "2.0", Error: &rpcError{-32700, "parse error"}})
			continue
		}
		if len(m.ID) == 0 { // a notification (initialized, cancelled): nothing to answer
			continue
		}
		wg.Go(func() {
			result, err := handle(ctx, m, tools)
			if err != nil {
				var re *rpcError
				if !errors.As(err, &re) {
					re = &rpcError{-32603, err.Error()}
				}
				send(response{JSONRPC: "2.0", ID: m.ID, Error: re})
				return
			}
			send(response{JSONRPC: "2.0", ID: m.ID, Result: result})
		})
	}
	return sc.Err()
}

func (e *rpcError) Error() string { return e.Message }

func handle(ctx context.Context, m message, tools Tools) (any, error) {
	switch m.Method {
	case "initialize":
		var p struct {
			ProtocolVersion string `json:"protocolVersion"`
		}
		_ = json.Unmarshal(m.Params, &p) // no version asked: the newest
		v := versions[len(versions)-1]
		if slices.Contains(versions, p.ProtocolVersion) {
			v = p.ProtocolVersion
		}
		result := initializeResult{ProtocolVersion: v, ServerInfo: serverInfo{Name: "nushi", Title: "Nushi", Version: "1"}}
		// Without the daemon now, the tools still say it when listed.
		if _, text, err := tools.List(ctx); err == nil {
			result.Instructions = text
		}
		return result, nil
	case "ping":
		return struct{}{}, nil
	case "tools/list":
		list, _, err := tools.List(ctx)
		if err != nil {
			return nil, err
		}
		return listResult{Tools: list}, nil
	case "tools/call":
		var p struct {
			Name      string          `json:"name"`
			Arguments json.RawMessage `json:"arguments"`
		}
		if err := json.Unmarshal(m.Params, &p); err != nil || p.Name == "" {
			return nil, &rpcError{-32602, "tools/call needs a tool's name"}
		}
		text, failed, err := tools.Call(ctx, p.Name, p.Arguments)
		if err != nil {
			text, failed = err.Error(), true // the agent sees the tool fail, and why
		}
		return callResult{Content: []textContent{{Text: text, Type: "text"}}, IsError: failed}, nil
	}
	return nil, &rpcError{-32601, "no method " + m.Method}
}

// Daemon is the daemon's tools, asked over its socket (HTTP/2 without
// TLS, as the app talks to it) with the chat's key, on one connection for
// the process's life.
type Daemon struct {
	key    string
	client *http.Client
}

// NewDaemon is the daemon listening on socket, asked with key.
func NewDaemon(socket, key string) *Daemon {
	p := new(http.Protocols)
	p.SetUnencryptedHTTP2(true)
	return &Daemon{key: key, client: &http.Client{Timeout: 2 * time.Minute, Transport: &http.Transport{
		Protocols: p,
		DialContext: func(ctx context.Context, _, _ string) (net.Conn, error) {
			return new(net.Dialer).DialContext(ctx, "unix", socket)
		},
	}}}
}

func (d *Daemon) post(ctx context.Context, path string, body, out any) error {
	b, err := json.Marshal(body)
	if err != nil {
		return err
	}
	// Plain HTTP/2 on the daemon's Unix socket; the host isn't looked up.
	req, err := http.NewRequestWithContext(ctx, http.MethodPost, "http://nushid"+path, bytes.NewReader(b)) //nolint:revive // as the app's socket transport

	if err != nil {
		return err
	}
	req.Header.Set("Authorization", "Bearer "+d.key)
	req.Header.Set("Content-Type", "application/json")
	resp, err := d.client.Do(req)
	if err != nil {
		return fmt.Errorf("can't reach Nushi: %w", err)
	}
	defer func() { _ = resp.Body.Close() }()
	if resp.StatusCode != http.StatusOK {
		msg, _ := io.ReadAll(io.LimitReader(resp.Body, 4096))
		return fmt.Errorf("nushi: %s", bytes.TrimSpace(msg))
	}
	return json.NewDecoder(resp.Body).Decode(out)
}

// List asks the daemon for the chat's tools and their instructions.
func (d *Daemon) List(ctx context.Context) (json.RawMessage, string, error) {
	var r struct {
		Tools        json.RawMessage `json:"tools"`
		Instructions string          `json:"instructions"`
	}
	err := d.post(ctx, "/tools/list", struct{}{}, &r)
	return r.Tools, r.Instructions, err
}

// Call asks the daemon to run one.
func (d *Daemon) Call(ctx context.Context, name string, args json.RawMessage) (string, bool, error) {
	var r struct {
		Text    string `json:"text"`
		IsError bool   `json:"isError"`
	}
	err := d.post(ctx, "/tools/call", callRequest{Arguments: args, Name: name}, &r)
	return r.Text, r.IsError, err
}
