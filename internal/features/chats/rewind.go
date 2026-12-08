package chats

import (
	"context"
	"errors"
	"fmt"
	"slices"
	"time"

	acp "github.com/afrase/acp-go/unstable"

	"github.com/afrase/nushi/internal/model"
)

// forkPointLocked is where a rewind to just before a new user message forks
// the session: the last message of the agent's own (not a subagent's),
// if the agent named it; "" if there is none, or if a user message comes
// after it (one the agent answered without words: a fork there would drop
// it).
func (c *chat) forkPointLocked() string { return forkPoint(c.items) }

// forkPoint is what forkPointLocked says of items.
func forkPoint(items []model.Item) string {
	for _, it := range slices.Backward(items) {
		if it.Kind == model.UserMessage {
			return ""
		} else if it.Kind == model.AgentMessage && it.Parent == "" && it.Status != model.StoppedBySafeguards { // the agent keeps nothing of a stopped one
			if !Forkable(it) { // no messageId: can't fork there
				return ""
			}
			return it.ID
		}
	}
	return ""
}

// rewindableLocked says whether the chat can be rewound to just before its
// item i, a user message (see model.Item.Rewindable).
func (c *chat) rewindableLocked(i int) bool {
	return c.forkAt != nil && c.agent != nil && c.parent == nil && c.items[i].Rewindable
}

// Rewind cuts a chat back to just before one of its user messages and
// returns that message. The agent's session is forked at the agent's last
// message before it (or, before the first message, a new session starts):
// a new session id, the same chat. The old session stays as one the chat
// had before (Earlier), so Delete still deletes it. Files aren't rewound.
func (s *Service) Rewind(ctx context.Context, chatID, itemID string) (model.Message, error) {
	c, err := s.awakeChat(ctx, chatID)
	if err != nil {
		return model.Message{}, err
	}
	var msg model.Message
	var agent Agent
	var sid, folder, at string
	var forkAt func(string) Meta
	err = func() error {
		c.mu.Lock()
		defer c.mu.Unlock()
		i := c.indexLocked(itemID)
		if err := c.workingLocked("rewind"); err != nil {
			return err
		}
		switch {
		case i < 0 || c.items[i].Kind != model.UserMessage:
			return errors.New("no such message")
		case !c.rewindableLocked(i):
			return errors.New("the agent can't rewind to this message")
		}
		msg = messageOf(c.items[i])
		var err error
		if msg.Images, err = c.imagesWithBytes(msg.Images); err != nil { // before the cut, which may take their files
			return fmt.Errorf("couldn't read the message's images back: %w", err)
		}
		agent, sid, folder, at, forkAt = c.agent, c.sid, c.record.Folder, c.items[i].ForkAt, c.forkAt
		c.beginOpLocked(opRewind)
		c.statusChangedLocked()
		return nil
	}()
	if err != nil {
		return model.Message{}, err
	}

	// What changes the agent's sessions goes on when the app goes: its
	// result is a session the chat must keep or throw away.
	ctx, cancel := context.WithTimeout(context.WithoutCancel(ctx), time.Minute)
	defer cancel()
	var next string
	var config []model.ConfigOption
	if at == "" {
		next, config, err = c.newSession(ctx, agent, folder)
	} else {
		next, config, err = c.forkSession(ctx, agent, sid, folder, forkAt(at))
	}
	mode, picks, err := func() (string, map[string]string, error) {
		c.mu.Lock()
		defer c.mu.Unlock()
		i := c.indexLocked(itemID) // looked up again: the lock was let go
		switch {
		case err != nil:
		case c.agent != agent:
			err = errors.New("the agent quit")
		case i < 0:
			err = errors.New("the message is gone")
		}
		if err != nil {
			if next != "" { // made, then not used: Delete deletes it, or the next reopen
				c.throwawayLocked([]string{next}, false)
			}
			c.noticeLocked(model.NoticeError, "Couldn't rewind the chat: "+err.Error())
			return "", nil, err
		}
		first := !slices.ContainsFunc(c.items[:i], func(it model.Item) bool { return it.Kind == model.UserMessage })
		// The fork ends with the agent's message at: what came after it
		// (tool calls the agent made after its last text) goes too.
		if j := c.indexLocked(at); at != "" && j >= 0 && j < i {
			i = j + 1
		}
		c.sid, c.config, c.reapplying = next, config, true
		c.emitLocked(model.Event{ChatID: c.id, Cut: c.items[i].ID})
		cut := copyCut(c.items[i:])
		related := c.rewoundLocked(c.items[:i])
		c.items = c.items[:i]
		c.cutCopyLocked(cut)
		c.emitLocked(model.Event{ChatID: c.id, Config: slices.Clone(config)})
		c.saveLocked(func(s *model.ChatRecord) {
			s.Earlier = append(slices.Clip(s.Earlier), model.AgentSession{ID: s.SessionID, Folder: s.Folder})
			s.SessionID = next
			if first { // a chat without messages again
				s.Title, s.HasMessages = "", false
			}
			s.Pins = pinsIn(s.Pins, c.items) // a message cut takes its pin
			s.RelatedWorktrees = related     // their points moved back to what's kept (issue #118)
		})
		return c.record.Mode, c.record.Picks, nil
	}()
	if err == nil {
		if _, err := agent.CloseSession(ctx, &acp.CloseSessionRequest{SessionID: acp.SessionID(sid)}); err != nil {
			c.log().Warn("closing the session left by the rewind", "old", sid, "err", err)
		}
		if err := c.reapply(ctx, agent, next, mode, picks); err != nil {
			c.log().Warn("mode after rewinding", "err", err)
		}
	}
	c.mu.Lock() // busy until the fork is on the chat's picks: no prompt before
	c.endOpLocked()
	c.mu.Unlock()
	if err != nil {
		return model.Message{}, err
	}
	c.log().Info("chat rewound", "old", sid, "to", itemID)
	return msg, nil
}

