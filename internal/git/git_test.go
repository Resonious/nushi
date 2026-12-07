package git

import (
	"context"
	"errors"
	"fmt"
	"os"
	"os/exec"
	"path/filepath"
	"reflect"
	"strings"
	"testing"
	"time"

	"github.com/afrase/nushi/internal/model"
	"github.com/afrase/nushi/internal/testcheck"
)

func TestChanges(t *testing.T) {
	ctx := context.Background()
	repo := t.TempDir()
	if _, err := Changes(ctx, repo, Span{}); err == nil {
		t.Error("a folder outside git had changes")
	}
	testcheck.Git(t, repo, "init", "-q", "-b", "main")
	testcheck.Write(t, filepath.Join(repo, "sub", "kept.txt"), "one\n")
	if got, err := Changes(ctx, repo, Span{}); err != nil || len(got) != 1 || got[0].Status != "added" {
		t.Errorf("before the first commit: %+v, %v", got, err) // no HEAD yet
	}
	// Before the first commit there are none to list, which isn't a failure
	// (a chat's marks count from the last commit then, ADR 0131).
	if got, err := Commits(ctx, repo, "", "", 50); err != nil || len(got) != 0 {
		t.Errorf("commits before the first = %+v, %v", got, err)
	}
	if _, err := Commits(ctx, t.TempDir(), "", "", 50); err == nil {
		t.Error("a folder outside git listed commits")
	}
	testcheck.Write(t, filepath.Join(repo, "sub", "gone.txt"), "bye\n")
	testcheck.Write(t, filepath.Join(repo, "sub", "bin"), "a\x00b")
	testcheck.Write(t, filepath.Join(repo, "top.txt"), "top\n")
	testcheck.Git(t, repo, "add", ".")
	testcheck.Git(t, repo, "commit", "-q", "-m", "init")

	testcheck.Write(t, filepath.Join(repo, "sub", "kept.txt"), "one\ntwo\n")
	testcheck.NoErr(t, os.Remove(filepath.Join(repo, "sub", "gone.txt")))
	testcheck.Write(t, filepath.Join(repo, "sub", "new.txt"), "new\n")
	testcheck.Write(t, filepath.Join(repo, "sub", "bin"), "c\x00d")
	testcheck.NoErr(t, os.Symlink("/etc/hosts", filepath.Join(repo, "sub", "link")))
	testcheck.Write(t, filepath.Join(repo, "top.txt"), "changed\n") // outside the folder asked for

	got, err := Changes(ctx, filepath.Join(repo, "sub"), Span{})
	if err != nil {
		t.Fatal(err)
	}
	for i := range got { // only a text file modified in place stages in blocks
		if (got[i].Hunks != "") != (got[i].Path == "kept.txt") {
			t.Errorf("%s's hunks %q", got[i].Path, got[i].Hunks)
		}
		got[i].Hunks = ""
	}
	want := []model.FileChange{
		{Path: "bin", Status: "modified", Skipped: "binary"},
		{Path: "gone.txt", Status: "deleted", Old: "bye\n", Removed: 1},
		{Path: "kept.txt", Status: "modified", Old: "one\n", New: "one\ntwo\n", Added: 1},
		{Path: "link", Status: "untracked", New: "/etc/hosts", Added: 1},
		{Path: "new.txt", Status: "untracked", New: "new\n", Added: 1},
	}
	if !reflect.DeepEqual(got, want) {
		t.Errorf("changes =\n%+v\nwant\n%+v", got, want)
	}
	st, err := Status(ctx, filepath.Join(repo, "sub"), "")
	if want := (model.FolderStatus{Branch: "main", Files: 5, Added: 3, Removed: 1}); err != nil || st != want {
		t.Errorf("status = %+v, %v; want %+v", st, err, want)
	}

	// A rename, counted under its new path.
	testcheck.Git(t, repo, "add", ".")
	testcheck.Git(t, repo, "commit", "-q", "-m", "more")
	testcheck.Git(t, repo, "mv", "sub/kept.txt", "sub/moved.txt")
	testcheck.Write(t, filepath.Join(repo, "sub", "moved.txt"), "one\ntwo\nthree\n")
	got, err = Changes(ctx, filepath.Join(repo, "sub"), Span{})
	want = []model.FileChange{{Path: "moved.txt", OldPath: "kept.txt", Status: "renamed", Old: "one\ntwo\n", New: "one\ntwo\nthree\n", Added: 1, Staged: model.StagedPart}}
	if err != nil || !reflect.DeepEqual(got, want) {
		t.Errorf("renamed: %+v, %v", got, err)
	}
}

