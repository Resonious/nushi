package codex

import (
	"encoding/json"
	"fmt"
)

// meta is an ACP _meta object. acp-go's Meta fields, and so the Harness
// methods that read them, are map[string]any, the library's own type:
// _meta is open by the protocol. What the Go agent puts on a command's
// call is read here as one struct (readTerminal), and the fork _meta
// Nushi sends it is written from one (forkAtMeta), never indexed in place.
type meta = map[string]any

// terminal is what a command's call says in its _meta, as codex-acp did:
// a piece of its output (terminal_output_delta) and how it ended
// (terminal_exit).
type terminal struct {
	HasOutput bool   // a piece of output came
	Output    string // the piece
	Exited    bool   // the command ended
	// ExitCode is its exit code, as JSON's numbers come; nil when it came
	// with none, or not as a number.
	ExitCode *float64
	// Signal is the signal that ended it, as the agent named it (a name or
	// a number); nil when none was named.
	Signal *string
}

// readTerminal reads m's terminal keys as they come off the wire: objects
// as encoding/json decodes them, map[string]any, and numbers as float64.
func readTerminal(m meta) terminal {
	out, _ := m["terminal_output_delta"].(map[string]any)
	exit, exited := m["terminal_exit"].(map[string]any)
	t := terminal{HasOutput: out != nil, Exited: exited}
	t.Output, _ = out["data"].(string)
	if code, ok := exit["exit_code"].(float64); ok {
		t.ExitCode = &code
	}
	if s := exit["signal"]; s != nil {
		named := fmt.Sprint(s)
		t.Signal = &named
	}
	return t
}

// forkMeta is session/fork's _meta that cuts the fork after the turn of
// an agent message: `_meta.jetbrains.air.fork`, version 1 (ForkAt).
type forkMeta struct {
	JetBrains struct {
		AIR struct {
			Fork struct {
				MessageID string `json:"messageId"`
				Version   int    `json:"version"`
			} `json:"fork"`
		} `json:"air"`
	} `json:"jetbrains"`
}

// forkAtMeta is the forkMeta of messageID, as the agent reads it: nested
// maps, as JSON decodes them, so a reader in the same process (a test's
// fake agent) sees what an agent across the pipe would.
func forkAtMeta(messageID string) meta {
	var v forkMeta
	v.JetBrains.AIR.Fork.MessageID, v.JetBrains.AIR.Fork.Version = messageID, 1
	b, _ := json.Marshal(v) // a string and a number: it encodes
	var m meta
	_ = json.Unmarshal(b, &m) // what Marshal wrote decodes
	return m
}
