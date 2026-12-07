package chats

import (
	"cmp"
	"context"
	"errors"
	"fmt"
	"io/fs"
	"maps"
	"os"
	"slices"
	"time"

	"github.com/afrase/nushi/internal/model"
)

// lookup returns a chat, open or stored, without reopening it, its items
// read back from its copy if they were let go (letgo.go). The copy is read
// with only the chat locked: who finds it meanwhile waits for its
// transcript, the other chats don't.
func (s *Service) lookup(id string) (*chat, error) {
	c, err := s.find(id)
	if err != nil {
		return nil, err
	}
	c.mu.Lock()
	defer c.mu.Unlock()
	c.itemsBackLocked()
	return c, nil
}

// find returns a chat, open or stored, without reopening it or reading its
// items back: for what reads only its record, or reads its items from the
// copy while they're let go. A stored one's transcript is its copy, as
// read back, until something needs it whole.
func (s *Service) find(id string) (*chat, error) {
	s.mu.Lock()
	c := s.chats[id]
	s.mu.Unlock()
	if c != nil {
		return c, nil
	}
	// Whether the copy is there is asked without the service's lock: the
	// copies store may be busy with another chat's long copy, and every
	// call of the service would wait. The record is read under it, so a
	// chat deleted meanwhile is no chat rather than one brought back.
	copied := s.copies != nil && s.copiesOn() && s.copies.Has(id)
	s.mu.Lock()
	defer s.mu.Unlock()
	if c := s.chats[id]; c != nil { // found by another lookup meanwhile
		return c, nil
	}
	sess, k, err := s.storedSession(id)
	if err != nil {
		return nil, err
	}
	c = s.newChat(k)
	c.id, c.sid, c.record, c.issue = id, sess.SessionID, sess, sess.Issue
	c.ultracode.Store(sess.Ultracode)
	c.inCopy = c.copies != nil
	c.lastTurnBack()
	if c.asleep = s.dormant(sess, k, copied); c.asleep {
		c.logLocked().Info("chat asleep", "why", "unused before the daemon started")
	}
	s.chats[id] = c
	return c, nil
}

// wakeWindow is how long before the daemon started a chat may have been
// used for showing it to reopen it: the chat the user was in the middle
// of is ready when they come back.
const wakeWindow = time.Hour

// dormant says a stored chat found for the first time since the daemon
// started stays asleep, as a slept one does, until something needs its
// agent: one shown to look something up isn't woken. That is a chat not
// archived, last used (a message or a turn's end: Updated) longer before
// the daemon started than wakeWindow, or than the time chats idle before
// they sleep if that is shorter (it would have been asleep), and whose
// transcript its copy holds (copied), so it shows without its agent's
// replay. One with no copy reopens when shown, as one of an agent that
// can't reopen sessions does. The start, not now, is what it's measured from: a chat
// doesn't turn old because the user came back late.
func (s *Service) dormant(sess model.ChatRecord, k *kind, copied bool) bool {
	window := wakeWindow
	if after := s.SleepAfter(); after > 0 {
		window = min(window, after)
	}
	return !sess.Archived && !k.noLoad.Load() && sess.Updated.Before(s.begun.Add(-window)) && copied
}

// openChats is the chats open now, side chats among them.
func (s *Service) openChats() []*chat {
	s.mu.Lock()
	defer s.mu.Unlock()
	return slices.Collect(maps.Values(s.chats))
}

// register adds a chat just made to the service, then stores it: in that
// order, as a chat found by id must be this one (its record's event can
// bring the app to look it up). A chat whose session is still being put
// back on its picks (reapply) is registered before that, and busy.
func (s *Service) register(c *chat) {
	s.mu.Lock()
	s.chats[c.id] = c
	s.mu.Unlock()
	c.mu.Lock()
	defer c.mu.Unlock()
	c.storeLocked()
}

// storedSession is a stored chat's session, as its chat starts with it,
// and its agent's kind.
func (s *Service) storedSession(id string) (model.ChatRecord, *kind, error) {
	stored, err := s.sessions.Sessions()
	if err != nil {
		return model.ChatRecord{}, nil, err
	}
	i := slices.IndexFunc(stored, func(sess model.ChatRecord) bool { return sess.ID == id })
	if i < 0 {
		return model.ChatRecord{}, nil, fmt.Errorf("no chat %q", id)
	}
	k, err := s.kindOf(stored[i].Agent)
	if err != nil {
		return model.ChatRecord{}, nil, err
	}
	sess := stored[i]
	sess.Scratch = s.isScratch(sess.Folder)
	sess.RelatedWorktrees = sendable(id, sess.RelatedWorktrees)
	toldBefore(&sess)
	return sess, k, nil
}

// open returns a chat, its items perhaps still let go (find). A stored
// chat whose agent isn't running (the daemon restarted, or the chat was
// unarchived) is reopened in the background through session/load; it is
// busy until its history has been replayed. An archived chat stays as it
// is.
func (s *Service) open(id string) (*chat, error) {
	c, err := s.find(id)
	if err != nil {
		return nil, err
	}
	c.mu.Lock()
	defer c.mu.Unlock()
	s.reopenLocked(c)
	return c, nil
}

