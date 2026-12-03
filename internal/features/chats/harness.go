package chats

import (
	"context"
	"encoding/json"
	"time"

	acp "github.com/afrase/acp-go/unstable"

	"github.com/afrase/nushi/internal/model"
)

// Harness is an agent Nushi runs, as this feature needs it: what it is
// (model.HarnessInfo, plain data), and, through the small interfaces below,
// what it does beyond ACP. A harness has what it implements and no more: one
// with none of them is a plain ACP agent. Each agent's package has its
// concrete type (claude.Harness…), which meets these by shape: an agent
// package doesn't import this one. newKind asks a harness what it can do,
// once; knownagents writes down which harness has what (ADR 0077).
type Harness interface {
	Info() model.HarnessInfo
}

// Forker forks a session at a message: given the agent's initialize answer,
// ForkAt returns session/fork's _meta to fork a session at one of the agent's
// messages (its ACP messageId), the message included; nil when the agent
// can't.
type Forker interface {
	ForkAt(init *acp.InitializeResponse) func(messageID string) map[string]any
}

// ToolReader reads more of a tool call than ACP says: ToolCall adds what its
// _meta and raw input tell of it (its subagent, tool, the subagent it starts,
// whether it is a subagent's report, its command's output); ownText says it
// set the call's text, so the call's content isn't its output.
type ToolReader interface {
	ToolCall(it *model.Item, meta map[string]any, input json.RawMessage) (ownText bool)
}

// DefaultReader says a config value is the agent's "use the default" choice.
type DefaultReader interface {
	Default(model.ConfigOption, model.ConfigValue) bool
}

// Transcript is what in the agent's updates and replays isn't what it seems.
type Transcript interface {
	// OwnTurnEnded says a usage update ends the agent's own turn: one that
	// sends usage after each model call in a turn ends it with only one of
	// them (Claude: the result's, the one with the cost). An agent without
	// a Transcript ends it with any.
	OwnTurnEnded(*acp.UsageUpdate) bool
	// Notice reads a message chunk that is a notice of the agent's own,
	// not its model's words (Claude Code's, which it sends as agent text):
	// it shows as a notice line, not in a message.
	Notice(meta map[string]any, text string) (model.AgentNotice, bool)
	// Interrupted says a replayed user message's text is the agent's mark
	// of a turn the user stopped, not the user's words: it's left out, as
	// the chat's own notice says the turn stopped.
	Interrupted(text string) bool
	// Compacted says an item is part of a compaction of the conversation:
	// its call, or the summary the agent's replay starts with after one,
	// when it replays only what follows (see merge).
	Compacted(model.Item) bool
	// ForkTitle says whether title is the agent's own for a fork of a
	// session titled of: a moved or rewound chat keeps its title.
	ForkTitle(title, of string) bool
}

// UsageReader reads what an agent's usage reports say beyond ACP's
// (usage.go, ADR 0136): another agent's limits plug in here.
type UsageReader interface {
	// UsageModel is the model a usage report's _meta names; "" when it
	// names none.
	UsageModel(meta map[string]any) string
	// Limits are the account limits a usage report's _meta carries, as the
	// agent reported them (Agent and Seen left to the chat); none when it
	// carries none.
	Limits(meta map[string]any) []model.Limit
}

// Subagents tells of the agent's subagents.
type Subagents interface {
	// Parent reads the subagent tool call an update comes from, from its
	// _meta.
	Parent(meta map[string]any) string
}

// SubagentOutput reads what a subagent call's output tells of its
// subagent (Claude's), beyond Subagents.
type SubagentOutput interface {
	// Background says a subagent call's output tells it started the
	// subagent in the background: it runs on past the call, until its
	// report.
	Background(output string) bool
	// ReportElsewhere says a subagent call's output only points at its
	// report, which then isn't its result.
	ReportElsewhere(output string) bool
	// SubagentID reads the agent's id for a subagent from its call's output
	// (Claude's ToolCall sets it while the call runs; a replayed call has
	// only its output).
	SubagentID(output string) string
}

// SubagentMessages passes the user's messages on to the agent's subagents.
// An agent meets it only with a real way to reach a subagent (Claude's
// SendMessage); without it a subagent has no message box.
type SubagentMessages interface {
	// ToSubagent wraps a message to a subagent, and the paths of the files
	// it names, into a prompt that asks the agent to pass it on unchanged.
	ToSubagent(agent, agentID, text string, files []string) string
	// ReadToSubagent reads such a prompt back: the subagent's type and id,
	// and the message.
	ReadToSubagent(prompt string) (agent, agentID, text string, ok bool)
	// PassesToSubagent says a tool call is the agent passing a message on,
	// to the subagent with that id.
	PassesToSubagent(call model.Item) (agentID string)
}