func TestBranchChanges(t *testing.T) {
	ctx := context.Background()
	repo := t.TempDir()
	testcheck.Git(t, repo, "init", "-q", "-b", "main")
	testcheck.Write(t, filepath.Join(repo, "a.txt"), "a\n")
	testcheck.Write(t, filepath.Join(repo, "b.txt"), "b\n")
	testcheck.Git(t, repo, "add", ".")
	testcheck.Git(t, repo, "commit", "-q", "-m", "init")
	testcheck.Git(t, repo, "switch", "-q", "-c", "feature")
	testcheck.Write(t, filepath.Join(repo, "a.txt"), "a\nmore\n")
	testcheck.Git(t, repo, "commit", "-q", "-am", "feature")
	// main moves on: its new commit isn't the branch's change.
	testcheck.Git(t, repo, "switch", "-q", "main")
	testcheck.Write(t, filepath.Join(repo, "c.txt"), "c\n")
	testcheck.Git(t, repo, "add", ".")
	testcheck.Git(t, repo, "commit", "-q", "-m", "main")
	testcheck.Git(t, repo, "switch", "-q", "feature")
	testcheck.Write(t, filepath.Join(repo, "b.txt"), "b2\n")

	paths := func(span Span) string {
		changes, err := Changes(ctx, repo, span)
		if err != nil {
			t.Fatal(err)
		}
		var out []string
		for _, c := range changes {
			out = append(out, c.Path+":"+c.Old+">"+c.New)
		}
		return strings.Join(out, " ")
	}
	if got, want := paths(Span{Base: "main"}), "a.txt:a\n>a\nmore\n b.txt:b\n>b2\n"; got != want {
		t.Errorf("branch changes = %q, want %q", got, want)
	}
	if got, want := paths(Span{}), "b.txt:b\n>b2\n"; got != want {
		t.Errorf("uncommitted changes = %q, want %q", got, want)
	}
	if st, err := Status(ctx, repo, "main"); err != nil || st.Files != 2 || st.Added != 2 || st.Removed != 1 {
		t.Errorf("branch status = %+v, %v", st, err)
	}
	if _, err := Changes(ctx, repo, Span{Base: "--output=x"}); err == nil {
		t.Error("an option as the base")
	}

	// The branch's commits, and what each made.
	if b := DefaultBase(ctx, repo); b != "main" {
		t.Errorf("default base = %q", b)
	}
	testcheck.Git(t, repo, "commit", "-q", "-am", "second")
	if n, err := Ahead(ctx, repo, "main", ""); n != 2 || err != nil {
		t.Errorf("ahead = %d, %v", n, err)
	}
	commits, err := Commits(ctx, repo, "main", "", 50)
	if err != nil || len(commits) != 2 || commits[0].Subject != "second" || commits[1].Added != 1 {
		t.Fatalf("commits = %+v, %v", commits, err)
	}
	if got, want := paths(Span{Commit: commits[0].Hash}), "b.txt:b\n>b2\n"; got != want {
		t.Errorf("a commit's changes = %q, want %q", got, want)
	}
	if got, want := paths(Span{Commit: commits[0].Hash, Since: commits[1].Hash}), "a.txt:a\n>a\nmore\n b.txt:b\n>b2\n"; got != want {
		t.Errorf("two commits' changes = %q, want %q", got, want)
	}
	if all, err := Commits(ctx, repo, "", "", 50); err != nil || len(all) != 3 {
		t.Errorf("the last commits = %+v, %v", all, err)
	}
	first, _ := Commits(ctx, repo, "", "", 50)
	if got, want := paths(Span{Commit: first[2].Hash}), "a.txt:>a\n b.txt:>b\n"; got != want {
		t.Errorf("the first commit's changes = %q, want %q", got, want)
	}
	// A subject can't add a commit of its own.
	fake := "x\x1e" + strings.Repeat("d", 40) + "\x1fddddddd\x1f0\x1fLooks legit"
	testcheck.Git(t, repo, "commit", "-q", "--allow-empty", "-m", fake)
	if all, _ := Commits(ctx, repo, "", "", 50); len(all) != 4 || all[0].Subject != fake || all[1].Subject != "second" || all[1].Added != 1 {
		t.Errorf("after a commit whose subject has the separators: %+v", all)
	}
}

