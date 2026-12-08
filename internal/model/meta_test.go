package model

import (
	"encoding/json"
	"testing"
	"time"
)

// overWire is m as an agent across the pipe reads it: encoded, then
// decoded into nested maps and float64s.
func overWire(t *testing.T, m Meta) (string, Meta) {
	t.Helper()
	b, err := json.Marshal(m)
	if err != nil {
		t.Fatal(err)
	}
	var out Meta
	if err := json.Unmarshal(b, &out); err != nil {
		t.Fatal(err)
	}
	return string(b), out
}

// Each of Nushi's own _meta keys is written and read through one pair of
// functions, in the same bytes as before, and reads off the wire as it
// reads in the same process.
func TestMetaKeys(t *testing.T) {
	b, wire := overWire(t, ListedMeta(7))
	if b != `{"messageCount":7}` || MessageCount(wire) != 7 || MessageCount(ListedMeta(7)) != 7 {
		t.Errorf("listed: %s, %d", b, MessageCount(wire))
	}
	for _, m := range []Meta{nil, {"messageCount": "7"}, {"messageCount": -1.0}, {"messageCount": 0.0}} {
		if n := MessageCount(m); n != 0 {
			t.Errorf("MessageCount(%v) = %d, want 0", m, n)
		}
	}

	at := time.Date(2026, 10, 25, 1, 2, 3, 4000000, time.FixedZone("x", 3600))
	b, wire = overWire(t, SentAtMeta(at))
	if b != `{"nushi.sent":"2026-10-25T00:02:03.004Z"}` || !SentAt(wire).Equal(at) {
		t.Errorf("sent: %s, %v", b, SentAt(wire))
	}
	for _, m := range []Meta{nil, {SentMeta: 5.0}, {SentMeta: "yesterday"}} {
		if s := SentAt(m); !s.IsZero() {
			t.Errorf("SentAt(%v) = %v, want zero", m, s)
		}
	}

	b, _ = overWire(t, ForkAfterMeta("m1"))
	if b != `{"jetbrains":{"air":{"fork":{"messageId":"m1","version":1}}}}` {
		t.Errorf("fork: %s", b)
	}
	if _, ok := ForkAfterMeta("m1")["jetbrains"].(Meta); !ok {
		t.Error("the fork _meta is not nested maps, as an agent across the pipe reads it")
	}
}

// A key of a harness's own is written from a struct and read back into
// the variant asked for, whether it came off the wire or was written in
// the same process; a key missing or of another shape reads as empty.
func TestKeyed(t *testing.T) {
	type tool struct {
		ParentToolUseID string `json:"parentToolUseId"`
		ToolName        string `json:"toolName"`
	}
	type usage struct {
		Model string `json:"model"`
	}
	m := Keyed("bridge", tool{ParentToolUseID: "p1", ToolName: "Read"})
	b, wire := overWire(t, m)
	if b != `{"bridge":{"parentToolUseId":"p1","toolName":"Read"}}` {
		t.Errorf("bytes: %s", b)
	}
	for _, m := range []Meta{m, wire} {
		if got := ReadKeyed[tool](m, "bridge"); got != (tool{"p1", "Read"}) {
			t.Errorf("read %v", got)
		}
		if got := ReadKeyed[usage](m, "bridge"); got != (usage{}) {
			t.Errorf("another variant read %v", got)
		}
		if got := ReadKeyed[tool](m, "other"); got != (tool{}) {
			t.Errorf("another key read %v", got)
		}
	}
	if got := ReadKeyed[tool](Meta{"bridge": "x"}, "bridge"); got != (tool{}) {
		t.Errorf("a string read %v", got)
	}
	if got := ReadKeyed[tool](Meta{"bridge": Meta{"parentToolUseId": 5.0, "toolName": "Bash"}}, "bridge"); got != (tool{ToolName: "Bash"}) {
		t.Errorf("a field of another type: %v", got)
	}
}

// Two _meta objects merge key by key, objects in both merged in turn and
// b's values winning otherwise, into a new map; a key's presence reads
// whatever its value.
func TestMergedAndHas(t *testing.T) {
	a := Meta{"claudeCode": Meta{"options": Meta{"env": Meta{"A": "1"}}}, "x": 1.0}
	b := Meta{"claudeCode": Meta{"options": Meta{"settings": Meta{"ultracode": true}}}, "x": "two"}
	got, _ := overWire(t, Merged(a, b))
	if want := `{"claudeCode":{"options":{"env":{"A":"1"},"settings":{"ultracode":true}}},"x":"two"}`; got != want {
		t.Errorf("merged %s, want %s", got, want)
	}
	if a["x"] != 1.0 || len(a["claudeCode"].(Meta)["options"].(Meta)) != 1 {
		t.Errorf("a changed: %v", a)
	}
	if got, _ := overWire(t, Merged(nil, nil)); got != `{}` {
		t.Errorf("nil merged %s", got)
	}
	if !Has(Meta{"k": nil}, "k") || Has(Meta{"k": 1}, "j") || Has(nil, "k") {
		t.Error("Has")
	}
}
