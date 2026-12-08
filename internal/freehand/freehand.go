// Package freehand runs Freehand (freehand 0.1.3, `freehand acp`,
// github.com/microsoft/FreeHand) as one of Nushi's agents. Freehand speaks
// ACP v1 over stdio, but 0.1.3 exposes no model or reasoning-effort config
// options over ACP, so Nushi runs it through a thin bridge (`nushid
// freehand-acp`) that proxies `freehand acp`, lists models via `freehand
// models`, and updates a session's config.json before reloading it. What
// Freehand does is in docs/facts/freehand.md.
package freehand

import (
	"cmp"
	"context"
	"errors"
	"fmt"
	"io"
	"log/slog"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"sync/atomic"

	acp "github.com/afrase/acp-go/unstable"

	"github.com/afrase/nushi/internal/agentproc"
	"github.com/afrase/nushi/internal/model"
)

// Command is the nushid subcommand that runs the bridge.
const Command = "freehand-acp"

// CLI is freehand's program, Min the oldest Nushi takes (`freehand acp`
// ships in 0.1.3: docs/facts/freehand.md).
const (
	CLI = "freehand"
	Min = "0.1.3"
)

// Tested are the freehand versions Nushi was built against.
var Tested = []string{"0.1.3"}

// Harness is freehand as Nushi runs it, for the chats feature's
// interfaces. Nothing here reads freehand's files.
type Harness struct{}

// Info is what Harness is. Freehand speaks ACP v1 (`freehand acp`) with
// loadSession, images and embedded context, and no session/list, fork or
// delete; the bridge adds model and reasoning-effort config options. It
// accepts client MCP servers, but exposes them only through its bash tool
// with no permission prompt or structured MCP tool call, so ClientMCP
// stays off (ADR 0068, docs/facts/freehand.md).
func (Harness) Info() model.HarnessInfo {
	return model.HarnessInfo{Name: "freehand", Title: "Freehand", Resume: "freehand --resume"}
}

// Start starts the bridge (`nushid freehand-acp`) in dir and r's
// environment (the login shell's, ADR 0048), its stderr to log. Closing
// its input shuts down `freehand acp`, which cancels active turns and
// cleans up running commands.
func (Harness) Start(dir string, r model.AgentRun, client acp.Client, log *slog.Logger) (*agentproc.Agent, error) {
	cmd, err := agentproc.SelfCommand(Command, dir, r.Env)
	if err != nil {
		return nil, err
	}
	return agentproc.Start(cmd, client, log)
}

// Home is Freehand's data and config folder: $FREEHAND_HOME, else
// ~/.freehand.
func Home() string {
	home, _ := os.UserHomeDir()
	return cmp.Or(os.Getenv("FREEHAND_HOME"), filepath.Join(home, ".freehand"))
}

// Gone says a session/load error means Freehand no longer has the session:
// Invalid params (-32602), "Session not found.", not ACP's Resource not
// found. A session of another folder ("cwd does not match the saved
// session directory.") is still Freehand's, so it isn't gone.
func (Harness) Gone(err error) bool {
	e, ok := errors.AsType[*acp.Error](err)
	return ok && e.Code == acp.ErrorCodeInvalidParams && strings.Contains(e.Message, "Session not found")
}

// warnTo is where warnf writes: the bridge's stderr, a buffer in a test.
var warnTo io.Writer = os.Stderr

func warnf(format string, args ...any) {
	_, _ = fmt.Fprintf(warnTo, "freehand-acp: "+format+"\n", args...)
}

// ServeBridge is the Command: it finds freehand and runs the bridge for
// the client on in and out (the process's stdin and stdout) until the
// client goes. Its own lines and freehand's stderr go to errOut (the
// process's stderr), which the daemon logs with the chat's attributes. A
// freehand not found is initialize's error.
//
// `freehand acp` stays in the bridge's process group (agentproc.Pipe), so
// the daemon's stop of the bridge, which kills its group, ends Freehand
// and what it started too. It is killed once its connection ends, and
// before ServeBridge returns.
func ServeBridge(in io.Reader, out, errOut io.Writer) {
	warnTo = errOut
	bin, err := exec.LookPath(CLI)
	if err != nil {
		err = errors.New("Freehand isn't installed: there's no freehand on PATH")
	}
	cfg := Config{Home: Home(), Problem: err}
	var started atomic.Pointer[agentproc.Piped]
	if err == nil {
		cfg.StartChild = func(client acp.Client) (*acp.AgentConn, error) {
			p, err := agentproc.Pipe(bin, []string{"acp"}, "", nil, errOut, false) // lives until its connection ends; the freehand found on PATH
			if err != nil {
				return nil, err
			}
			started.Store(p)
			conn := acp.NewAgentConn(
				p.Out, p.In,
				func(*acp.AgentConn) acp.Client { return client },
				acp.WithWriteLimit(model.MaxAgentMessage),
				acp.WithReadLimit(agentproc.MaxRead),
			)
			go func() {
				<-conn.Done()
				p.Kill()
			}()
			return conn, nil
		}
		cfg.ListModels = func(ctx context.Context) ([]modelEntry, error) {
			return listModels(ctx, bin, modelsTimeout)
		}
	}
	Serve(in, out, cfg)
	if p := started.Load(); p != nil {
		p.Kill()
	}
}
