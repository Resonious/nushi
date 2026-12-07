package chats

import (
	"context"
	"errors"
	"fmt"
	"log/slog"
	"time"
)

// A chat sleeps when its agent was stopped to free its memory: it stays
// where it is, its transcript too, and whatever needs the agent wakes it,
// through session/load as after a daemon restart. Only an agent that can
// reopen sessions sleeps.

// Sleep stops a chat's agent as Archive does (a running turn is stopped,
// side chats end), keeping the chat as it is.
func (s *Service) Sleep(chatID string) error {
	c, err := s.stored(chatID)
	if err != nil {
		return err
	}
	c.mu.Lock()
	err = c.nodOffLocked()
	c.mu.Unlock()
	if err != nil {
		return err
	}
	s.stop(c)
	c.mu.Lock()
	defer c.mu.Unlock()
	c.statusChangedLocked()
	c.logLocked().Info("chat asleep", "why", "asked")
	c.letGoLocked()
	return nil
}

// nodOffLocked marks a chat that can sleep asleep and its agent stopping,
// together: a message sent before stop (end) takes the lock is refused,
// not started for end to cancel at once.
func (c *chat) nodOffLocked() error {
	if err := c.canSleepLocked(); err != nil {
		return err
	}
	c.asleep, c.stopping = true, true
	return nil
}

func (c *chat) canSleepLocked() error {
	switch {
	case c.agent == nil:
		return errors.New("the chat's agent isn't running")
	case !c.canLoad:
		return errors.New("the agent can't reopen its sessions, so it can't sleep")
	case c.sessionOpLocked():
		return c.sessionOpErrLocked()
	}
	return c.closedLocked()
}

// SleepPrefs keeps how long a chat idles before its agent sleeps.
type SleepPrefs interface {
	SleepAfter() time.Duration // 0: never
}

// SleepAfter is how long a chat idles before its agent sleeps; 0: never.
func (s *Service) SleepAfter() time.Duration {
	if s.prefs == nil {
		return 0
	}
	return s.prefs.SleepAfter()
}

// doze puts a chat to sleep if nothing happened in it for after and
// nothing would be lost (see idleLocked). Its agent is let go under the
// lock (disconnectLocked), so a message that comes while it stops wakes
// the chat on a new one (load waits for the old one to end first: retire).
func (s *Service) doze(c *chat, after time.Duration) {
	c.mu.Lock()
	if !c.idleLocked(after) {
		c.mu.Unlock()
		return
	}
	c.asleep = true
	agent := c.disconnectLocked()
	c.statusChangedLocked()
	c.logLocked().Info("chat asleep", "why", "idle", "after", after)
	c.mu.Unlock()
	c.stopAgent(agent)
	c.mu.Lock()
	c.letGoLocked() // once its agent's last updates are in
	c.mu.Unlock()
}

// retire waits for old, the agent that last left the chat (nil: none), to
// have ended before another agent opens its session: two processes writing
// one session corrupt the agent's own history, the source of truth (ADR
// 0047). Its Stop gives it StopGrace and then kills it; one that outlives
// the reopen (ctx) keeps the chat from reopening, saying so, and is waited
// for again by the next reopen. A message sent meanwhile waits in the
// queue.
func (c *chat) retire(ctx context.Context, old Agent) error {
	if old == nil {
		return nil
	}
	select {
	case <-old.Done():
	case <-ctx.Done():
		return fmt.Errorf("the chat's last agent is still running (process %d), so its session can't reopen until it ends", old.Pid())
	}
	c.mu.Lock()
	if c.retiring == old {
		c.retiring = nil
	}
	c.mu.Unlock()
	return nil
}

// idleLocked says the chat has been idle for after and that stopping its
// agent loses nothing (quietLocked), with no side chat open.
func (c *chat) idleLocked(after time.Duration) bool {
	return c.parent == nil && c.canSleepLocked() == nil && time.Since(c.active) >= after &&
		len(c.sides) == 0 && c.quietLocked()
}

// quietLocked says stopping the chat's agent loses nothing: no turn runs
// or waits on the user, the agent isn't about to answer a task that ended
// (answering.go), nothing is queued (the queue lives only in the daemon),
// no background work runs (backgroundWorkLocked: a subagent, a background
// command or Monitor, a workflow), and nothing moves, rewinds or reopens
// it.
func (c *chat) quietLocked() bool {
	return c.quietBesidesBackgroundLocked() && len(c.backgroundWorkLocked()) == 0
}

// quietBesidesBackgroundLocked is quietLocked but for background work.
func (c *chat) quietBesidesBackgroundLocked() bool {
	return !c.busyLocked() && c.started.IsZero() && !c.ownTurn && !c.answeringLocked() && !c.steering && c.sendingNow == 0 &&
		len(c.queue) == 0 && !c.waitsLocked() && len(c.probes) == 0
}

