package chats

import (
	"cmp"
	"slices"
	"strings"
	"unicode"
	"unicode/utf8"

	"github.com/afrase/nushi/internal/model"
)

// A worktree the chat's own agent makes with git in its shell is related
// too (ADR 0081's amendment of 2026-11-30): a command of the chat's agent
// (no Parent) that says the word worktree and names a worktree git lists,
// as a subagent's command names one, claims it, for that call. Its files
// and diffs don't count: what the chat's agent edits in a worktree it
// didn't make with such a command stays out, as before. It is the last
// claim: a subagent's, Claude's word and a workflow's come before it, and
// a record it holds goes to a subagent or a workflow that claims the
// worktree later, as an orchestrator makes worktrees and then starts its
// subagents in them. The word is the cheap test before anything else, so
// a chat whose agent ran no such command, with no subagent, still runs no
// git at a look.

// saysWorktree says a command has the word worktree in it, whole: not
// inside a longer word, as worktrees in .claude/worktrees/ is, so a
// command that only works in a worktree's folder doesn't claim it.
func saysWorktree(text string) bool {
	const word = "worktree"
	for at := 0; ; {
		i := strings.Index(text[at:], word)
		if i < 0 {
			return false
		}
		i += at
		before, _ := utf8.DecodeLastRuneInString(text[:i])
		after, _ := utf8.DecodeRuneInString(text[i+len(word):])
		if !wordRune(before) && !wordRune(after) {
			return true
		}
		at = i + 1
	}
}

// wordRune says r goes on a word: a letter or a digit. utf8.RuneError,
// what the ends of text decode as, doesn't.
func wordRune(r rune) bool {
	return r != utf8.RuneError && (unicode.IsLetter(r) || unicode.IsDigit(r))
}

// ownWorktreeCommand says it is a command of the chat's own agent that
// says worktree: a step of the related worktrees' (relatedSteps).
func ownWorktreeCommand(it *model.Item) bool {
	return it.Kind == model.ToolCall && it.Parent == "" && it.ToolKind == "execute" && saysWorktree(commandText(it))
}

// ownStep is the step of a command of the chat's own agent: its own call,
// and only its command.
func ownStep(it *model.Item) relatedStep {
	return relatedStep{id: it.ID, call: it.ID, shell: shellOf(it), own: true, running: callRuns(it), ended: endedAt(it)}
}

// shellOf is a command's input as a step's shell: JSON's \n, between a
// script's lines, made a space.
func shellOf(it *model.Item) string {
	return strings.ReplaceAll(commandText(it), `\n`, " ")
}

// commandText is a command's input as the rule reads it: LongInput, where Input
// was cut (raw.go's shellText), else Input.
func commandText(it *model.Item) string {
	return cmp.Or(it.LongInput, it.Input)
}

// counting is which of steps may own a record at a path, of the chat's
// own agent's (own) or of its subagents': every step for a path seen the
// first time (a zero madeAgain), else those after the point the path's
// last record went (madeAgain's whose), and never one that ended before
// the worktree's .git file was written (over).
func (m madeAgain) counting(steps []relatedStep, own bool) []relatedStep {
	i := -1
	if m.after != "" {
		i = slices.IndexFunc(steps, func(st relatedStep) bool { return st.id == m.after })
	}
	var out []relatedStep
	for j, st := range steps {
		if st.own == own && !m.over(st) && (m.after == "" || j > i || st.runningAt(m.at)) {
			out = append(out, st)
		}
	}
	return out
}

// ownWhose is the command of the chat's own agent that has the worktree
// at path, by the steps that may own it (counting), "" when none: weighed
// only once no subagent, word or workflow does. With no such command
// nothing is resolved.
func (m madeAgain) ownWhose(path, folder string, steps []relatedStep, of func(string) string) string {
	own := m.counting(steps, true)
	if len(own) == 0 {
		return ""
	}
	return whose(path, folder, own, nil, m.before, of)
}

// owner is the call, and its run ("" for a subagent's or the chat's own
// agent's), that has the worktree at path, of a kind under its cap (h);
// "" when none. The chat's own agent's commands count with the subagents
// and go last, after a workflow's claim even where the runs are full. A
// kind at its cap judges nothing more: a subagent's claim comes before a
// run's, so with the subagents full theirs are weighed only for a
// worktree a run claims, to leave it out; and with the runs full a run's
// claims are weighed only against the chat's own agent's.
func (j claimsJudge) owner(cut madeAgain, path string, h held) (call, run string) {
	if !h.roomForSubagents() {
		if call, run = cut.workflowWhose(path, j.claims, j.reals); call != "" && cut.whose(path, j.folder, j.steps, j.given, j.of) != "" {
			return "", ""
		}
		return call, run
	}
	if call = cut.whose(path, j.folder, j.steps, j.given, j.of); call != "" {
		return call, ""
	}
	if h.roomForRuns() {
		if call, run = cut.workflowWhose(path, j.claims, j.reals); call != "" {
			return call, run
		}
		return cut.ownWhose(path, j.folder, j.steps, j.of), ""
	}
	if call = cut.ownWhose(path, j.folder, j.steps, j.of); call == "" {
		return "", ""
	}
	if wf, _ := cut.workflowWhose(path, j.claims, j.reals); wf != "" {
		return "", "" // a run's claim comes first, though its kind is full
	}
	return call, ""
}

// handOver gives each present record a command of the chat's own agent
// holds (Own, kept though a rewind cut the command) to a subagent, or a
// workflow with room under its cap, that claims its worktree by the rules
// of a new record there (owner), judged from the path's record before it,
// as it was when the record was made. A record a subagent or a run holds
// is never handed to the chat's own agent.
func (j claimsJudge) handOver(next []model.RelatedWorktree) {
	if !slices.ContainsFunc(j.steps, func(st relatedStep) bool { return !st.own }) && len(j.given) == 0 && len(j.claims) == 0 {
		return
	}
	latest := map[string]int{}
	for i := range next {
		latest[next[i].Path] = i
	}
	for i := range next {
		k := &next[i]
		if latest[k.Path] != i || k.State != model.RelatedPresent || !k.Own {
			continue
		}
		var cut madeAgain // the path's first record: every claim counts
		for p := i - 1; p >= 0; p-- {
			if prev := next[p]; prev.Path == k.Path {
				cut = madeAgain{after: prev.RemovedAfter, at: prev.RemovedAt, before: callsAt(next[:i], k.Path), made: k.Made}
				break
			}
		}
		if call := cut.whose(k.Path, j.folder, j.steps, j.given, j.of); call != "" {
			k.CallID, k.Own = call, false
		} else if counted(next).roomForRuns() {
			if call, run := cut.workflowWhose(k.Path, j.claims, j.reals); call != "" {
				k.CallID, k.RunID, k.Own = call, run, false
			}
		}
	}
}

// ownCall says call, an owner's, is a command of the chat's own agent.
func (j claimsJudge) ownCall(call string) bool {
	return slices.ContainsFunc(j.steps, func(st relatedStep) bool { return st.own && st.call == call })
}