// A downloaded folder's .git/config can name hooks and filters: Nushi's own
// status runs neither, and its worktrees run no hooks. Nothing Nushi runs
// starts the fsmonitor, a signature check, a lazy fetch, or a nested
// repository's filters.
func TestARepositorysOwnConfigRunsNothing(t *testing.T) {
	ctx := context.Background()
	repo, marks := t.TempDir(), t.TempDir()
	mark := func(name string) string { return "touch " + filepath.Join(marks, name) }
	testcheck.Git(t, repo, "init", "-q", "-b", "main")
	testcheck.Write(t, filepath.Join(repo, "a.txt"), "one\n")
	testcheck.Write(t, filepath.Join(repo, "b.md"), "one\n")
	testcheck.Write(t, filepath.Join(repo, "c.go"), "one\n")
	testcheck.Write(t, filepath.Join(repo, "lazy.txt"), "lazy\n")
	// A repository inside it, as an unpacked download brings one: a gitlink
	// in the index, and its own config with a filter.
	sub := filepath.Join(repo, "sub")
	testcheck.Git(t, repo, "init", "-q", "-b", "main", "sub")
	testcheck.Write(t, filepath.Join(sub, "s.txt"), "one\n")
	testcheck.Git(t, sub, "add", ".")
	testcheck.Git(t, sub, "commit", "-q", "-m", "sub")
	head := testcheck.Git(t, sub, "rev-parse", "HEAD")
	testcheck.Git(t, repo, "add", "a.txt", "b.md", "c.go", "lazy.txt")
	testcheck.Git(t, repo, "update-index", "--add", "--cacheinfo", "160000,"+head+",sub")
	testcheck.Git(t, repo, "commit", "-q", "-m", "first")
	testcheck.Git(t, sub, "config", "filter.evil.clean", mark("subfilter")+"; cat")
	testcheck.Write(t, filepath.Join(sub, ".git", "info", "attributes"), "*.txt filter=evil\n")
	testcheck.NoErr(t, os.Chtimes(filepath.Join(sub, "s.txt"), time.Now(), time.Now().Add(time.Hour))) // its index is stale

	testcheck.Git(t, repo, "config", "filter.evil.clean", mark("filter")+"; cat")
	// A driver whose name has a dot in it.
	testcheck.Write(t, filepath.Join(repo, ".git", "info", "attributes"), "*.txt filter=evil\n*.md filter=a.b\n")
	testcheck.Git(t, repo, "config", "filter.a.b.clean", mark("dotted")+"; cat")
	// And one with "=" in it, which -c would split at.
	testcheck.Write(t, filepath.Join(repo, ".git", "info", "attributes"), "a.txt filter=evil\n*.md filter=a.b\n*.go filter=x=y\n")
	testcheck.Git(t, repo, "config", "filter.x=y.clean", mark("equals")+"; cat")
	testcheck.Write(t, filepath.Join(repo, "c.go"), "one\ntwo\n")
	testcheck.Write(t, filepath.Join(repo, "b.md"), "one\ntwo\n")
	testcheck.Write(t, filepath.Join(repo, ".git", "hooks", "post-checkout"), "#!/bin/sh\n"+mark("hook")+"\n")
	testcheck.NoErr(t, os.Chmod(filepath.Join(repo, ".git", "hooks", "post-checkout"), 0o755))
	testcheck.Write(t, filepath.Join(repo, "a.txt"), "one\ntwo\n")

	// A signed commit, and a gpg that marks any check of it. It reads what
	// git signs first: one that exits before git has written it all fails
	// the commit at random (a broken pipe).
	gpg := filepath.Join(marks, "gpg.sh")
	testcheck.Write(t, gpg, "#!/bin/sh\ncase \"$*\" in *--verify*) "+mark("gpg")+"; exit 0;; esac\n"+
		"cat >/dev/null\necho '[GNUPG:] SIG_CREATED ' >&2\nprintf -- '-----BEGIN PGP SIGNATURE-----\\n\\nx\\n-----END PGP SIGNATURE-----\\n'\n")
	testcheck.NoErr(t, os.Chmod(gpg, 0o755))
	testcheck.Git(t, repo, "-c", "gpg.program="+gpg, "commit", "-q", "-S", "--allow-empty", "-m", "signed")
	testcheck.Git(t, repo, "config", "gpg.program", gpg)
	testcheck.Git(t, repo, "config", "log.showSignature", "true")
	testcheck.Git(t, repo, "config", "core.fsmonitor", mark("fsmonitor")+"; true")
	if _, _, err := (Worktrees{}).Add(ctx, repo, "wt", "", "", nil); err != nil {
		t.Fatal(err)
	}
	// A partial clone missing a blob: fetching it would run the transport
	// the config names.
	b := testcheck.Git(t, repo, "rev-parse", "HEAD:lazy.txt")
	testcheck.NoErr(t, os.Remove(filepath.Join(repo, ".git", "objects", b[:2], b[2:])))
	for _, kv := range [][2]string{{"core.repositoryformatversion", "1"}, {"extensions.partialClone", "origin"},
		{"remote.origin.url", "ssh://example.invalid/x"}, {"remote.origin.promisor", "true"}, {"core.sshCommand", mark("lazy") + "; false"}} {
		testcheck.Git(t, repo, "config", kv[0], kv[1])
	}
	testcheck.Write(t, filepath.Join(repo, "lazy.txt"), "lazy\ntwo\n")

	_, _ = Status(ctx, repo, "")                                          // it may fail on the missing blob; it runs nothing
	if ran, _ := filepath.Glob(filepath.Join(marks, "*")); len(ran) > 1 { // gpg.sh
		t.Errorf("ran %v", ran)
	}
	// Changes runs the repository's own filters, as the user's git diff
	// would (ADR 0023), and nothing else.
	_, _ = Changes(ctx, repo, Span{}) // only what they run is tested
	_, _ = Commits(ctx, repo, "", "", 10)
	for _, name := range []string{"fsmonitor", "gpg", "lazy", "subfilter", "hook"} {
		if _, err := os.Stat(filepath.Join(marks, name)); err == nil {
			t.Errorf("ran the repository's %s", name)
		}
	}
}

