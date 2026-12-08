package chats

// Meta is an ACP _meta object, as the harness interfaces pass it: acp-go's
// Meta fields are map[string]any, the library's own type, and _meta is
// open by the protocol (any agent may put any key in it). Each harness
// reads and writes its own keys through typed functions of its own; this
// feature only passes a _meta on, or merges a harness's into a request's
// (merged). An alias, so a harness meets these interfaces without
// importing this package.
type Meta = map[string]any
