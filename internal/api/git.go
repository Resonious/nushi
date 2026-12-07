package api

import (
	"cmp"
	"context"
	"errors"
	"fmt"
	"path/filepath"
	"slices"
	"strings"

	"connectrpc.com/connect"

	nushiv1 "github.com/afrase/nushi/internal/gen/nushi/v1"
	"github.com/afrase/nushi/internal/git"
	"github.com/afrase/nushi/internal/model"
)

// The handlers that read a folder with git, and the two that write it
// (ADR 0079).

// absolute refuses a folder that isn't an absolute path.
func absolute(folder string) error {
	if !filepath.IsAbs(folder) {
		return connect.NewError(connect.CodeInvalidArgument, fmt.Errorf("%q is not an absolute path", folder))
	}
	return nil
}

func (s *server) ListFiles(ctx context.Context, req *connect.Request[nushiv1.ListFilesRequest]) (*connect.Response[nushiv1.ListFilesResponse], error) {
	if err := absolute(req.Msg.Folder); err != nil {
		return nil, err
	}
	paths, err := git.Files(ctx, req.Msg.Folder, 20000)
	if err != nil {
		return nil, refused(err)
	}
	return connect.NewResponse(&nushiv1.ListFilesResponse{Paths: sendablePaths(paths)}), nil
}

func (s *server) GetDiff(ctx context.Context, req *connect.Request[nushiv1.GetDiffRequest]) (*connect.Response[nushiv1.GetDiffResponse], error) {
	if err := absolute(req.Msg.Folder); err != nil {
		return nil, err
	}
	if p := req.Msg.Path; p != "" && !filepath.IsLocal(p) {
		return nil, invalid(fmt.Errorf("%q is not a path inside the folder", p))
	}
	span := git.Span{Base: req.Msg.Base, Commit: req.Msg.Commit, Since: req.Msg.Since, After: req.Msg.After, Path: req.Msg.Path}
	resp := &nushiv1.GetDiffResponse{}
	if req.Msg.Names {
		if span != (git.Span{Base: span.Base}) {
			return nil, invalid(errors.New("names lists a base's changes alone"))
		}
		changes, err := git.Changed(ctx, req.Msg.Folder, span.Base)
		if err != nil {
			return nil, refused(err)
		}
		for _, c := range changes {
			if sendable(c.Path, c.OldPath) {
				resp.Files = append(resp.Files, fileChangeProto(c))
			}
		}
		return connect.NewResponse(resp), nil
	}
	if span == (git.Span{}) {
		// Read before the files: a file staged between the two then moves
		// the index, and the commit is refused rather than taking it unseen.
		var err error
		if resp.Index, err = git.IndexState(ctx, req.Msg.Folder); err != nil {
			return nil, refused(err)
		}
	}
	changes, err := git.Changes(ctx, req.Msg.Folder, span)
	if err != nil {
		return nil, refused(err)
	}
	for _, c := range changes {
		if sendable(c.Path, c.OldPath) { // its text is read by its path
			resp.Files = append(resp.Files, fileChangeProto(c))
		}
	}
	return connect.NewResponse(resp), nil
}

func (s *server) StageFiles(ctx context.Context, req *connect.Request[nushiv1.StageFilesRequest]) (*connect.Response[nushiv1.StageFilesResponse], error) {
	if err := absolute(req.Msg.Folder); err != nil {
		return nil, err
	}
	if len(req.Msg.Paths) == 0 {
		return nil, invalid(errors.New("no files"))
	}
	if err := git.Stage(ctx, req.Msg.Folder, req.Msg.Paths, req.Msg.Staged); err != nil {
		return nil, refused(err)
	}
	return connect.NewResponse(&nushiv1.StageFilesResponse{}), nil
}

func (s *server) GetHunks(ctx context.Context, req *connect.Request[nushiv1.GetHunksRequest]) (*connect.Response[nushiv1.GetHunksResponse], error) {
	if err := absolute(req.Msg.Folder); err != nil {
		return nil, err
	}
	staged, ok, err := git.HunkStates(ctx, req.Msg.Folder, req.Msg.Path, req.Msg.Hunks, blocksOf(req.Msg.Blocks))
	if err != nil {
		return nil, hunksErr(err)
	}
	return connect.NewResponse(&nushiv1.GetHunksResponse{Staged: staged, WholeOnly: !ok}), nil
}

