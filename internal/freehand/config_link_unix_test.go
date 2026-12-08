//go:build unix

package freehand

import (
	"errors"
	"os"
	"path/filepath"
	"testing"

	acp "github.com/afrase/acp-go/unstable"

	"github.com/afrase/nushi/internal/testcheck"
)

// A session's config.json that is a link is neither read nor written
// through, even one to another session's in the same sessions folder
// (os.Root already keeps one that leads out of it from opening): the
// pickers offer nothing for it, a pick is refused as for a missing
// session, and the file it points at is left as it was
// (docs/security/running-agents.md's Freehand bridge).
func TestSessionConfigLinkIsNotFollowed(t *testing.T) {
	home := t.TempDir()
	sid := "20261208-000002-d4e5f6"
	other := filepath.Join(home, "sessions", "20261208-000001-other", "config.json")
	testcheck.Write(t, other, `{"provider":"openai-responses","model":"meadow-1"}`)
	testcheck.NoErr(t, os.MkdirAll(filepath.Join(home, "sessions", sid), 0o700))
	testcheck.NoErr(t, os.Symlink("../20261208-000001-other/config.json", filepath.Join(home, "sessions", sid, "config.json")))
	b := &bridge{cfg: Config{Home: home}}

	if cfg := b.readSessionConfig(sid); cfg != nil {
		t.Errorf("read through a link: %v", cfg)
	}
	_, prev, _, err := b.prepareSessionConfig(sid, "model", "meadow-2")
	if e, ok := errors.AsType[*acp.Error](err); !ok || e.Message != "Session not found." || prev != nil {
		t.Errorf("a pick through a link = %v, %q", err, prev)
	}
	if raw, _ := os.ReadFile(other); string(raw) != `{"provider":"openai-responses","model":"meadow-1"}` {
		t.Errorf("the link's target changed: %s", raw)
	}
}

// A transcript.json that is a link isn't read: Nushi can't tell whether
// the session has turns, so a pick that would switch its provider is
// refused, as for a session that has them, even where the link's target
// holds none.
func TestSessionTranscriptLinkIsNotFollowed(t *testing.T) {
	home := t.TempDir()
	sid := "20261208-000003-a7b8c9"
	testcheck.Write(t, filepath.Join(home, "sessions", sid, "config.json"),
		`{"provider":"openai-responses","model":"meadow-1","gateway":{"api_base":"https://gateway.example.invalid/v1"}}`)
	testcheck.Write(t, filepath.Join(home, "sessions", "20261208-000001-other", "transcript.json"), `{"items":[]}`)
	testcheck.NoErr(t, os.Symlink("../20261208-000001-other/transcript.json", filepath.Join(home, "sessions", sid, "transcript.json")))
	b := &bridge{cfg: Config{Home: home}}

	_, prev, _, err := b.prepareSessionConfig(sid, "model", "claude-birch-2")
	if e, ok := errors.AsType[*acp.Error](err); !ok || e.Code != acp.ErrorCodeInvalidParams || prev != nil {
		t.Errorf("a provider switch past a linked transcript = %v, %q", err, prev)
	}
}

// A pick's write goes through the same os.Root as its read: a session's
// folder swapped for a link to a folder outside sessions/ between the
// two can't send it there. The write keeps the file's own mode.
func TestSessionConfigWriteStaysInSessions(t *testing.T) {
	home := t.TempDir()
	sid := "20261208-000004-b1c2d3"
	cfgPath := filepath.Join(home, "sessions", sid, "config.json")
	testcheck.Write(t, cfgPath, `{"provider":"openai-responses","model":"meadow-1"}`)
	testcheck.NoErr(t, os.Chmod(cfgPath, 0o640))
	b := &bridge{cfg: Config{Home: home}}

	file, _, next, err := b.prepareSessionConfig(sid, "model", "meadow-2")
	testcheck.NoErr(t, err)
	defer file.close()
	if file.mode != 0o640 {
		t.Errorf("mode %v, want the file's 0640", file.mode)
	}

	outside := t.TempDir()
	testcheck.NoErr(t, os.Rename(filepath.Join(home, "sessions", sid), filepath.Join(home, "moved")))
	testcheck.NoErr(t, os.Symlink(outside, filepath.Join(home, "sessions", sid)))
	if err := file.write(next); err == nil {
		t.Error("wrote through the swapped folder")
	}
	if entries, _ := os.ReadDir(outside); len(entries) != 0 {
		t.Errorf("the write reached outside sessions/: %v", entries)
	}
}
