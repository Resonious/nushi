package adf

import (
	"encoding/json"
	"testing"
)

// An attribute reads as text whether Jira sends it as a string or a
// number; any other JSON reads as unset; a mark's only as a string. Keys
// Nushi doesn't read are passed over.
func TestAttrsRead(t *testing.T) {
	for _, c := range []struct{ name, adf, want string }{
		{"a level as a number or a string", `[{"type":"heading","attrs":{"level":2},"content":[{"type":"text","text":"a"}]},` +
			`{"type":"heading","attrs":{"level":"3"},"content":[{"type":"text","text":"b"}]}]`, "## a\n\n### b"},
		{"a list's start as a number", `[{"type":"orderedList","attrs":{"order":4},"content":[{"type":"listItem","content":[{"type":"paragraph","content":[{"type":"text","text":"x"}]}]}]}]`,
			"4. x"},
		{"a date as a number or a string", `[{"type":"paragraph","content":[{"type":"date","attrs":{"timestamp":1767225600000}},{"type":"text","text":" "},` +
			`{"type":"date","attrs":{"timestamp":"1767225600000"}}]}]`, "2026-01-01 2026-01-01"},
		{"a bool, null or object is unset", `[{"type":"paragraph","content":[{"type":"mention","attrs":{"text":null,"id":"u1"}},{"type":"text","text":" "},` +
			`{"type":"status","attrs":{"text":{"x":1}}},{"type":"text","text":" "},{"type":"emoji","attrs":{"shortName":true,"text":":)"}}]}]`,
			"@u1 ``"},
		{"a mark's number is no href", `[{"type":"paragraph","content":[{"type":"text","text":"x","marks":[{"type":"link","attrs":{"href":5}}]}]}]`, "x"},
		{"a table's number column flag of any JSON", `[{"type":"table","attrs":{"isNumberColumnEnabled":"false"},"content":[{"type":"tableRow","content":[{"type":"tableHeader","content":[{"type":"paragraph","content":[{"type":"text","text":"h"}]}]}]}]},` +
			`{"type":"paragraph","content":[{"type":"text","text":"x"}]}]`, "| h |\n| --- |\n\nx"},
		{"unknown keys are passed over", `[{"type":"panel","attrs":{"panelType":"note","color":"#fff","extra":[1,2]},"content":[{"type":"paragraph","content":[{"type":"text","text":"n"}]}]}]`,
			"> **Note:** n"},
	} {
		t.Run(c.name, func(t *testing.T) {
			var blocks []Node
			if err := json.Unmarshal([]byte(c.adf), &blocks); err != nil {
				t.Fatal(err)
			}
			if got := ToMarkdown(document(blocks...), nil); got != c.want {
				t.Errorf("got\n%q\nwant\n%q", got, c.want)
			}
		})
	}
}