func (s *server) StageHunks(ctx context.Context, req *connect.Request[nushiv1.StageHunksRequest]) (*connect.Response[nushiv1.StageHunksResponse], error) {
	if err := absolute(req.Msg.Folder); err != nil {
		return nil, err
	}
	pressed := make([]int, len(req.Msg.Pressed))
	for i, k := range req.Msg.Pressed {
		pressed[i] = int(k)
	}
	staged, err := git.StageHunks(ctx, req.Msg.Folder, req.Msg.Path, req.Msg.Hunks, blocksOf(req.Msg.Blocks), pressed, req.Msg.Staged)
	if err != nil {
		return nil, hunksErr(err)
	}
	return connect.NewResponse(&nushiv1.StageHunksResponse{Staged: staged}), nil
}

func (s *server) PushBranch(ctx context.Context, req *connect.Request[nushiv1.PushBranchRequest]) (*connect.Response[nushiv1.PushBranchResponse], error) {
	if err := absolute(req.Msg.Folder); err != nil {
		return nil, err
	}
	branch, remote, err := git.Push(ctx, req.Msg.Folder, s.Agents.Environ(), req.Msg.Branch, req.Msg.ToDefault)
	if errors.Is(err, git.ErrDefaultBranch) {
		return nil, because(connect.NewError(connect.CodeFailedPrecondition, err), ReasonDefaultBranch)
	}
	if err != nil {
		return nil, waitErr(ctx, err)
	}
	if req.Msg.ChatId != "" {
		if err := s.Chats.Pushed(req.Msg.ChatId, req.Msg.Folder, branch); err != nil {
			return nil, refused(fmt.Errorf("pushed, but not taken as the chat's: %w", err))
		}
	}
	return connect.NewResponse(&nushiv1.PushBranchResponse{Branch: branch, Remote: remote}), nil
}

// blocksOf is a request's change blocks.
func blocksOf(blocks []*nushiv1.ChangeBlock) []git.Block {
	out := make([]git.Block, len(blocks))
	for i, b := range blocks {
		out[i] = git.Block{OldStart: int(b.OldStart), OldEnd: int(b.OldEnd), NewStart: int(b.NewStart), NewEnd: int(b.NewEnd)}
	}
	return out
}

// hunksErr is a block request's failure: a file that moved since it was
// shown carries ReasonFileMoved, for the app to look again.
func hunksErr(err error) error {
	switch {
	case errors.Is(err, git.ErrFileMoved):
		return because(connect.NewError(connect.CodeFailedPrecondition, err), ReasonFileMoved)
	case errors.Is(err, git.ErrBlocksDontFit):
		return invalid(err)
	}
	return refused(err)
}

func (s *server) WriteCommitMessage(ctx context.Context, req *connect.Request[nushiv1.WriteCommitMessageRequest]) (*connect.Response[nushiv1.WriteCommitMessageResponse], error) {
	message, err := s.Chats.CommitMessage(ctx, req.Msg.ChatId, git.StagedDiff)
	if err != nil {
		return nil, refused(err)
	}
	return connect.NewResponse(&nushiv1.WriteCommitMessageResponse{Message: message}), nil
}

// maxCommitMessage is what a commit's message may be, as a merge's.
const maxCommitMessage = 64 << 10

func (s *server) CommitStaged(ctx context.Context, req *connect.Request[nushiv1.CommitStagedRequest]) (*connect.Response[nushiv1.CommitStagedResponse], error) {
	if err := absolute(req.Msg.Folder); err != nil {
		return nil, err
	}
	switch m := req.Msg.Message; {
	case strings.TrimSpace(m) == "":
		return nil, invalid(errors.New("a commit needs a message"))
	case len(m) > maxCommitMessage:
		return nil, invalid(errors.New("the commit's message is too long"))
	}
	short, err := git.CommitStaged(ctx, req.Msg.Folder, req.Msg.Message, req.Msg.Index, s.Agents.Environ())
	if err != nil {
		return nil, refused(err)
	}
	return connect.NewResponse(&nushiv1.CommitStagedResponse{Short: short}), nil
}

func (s *server) GetFile(_ context.Context, req *connect.Request[nushiv1.GetFileRequest]) (*connect.Response[nushiv1.GetFileResponse], error) {
	if err := absolute(req.Msg.Folder); err != nil {
		return nil, err
	}
	c, err := git.File(req.Msg.Folder, req.Msg.Path)
	if err != nil {
		return nil, refused(err)
	}
	return connect.NewResponse(&nushiv1.GetFileResponse{File: fileChangeProto(c)}), nil
}

