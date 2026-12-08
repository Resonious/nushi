package pi

import (
	"bufio"
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"io/fs"
	"os"
	"os/exec"
	"path/filepath"
	"slices"
	"strconv"
	"strings"
	"time"

	acp "github.com/afrase/acp-go/unstable"

	"github.com/afrase/nushi/internal/model"
	"github.com/afrase/nushi/internal/procgroup"
	"github.com/afrase/nushi/internal/realpath"
	"github.com/afrase/nushi/internal/toolcall"
)

// Dirs is where Pi keeps its sessions: one JSON Lines file each, a header
// line ({"type":"session", id, cwd, parentSession for a fork}), then
// entries that make a tree.
// Trash is the program that moves a file to the Trash, if any.
type Dirs struct{ Sessions, Trash string }

// header is a session file's first line.
type header struct {
	Type   string `json:"type"`
	ID     string `json:"id"`
	Cwd    string `json:"cwd"`
	Parent string `json:"parentSession"`
}

// saved is a session file found, by its header.
type saved struct {
	header
	file    string
	updated time.Time
}

// all reads the header of every session file.
func (d Dirs) all() []saved {
	var out []saved
	_ = filepath.WalkDir(d.Sessions, func(path string, e fs.DirEntry, err error) error {
		if err != nil || !e.Type().IsRegular() || !strings.HasSuffix(path, ".jsonl") {
			return nil //nolint:nilerr // what can't be read is passed over: the rest still lists
		}
		if s, ok := read(path); ok {
			out = append(out, s)
		}
		return nil
	})
	return out
}

// read reads a session file's header.
func read(path string) (saved, bool) {
	f, err := os.Open(path) //nolint:gosec // a session file in Pi's sessions folder, read only
	if err != nil {
		return saved{}, false
	}
	defer f.Close() //nolint:errcheck // read-only
	fi, err := f.Stat()
	if err != nil || !fi.Mode().IsRegular() {
		return saved{}, false
	}
	line, _ := bufio.NewReader(io.LimitReader(f, 64<<10)).ReadBytes('\n')
	var h header
	if json.Unmarshal(line, &h) != nil || h.Type != "session" || h.ID == "" {
		return saved{}, false
	}
	return saved{header: h, file: path, updated: fi.ModTime()}, true
}

// named is the session id's file as Pi names it,
// `<folder>/<time>_<id>.jsonl` (docs/facts/pig.md), if one is there: its
// header alone is read, not every session's. An id that isn't a plain
// name isn't looked for so.
func (d Dirs) named(id string) []saved {
	if id == "" || strings.ContainsAny(id, `/\*?[]`) || id == "." || id == ".." {
		return nil
	}
	files, _ := filepath.Glob(filepath.Join(d.Sessions, "*", "*_"+id+".jsonl"))
	var out []saved
	for _, f := range files {
		if s, ok := read(f); ok && s.ID == id {
			out = append(out, s)
		}
	}
	return out
}

// find is the file of the session id, which must be in folder cwd: the
// file Pi named for it, else the one whose header says so (a file renamed,
// or Pi's names changed).
func (d Dirs) find(id, cwd string) (string, error) {
	found := d.named(id)
	if len(found) == 0 {
		found = d.all()
	}
	for _, s := range found {
		if s.ID != id {
			continue
		}
		if cwd != "" && realpath.Of(s.Cwd) != realpath.Of(cwd) {
			return "", fmt.Errorf("session %s is in %s, not %s", id, s.Cwd, cwd)
		}
		return s.file, nil
	}
	// ACP's "Resource not found": the chat's session is gone (agentproc.NotFound).
	return "", &acp.Error{Code: acp.ErrorCodeResourceNotFound, Message: "no session " + id}
}

// remove deletes the session id's file as Pi's /resume does: to the
// Trash (`trash`, macOS's), else for good.
func (d Dirs) remove(ctx context.Context, id string) error {
	file, err := d.find(id, "")
	if err != nil {
		return nil //nolint:nilerr // not found: gone already
	}
	if d.Trash != "" {
		cmd := exec.CommandContext(ctx, d.Trash, file) //nolint:gosec // trash, on a session file Pi keeps; file is absolute
		procgroup.Bound(cmd)
		_ = cmd.Run() // whether it went is checked next
		if _, err := os.Lstat(file); errors.Is(err, fs.ErrNotExist) {
			return nil
		}
	}
	return os.Remove(file)
}

