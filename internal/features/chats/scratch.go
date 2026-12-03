package chats

import (
	"errors"
	"io/fs"
	"log/slog"
	"os"
	"path/filepath"

	"github.com/afrase/nushi/internal/realpath"
)

// A chat started without a folder runs in a scratch folder of its own,
// <scratch>/<chat id>, which Nushi made (ADR 0067 and its 2026-12-03
// amendment). Archiving the chat removes it when it is empty, the daemon's
// start removes the empty ones no chat has, and whatever starts an agent or
// a shell there makes it again first. Only a real, empty folder directly in
// <scratch> is ever removed, by os.Remove, which refuses one with anything
// in it (a .DS_Store too): never a link, never a folder the user picked.

// isScratch says whether folder is a chat's scratch folder.
func (s *Service) isScratch(folder string) bool {
	return s.scratch != "" && filepath.Dir(folder) == s.scratch
}

// scratchBack makes folder again when it is a scratch folder that was
// removed (an archived chat's, emptied), before an agent or a shell starts
// in it. Claude keeps a session's history by the folder's path, as the
// other agents keep its cwd, so the same path made again finds it.
func (s *Service) scratchBack(folder string) error {
	if !s.isScratch(folder) {
		return nil
	}
	return os.MkdirAll(folder, 0o700)
}

// clearScratch removes c's own scratch folder when it is empty, once c is
// archived and its agent stopped: not while another chat (a fork) works
// in it, nor while c runs or reopens. The chat's lock is held across the
// remove on purpose, so no reopen begins between the check and it (a
// reopen makes the folder again under way, scratchBack).
func (s *Service) clearScratch(c *chat) {
	dir := filepath.Join(s.scratch, c.id)
	c.mu.Lock()
	archived := c.record.Archived
	c.mu.Unlock()
	if !archived || !s.isScratch(dir) || s.othersWorkIn(c, dir) {
		return
	}
	c.mu.Lock()
	defer c.mu.Unlock()
	if !c.record.Archived || c.agent != nil || c.busyLocked() || c.opening || c.halting {
		return
	}
	if fi, err := os.Lstat(dir); err != nil || !fi.IsDir() {
		return
	}
	if err := os.Remove(dir); err == nil {
		c.logLocked().Info("chat's empty scratch folder removed")
	}
}

// clearOrphans removes the empty folders in <scratch> that are no chat's,
// archived chats' included (a chat that went before Nushi removed them),
// as the service starts, before any chat can start there. A folder with
// files stays, and is counted in one line of the log; a link, a file, or
// anything when the chats can't be read is left alone.
func (s *Service) clearOrphans() {
	if s.scratch == "" {
		return
	}
	entries, err := os.ReadDir(s.scratch)
	if err != nil {
		if !errors.Is(err, fs.ErrNotExist) {
			slog.Warn("chats: the scratch folders weren't read", "err", err)
		}
		return
	}
	stored, err := s.sessions.Sessions()
	if err != nil {
		return // which are known can't be told
	}
	known := map[string]bool{}
	resolved := realpath.Of(s.scratch)
	for _, r := range stored {
		known[r.ID] = true
		for _, f := range []string{r.Folder, realpath.Of(r.Folder)} {
			if filepath.Dir(f) == s.scratch || filepath.Dir(f) == resolved {
				known[filepath.Base(f)] = true
			}
		}
	}
	kept := 0
	for _, e := range entries {
		if !e.IsDir() || known[e.Name()] { // a link isn't a folder here: it's never followed
			continue
		}
		if os.Remove(filepath.Join(s.scratch, e.Name())) != nil {
			kept++
		}
	}
	if kept > 0 {
		slog.Info("chats: scratch folders of no chat kept, as they hold files", "count", kept)
	}
}
