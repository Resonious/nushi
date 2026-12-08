package ante

import (
	"context"
	"encoding/json"
	"errors"
	"io"
	"os"
	"strings"

	"github.com/afrase/nushi/internal/agentproc"
)

// Server is a Spawn of bin (`ante serve --stdio`) with env (nil: this
// process's), its stderr to stderr (nil: dropped), in a process group of
// its own (so the MCP servers it starts go with it): the daemon's MCP
// check's, whose output is dropped.
func Server(bin string, env []string, stderr io.Writer) Spawn { return server(bin, env, stderr, true) }

// bridged is the bridge's Spawn of bin: Server's, its stderr the
// bridge's, which the daemon logs, in the bridge's own process group, so
// the daemon's stop of the bridge ends it and the MCP servers it started
// too (agentproc.Pipe). What a closed session's host left lives until
// then.
func bridged(bin string, stderr io.Writer) Spawn { return server(bin, nil, stderr, false) }

func server(bin string, env []string, stderr io.Writer, own bool) Spawn {
	return func(cwd string) (agentproc.Program, error) {
		p, err := agentproc.Pipe(bin, []string{"serve", "--stdio"}, cwd, env, stderr, own) // lives until the session or the check ends, which kills it
		if err != nil {
			return agentproc.Program{}, err
		}
		return p.Program(), nil
	}
}

// CheckMCP has a throwaway Ante host connect to your MCP servers and says
// how each went, by name: "" for one that connected, else Ante's words on
// why it failed (a name it doesn't list is left out). The session starts
// in an empty folder (Ante reads no project's MCP servers) and gets no
// input, so Ante saves nothing. A server that hangs fails after Ante's
// 15 s. With no servers Ante says nothing of them: don't ask then.
//
// Until 0.4 Ante tells in its warm-up notice: InfoBlock
// "mcp-warmup-<session>" has a line "MCP server '<name>' failed: <why>"
// per failure and ends with "MCP ready: …" (or "MCP warm-up: 0/n …" when
// none connected). From 0.4 there is no notice: once every server has
// connected or failed, ExtensionRefreshed lists them all, and only when
// one failed an Info of kind "mcp_failed" follows, a "<name> failed:
// <why>" in its details per failure. Nothing ends that, so the check asks
// for a ContextReport once the servers are listed: the host answers after
// what it had to say (docs/facts/ante.md).
func CheckMCP(ctx context.Context, spawn Spawn) (map[string]string, error) {
	dir, err := os.MkdirTemp("", "nushi-ante-mcp-")
	if err != nil {
		return nil, err
	}
	defer os.RemoveAll(dir) //nolint:errcheck // a temp folder
	h, err := startHost(spawn, dir)
	if err != nil {
		return nil, err
	}
	defer func() {
		h.kill()
		for range h.events { // the reader may be waiting on a full channel nobody else reads
		}
		<-h.exited
	}()
	if err := h.send(map[string]any{"StartSession": map[string]any{"cwd": dir}}); err != nil {
		return nil, err
	}
	w := warmup{out: map[string]string{}}
	for {
		select {
		case <-ctx.Done():
			return nil, errors.New("Ante didn't finish connecting to its MCP servers in time")
		case ev, ok := <-h.events:
			if !ok {
				return nil, errors.New("Ante stopped before it connected to its MCP servers")
			}
			if w.take(ev) {
				return w.out, nil
			}
			if w.listed && !w.old && !w.asked {
				w.asked = true
				if err := h.send("ContextReport"); err != nil {
					return nil, err
				}
			}
		}
	}
}

// warmup reads a session's MCP warm-up: the servers by name, "" or why one
// failed.
type warmup struct {
	block  string // the notice's id, once the session started
	old    bool   // the notice began: an Ante before 0.4, which ends it
	listed bool   // ExtensionRefreshed listed the servers
	asked  bool   // the ContextReport that ends a 0.4 warm-up is asked for
	out    map[string]string
}

// take reads one event; true once the warm-up is over.
func (w *warmup) take(ev event) bool {
	switch ev.Name {
	case "SessionStart":
		var s struct {
			SessionID string `json:"session_id"`
		}
		_ = json.Unmarshal(ev.Payload, &s)
		w.block = "mcp-warmup-" + s.SessionID
	case "InfoBlockStart":
		var a struct {
			ID string `json:"id"`
		}
		_ = json.Unmarshal(ev.Payload, &a)
		w.old = w.old || w.block != "" && a.ID == w.block
	case "ContextReport":
		return w.asked
	case "Info":
		var n struct {
			Kind    string   `json:"kind"`
			Details []string `json:"details"`
		}
		_ = json.Unmarshal(ev.Payload, &n) // before 0.4 an Info is text: no kind
		if n.Kind != "mcp_failed" {
			return false
		}
		for _, d := range n.Details {
			if name, why, ok := w.failure(d); ok {
				w.out[name] = why
			}
		}
	case "ExtensionRefreshed":
		var r struct {
			Servers []struct {
				Name string `json:"name"`
			} `json:"mcp_servers"`
		}
		_ = json.Unmarshal(ev.Payload, &r)
		for _, s := range r.Servers {
			if _, seen := w.out[s.Name]; !seen {
				w.out[s.Name] = ""
			}
		}
		w.listed = w.listed || len(r.Servers) > 0
	case "InfoBlockAppend":
		var a struct {
			ID     string `json:"id"`
			Detail string `json:"detail"`
		}
		_ = json.Unmarshal(ev.Payload, &a)
		if a.ID != w.block || w.block == "" {
			return false
		}
		if strings.HasPrefix(a.Detail, "MCP ready:") || strings.HasPrefix(a.Detail, "MCP warm-up:") {
			return true
		}
		if rest, ok := strings.CutPrefix(a.Detail, "MCP server '"); ok {
			if name, why, ok := strings.Cut(rest, "' failed: "); ok {
				w.out[name] = why
			}
		}
	}
	return false
}

// failure reads a 0.4 failure's line, "<name> failed: <why>": the name is
// the longest listed server's that begins it (a name may hold " failed: "
// itself), else what stands before the first " failed: ".
func (w *warmup) failure(line string) (name, why string, ok bool) {
	for known := range w.out {
		if rest, found := strings.CutPrefix(line, known+" failed: "); found && len(known) > len(name) {
			name, why, ok = known, rest, true
		}
	}
	if ok {
		return name, why, true
	}
	return strings.Cut(line, " failed: ")
}