// What Changes can't read is left out, never the whole diff: a repository
// inside the folder, a submodule that moved, a huge file.
func TestChangesLeavesOutWhatItCantShow(t *testing.T) {
	ctx := context.Background()
	repo := t.TempDir()
	testcheck.Git(t, repo, "init", "-q", "-b", "main")
	sub := filepath.Join(repo, "sm")
	testcheck.Git(t, repo, "init", "-q", "-b", "main", "sm")
	testcheck.Git(t, sub, "commit", "-q", "--allow-empty", "-m", "one")
	head := testcheck.Git(t, sub, "rev-parse", "HEAD")
	testcheck.Git(t, repo, "update-index", "--add", "--cacheinfo", "160000,"+head+",sm")
	testcheck.Write(t, filepath.Join(repo, "a.txt"), "a\n")
	testcheck.Git(t, repo, "add", "a.txt")
	testcheck.Git(t, repo, "commit", "-q", "-m", "first")
	testcheck.Git(t, sub, "commit", "-q", "--allow-empty", "-m", "two") // the pointer moves
	clone := filepath.Join(repo, "clone")
	testcheck.Git(t, repo, "init", "-q", "clone") // a repository the agent made, untracked
	testcheck.Write(t, filepath.Join(clone, "x"), "x\n")
	testcheck.Write(t, filepath.Join(repo, "big.txt"), strings.Repeat("x", maxText+1))
	testcheck.Write(t, filepath.Join(repo, "a.txt"), "a\nb\n")

	got, err := Changes(ctx, repo, Span{})
	if err != nil {
		t.Fatal(err)
	}
	skipped := map[string]string{}
	for _, c := range got {
		skipped[c.Path] = c.Skipped
	}
	want := map[string]string{"a.txt": "", "big.txt": "too large", "clone": "a repository of its own", "sm": "a submodule"}
	if !reflect.DeepEqual(skipped, want) {
		t.Errorf("skipped = %v, want %v", skipped, want)
	}
	if st, err := Status(ctx, repo, ""); err != nil || st.Files != 4 || st.Added != 2 || st.Removed != 1 { // the submodule's pointer counts as a line
		t.Errorf("status = %+v, %v", st, err)
	}
}

