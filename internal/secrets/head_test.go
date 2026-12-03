package secrets

import (
	"encoding/json"
	"fmt"
	"strconv"
	"strings"
	"testing"
)

// checkHead checks MaskInputHead(input, n) against MaskInput(input): no
// longer than n, all of it where it says so, and otherwise the start of
// it, but for a mask at its end that hides more than the whole's (and, in
// a JSON document cut in a string, what closes it). So it shows nothing
// MaskInput hides.
func checkHead(t *testing.T, name, input string, n int) {
	t.Helper()
	full := MaskInput(input)
	head, whole := MaskInputHead(input, n)
	switch {
	case len(head) > n:
		t.Errorf("%s: %d bytes for %d", name, len(head), n)
	case whole && head != full:
		t.Errorf("%s: whole, but\n%q\nwant\n%q", name, head, full)
	case !whole && len(full) <= n && head == full:
		t.Errorf("%s: all of it, said not whole", name)
	case whole:
	default:
		shown := head
		for _, closed := range []string{"\"\n}", "\"\n", "\""} { // a string cut short, closed
			if cut, ok := strings.CutSuffix(shown, closed); ok {
				shown = cut
				break
			}
		}
		shown = strings.TrimRight(shown, "•")
		if !strings.HasPrefix(full, shown) {
			at := 0
			for at < len(shown) && shown[at] == full[at] {
				at++
			}
			t.Errorf("%s: shows %q where the whole shows %q", name, shown[at:], full[at:min(len(full), len(shown)+8)])
		}
	}
}

// A head of a JSON document is the start of the whole one at every
// length, keys and values masked as in the whole, closed where it was cut.
func TestMaskInputHeadOfJSON(t *testing.T) {
	for _, doc := range []string{
		`{"command": "GH_TOKEN=FAKEhead0001 make", "description": "Run it", "timeout": 5}`,
		`{"password": {"value": "x", "pin": 1234, "on": true, "none": null}, "token": [["x"], {"k": "y"}], "list": [], "obj": {}}`,
		`[1, "two", {"three": [3, {"four": "https://me:FAKEhead0002@example.com/x"}]}, [], {}]`,
		`"a string alone with a Bearer FAKEhead0003token in it"`,
		`{"ghp_FAKEheadFAKEheadFAKEhead0004": true, "a": "b"}`,
		`not JSON GH_TOKEN=FAKEhead0005 at all`,
	} {
		full := MaskInput(doc)
		for n := range len(full) + 3 {
			checkHead(t, fmt.Sprintf("%.20s… at %d", doc, n), doc, n)
		}
	}
}

// fixed is a run of letters and digits n long.
func fixed(n int) string {
	return strings.Repeat("Fk7qZ2", n/6+1)[:n]
}

// headShapes are a secret of each kind of rule, k bytes longer where its
// kind has no fixed length: a least length, a fixed one, one with a
// boundary after it, ones that end on a mark (a JWT's dots, a URL's '@'),
// a PEM block across lines, a bearer's space, and NAME= rules.
func headShapes(k int) map[string]string {
	hex := "0123456789abcdef0123456789abcdef"
	return map[string]string{
		"sk":     "sk-ant-" + fixed(16+k),
		"aws":    "AKIA" + "IOSFODNN7EXAMPLE",
		"dop":    "dop" + "_v1_" + hex + hex,
		"sg":     "SG" + "." + fixed(22) + "." + fixed(43),
		"jwt":    "eyJ" + fixed(8+k) + "." + fixed(8+k) + "." + fixed(8+k),
		"pem":    "-----BEGIN RSA PRIVATE KEY-----\n" + fixed(8+k) + "\n-----END RSA PRIVATE KEY-----",
		"bearer": "Bearer " + fixed(8+k),
		"url":    "https://me:" + fixed(4+k) + "@example.com/x",
		"name":   "GH_TOKEN=" + fixed(4+k),
		"floor":  "my_secretary=" + fixed(4+k),
	}
}

// headFillers are what a secret sits in: words, where a cut finds
// whitespace after it, and one long run without any (a base64 blob),
// each with what stands between it and the secret.
var headFillers = map[string][2]string{"words": {"lorem ipsum dolor sit amet ", " "}, "blob": {"QUJDREVGR0hJ", ","}}

// headText is filler with secret at at, and after bytes more filler.
func headText(filler [2]string, at int, secret string, after int) string {
	pad := strings.Repeat(filler[0], at/len(filler[0])+1)[:at-len(filler[1])]
	return pad + filler[1] + secret + filler[1] + strings.Repeat(filler[0], after/len(filler[0])+1)
}