// pageSize is how many sessions a list answers at most.
const pageSize = 50

// list answers session/list: the sessions in folder cwd (every folder's
// when ""), newest first, without forks; the cursor is an offset.
func (d Dirs) list(cwd, cursor string) acp.ListSessionsResponse {
	resolved := realpath.Of(cwd)
	var found []saved
	for _, s := range d.all() {
		if s.Parent == "" && (cwd == "" || realpath.Of(s.Cwd) == resolved) {
			found = append(found, s)
		}
	}
	slices.SortFunc(found, func(a, b saved) int { return b.updated.Compare(a.updated) })
	from, _ := strconv.Atoi(cursor)
	from = min(max(from, 0), len(found))
	page := found[from:min(from+pageSize, len(found))]
	resp := acp.ListSessionsResponse{Sessions: []acp.SessionInfo{}}
	for _, s := range page {
		title, messages := summary(s.file)
		resp.Sessions = append(resp.Sessions, acp.SessionInfo{SessionID: acp.SessionID(s.ID), Cwd: s.Cwd, Title: title,
			UpdatedAt: s.updated.UTC().Format(time.RFC3339), Meta: listMeta(messages)})
	}
	if next := from + len(page); next < len(found) {
		resp.NextCursor = strconv.Itoa(next)
	}
	return resp
}

// summary reads a session's title (the last name it was given, else its
// first message's first line) and how many messages it has.
func summary(file string) (title string, messages int) {
	f, err := os.Open(file) //nolint:gosec // a session file found in Pi's sessions folder
	if err != nil {
		return "", 0
	}
	defer f.Close() //nolint:errcheck // read-only
	r := bufio.NewReader(f)
	var first string
	for {
		line, err := r.ReadBytes('\n')
		var e struct {
			Type    string   `json:"type"`
			Name    *string  `json:"name"`
			Message *message `json:"message"`
		}
		if json.Unmarshal(line, &e) == nil {
			switch {
			case e.Type == "session_info" && e.Name != nil:
				title = *e.Name
			case e.Type == "message" && e.Message != nil && (e.Message.Role == "user" || e.Message.Role == "assistant"):
				messages++
				if first == "" && e.Message.Role == "user" {
					var text strings.Builder
					for _, b := range e.Message.blocks() {
						text.WriteString(b.Text)
					}
					first = text.String()
				}
			}
		}
		if err != nil {
			break
		}
	}
	if title == "" {
		title, _, _ = strings.Cut(strings.TrimSpace(first), "\n")
	}
	return title, messages
}

// entry is one of a session's entries; messages, compactions and
// extensions' todo lists show.
type entry struct {
	Type    string          `json:"type"`
	ID      string          `json:"id"`
	Parent  *string         `json:"parentId"`
	Message *message        `json:"message"`
	Summary string          `json:"summary"` // a compaction's
	Data    json.RawMessage `json:"data"`    // an extension's entry's
}

// branch reads the session p holds: the entries from its root to its
// leaf, the conversation as it stands.
func branch(ctx context.Context, p *proc) ([]entry, error) {
	var r struct {
		Entries []entry `json:"entries"`
		Leaf    *string `json:"leafId"`
	}
	if err := p.call(ctx, getEntries, &r); err != nil {
		return nil, err
	}
	byID := map[string]entry{}
	for _, e := range r.Entries {
		byID[e.ID] = e
	}
	var out []entry
	for id := r.Leaf; id != nil; {
		e, ok := byID[*id]
		if !ok {
			break
		}
		out = append(out, e)
		id = e.Parent
	}
	slices.Reverse(out)
	return out, nil
}

// sentMeta is a replayed message's _meta: when pi saved it (model.SentMeta).
func sentMeta(m *message) meta {
	return meta{model.SentMeta: time.UnixMilli(m.Timestamp).UTC().Format(time.RFC3339Nano)}
}