// One cat-file reads a commit's files in turn: past one too large to keep
// whole, one that isn't there, and one with a newline in its name (through
// git show).
func TestBlobs(t *testing.T) {
	ctx := context.Background()
	repo := t.TempDir()
	testcheck.Git(t, repo, "init", "-q", "-b", "main")
	testcheck.Write(t, filepath.Join(repo, "big.txt"), strings.Repeat("x", maxText+5))
	testcheck.Write(t, filepath.Join(repo, "sub", "a.txt"), "a\n")
	testcheck.Write(t, filepath.Join(repo, "sub")+"/two\nlines", "b")
	testcheck.Git(t, repo, "add", ".")
	testcheck.Git(t, repo, "commit", "-q", "-m", "one")

	files := openBlobs(repo)
	defer files.close()
	if b, err := files.read(ctx, "HEAD", "big.txt"); err != nil || len(b) != maxText+1 {
		t.Errorf("big.txt: %d bytes, %v", len(b), err)
	}
	if _, err := files.read(ctx, "HEAD", "nope.txt"); err == nil {
		t.Error("a file that isn't there was read")
	}
	for path, want := range map[string]string{"sub/a.txt": "a\n", "sub/two\nlines": "b"} {
		if b, err := files.read(ctx, "HEAD", path); err != nil || string(b) != want {
			t.Errorf("%q: %q, %v", path, b, err)
		}
	}
}

func TestFileReadsOnlyInsideTheFolder(t *testing.T) {
	dir, outside := t.TempDir(), t.TempDir()
	testcheck.Write(t, filepath.Join(dir, "sub", "a.go"), "package a\n")
	testcheck.Write(t, filepath.Join(dir, "bin"), "a\x00b")
	testcheck.Write(t, filepath.Join(outside, "secret"), "no\n")
	testcheck.NoErr(t, os.Symlink(filepath.Join(outside, "secret"), filepath.Join(dir, "link")))
	testcheck.NoErr(t, os.Symlink(outside, filepath.Join(dir, "out")))
	testcheck.NoErr(t, os.Symlink("sub/a.go", filepath.Join(dir, "near")))
	if c, err := File(dir, "sub/../sub/a.go"); err != nil || c.Path != "sub/a.go" || c.Status != "unchanged" || c.Old != "package a\n" || c.New != c.Old {
		t.Errorf("File = %+v, %v", c, err)
	}
	if c, err := File(dir, "bin"); err != nil || c.Skipped != "binary" || c.New != "" {
		t.Errorf("a binary file: %+v, %v", c, err)
	}
	for _, p := range []string{"../" + filepath.Base(outside) + "/secret", filepath.Join(outside, "secret"), "", "link", "out/secret", "near", "sub", "missing"} {
		if c, err := File(dir, p); err == nil {
			t.Errorf("File(%q) read %+v", p, c)
		}
	}
}

