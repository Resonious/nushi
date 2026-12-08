package ante

import "encoding/json"

// meta is an ACP _meta object. acp-go's Meta fields, and so the Harness
// methods that read them, are map[string]any, the library's own type:
// _meta is open by the protocol, any agent may put any key in it. The
// bridge's own keys sit under "ante", written as the structs below
// (anteMeta) and read back as one (readMeta), never indexed in place.
type meta = map[string]any

// toolMeta is the bridge's _meta of an Agent call and of each step of
// one: the Agent call it is a step of ("" for none) and its tool.
type toolMeta struct {
	ParentToolUseID string `json:"parentToolUseId"`
	ToolName        string `json:"toolName"`
}

// usageMeta is the bridge's _meta of a usage_update: the model the
// session is on, by its id alone.
type usageMeta struct {
	Model string `json:"model"`
}

// forkMeta is the client's _meta of a ForkSession (Harness.ForkAt): the
// message whose turn the fork ends after.
type forkMeta struct {
	AfterMessage string `json:"afterMessage"`
}

// anteMeta is a _meta holding v under the bridge's key.
func anteMeta[T toolMeta | usageMeta | forkMeta](v T) meta {
	return meta{"ante": v}
}

// bridgeMeta is all the bridge's _meta can hold, as read back.
type bridgeMeta struct {
	AfterMessage    string `json:"afterMessage"`
	Model           string `json:"model"`
	ParentToolUseID string `json:"parentToolUseId"`
	ToolName        string `json:"toolName"`
}

// readMeta reads the bridge's key of a _meta: a map as it comes off the
// wire, or one of the structs above when it was written in this process.
func readMeta(m meta) bridgeMeta {
	var b bridgeMeta
	v, ok := m["ante"]
	if !ok {
		return b
	}
	if raw, err := json.Marshal(v); err == nil {
		_ = json.Unmarshal(raw, &b) // a key of another shape is left empty
	}
	return b
}

// listMeta is a listed session's _meta: how many messages it has
// (chats' found.go reads messageCount).
func listMeta(messages int) meta {
	return meta{"messageCount": messages}
}
