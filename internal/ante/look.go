package ante

import (
	"errors"
	"reflect"
	"time"

	acp "github.com/afrase/acp-go/unstable"
)

// lookEvery bounds how often the bridge asks Ante again for its catalog
// and its stored credentials: a burst of opens, picks and prompts looks
// once. Each look runs `ante catalog` and `ante auth list --json`, about
// 30 and 15 ms on 0.4.1.
var lookEvery = 5 * time.Second

// errCatalogSkipped is a catalog Ante read without the user's
// catalog.json, which it couldn't parse (one half written, or broken):
// what it lists then is its built-in providers alone.
var errCatalogSkipped = errors.New("Ante skipped catalog.json, which it couldn't parse")

// look asks Ante again for its catalog and which providers it has a
// credential stored for, unless it did less than lookEvery ago: when a
// session opens, when an option is set and when a prompt comes, so a
// provider added, removed or signed in to while Nushi runs shows without a
// restart (ADR 0151). An open session whose model option that changes is
// told. A read that fails keeps what was known, and says so once until
// one works again; a catalog without the user's catalog.json keeps the
// last whole one.
func (b *bridge) look() {
	// Held across the reads on purpose: a burst of calls waits for the one
	// look under way, then finds it recent, rather than running its own.
	b.lookMu.Lock()
	defer b.lookMu.Unlock()
	if !b.lookedAt.IsZero() && time.Since(b.lookedAt) < lookEvery {
		return
	}
	b.lookedAt = time.Now()
	var cat []provider
	var catErr error
	if b.readCat != nil {
		cat, catErr = b.readCat()
	}
	var stored map[string]bool
	if b.readStored != nil {
		ids, err := b.readStored()
		switch {
		case err != nil && !b.storedWarned:
			warnf("couldn't list Ante's stored credentials, so only a session's own provider and those with a key in the environment are offered: %v", err)
			b.storedWarned = true
		case err == nil:
			b.storedWarned = false
			stored = make(map[string]bool, len(ids))
			for _, id := range ids {
				stored[id] = true
			}
		}
	}
	takeCat := b.readCat != nil && (catErr == nil || errors.Is(catErr, errCatalogSkipped) && !b.catGood)
	switch {
	case catErr == nil:
		b.catGood, b.catWarned = true, false
	case b.catWarned:
	case errors.Is(catErr, errCatalogSkipped):
		warnf("Ante couldn't parse its catalog.json (half written, or broken), so the providers last read stay offered")
		b.catWarned = true
	default:
		warnf("couldn't read Ante's catalog, so the models last read stay offered: %v", catErr)
		b.catWarned = true
	}
	if !takeCat && stored == nil {
		return
	}
	before := b.menus()
	b.seenMu.Lock()
	if takeCat {
		b.cat = cat
	}
	if stored != nil {
		b.storedOf = stored
	}
	b.seenMu.Unlock()
	for s, was := range before {
		s.mu.Lock()
		now := b.menu(s.info)
		s.mu.Unlock()
		if !reflect.DeepEqual(now, was) {
			s.sendConfig()
		}
	}
}

// lookSoon looks in the background, unless the client has gone.
func (b *bridge) lookSoon() {
	b.mu.Lock()
	defer b.mu.Unlock()
	if !b.closed {
		b.looks.Go(b.look)
	}
}

// menus are the open sessions' model options, as menu has them.
func (b *bridge) menus() map[*session]acp.SessionConfigOption {
	b.mu.Lock()
	open := make([]*session, 0, len(b.sessions))
	for _, s := range b.sessions {
		open = append(open, s)
	}
	b.mu.Unlock()
	out := make(map[*session]acp.SessionConfigOption, len(open))
	for _, s := range open {
		s.mu.Lock()
		out[s] = b.menu(s.info)
		s.mu.Unlock()
	}
	return out
}

// menu is a session's model option as the client gets it, to tell
// whether a look changed it.
func (b *bridge) menu(in info) acp.SessionConfigOption {
	return b.options(in)[0]
}

// catalog is Ante's catalog as last read.
func (b *bridge) catalog() []provider {
	b.seenMu.Lock()
	defer b.seenMu.Unlock()
	return b.cat
}

// stored are the providers with a stored credential, as last looked.
func (b *bridge) stored() map[string]bool {
	b.seenMu.Lock()
	defer b.seenMu.Unlock()
	return b.storedOf
}

// sendConfig tells the client the session's options as they are now. The
// lock is held across the send on purpose: of two senders (the session's
// events, a look), the one whose options were made last sends last, so
// the client ends on what is current.
func (s *session) sendConfig() {
	s.cfgMu.Lock()
	defer s.cfgMu.Unlock()
	s.mu.Lock()
	out := s.b.configUpdates(s.info)
	s.mu.Unlock()
	for _, u := range out {
		s.b.update(s.id, u)
	}
}
