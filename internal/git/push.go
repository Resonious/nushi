package git

import (
	"cmp"
	"context"
	"errors"
	"fmt"
	"os/exec"
	"regexp"
	"slices"
	"strconv"
	"strings"
	"time"

	"github.com/afrase/nushi/internal/procgroup"
	"github.com/afrase/nushi/internal/secrets"
)

// Pushing from Changes (ADR 0079's push amendment): the folder's branch
// alone, on the user's click, as the user's own git push.

// pushTimeout bounds a push: a pre-push hook may lint and test for
// minutes, but a credential prompt nobody answers mustn't hold it for ever.
// Ending the request ends it sooner.
const pushTimeout = 15 * time.Minute

// PushState says what Push would send from a folder: the commits its
// branch has that the remote's copy lacks, or that the remote has no copy
// of it yet. Refused says why Push won't (HEAD detached, no remote to
// pick, an upstream that is another branch or a local one), with both
// zero. Default says the branch is the remote's default one, which Push
// sends only when asked to by name (ErrDefaultBranch).
type PushState struct {
	Unpushed    int
	Unpublished bool
	Default     bool
	Refused     string
}

// ErrDefaultBranch is a push of the remote's default branch (main, say)
// that wasn't confirmed: the app asks first, since that branch is the one
// a team usually protects, and a click meant for a feature branch
// shouldn't land there unseen.
var ErrDefaultBranch = errors.New("this is the remote's default branch: confirm to push it")

// PushRefusedError is a push Nushi won't make, and why: the app's to show, the
// log's only that it was refused, as Why can name a branch or a remote.
type PushRefusedError struct{ Why string }

func (e *PushRefusedError) Error() string { return e.Why }

// Logged is the refusal as the daemon's log says it.
func (e *PushRefusedError) Logged() string { return "push refused" }

func refuse(format string, args ...any) error {
	return &PushRefusedError{Why: fmt.Sprintf(format, args...)}
}

// pushTarget is where Push sends folder's branch: the remote a plain git
// push sends it to, under its own name, and that remote's copy as last
// fetched (tracked, "" when there is none), setting the upstream when the
// branch has none.
type pushTarget struct {
	branch, remote, tracked string
	setUpstream, isDefault  bool
}

// target finds where Push sends folder's branch, or why it won't (a
// *PushRefusedError). It goes where the user's own git push would: to the
// branch's push remote (branch.<name>.pushRemote, else remote.pushDefault)
// when one is set apart from its upstream's (a fork's workflow), else to
// its upstream when that is a branch of the same name, else to the only
// remote or origin.
func target(ctx context.Context, folder string) (pushTarget, error) {
	branch := branchName(ctx, folder)
	if branch == "" {
		return pushTarget{}, refuse("HEAD is detached: there is no branch to push")
	}
	t := pushTarget{branch: branch}
	out, err := run(ctx, folder, "for-each-ref", "--format=%(upstream:remotename)%00%(upstream:remoteref)%00%(upstream)", "--", "refs/heads/"+branch)
	if err != nil {
		return pushTarget{}, err
	}
	f := strings.Split(strings.TrimSuffix(string(out), "\n"), "\x00")
	if len(f) != 3 {
		return pushTarget{}, errors.New("git for-each-ref: can't read the branch's upstream")
	}
	remote, ref, upstream := f[0], f[1], f[2]
	remotes, err := Remotes(ctx, folder)
	if err != nil {
		return pushTarget{}, err
	}
	names := make([]string, len(remotes))
	for i, r := range remotes {
		names[i] = r.Name
	}
	pushRemote, ownRefspec, err := pushConfig(ctx, folder, branch)
	if err != nil {
		return pushTarget{}, err
	}
	switch {
	case pushRemote != "" && pushRemote != remote:
		// The upstream is where it merges from, not where it goes.
		if !slices.Contains(names, pushRemote) {
			return pushTarget{}, refuse("the branch's push remote %s isn't one of the repository's remotes: push it in a terminal", pushRemote)
		}
		t.remote, upstream = pushRemote, ""
		t.setUpstream = remote == "" && ref == ""
	case remote == "" && ref == "":
		t.setUpstream = true
		switch {
		case len(names) == 1:
			t.remote = names[0]
		case slices.Contains(names, "origin"):
			t.remote = "origin"
		case len(names) == 0:
			return pushTarget{}, refuse("the repository has no remote to push to")
		default:
			return pushTarget{}, refuse("the branch has no upstream, and of the repository's remotes none is origin: push it in a terminal to pick one")
		}
	case remote == "." || !slices.Contains(names, remote):
		return pushTarget{}, refuse("the branch's upstream isn't on one of the repository's remotes: push it in a terminal")
	case ref != "refs/heads/"+branch:
		return pushTarget{}, refuse("the branch tracks %s/%s, a branch of another name: push it in a terminal", remote, strings.TrimPrefix(ref, "refs/heads/"))
	default:
		t.remote = remote
	}
	if ownRefspec[t.remote] {
		return pushTarget{}, refuse("%s has push refspecs of its own (remote.%s.push): push it in a terminal", t.remote, t.remote)
	}
	// The remote's copy as last fetched, if git has one.
	tracked := cmp.Or(upstream, "refs/remotes/"+t.remote+"/"+branch)
	if _, err := verify(ctx, folder, tracked); err == nil {
		t.tracked = tracked
	}
	t.isDefault = defaultBranch(ctx, folder, t.remote, branch)
	return t, nil
}

