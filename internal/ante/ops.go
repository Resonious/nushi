package ante

import acp "github.com/afrase/acp-go/unstable"

// Ante's ops (crates/protocol-shape/src/msg.rs's Op) are an externally
// tagged enum: a unit op is its name ("Interrupt"), any other an object
// whose one key names it ({"UserInput": "hi"}). Each op the bridge sends
// is a type here, its one field that key. Field order and omitempty are
// part of the protocol: TestOpsOnTheWire holds the bytes.

// op is one of Ante's ops.
type op interface{ isOp() }

// opMsg is a line to the host: an op and its id, which the events it
// causes carry as their parent.
type opMsg struct {
	ID string `json:"id"`
	Op op     `json:"op"`
}

// unitOp is an op without a payload.
type unitOp string

const (
	opInterrupt     unitOp = "Interrupt"
	opShutdown      unitOp = "Shutdown"
	opContextReport unitOp = "ContextReport"
)

// userInput is the user's prompt, which starts a turn.
type userInput struct {
	UserInput string `json:"UserInput"`
}

// steer hands text to the running turn.
type steer struct {
	Steer string `json:"Steer"`
}

// startSession opens a new session in a folder.
type startSession struct {
	StartSession sessionIn `json:"StartSession"`
}

type sessionIn struct {
	Cwd string `json:"cwd"`
}

// resumeSession opens a saved session, replaying it first.
type resumeSession struct {
	ResumeSession savedSession `json:"ResumeSession"`
}

type savedSession struct {
	SessionID  acp.SessionID `json:"session_id"`
	Unattended bool          `json:"unattended"`
}

func resume(id acp.SessionID) resumeSession {
	return resumeSession{savedSession{SessionID: id}}
}

// forkSession copies the session, up to the input At when given.
type forkSession struct {
	ForkSession forkAt `json:"ForkSession"`
}

type forkAt struct {
	At string `json:"at,omitempty"`
}

// compact compacts the conversation, keeping what Instructions say.
type compact struct {
	Compact compactWith `json:"Compact"`
}

type compactWith struct {
	Instructions string `json:"instructions,omitempty"`
}

// slashCommand runs a skill with its arguments.
type slashCommand struct {
	SlashCommand skillCall `json:"SlashCommand"`
}

type skillCall struct {
	Args string `json:"args"`
	Name string `json:"name"`
}

// updateSession changes the session's model, provider or mode; what it
// leaves out stays.
type updateSession struct {
	UpdateSession sessionChange `json:"UpdateSession"`
}

type sessionChange struct {
	Model          *modelChoice `json:"model,omitempty"`
	PermissionMode string       `json:"permission_mode,omitempty"`
	Provider       string       `json:"provider,omitempty"`
}

// modelChoice is a model and its effort: none is the model's own, and an
// empty one is sent as the client asked.
type modelChoice struct {
	Effort *string `json:"effort,omitempty"`
	ID     string  `json:"id"`
}

// approvalResponse answers a TurnPause Approval, a decision per call.
type approvalResponse struct {
	ApprovalResponse approval `json:"ApprovalResponse"`
}

type approval struct {
	Responses []decision `json:"responses"`
	TurnID    string     `json:"turn_id"`
}

type decision struct {
	ToolUseID string `json:"tool_use_id"`
	Decision  string `json:"decision"`
}

// questionResponse answers a TurnPause Question.
type questionResponse struct {
	QuestionResponse questionReply `json:"QuestionResponse"`
}

type questionReply struct {
	Reply     reply  `json:"reply"`
	ToolUseID string `json:"tool_use_id"`
	TurnID    string `json:"turn_id"`
}

// reply is a question's reply: dismissed, or answered.
type reply interface{ isReply() }

// dismissed is the reply of questions left unanswered.
type dismissed string

const replyDismissed dismissed = "Dismissed"

// answered is the reply of answered questions, an answer per question.
type answered struct {
	Answered []answer `json:"Answered"`
}

// answer is a QuestionAnswer: the labels picked, and a note.
type answer struct {
	Note     string   `json:"note,omitempty"`
	Selected []string `json:"selected"`
}

func (unitOp) isOp()           {}
func (userInput) isOp()        {}
func (steer) isOp()            {}
func (startSession) isOp()     {}
func (resumeSession) isOp()    {}
func (forkSession) isOp()      {}
func (compact) isOp()          {}
func (slashCommand) isOp()     {}
func (updateSession) isOp()    {}
func (approvalResponse) isOp() {}
func (questionResponse) isOp() {}

func (dismissed) isReply() {}
func (answered) isReply()  {}