// ChildSessions reads an agent's own word, outside ACP, on the sessions
// its subagents work in (opencode's child updates: docs/facts/opencode.md)
// as ACP's subagents RFD would say it, so it takes that path
// (children.go). Unlike the RFD's, such a session can't be stopped by
// cancelling it: a subagent's Session stays empty unless
// HarnessInfo.SubagentSessions.
type ChildSessions interface {
	// ChildUpdate reads one of the agent's notifications outside ACP: an
	// update of a child session's, or, as the RFD's subagent_update on
	// the session it works for, the child's title and state; ok is false
	// for any other notification.
	ChildUpdate(method string, params json.RawMessage) (n *acp.SessionNotification, ok bool)
	// ChildSession reads, from a tool call's raw output (rawOutput), the
	// session of the subagent the call started; "" when it names none.
	ChildSession(output json.RawMessage) string
}

// BackgroundTasks follows and stops what the agent leaves running: its
// commands, and through it its subagents.
type BackgroundTasks interface {
	// BackgroundCommand says a tool call left its command running in the
	// background: the task's id and the file its output goes to.
	BackgroundCommand(it model.Item) (id, file string, ok bool)
	// ReadBackgroundCommand reads that file: the output so far, how the
	// command ended ("" while it runs) and so its state ("done", "failed",
	// "stopped"; "" while it runs), as the file says; only a sign until
	// its shell is gone, and only where the agent hasn't said
	// (followCommand).
	ReadBackgroundCommand(id, file string) (output, end, state string, err error)
	// StatBackgroundCommand is that file's size and when it last changed,
	// without opening it, by the same rules: a file whose both are as
	// at its last read isn't read again (followCommand).
	StatBackgroundCommand(id, file string) (size int64, modified time.Time, err error)
	// Task reads the agent's own word on one of its tasks, from an update
	// of the call that started it (its _meta): the task's id, whether it
	// is a background command's or a workflow's (or one Nushi doesn't
	// read), its state and how it ended. ok is false for an update that
	// says nothing of a task. Once heard, it is the source of truth for
	// whether the command or the run goes on (ADR 0130, ADR 0127), and an
	// update that carries only it is no step of the agent's work.
	Task(meta map[string]any) (t model.TaskUpdate, ok bool)
	// RunsBackgroundCommand says a process the agent runs (its command
	// line) is the shell running the command of call, a tool call that left
	// it running in the background: the follower then knows the command
	// still runs where the agent hasn't said (commandShellRuns).
	RunsBackgroundCommand(call model.Item, args []string) bool
	// StopTask is a prompt asking the agent to stop one of its background
	// tasks (a subagent, or a command or workflow it left running), by the
	// agent's id for it, when it can't be stopped with no turn
	// (TaskStopper).
	StopTask(taskID string) string
	// ReadStopTask reads such a prompt back (label is what it names the
	// task, "" when only its id).
	ReadStopTask(prompt string) (label, taskID string, ok bool)
	// TaskTitle is what the agent calls the background task call started,
	// in a few words on one line (its description, else the call's
	// title), for what names it: the update restart's wait, the notice of
	// the tasks a stop of the agent ended.
	TaskTitle(call model.Item) string
	// Stopped says a tool call stopped one of the agent's tasks, or found
	// it already ended: the task's id; unknown when the agent knows no task
	// of that id, which ends only a command Nushi shows running (a subagent
	// could be named wrongly).
	Stopped(call model.Item) (taskID string, unknown bool)
}

// WorkReader tells where the agent works once one of its tool calls
// completes: in a worktree it entered, or back in its session's folder
// (Claude's EnterWorktree and ExitWorktree, docs/facts/claude.md). The
// chat keeps one folder: the call that entered a worktree only offers
// to move the chat there (ADR 0150).
type WorkReader interface {
	// WorksIn reads it from an update of a tool call (its _meta): the
	// worktree, or a zero one for the session's folder; ok is false for an
	// update that says nothing of it, and for a call that failed.
	WorksIn(meta map[string]any) (to model.AgentWorktree, ok bool)
}

// ReadOnly is an agent with a mode that can't change anything. Its name is
// the value of its mode option.
type ReadOnly interface {
	ReadOnlyMode() string
}

// TerminalCommands are slash commands only the agent's terminal runs (its
// headless CLI refuses them) that set one of the chat's options, which Nushi
// runs in its place: Claude's /plan (docs/facts/claude.md, ADR 0088).
type TerminalCommands interface {
	// TerminalCommands are those commands, offered with the agent's own.
	TerminalCommands() []model.Command
	// TerminalCommand reads a prompt's text as one of them.
	TerminalCommand(text string) (model.OptionCommand, bool)
}

// CommandHider says which of the slash commands the agent lists it can't
// run for Nushi: HidesCommand says the one named name, as the agent lists
// it, isn't to be offered. opencode lists its terminal's commands, but over
// ACP it answers a prompt of any but /compact at once and runs the turn
// unseen: nothing of it shows, a permission it asks never arrives, and the
// next prompt can hang (docs/facts/opencode.md).
type CommandHider interface {
	HidesCommand(name string) bool
}