// pushConfig reads the settings that steer a plain git push of branch, in
// one git config: its push remote (branch.<name>.pushRemote, else
// remote.pushDefault; "" with neither) and the remotes that have push
// refspecs of their own (remote.<name>.push), which an explicit refspec
// would pass over. Only those keys are read.
func pushConfig(ctx context.Context, folder, branch string) (pushRemote string, ownRefspec map[string]bool, err error) {
	own := "branch." + branch + ".pushremote"
	pattern := `^(` + regexp.QuoteMeta(own) + `|remote\.pushdefault|remote\..*\.push)$`
	out, err := command(ctx, folder, nil, "config", "-z", "--get-regexp", pattern).Output()
	if exit, ok := errors.AsType[*exec.ExitError](err); ok && exit.ExitCode() == 1 && len(exit.Stderr) == 0 {
		return "", nil, nil // none set
	}
	if err != nil {
		return "", nil, fmt.Errorf("git config: %w", err)
	}
	var byBranch, byDefault string
	ownRefspec = map[string]bool{}
	for _, rec := range split(out) { // "key\nvalue", the last of a key winning as in git
		key, value, _ := strings.Cut(rec, "\n")
		switch {
		case key == own:
			byBranch = value
		case key == "remote.pushdefault":
			byDefault = value
		case strings.HasPrefix(key, "remote.") && strings.HasSuffix(key, ".push"):
			ownRefspec[strings.TrimSuffix(strings.TrimPrefix(key, "remote."), ".push")] = true
		}
	}
	return cmp.Or(byBranch, byDefault), ownRefspec, nil
}

// defaultBranch says whether branch is remote's default one: the branch
// its HEAD names as last fetched, or, when git doesn't know that (a remote
// added by hand, never cloned), main or master.
func defaultBranch(ctx context.Context, folder, remote, branch string) bool {
	if out, err := run(ctx, folder, "symbolic-ref", "-q", "refs/remotes/"+remote+"/HEAD"); err == nil {
		return strings.TrimSpace(string(out)) == "refs/remotes/"+remote+"/"+branch
	}
	return branch == "main" || branch == "master"
}

// PushStatus says what Push would send from folder, or why it won't. It
// reads git's own refs (no network): the remote's copy is as last fetched.
func PushStatus(ctx context.Context, folder string) (PushState, error) {
	t, err := target(ctx, folder)
	if r, ok := errors.AsType[*PushRefusedError](err); ok {
		return PushState{Refused: r.Why}, nil
	}
	if err != nil {
		return PushState{}, err
	}
	if t.tracked == "" {
		return PushState{Unpublished: true, Default: t.isDefault}, nil
	}
	out, err := run(ctx, folder, "rev-list", "--count", "HEAD", "--not", t.tracked, "--")
	if err != nil {
		return PushState{}, err
	}
	n, err := strconv.Atoi(strings.TrimSpace(string(out)))
	return PushState{Unpushed: n, Default: t.isDefault && n > 0}, err
}

// Push pushes folder's branch, and nothing else, as the user's own git
// push would, with environ, their shell's: their hooks run (pre-push) and
// their credential helper answers. It goes where target says, setting the
// upstream when there is none. Never a force, never tags or another
// branch or a submodule's, never a detached HEAD; a push the remote
// refuses (not a fast-forward) fails with git's words. With shown, the
// branch the user saw, it refuses when another is checked out now. The
// remote's default branch goes only with toDefault, the user's confirm,
// else ErrDefaultBranch. It returns the branch and the remote.
func Push(ctx context.Context, folder string, environ []string, shown string, toDefault bool) (branch, remote string, err error) {
	t, err := target(ctx, folder)
	if err != nil {
		return "", "", err
	}
	if shown != "" && t.branch != shown {
		return "", "", refuse("the folder has %s checked out now, not %s: look again", t.branch, shown)
	}
	if t.isDefault && !toDefault {
		return "", "", ErrDefaultBranch
	}
	asked := ctx
	ctx, cancel := context.WithTimeout(ctx, pushTimeout)
	defer cancel()
	ref := "refs/heads/" + t.branch
	args := []string{"-c", "core.fsmonitor=false", "-C", folder, "push", "--no-follow-tags", "--no-recurse-submodules"}
	if t.setUpstream {
		args = append(args, "--set-upstream")
	}
	cmd := exec.CommandContext(ctx, "git", append(args, "--", t.remote, ref+":"+ref)...)
	cmd.Env = append(slices.Clone(environ), "GIT_NO_LAZY_FETCH=1", "GIT_TERMINAL_PROMPT=0")
	var said capped
	cmd.Stdout, cmd.Stderr = &said, &said
	procgroup.Bound(cmd)
	// exec.ErrWaitDelay: git exited 0, and an ssh master it started
	// (ControlPersist) still held its output a second later.
	if err := cmd.Run(); err != nil && !errors.Is(err, exec.ErrWaitDelay) {
		if asked.Err() != nil {
			return "", "", asked.Err()
		}
		if ctx.Err() != nil {
			return "", "", fmt.Errorf("git push gave up after %s: a hook or a credential prompt took too long", pushTimeout)
		}
		return "", "", &PushError{Said: secrets.Mask(cmp.Or(lastSaid(said.b), err.Error()), "[hidden]", nil)}
	}
	return t.branch, t.remote, nil
}

// PushError is a push that failed, with the end of what it printed (a
// hook's output, the remote's refusal): the app's to show, never the
// log's, as CommitError's.
type PushError struct{ Said string }

func (e *PushError) Error() string { return "git push: " + e.Said }

// Logged is the failure as the daemon's log says it.
func (e *PushError) Logged() string { return "git push failed" }
