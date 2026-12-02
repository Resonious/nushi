package chats

import (
	"context"
	"errors"
	"maps"
	"slices"
	"time"

	acp "github.com/afrase/acp-go/unstable"

	"github.com/afrase/nushi/internal/model"
)

// A chat's open side chat is kept in the chat's record (model.KeptSide,
// ADR 0027's amendment of 2026-12-02), so it outlives the daemon and an
// app that leaves: its session id, where it forked, its mode and picks,
// never its conversation, which the agent keeps. While kept, its session
// isn't among the chat's Throwaway ones. Everything about it is here; the
// side chat's other paths each call in once:
//
//   - openSide keeps the first side chat open (keepOpenSide).
//   - dropSides (the chat's agent stopping) keeps it when the daemon itself
//     stops, and else puts it back in Throwaway, to be deleted as before
//     (sidesLeft).
//   - throwawayLocked forgets it once its id goes to Throwaway or leaves it
//     (CloseSide, KeepSide, ArchiveSide).
//   - closeSides, with no app following, closes its session but keeps it
//     (sideIdle).
//   - a reopen of the chat, or the chat shown with its agent running,
//     opens it again on the chat's agent (sideBackLocked): session/load,
//     its own part of the replay as its transcript, its mode and picks put
//     back. One that can't come back ends as its × would (ArchiveSide).
//   - the chat's status names it once it's open (sideShownLocked), so an
//     app shows it again.

// keepOpenSide keeps side, just opened, in its chat's record, unless the
// chat keeps another.
func (s *Service) keepOpenSide(p, side *chat) {
	p.mu.Lock()
	defer p.mu.Unlock()
	if p.record.Side == nil && p.sides[side.id] == side {
		p.noteSideLocked(side, false)
	}
}

// noteSideLocked writes side's state as the chat keeps it, its session out
// of Throwaway. clean says the daemon or the side chat stops cleanly now,
// so whether a message was sent in it is known.
func (c *chat) noteSideLocked(side *chat, clean bool) {
	side.mu.Lock()
	k := model.KeptSide{SessionID: side.id, Mode: side.record.Mode, Empty: clean && !side.record.HasMessages}
	if n := len(side.base); n > 0 {
		k.ForkedAt = side.base[n-1].ID
	}
	picks := maps.Clone(side.record.Picks)
	side.mu.Unlock()
	c.saveLocked(func(r *model.ChatRecord) {
		r.Side, r.SidePicks = &k, picks
		r.Throwaway = slices.DeleteFunc(slices.Clone(r.Throwaway), func(id string) bool { return id == k.SessionID })
		if len(r.Throwaway) == 0 {
			r.Throwaway = nil
		}
	})
	c.statusChangedLocked()
}

// unkept is r without its kept side chat, when ids name it: its id went
// to Throwaway, or left it (deleted, or kept as a chat).
func unkept(r *model.ChatRecord, ids []string) {
	if r.Side != nil && slices.Contains(ids, r.Side.SessionID) {
		r.Side, r.SidePicks = nil, nil
	}
}

// sidesLeft is dropSides' end: sides went with the chat's agent, ids their
// sessions, for discard. As the daemon stops, the kept one stays kept,
// as it is now, and isn't discarded; otherwise it goes back to Throwaway
// (an open one or one closed by sideIdle) and is discarded with them.
func (s *Service) sidesLeft(c *chat, sides []*chat, ids []string) []string {
	c.mu.Lock()
	defer c.mu.Unlock()
	k := c.record.Side
	if k == nil {
		return ids
	}
	id := k.SessionID
	if s.ending() {
		for _, side := range sides {
			if side.id == id {
				c.noteSideLocked(side, true)
			}
		}
		return slices.DeleteFunc(ids, func(s string) bool { return s == id })
	}
	// Written in memory even while the chat is being deleted, which reads
	// Throwaway (saveLocked doesn't store a going chat).
	c.saveLocked(func(r *model.ChatRecord) {
		r.Side, r.SidePicks = nil, nil
		if !slices.Contains(r.Throwaway, id) {
			r.Throwaway = append(slices.Clip(r.Throwaway), id)
		}
	})
	if !slices.Contains(ids, id) {
		ids = append(ids, id)
	}
	return ids
}