// workingLocked says why verb (a Move, a rewind, keeping a side chat,
// renaming its branch) would cut into the agent's work, or nil: a turn or
// another of the chat's steps runs, the agent waits on the user (a prompt
// it asked on its own, which a Move would drop) or works on its own (or is
// about to answer a task that ended: answering.go), a subagent or a
// background command (a Monitor's watch too) runs in the background, or a
// workflow hasn't ended: each stops with the agent. One message per cause,
// each saying when verb can go ahead.
func (c *chat) workingLocked(verb string) error {
	switch {
	case c.op == opTurn:
		return fmt.Errorf("the chat is busy; %s once the turn has ended", verb)
	case c.busyLocked():
		return fmt.Errorf("%s; %s once that's done", c.stillLocked(), verb)
	case c.waitsLocked():
		return fmt.Errorf("the agent is waiting for your answer; answer or stop it, then %s", verb)
	case c.ownTurn || c.answeringLocked():
		return fmt.Errorf("the agent is working on its own (a background task ended); stop it, or %s once it's done", verb)
	case c.backgroundLocked(0):
		return fmt.Errorf("a subagent is still running in the background; %s once it's done", verb)
	case c.commandRunsLocked():
		return fmt.Errorf("a background command is still running; stop it, or %s once it's done", verb)
	case c.workflowLiveLocked():
		return fmt.Errorf("a workflow is still running; stop it, or %s once it's done", verb)
	}
	return nil
}

// awake wakes a sleeping chat for something that needs its agent, and
// waits until it has reopened (or failed to: the chat says why).
func (s *Service) awake(ctx context.Context, c *chat) error {
	c.mu.Lock()
	c.wantedLocked()
	if c.asleep {
		c.asleep, c.reopenFailed = false, false
		c.logLocked().Info("chat waking")
		s.reopenLocked(c)
	}
	woke := c.woke
	c.mu.Unlock()
	if woke != nil {
		select {
		case <-woke:
		case <-ctx.Done():
			return ctx.Err()
		}
	}
	return nil
}

// Wake wakes a sleeping chat (put to sleep, by the user or by idling, or
// left asleep since the daemon started: dormant) as a message does before
// it is sent, and sends nothing: its session reopens in the background,
// the chat busy with no turn till then, and a failed reopen says so in its
// notice (failedLocked). A chat that isn't asleep is left as it is: awake,
// busy or reopening, or one whose reopen failed (Try again is Reopen); an
// archived one is refused, and so is a wake once Rest has said every chat
// is quiet (ErrRestarting, as a prompt is): the restart would stop the
// agent it starts, and the chat would be asleep again on the new daemon.
func (s *Service) Wake(chatID string) error {
	c, err := s.chat(chatID)
	if err != nil {
		return err
	}
	c.mu.Lock()
	defer c.mu.Unlock()
	if err := c.closedLocked(); err != nil {
		return err
	}
	c.wantedLocked()
	if !c.asleep {
		return nil
	}
	if s.resting.Load() {
		return ErrRestarting
	}
	c.asleep = false
	c.logLocked().Info("chat waking", "for", "asked")
	s.reopenLocked(c)
	return nil
}

// awakeChat is chat id, awake (and woken first if it slept).
func (s *Service) awakeChat(ctx context.Context, id string) (*chat, error) {
	c, err := s.chat(id)
	if err != nil {
		return nil, err
	}
	if err := s.awake(ctx, c); err != nil {
		return nil, err
	}
	return c, nil
}

// AgentPids returns the process of each chat's running agent, by chat id
// (side chats share their chat's).
func (s *Service) AgentPids() map[string]int {
	open := s.openChats()
	pids := map[string]int{}
	for _, c := range open {
		c.mu.Lock()
		if c.agent != nil && c.parent == nil && c.agent.Pid() > 0 {
			pids[c.id] = c.agent.Pid()
		}
		c.mu.Unlock()
	}
	return pids
}

// awakeOf returns the chats of the agent named agent whose agent runs
// (side chats are their chat's).
func (s *Service) awakeOf(agent string) []string {
	open := s.openChats()
	var ids []string
	for _, c := range open {
		c.mu.Lock()
		if c.agent != nil && c.parent == nil && c.kind.Name == agent {
			ids = append(ids, c.id)
		}
		c.mu.Unlock()
	}
	return ids
}

// Awake counts the chats of the agent named agent whose agent runs.
func (s *Service) Awake(agent string) int { return len(s.awakeOf(agent)) }

// SleepAgent puts every awake chat of the agent named agent to sleep, as
// Sleep does, before its program changes; one that can't sleep (it's
// reopening) is left.
func (s *Service) SleepAgent(agent string) {
	for _, id := range s.awakeOf(agent) {
		if err := s.Sleep(id); err != nil {
			slog.Warn("chat not put to sleep", "chat", id, "err", err)
		}
	}
}