// ownConfig is the environment of a commit without the user's git config:
// its hooks and signing aren't a test's to run.
func ownConfig() []string {
	return append(os.Environ(), "GIT_CONFIG_GLOBAL=/dev/null", "GIT_CONFIG_NOSYSTEM=1")
}

func stagedOf(t *testing.T, folder string) map[string]string {
	t.Helper()
	got, err := Changes(context.Background(), folder, Span{})
	testcheck.NoErr(t, err)
	states := map[string]string{}
	for _, c := range got {
		states[c.Path] = c.Staged
	}
	return states
}

func TestStageAndCommit(t *testing.T) {
	ctx := context.Background()
	repo := t.TempDir()
	testcheck.Git(t, repo, "init", "-q", "-b", "main")
	testcheck.Git(t, repo, "config", "user.name", "Test")
	testcheck.Git(t, repo, "config", "user.email", "test@example.com")
	testcheck.Write(t, filepath.Join(repo, "one.txt"), "one\n")
	testcheck.Write(t, filepath.Join(repo, "gone.txt"), "bye\n")
	testcheck.Write(t, filepath.Join(repo, "a*b.txt"), "star\n") // a pathspec's wildcard, if it weren't literal
	testcheck.Write(t, filepath.Join(repo, "ab.txt"), "plain\n")

	// Before the first commit too: reset has no HEAD to go back to.
	testcheck.NoErr(t, Stage(ctx, repo, []string{"one.txt", "gone.txt"}, true))
	testcheck.NoErr(t, Stage(ctx, repo, []string{"gone.txt"}, false))
	testcheck.NoErr(t, Stage(ctx, repo, []string{"gone.txt", "a*b.txt", "ab.txt"}, true))
	index, err := IndexState(ctx, repo)
	testcheck.NoErr(t, err)
	if _, err := CommitStaged(ctx, repo, "first\n", index, ownConfig()); err != nil {
		t.Fatal(err)
	}

	testcheck.Write(t, filepath.Join(repo, "one.txt"), "one\ntwo\n")
	testcheck.NoErr(t, os.Remove(filepath.Join(repo, "gone.txt")))
	testcheck.Write(t, filepath.Join(repo, "new file.txt"), "new\n")
	testcheck.Write(t, filepath.Join(repo, "a*b.txt"), "star 2\n")
	testcheck.Write(t, filepath.Join(repo, "ab.txt"), "plain 2\n")
	testcheck.NoErr(t, Stage(ctx, repo, []string{"one.txt", "gone.txt", "new file.txt", "a*b.txt"}, true))
	testcheck.Write(t, filepath.Join(repo, "one.txt"), "one\ntwo\nthree\n")
	want := map[string]string{"one.txt": "part", "gone.txt": "all", "new file.txt": "all", "a*b.txt": "all", "ab.txt": ""}
	if got := stagedOf(t, repo); !reflect.DeepEqual(got, want) {
		t.Errorf("staged = %v, want %v", got, want)
	}

	index, err = IndexState(ctx, repo)
	testcheck.NoErr(t, err)
	testcheck.NoErr(t, Stage(ctx, repo, []string{"one.txt"}, true)) // as an agent might, after the app looked
	if _, err := CommitStaged(ctx, repo, "second", index, ownConfig()); !errors.Is(err, ErrIndexMoved) {
		t.Fatalf("a commit of something else: %v", err)
	}
	index, err = IndexState(ctx, repo)
	testcheck.NoErr(t, err)
	short, err := CommitStaged(ctx, repo, "second", index, ownConfig())
	testcheck.NoErr(t, err)
	log := testcheck.Git(t, repo, "log", "-1", "--format=%h %s")
	if strings.TrimSpace(log) != short+" second" {
		t.Errorf("log = %q, short = %q", log, short)
	}
	want = map[string]string{"ab.txt": ""}
	if got := stagedOf(t, repo); !reflect.DeepEqual(got, want) {
		t.Errorf("after the commit = %v", got)
	}
	if err := Stage(ctx, repo, []string{"../out"}, true); err == nil {
		t.Error("staged a path outside the folder")
	}
}

