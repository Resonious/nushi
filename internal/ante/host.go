package ante

import (
	"bufio"
	"crypto/rand"
	"encoding/json"
	"errors"
	"io"
	"strings"
	"sync"
	"time"

	"github.com/afrase/nushi/internal/agentproc"
)

// Spawn starts an Ante host (`ante serve --stdio`) in cwd.
type Spawn func(cwd string) (agentproc.Program, error)

// host is one `ante serve --stdio`: ops go in as JSON lines, events come
// out (Ante 0.2.14's protocol, crates/protocol-shape/src/msg.rs).
type host struct {
	in     io.WriteCloser
	kill   func()
	said   func() string // what it last wrote to stderr; nil: not kept
	events chan event    // closed when the host's output ends
	exited chan struct{} // closed after events

	mu sync.Mutex // orders writes
}

// event is one of the host's events: its variant's name ("TurnEnd") and
// payload (null for a unit variant such as "Goodbye"), and the op it
// answers, if any.
type event struct {
	Name    string
	Payload json.RawMessage
	Parent  string
}

func startHost(spawn Spawn, cwd string) (*host, error) {
	p, err := spawn(cwd)
	if err != nil {
		return nil, err
	}
	h := &host{in: p.In, kill: p.Kill, said: p.Said, events: make(chan event, 256), exited: make(chan struct{})}
	go h.read(p.Out)
	return h, nil
}

// read reads the host's output until it ends, or the host sends a line
// over agentproc.MaxRead (then it is killed).
func (h *host) read(out io.Reader) {
	defer close(h.exited)
	defer close(h.events)
	r := bufio.NewScanner(out)
	r.Buffer(nil, agentproc.MaxRead)
	for r.Scan() {
		if ev, ok := readEvent(r.Bytes()); ok {
			h.events <- ev
		}
	}
	if err := r.Err(); err != nil {
		warnf("stopped reading Ante's host: %v", err) // bufio.Scanner: token too long
		h.kill()
	}
}

// readEvent reads an event's line, of the host's output or a saved log.
func readEvent(line []byte) (event, bool) {
	var msg struct {
		Event  json.RawMessage `json:"event"`
		Parent string          `json:"parent"`
	}
	if json.Unmarshal(line, &msg) != nil || msg.Event == nil { // Unmarshal copies what it keeps
		return event{}, false
	}
	name, payload := variant(msg.Event)
	return event{Name: name, Payload: payload, Parent: msg.Parent}, true
}

// variant reads an externally tagged enum: "Name", or {"Name": payload}.
func variant(raw json.RawMessage) (string, json.RawMessage) {
	var name string
	if json.Unmarshal(raw, &name) == nil {
		return name, nil
	}
	var m map[string]json.RawMessage
	if json.Unmarshal(raw, &m) == nil && len(m) == 1 {
		for k, v := range m {
			return k, v
		}
	}
	return "", nil
}

// send writes an op ("Interrupt", or {"UserInput": "hi"}) under a new id
// (write takes the id when the caller needs it: the events an op causes
// carry it as their parent, and an input's id is also its turn's).
func (h *host) send(op any) error {
	return h.write(opID(), op)
}

// write writes an op under the id given (from opID).
func (h *host) write(id string, op any) error {
	b, err := json.Marshal(map[string]any{"op": op, "id": id})
	if err != nil {
		return err
	}
	h.mu.Lock()
	defer h.mu.Unlock()
	if _, err := h.in.Write(append(b, '\n')); err != nil {
		return h.stopped("has stopped")
	}
	return nil
}

// stopped is an error saying what happened to the host ("has stopped"),
// and why if it said.
func (h *host) stopped(what string) error {
	msg := "Ante's host " + what
	if h.said != nil {
		if why := h.said(); why != "" {
			msg += ": " + why
		}
	}
	return errors.New(msg)
}

func opID() string { return "op_" + ulid() }

// said is the words of an Error's payload: the text itself until Ante
// 0.4, from then its headline and, each on a line under it, its details
// (`{headline, details}`; docs/facts/ante.md).
func said(payload json.RawMessage) string {
	var text string
	if json.Unmarshal(payload, &text) == nil {
		return text
	}
	var n struct {
		Headline string   `json:"headline"`
		Details  []string `json:"details"`
	}
	_ = json.Unmarshal(payload, &n)
	return strings.Join(append([]string{n.Headline}, n.Details...), "\n")
}

// stopGrace is how long a host has to end once asked, before it is
// killed: less than the 5 s the daemon gives the bridge (chats'
// StopGrace), so the bridge ends it itself, gently if it can, before the
// daemon kills the bridge's process group, the host in it. A variable
// only so a test can shorten it.
var stopGrace = 3 * time.Second

// stop ends the host: Shutdown, then its input closes (EOF is Shutdown
// too); it is killed if its output hasn't ended after grace. Its events
// must be read meanwhile.
func (h *host) stop(grace time.Duration) {
	_ = h.send("Shutdown") // stopping: a dead host is stopped already
	_ = h.in.Close()
	select {
	case <-h.exited:
	case <-time.After(grace):
	}
	h.kill()
}

// abandon stops a host whose events nobody reads (one whose session
// didn't open), reading them meanwhile as stop needs: else its reader
// waits on a full channel for good, and stop waits out its grace.
func (h *host) abandon() {
	go func() {
		for range h.events {
		}
	}()
	h.stop(time.Second)
}

// ulid is a new ULID, as Ante's ids need: 48 bits of milliseconds, then 80
// random bits, in Crockford's base32.
func ulid() string {
	const digits = "0123456789ABCDEFGHJKMNPQRSTVWXYZ"
	var b [16]byte
	ms := uint64(time.Now().UnixMilli())
	for i := 5; i >= 0; i-- {
		b[i], ms = byte(ms), ms>>8
	}
	rand.Read(b[6:])
	var s strings.Builder
	var acc, bits uint
	// 128 bits make 26 digits: the first holds 3 bits, as a ULID's does.
	acc, bits = 0, 2
	for _, x := range b {
		acc, bits = acc<<8|uint(x), bits+8
		for bits >= 5 {
			bits -= 5
			s.WriteByte(digits[acc>>bits&31])
		}
	}
	return s.String()
}

// isSessionID says id is one of Ante's session ids: "ses_" and a ULID.
func isSessionID(id string) bool { return isID("ses_", id) }

// isSubagentID says id is Ante's id for a subagent: "suba_" and a ULID.
func isSubagentID(id string) bool { return isID("suba_", id) }

func isID(prefix, id string) bool {
	rest, ok := strings.CutPrefix(id, prefix)
	if !ok || len(rest) != 26 {
		return false
	}
	for _, r := range rest {
		if !strings.ContainsRune("0123456789ABCDEFGHJKMNPQRSTVWXYZ", r) {
			return false
		}
	}
	return true
}
