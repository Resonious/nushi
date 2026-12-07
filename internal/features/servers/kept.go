package servers

import (
	"context"
	"crypto/rand"
	"encoding/json"
	"errors"
	"io/fs"
	"log/slog"
	"os"
	"slices"
	"strings"
	"time"

	"github.com/afrase/nushi/internal/atomicfile"
	"github.com/afrase/nushi/internal/launchfile"
	"github.com/afrase/nushi/internal/model"
	"github.com/afrase/nushi/internal/regularfile"
)

// The daemon's restart into a newer build (an update's, ADR 0056) waits
// for running dev servers, so it never stops one by itself. When the user
// takes the update anyway (the update bar's Restart now, or Restart daemon
// while the bar shows: a stop while the app asks for the restart), the
// next daemon starts them again (issue 71). Only that stop writes the file
// (Keep's path), with each running server's folder, the chat it was
// started from, and its entry's name or place and hash: never its
// command, environment or output. The next daemon reads it as it starts
// and removes it, and starts nothing from one written more than keptFor
// before: a crash writes none, and a daemon stopped any other way (a
// signal with no update asked for, its app deleted) writes none either.
//
// A server comes back as the user's ▶ would start it, with no tab opened:
// in a folder a chat still has, only while its entry is the one that ran
// (its hash) and the folder still passes the trust card's check for that
// chat's agent (it would show no card). One whose entry changed or whose
// folder isn't trusted any more isn't started, and its row says why.

// keptFor is how long after the restart's stop its servers may come back.
const keptFor = 2 * time.Minute

// maxKeptFile is the most of the file read back: PerFolder servers for
// each folder, a few hundred bytes each.
const maxKeptFile = 256 << 10

// What a server's row says when it didn't come back.
const (
	notBackChanged   = "its entry changed while Nushi restarted, so it wasn't started again"
	notBackUntrusted = "its folder isn't trusted now, so it wasn't started again after Nushi restarted"
)

// Trust is the trust card's check (trust.Service): what folder would have
// agent run that nobody trusted, nothing when it shows no card.
type Trust interface {
	Check(agent, folder string) ([]model.FolderRun, string, error)
}

// keptFile is the file: when it was written, and the servers.
type keptFile struct {
	At      time.Time    `json:"at"`
	Servers []keptServer `json:"servers"`
}

// keptServer is a server that ran: its entry by written name, or a
// derived name's by its place in its file.
type keptServer struct {
	Folder   string `json:"folder"`
	Chat     string `json:"chat"`
	Name     string `json:"name,omitempty"`
	File     string `json:"file,omitempty"`
	FromMain bool   `json:"fromMain,omitempty"`
	Index    int    `json:"index"`
	Hash     string `json:"hash"`
}

// kept is where the servers are kept, and the trust they're checked by.
type kept struct {
	path  string
	trust Trust
}

// Keep reads and removes the servers kept at path by the restart that
// stopped the last daemon, starts them again in the background (ctx is
// the daemon's), and keeps path for KeepRunning. trust nil starts none.
// It is called once, as the daemon starts.
func (s *Service) Keep(ctx context.Context, path string, trust Trust) {
	s.mu.Lock()
	s.kept = &kept{path: path, trust: trust}
	s.mu.Unlock()
	if list := readKept(path, time.Now()); len(list) > 0 {
		go s.bringBack(ctx, list)
	}
}

// readKept is the servers kept at path, removed, if written within
// keptFor of now.
func readKept(path string, now time.Time) []keptServer {
	b, err := regularfile.Read(path, maxKeptFile)
	if errors.Is(err, fs.ErrNotExist) {
		return nil
	}
	if rmErr := os.Remove(path); rmErr != nil && !errors.Is(rmErr, fs.ErrNotExist) {
		slog.Warn("dev servers: the kept servers' file wasn't removed", "err", rmErr)
	}
	var f keptFile
	if err == nil {
		err = json.Unmarshal(b, &f)
	}
	if err != nil {
		slog.Warn("dev servers: the kept servers didn't read", "err", err)
		return nil
	}
	if age := now.Sub(f.At); age < -keptFor || age > keptFor {
		slog.Info("dev servers: the kept servers are too old to start again", "servers", len(f.Servers))
		return nil
	}
	return f.Servers
}

