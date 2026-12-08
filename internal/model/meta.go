package model

// Meta is an ACP _meta object. acp-go's Meta fields are map[string]any,
// the library's own type, and _meta is open by the protocol: any agent
// may put any key in it, and objects in it decode as this same type. Each
// harness reads and writes its own keys through typed functions of its
// own (claude's readClaudeCode, ante's and pi's readMeta, codex's
// readTerminal), never by indexing at the call site; chats only passes a
// _meta on, or merges a harness's into a request's. An alias, so it is
// acp's type itself and goes into the library's fields as it is.
type Meta = map[string]any
