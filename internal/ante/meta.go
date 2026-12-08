package ante

import (
	"github.com/afrase/nushi/internal/model"
)

// meta is an ACP _meta object (model.Meta says why it is an open map).
// The bridge's own keys sit under metaKey, written from one of the
// variants below (anteMeta) and read back as the variant the reader
// expects (readMeta), never indexed in place.
type meta = model.Meta

// metaKey is the bridge's key of a _meta.
const metaKey = "ante"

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
	return model.Keyed(metaKey, v)
}

// readMeta reads the bridge's key of a _meta as the variant T.
func readMeta[T toolMeta | usageMeta | forkMeta](m meta) T {
	return model.ReadKeyed[T](m, metaKey)
}
