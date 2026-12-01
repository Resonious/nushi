package textfind

import (
	"strings"
	"testing"
	"unicode"
	"unicode/utf8"
)

// The prefilter and the walk never read past a line's end: lines empty,
// of one byte, shorter than the query, ending in the query's k or s, in
// the Kelvin sign or the long s, or in half a rune.
func TestLineEdges(t *testing.T) {
	for _, c := range []struct {
		query, line string
		want        int
	}{
		{"k", "", 0},
		{"s", "", 0},
		{"kubectl", "", 0},
		{"k", "k", 1},
		{"k", "x", 0},
		{"k", "\u212a", 1},
		{"s", "\u017f", 1},
		{"s", "S", 1},
		{"ks", "k", 0},
		{"kubectl", "kube", 0},
		{"session", "ses", 0},
		{"desk", "a des k", 0},
		{"desk", "the desk", 1},
		{"mask", "the mas", 0},
		{"k", "ox \u212a", 1},
		{"s", "a \u017f", 1},
		{"ks", "k\u212a", 0},
		{"kiss", "ki\u017f\u017f", 1},
		{"k", "a \xe2\x84", 0},
		{"k", "\xe2", 0},
		{"k", "\xaa", 0},
		{"s", "\xc5", 0},
		{"kubectl", "\xe2\x84\xaaubect\xe2", 0},
		{"zq", "\xff", 0},
	} {
		q := Literal(c.query)
		q.MayHold([]byte(c.line))
		if got := q.Count(c.line); got != c.want {
			t.Errorf("%q in %q: Count %d, want %d", c.query, c.line, got, c.want)
		}
		q.Find(c.line)
		New(c.query).Count(c.line)
	}
}

// foldCount is Count's rule written plainly: hits one after another,
// each the query's runes, rune by rune, case aside by unicode.SimpleFold.
func foldCount(query, text string) int {
	want := []rune(query)
	if len(want) == 0 {
		return 0
	}
	same := func(a, b rune) bool {
		for f := unicode.SimpleFold(a); ; f = unicode.SimpleFold(f) {
			if f == b {
				return true
			}
			if f == a {
				return a == b
			}
		}
	}
	n := 0
	for i := 0; i < len(text); {
		at, ok := i, true
		for _, w := range want {
			r, size := utf8.DecodeRuneInString(text[at:])
			if size == 0 || !same(r, w) {
				ok = false
				break
			}
			at += size
		}
		if ok {
			n++
			i = at
			continue
		}
		_, size := utf8.DecodeRuneInString(text[i:])
		i += size
	}
	return n
}

// Any text and query: nothing panics, Count agrees with the plain rule,
// and the prefilter never passes over a text that holds the query.
func FuzzFind(f *testing.F) {
	for _, s := range [][2]string{
		{"k", ""}, {"k", "\u212a"}, {"session", "\u017fe\u017f\u017fion"},
		{"kubectl", "x\u212aubectl"}, {"k", "\xe2\x84"}, {"aa", "aaaaa"},
		{"\u03c3", "\u03a3\u03c2"}, {"ks", "k"}, {"s", "\xc5"},
	} {
		f.Add(s[0], s[1])
	}
	f.Fuzz(func(t *testing.T, query, text string) {
		q := Literal(query)
		got := q.Count(text)
		if want := foldCount(query, text); got != want {
			t.Errorf("Count(%q in %q) = %d, want %d", query, text, got, want)
		}
		if got > 0 && !strings.ContainsAny(text, "\"\\") && !q.MayHold([]byte(text)) {
			t.Errorf("MayHold passed over %q in %q", query, text)
		}
		q.Find(text)
		New(query).Count(text)
	})
}
