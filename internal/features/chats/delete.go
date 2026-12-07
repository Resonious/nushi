package chats

import (
	"cmp"
	"context"
	"errors"
	"fmt"
	"os"
	"path/filepath"
	"slices"
	"strings"

	acp "github.com/afrase/acp-go/unstable"

	"github.com/afrase/nushi/internal/model"
	"github.com/afrase/nushi/internal/realpath"
)

// DeletePlan is what deleting a chat removes, besides Nushi's record of it.
type DeletePlan struct {
	Sessions []model.AgentSession // the agent's sessions the chat had, oldest first
	History  bool                 // the agent deletes its history of them (ACP session/delete)
	// CantStart says the history stays because the agent couldn't start
	// to delete it, not because it has no way to.
	CantStart bool
	Scratch   string // the chat's scratch folder, if it still has one
	// Worktrees are the chat's worktree, if it has one, then those it moved
	// out of.
	Worktrees []WorktreePlan
}

// WorktreePlan is one of a chat's worktrees: State says what removing it
// and its branch would lose, unless StateErr says why that can't be told.
// Others are the other chats (not archived) working in it, by title:
// while there are any, Delete refuses to remove it.
type WorktreePlan struct {
	Worktree model.Worktree
	State    model.WorktreeState
	StateErr error
	Others   []string
}

// DeleteOptions say what to do with a deleted chat's worktrees and their
// branches, by the worktree's path; the rest stay.
type DeleteOptions map[string]WorktreeOptions

// WorktreeOptions say what to do with a worktree and its branch. Removing a
// worktree with changes, or deleting a branch with commits its base doesn't
// have, needs the matching Force.
type WorktreeOptions struct {
	RemoveWorktree, ForceWorktree bool
	DeleteBranch, ForceBranch     bool
}

// PlanDelete says what Delete would remove. The first time, it starts the
// agent to learn whether it can delete its history (probeDeletes). A plan
// that says the history stays is remembered for the chat's Delete.
func (s *Service) PlanDelete(ctx context.Context, chatID string) (DeletePlan, error) {
	c, err := s.listed(chatID)
	if err != nil {
		return DeletePlan{}, err
	}
	p, err := s.plan(ctx, c, true)
	if err == nil {
		c.mu.Lock()
		c.historyStays = !p.History
		c.mu.Unlock()
	}
	return p, err
}

// plan says what deleting c removes; without probe, its history only goes
// when the agent is known to delete it.
func (s *Service) plan(ctx context.Context, c *chat, probe bool) (DeletePlan, error) {
	c.mu.Lock()
	sess := c.record
	c.mu.Unlock()
	p := DeletePlan{Sessions: append(slices.Clone(sess.Earlier), model.AgentSession{ID: sess.SessionID, Folder: sess.Folder})}
	// Only the folder Nushi made for the chat, never one the user picked,
	// nor one a fork of the chat works in (ADR 0067).
	if dir := filepath.Join(s.scratch, c.id); !s.othersWorkIn(c, dir) {
		if fi, err := os.Lstat(dir); err == nil && fi.IsDir() {
			p.Scratch = dir
		}
	}
	for _, wt := range made(sess) {
		st, stErr := s.worktrees.Inspect(ctx, wt)
		others, err := s.othersIn(c, wt.Path)
		if err != nil {
			return DeletePlan{}, err
		}
		p.Worktrees = append(p.Worktrees, WorktreePlan{wt, st, stErr, others})
	}
	s.mu.Lock()
	known := c.kind.deletes
	s.mu.Unlock()
	switch {
	case known != nil:
		p.History = *known
	case probe:
		p.History, p.CantStart = s.probeDeletes(ctx, c)
	}
	return p, nil
}

// probeDeletes starts the chat's agent to learn whether it deletes its
// history. One that can't start now (not installed, or a version too old)
// doesn't: its history stays, as the dialog then says, and the chat can
// still be deleted. Nothing is remembered of a failed start, so
// the next plan asks again. cantStart says it didn't start.
func (s *Service) probeDeletes(ctx context.Context, c *chat) (deletes, cantStart bool) {
	if err := c.kind.ready(); err != nil {
		c.log().Info("the agent can't start to delete its history; it stays", "err", err)
		return false, true
	}
	agent, deletes, err := s.startDeleter(ctx, c)
	if err != nil {
		c.log().Warn("the agent didn't start to delete its history; it stays", "err", err)
		return false, true
	}
	_ = agent.Close() // its process is gone either way
	return deletes, false
}

// othersWorkIn says whether a chat but c, archived or not, has its folder
// in dir; when the chats can't be read, that one might.
func (s *Service) othersWorkIn(c *chat, dir string) bool {
	stored, err := s.sessions.Sessions()
	return err != nil || slices.ContainsFunc(stored, func(sess model.ChatRecord) bool { return sess.ID != c.id && realpath.Within(sess.Folder, dir) })
}

// startDeleter starts the chat's agent with no session, to delete sessions
// with, and remembers whether it can.
func (s *Service) startDeleter(ctx context.Context, c *chat) (Agent, bool, error) {
	agent, init, err := initialize(ctx, c.kind, c, c.log().With("for", "deleting"))
	if err != nil {
		return nil, false, err
	}
	deletes := init.AgentCapabilities != nil && init.AgentCapabilities.SessionCapabilities != nil &&
		init.AgentCapabilities.SessionCapabilities.Delete != nil
	s.mu.Lock()
	c.kind.deletes = &deletes
	s.mu.Unlock()
	return agent, deletes, nil
}