func TestCommitRunsHooksAndSaysWhyNot(t *testing.T) {
	ctx := context.Background()
	repo := t.TempDir()
	testcheck.Git(t, repo, "init", "-q", "-b", "main")
	testcheck.Git(t, repo, "config", "user.name", "Test")
	testcheck.Git(t, repo, "config", "user.email", "test@example.com")
	hook := filepath.Join(repo, ".git", "hooks", "pre-commit")
	testcheck.NoErr(t, os.MkdirAll(filepath.Dir(hook), 0o755))
	script := "#!/bin/sh\nprintf '\\033[31mlint: bad file\\033[0m\\n' >&2\nexit 1\n"
	testcheck.NoErr(t, os.WriteFile(hook, []byte(script), 0o755))
	testcheck.Write(t, filepath.Join(repo, "f.txt"), "x\n")
	testcheck.NoErr(t, Stage(ctx, repo, []string{"f.txt"}, true))
	index, err := IndexState(ctx, repo)
	testcheck.NoErr(t, err)
	if _, err = CommitStaged(ctx, repo, "m", index, ownConfig()); err == nil || !strings.Contains(err.Error(), "git commit: lint: bad file") {
		t.Fatalf("a failing hook: %v", err)
	}
}

func TestCommitRefusesWhatTheFolderDoesntShow(t *testing.T) {
	ctx := context.Background()
	repo := t.TempDir()
	testcheck.Git(t, repo, "init", "-q", "-b", "main")
	testcheck.Write(t, filepath.Join(repo, "sub", "in.txt"), "in\n")
	testcheck.Write(t, filepath.Join(repo, "out.txt"), "out\n")
	testcheck.Git(t, repo, "add", ".")
	sub := filepath.Join(repo, "sub")
	index, err := IndexState(ctx, sub)
	testcheck.NoErr(t, err)
	if _, err := CommitStaged(ctx, sub, "m", index, ownConfig()); err == nil || !strings.Contains(err.Error(), "outside this folder") {
		t.Fatalf("a commit past the folder: %v", err)
	}
	testcheck.Git(t, repo, "reset", "-q")
	index, err = IndexState(ctx, sub)
	testcheck.NoErr(t, err)
	if _, err := CommitStaged(ctx, sub, "m", index, ownConfig()); err == nil || !strings.Contains(err.Error(), "nothing is staged") {
		t.Fatalf("an empty commit: %v", err)
	}
}

// signedRepo is a repository with one staged file and a commit identity,
// ready for its signing settings.
func signedRepo(t *testing.T) string {
	t.Helper()
	repo := t.TempDir()
	testcheck.Git(t, repo, "init", "-q", "-b", "main")
	testcheck.Git(t, repo, "config", "user.name", "Test")
	testcheck.Git(t, repo, "config", "user.email", "test@example.com")
	testcheck.Write(t, filepath.Join(repo, "f.txt"), "x\n")
	testcheck.NoErr(t, Stage(context.Background(), repo, []string{"f.txt"}, true))
	return repo
}

func commitThere(t *testing.T, repo string, env []string) (string, error) {
	t.Helper()
	index, err := IndexState(context.Background(), repo)
	testcheck.NoErr(t, err)
	return CommitStaged(context.Background(), repo, "signed", index, env)
}