// copyCut is where the copy is cut when the transcript is cut before
// cut[0]: at the first item the copy holds. A mark that only shows (a
// compaction's, after the copy's earlier part) isn't in it, and a cut
// there would keep what's rewound. A rewind's message is one it holds, so
// "" (no cut) never comes of one.
func copyCut(cut []model.Item) string {
	if k := slices.IndexFunc(cut, func(it model.Item) bool { return !shownOnly(it) }); k >= 0 {
		return cut[k].ID
	}
	return ""
}

// indexLocked returns the index of the item with id, or -1, looking from
// the latest (an event's item is almost always one of them).
func (c *chat) indexLocked(id string) int {
	c.itemsBackLocked() // whoever looks for an item may change it
	for i, it := range slices.Backward(c.items) {
		if it.ID == id {
			return i
		}
	}
	return -1
}

// Stop stops the chat's running turn and waits for the turn to end, up
// to stopGrace (or ctx), so the caller knows whether the agent obeyed: an
// agent that ignores the cancel still runs its turn when Stop returns.
// With takeBack, if the agent hasn't answered the last user message with
// any text or tool call yet, that message is taken back too and returned
// (waiting for the turn's end until ctx alone): the chat is rewound to
// just before it, or, when it can't be, it stays in the transcript and
// the agent's history, with a notice saying so. Otherwise it returns
// nothing.
func (s *Service) Stop(ctx context.Context, chatID string, takeBack bool) (*model.Message, error) {
	c, err := s.chat(chatID)
	if err != nil {
		return nil, err
	}
	var id string
	var msg model.Message
	var done chan struct{}
	var running bool
	err = func() error {
		c.mu.Lock()
		defer c.mu.Unlock()
		i := len(c.items) - 1
		for i >= 0 && c.items[i].Kind != model.UserMessage {
			i--
		}
		answered := i < 0 || slices.ContainsFunc(c.items[i+1:], func(it model.Item) bool {
			return it.Kind == model.AgentMessage || it.Kind == model.ToolCall
		})
		running = !c.started.IsZero()
		done = c.done
		if err := c.cancelLocked(); err != nil || !takeBack || answered || !running {
			return err
		}
		id, msg = c.items[i].ID, messageOf(c.items[i])
		var err error
		if msg.Images, err = c.imagesWithBytes(msg.Images); err != nil {
			return fmt.Errorf("the turn stopped, but its message's images couldn't be read back to take it: %w", err)
		}
		return nil
	}()
	if err != nil {
		return nil, err
	}
	if id == "" {
		if running {
			select {
			case <-done:
			case <-ctx.Done():
			case <-time.After(s.timing.stopGrace()):
			}
		}
		return nil, nil //nolint:nilnil // nothing taken back; the stop went either way
	}
	select {
	case <-done:
	case <-ctx.Done(): // an agent that ignores the cancel: the message stays
		return nil, ctx.Err()
	}
	can, gone := func() (bool, bool) {
		c.mu.Lock()
		defer c.mu.Unlock()
		i := c.indexLocked(id) // looked up again: the lock was let go
		if i < 0 {
			return false, true // rewound or reloaded meanwhile
		}
		can := c.rewindableLocked(i)
		if !can {
			c.noticeLocked(model.NoticeTakenBack, "Your message is back in the box to edit; the agent still has it in its history.")
		}
		return can, false
	}()
	if gone {
		return nil, nil //nolint:nilnil // nothing taken back, as when the turn had an answer
	}
	if can {
		if _, err := s.Rewind(ctx, chatID, id); err != nil {
			return nil, err
		}
	}
	return &msg, nil
}
