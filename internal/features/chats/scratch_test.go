package chats

import (
	"errors"
	"io/fs"
	"os"
	"path/filepath"
	"slices"
	"testing"

	acp "github.com/afrase/acp-go/unstable"

	"github.com/afrase/nushi/internal/model"
	"github.com/afrase/nushi/internal/testcheck"
)

// scratchService is a service whose chats without a folder get one in a
// temp scratch folder, with the chats it stores as Sessions lists them.
func scratchService(t *testing.T, scratch string) (*Service, *fakeAgent, *memSessions) {
	t.Helper()
	agent, sessions := &fakeAgent{}, &memSessions{}
	svc := newService(t, []Kind{{Harness: testHarness{Name: "claude"}, Launch: agent.launch}}, Options{Sessions: sessions, Scratch: scratch})
	t.Cleanup(svc.Close)
	return svc, agent, sessions
}

// stores lists chats' records as the store would.
func stores(sessions *memSessions, chats ...*chat) {
	var list []model.ChatRecord
	for _, c := range chats {
		c.mu.Lock()
		list = append(list, c.record)
		c.mu.Unlock()
	}
	sessions.mu.Lock()
	sessions.stored = list
	sessions.mu.Unlock()
}

func exists(path string) bool {
	_, err := os.Lstat(path)
	return !errors.Is(err, fs.ErrNotExist)
}

// Archiving a chat removes its scratch folder when it is empty, and keeps
// one with files in it, the files with it.
func TestArchiveRemovesAnEmptyScratchFolder(t *testing.T) {
	svc, _, sessions := scratchService(t, t.TempDir())
	empty, full := startChat(t, svc, ""), startChat(t, svc, "")
	stores(sessions, empty, full)
	file := filepath.Join(full.record.Folder, ".DS_Store") // OS litter counts as files
	testcheck.Write(t, file, "x")

	testcheck.NoErr(t, svc.Archive(empty.id, true))
	testcheck.NoErr(t, svc.Archive(full.id, true))
	if exists(empty.record.Folder) {
		t.Error("the archived chat's empty scratch folder is still there")
	}
	if b, err := os.ReadFile(file); err != nil || string(b) != "x" {
		t.Errorf("the archived chat's scratch folder with a file lost it: %q, %v", b, err)
	}
}

// Unarchived, a chat whose empty scratch folder went gets it again before
// its agent reopens there, and runs a turn on the session it had.
func TestUnarchivedChatGetsItsScratchFolderBack(t *testing.T) {
	svc, agent, sessions := scratchService(t, t.TempDir())
	c := startChat(t, svc, "")
	stores(sessions, c)
	agent.updates = []acp.SessionUpdate{chunk("m1", "first")}
	turn(t, svc, c, "one")
	folder, sid := c.record.Folder, c.sid

	testcheck.NoErr(t, svc.Archive(c.id, true))
	if exists(folder) {
		t.Fatal("the scratch folder stayed: the test proves nothing")
	}
	testcheck.NoErr(t, svc.Archive(c.id, false))
	agent.updates = []acp.SessionUpdate{chunk("m2", "second")}
	turn(t, svc, c, "two")
	if fi, err := os.Lstat(folder); err != nil || !fi.IsDir() {
		t.Fatalf("the scratch folder isn't back: %v", err)
	}
	c.mu.Lock()
	defer c.mu.Unlock()
	if c.sid != sid || c.record.Folder != folder || c.reopenFailed {
		t.Errorf("not reopened on its session in its folder: %q (was %q), %q, failed %v", c.sid, sid, c.record.Folder, c.reopenFailed)
	}
	if got := describe(c.items); got != "user:one agent:m1 user:two agent:m2" {
		t.Errorf("transcript = %q", got)
	}
}

// A terminal or a command opened in a chat whose scratch folder went gets
// it back first.
func TestFolderMakesTheScratchFolderAgain(t *testing.T) {
	svc, _, _ := scratchService(t, t.TempDir())
	c := startChat(t, svc, "")
	testcheck.NoErr(t, os.Remove(c.record.Folder))
	folder, err := svc.Folder(c.id)
	testcheck.NoErr(t, err)
	if fi, err := os.Lstat(folder); folder != c.record.Folder || err != nil || !fi.IsDir() {
		t.Errorf("Folder = %q, %v", folder, err)
	}
}

// A fork works in its chat's scratch folder: archiving the chat leaves
// it, and archiving the fork too (the folder isn't the fork's own).
func TestArchiveLeavesTheScratchFolderToAFork(t *testing.T) {
	svc, agent, sessions := scratchService(t, t.TempDir())
	c := startChat(t, svc, "")
	agent.updates = []acp.SessionUpdate{chunk("m1", "ok")}
	turn(t, svc, c, "one")
	id, err := svc.ForkAsChat(t.Context(), c.id, "")
	testcheck.NoErr(t, err)
	fork := svc.chats[id]
	idle(t, fork)
	stores(sessions, c, fork)

	testcheck.NoErr(t, svc.Archive(c.id, true))
	testcheck.NoErr(t, svc.Archive(fork.id, true))
	if !exists(c.record.Folder) {
		t.Error("archiving removed the folder a fork works in")
	}
}

// A folder the user picked is never removed, empty or not.
func TestArchiveLeavesAPickedFolder(t *testing.T) {
	scratch := t.TempDir()
	svc, _, sessions := scratchService(t, scratch)
	picked := t.TempDir()
	c := startChat(t, svc, picked)
	stores(sessions, c)
	testcheck.NoErr(t, svc.Archive(c.id, true))
	if !exists(picked) {
		t.Error("archiving removed the folder the user picked")
	}
	// Nor one in the scratch folder's place by its name: the chat's
	// folder is the picked one, and nothing else of the scratch folder's
	// is touched.
	if entries, err := os.ReadDir(scratch); err != nil || len(entries) != 0 {
		t.Errorf("the scratch folder holds %v, %v", entries, err)
	}
}

