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
	} else if s, whole := maskedInput(input, inputCap(it)); s != "" {
		it.Input, it.LongInput = cutHead(s, whole), shellText(it, s, whole)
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
	return cutHead(maskedInput(raw, rawCap))
}

// maskedInput is a tool call's input as indented JSON, what looks secret
// masked (secrets.MaskInput), up to n bytes, and whether that is all of
// it; "" when it holds nothing. Only what is kept is masked
// (secrets.MaskInputHead): an agent decides how long an input is, and
// masking 5 MB took seconds on each update that carried it (issue #132).
func maskedInput(raw json.RawMessage, n int) (string, bool) {
	raw = bytes.TrimSpace(raw)
	if empty(raw) {
		return "", true
	}
	return secrets.MaskInputHead(string(raw), n)
}

// inputCap is how much of a call's masked input keepRaw keeps: up to
// shellCap for a command (shellText), else what Input holds.
func inputCap(it *model.Item) int {
	if it.ToolKind == "execute" {
		return shellCap
	}
	return rawCap
}

// cutHead is a masked input's head (maskedInput) as Input keeps it: cut
// to rawCap, and marked as cut where it isn't all of the input.
func cutHead(s string, whole bool) string {
	if !whole && len(s) <= rawCap {
		return s + "\n…"
	}
	return cut(s)
}

// shellCap is how much of a command's input an item keeps for the related
// worktrees' rule (Item.LongInput), past Input's rawCap: an agent writes it,
// so it is bounded, but well past what one command naming the 64
// worktrees a kind holds takes (70 long paths are about 9 KB), and the
// record grows by at most this much for each such command cut.
const shellCap = 64 << 10

// shellText is what the related worktrees' rule reads of a command whose
// masked input (masked, up to shellCap, whole or not) Input cut: the
// input up to shellCap, cut before the word the cap falls in, so a path
// cut short isn't taken for a shorter one. Only for a command the rule
// reads (relatedSteps): a subagent's, or one of the chat's own agent's
// that says worktree in what is kept of it (the rule reads no more); ""
// for any other call, and for an input Input holds whole.
func shellText(it *model.Item, masked string, whole bool) string {
	if len(masked) <= rawCap || it.ToolKind != "execute" || it.Parent == "" && !saysWorktree(masked) {
		return ""
	}
	if whole && len(masked) <= shellCap {
		return masked
	}
	end := strings.LastIndexAny(masked[:min(len(masked), shellCap)], " \t\n\"'")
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