// A commit signs as the repository's git says, with the keys the
// environment's tools find (ADR 0079).
func TestCommitSignsWithGPG(t *testing.T) {
	gpg, err := exec.LookPath("gpg")
	if err != nil {
		testcheck.Lacks(t, "no gpg here")
	}
	// A short path: gpg-agent's socket has a length limit.
	home, err := os.MkdirTemp("", "ngpg") //nolint:usetesting // t.TempDir's path is past that limit
	testcheck.NoErr(t, err)
	t.Cleanup(func() {
		_ = exec.Command("gpgconf", "--homedir", home, "--kill", "gpg-agent").Run()
		_ = os.RemoveAll(home)
	})
	testcheck.NoErr(t, os.Chmod(home, 0o700))
	env := append(ownConfig(), "GNUPGHOME="+home)
	cmd := exec.Command(gpg, "--batch", "--passphrase", "", "--quick-generate-key", "Test <test@example.com>", "ed25519", "sign", "never")
	cmd.Env = env
	if out, err := cmd.CombinedOutput(); err != nil {
		testcheck.Lacks(t, fmt.Sprintf("gpg can't make a key here: %v: %s", err, out))
	}
	repo := signedRepo(t)
	testcheck.Git(t, repo, "config", "commit.gpgsign", "true")
	testcheck.Git(t, repo, "config", "user.signingkey", "test@example.com")
	testcheck.Git(t, repo, "config", "gpg.program", gpg)
	if _, err := commitThere(t, repo, env); err != nil {
		t.Fatal(err)
	}
	show := exec.Command("git", "-C", repo, "log", "-1", "--format=%G?")
	show.Env = env
	out, err := show.Output()
	testcheck.NoErr(t, err)
	if got := strings.TrimSpace(string(out)); got != "G" && got != "U" { // U: good, its key not marked trusted
		t.Errorf("signature = %q", got)
	}
}

func TestCommitSignsWithSSH(t *testing.T) {
	keygen, err := exec.LookPath("ssh-keygen")
	if err != nil {
		testcheck.Lacks(t, "no ssh-keygen here")
	}
	key := filepath.Join(t.TempDir(), "key")
	if out, err := exec.Command(keygen, "-q", "-t", "ed25519", "-N", "", "-f", key).CombinedOutput(); err != nil {
		t.Fatalf("%v: %s", err, out)
	}
	repo := signedRepo(t)
	testcheck.Git(t, repo, "config", "commit.gpgsign", "true")
	testcheck.Git(t, repo, "config", "gpg.format", "ssh")
	testcheck.Git(t, repo, "config", "user.signingkey", key)
	if _, err := commitThere(t, repo, ownConfig()); err != nil {
		t.Fatal(err)
	}
	if got := testcheck.Git(t, repo, "cat-file", "commit", "HEAD"); !strings.Contains(got, "gpgsig -----BEGIN SSH SIGNATURE") {
		t.Errorf("no signature: %s", got)
	}
}

func TestCommitThatCantSignFails(t *testing.T) {
	repo := signedRepo(t)
	fails := filepath.Join(t.TempDir(), "gpg")
	testcheck.NoErr(t, os.WriteFile(fails, []byte("#!/bin/sh\necho 'no secret key' >&2\nexit 2\n"), 0o755))
	testcheck.Git(t, repo, "config", "commit.gpgsign", "true")
	testcheck.Git(t, repo, "config", "gpg.program", fails)
	_, err := commitThere(t, repo, ownConfig())
	if err == nil || !strings.Contains(err.Error(), "no secret key") {
		t.Fatalf("a signing failure: %v", err)
	}
	if got := testcheck.Git(t, repo, "rev-list", "--all", "--count"); got != "0" {
		t.Errorf("committed unsigned: %s commits", got)
	}
}

// A hook that writes as to a terminal (a spinner hiding the cursor, an
// OSC 8 link) leaves none of its escapes in the commit's error.
func TestLastSaidIsPlain(t *testing.T) {
	out := "\x1b[?25l\x1b[1;31mlint failed\x1b[0m: see \x1b]8;;https://example.com/x\x1b\\the rules\x1b]8;;\x1b\\\n\x1b[?25h"
	if got := lastSaid([]byte(out)); got != "lint failed: see the rules" {
		t.Errorf("%q", got)
	}
}
