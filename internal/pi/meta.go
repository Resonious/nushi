package pi

import (
	"github.com/afrase/nushi/internal/model"
)

// meta is an ACP _meta object (model.Meta says why it is an open map).
// The bridge's own key is metaKey, written from forkMeta (piMeta) and
// read back as one (readMeta), never indexed in place.
type meta = model.Meta

// metaKey is the bridge's key of a _meta.
const metaKey = "pi"

// forkMeta is the client's _meta of a ForkSession (Harness.ForkAt): the
// message whose turn the fork ends after.
type forkMeta struct {
	AfterMessage string `json:"afterMessage"`
}

// piMeta is a _meta holding v under the bridge's key.
func piMeta(v forkMeta) meta {
	return model.Keyed(metaKey, v)
}

// readMeta reads the bridge's key of a _meta as a forkMeta.
func readMeta(m meta) forkMeta {
	return model.ReadKeyed[forkMeta](m, metaKey)
}
