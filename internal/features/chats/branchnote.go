package chats

import (
	"cmp"
	"context"
	"log/slog"
	"regexp"
	"strings"
	"time"

	acp "github.com/afrase/acp-go/unstable"

	"github.com/afrase/nushi/internal/model"
)

// The agent hears of its worktree's branch renamed (ADR 0016's amendment):
// a rename between turns, Nushi's after the chat's title or the user's
// Rename branch…, goes with the next prompt as a short text block of its
// own before the user's, once; several renames as one, from the name the
// agent last had to the latest; none when it's back to that name. A
// rename before the first prompt is told too: Claude's system prompt
// took git's status, the branch's old name with it, when its session
// started (docs/facts/claude.md). What's pending is the worktree's Told
// against its Branch, kept with the chat.

// toldSuffix ends a "Branch renamed to …" line once the agent was told,
// after a comma (no dot between a line's parts, issue 119); no-break
// spaces keep it whole where the line wraps. oldToldSuffix is what a line
// stored before then ends with, still read as told.
const (
	toldSuffix    = ",\u00a0told\u00a0the\u00a0agent"
	oldToldSuffix = " ·\u00a0told\u00a0the\u00a0agent"
)

// saysTold says whether a line already says the agent was told.
func saysTold(text string) bool {
	return strings.HasSuffix(text, toldSuffix) || strings.HasSuffix(text, oldToldSuffix)
}

// note is one of Nushi's notes to the agent: a bare tag,
// <nushi-NAME k="v" .../>, with no words of Nushi's (the rule,
// ADR 0084's amendment of 2026-11-22). attrs are keys and values in turn;
// in each value & " < > are entities, so no name or path can end the tag
// early or forge another, and the rest, an apostrophe too, is as written,
// so the agent can use it as it reads it.
func note(name string, attrs ...string) string {
	var b strings.Builder
	b.WriteString("<nushi-" + name)
	for i := 0; i+1 < len(attrs); i += 2 {
		b.WriteString(" " + attrs[i] + `="` + noteEscapes.Replace(attrs[i+1]) + `"`)
	}
	b.WriteString("/>")
	return b.String()
}

// noteEscapes writes what could end or forge a note's tag as entities.
var noteEscapes = strings.NewReplacer(`&`, "&amp;", `"`, "&quot;", `<`, "&lt;", `>`, "&gt;")

// branchNote tells the agent its worktree's branch was renamed; the
// branch names are checked by git first.
func branchNote(from, to string) string {
	return note("branch-renamed", "from", from, "to", to)
}

// switchNote tells the agent its folder's branch was switched
// (SwitchBranch); the names are checked by git first.
func switchNote(from, to string) string {
	return note("branch-switched", "from", from, "to", to)
}

// moveNote tells the agent its chat moved to folder (place checked it),
// on branch if it's on one (checked by git first).
func moveNote(folder, branch string) string {
	if branch == "" {
		return note("moved", "folder", folder)
	}
	return note("moved", "folder", folder, "branch", branch)
}

// noteTag matches a note at the start of a user's message as the agent
// replays it (its own text block, or run into the user's text): today's,
// and <nushi-command-stopped id="…"/>, which told Claude until 2026-11-25
// that the user had stopped its background command (ADR 0065).
var noteTag = regexp.MustCompile(`^<nushi-[a-z-]+(?: [a-z]+="[^"]*")*/>\s*`)

// oldNoteTexts match the sentences Nushi sent as notes until 2026-11-23,
// before they became tags. Kept for good: a session holding one stays
// resumable, and its replay still leaves them out.
var oldNoteTexts = []*regexp.Regexp{
	regexp.MustCompile(`^\[Nushi\] The user stopped your background command [0-9A-Za-z_-]+; its exit code was that stop, not a failure\.\s*`),
	regexp.MustCompile(`^\[Nushi\] This worktree's branch was renamed from \S+ to \S+\. Use the new name\.\s*`),
	regexp.MustCompile(`^\[Nushi\] This folder's branch changed from \S+ to \S+\. Work on \S+ from now on\.\s*`),
	regexp.MustCompile("^\\[Nushi\\] This chat moved to `[^`\n]*`(?:, on branch \\S+)?\\. Work there from now on\\.\\s*"),
	regexp.MustCompile("^\\[Nushi\\] The user edited `[^`\n]*`(?:, `[^`\n]*`)* in Nushi since your last turn; re-read (?:it|them) before changing (?:it|them)\\.\\s*"),
}

// noteTexts are what unnoted takes off a message's start.
var noteTexts = append([]*regexp.Regexp{noteTag}, oldNoteTexts...)

// unnoted is a replayed user message's text without the notes that went
// before it, and whether it had one.
func unnoted(text string) (string, bool) {
	noted := false
	for again := true; again; {
		again = false
		for _, re := range noteTexts {
			if loc := re.FindStringIndex(text); loc != nil {
				text, noted, again = text[loc[1]:], true, true
			}
		}
	}
	return text, noted
}

// unnotedText is text without the notes that went before it, as unnoted
// has it: what a session's title or a search reads of a user's text that
// an agent keeps with Nushi's notes in it.
func unnotedText(text string) string {
	text, _ = unnoted(text)
	return text
}

// told is what a prompt tells the agent of its branch: the name it then
// has, and the notices of the renames its note told of.
type told struct {
	branch        string
	noted         bool     // a note went with it
	notices       []string // the renames' lines it told of
	placed        bool     // a move or switch was pending, cleared as it goes (switch.go)
	placedNotices []string // the lines of the move or switches told of
}