// replay sends the client the conversation of the session pi opened:
// the user's messages, the model's (its thinking, text and calls), the
// calls' results.
func (s *session) replay(ctx context.Context) error { //nolint:gocognit // one case per kind of message and content block
	entries, err := branch(ctx, s.p)
	if err != nil {
		return err
	}
	for _, e := range entries {
		m := e.Message
		switch e.Type {
		case "compaction":
			s.b.update(s.id, compacted(e))
		case "custom":
			if p := planOf(e.Data); p != nil {
				s.b.update(s.id, *p)
			}
		}
		if e.Type != "message" || m == nil {
			continue
		}
		var out []acp.SessionUpdate
		switch m.Role {
		case "user":
			var b strings.Builder
			for _, block := range m.blocks() {
				b.WriteString(block.Text)
			}
			if text := b.String(); text != "" {
				out = append(out, acp.SessionUpdate{SessionUpdate: "user_message_chunk", UserMessageChunk: &acp.ContentChunk{Meta: sentMeta(m),
					Content: acp.ContentBlock{Type: "text", Text: &acp.TextContent{Text: text}}}})
			}
		case "assistant":
			for _, b := range m.blocks() {
				switch b.Type {
				case "thinking", "text":
					if t := b.Text + b.Thinking; t != "" {
						u := chunk(b.Type == "thinking", t, messageID(m))
						if u.AgentMessageChunk != nil {
							u.AgentMessageChunk.Meta = sentMeta(m)
						}
						out = append(out, u)
					}
				case "toolCall":
					call := s.toolCall(b.ID, b.Name, b.Arguments, "in_progress", toolcall.Old{})
					out = append(out, acp.SessionUpdate{SessionUpdate: "tool_call", ToolCall: &call})
				}
			}
		case "toolResult":
			status := acp.ToolCallStatus("completed")
			if m.IsError {
				status = "failed"
			}
			u := acp.ToolCallUpdate{ToolCallID: acp.ToolCallID(m.ToolCallID), Status: status}
			if kindOf(m.ToolName) != "edit" || m.IsError {
				u.Content = toolcall.Text(output(m.ToolName, resultText(m.Content)))
			}
			out = append(out, toolcall.Update(u))
			if p := planOf(m.Details); p != nil {
				out = append(out, *p)
			}
		case "bashExecution": // a command the user ran (`!` in Pi's editor)
			id := "bash-" + e.ID
			call := acp.ToolCall{ToolCallID: acp.ToolCallID(id), Title: m.Command, Kind: "execute", Status: "completed", Content: toolcall.Text(toolcall.Fence(m.Output))}
			out = append(out, acp.SessionUpdate{SessionUpdate: "tool_call", ToolCall: &call})
		}
		for _, u := range out {
			s.b.update(s.id, u)
		}
	}
	return nil
}

// fork starts pi on the session id and forks it, whole, or after the
// turn that has the model's message after (pi forks before a message of
// the user's: the next one); pi then holds the fork, a new session.
func (b *bridge) fork(ctx context.Context, id acp.SessionID, cwd, after string) (*acp.ForkSessionResponse, error) {
	file := ""
	if s, err := b.session(id); err == nil {
		s.mu.Lock()
		file = s.file
		s.mu.Unlock()
	}
	if _, err := os.Stat(file); err != nil {
		if file, err = b.dirs.find(string(id), cwd); err != nil {
			return nil, err
		}
	}
	p, err := startProc(b.spawn, cwd, "--session", file)
	if err != nil {
		return nil, err
	}
	ctx, cancel := context.WithTimeout(ctx, openTimeout)
	defer cancel()
	s, opts, err := b.forkOn(ctx, p, cwd, after)
	if err != nil {
		p.abandon()
		return nil, err
	}
	return &acp.ForkSessionResponse{SessionID: acp.SessionID(s.id), ConfigOptions: opts}, nil
}

func (b *bridge) forkOn(ctx context.Context, p *proc, cwd, after string) (*session, []acp.SessionConfigOption, error) {
	var cmd command = cloneCmd
	if after != "" {
		entries, err := branch(ctx, p)
		if err != nil {
			return nil, nil, err
		}
		i := slices.IndexFunc(entries, func(e entry) bool {
			return e.Message != nil && e.Message.Role == "assistant" && messageID(e.Message) == after
		})
		if i < 0 {
			return nil, nil, errors.New("the session has no such message")
		}
		for _, e := range entries[i+1:] {
			if e.Message != nil && e.Message.Role == "user" {
				cmd = forkCmd{EntryID: e.ID}
				break
			}
		}
	}
	var r struct {
		Cancelled bool `json:"cancelled"`
	}
	if err := p.call(ctx, cmd, &r); err != nil {
		return nil, nil, err
	}
	if r.Cancelled {
		return nil, nil, errors.New("an extension cancelled the fork")
	}
	return b.start(ctx, p, cwd, fresh)
}
