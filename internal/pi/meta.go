package pi

import "encoding/json"

// meta is an ACP _meta object. acp-go's Meta fields, and so the Harness
// methods that read them, are map[string]any, the library's own type:
// _meta is open by the protocol, any agent may put any key in it. The
// bridge's own keys sit under "pi", written as forkMeta (piMeta) and read
// back as one (readMeta), never indexed in place.
type meta = map[string]any

// forkMeta is the client's _meta of a ForkSession (Harness.ForkAt): the
// message whose turn the fork ends after.
type forkMeta struct {
	AfterMessage string `json:"afterMessage"`
}

// piMeta is a _meta holding v under the bridge's key.
func piMeta(v forkMeta) meta {
	return meta{"pi": v}
}

// readMeta reads the bridge's key of a _meta: a map as it comes off the
// wire, or a forkMeta when it was written in this process.
func readMeta(m meta) forkMeta {
	var f forkMeta
	v, ok := m["pi"]
	if !ok {
		return f
	}
	if raw, err := json.Marshal(v); err == nil {
		_ = json.Unmarshal(raw, &f) // a key of another shape is left empty
	}
	return f
}

// listMeta is a listed session's _meta: how many messages it has
// (chats' found.go reads messageCount).
func listMeta(messages int) meta {
	return meta{"messageCount": messages}
}
