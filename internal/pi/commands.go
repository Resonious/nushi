package pi

// pi's RPC commands (docs/facts/pig.md) are JSON objects whose "type"
// names the command, with an "id" that its response carries. Each command
// the bridge sends is a type here, its fields in the order of their JSON
// names, as the bytes pi reads have them (TestCommandsOnTheWire);
// callWritten gives it its id, and the type its name.

// command is one of pi's RPC commands.
type command interface {
	// kind is pi's name for the command.
	kind() string
	// withID is the command as sent: under id, its type filled in.
	withID(id string) any
}

// bareCmd is a command that is its type alone.
type bareCmd string

const (
	getState                   bareCmd = "get_state"
	getAvailableModels         bareCmd = "get_available_models"
	getAvailableThinkingLevels bareCmd = "get_available_thinking_levels"
	getCommands                bareCmd = "get_commands"
	getSessionStats            bareCmd = "get_session_stats"
	getEntries                 bareCmd = "get_entries"
	abortCmd                   bareCmd = "abort"
	clearQueue                 bareCmd = "clear_queue"
	cloneCmd                   bareCmd = "clone"
)

type sentBare struct {
	ID   string `json:"id"`
	Type string `json:"type"`
}

// promptCmd runs a turn on the user's message.
type promptCmd struct {
	ID      string  `json:"id"`
	Images  []image `json:"images"`
	Message string  `json:"message"`
	Type    string  `json:"type"`
}

// steerCmd queues a message for the running turn.
type steerCmd struct {
	ID      string  `json:"id"`
	Images  []image `json:"images"`
	Message string  `json:"message"`
	Type    string  `json:"type"`
}

// setModelCmd moves the session to a provider's model.
type setModelCmd struct {
	ID       string `json:"id"`
	ModelID  string `json:"modelId"`
	Provider string `json:"provider"`
	Type     string `json:"type"`
}

// setThinkingLevelCmd changes the thinking level.
type setThinkingLevelCmd struct {
	ID    string `json:"id"`
	Level string `json:"level"`
	Type  string `json:"type"`
}

// compactCmd compacts the conversation, keeping what the instructions
// say, if any.
type compactCmd struct {
	CustomInstructions string `json:"customInstructions,omitempty"`
	ID                 string `json:"id"`
	Type               string `json:"type"`
}

// setSessionNameCmd names the session.
type setSessionNameCmd struct {
	ID   string `json:"id"`
	Name string `json:"name"`
	Type string `json:"type"`
}

// forkCmd copies the session up to the user's message EntryID, which it
// leaves out.
type forkCmd struct {
	EntryID string `json:"entryId"`
	ID      string `json:"id"`
	Type    string `json:"type"`
}

func (c bareCmd) kind() string                     { return string(c) }
func (promptCmd) kind() string                     { return "prompt" }
func (steerCmd) kind() string                      { return "steer" }
func (setModelCmd) kind() string                   { return "set_model" }
func (setThinkingLevelCmd) kind() string           { return "set_thinking_level" }
func (compactCmd) kind() string                    { return "compact" }
func (setSessionNameCmd) kind() string             { return "set_session_name" }
func (forkCmd) kind() string                       { return "fork" }
func (c bareCmd) withID(id string) any             { return sentBare{ID: id, Type: c.kind()} }
func (c promptCmd) withID(id string) any           { c.ID, c.Type = id, c.kind(); return c }
func (c steerCmd) withID(id string) any            { c.ID, c.Type = id, c.kind(); return c }
func (c setModelCmd) withID(id string) any         { c.ID, c.Type = id, c.kind(); return c }
func (c setThinkingLevelCmd) withID(id string) any { c.ID, c.Type = id, c.kind(); return c }
func (c compactCmd) withID(id string) any          { c.ID, c.Type = id, c.kind(); return c }
func (c setSessionNameCmd) withID(id string) any   { c.ID, c.Type = id, c.kind(); return c }
func (c forkCmd) withID(id string) any             { c.ID, c.Type = id, c.kind(); return c }

// An extension's dialog is answered one of three ways, each its own type:
// cancelled, a value (select, input, editor), or a confirmation. The id
// is the dialog's, from pi.

// uiResponse is the answer to an extension's dialog.
type uiResponse interface{ isUIResponse() }

const uiResponseType = "extension_ui_response"

type uiCancelled struct {
	Cancelled bool   `json:"cancelled"`
	ID        string `json:"id"`
	Type      string `json:"type"`
}

type uiValue struct {
	ID    string `json:"id"`
	Type  string `json:"type"`
	Value string `json:"value"`
}

type uiConfirmed struct {
	Confirmed bool   `json:"confirmed"`
	ID        string `json:"id"`
	Type      string `json:"type"`
}

func (uiCancelled) isUIResponse() {}
func (uiValue) isUIResponse()     {}
func (uiConfirmed) isUIResponse() {}
