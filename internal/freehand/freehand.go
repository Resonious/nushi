// Package freehand knows what Freehand (freehand 0.1.3, `freehand acp`,
// github.com/microsoft/FreeHand) does beyond ACP: how to start it, where
// its home folder is, its folder trust, and its session/load not-found
// error, as its Harness; the chats feature, which knows nothing of
// freehand, takes that through its interfaces. What it does is in
// docs/facts/freehand.md.
package freehand

import (
	"cmp"
	"errors"
	"log/slog"
	"os"
	"os/exec"
	"path/filepath"
	"strings"

	acp "github.com/afrase/acp-go/unstable"

	"github.com/afrase/nushi/internal/agentproc"
	"github.com/afrase/nushi/internal/model"
)

// Harness is freehand as Nushi runs it, for the chats feature's
// interfaces. Nothing here reads freehand's files.
type Harness struct{}

// Info is what Harness is. Freehand speaks ACP v1 (`freehand acp`) with
// loadSession, images and embedded context, and no session/list, fork,
// delete or config options. It accepts client MCP servers, but exposes
// them only through its bash tool with no permission prompt or structured
// MCP tool call, so ClientMCP stays off (ADR 0068, docs/facts/freehand.md).
func (Harness) Info() model.HarnessInfo {
	return model.HarnessInfo{Name: "freehand", Title: "Freehand", Resume: "freehand --resume"}
}

// Start starts the user's freehand (r's CLI) as an ACP agent, in dir (the
// daemon's folder) and r's environment (the login shell's, ADR 0048), its
// stderr to log. Closing its input cancels active turns and cleans up its
// running commands. Freehand reads its own config and credentials
// (~/.freehand, the environment); Nushi never does.
func (Harness) Start(dir string, r model.AgentRun, client acp.Client, log *slog.Logger) (*agentproc.Agent, error) {
	cmd := exec.Command(r.CLI, "acp") //nolint:gosec,noctx // lives until Stop or Close, not a context; the freehand found on PATH
	cmd.Dir, cmd.Env = dir, r.Env
	return agentproc.Start(cmd, client, log)
}

// CLI is freehand's program, Min the oldest Nushi takes (`freehand acp`
// ships in 0.1.3: docs/facts/freehand.md).
const (
	CLI = "freehand"
	Min = "0.1.3"
)

// Tested are the freehand versions Nushi was built against.
var Tested = []string{"0.1.3"}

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
