package e2e

import (
	"context"
	"os"
	"path/filepath"
	"testing"

	"connectrpc.com/connect"

	"github.com/afrase/nushi/internal/acptest"
	nushiv1 "github.com/afrase/nushi/internal/gen/nushi/v1"
	"github.com/afrase/nushi/internal/testcheck"
)

// A chat without a folder: archived, its empty scratch folder goes;
// unarchived, it comes back before the agent reopens there, and the agent
// works in it. A restart removes the empty scratch folders no chat has,
// and keeps one with files.
func TestScratchFolderGoesWhenEmptyAndComesBack(t *testing.T) {
	ctx := context.Background()
	dataDir, history := t.TempDir(), &acptest.History{}
	d := startDaemon(t, dataDir, history)
	a := open(t, d)
	archive := func(id string, archived bool) {
		t.Helper()
		must(a.c.ArchiveChat(ctx, connect.NewRequest(&nushiv1.ArchiveChatRequest{ChatId: id, Archived: archived})))
	}
	pwd := func(id string) string {
		t.Helper()
		a.send(id, "pwd")
		var last string
		until(t, "the reply to pwd", func() bool {
			c := a.get(id)
			items := c.Items
			if c.Status.Busy || len(items) == 0 || items[len(items)-1].Kind != nushiv1.ItemKind_ITEM_KIND_AGENT_MESSAGE {
				return false
			}
			last = items[len(items)-1].Text
			return true
		})
		return last
	}
	id := a.start(&nushiv1.StartChatRequest{})
	folder := filepath.Join(dataDir, "scratch", id)
	if got := pwd(id); got != "cwd: "+folder {
		t.Fatalf("reply = %q", got)
	}

	archive(id, true)
	if _, err := os.Lstat(folder); !os.IsNotExist(err) {
		t.Fatalf("the archived chat's empty scratch folder: %v", err)
	}
	archive(id, false)
	if got := pwd(id); got != "cwd: "+folder {
		t.Fatalf("reply after unarchiving = %q", got)
	}
	if fi, err := os.Lstat(folder); err != nil || !fi.IsDir() {
		t.Fatalf("the scratch folder isn't back: %v", err)
	}

	orphan, full := filepath.Join(dataDir, "scratch", "orphan"), filepath.Join(dataDir, "scratch", "full")
	testcheck.NoErr(t, os.Mkdir(orphan, 0o700))
	testcheck.Write(t, filepath.Join(full, "notes.txt"), "kept")
	a = d.reopen(t)
	if _, err := os.Lstat(orphan); !os.IsNotExist(err) {
		t.Errorf("the empty orphan stayed: %v", err)
	}
	for _, kept := range []string{folder, filepath.Join(full, "notes.txt")} {
		if _, err := os.Lstat(kept); err != nil {
			t.Errorf("%s went: %v", kept, err)
		}
	}
	if got := pwd(id); got != "cwd: "+folder {
		t.Fatalf("reply after the restart = %q", got)
	}
}