// As the service starts, the empty folders in the scratch folder that no
// chat works in go, an archived chat's own among them; one with files, one
// a chat works in (a fork's, archived or not; a chat's not archived), a
// link (to an empty folder or not, a chat's or not), a file and anything
// outside stay.
func TestStartRemovesOnlyEmptyOrphans(t *testing.T) {
	root := t.TempDir()
	scratch := filepath.Join(root, "scratch")
	outside := filepath.Join(root, "outside") // empty, beside the scratch folder
	target := filepath.Join(root, "target")   // empty, a link's target
	for _, d := range []string{scratch, outside, target} {
		testcheck.NoErr(t, os.Mkdir(d, 0o700))
	}
	in := func(name string) string { return filepath.Join(scratch, name) }
	for _, d := range []string{"orphan", "full", "archived", "archivedfull", "shared", "forked", "nested", "nested/inner", "realtarget"} {
		testcheck.NoErr(t, os.Mkdir(in(d), 0o700))
	}
	testcheck.Write(t, in("full/notes.txt"), "kept")
	testcheck.Write(t, in("archivedfull/.DS_Store"), "kept")
	testcheck.Write(t, in("afile"), "a file")
	testcheck.NoErr(t, os.Symlink(target, in("linkout")))
	testcheck.NoErr(t, os.Symlink(in("realtarget"), in("linkin")))
	testcheck.NoErr(t, os.Symlink(outside, in("archivedlink")))

	sessions := &memSessions{stored: []model.ChatRecord{
		{ID: "archived", Agent: "claude", Folder: in("archived"), Archived: true},
		{ID: "archivedfull", Agent: "claude", Folder: in("archivedfull"), Archived: true},
		{ID: "archivedlink", Agent: "claude", Folder: in("archivedlink"), Archived: true},
		{ID: "shared", Agent: "claude", Folder: in("shared"), Archived: true},
		{ID: "its-fork", Agent: "claude", Folder: in("shared"), Archived: true},
		{ID: "fork-of-a-gone-chat", Agent: "claude", Folder: in("forked")},
		{ID: "realtarget", Agent: "claude", Folder: in("realtarget")},
	}}
	newService(t, []Kind{{Harness: testHarness{Name: "claude"}}}, Options{Sessions: sessions, Scratch: scratch})

	var left []string
	entries, err := os.ReadDir(scratch)
	testcheck.NoErr(t, err)
	for _, e := range entries {
		left = append(left, e.Name())
	}
	want := []string{"afile", "archivedfull", "archivedlink", "forked", "full", "linkin", "linkout", "nested", "realtarget", "shared"}
	if !slices.Equal(left, want) {
		t.Errorf("left %v, want %v", left, want)
	}
	for _, d := range []string{outside, target, in("nested/inner"), in("full/notes.txt")} {
		if !exists(d) {
			t.Errorf("%s was removed", d)
		}
	}
}

// A chat archived before archiving cleared its empty scratch folder: the
// next start clears it, and the chat still unarchives and runs a turn,
// in it made again.
func TestStartClearsAnArchivedChatsEmptyFolder(t *testing.T) {
	scratch := t.TempDir()
	agent, sessions := &fakeAgent{}, &memSessions{}
	kinds := []Kind{{Harness: testHarness{Name: "claude"}, Launch: agent.launch}}
	first := newService(t, kinds, Options{Sessions: sessions, Scratch: scratch})
	c := startChat(t, first, "")
	agent.updates = []acp.SessionUpdate{chunk("m1", "first")}
	turn(t, first, c, "one")
	folder, sid := c.record.Folder, c.sid
	testcheck.Write(t, filepath.Join(folder, "kept"), "x") // so archiving leaves it, as before the change
	testcheck.NoErr(t, first.Archive(c.id, true))
	testcheck.NoErr(t, os.Remove(filepath.Join(folder, "kept")))
	stores(sessions, c)
	first.Close()

	svc := newService(t, kinds, Options{Sessions: sessions, Scratch: scratch})
	t.Cleanup(svc.Close)
	if exists(folder) {
		t.Fatal("the archived chat's empty scratch folder stayed at start")
	}
	testcheck.NoErr(t, svc.Archive(c.id, false))
	again, err := svc.lookup(c.id)
	testcheck.NoErr(t, err)
	agent.updates = []acp.SessionUpdate{chunk("m2", "second")}
	turn(t, svc, again, "two")
	if fi, err := os.Lstat(folder); err != nil || !fi.IsDir() {
		t.Fatalf("the scratch folder isn't back: %v", err)
	}
	again.mu.Lock()
	defer again.mu.Unlock()
	if again.sid != sid || again.reopenFailed {
		t.Errorf("not reopened on its session: %q (was %q), failed %v", again.sid, sid, again.reopenFailed)
	}
}

// With the chats unreadable, nothing is known, and nothing goes.
func TestStartRemovesNothingWithoutTheChats(t *testing.T) {
	scratch := t.TempDir()
	testcheck.NoErr(t, os.Mkdir(filepath.Join(scratch, "someone"), 0o700))
	sessions := &memSessions{readErr: errors.New("unreadable")}
	newService(t, []Kind{{Harness: testHarness{Name: "claude"}}}, Options{Sessions: sessions, Scratch: scratch})
	if !exists(filepath.Join(scratch, "someone")) {
		t.Error("a folder went while the chats couldn't be read")
	}
}