// sideIdle is what closeSides does to side chat id once no app has
// followed for a while: the kept one's session is closed on the agent (its
// process, for an agent that runs one a session, ends) and it stays kept,
// to open again when its chat is next shown; any other ends (CloseSide).
//
//nolint:contextcheck // runs on the service's timer, not a request's
func (s *Service) sideIdle(id string) {
	s.mu.Lock()
	side := s.chats[id]
	s.mu.Unlock()
	if side == nil || side.parent == nil {
		return
	}
	p := side.parent
	p.mu.Lock()
	kept := p.record.Side != nil && p.record.Side.SessionID == id && p.sides[id] == side
	if kept {
		p.noteSideLocked(side, true)
		delete(p.sides, id)
		p.statusChangedLocked()
	}
	p.mu.Unlock()
	if !kept {
		_ = s.CloseSide(id) // one already closed is fine
		return
	}
	s.mu.Lock()
	delete(s.chats, id)
	s.mu.Unlock()
	side.mu.Lock()
	_ = side.cancelLocked()
	agent := side.agent
	side.agent = nil // what still follows it stops
	side.emitLocked(model.Event{ChatID: id, Removed: true})
	side.mu.Unlock()
	side.log().Info("side chat closed, kept", "why", "no app follows")
	if agent != nil {
		ctx, cancel := context.WithTimeout(s.ctx, throwAwayWait)
		defer cancel()
		if _, err := agent.CloseSession(ctx, &acp.CloseSessionRequest{SessionID: acp.SessionID(id)}); err != nil {
			side.log().Warn("closing the kept side chat's session", "err", err)
		}
	}
}

// sideShownLocked is the chat's kept side chat's id while it's open and
// set up, for the chat's status; "".
func (c *chat) sideShownLocked() string {
	k := c.record.Side
	if k == nil || c.sides[k.SessionID] == nil {
		return ""
	}
	side := c.sides[k.SessionID]
	side.mu.Lock() // a side chat's lock is taken under its chat's
	defer side.mu.Unlock()
	if side.reapplying {
		return ""
	}
	return side.id
}

// sideBackLocked opens the chat's kept side chat again on its agent, in
// the background, when the agent runs and the side chat isn't open: after
// the chat reopened (a daemon restart), or as it's shown (sideIdle closed
// it). The side chat is its chat's from now, so a second call is nothing.
func (s *Service) sideBackLocked(p *chat) {
	k := p.record.Side
	if k == nil || p.parent != nil || p.agent == nil || p.halting || p.record.Archived || p.sides[k.SessionID] != nil {
		return
	}
	p.itemsBackLocked()
	side := s.newChat(p.kind)
	side.id, side.sid, side.agent, side.parent, side.lastItem = k.SessionID, k.SessionID, p.agent, p, p.lastItem
	side.base = slices.Clone(p.items[:baseLen(p.items, k.ForkedAt)])
	side.canImage, side.copies, side.reapplying, side.replaying = p.canImage, nil, true, true
	side.record = model.ChatRecord{ID: side.id, SessionID: side.sid, Agent: p.kind.Name, Folder: p.record.Folder, Title: "Side chat", Created: time.Now(), HasMessages: !k.Empty}
	side.costFrom, side.project = p.id, p.record.ProjectFolder()
	side.commands = slices.Clone(p.commands)
	side.publish = func(model.Event) {} // until it's set up, as openSide's
	p.sides[side.id] = side
	s.mu.Lock()
	s.chats[side.id] = side
	s.mu.Unlock()
	kept, picks := *k, maps.Clone(p.record.SidePicks)
	if !s.later(func() { s.loadSide(p, side, kept, picks) }) {
		delete(p.sides, side.id) // the daemon stops: kept for the next
		s.mu.Lock()
		delete(s.chats, side.id)
		s.mu.Unlock()
	}
}

