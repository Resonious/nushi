package claude

import (
	"strings"

	"github.com/afrase/nushi/internal/model"
)

// Interrupted says a replayed user message's text is the mark Claude
// Code writes into its history where the user stopped a turn, not the
// user's words (InterruptMark).
func (Harness) Interrupted(text string) bool { return InterruptMark(text) }

// InterruptMark says a user message's text is the mark Claude Code writes
// into its history where the user stopped a turn (docs/facts/claude.md),
// not the user's words.
func InterruptMark(text string) bool {
	switch strings.TrimSpace(text) {
	case "[Request interrupted by user]", "[Request interrupted by user for tool use]":
		return true
	}
	return false
}

// Notice reads a message chunk the agent marks as a notice of Claude
// Code's own, not the model's words: `_meta.claudeCode.kind`
// "informational", sent as agent text to a client without ACP's notices
// (docs/facts/claude.md), its level as a bold label ("**Notice:** …",
// none for "info"). The text loses the label. Stopped says it is the
// notice that Claude's safeguards stopped the response before it and
// Claude goes on once: the stopped part, if any streamed, is the message
// just before.
func (Harness) Notice(m meta, text string) (model.AgentNotice, bool) {
	cc := readClaudeCode(m)
	if cc.Kind != "informational" {
		return model.AgentNotice{}, false
	}
	level := cc.Level
	if level != "" && level != "info" {
		text = strings.TrimPrefix(text, "**"+strings.ToUpper(level[:1])+level[1:]+":** ")
	}
	return model.AgentNotice{
		Text:    text,
		Warning: level == "warning",
		Stopped: strings.Contains(text, "'s safeguards stopped the response above"),
	}, true
}