// notes is what the notes for a prompt about to start need, taken with
// the chat locked (notesLocked); git checks their names after, without
// the lock (blocks), so a slow git doesn't hold up the agent's updates.
// The turn has started by then: no switch, move or rename comes between.
type notes struct {
	sess     model.ChatRecord
	git      Worktrees // nil: none
	log      *slog.Logger
	renamed  []string // the renames' lines not told yet, when the branch was renamed
	switched []string // the moves' and switches' lines not told yet, when there's one
	edited   []string // the files the user saved in the preview since the last prompt
}

// notesLocked takes what the notes for the prompt starting now need; nil
// for a side chat, which gets none.
func (c *chat) notesLocked() *notes {
	if c.parent != nil {
		return nil
	}
	sess := c.record
	n := &notes{sess: sess, git: c.worktrees, log: c.logLocked(), edited: c.edited}
	c.edited = nil
	if wt := sess.Worktree; wt != nil && wt.Told != "" && wt.Told != wt.Branch {
		n.renamed = c.untoldLocked(model.NoticeBranchRenamed)
	}
	if sess.Moved || sess.BranchFrom != "" {
		n.switched = c.untoldLocked(model.NoticeBranchSwitched)
	}
	return n
}

// blocks returns the notes for the prompt (where the chat works, then its
// worktree's branch renamed), and what to record once the prompt went.
func (n *notes) blocks() ([]acp.ContentBlock, *told) {
	if n == nil {
		return nil, nil
	}
	var blocks []acp.ContentBlock
	for _, p := range n.edited {
		blocks = append(blocks, acp.ContentBlock{Type: "text", Text: &acp.TextContent{Text: editNote(p)}})
	}
	place, placedNotices, placed := n.place()
	if place != nil {
		blocks = append(blocks, *place)
	}
	note, t := n.branch()
	if note != nil {
		blocks = append(blocks, *note)
	}
	if placed {
		t = cmp.Or(t, &told{})
		t.placed, t.placedNotices = true, placedNotices
	}
	return blocks, t
}

// branch returns the note for the prompt, if the worktree's branch was
// renamed since the agent's last prompt (nil otherwise), and what to
// record once the prompt went.
//
//nolint:contextcheck // a turn starts on its own, after the request that queued its message
func (n *notes) branch() (*acp.ContentBlock, *told) {
	wt := n.sess.Worktree
	if wt == nil {
		return nil, nil
	}
	t := &told{branch: wt.Branch}
	if wt.Told == "" || wt.Told == wt.Branch || n.git == nil { // "": a worktree from before Told
		return nil, t
	}
	ctx, cancel := context.WithTimeout(context.Background(), 10*time.Second)
	defer cancel()
	for _, name := range []string{wt.Told, wt.Branch} {
		if err := n.git.CheckBranch(ctx, wt.Repo, name); err != nil {
			n.log.Warn("the agent isn't told of its branch renamed", "err", err)
			return nil, t // dropped: the next prompt doesn't try again
		}
	}
	t.notices, t.noted = n.renamed, true
	return &acp.ContentBlock{Type: "text", Text: &acp.TextContent{Text: branchNote(wt.Told, wt.Branch)}}, t
}

// untoldLocked returns the lines of status ("branch_renamed",
// "branch_switched") not told to the agent yet, since the prompt before
// the one starting now (the user's message for it is in the transcript
// already).
func (c *chat) untoldLocked(status string) []string {
	var ids []string
	users := 0
	for i := len(c.items) - 1; i >= 0 && users < 2; i-- {
		switch it := &c.items[i]; {
		case it.Kind == model.UserMessage && it.Parent == "":
			users++
		case it.Kind == model.Notice && it.Status == status && !saysTold(it.Text):
			ids = append(ids, it.ID)
		}
	}
	return ids
}

// markToldLocked marks the lines ids as told to the agent.
func (c *chat) markToldLocked(ids []string) {
	for _, id := range ids {
		if it := c.itemLocked(id); it != nil {
			it.Text += toldSuffix
			c.publishLocked(*it)
		}
	}
}

// toldLocked records that a prompt went to the agent with t: the branch
// as the agent now has it, and its note's renames marked as told.
func (c *chat) toldLocked(t *told) {
	if t.placed {
		c.placedLocked(t.placedNotices)
	}
	if wt := c.record.Worktree; wt == nil || wt.Branch != t.branch {
		return // moved meanwhile
	}
	c.saveLocked(func(s *model.ChatRecord) {
		wt := *s.Worktree // a copy: the session's is shared with the stored one
		wt.Told = t.branch
		s.Worktree = &wt
	})
	if t.noted {
		c.logLocked().Info("the agent was told of its branch renamed", "lines", len(t.notices)) // not the names: they're the chat's title
	}
	c.markToldLocked(t.notices)
	c.copyLocked(false)
}

// toldBefore is, for a chat stored before Nushi kept Told, the branch as
// its agent has it: the worktree's (a rename until then was never told).
func toldBefore(sess *model.ChatRecord) {
	if wt := sess.Worktree; wt != nil && wt.Told == "" {
		w := *wt
		w.Told = w.Branch
		sess.Worktree = &w
	}
}

// unnotedLocked takes the note of a branch renamed out of a user's
// message the agent replays: it went before the message, not in it.
func (c *chat) unnotedLocked(it *model.Item) bool {
	if it.Kind != model.UserMessage {
		return false
	}
	text, ok := unnoted(it.Text)
	it.Text = text
	return ok
}
