package chats

import (
	"errors"
	"slices"
	"strings"

	"github.com/afrase/nushi/internal/model"
)

// What another chat's agent reads of a chat (Nushi's chats_list and
// chat_read tools, ADR 0158): the chat as it stands, never reopened, its
// items never read back into memory, nothing marked seen and no event
// sent.

// ErrNotReadable is a chat another chat's agent can't read: none has the
// id, or it is archived or a side chat.
var ErrNotReadable = errors.New("no open chat has this id")

// AgentTitle is the agent of that name as people read it ("Claude"), or
// the name when Nushi doesn't know it.
func (s *Service) AgentTitle(name string) string {
	for _, k := range s.kinds {
		if k.Name == name && k.Title != "" {
			return k.Title
		}
	}
	return name
}

// Model is the model a stored chat runs on, if known: as its open chat's
// turns run on it (modelLocked), else the model it was last put on
// (ChatRecord.Picks, the model option's), Ante's provider and model as
// "provider/model". It doesn't find the chat.
func (s *Service) Model(rec model.ChatRecord) string {
	s.mu.Lock()
	c := s.chats[rec.ID]
	s.mu.Unlock()
	if c != nil {
		c.mu.Lock()
		m := c.modelLocked()
		c.mu.Unlock()
		if m != "" {
			return m
		}
	}
	return strings.ReplaceAll(rec.Picks["model"], "\x1f", "/")
}

// pickBatch is how many items Transcript reads back from a copy at a
// time: a few more than a reader that stops takes, not the whole copy.
const pickBatch = 64

// Transcript is a chat's record, and gives yield the chat's items that
// want picks and come before the item of id before ("" for the end),
// newest first, whole, as they stand, until yield returns false; a before
// that names no item gives none. yield runs with the chat held and mustn't
// call s. While its items are let go, they are read from its copy (want
// sees each as headsLocked has it) a batch at a time from the end, so a
// reader that stops reads about what it took, and never held. A chat
// found here for the first time since the daemon started is found as an
// app's look finds it (find), not reopened; one with no copy then has no
// items to give until its agent replays them, which only a reopen does.
func (s *Service) Transcript(id, before string, want, yield func(model.Item) bool) (model.ChatRecord, error) {
	c, err := s.find(id)
	if err != nil {
		return model.ChatRecord{}, ErrNotReadable
	}
	c.mu.Lock()
	defer c.mu.Unlock()
	if c.parent != nil || c.record.Archived {
		return model.ChatRecord{}, ErrNotReadable
	}
	if !c.inCopy {
		for _, it := range slices.Backward(c.items[:upTo(c.items, before)]) {
			if want(it) && !yield(it) {
				break
			}
		}
		return c.record, nil
	}
	heads, err := c.headsLocked()
	if err != nil {
		return c.record, err
	}
	heads = slices.DeleteFunc(heads, func(it model.Item) bool { return !want(it) })
	for end := upTo(heads, before); end > 0; {
		start := max(0, end-pickBatch)
		batch, err := c.wholeLocked(heads[start:end])
		if err != nil {
			return c.record, err
		}
		for _, it := range slices.Backward(batch) {
			if !yield(it) {
				return c.record, nil
			}
		}
		end = start
	}
	return c.record, nil
}

// upTo is where items end before the item of id before: len(items) for
// "", 0 when none has that id.
func upTo(items []model.Item, before string) int {
	if before == "" {
		return len(items)
	}
	return max(0, slices.IndexFunc(items, func(it model.Item) bool { return it.ID == before }))
}