// A head cut near a secret, or inside one, masks every byte of the head
// that the whole text's mask hides: it is that mask's start, but for one
// mask at its end that may hide more (masks run to a cut inside a run of
// the text). Cut at whitespace after the cut (maskCut) and inside a run
// (maskInRun, which maskCut takes where it finds no whitespace), for each
// kind of rule, from where the secret is whole before the cut to where
// the cut leaves only its first bytes.
func TestMaskCutAtASecret(t *testing.T) {
	const cut = tailGuard + 40
	long := headShapes(2 * cut) // from far before the cut to far past it
	for kind, secret := range headShapes(0) {
		t.Run(kind, func(t *testing.T) {
			t.Parallel()
			for fname, filler := range headFillers {
				for d := -len(secret) - 2; d <= 2; d++ {
					checkCut(t, fmt.Sprintf("in %s at cut%+d", fname, d), headText(filler, cut+d, secret, 24), cut)
				}
				checkCut(t, "long in "+fname, headText(filler, 20, long[kind], 24), cut)
			}
		})
	}
}

// checkCut checks maskCut(s, cut) and maskInRun(s, cut) against
// MaskText(s).
func checkCut(t *testing.T, name, s string, cut int) {
	t.Helper()
	if len(s) <= cut { // a shape of a fixed length, ended before it
		return
	}
	full := MaskText(s)
	for _, head := range []string{maskCut(s, cut), maskInRun(s, cut)} {
		shown := strings.TrimSuffix(head, InputMask)
		if !strings.HasPrefix(full, shown) {
			at := 0
			for at < len(shown) && shown[at] == full[at] {
				at++
			}
			t.Errorf("%s: shows %q where the whole shows %q", name, shown[at:], full[at:min(len(full), len(shown)+8)])
		}
	}
}

// MaskInputHead keeps that to what it gives: with a secret at the edge
// of the slack past it, where the text is cut, or one so long it runs from
// what is given past the cut, as text or as a JSON string.
func TestMaskInputHeadAtTheCut(t *testing.T) {
	const n = 64
	long := headShapes(headSlack + 64)
	for kind, secret := range headShapes(0) {
		t.Run(kind, func(t *testing.T) {
			t.Parallel()
			for fname, filler := range headFillers {
				for _, asJSON := range []bool{false, true} {
					input := func(at int, secret string) string {
						text := headText(filler, at, secret, headSlack+256)
						if !asJSON {
							return text
						}
						b, err := json.Marshal(map[string]string{"command": text})
						if err != nil {
							t.Fatal(err)
						}
						return string(b)
					}
					cut := n + headSlack // where maskTextHead cuts the text
					if asJSON {
						cut -= len(`{"command":`) - 1 // its string, after what came before it
					}
					for _, d := range []int{-12, 0} {
						checkHead(t, fmt.Sprintf("%s json=%v at cut%+d", fname, asJSON, d), input(cut+d, secret), n)
					}
					checkHead(t, fmt.Sprintf("long in %s json=%v", fname, asJSON), input(n-5, long[kind]), n)
				}
			}
		})
	}
}

// MaskInputHead's work grows with what is wanted, not with the input
// (issue #132): of a 5 MB input, as JSON or text, in words, one long run
// or a secret's value all of it, it masks a few times what it gives at
// most.
func TestMaskInputHeadReadsOnlyTheHead(t *testing.T) {
	read := 0
	was := textSpans
	textSpans = func(s string) []Span {
		read += len(s)
		return was(s)
	}
	t.Cleanup(func() { textSpans = was })
	const n = 8 << 10
	words := strings.Repeat("echo some words && ls -la /tmp/x\n", 5<<20/34)
	blob := "echo " + strings.Repeat("QUJDREVGR0hJ", 5<<20/12) + " | base64 -d"
	value := "GH_TOKEN=" + blob[5:]
	for name, in := range map[string]string{"words": words, "blob": blob, "value": value} {
		b, err := json.Marshal(map[string]string{"command": in, "description": "Run it"})
		if err != nil {
			t.Fatal(err)
		}
		for form, input := range map[string]string{"text": in, "JSON": string(b)} {
			read = 0
			head, whole := MaskInputHead(input, n)
			if whole || name != "value" && len(head) < n-4 {
				t.Errorf("%s as %s: %d bytes, whole %v", name, form, len(head), whole)
			}
			if read > 3*(n+headSlack)+2*headSlack {
				t.Errorf("%s as %s: masked %d bytes of %d for %d", name, form, read, len(input), n)
			}
		}
	}
}

func BenchmarkMaskInputHead(b *testing.B) {
	command := strings.Repeat("echo some words && ls -la /tmp/x\n", 5<<20/34)
	input, err := json.Marshal(map[string]string{"command": command})
	if err != nil {
		b.Fatal(err)
	}
	for _, n := range []int{8 << 10, 64 << 10} {
		b.Run(strconv.Itoa(n), func(b *testing.B) {
			for b.Loop() {
				MaskInputHead(string(input), n)
			}
		})
	}
}