// Delete deletes a chat: its agent stops, its worktrees and branches go
// as opts say, the agent deletes its history of each of the chat's sessions
// (when it can), the chat's scratch folder goes, then Nushi's record of
// it, then its transcript's copy. If the worktree, the agent's history or
// the record can't go, the chat stays, its copy with it.
// Removing a worktree another chat works in is refused. Once checked, it
// goes on when the request is gone (detached). When the chat's last plan
// said its history stays, the dialog told the user so, and it stays even if
// the agent could start by now; a Delete with no plan before it probes.
//
//nolint:contextcheck // a deletion shouldn't stop halfway because the app went away
func (s *Service) Delete(ctx context.Context, chatID string, opts DeleteOptions) error {
	c, err := s.listed(chatID)
	if err != nil {
		return err
	}
	c.mu.Lock()
	stays := c.historyStays
	c.mu.Unlock()
	p, err := s.plan(ctx, c, !stays)
	if err != nil {
		return err
	}
	if stays {
		p.History = false
	}
	if err := othersInWorktrees(p.Worktrees, opts); err != nil {
		return err
	}
	ctx, ended := detached(ctx)
	defer ended("deleting a chat")
	if c, err = s.halt(chatID); err != nil {
		return err
	}
	// Every worktree is checked, its agent stopped, before any goes: a
	// refusal leaves them all.
	states := make([]model.WorktreeState, len(p.Worktrees))
	for i, wt := range p.Worktrees {
		if err == nil {
			states[i], err = s.checkRemoval(ctx, wt.Worktree, opts[wt.Worktree.Path])
		}
	}
	// The chat's terminals end before their folders go, not after.
	if err == nil && s.terminals != nil && slices.ContainsFunc(p.Worktrees, func(w WorktreePlan) bool { return opts[w.Worktree.Path].RemoveWorktree }) {
		s.terminals.CloseChat(chatID)
	}
	for i, wt := range p.Worktrees {
		if err == nil {
			err = s.deleteWorktree(ctx, wt.Worktree, states[i], opts[wt.Worktree.Path])
		}
	}
	if err == nil && p.History {
		c.mu.Lock()
		ids, gone := slices.Clone(c.record.Throwaway), c.sessionGone
		c.mu.Unlock()
		for i, sess := range p.Sessions {
			if !gone || i < len(p.Sessions)-1 { // a session the agent deleted has nothing left to delete
				ids = append(ids, sess.ID)
			}
		}
		err = s.deleteHistory(ctx, c, ids)
	}
	if err == nil && p.Scratch != "" {
		err = os.RemoveAll(p.Scratch)
	}
	if err == nil {
		err = s.removeUploads(c.id)
	}
	if err == nil {
		err = s.forget(c)
	}
	if err != nil {
		c.mu.Lock()
		c.unhaltLocked() // it may reopen
		c.mu.Unlock()
		return err
	}
	c.log().Info("chat deleted", "history", p.History, "worktrees", len(p.Worktrees), "scratch", p.Scratch != "")
	// The copy goes last, once the chat is gone: a chat that stayed would
	// hold items it let go, and images by reference (ADR 0105), from a copy
	// that's gone. One that can't go is left for Settings to list and clear.
	if s.copies != nil {
		if err := s.copies.Delete(c.id); err != nil {
			return fmt.Errorf("the chat is deleted, but not its transcript's copy (Settings › Chat history lists it): %w", err)
		}
	}
	return nil
}

// othersInWorktrees refuses removing a worktree another chat works in, as
// RemoveWorktree does: it would take that chat's folder.
func othersInWorktrees(wts []WorktreePlan, opts DeleteOptions) error {
	for _, wt := range wts {
		if opts[wt.Worktree.Path].RemoveWorktree && len(wt.Others) > 0 {
			return fmt.Errorf("“%s” works in %s too: delete the chat without removing the worktree", strings.Join(wt.Others, "”, “"), wt.Worktree.Path)
		}
	}
	return nil
}

// deleteHistory has a new agent delete its history of sessions. When it
// won't start, what Nushi knew of its deleting is forgotten, so the next
// plan asks again and, if it still won't start, says the history stays.
func (s *Service) deleteHistory(ctx context.Context, c *chat, sessions []string) error {
	agent, deletes, err := s.startDeleter(ctx, c)
	if err != nil {
		s.mu.Lock()
		c.kind.deletes = nil
		s.mu.Unlock()
		name := cmp.Or(c.kind.Title, c.kind.Name)
		return fmt.Errorf("%s didn't start to delete its history, so the chat stays (Delete again deletes it, leaving the history if %s still won't start): %w", name, name, err)
	}
	defer agent.Close() //nolint:errcheck // a deleter, stopped when done
	if !deletes {
		return errors.New("the agent can't delete its history")
	}
	for _, sess := range sessions {
		if _, err := agent.DeleteSession(ctx, &acp.DeleteSessionRequest{SessionID: acp.SessionID(sess)}); err != nil {
			return err
		}
	}
	return nil
}
