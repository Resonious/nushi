// Package omp knows what oh-my-pi (omp 18.12.6, `omp --mode acp`) does
// beyond ACP: how to start it, and its quirks, as its Harness; the chats
// feature, which knows nothing of omp, takes that through its interfaces.
package omp

import (
	"encoding/json"
	"log/slog"
	"os/exec"
	"strings"

	acp "github.com/afrase/acp-go/unstable"

	"github.com/afrase/nushi/internal/agentproc"
	"github.com/afrase/nushi/internal/model"
)

// Harness is omp as Nushi runs it, for the chats feature's interfaces.
// Nothing here reads omp's files: Local adds that.
type Harness struct{}

// Local is Harness with what reads omp's files on this Mac (sessions.go).
// Tests use Harness alone.
type Local struct{ Harness }

// Info is what Harness is.
func (Harness) Info() model.HarnessInfo {
	return model.HarnessInfo{Name: "omp", Title: "oh-my-pi", Resume: "omp --resume", OneWriter: true,
		OtherSuffix: "__other",           // "Other (type your own)" after a question
		OtherNotes:  model.ReplacesOnOne} // its text drops a one-choice question's pick (docs/facts/omp.md)
}

// Start starts the user's omp (r's CLI) in its ACP mode, in dir (the
// daemon's folder) and r's environment (the login shell's, ADR 0048), its
// stderr to log; an omp installed with Bun finds the user's Bun on that
// PATH (`#!/usr/bin/env bun`). omp reads its own config and keys (~/.omp, the environment); Nushi
// never does.
func (Harness) Start(dir string, r model.AgentRun, client acp.Client, log *slog.Logger) (*agentproc.Agent, error) {
	cmd := exec.Command(r.CLI, "--mode", "acp") //nolint:gosec,noctx // lives until Stop or Close, not a context; the omp found on PATH
	cmd.Dir, cmd.Env = dir, r.Env
	return agentproc.Start(cmd, client, log)
}

// CLI is omp's program: its own binary, or a script that runs under Bun.
const CLI = "omp"

// Tested are the omp versions Nushi was run with.
var Tested = []string{"18.12.6", "19.4.1"}

// ToolCall drops the "$ " omp puts before a command's title: the app marks
// commands itself.
func (Harness) ToolCall(it *model.Item, _ map[string]any, _ json.RawMessage) (ownText bool) {
	if it.ToolKind == "execute" {
		it.Title = strings.TrimPrefix(it.Title, "$ ")
	}
	return false
}
