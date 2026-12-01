package chats

import (
	"bytes"
	"encoding/json"
	"strings"
	"unicode/utf8"

	"github.com/afrase/nushi/internal/model"
	"github.com/afrase/nushi/internal/secrets"
)

// rawCap is how much of a tool call's raw input or output an item keeps.
const rawCap = 8 << 10

// keepRaw keeps what the agent gave of a tool call beyond its content: its
// input (rawInput) as indented JSON unless the call has diffs, and its result (rawOutput) as text or
// indented JSON, but only while the content shows nothing (no text, diff or
// image) and the call isn't a command (whose output comes in the harness's
// _meta). An update without them leaves them as they were. Neither is
// masked or indented only to be dropped.
func keepRaw(it *model.Item, input, output json.RawMessage) {
	if len(it.Diffs) > 0 { // an edit's input is the file's text again
		it.Input, it.LongInput = "", ""
	} else if s := maskedInput(input); s != "" {
		it.Input, it.LongInput = cut(s), shellText(it, s)
	}
	if strings.TrimSpace(it.Text) != "" || len(it.Diffs) > 0 || len(it.Images) > 0 || it.ToolKind == "execute" {
		it.RawOutput = ""
	} else if s := outputText(output); s != "" {
		it.RawOutput = s
	}
}

// inputText is a tool call's input as indented JSON, what looks secret
// masked (secrets.MaskInput) before it is cut; "" when it holds nothing ({},
// null).
func inputText(raw json.RawMessage) string {
	return cut(maskedInput(raw))
}

// maskedInput is a tool call's input as indented JSON, what looks secret
// masked (secrets.MaskInput), whole; "" when it holds nothing.
func maskedInput(raw json.RawMessage) string {
	raw = bytes.TrimSpace(raw)
	if empty(raw) {
		return ""
	}
	return secrets.MaskInput(string(raw))
}

// shellCap is how much of a command's input an item keeps for the related
// worktrees' rule (Item.LongInput), past Input's rawCap: an agent writes it,
// so it is bounded, but well past what one command naming the 64
// worktrees a kind holds takes (70 long paths are about 9 KB), and the
// record grows by at most this much for each such command cut.
const shellCap = 64 << 10

// shellText is what the related worktrees' rule reads of a command whose
// masked input (masked) Input cut: the input up to shellCap, cut before
// the word the cap falls in, so a path cut short isn't taken for a
// shorter one. Only for a command the rule reads (relatedSteps): a
// subagent's, or one of the chat's own agent's that says worktree; ""
// for any other call, and for an input Input holds whole.
func shellText(it *model.Item, masked string) string {
	if len(masked) <= rawCap || it.ToolKind != "execute" || it.Parent == "" && !saysWorktree(masked) {
		return ""
	}
	if len(masked) <= shellCap {
		return masked
	}
	end := strings.LastIndexAny(masked[:shellCap], " \t\n\"'")
	return masked[:max(end, 0)]
}

// outputText is a tool call's raw result: a string as it is, a list of text
// blocks (Claude's tool_result content) as their text, else indented JSON.
func outputText(raw json.RawMessage) string {
	raw = bytes.TrimSpace(raw)
	if empty(raw) {
		return ""
	}
	var s string
	if json.Unmarshal(raw, &s) == nil {
		return cut(strings.TrimSpace(s))
	}
	var blocks []struct {
		Type string  `json:"type"`
		Text *string `json:"text"`
	}
	if json.Unmarshal(raw, &blocks) == nil && len(blocks) > 0 {
		texts := make([]string, 0, len(blocks))
		for _, b := range blocks {
			if b.Type != "text" || b.Text == nil {
				texts = nil
				break
			}
			texts = append(texts, *b.Text)
		}
		if texts != nil {
			return cut(strings.TrimSpace(strings.Join(texts, "\n\n")))
		}
	}
	return inputText(raw)
}

func empty(raw json.RawMessage) bool {
	switch string(raw) {
	case "", "null", "{}", "[]", `""`:
		return true
	}
	return false
}

// cut cuts s to rawCap bytes, on a character's boundary, marking the cut.
func cut(s string) string {
	if len(s) <= rawCap {
		return s
	}
	i := rawCap
	for i > 0 && !utf8.RuneStart(s[i]) {
		i--
	}
	return s[:i] + "\n…"
}
