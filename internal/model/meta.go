package model

import (
	"encoding/json"
	"maps"
	"time"
)

// Meta is an ACP _meta object. acp-go's Meta fields are map[string]any,
// the library's own type, and _meta is open by the protocol: any agent
// may put any key in it, and objects in it decode as this same type. A
// key is written and read through one typed pair of functions: Nushi's
// own keys here (ListedMeta and MessageCount, SentAtMeta and SentAt,
// ForkAfterMeta), a harness's own key through Keyed and ReadKeyed, an
// agent's keys through its harness's readers (claude's readClaudeCode,
// codex's readTerminal), two joined by Merged, never by indexing at the
// call site (tools/go-rules holds it). An alias, so
// it is acp's type itself and goes into the library's fields as it is.
type Meta = map[string]any

// SentMeta is the _meta key of a replayed message's first chunk that says
// when it was sent (RFC 3339), from a bridge of Nushi's that can tell
// (SentAtMeta, SentAt).
const SentMeta = "nushi.sent"

// messageCountKey is the _meta key of a listed session that says how many
// messages it has (ListedMeta, MessageCount).
const messageCountKey = "messageCount"

// ListedMeta is a listed session's _meta: how many messages it has.
func ListedMeta(messages int) Meta {
	return Meta{messageCountKey: messages}
}

// MessageCount is how many messages a listed session's _meta says it
// has; 0 when it says none, or not as a positive number.
func MessageCount(m Meta) int {
	switch n := m[messageCountKey].(type) {
	case float64: // off the wire
		if n > 0 {
			return int(n)
		}
	case int: // written in the same process
		return max(n, 0)
	}
	return 0
}

// SentAtMeta is a replayed message's _meta: when it was sent.
func SentAtMeta(at time.Time) Meta {
	return Meta{SentMeta: at.UTC().Format(time.RFC3339Nano)}
}

// SentAt is when a replayed message's _meta says it was sent; the zero
// time when it says nothing, or not as an RFC 3339 time.
func SentAt(m Meta) time.Time {
	s, _ := m[SentMeta].(string)
	at, _ := time.Parse(time.RFC3339Nano, s)
	return at
}

// forkAfter is session/fork's _meta that cuts the fork after the turn of
// an agent message: `_meta.jetbrains.air.fork`, version 1, the extension
// claude-acp-go and codex-acp-go both read (their harnesses' ForkAt).
type forkAfter struct {
	JetBrains struct {
		AIR struct {
			Fork struct {
				MessageID string `json:"messageId"`
				Version   int    `json:"version"`
			} `json:"fork"`
		} `json:"air"`
	} `json:"jetbrains"`
}

// ForkAfterMeta is the fork _meta of messageID, as the agent reads it
// (Decoded).
func ForkAfterMeta(messageID string) Meta {
	var v forkAfter
	v.JetBrains.AIR.Fork.MessageID, v.JetBrains.AIR.Fork.Version = messageID, 1
	return Decoded(v)
}

// Decoded is v as a _meta of nested maps, as JSON decodes it: what an
// agent across the pipe reads, so a reader in the same process (a test's
// fake agent) sees the same, and chats can merge two harness _meta
// objects key by key. v is a struct of Nushi's own: one that does not
// encode is a bug, and reads as an empty _meta.
func Decoded(v any) Meta {
	b, err := json.Marshal(v)
	if err != nil {
		return nil
	}
	var m Meta
	_ = json.Unmarshal(b, &m) // what Marshal wrote decodes
	return m
}

// Keyed is a _meta holding v under key: a harness's own key (ante's
// bridge's "ante", pi's "pi"), written from a struct of the variant.
func Keyed[T any](key string, v T) Meta {
	return Meta{key: v}
}

// ReadKeyed reads key of a _meta into the variant T the caller expects:
// a map as it comes off the wire, or a T when it was written in this
// process (Keyed). A key missing or not an object reads as T's zero, and
// a field of another type is left empty, the rest read.
func ReadKeyed[T any](m Meta, key string) T {
	var out T
	v, ok := m[key]
	if !ok {
		return out
	}
	if raw, err := json.Marshal(v); err == nil {
		_ = json.Unmarshal(raw, &out) // a field of another shape is left empty
	}
	return out
}

// Merged is a and b in a new map, objects in both (as Meta, which a
// harness's SessionMeta and UltracodeMeta nest, Decoded) merged key by
// key, b's values winning otherwise: chats' one way to join two _meta
// objects it passes on.
func Merged(a, b Meta) Meta {
	out := maps.Clone(a)
	if out == nil {
		out = Meta{}
	}
	for k, v := range b {
		am, aok := out[k].(Meta)
		bm, bok := v.(Meta)
		if aok && bok {
			out[k] = Merged(am, bm)
		} else {
			out[k] = v
		}
	}
	return out
}

// Has says m holds key, whatever its value: for a key whose presence is
// the word (an auth method's client-supplied mark).
func Has(m Meta, key string) bool {
	_, ok := m[key]
	return ok
}