// baseLen is how many of items a side chat that forked after the item id
// started with: up to and with it, or all when it's gone (a rewind since).
func baseLen(items []model.Item, id string) int {
	if id == "" {
		return 0
	}
	if i := slices.IndexFunc(items, func(it model.Item) bool { return it.ID == id }); i >= 0 {
		return i + 1
	}
	return len(items)
}

// ownPart is the side chat's own items in the replay of its session, which
// replays the chat's conversation it forked with first: what follows the
// last item the replay and base have both; all of it when none is.
func ownPart(base, replayed []model.Item) []model.Item {
	pairs := align(base, replayed)
	if len(pairs) == 0 {
		return replayed
	}
	return replayed[pairs[len(pairs)-1].r+1:]
}

// loadSide has the chat's agent load the kept side chat's session, its
// replay going to the side chat, then puts back its mode and picks and
// tells the apps. A load that fails ends it as its × does (ArchiveSide):
// archived when it may have messages, saying so in the chat, else closed,
// its session back in Throwaway.
//
//nolint:contextcheck // runs on the service's life, as a chat's reopen does
func (s *Service) loadSide(p, side *chat, k model.KeptSide, picks map[string]string) {
	ctx, cancel := context.WithTimeout(s.ctx, reopenTimeout)
	defer cancel()
	p.mu.Lock()
	agent, folder, canLoad := p.agent, p.record.Folder, p.canLoad
	p.mu.Unlock()
	err := errNoLoad
	var resp *acp.LoadSessionResponse
	if canLoad && agent != nil {
		resp, err = agent.LoadSession(ctx, &acp.LoadSessionRequest{SessionID: acp.SessionID(k.SessionID), Cwd: folder, MCPServers: p.mcpServers(), Meta: p.sessionMeta(nil)})
	}
	side.mu.Lock()
	replayed, times := side.replay, side.replaySent
	side.replaying, side.replay, side.replaySent = false, nil, nil
	if err == nil {
		side.config = slices.DeleteFunc(side.configFrom(resp.ConfigOptions, resp.Modes), func(o model.ConfigOption) bool { return o.ID == ultracodeID })
		side.restoreLocked(ownPart(side.base, replayed), times)
		side.record.HasMessages = side.record.HasMessages || slices.ContainsFunc(side.items, func(it model.Item) bool { return it.Kind == model.UserMessage })
	}
	side.mu.Unlock()
	if err != nil {
		s.sideNotBack(p, side, err)
		return
	}
	if err := side.reapply(ctx, agent, side.sid, k.Mode, picks); err != nil {
		side.log().Warn("mode of the side chat brought back", "err", err)
	}
	side.mu.Lock()
	side.saveLocked(side.modeLocked)
	side.publish = s.publish
	side.mu.Unlock()
	p.mu.Lock()
	defer p.mu.Unlock()
	if p.sides[side.id] == side {
		p.statusChangedLocked()
		side.log().Info("side chat brought back")
	}
}

// errNoLoad is why a kept side chat can't come back on an agent that
// doesn't reopen sessions.
var errNoLoad = errors.New("the agent can't reopen sessions")

// sideNotBack ends a kept side chat that couldn't be loaded as its × does
// (ArchiveSide), unless it went meanwhile (its chat's agent stopped), and
// says so in the chat once when it was archived.
//
//nolint:contextcheck // runs on the service's life, as loadSide does
func (s *Service) sideNotBack(p, side *chat, err error) {
	side.log().Warn("side chat not brought back", "err", err)
	side.mu.Lock()
	side.reapplying = false
	side.mu.Unlock()
	ctx, cancel := context.WithTimeout(s.ctx, reopenTimeout)
	defer cancel()
	archived, aerr := s.ArchiveSide(ctx, side.id)
	if aerr != nil { // it went meanwhile, or the agent can't keep it: it ends
		_ = s.CloseSide(side.id)
		return
	}
	if archived == "" {
		return
	}
	p.mu.Lock()
	defer p.mu.Unlock()
	p.noticeLocked(model.NoticeError, "The side chat couldn't come back ("+detail(err)+"); it's in Archived as “"+sideTitle(p.record)+"”.")
}
