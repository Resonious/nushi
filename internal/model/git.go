package model

import (
	"slices"
	"strings"
)

// Worktree is a git worktree of a repository, on a branch of its own.
type Worktree struct {
	Repo   string // the repository's folder (its main worktree)
	Path   string // the worktree's folder
	Branch string // its branch, made for it
	Base   string // the branch it started from (a commit, if HEAD was detached)
	// BaseCommit is the commit it started from; empty for worktrees made
	// before Nushi kept it.
	BaseCommit string `json:",omitempty"`
	// AutoName says Branch is the name Nushi made up for it (nushi/<two
	// words>), to be named after the chat once it has a title; off once it
	// is, or when the user renamed it or it couldn't be.
	AutoName bool `json:",omitempty"`
	// Told is the branch's name as the agent last had it: Branch when its
	// session started there (Claude's system prompt takes git's status
	// then) or the chat's last prompt went. A rename since is told with
	// the next prompt. Empty for worktrees made before Nushi kept it.
	Told string `json:",omitempty"`
	// Found says the worktree was there already (made outside Nushi, or
	// for another chat) when the chat moved or started in it: Nushi never
	// removes it or deletes its branch, and doesn't name it after the chat.
	Found bool `json:",omitempty"`
}

// AgentWorktree is a worktree the agent entered itself (Claude's
// EnterWorktree, docs/facts/claude.md). Nushi never acts on it by
// itself: the chat only offers to move there. Path is the absolute path
// the agent's tool result named; empty, the agent left one for its
// session's folder.
type AgentWorktree struct {
	Path string
}

// RelatedWorktree is a worktree of the chat's repository that one of its
// subagents, or of a workflow's, worked in. It stays after the worktree goes, as what was last
// seen of it. Path and Branch are as git lists them, which an agent can
// write: they are data.
type RelatedWorktree struct {
	Path, Branch string
	// BaseCommit is where it left the chat's branch, as first seen; ""
	// when they share no history.
	BaseCommit string `json:",omitempty"`
	// LastHead is its commit the last time Nushi looked: what is left to
	// diff once the worktree and its branch are gone, while git keeps the
	// commit.
	LastHead string `json:",omitempty"`
	// CallID is the tool call that has it: the Agent call that started the
	// subagent, the Workflow call whose run claimed it, its launch or a
	// resume of it, or the chat's own agent's command that made it (Own).
	CallID string
	// RunID is the run id of the workflow whose subagents work in it, when
	// CallID is a Workflow call; "" for a subagent's (ADR 0081).
	RunID string `json:",omitempty"`
	// Own says CallID is a command of the chat's own agent that made it:
	// the record goes to a subagent or a run that claims its worktree
	// later, though a rewind cut the command (ADR 0081). Not sent to the
	// app, which needs only that no subagent or run has it.
	Own   bool `json:",omitempty"`
	State RelatedState
	// Merged says git shows LastHead on the chat's branch or its base, and
	// it has commits of its own. git can't see a squash merge.
	Merged bool `json:",omitempty"`
	// PullMerged says GitHub has a merged pull request with Branch as its
	// head, opened in the chat's life: a squash merge, which git can't see.
	// PullAsked says GitHub answered, after the worktree went away (issue
	// 83), with its pull request merged or none open; its answer stays.
	// One still open is asked again at later looks.
	PullMerged bool `json:",omitempty"`
	PullAsked  bool `json:",omitempty"`
	// RemovedAfter is, once it is removed, the last of the chat's tool
	// calls that could have named its worktree before it went (the item's
	// ID): only calls after it can own a worktree made again at its path
	// (issue #118). "" for one removed before Nushi kept this, or before
	// any call.
	RemovedAfter string `json:",omitempty"`
	// RemovedAt is when the look that took RemovedAfter read the chat's
	// calls (Unix nanoseconds; 0 for one taken before Nushi kept this): a
	// call up to RemovedAfter that hadn't ended by then counts as after it.
	RemovedAt int64 `json:",omitempty"`
	// Made is when its worktree's .git file last changed, as a look first
	// saw it (Unix nanoseconds; 0 not yet seen): a look that finds another
	// time finds another worktree made at the path, though none saw it
	// go, which a branch switched in it doesn't change (a move back or a
	// repair does, and the rule for one made again keeps it the same).
	Made int64 `json:",omitempty"`
}

