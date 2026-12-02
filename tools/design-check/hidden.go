package main

import (
	"regexp"
	"strings"
)

// hiddenPress is the hidden-Future rule's verdict (ADR 0153): a press's
// handler returns its call's Future, which its control waits on (no second
// press, busy, its error shown); unawaited( or .ignore() hides it.
const hiddenPress = "a press's Future hidden by unawaited( or .ignore(): return it, so its control waits on it " +
	"(one that waits on the user, not on work, takes // design: <why>)"

// pressKey finds, at a colon, a press's argument: a control's onTap: or
// onPressed:, a menu row's onPick:, an AppAction's run:.
var pressKey = regexp.MustCompile(`(?:^|[\s,(])(?:onTap|onPressed|onPick|run):$`)

// pressArg is a press's argument followed across lines: the line it
// starts on, whether that line is marked, and the bracket depth its key
// sits at, which a comma at that depth or a bracket closing past it ends.
type pressArg struct {
	line   int
	marked bool
	depth  int
}

// pressArgs follows the press arguments open at a line, outermost first,
// and the bracket depth of the file so far.
type pressArgs struct {
	depth int
	open  []*pressArg
}

// hiddenLines reads one line of code (its comment cut), number line,
// marked when it or the line above holds the marker, and lists it when an
// unawaited( or .ignore() on it sits in a press's argument, unless that
// argument's first line is marked.
func (p *pressArgs) hiddenLines(code string, line int, marked bool) []int {
	masked := stringLiteral.ReplaceAllStringFunc(code, func(s string) string { return strings.Repeat(" ", len(s)) })
	hit := false
	for i := range len(masked) {
		upTo := masked[:i+1]
		switch ch := masked[i]; ch {
		case ':':
			if pressKey.MatchString(upTo) {
				p.open = append(p.open, &pressArg{line: line, marked: marked, depth: p.depth})
			}
		case '(', '[', '{':
			if ch == '(' && strings.HasSuffix(upTo, "unawaited(") && wordStart(masked, i+1-len("unawaited(")) {
				hit = hit || p.inPress()
			}
			p.depth++
		case ')', ']', '}':
			if ch == ')' && strings.HasSuffix(upTo, ".ignore()") {
				hit = hit || p.inPress()
			}
			p.depth--
			p.closeFrom(p.depth + 1)
		case ',':
			p.closeFrom(p.depth + 1)
			p.closeAt(p.depth)
		}
	}
	if hit && !marked {
		return []int{line}
	}
	return nil
}

// inPress says whether an unmarked press argument is open.
func (p *pressArgs) inPress() bool {
	if len(p.open) == 0 {
		return false
	}
	for _, a := range p.open {
		if a.marked {
			return false
		}
	}
	return true
}

// closeFrom ends the arguments whose key sits deeper than depth-1: the
// call holding them closed.
func (p *pressArgs) closeFrom(depth int) {
	for n := len(p.open); n > 0 && p.open[n-1].depth >= depth; n-- {
		p.open = p.open[:n-1]
	}
}

// closeAt ends the argument whose key sits at depth: a comma after it.
func (p *pressArgs) closeAt(depth int) {
	if n := len(p.open); n > 0 && p.open[n-1].depth == depth {
		p.open = p.open[:n-1]
	}
}

// wordStart says whether at in s starts a word: unawaited( and not
// myUnawaited(.
func wordStart(s string, at int) bool {
	if at <= 0 {
		return true
	}
	c := s[at-1]
	return c != '_' && (c < 'a' || c > 'z') && (c < 'A' || c > 'Z') && (c < '0' || c > '9')
}
