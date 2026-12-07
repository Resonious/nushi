package codex

import (
	"bufio"
	"cmp"
	"encoding/json"
	"os"
	"path/filepath"
	"regexp"

	"github.com/afrase/nushi/internal/filelock"
)

// Home is Codex's own folder (config, login, sessions): $CODEX_HOME, else
// ~/.codex.
func Home() string {
	home, _ := os.UserHomeDir()
	return cmp.Or(os.Getenv("CODEX_HOME"), filepath.Join(home, ".codex"))
}

// OpenElsewhere says which of sessions ids a Codex holds open: Codex lets
// one app at a time write to a thread, holding a lock on
// $CODEX_HOME/thread-writer-locks/<id>.lock while it has the thread; a
// second app gets the thread read-only (the CLI) or refused (the Go
// agent's session/load, as codex-acp's: "in use by another Codex
// client"). The lock is looked at
// (F_GETLK), never taken.
func (Local) OpenElsewhere(ids []string) map[string]string {
	return held(filepath.Join(Home(), "thread-writer-locks"), ids)
}

var threadID = regexp.MustCompile(`^[0-9A-Za-z-]+$`)

func held(dir string, ids []string) map[string]string {
	out := map[string]string{}
	for _, id := range ids {
		if threadID.MatchString(id) && filelock.Held(filepath.Join(dir, id+".lock")) {
			out[id] = "another app"
		}
	}
	return out
}

// Forked says which of sessions ids are forks of another thread: a
// rollout's first record (session_meta) names forked_from_id. Rollouts are
// $CODEX_HOME/sessions/YYYY/MM/DD/rollout-<time>-<id>.jsonl, found as
// search finds them (sessions may be a link).
func (Local) Forked(ids []string) map[string]bool {
	return forked(filepath.Join(Home(), "sessions"), ids)
}

func forked(sessions string, ids []string) map[string]bool {
	want := map[string]bool{}
	for _, id := range ids {
		want[id] = true
	}
	out := map[string]bool{}
	for _, r := range rollouts(sessions, func(id string) bool { return !want[id] }) {
		var meta struct {
			Payload struct {
				ForkedFrom string `json:"forked_from_id"`
			} `json:"payload"`
		}
		if json.Unmarshal(firstLine(r.path), &meta) == nil && meta.Payload.ForkedFrom != "" {
			out[r.id] = true
		}
	}
	return out
}

// firstLine is a file's first line (Codex's session_meta holds the whole
// system prompt: tens of KB).
func firstLine(path string) []byte {
	f, err := os.Open(path) //nolint:gosec // a rollout found in Codex's sessions folder
	if err != nil {
		return nil
	}
	defer f.Close() //nolint:errcheck // read-only
	sc := bufio.NewScanner(f)
	sc.Buffer(nil, 4<<20)
	sc.Scan()
	return sc.Bytes()
}