// reopenLocked reopens a chat whose agent isn't running (never reopened,
// the last try failed, or the agent quit), unless it is archived, going or
// asleep.
func (s *Service) reopenLocked(c *chat) {
	if !c.busyLocked() {
		s.beginReopenLocked(c)
	}
}

// beginReopenLocked starts the reopen when the chat may reopen, and says
// whether it did: its op becomes opReopen. A Move whose session must be
// replayed hands its own op to it, so the chat never shows idle between.
func (s *Service) beginReopenLocked(c *chat) bool {
	if c.agent == nil && !c.record.Archived && !c.halting && c.folder == "" && c.parent == nil && !c.reopenFailed && !c.asleep && !c.sessionGone &&
		s.later(func() { s.resume(c) }) { // it waits for this lock, so the op is set first
		c.beginOpLocked(opReopen)
		c.statusChangedLocked()
		return true
	}
	return false
}

// chat returns an open chat to work with, its items held: not an archived
// one.
func (s *Service) chat(id string) (*chat, error) {
	c, err := s.unopened(id)
	if err != nil {
		return nil, err
	}
	c.mu.Lock()
	defer c.mu.Unlock()
	s.reopenLocked(c)
	return c, nil
}

// unopened is chat without the reopen, for a caller that reopens the chat
// under the lock it then holds (prompt): begun here, the reopen could end
// before that lock is taken, and the caller would see the new session's
// answer (no images) where it expects a reopen under way.
func (s *Service) unopened(id string) (*chat, error) {
	c, err := s.find(id)
	if err != nil {
		return nil, err
	}
	c.mu.Lock()
	defer c.mu.Unlock()
	if c.record.Archived || c.halting {
		return nil, c.closedLocked()
	}
	c.itemsBackLocked()
	return c, nil
}

// reopenTimeout bounds a reopen: an agent that never answers (a stalled
// npx, an MCP server that hangs) mustn't leave the chat reopening for good.
const reopenTimeout = 2 * time.Minute

// resume reopens the chat (load) on its own, as work Close waits for
// (later): every request waiting on the chat waits for it. It ends with
// the service's life, at once, and says nothing then (ending).
//
//nolint:contextcheck // a reopen runs on the service's life, not a request's: every request waiting on the chat waits for it
func (s *Service) resume(c *chat) {
	ctx, cancel := context.WithTimeout(s.ctx, reopenTimeout)
	defer cancel()
	start := time.Now()
	_, err := s.load(ctx, c) // a mode refused is logged: the chat runs
	gone := err != nil && c.isGone(err)
	c.mu.Lock()
	defer c.mu.Unlock()
	if log := c.logLocked().With("took", time.Since(start).Round(time.Millisecond)); err != nil {
		log.Warn("chat not reopened", "err", err)
	} else {
		log.Info("chat reopened")
	}
	switch {
	case err != nil && s.ending():
	case gone:
		c.goneLocked("")
		s.later(func() { s.expire(s.ctx, c, "the agent says so") })
	case err != nil:
		c.failedLocked(err)
	default:
		c.unfinishedNoticeLocked()
		s.sideBackLocked(c)
	}
	c.endOpLocked()
}

// failedLocked marks the chat's reopen failed, not tried again until it's
// shown (Reopen), a message, a reload or a move, or its agent becoming
// ready or signed in, and says why in one notice, which replaces the last
// one's. Its reason says what helps: "not_ready" setting its agent up
// (Settings › Agents), "folder_gone" moving the chat, "reopen_failed"
// trying again, or, when the notice has options (wantsSignIn), signing the
// agent in, one of the ways they are (SignInError, ADR 0145): an app that
// doesn't know them still offers Try again.
func (c *chat) failedLocked(err error) {
	c.reopenFailed = true
	reason := model.NoticeReopenFailed
	var options []model.Option
	if gone := c.svc.folderGone(c.record); gone != nil {
		reason, err = model.NoticeFolderGone, gone
	} else if ready := c.kind.ready(); ready != nil {
		reason, err = model.NoticeNotReady, ready
	} else if in, ok := errors.AsType[*SignInError](err); ok {
		options = in.Methods
	}
	text := "Couldn't reopen the chat: " + detail(err)
	if i := c.indexLocked(c.failure); i >= 0 && i == len(c.items)-1 && c.items[i].Status == reason && c.items[i].Text == text {
		return // said already
	}
	c.unsendLocked(c.failure)
	c.failure = c.addLocked(model.Item{Kind: model.Notice, Status: reason, Text: text, Options: options})
}