// ContextAsker can be asked what fills the context: Context asks, with
// call (an extension of the agent's: Agent.Call), leaving nothing behind:
// no fork, no command. An agent without it isn't asked (ADR 0017).
type ContextAsker interface {
	Context(ctx context.Context, call func(ctx context.Context, method string, params, result any) error, sessionID string) (model.ContextUsage, error)
}

// TaskStopper can stop one of the agent's tasks that has no session of
// its own (a background command, a workflow's run) with no turn: EndTask
// stops task taskID of session sessionID with call (an extension of the
// agent's: Agent.Call). Its answer isn't the task's end: the task's own
// update is (BackgroundTasks.Task). An agent without it is asked to stop
// the task in a prompt (BackgroundTasks.StopTask; ADR 0065).
type TaskStopper interface {
	EndTask(ctx context.Context, call func(ctx context.Context, method string, params, result any) error, sessionID, taskID string) error
}

// TitleMaker makes a short title for a piece of a session's text (a pinned
// message, ADR 0085) with its model, through call (an extension of the
// agent's: Agent.Call), leaving the session as it was: its own title, its
// transcript and any running turn. "" when the agent made none.
type TitleMaker interface {
	MessageTitle(ctx context.Context, call func(ctx context.Context, method string, params, result any) error, sessionID, text string) (string, error)
}

// GoneReader says a session/load error means the agent no longer has the
// session (it deleted it).
type GoneReader interface {
	Gone(error) bool
}

// The agent's own files and processes on this Mac: the interfaces below are
// met only by an agent package's Local type, never by the Harness tests run,
// so a test can't read the user's sessions.

// OpenFinder says which of sessions ids a process of the agent's holds open
// now, one this daemon didn't start (a terminal's): by session id, where ("a
// terminal", "another app").
type OpenFinder interface {
	OpenElsewhere(ids []string) map[string]string
}

// ForkFinder says which of sessions ids are forks of another session, so
// Find leaves them out (only top-level sessions are listed; subagents' the
// agents leave out themselves).
type ForkFinder interface {
	Forked(ids []string) map[string]bool
}

// SessionSearcher finds which of the agent's sessions say some text in
// what the user and the agent said, reading the agent's own files (ADR
// 0035): the newest first, s.Max at most (more: some files weren't read),
// passing over what Find leaves out besides chats (forks, subagents').
// When ctx ends it returns what it found so far, with ctx's error.
type SessionSearcher interface {
	SearchSessions(ctx context.Context, s model.SessionSearch) (hits []model.SessionHit, more bool, err error)
}

// WorktreeFinder says which worktree the agent's own files say each
// subagent of session sid of folder has, by the tool call that started it.
// Those files are the agent's to write: a path here only says whose a
// worktree is, once git lists it (related.go).
type WorktreeFinder interface {
	SubagentWorktrees(sid, folder string) map[string]string
}

// HistoryChecker says, from the agent's own files alone, that it no longer
// has session sid of folder, for certain: false whenever that can't be told
// (its files for the folder missing or unreadable). Without one a chat's
// sessions are found gone only by reopening them (GoneReader).
type HistoryChecker interface {
	HistoryGone(sid, folder string) bool
}

// WorkflowReader follows the runs the agent's tool calls launch, which go
// on past the call (Claude's Workflow, ADR 0127), from the agent's own
// files: LaunchedWorkflow says whether a completed call launched a run, and
// reads it from the call when nothing else told of it (a replay); nil for
// any other call; ReadWorkflow reads the run w names, of session sid of
// folder (fs.ErrNotExist: none of its files is there yet); WorkflowAgents
// lists its agents, and WorkflowAgentItems reads one's steps, the last
// limit of them, and how many came before.
type WorkflowReader interface {
	LaunchedWorkflow(call model.Item) *model.Workflow
	ReadWorkflow(sid, folder string, w model.Workflow) (model.Workflow, error)
	WorkflowAgents(sid, folder string, w model.Workflow) ([]model.WorkflowAgent, error)
	WorkflowAgentItems(sid, folder string, w model.Workflow, agentID string, limit int) ([]model.Item, int, error)
}

// MessageDater says when the agent's own files say session sid's messages of
// folder were sent, by item id: a replay doesn't tell, so a message Nushi
// never saw gets its time from here. It is Ante's alone (ante.Local reads
// the session's events.jsonl a second time on each reopen), until a real
// Ante is checked to send a time on its host's replay lines: its bridge
// would then pass that time on in the replay (SentReader), and this goes
// (ADR 0076).
type MessageDater interface {
	MessageTimes(sid, folder string) map[string]time.Time
}

// SentReader says when a replayed message was sent, as the agent tells it
// in the _meta of one of the message's chunks (the first): a zero time
// when that chunk doesn't say, or says what is no time. A replay's times
// are gathered by message id, whatever the chunk's kind (a message that
// begins with thinking tells it on its thought), for restoreLocked
// (ADR 0076).
type SentReader interface {
	Sent(meta map[string]any) time.Time
}