func (s *server) GetBlame(ctx context.Context, req *connect.Request[nushiv1.GetBlameRequest]) (*connect.Response[nushiv1.GetBlameResponse], error) {
	if err := absolute(req.Msg.Folder); err != nil {
		return nil, err
	}
	if !filepath.IsLocal(req.Msg.Path) {
		return nil, invalid(fmt.Errorf("%q is not a path inside the folder", req.Msg.Path))
	}
	b, err := git.Blame(ctx, req.Msg.Folder, req.Msg.Path)
	if err != nil {
		return nil, refused(err)
	}
	resp := &nushiv1.GetBlameResponse{NoneReason: b.None}
	for _, r := range b.Runs {
		resp.Runs = append(resp.Runs, &nushiv1.BlameRun{Start: int32(r.Start), Count: int32(r.Count), Commit: r.Commit,
			Author: r.Author, AuthorUnixSeconds: r.Time, Subject: r.Subject})
	}
	return connect.NewResponse(resp), nil
}

func fileChangeProto(c model.FileChange) *nushiv1.FileChange {
	return &nushiv1.FileChange{Path: c.Path, Status: c.Status, OldText: c.Old, NewText: c.New, Skipped: c.Skipped,
		OldPath: c.OldPath, Added: int32(c.Added), Removed: int32(c.Removed), Staged: c.Staged, Hunks: c.Hunks}
}

func (s *server) GetRelatedWorktrees(ctx context.Context, req *connect.Request[nushiv1.GetRelatedWorktreesRequest]) (*connect.Response[nushiv1.GetRelatedWorktreesResponse], error) {
	list, err := s.Chats.RelatedWorktrees(ctx, req.Msg.ChatId)
	if err != nil {
		return nil, refused(err)
	}
	return connect.NewResponse(&nushiv1.GetRelatedWorktreesResponse{Worktrees: relatedProto(list)}), nil
}

func relatedProto(list []model.RelatedWorktree) []*nushiv1.RelatedWorktree {
	out := make([]*nushiv1.RelatedWorktree, 0, len(list))
	for _, r := range list {
		out = append(out, &nushiv1.RelatedWorktree{Path: r.Path, Branch: r.Branch, BaseCommit: r.BaseCommit,
			LastHead: r.LastHead, CallId: r.CallID, State: string(r.State), Merged: r.Merged, PullMerged: r.PullMerged, RunId: r.RunID})
	}
	return out
}

func (s *server) GetRelatedWorktreeStats(ctx context.Context, req *connect.Request[nushiv1.GetRelatedWorktreeStatsRequest]) (*connect.Response[nushiv1.GetRelatedWorktreeStatsResponse], error) {
	folder, list, err := s.Chats.KnownRelated(req.Msg.ChatId)
	if err != nil {
		return nil, refused(err)
	}
	resp := &nushiv1.GetRelatedWorktreeStatsResponse{}
	for _, r := range list { // in the list's order, which the app pairs a path's records by
		if slices.Contains(req.Msg.Paths, r.Path) {
			resp.Stats = append(resp.Stats, relatedStats(ctx, folder, r))
		}
	}
	return connect.NewResponse(resp), nil
}

// relatedStats counts a related worktree's work. This runs with no click
// behind it, so nothing here may run a filter: a present worktree is
// counted as git.Status counts a folder, and a removed one (or one whose
// folder went since the last look) from its commits alone, in the chat's
// folder. What can't be counted stays zero.
func relatedStats(ctx context.Context, folder string, r model.RelatedWorktree) *nushiv1.RelatedWorktreeStats {
	out := &nushiv1.RelatedWorktreeStats{Path: r.Path}
	fill := func(st model.FolderStatus) {
		out.Files, out.Added, out.Removed = int32(st.Files), int32(st.Added), int32(st.Removed)
	}
	if r.State == model.RelatedPresent {
		if st, err := git.WorkSince(ctx, r.Path, r.BaseCommit); err == nil {
			fill(st)
			if git.ObjectID(r.BaseCommit) {
				if n, err := git.Ahead(ctx, r.Path, r.BaseCommit, ""); err == nil {
					out.Ahead = int32(n)
				}
			}
			return out
		}
	}
	if !git.ObjectID(r.LastHead) || !git.HasCommit(ctx, folder, r.LastHead) {
		out.CommitsGone = r.State != model.RelatedPresent
		return out
	}
	if !git.ObjectID(r.BaseCommit) {
		return out
	}
	if st, err := git.Between(ctx, folder, r.BaseCommit, r.LastHead); err == nil {
		fill(st)
	}
	if n, err := git.Ahead(ctx, folder, r.BaseCommit, r.LastHead); err == nil {
		out.Ahead = int32(n)
	}
	return out
}