// Reopen is a chat being shown (or Try again): one whose agent should run
// but doesn't is reopened, as opening it does, and one whose last reopen
// failed tries again, once a call, unless what stopped it still holds (its
// folder is gone, its agent isn't ready: the notice says so then). A
// sleeping or archived chat stays as it is, as does one left asleep since
// the daemon started (dormant).
func (s *Service) Reopen(id string) error {
	c, err := s.find(id) // an asleep chat shown stays let go
	if err != nil {
		return err
	}
	c.mu.Lock()
	defer c.mu.Unlock()
	if c.ahead == aheadIdle { // the copy-ahead pass opens it: shown, it stays open, as it would have reopened
		c.wantedLocked()
	}
	if c.reopenFailed && c.agent == nil && !c.busyLocked() && !c.sessionGone {
		if err := cmp.Or(s.folderGone(c.record), c.kind.ready()); err != nil {
			c.failedLocked(err)
			return nil
		}
		c.reopenFailed = false
		c.logLocked().Info("chat reopening again", "for", "shown")
	}
	s.reopenLocked(c)
	s.sideBackLocked(c)
	return nil
}

// AgentReady is the agent named agent becoming ready to start (found
// installed when the agents are listed again): its chats that failed to
// reopen because it wasn't may try again, each when it's next shown
// (Reopen). None starts now.
func (s *Service) AgentReady(agent string) {
	open := s.openChats()
	for _, c := range open {
		c.mu.Lock()
		if f := c.failureLocked(); c.kind.Name == agent && c.reopenFailed && f != nil && f.Status == model.NoticeNotReady {
			c.reopenFailed = false
			c.statusChangedLocked()
			c.logLocked().Info("chat may reopen", "why", "agent ready")
		}
		c.mu.Unlock()
	}
}

// load starts the chat's agent and has it replay the session, then puts the
// session back on the chat's picks and in the mode it was last in (an agent
// may reopen a session on its defaults: Claude does); one it refuses is
// logged, since the chat runs, and returned as mode. A chat that never had
// a message may have nothing to replay (Claude keeps a session only once it
// has one): it gets a new session instead.
func (s *Service) load(ctx context.Context, c *chat) (mode, err error) {
	c.mu.Lock()
	c.itemsBackLocked()
	sid, folder, fresh, gone := c.sid, c.record.Folder, !c.record.HasMessages, s.folderGone(c.record)
	old := c.retiring
	// A transcript that outlived its agent stays; else the replay is merged
	// with the copy, which has everything shown till now.
	replay := !c.outlived
	if replay {
		c.copyLocked(true)
		c.replaying, c.replay, c.replaySent = gone == nil, nil, nil // no agent will replay into a gone folder
	}
	c.mu.Unlock()
	if gone != nil {
		return nil, gone
	}
	var o opened
	err = c.retire(ctx, old)
	if err == nil {
		o, err = c.openSession(ctx, sid, folder, false, "")
		if err != nil && fresh {
			o, err = c.openSession(ctx, "", folder, false, "")
		}
	}
	c.mu.Lock()
	replayed, times := c.replay, c.replaySent // the replay's own times (SentReader)
	c.replaying, c.replay, c.replaySent = false, nil, nil
	c.mu.Unlock()
	if err != nil {
		return nil, err
	}
	if replay && c.kind.messageDater != nil { // the agent's files say instead
		times = c.messageTimes(o.sid, folder)
	}
	c.mu.Lock()
	held := c.held // a queue held before (an archived chat's) stays held
	if s.useLocked(c, o) {
		c.storeLocked()
	}
	c.held = held
	if replay {
		c.restoreLocked(replayed, times)
		c.childrenSaidLocked()
	}
	c.orphanLocked(false) // replayed calls whose agent died before their results
	if o.sid != sid {
		c.saveLocked(func(s *model.ChatRecord) { s.SessionID = o.sid })
	}
	remembered, picks, throwaway := c.record.Mode, c.record.Picks, slices.Clone(c.record.Throwaway)
	c.mu.Unlock()
	s.later(func() { s.discard(c, throwaway) }) // outlives the request; left by an agent that stopped before it could
	// The agent runs the session now: a mode or pick it refuses leaves
	// the chat on its own, as for a start, a fork or an open, and the
	// chat's record keeps the remembered one for the next reopen.
	if mode = c.reapply(ctx, o.agent, o.sid, remembered, picks); mode != nil {
		c.log().Warn("mode after reopening", "err", mode)
	}
	return mode, nil
}

// folderGone says why a chat can't run when its folder no longer exists
// (removed outside Nushi), or returns nil. A scratch folder is never gone:
// it is made again before an agent or a shell starts there (scratchBack).
func (s *Service) folderGone(sess model.ChatRecord) error {
	if s.isScratch(sess.Folder) {
		return nil
	}
	if _, err := os.Stat(sess.Folder); !errors.Is(err, fs.ErrNotExist) {
		return nil
	}
	if wt := sess.Worktree; wt != nil && !wt.Found {
		return fmt.Errorf("its worktree %s was removed outside Nushi; deleting the chat cleans up its branch %s", wt.Path, wt.Branch)
	}
	return fmt.Errorf("its folder %s is gone", sess.Folder)
}
