package secrets

import (
	"strings"
	"unicode/utf8"
)

// MaskInputHead is MaskInput(input) cut to its first n bytes (fewer, at a
// character's edge), and whether that is all of it, for a caller that
// keeps or shows no more: its cost grows with n, not with the input, as
// an agent decides how long a tool call's input is (issue #132: 5 MB took
// seconds, on every update that carried it). What it shows is masked at
// least as MaskInput masks it. It can be shorter than n and not whole
// where masks took the place of long runs of the input.
func MaskInputHead(input string, n int) (string, bool) {
	n = max(n, 0)
	out, whole, err := maskJSON(input, n)
	if err != nil {
		out, whole = maskTextHead(input, n)
	}
	if len(out) <= n {
		return out, whole
	}
	for n > 0 && !utf8.RuneStart(out[n]) {
		n--
	}
	return out[:n], false
}

// headSlack is how much of a text past what is wanted of it is masked,
// and how far past that a cut looks for whitespace: past tailGuard, so a
// cut inside a run masks its end after what is wanted, not in it.
const headSlack = 1 << 10

// tailGuard is how much of a run of the text cut in its middle is masked
// whole, at the cut's end: more than the longest of the secret shapes a
// mask knows by a fixed length or a least one (the 71 bytes of
// DigitalOcean's), so one that straddles the cut is hidden.
const tailGuard = 128

// spaces are what the masks' rules call whitespace (the regexp package's
// \s): no secret's match holds one but a PEM block and the space after
// "Bearer".
const spaces = " \t\n\f\r"

// maskTextHead is MaskText(s), and true, or, where s is longer than
// n+headSlack, a mask of a head of s, and false. The head is n+headSlack
// bytes of s and more, and twice that where masks took the place of so
// much of it that its mask is shorter than n (a key's PEM block across
// the cut): no more, so a text of 5 MB, a secret's value all of it, costs
// what its head does, and its mask is short.
func maskTextHead(s string, n int) (string, bool) {
	cut := n + headSlack
	if len(s) <= cut {
		return MaskText(s), true
	}
	if out := maskCut(s, cut); len(out) > n || 2*cut >= len(s) {
		return out, false
	}
	return maskCut(s, 2*cut), false
}

// maskCut masks a head of s, at least its first cut bytes, as MaskText(s)
// masks them, or more. It is cut at whitespace past cut where there is
// some within headSlack: no rule's match crosses it but a PEM block's
// (masked to the text's end, so up to the cut) and a bearer's space
// (whose value comes after it), and the text's end reads as whitespace to
// \b, so the head's mask is the start of the whole text's. Else it is cut
// inside a run of the text with no whitespace (maskInRun).
func maskCut(s string, cut int) string {
	if cut >= len(s) {
		return MaskText(s)
	}
	if i := strings.IndexAny(s[cut:min(len(s), cut+headSlack)], spaces); i >= 0 {
		return MaskText(s[:cut+i])
	}
	return maskInRun(s, cut)
}

// maskInRun masks s up to cut, a cut inside a run of the text with no
// whitespace (a long base64 blob), as MaskText(s) masks it or more: what
// of that run could be part of a secret the cut leaves too short to
// match is masked too: its last tailGuard bytes, and from a JWT's start
// or a URL's password to the cut, the two shapes that end on a mark the
// cut may have left out (a JWT's dots, a password's '@').
func maskInRun(s string, cut int) string {
	for !utf8.RuneStart(s[cut]) {
		cut--
	}
	head := s[:cut]
	spans := textSpans(head)
	run := strings.LastIndexAny(head, spaces) + 1
	spans = append(spans, Span{max(run, cut-tailGuard), cut, InputMask})
	if from, ok := cutSecret(head, run); ok {
		spans = append(spans, Span{from, cut, InputMask})
	}
	return Replace(head, spans)
}

// cutSecret is where a JWT or a URL's password that runs to the end of
// head, its last run of non-whitespace starting at run, starts, if one
// may: a JWT is word bytes, '-' and '.', so it starts at an eyJ in the
// run of those that ends head; a URL's password runs to the '@' after
// "://user:" with no '/' in it, so it starts after the first ':' that
// follows the run's last "://".
func cutSecret(head string, run int) (int, bool) {
	last := run
	for i := len(head) - 1; i >= run; i-- {
		if !nameByte(head[i]) {
			last = i + 1
			break
		}
	}
	if i := strings.Index(head[last:], "eyJ"); i >= 0 {
		return last + i, true
	}
	slash := strings.LastIndexAny(head[run:], "/@")
	if slash < 2 || head[run+slash] != '/' || !strings.HasSuffix(head[:run+slash+1], "://") {
		return 0, false
	}
	user := run + slash + 1
	colon := strings.IndexByte(head[user:], ':')
	if colon <= 0 {
		return 0, false
	}
	return user + colon + 1, true
}