func (s *server) GetFolderStatus(ctx context.Context, req *connect.Request[nushiv1.GetFolderStatusRequest]) (*connect.Response[nushiv1.GetFolderStatusResponse], error) {
	if err := absolute(req.Msg.Folder); err != nil {
		return nil, err
	}
	st, err := git.Status(ctx, req.Msg.Folder, req.Msg.Base)
	if errors.Is(err, git.ErrNotRepository) || errors.Is(err, git.ErrGone) {
		return connect.NewResponse(&nushiv1.GetFolderStatusResponse{Gone: errors.Is(err, git.ErrGone)}), nil
	}
	if err != nil {
		return nil, refused(err)
	}
	resp := &nushiv1.GetFolderStatusResponse{Git: true, Branch: st.Branch,
		Files: int32(st.Files), Added: int32(st.Added), Removed: int32(st.Removed)}
	if base := git.DefaultBase(ctx, req.Msg.Folder); sendable(base) { // the client asks for it by name
		resp.DefaultBase = base
	}
	if base := cmp.Or(req.Msg.Base, resp.DefaultBase); base != "" {
		ahead, err := git.Ahead(ctx, req.Msg.Folder, base, "")
		if err != nil {
			return nil, refused(err)
		}
		resp.Ahead = int32(ahead)
	}
	if push, err := git.PushStatus(ctx, req.Msg.Folder); err == nil { // a count that fails shows nothing to push
		resp.Unpushed, resp.Unpublished, resp.PushDefault, resp.PushRefused = int32(push.Unpushed), push.Unpublished, push.Default, push.Refused
	}
	return connect.NewResponse(resp), nil
}

func (s *server) ListCommits(ctx context.Context, req *connect.Request[nushiv1.ListCommitsRequest]) (*connect.Response[nushiv1.ListCommitsResponse], error) {
	if err := absolute(req.Msg.Folder); err != nil {
		return nil, err
	}
	limit := 500
	if req.Msg.Base == "" {
		limit = 50
	}
	commits, err := git.Commits(ctx, req.Msg.Folder, req.Msg.Base, req.Msg.Head, limit)
	if err != nil {
		return nil, refused(err)
	}
	resp := &nushiv1.ListCommitsResponse{}
	for _, c := range commits {
		resp.Commits = append(resp.Commits, &nushiv1.Commit{Hash: c.Hash, Short: c.Short, Subject: c.Subject,
			UnixSeconds: c.Time, Added: int32(c.Added), Removed: int32(c.Removed)})
	}
	return connect.NewResponse(resp), nil
}

func (s *server) ListBranches(ctx context.Context, req *connect.Request[nushiv1.ListBranchesRequest]) (*connect.Response[nushiv1.ListBranchesResponse], error) {
	if err := absolute(req.Msg.Folder); err != nil {
		return nil, err
	}
	branches, err := git.Branches(ctx, req.Msg.Folder, 500)
	if err != nil {
		return nil, refused(err)
	}
	wts, err := git.Worktrees{}.List(ctx, req.Msg.Folder)
	if err != nil {
		return nil, refused(err)
	}
	resp := &nushiv1.ListBranchesResponse{}
	// The client picks one of these and asks for it by name.
	for _, b := range branches {
		if sendable(b.Name, b.Worktree) {
			resp.Branches = append(resp.Branches, &nushiv1.GitBranch{Name: b.Name, UnixSeconds: b.Time, Worktree: b.Worktree})
		}
	}
	for _, w := range wts {
		if sendable(w.Path, w.Branch) {
			resp.Worktrees = append(resp.Worktrees, &nushiv1.GitWorktree{Path: w.Path, Branch: w.Branch, Main: w.Main, Locked: w.Locked, Current: w.Current})
		}
	}
	return connect.NewResponse(resp), nil
}
