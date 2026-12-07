// Package otherchats is the agent's read of the other chats open in
// Nushi (ADR 0158): the chats_list and chat_read tools every chat with
// Nushi's tools gets, read-only, beside show and the dev server tools. A
// read never wakes, reopens or marks seen the chat it reads; the
// harness's own ask before each call is the only gate.
package otherchats

import (
	"errors"
	"fmt"
	"iter"
	"slices"
	"strings"
	"time"
	"unicode/utf8"

	"github.com/afrase/nushi/internal/model"
	"github.com/afrase/nushi/internal/secrets"
)

// maxText is how many characters of a transcript chat_read returns at
// most: about 10,000 tokens, enough for the last few turns of a chat
// without filling the reader's context.
const maxText = 40_000

// maxTitle is how many characters of a tool call's title its line keeps.
const maxTitle = 200

// readable says an item is part of a transcript as text: the user's and
// the agent's messages and the agent's own tool calls, not a subagent's
// steps (Parent), thoughts, plans, prompts, questions or notices.
func readable(it model.Item) bool {
	return it.Parent == "" && (it.Kind == model.UserMessage || it.Kind == model.AgentMessage || it.Kind == model.ToolCall)
}

// errBefore is a before that gives nothing: it names no message or tool
// call of the chat, or nothing is left before it.
var errBefore = errors.New("nothing in that chat comes before that: it changed since (a rewind, or a compaction). Call chat_read again without before")

// page is the end of a transcript as text.
type page struct {
	text  string // the entries, oldest first, masked
	older string // the id to pass as before for the text before it; "" at the chat's start
	cut   bool   // the last entry here was too long and its start is left out
}

// textPage is the end of a transcript (its readable items, newest first)
// as text: as many whole entries as fit in limit characters, and of a
// newest entry longer than limit, its end. It stops taking items once it
// knows whether any older one is left out. agent is the chat's agent as
// people read it, which its messages are headed with.
func textPage(newest iter.Seq[model.Item], agent string, limit int) page {
	var p page
	var picked []string // newest first
	size, last := 0, ""
	for it := range newest {
		e := entry(it, agent)
		n := utf8.RuneCountInString(e) + 1 // the line between
		if size+n > limit && len(picked) > 0 {
			p.older = last
			break
		}
		if size+n > limit { // the newest alone is too long: its end, and the page is full
			e, p.cut = tail(e, limit), true
		}
		picked, size, last = append(picked, e), size+n, it.ID
	}
	slices.Reverse(picked)
	p.text = strings.Join(picked, "\n")
	return p
}

// entry is an item as text, masked as a tool call's command is
// (secrets.MaskText): a message under a heading that says whose it is and
// when it was sent; a tool call as one line, its title alone.
func entry(it model.Item, agent string) string {
	if it.Kind == model.ToolCall {
		// Masked whole, then cut: a secret the cut fell in would no
		// longer have its shape.
		title := secrets.MaskText(oneLine(cmpOr(it.Title, it.Tool, "a tool")))
		if utf8.RuneCountInString(title) > maxTitle {
			title = string([]rune(title)[:maxTitle]) + "…"
		}
		line := "- Tool call: " + title
		if it.Status == "failed" {
			line += " (failed)"
		}
		return line + "\n"
	}
	who := agent
	if it.Kind == model.UserMessage {
		who = "User"
	}
	head := "## " + who
	if !it.Sent.IsZero() {
		head += " (" + it.Sent.Local().Format(time.DateOnly+" 15:04") + ")" //nolint:gosmopolitan // the Mac's clock, as the app shows a message's time
	}
	return head + "\n" + secrets.MaskText(strings.TrimSpace(it.Text)) + "\n"
}

// tail is the end of an entry too long for limit: its heading, a line
// saying what was left out, and as much of its end as fits.
func tail(e string, limit int) string {
	head, body, _ := strings.Cut(e, "\n")
	runes := []rune(body)
	keep := max(0, limit-utf8.RuneCountInString(head)-80)
	if keep >= len(runes) {
		return e
	}
	return fmt.Sprintf("%s\n[The first %d characters of this message are left out.]\n…%s", head, len(runes)-keep, string(runes[len(runes)-keep:]))
}

// oneLine is s with its line breaks and tabs as spaces.
func oneLine(s string) string {
	return strings.Join(strings.Fields(s), " ")
}

// cmpOr is the first of ss that isn't empty after trimming.
func cmpOr(ss ...string) string {
	for _, s := range ss {
		if strings.TrimSpace(s) != "" {
			return s
		}
	}
	return ""
}