// RelatedState says whether a related worktree is still there.
type RelatedState string

// A related worktree is present while git lists it for the chat's
// repository, and removed otherwise.
const (
	RelatedPresent RelatedState = "present"
	RelatedRemoved RelatedState = "removed"
)

// WorktreeEntry is one of a repository's worktrees, as git lists them.
type WorktreeEntry struct {
	Path   string // its folder
	Branch string // its branch; "" when HEAD is detached
	Head   string // its HEAD commit
	Main   bool   // the repository's own folder (its main worktree)
	Locked bool   // git worktree lock: kept from pruning and removal
	// Current says the folder asked about is in it.
	Current bool
}

// Branch is one of a repository's local branches.
type Branch struct {
	Name string
	Time int64 // its last commit's time (Unix seconds)
	// Worktree is the folder of the worktree that has it checked out, if
	// one does.
	Worktree string
}

// BranchUse is who else has a worktree's branch, for renaming it.
type BranchUse struct {
	OnIt      bool // the worktree has it checked out
	Elsewhere bool // another worktree has it checked out
	Upstream  bool // it tracks a remote's branch
	Pushed    bool // a remote has a branch of its name
	// Branches are the repository's local branches, Remotes its remotes'
	// (as "origin/main": a remote's name may hold "/" too), as read with
	// the rest, for a new name to stay clear of.
	Branches, Remotes []string
}

// RemoteHas says a remote has a branch named name, as last fetched or
// pushed.
func (u BranchUse) RemoteHas(name string) bool {
	return slices.ContainsFunc(u.Remotes, func(r string) bool { return strings.HasSuffix(r, "/"+name) })
}

// Taken says a branch can't be renamed to name: a local branch has it, or
// a remote's.
func (u BranchUse) Taken(name string) bool {
	return slices.Contains(u.Branches, name) || u.RemoteHas(name)
}

// WorktreeState is what removing a worktree and deleting its branch would
// lose.
type WorktreeState struct {
	Gone       bool // its folder was removed outside Nushi
	Changed    int  // files with uncommitted changes, untracked ones included
	Ignored    int  // files and folders git ignores, which removing it deletes too
	Commits    int  // commits on its branch that its base doesn't have
	BranchGone bool // its branch was deleted outside Nushi
	// Changes are the first of the uncommitted changes Changed counts, as
	// git status says each ("M a.go", "?? b.txt"), for the clean-up
	// dialog: a few, not thousands of untracked files.
	Changes []string
}

// FileChange is one file's uncommitted change: its text at HEAD and now.
// Status is "added", "modified", "deleted", "renamed" (from OldPath) or
// "untracked". Skipped says why the texts are left out ("binary", "too
// large"), if they are. Added and Removed count its lines.
type FileChange struct {
	Path, OldPath, Status, Old, New, Skipped string
	Added, Removed                           int
	// Staged is how much of an uncommitted change is in the index: "", or
	// StagedPart or StagedAll.
	Staged string
	// Hunks is set on an uncommitted change whose blocks stage one at a
	// time: it names the texts and index entry shown, which staging a
	// block checks (git.StageHunks).
	Hunks string
}

// FileChange.Staged's values.
const (
	StagedPart = "part" // staged, and changed again or staged in part since
	StagedAll  = "all"
)

// FolderStatus sums up a git folder's uncommitted changes. Branch is the
// branch checked out, or the commit when none is.
type FolderStatus struct {
	Branch                string
	Files, Added, Removed int
}
