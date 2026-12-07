package remote

import (
	"context"
	"crypto/ed25519"
	"crypto/rand"
	"encoding/base64"
	"encoding/binary"
	"encoding/json"
	"errors"
	"fmt"
	"log/slog"
	"net/url"
	"strings"
	"time"
	"unicode"

	"github.com/flynn/noise"

	"github.com/afrase/nushi/noiseconn"
)

// pairing is a QR code being shown: a one-time rendezvous id (and its
// listen key) and secret.
type pairing struct {
	id      string
	listen  ed25519.PrivateKey
	static  noise.DHKey // the daemon's key, which the QR code holds
	psk     []byte
	expires time.Time
	cancel  context.CancelFunc
	// Once a phone holding the secret has connected:
	name, code string
	answer     chan answer
}

// answer is ConfirmPairing's: Allow or Deny, and whether this Mac's own
// pairing dialog gave it (here), not something else holding the token.
type answer struct{ allow, here bool }

// StartPairing makes a one-time id and secret and waits at the relay for a
// phone, until the pairing's wait has passed; it returns the QR code's
// text. A pairing already under way ends.
//
//nolint:contextcheck // a pairing waits for its phone after the request returns, as long as the service
func (s *Service) StartPairing() (string, error) {
	s.mu.Lock()
	defer s.mu.Unlock()
	if !s.settings.On {
		return "", errors.New("remote access is off")
	}
	if s.unfinished != nil {
		return "", errResetting
	}
	s.endPairing()
	psk := make([]byte, 32)
	rand.Read(psk)
	ctx, cancel := context.WithCancel(s.ctx)
	listen := newListenKey()
	p := &pairing{id: listenID(listen), listen: listen, static: s.key, psk: psk, expires: time.Now().Add(s.timing.pairing), cancel: cancel, answer: make(chan answer, 1)}
	s.pairing = p
	s.changed()
	slog.Info("pairing started", "until", p.expires.Format(time.TimeOnly))
	relayURL := s.settings.Relay
	s.goLocked(func() { s.pair(ctx, p, relayURL) })
	q := url.Values{"r": {s.settings.Relay}, "i": {p.id}, "k": {b64(s.key.Public)}, "s": {b64(psk)}}
	return "nushi://pair?" + q.Encode(), nil
}

func b64(b []byte) string { return base64.RawURLEncoding.EncodeToString(b) }

// PairingLink is a QR code's pairing (StartPairing's) as a link to the
// relay's web app, which iOS's Camera opens (ADR 0054): the same
// parameters, in the fragment, so they never reach a server. A ws:// relay
// (one run locally) serves it over http.
func PairingLink(qr string) (string, error) {
	q, err := url.Parse(qr)
	if err != nil || q.Scheme != "nushi" || q.Host != "pair" {
		return "", errors.New("not a pairing code")
	}
	relay, err := url.Parse(q.Query().Get("r"))
	if err != nil || relay.Host == "" {
		return "", errors.New("the pairing code names no relay")
	}
	web := url.URL{Scheme: "https", Host: relay.Host, Path: "/"}
	if relay.Scheme == "ws" {
		web.Scheme = "http"
	}
	return web.String() + "#pair?" + q.RawQuery, nil // the query as escaped
}

// ConfirmPairing answers the phone that connected, whose code is code;
// here says the Mac app's own pairing dialog allowed it (ADR 0159): a
// device paired without it is marked unconfirmed.
func (s *Service) ConfirmPairing(code string, allow, here bool) error {
	s.mu.Lock()
	defer s.mu.Unlock()
	p := s.pairing
	if p == nil || p.code == "" || p.code != code {
		return errors.New("no phone is waiting with that code")
	}
	select {
	case p.answer <- answer{allow, here}:
	default:
	}
	return nil
}

// endPairing ends the pairing under way, if any. Called with s.mu.
func (s *Service) endPairing() {
	if s.pairing != nil {
		s.pairing.cancel()
		s.pairing = nil
		s.changed()
	}
}

