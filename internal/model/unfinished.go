package model

// UnfinishedTask is one of a chat's background tasks that its agent's stop
// cut short, as the chat's record keeps it until the chat next reopens
// (ChatRecord.Unfinished): a subagent, a background command (a Claude
// Monitor's watch too) or a workflow ("subagent", "command" or
// "workflow"), what the agent called it (its title as shown, masked and
// cut, "" for a task no row showed), and whether it had ended, its result
// not yet answered, rather than still running.
type UnfinishedTask struct {
	Kind  string
	Title string `json:",omitempty"`
	Ended bool   `json:",omitempty"`
}

// MaxUnfinished is how many unfinished tasks a chat's record keeps: those
// past it are only counted (ChatRecord.UnfinishedMore).
const MaxUnfinished = 8
