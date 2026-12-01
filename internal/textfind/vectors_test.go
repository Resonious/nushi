package textfind

import (
	"encoding/json"
	"os"
	"slices"
	"testing"
	"unicode/utf8"
)

// foldCase is one of testdata/fold_vectors.json's cases, which the app's
// find (packages/find) reads too.
type foldCase struct {
	Name   string   `json:"name"`
	Text   string   `json:"text"`
	Query  string   `json:"query"`
	Hits   [][2]int `json:"hits"`
	GoOnly string   `json:"goOnly"`
}

// The daemon matches as the app does: each shared case's hits, in runes,
// one after another; Count agrees, and the prefilter never passes over a
// line that holds one (the Kelvin sign's and the long s's included).
func TestFoldVectors(t *testing.T) {
	raw, err := os.ReadFile("testdata/fold_vectors.json")
	if err != nil {
		t.Fatal(err)
	}
	var file struct {
		Cases []foldCase `json:"cases"`
	}
	if err := json.Unmarshal(raw, &file); err != nil {
		t.Fatal(err)
	}
	if len(file.Cases) == 0 {
		t.Fatal("no cases")
	}
	for _, c := range file.Cases {
		q := Literal(c.Query)
		got := [][2]int{}
		if !q.Empty() {
			for i := 0; ; {
				start, end := q.next(c.Text, i)
				if start < 0 {
					break
				}
				got = append(got, [2]int{utf8.RuneCountInString(c.Text[:start]), utf8.RuneCountInString(c.Text[:end])})
				i = end
			}
		}
		if !slices.Equal(got, c.Hits) {
			t.Errorf("%s: hits %v, want %v", c.Name, got, c.Hits)
		}
		if n := q.Count(c.Text); n != len(c.Hits) {
			t.Errorf("%s: Count %d, want %d", c.Name, n, len(c.Hits))
		}
		line, err := json.Marshal(map[string]string{"text": c.Text})
		if err != nil {
			t.Fatal(err)
		}
		if len(c.Hits) > 0 && !q.MayHold(line) {
			t.Errorf("%s: MayHold passed over %s", c.Name, line)
		}
		if n, ex := q.Find(c.Text); len(c.Hits) > 0 && (n != len(c.Hits) || ex.Match != string([]rune(c.Text)[c.Hits[0][0]:c.Hits[0][1]])) {
			t.Errorf("%s: Find %d %+v", c.Name, n, ex)
		}
	}
}

// A line that writes the query's k or s only as the Kelvin sign or the
// long s still may hold it; a near miss around them still can't.
func TestMayHoldWideLetters(t *testing.T) {
	for _, c := range []struct {
		query, line string
		want        bool
	}{
		{"kubectl", "\u212aUBECTL", true},
		{"kubectl", "x\u212aubectl", true},
		{"kubectl", "\u212aubect", false},
		{"desk", "DES\u212a", true},
		{"session", "\u017fe\u017f\u017fion", true},
		{"session", "\u017fe\u017fion", false},
		{"s", "\u017f", true},
		{"ks", "\u212a\u017f", true},
		{"ks", "\u212a", false},
		{"kiss", "\u212aiss", true},
		{"worktree", "WorkTree", true},
		{"worktree", "work tree", false},
	} {
		q := Literal(c.query)
		if got := q.MayHold([]byte(c.line)); got != c.want {
			t.Errorf("%q in %q: MayHold %v, want %v", c.query, c.line, got, c.want)
		}
		if got := q.Count(c.line) > 0; got != c.want {
			t.Errorf("%q in %q: Count says %v, want %v", c.query, c.line, got, c.want)
		}
	}
}
