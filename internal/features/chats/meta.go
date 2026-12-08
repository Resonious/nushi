package chats

import "github.com/afrase/nushi/internal/model"

// Meta is an ACP _meta object, as the harness interfaces pass it
// (model.Meta says why it is an open map). An alias, so a harness meets
// these interfaces without importing this package.
type Meta = model.Meta
