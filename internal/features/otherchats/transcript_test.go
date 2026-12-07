package otherchats

import (
	"iter"
	"slices"
	"strings"
	"testing"
	"time"
	"unicode/utf8"

	"github.com/afrase/nushi/internal/model"
)

// sample is a short chat: a message each way, two tool calls (one with
// output and input, which never show), a subagent's step and a thought.
func sample() []model.Item {
	sent := time.Date(2026, 3, 4, 9, 30, 0, 0, time.UTC)
	return []model.Item{
		{ID: "item-1", Kind: model.UserMessage, Text: "Why does the parser drop the last line?", Sent: sent},
		{ID: "item-2", Kind: model.Thought, Text: "thinking about it"},
		{ID: "item-3", Kind: model.ToolCall, Title: "Read parser.go", Text: "package parser\nfunc Parse() {}", Input: `{"path":"parser.go"}`, Status: "completed"},
		{ID: "item-4", Kind: model.ToolCall, Title: "Run go test\n./parser", Status: "failed", RawOutput: "FAIL"},
		{ID: "item-5", Kind: model.ToolCall, Title: "Grep EOF", Parent: "item-9"},
		{ID: "item-6", Kind: model.AgentMessage, Text: "The loop stops before the final newline.\n", Sent: sent.Add(time.Minute)},
	}
}

// newest is items before the item of id before ("" for the end), newest
// first, as Chats.Transcript gives them; none when no item has that id.
func newest(items []model.Item, before string) iter.Seq[model.Item] {
	end := len(items)
	if before != "" {
		end = max(0, slices.IndexFunc(items, func(it model.Item) bool { return it.ID == before }))
	}
	return func(yield func(model.Item) bool) {
		for _, it := range slices.Backward(items[:end]) {
			if !yield(it) {
				return
			}
		}
	}
}

// readOf is the readable of items before before, newest first.
func readOf(items []model.Item, before string) iter.Seq[model.Item] {
	return func(yield func(model.Item) bool) {
		for it := range newest(items, before) {
			if readable(it) && !yield(it) {
				return
			}
		}
	}
}

// A transcript reads as its messages under headings and its tool calls as
// one line each, their titles alone: no output, input, thought or
// subagent step.
func TestTextPageReadsMessagesAndCalls(t *testing.T) {
	p := textPage(readOf(sample(), ""), "Ante", maxText)
	at := func(minute int) string {
		return time.Date(2026, 3, 4, 9, minute, 0, 0, time.UTC).Local().Format("2006-01-02 15:04") //nolint:gosmopolitan // as the text has it
	}
	want := "## User (" + at(30) + ")\nWhy does the parser drop the last line?\n\n" +
		"- Tool call: Read parser.go\n\n" +
		"- Tool call: Run go test ./parser (failed)\n\n" +
		"## Ante (" + at(31) + ")\nThe loop stops before the final newline.\n"
	if p.text != want || p.older != "" || p.cut {
		t.Errorf("got %+v\nwant text\n%s", p, want)
	}
	for _, never := range []string{"package parser", "FAIL", "thinking", "Grep", `"path"`} {
		if strings.Contains(p.text, never) {
			t.Errorf("the text has %q", never)
		}
	}
}

// Over the cap, the newest entries come and the page names its oldest
// entry as before, taking just one item more than it keeps; asked with
// it, the entries before that come, until the chat's start.
func TestTextPageCapAndBefore(t *testing.T) {
	var items []model.Item
	for i := range 30 {
		items = append(items, model.Item{ID: "item-" + string(rune('a'+i%26)) + string(rune('0'+i/26)), Kind: model.AgentMessage,
			Text: strings.Repeat("word ", 20)})
	}
	taken := 0
	p := textPage(func(yield func(model.Item) bool) {
		for it := range newest(items, "") {
			taken++
			if !yield(it) {
				return
			}
		}
	}, "Claude", 500)
	n := strings.Count(p.text, "## Claude")
	if utf8.RuneCountInString(p.text) > 500 || n == 0 || n == len(items) || p.older != items[len(items)-n].ID || taken != n+1 {
		t.Fatalf("%d entries of %d taken, older %q, %d characters", n, taken, p.older, utf8.RuneCountInString(p.text))
	}
	seen := n
	for p.older != "" {
		p = textPage(newest(items, p.older), "Claude", 500)
		seen += strings.Count(p.text, "## Claude")
	}
	if seen != len(items) {
		t.Errorf("paged through %d of %d entries", seen, len(items))
	}
}

// A newest message longer than the cap comes as its end, saying how much
// of its start was left out; the messages before it are older text.
func TestTextPageCutsALongMessage(t *testing.T) {
	long := strings.Repeat("a", 1000) + "THE END"
	p := textPage(newest([]model.Item{{ID: "item-1", Kind: model.UserMessage, Text: "short"}, {ID: "item-2", Kind: model.AgentMessage, Text: long}}, ""), "Codex", 300)
	if !p.cut || p.older != "item-2" || !strings.HasSuffix(p.text, "THE END\n") || !strings.Contains(p.text, "characters of this message are left out") ||
		utf8.RuneCountInString(p.text) > 300 {
		t.Errorf("got %+v", p)
	}
	if p := textPage(newest([]model.Item{{ID: "item-2", Kind: model.AgentMessage, Text: long}}, ""), "Codex", 300); !p.cut || p.older != "" {
		t.Errorf("alone: %+v", p)
	}
}

// What looks secret in a message or a call's title is masked as a tool
// call's command is, a title before it is cut: a token the cut falls in
// doesn't show its start.
func TestTextPageMasks(t *testing.T) {
	token := "ghp_" + "FAKEfakeFAKEfakeFAKEfakeFAKEfake1234"
	call := " && curl -H 'Authorization: token " + token + "' https://api.example.com"
	long := "Run echo " + strings.Repeat("x", maxTitle-15-len("Run echo  && curl -H 'Authorization: token ")) + call // the cut keeps 15 of the token
	p := textPage(newest([]model.Item{
		{ID: "item-1", Kind: model.UserMessage, Text: "use " + token},
		{ID: "item-2", Kind: model.ToolCall, Title: "Run API_TOKEN=FAKEsecret99 make deploy"},
		{ID: "item-3", Kind: model.ToolCall, Title: long},
	}, ""), "Claude", maxText)
	if strings.Contains(p.text, token[:8]) || strings.Contains(p.text, "FAKEsecret99") || !strings.Contains(p.text, "make deploy") ||
		!strings.Contains(p.text, "Authorization") {
		t.Errorf("masked:\n%s", p.text)
	}
}