// pair waits on p's id for a phone with p's secret, until p expires. The
// first that completes IKpsk1 uses the pairing up, whatever happens next:
// one that then sends no name ends it, so whoever holds the secret gets one
// code, not a code per try. Otherwise the user allows or denies the phone.
func (s *Service) pair(ctx context.Context, p *pairing, relayURL string) {
	defer func() {
		s.mu.Lock()
		if s.pairing == p {
			s.endPairing()
		}
		s.mu.Unlock()
	}()
	waiting, cancel := context.WithDeadline(ctx, p.expires)
	defer cancel()
	for waiting.Err() == nil {
		conn, hello, used := s.meet(waiting, p, relayURL)
		if used && conn == nil {
			slog.Info("pairing used up by a phone that sent no name")
			return
		}
		if conn == nil {
			continue
		}
		stop := context.AfterFunc(ctx, func() { _ = conn.Close() })
		defer stop() //nolint:gocritic,revive // every path from here returns: it runs once
		code, name := codeOf(conn.Hash()), cleanName(hello.Name)
		s.mu.Lock()
		p.name, p.code = name, code
		s.changed()
		s.mu.Unlock()
		slog.Info("pairing: a phone waits for Allow")
		var a answer
		select {
		case a = <-p.answer:
		case <-time.After(s.timing.confirm):
		case <-ctx.Done():
			return
		}
		// Allow can come as the pairing ends (a revoke, remote access
		// off, another relay): the device is kept only while it's still
		// under way, and dropped again if the phone can't be told.
		s.mu.Lock()
		var id string
		var err error
		allow := a.allow
		if allow {
			if s.pairing != p {
				err = errEnded
			} else {
				id, err = s.add(name, conn.Peer(), !a.here)
			}
		}
		daemon := s.id
		s.mu.Unlock()
		if !allow || err != nil {
			slog.Info("pairing refused", "allowed", allow, "err", err)
			reply, _ := json.Marshal(map[string]string{"error": "refused"})
			_, _ = conn.Write(reply) // refused either way
			_ = conn.Close()
			return
		}
		reply, _ := json.Marshal(map[string]string{"daemon": daemon})
		if _, err := conn.Write(reply); err != nil {
			s.unpair(id) // the phone never heard it was paired
			_ = conn.Close()
			return
		}
		if !stop() { // ended once told: paired, and the phone dials back
			_ = conn.Close()
			return
		}
		slog.Info("device paired", "device", id, "here", a.here)
		s.paired(name)
		s.announce(id, name)
		s.wg.Go(func() { s.run(conn, id, daemon) }) // pair is one of wg's
		return
	}
}

// paired moves a reset's notice on once a phone named name has been
// paired since (afterPairing): a startOver's has done its work, a reset by
// hand's once every device it named has paired again.
func (s *Service) paired(name string) {
	s.mu.Lock()
	defer s.mu.Unlock()
	reset := s.reset
	next := afterPairing(s.notice(), name)
	if next == reset {
		return
	}
	s.reset = next
	if err := s.saveKey(s.listen, s.moving); err != nil {
		s.reset = reset // said again after a restart rather than lost
		slog.Warn("remote access: the reset couldn't be cleared", "err", err)
		return
	}
	s.changed()
}

// errEnded refuses an Allow that came as its pairing ended.
var errEnded = errors.New("the pairing ended")

// hello is a phone's first message when pairing: its name. The web app
// also sends "kind": "web", from when a native app was planned; every
// device is the web app (ADR 0054), so it isn't read.
type hello struct{ Name string }

// meet waits for one phone on p's id and runs the handshake. It returns
// the channel and the phone's hello, or nil; used says the handshake
// completed (the phone held the secret) even if no name came.
func (s *Service) meet(ctx context.Context, p *pairing, relayURL string) (conn *noiseconn.Conn, h hello, used bool) {
	c, err := s.dialer.Listen(ctx, relayURL, p.listen)
	if err != nil {
		sleep(ctx, jitter(2*time.Second))
		return nil, h, false
	}
	stop := context.AfterFunc(ctx, func() { _ = c.Close() })
	defer stop()
	if c.Wait() != nil {
		_ = c.Close()
		return nil, h, false
	}
	timer := time.AfterFunc(s.timing.handshake, func() { _ = c.Close() })
	defer timer.Stop()
	conn, err = noiseconn.Respond(c, noiseconn.Config{Static: p.static, Prologue: prologue(p.id), PSK: p.psk},
		func([]byte) error { return nil })
	if err != nil {
		return nil, h, false
	}
	// The phone's first transport message is its name.
	buf := make([]byte, noiseconn.MaxPlaintext)
	n, err := conn.Read(buf)
	if err != nil || json.Unmarshal(buf[:n], &h) != nil || !timer.Stop() || !stop() {
		_ = conn.Close()
		return nil, h, true
	}
	return conn, h, true
}

// codeOf is the six digits both screens show, from the handshake hash.
func codeOf(hash []byte) string {
	n := binary.BigEndian.Uint64(hash[:8]) % 1_000_000
	return fmt.Sprintf("%03d %03d", n/1000, n%1000)
}

// cleanName keeps a phone's name to 40 printable characters.
func cleanName(name string) string {
	name = strings.TrimSpace(strings.Map(func(r rune) rune {
		if unicode.IsControl(r) || unicode.In(r, unicode.Cf, unicode.Zl, unicode.Zp) {
			return -1
		}
		return r
	}, name))
	if r := []rune(name); len(r) > 40 {
		name = string(r[:40])
	}
	if name == "" {
		return "A phone"
	}
	return name
}
