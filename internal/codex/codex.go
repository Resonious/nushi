// Package codex knows what Codex's ACP agent does beyond ACP: how to start
// it, and its quirks, as its Harness; the chats feature, which knows
// nothing of Codex, takes that through its interfaces. The agent is
// Nushi's Go agent (codex-acp-go's codexacp, run as `nushid codex-acp`,
// ADR 0142), which keeps codex-acp's wire shape where Nushi reads it; the
// facts here were first seen through codex-acp 2.12.1.
package codex

import (
	"encoding/json"
	"errors"
	"fmt"
	"log/slog"
	"strings"
	"unicode/utf8"

	acp "github.com/afrase/acp-go/unstable"
	"github.com/afrase/codex-acp-go/codexacp"

	"github.com/afrase/nushi/internal/agentproc"
	"github.com/afrase/nushi/internal/model"
	"github.com/afrase/nushi/internal/toolcall"
)

// Harness is Codex as Nushi runs it, for the chats feature's interfaces.
// Nothing here reads Codex's files: Local adds that.
type Harness struct{}

// Local is Harness with what reads Codex's files on this Mac (sessions.go).
// Tests use Harness alone.
type Local struct{ Harness }

// Info is what Harness is. The agent's session/delete archives the thread
// ($CODEX_HOME/archived_sessions); codex resume offers to unarchive it.
// Codex finds a session by its id whatever the folder, so it Moves.
func (Harness) Info() model.HarnessInfo {
	return model.HarnessInfo{Name: "codex", Title: "Codex", Resume: "codex resume", ClientMCP: true, DeleteArchives: true, OneWriter: true, Moves: true,
		OtherSuffix: "_note",          // "Additional answer or note" after a question
		OtherNotes:  model.NotesOnOne} // after the choice as "user_note: …" (codex-acp-go's askQuestions)
}

// Start starts Nushi's Go agent for Codex (ADR 0142), as claude.Harness
// does Claude's, running r's CLI, the user's Codex, as its native binary
// when npm installed it (Native). It needs no Node and nothing set up.
// Codex reads its own config and login ($CODEX_HOME, else ~/.codex); Nushi
// never does.
func (Harness) Start(dir string, r model.AgentRun, client acp.Client, log *slog.Logger) (*agentproc.Agent, error) {
	cmd, err := goCommand(dir, r.CLI, r.Env)
	if err != nil {
		return nil, err
	}
	return agentproc.Start(cmd, client, log)
}

// CLI is Codex's program.
const CLI = "codex"

// NoSignIn are the sign-in methods the Go agent may offer, as codex-acp
// did, that Nushi doesn't (ADR 0145): an API key ("api-key", from the
// request or the environment) and a model gateway ("gateway"), which are
// the user's keys, and ChatGPT's device code ("chat-gpt-device-code"),
// whose code and page the agent shows through a URL elicitation Nushi
// doesn't take. "chat-gpt" stays: the agent opens the browser and waits on
// its own.
var NoSignIn = []string{"api-key", "chat-gpt-device-code", "gateway"}

// Tested are the Codex versions Nushi was run with: codex-acp's own (until
// milestone Z), then the user's (0.163.0 through codex-acp and the Go
// agent, 0.172.0 through codex-acp 2.12.1; docs/facts/codex.md).
var Tested = []string{"0.160.1", "0.163.0", "0.172.0"}

// ReadOnlyMode is Codex's read-only sandbox (docs/facts/codex.md).
func (Harness) ReadOnlyMode() string { return "read-only" }

// Gone says a session/load error means Codex has no rollout of the
// session (deleted, or never written): the Go agent answers, as codex-acp
// (2.2.2, 2.12.1) did, Internal error (-32603) with data.details "no
// rollout found for thread id <id>", the app-server's message.
// An archived session ("session <id> is archived. Run `codex unarchive
// <id>`…") is still Codex's, so it isn't gone.
func (Harness) Gone(err error) bool {
	e, ok := errors.AsType[*acp.Error](err)
	if !ok || e.Code != acp.ErrorCodeInternalError {
		return false
	}
	var d struct {
		Details string `json:"details"`
	}
	_ = json.Unmarshal(e.Data, &d)
	return strings.HasPrefix(d.Details, "no rollout found for thread id ")
}

// ForkAt says how to fork a session at a message, if the agent is the Go
// agent (codex-acp-go's codexacp): the same vendor meta as Claude's agent
// takes (`_meta.jetbrains.air.fork`, ADR 0020), which codex-acp honored
// for any client and codexacp reads the same. Codex cuts the fork after
// the whole turn that has the message.
func (Harness) ForkAt(init *acp.InitializeResponse) func(messageID string) map[string]any {
	if init.AgentInfo == nil || init.AgentInfo.Name != codexacp.Name {
		return nil
	}
	return func(messageID string) map[string]any {
		return map[string]any{"jetbrains": map[string]any{"air": map[string]any{
			"fork": map[string]any{"version": 1, "messageId": messageID}}}}
	}
}

// ToolCall reads a command's output, which the agent sends a client
// without terminals (Nushi) in pieces, as `_meta.terminal_output_delta`,
// and how it ended, `_meta.terminal_exit`, as codex-acp did. The call's
// content is then only a reference to a terminal: its text is the output
// in a fence, after "Exit code N" when it failed. Only the output's last
// 64 KiB is kept, said so above it. A call without either is left as it
// is. An MCP call gets its server and tool, and kind "other" (readMCP).
func (Harness) ToolCall(it *model.Item, meta map[string]any, input json.RawMessage) (ownText bool) {
	readMCP(it, input)
	out, _ := meta["terminal_output_delta"].(map[string]any)
	exit, ok := meta["terminal_exit"].(map[string]any)
	if out == nil && !ok {
		return false
	}
	data, _ := out["data"].(string)
	it.Output = keep(it.Output + data)
	body, cut := strings.CutPrefix(it.Output, notShown+"\n")
	it.Text = toolcall.Fence(body)
	if cut {
		it.Text = notShown + "\n\n" + it.Text
	}
	switch code, isCode := exit["exit_code"].(float64); {
	case isCode && code != 0:
		it.Text = fmt.Sprintf("Exit code %d\n\n%s", int(code), it.Text)
	case ok && !isCode && exit["signal"] != nil:
		it.Text = fmt.Sprintf("Ended by signal %v\n\n%s", exit["signal"], it.Text)
	}
	return true
}

// keptOutput is how much of a command's output a call keeps: a build or
// a test run can print for an hour, and each piece rewrites the call's
// text and sends the whole call to every client again, so a MiB a piece
// left a slow client (the phone, through the relay) behind the events
// hub. 64 KiB is what Claude's background commands keep.
const keptOutput = 64 << 10

// notShown is the line output let go of starts with.
const notShown = "… (earlier output not shown)"

// keep is output's last keptOutput bytes from a line's start (a
// character's, in a line that long) after notShown's line, or output
// whole when it's no longer.
func keep(output string) string {
	if len(output) <= keptOutput+len(notShown)+1 {
		return output
	}
	s := output[len(output)-keptOutput:]
	if i := strings.IndexByte(s, '\n'); i >= 0 && i < len(s)-1 {
		s = s[i+1:]
	} else {
		for s != "" && !utf8.RuneStart(s[0]) {
			s = s[1:]
		}
	}
	return notShown + "\n" + s
}