// KeepRunning writes the servers that run, for the next daemon to start
// again: the daemon stops for the update the app asks for. Called before
// CloseAll stops them.
func (s *Service) KeepRunning() {
	s.mu.Lock()
	k := s.kept
	var list []keptServer
	for _, sv := range s.alive {
		if dying(sv) {
			continue
		}
		ks := keptServer{Folder: sv.folder, Chat: sv.chatID, Hash: sv.entry.Hash}
		if sv.entry.NameDerived {
			ks.File, ks.FromMain, ks.Index = sv.entry.Source.Path, sv.entry.Source.FromMain, sv.entry.Source.Index
		} else {
			ks.Name = sv.entry.Name
		}
		list = append(list, ks)
	}
	s.mu.Unlock()
	if k == nil || len(list) == 0 {
		return
	}
	b, err := json.Marshal(keptFile{At: time.Now(), Servers: list})
	if err == nil {
		err = atomicfile.Replace(k.path, b, 0o600)
	}
	if err != nil {
		slog.Warn("dev servers: the running ones weren't kept for the restart", "err", err)
		return
	}
	slog.Info("dev servers kept for the restart", "servers", len(list))
}

// bringBack starts the kept servers again, one after another in the order
// they started, so each takes the port it had when nothing else has.
func (s *Service) bringBack(ctx context.Context, list []keptServer) {
	started := 0
	for _, k := range list {
		if s.bringBackOne(ctx, k) {
			started++
		}
	}
	slog.Info("dev servers started again after the restart", "kept", len(list), "started", started)
}

// bringBackOne starts a kept server again, and says whether it did.
func (s *Service) bringBackOne(ctx context.Context, k keptServer) bool {
	var trust Trust
	s.mu.Lock()
	if s.kept != nil {
		trust = s.kept.trust
	}
	s.mu.Unlock()
	chat, ok := s.chatIn(k.Folder, k.Chat)
	if !ok {
		return false // the folder has no chat: its servers would stop at once
	}
	folder, main, err := s.place(chat.ID)
	if err != nil {
		return false
	}
	l, err := launchfile.Read(folder, main)
	if err != nil {
		return false
	}
	i := slices.IndexFunc(l.Entries, k.is)
	if i < 0 {
		return false // its entry is gone: no row to say so
	}
	e := l.Entries[i]
	switch {
	case e.Hash != k.Hash:
		s.notBack(folder, chat.ID, e, notBackChanged)
		return false
	case !trusted(trust, chat.Agent, folder):
		s.notBack(folder, chat.ID, e, notBackUntrusted)
		return false
	}
	_, err = s.Start(ctx, chat.ID, Pick{Index: i, Hash: k.Hash})
	var refused *StartError
	switch {
	case err == nil:
		return true
	case errors.As(err, &refused) && refused.Kind == "the entry changed": // changed since the read above
		s.notBack(folder, chat.ID, e, notBackChanged)
	case errors.As(err, &refused):
		slog.Info("dev server not started again", "why", refused.Kind)
	}
	return false
}

// is says whether e is the kept server's entry.
func (k keptServer) is(e launchfile.Entry) bool {
	if k.Name != "" {
		return !e.NameDerived && strings.EqualFold(e.Name, k.Name)
	}
	return e.NameDerived && e.Source.Path == k.File && e.Source.FromMain == k.FromMain && e.Source.Index == k.Index
}

// chatIn is the unarchived chat in folder to start its server from: the
// one it was started from while that is there, else the first by id.
func (s *Service) chatIn(folder, was string) (model.ChatRecord, bool) {
	list, err := s.Chats.List()
	if err != nil {
		return model.ChatRecord{}, false
	}
	list = slices.DeleteFunc(list, func(c model.ChatRecord) bool { return c.Archived || c.Folder != folder })
	if len(list) == 0 {
		return model.ChatRecord{}, false
	}
	if i := slices.IndexFunc(list, func(c model.ChatRecord) bool { return c.ID == was }); i >= 0 {
		return list[i], true
	}
	return slices.MinFunc(list, func(a, b model.ChatRecord) int { return strings.Compare(a.ID, b.ID) }), true
}

// trusted says whether folder would show agent no trust card; with no
// check, or one that fails, it isn't.
func trusted(trust Trust, agent, folder string) bool {
	if trust == nil {
		return false
	}
	runs, _, err := trust.Check(agent, folder)
	return err == nil && len(runs) == 0
}

// notBack lists a kept server that wasn't started again as failed, why
// its row says.
func (s *Service) notBack(folder, chat string, e launchfile.Entry, why string) {
	sv := &server{id: rand.Text()[:12], folder: folder, key: key(folder, e), entry: e, chatID: chat, state: Starting, ended: make(chan struct{})}
	s.fail(sv, why)
}
