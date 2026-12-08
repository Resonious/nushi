// Package adf converts the Atlassian Document Format (ADF), the JSON tree
// Jira Cloud keeps rich text in, to Markdown and back. It covers what
// Jira's editor makes (headings, lists, code, quotes, panels, tables, task
// and decision lists, expands, mentions, emoji, status, dates, cards,
// media); a node it doesn't know becomes its text, or its type in
// brackets, never nothing.
//
// The tree walk to Markdown follows ankitpokhrel/jira-cli's pkg/adf (MIT),
// and Markdown to ADF ajbeck/goldmark-adf (MIT): their shapes, rewritten.
package adf

import (
	"encoding/json"
	"strconv"
)

// Node is an ADF node: a doc, a block, an inline node or a text.
type Node struct {
	Type    string `json:"type"`
	Version int    `json:"version,omitempty"` // the doc's, 1
	Attrs   Attrs  `json:"attrs,omitzero"`
	Content []Node `json:"content,omitempty"`
	Text    string `json:"text,omitempty"`
	Marks   []Mark `json:"marks,omitempty"`
}

// Mark is a text's formatting: strong, em, code, strike, link, underline and more.
type Mark struct {
	Type  string `json:"type"`
	Attrs Attrs  `json:"attrs,omitzero"`
}

// Attrs are the attributes of a node or a mark that Nushi reads or
// writes, each of some node types' (a heading's level, a link's href, a
// mention's text…). ADF has many more; the rest are passed over when a
// document is read, since it's only ever turned into Markdown, and none
// is written. The fields are in their keys' sorted order, the order
// FromMarkdown has always written them in (its golden).
//
// It is one struct of every node type's attributes, not a type per node,
// on purpose: which fields mean something follows the node's Type, as in
// ADF's own schema, and a type per node would need Node to decode itself
// by Type for no gain to a reader that only turns a document into
// Markdown. A message of Nushi's own with variants gets a type per
// variant instead (docs/agents/conventions.md's Typed messages).
type Attrs struct {
	Alt                   Attr `json:"alt,omitzero"`
	ExtensionKey          Attr `json:"extensionKey,omitzero"`
	Href                  Attr `json:"href,omitzero"`
	ID                    Attr `json:"id,omitzero"`
	IsNumberColumnEnabled Flag `json:"isNumberColumnEnabled,omitzero"` // a table's
	Language              Attr `json:"language,omitzero"`
	Layout                Attr `json:"layout,omitzero"`
	Level                 Attr `json:"level,omitzero"`
	LocalID               Attr `json:"localId,omitzero"`
	Order                 Attr `json:"order,omitzero"`
	PanelType             Attr `json:"panelType,omitzero"`
	ShortName             Attr `json:"shortName,omitzero"`
	State                 Attr `json:"state,omitzero"`
	Text                  Attr `json:"text,omitzero"`
	Timestamp             Attr `json:"timestamp,omitzero"`
	Title                 Attr `json:"title,omitzero"`
	URL                   Attr `json:"url,omitzero"`
}

// Attr is an attribute's value, as text: a JSON string, or a number
// written out ("2"). Jira's documents don't agree on which an attribute
// is (a date's timestamp comes as either), so both are read; any other
// JSON (a bool, an object, null) reads as unset, which no use of an
// attribute here needs.
type Attr struct {
	text string
	kind attrKind
}

// attrKind is what an Attr was: unset (left out when written), a string
// or a number.
type attrKind uint8

const (
	unset attrKind = iota
	isString
	isNumber
)

// StringAttr is an attribute of text s.
func StringAttr(s string) Attr { return Attr{s, isString} }

// NumberAttr is an attribute of the number n.
func NumberAttr(n int) Attr { return Attr{strconv.Itoa(n), isNumber} }

// String is the attribute as text, "" when unset.
func (a Attr) String() string { return a.text }

// quoted is the attribute when it's a string, else "": what a mark's
// attributes are read as.
func (a Attr) quoted() string {
	if a.kind != isString {
		return ""
	}
	return a.text
}

// MarshalJSON writes the attribute as it was made: a string or a number.
func (a Attr) MarshalJSON() ([]byte, error) {
	if a.kind == isNumber {
		return []byte(a.text), nil
	}
	return json.Marshal(a.text)
}

// UnmarshalJSON reads a string or a number; anything else is unset.
func (a *Attr) UnmarshalJSON(b []byte) error {
	*a = Attr{}
	switch {
	case len(b) == 0:
	case b[0] == '"':
		a.kind = isString
		return json.Unmarshal(b, &a.text)
	case b[0] == '-' || b[0] >= '0' && b[0] <= '9':
		var f float64
		if err := json.Unmarshal(b, &f); err != nil {
			return err
		}
		a.text, a.kind = strconv.FormatFloat(f, 'f', -1, 64), isNumber
	}
	return nil
}

// Flag is a true-or-false attribute (a table's isNumberColumnEnabled).
// Like an Attr, it's read leniently: any JSON but a bool (a string, null)
// reads as unset, so a document another app wrote oddly still reads.
type Flag struct {
	on, set bool
}

// FlagAttr is an attribute of the bool on.
func FlagAttr(on bool) Flag { return Flag{on, true} }

// MarshalJSON writes the bool it was made with.
func (f Flag) MarshalJSON() ([]byte, error) { return json.Marshal(f.on) }

// UnmarshalJSON reads a bool; anything else is unset.
func (f *Flag) UnmarshalJSON(b []byte) error {
	*f = Flag{}
	switch string(b) {
	case "true":
		*f = FlagAttr(true)
	case "false":
		*f = FlagAttr(false)
	}
	return nil
}

// Parse reads an ADF document. Jira sends null for an empty field.
func Parse(b []byte) (Node, error) {
	var n Node
	if len(b) == 0 || string(b) == "null" {
		return n, nil
	}
	err := json.Unmarshal(b, &n)
	return n, err
}

// document makes a document of blocks.
func document(blocks ...Node) Node {
	return Node{Type: "doc", Version: 1, Content: blocks}
}
