package textfind

import (
	"encoding/json"
	"math/rand/v2"
	"strings"
	"testing"
)

// benchLines is a made-up transcript's raw JSON lines: sentences of
// common words, a few with typographic quotes and dashes (UTF-8 lead
// bytes the prefilter passes over), none with the queries below but
// "status" and "session" now and then.
func benchLines() [][]byte {
	words := strings.Fields("the a run of tests and build files in this folder " +
		"we then fix it check config output status session worktree branch " +
		"commit “quoted” — note changes review lint parser error value " +
		"only key make yet keep why")
	r := rand.New(rand.NewPCG(1, 2)) //nolint:gosec // made-up text, not a secret
	lines := make([][]byte, 2000)
	for i := range lines {
		var b strings.Builder
		for b.Len() < 300 {
			b.WriteString(words[r.IntN(len(words))])
			b.WriteByte(' ')
		}
		line, err := json.Marshal(map[string]string{"type": "assistant", "text": b.String()})
		if err != nil {
			panic(err)
		}
		lines[i] = line
	}
	return lines
}

// The prefilter's cost on lines of plain ASCII and a little more, for
// queries with and without the letters the Kelvin sign and the long s
// fold into.
func BenchmarkMayHold(b *testing.B) {
	lines := benchLines()
	for _, query := range []string{"flaky test", "kubectl", "session", "status", "s", "zzz"} {
		b.Run(query, func(b *testing.B) {
			q := Literal(query)
			for b.Loop() {
				for _, l := range lines {
					q.MayHold(l)
				}
			}
		})
	}
}
