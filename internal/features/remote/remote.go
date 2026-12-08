// Package remote is remote access (ADRs 0033, 0034): when it's on, the
// daemon waits at a relay for paired phones, which reach the API through
// a Noise channel; it pairs phones and revokes them.
package remote

import (
	"context"
	"crypto/ed25519"
	"crypto/rand"
	"errors"
	"log/slog"
	"math/big"
	"net"
	"net/url"
	"slices"
	"sync"
	"time"

	"github.com/flynn/noise"

	"github.com/afrase/nushi/internal/model"
	"github.com/afrase/nushi/noiseconn"
	"github.com/afrase/nushi/relay"
)

// Store keeps remote access on disk.
type Store interface {
	Remote() (model.RemoteSettings, error)
	SaveRemote(model.RemoteSettings) error
	RemoteKey() (model.RemoteKey, bool, error)
	SaveRemoteKey(model.RemoteKey) error
	Devices() ([]model.Device, error)
	SaveDevices([]model.Device) error
	VAPIDKey() (model.VAPIDKey, bool, error)
	SaveVAPIDKey(model.VAPIDKey) error
	// SetAside is the name a file was set aside as when it was read, as it
	// didn't parse, or "".
	SetAside(name string) string
}

// keyFiles are the files remote access starts over without when one
// doesn't parse (startOver).
var keyFiles = []string{"remote-key.json", "devices.json", "vapid.json"}

// MaxConns caps the live connections, and apart from them the handshakes
// not yet past their first transport message: a dishonest relay can hand
// the daemon a replayed first message as fast as it listens (ADR 0033).
const MaxConns = 16

// timing is remote access's waits: a field of the service, not package
// variables, so a test's shorter ones touch no other test's goroutines.
type timing struct {
	handshake  time.Duration // from a dialer's first message to its first transport message
	pairing    time.Duration // a QR code's life
	confirm    time.Duration // for Allow or Deny once a phone has connected
	maxBackoff time.Duration // the most between tries at the relay
	push       time.Duration // how long one push may take
	// viewLease is how long a device's open chat counts after it last
	// said so: the phone says it again with each ping while it shows, so
	// a phone put away (whose last word may never have left) gets pushes
	// soon.
	viewLease time.Duration
	// finished is how long a turn's end waits before it's pushed: a queued
	// message's turn starting meanwhile means the agent goes on.
	finished time.Duration
	// moving is how long the daemon still waits at an id it gave up, for
	// the devices that haven't moved to the new one; after it they pair
	// again.
	moving time.Duration
}

func defaultTiming() timing {
	return timing{handshake: 10 * time.Second, pairing: 5 * time.Minute, confirm: 2 * time.Minute, maxBackoff: 30 * time.Second,
		push: 30 * time.Second, viewLease: 40 * time.Second, finished: 2 * time.Second, moving: 30 * 24 * time.Hour}
}

// Service is remote access.
type Service struct {
	st      Store
	dialer  *relay.Dialer
	serve   func(net.Conn)       // runs the API on a device's channel
	awake   func() (stop func()) // keeps the Mac from idle sleep
	publish func(model.Event)
	timing  timing
	// ctx ends with Close, and with it everything the service started,
	// which wg counts: Close returns once they have.
	ctx    context.Context //nolint:containedctx // the service's life, which Close ends
	cancel context.CancelFunc
	wg     sync.WaitGroup
	// pending holds a slot for each handshake until it ends: link waits
	// for one before it answers a dialer and listens again.
	pending chan struct{}

	mu     sync.Mutex
	closed bool // Close was called: nothing more starts
	// seenMoved says a device's last-seen time moved since the service
	// started: seen keeps it in memory, and Close writes it.
	seenMoved bool
	key       noise.DHKey        // the daemon's Noise key at id (each id given up keeps its own)
	listen    ed25519.PrivateKey // proves to the relay the daemon may listen at id
	id        string
	moving    []model.Moving // ids given up, still waited on for some devices
	settings  model.RemoteSettings
	state     string
	err       string
	stopLink  context.CancelFunc // every wait at the relay
	stopAwake func()
	devices   []model.Device
	conns     map[*noiseconn.Conn]string // live connections and their devices
	pairing   *pairing
	push      *Push           // nil until UsePush
	views     map[string]view // the chat each device shows
	notes     notifier        // Follow's own
	// told holds the devices told id (Remote's rendezvous) since it became
	// the daemon's: connected at any id, or paired, since. Once id is
	// given up they may dial it. Kept in memory: after a start every
	// device counts, as nothing says which weren't.
	told map[string]bool
	// reset is set while remote access has started over and no phone has
	// been paired since (startOver), or after a reset by hand until the
	// devices it names have paired again or moved (Reset); it's kept in
	// remote-key.json.
	reset *model.RemoteReset
	// unfinished is set while a reset by hand is unfinished, and vapid
	// holds the VAPID key it still has to save (Reset); it is kept in
	// remote-key.json.
	unfinished *model.ResetFinish
	vapid      model.VAPIDKey
	// yield ends the waits at ids given up when the own id's fails
	// (giveWay), and giveUp ends it.
	yield  context.Context //nolint:containedctx // a signal the waits share, as long as the service
	giveUp context.CancelFunc
}

// New loads remote access and, if it was on, starts it.
func New(st Store, dialer *relay.Dialer, serve func(net.Conn), awake func() func(), publish func(model.Event)) (*Service, error) {
	return newService(st, dialer, serve, awake, publish, defaultTiming())
}

func newService(st Store, dialer *relay.Dialer, serve func(net.Conn), awake func() func(), publish func(model.Event), tm timing) (*Service, error) {
	// A file that can't be read at all (permissions, I/O) is an error, and
	// the daemon doesn't start: it may be fine once the fault passes, and
	// starting over would cost every phone its pairing. One that doesn't
	// parse has been set aside, and reads as none (startOver).
	k, ok, err := st.RemoteKey()
	if err != nil {
		return nil, err
	}
	devices, err := st.Devices()
	if err != nil {
		return nil, err
	}
	if _, _, err := st.VAPIDKey(); err != nil {
		return nil, err
	}
	if reset := startOver(st); reset != nil {
		k, ok, devices = model.RemoteKey{Reset: reset}, false, nil
		if err := st.SaveDevices([]model.Device{}); err != nil {
			return nil, err
		}
	}
	if k.Finish != nil { // a reset by hand stopped halfway: its key is saved
		devices = keptOnly(devices, k.Finish)
		if err := finishReset(st, &k, devices, model.VAPIDKey{}); err != nil {
			return nil, err
		}
		slog.Info("remote access reset finished at start", "kept", len(devices))
	}
	if !ok {
		key, err := noiseconn.NewKey()
		if err != nil {
			return nil, err
		}
		k.Private, k.Public = key.Private, key.Public
	}
	if len(k.Listen) != ed25519.PrivateKeySize { // new, or from before the listen key: its phones pair again
		k.Listen = newListenKey()
		if err := st.SaveRemoteKey(k); err != nil {
			return nil, err
		}
	}
	for i := range k.Moving { // given up before the Noise key moved too: it was the daemon's
		if len(k.Moving[i].Private) == 0 {
			k.Moving[i].Private, k.Moving[i].Public = k.Private, k.Public
		}
	}
	// An older daemon listed an id per revoke, past maxMoving.
	if kept := newest(slices.Clone(k.Moving)); len(kept) != len(k.Moving) {
		k.Moving = kept
		if err := st.SaveRemoteKey(k); err != nil {
			return nil, err
		}
	}
	settings, err := st.Remote()
	if err != nil {
		return nil, err
	}
	s := &Service{st: st, dialer: dialer, serve: serve, awake: awake, publish: publish, timing: tm,
		key: noise.DHKey{Private: k.Private, Public: k.Public}, listen: k.Listen, id: listenID(k.Listen), moving: k.Moving,
		settings: settings, state: "off", devices: devices, conns: map[*noiseconn.Conn]string{}, views: map[string]view{},
		pending: make(chan struct{}, MaxConns), told: map[string]bool{}, reset: k.Reset}
	for _, d := range devices {
		s.told[d.ID] = true
	}
	s.ctx, s.cancel = context.WithCancel(context.Background())
	s.mu.Lock()
	s.apply()
	s.mu.Unlock()
	return s, nil
}

// startOver says whether remote access starts over, as one of its files
// didn't parse and was set aside. The daemon's key and its paired devices
// go together: a phone knows the daemon only by its key and id, and the
// daemon a phone only by its entry in the list, so either kept without
// the other would list phones that can never connect, or wait at ids for
// phones it no longer knows. So any one set aside starts both over: a
// fresh key and id, no devices, every phone paired again. The Web Push key
// is made anew only when it was the one set aside (usePush, which then
// forgets the subscriptions); kept, it belongs to no phone once they're
// all gone.
func startOver(st Store) *model.RemoteReset {
	var files []string
	for _, name := range keyFiles {
		if aside := st.SetAside(name); aside != "" {
			files = append(files, aside)
		}
	}
	if len(files) == 0 {
		return nil
	}
	slog.Warn("remote access starts over: phones pair again", "set_aside", files)
	return &model.RemoteReset{At: time.Now(), Files: files}
}

func newListenKey() ed25519.PrivateKey {
	_, k, _ := ed25519.GenerateKey(rand.Reader)
	return k
}

// listenID is the rendezvous id at the relay that only listen's holder can
// listen on.
func listenID(listen ed25519.PrivateKey) string {
	return relay.ListenID(listen.Public().(ed25519.PublicKey)) //nolint:forcetypeassert // an ed25519 key's Public is an ed25519.PublicKey
}

// prologue binds a handshake to the rendezvous id it runs on.
func prologue(id string) []byte { return []byte("nushi-remote/1\x00" + id) }

// Get says how remote access stands.
func (s *Service) Get() model.Remote {
	s.mu.Lock()
	defer s.mu.Unlock()
	return s.snapshot()
}

func (s *Service) snapshot() model.Remote {
	r := model.Remote{RemoteSettings: s.settings, State: s.state, Error: s.err, Rendezvous: s.id, Key: s.key.Public}
	if n := s.notice(); n != nil {
		reset := *n
		reset.PairAgain, reset.Unfinished, reset.NotMoved = slices.Clone(n.PairAgain), s.unfinished != nil, s.notMovedLocked()
		reset.Kept = nil
		r.Reset = &reset
	}
	for _, d := range s.devices {
		for _, id := range s.conns {
			d.Connected = d.Connected || id == d.ID
		}
		r.Devices = append(r.Devices, d)
	}
	if p := s.pairing; p != nil {
		r.Pairing = &model.Pairing{Name: p.name, Code: p.code}
	}
	return r
}

// changed tells the clients. Called with s.mu.
func (s *Service) changed() {
	r := s.snapshot()
	s.publish(model.Event{Remote: &r})
}

// Set turns remote access on or off, through relay.
func (s *Service) Set(on bool, relayURL string) error {
	if on {
		if u, err := url.Parse(relayURL); err != nil || (u.Scheme != "ws" && u.Scheme != "wss") || u.Host == "" {
			return errors.New("the relay must be a ws:// or wss:// URL")
		}
	}
	s.mu.Lock()
	defer s.mu.Unlock()
	next := model.RemoteSettings{On: on, Relay: relayURL}
	if next == s.settings {
		return nil
	}
	if err := s.st.SaveRemote(next); err != nil {
		return err
	}
	s.settings = next
	s.apply()
	return nil
}

// apply starts or stops the link to match the settings: a new relay starts
// it again. Called with s.mu.
func (s *Service) apply() {
	if s.stopLink != nil {
		s.stopLink()
		s.stopLink = nil
	}
	s.endPairing()
	for c := range s.conns {
		_ = c.Close()
	}
	if !s.settings.On {
		if s.stopAwake != nil {
			s.stopAwake()
			s.stopAwake = nil
		}
		if s.state != "off" {
			slog.Info("remote access off")
		}
		s.state, s.err = "off", ""
		s.changed()
		return
	}
	if s.stopAwake == nil {
		s.stopAwake = s.awake()
	}
	s.state, s.err = "connecting", ""
	s.changed()
	slog.Info("remote access on", "relay", s.settings.Relay)
	s.relink()
}

// Close stops remote access for the daemon's end, leaving it on, and
// returns once everything it started has stopped. It writes the devices'
// last-seen times, which [Service.seen] keeps only in memory, the
// devices connected now as seen now; nothing is written after it, as a
// device's channel ends later, when the API closes it.
func (s *Service) Close() {
	s.mu.Lock()
	if s.closed {
		s.mu.Unlock()
		s.wg.Wait()
		return
	}
	now, connected := time.Now(), false
	for i, d := range s.devices {
		if s.connectedLocked(d.ID) {
			s.devices[i].LastSeen, connected = now, true
		}
	}
	if connected || s.seenMoved {
		_ = s.st.SaveDevices(s.devices) // the time is a convenience
	}
	s.closed = true
	s.settings.On = false
	s.apply()
	s.cancel()
	s.mu.Unlock()
	s.wg.Wait()
}

// goLocked runs f in a goroutine Close waits for, unless the service is
// closed. Called with s.mu.
func (s *Service) goLocked(f func()) bool {
	if s.closed {
		return false
	}
	s.wg.Go(f)
	return true
}

// setState tells how the wait on id stands, which counts only for the
// daemon's own id.
func (s *Service) setState(ctx context.Context, id, state, err string) {
	s.mu.Lock()
	defer s.mu.Unlock()
	if ctx.Err() != nil || id != s.id || s.state == state && s.err == err {
		return
	}
	s.state, s.err = state, err
	s.changed()
	if err != "" {
		slog.Warn("relay "+state, "err", err)
	} else {
		slog.Info("relay " + state)
	}
}

// link waits at the relay for phones on listen's id, one waiting
// connection at a time, until ctx ends or the id is given up; a failed
// connection is tried again after a backoff. A wait at an id given up
// comes after the daemon's own (behindOwn).
func (s *Service) link(ctx context.Context, relayURL string, listen ed25519.PrivateKey) {
	id := listenID(listen)
	backoff := time.Second
	for ctx.Err() == nil && s.waits(id) {
		yield, ok := s.behindOwn(id)
		if !ok {
			sleep(ctx, jitter(backoff))
			backoff = min(2*backoff, s.timing.maxBackoff)
			continue
		}
		c, err := s.dialer.Listen(ctx, relayURL, listen)
		if err != nil {
			wait := jitter(backoff)
			s.giveWay(id)
			s.setState(ctx, id, "error", err.Error())
			slog.Info("relay: trying again", "in", wait.Round(time.Second), "id", short(id))
			sleep(ctx, wait)
			backoff = min(2*backoff, s.timing.maxBackoff)
			continue
		}
		s.setState(ctx, id, "connected", "")
		since := time.Now()
		stop := context.AfterFunc(ctx, func() { _ = c.Close() })
		stopYield := func() bool { return false }
		if yield != nil {
			stopYield = context.AfterFunc(yield, func() { _ = c.Close() }) //nolint:contextcheck // yield is the service's (behindOwn), a signal beside ctx
		}
		err = c.Wait()
		stop()
		stopYield()
		// A wait that held a while starts the backoff over; one dropped at
		// once (another daemon with this key taking its place, a relay
		// turning it away) keeps backing off rather than flap each second.
		if err == nil || time.Since(since) > 10*time.Second {
			backoff = time.Second
		}
		if err != nil {
			// The relay ended the wait (its limit, a restart) or the network
			// went: wait again, at a random moment so many daemons don't
			// come back at once. The Mac shows it reconnecting meanwhile.
			wait := jitter(backoff)
			slog.Info("relay dropped the wait", "err", err, "id", short(id), "again_in", wait.Round(time.Second))
			s.setState(ctx, id, "reconnecting", err.Error())
			_ = c.Close()
			sleep(ctx, wait)
			backoff = min(2*backoff, s.timing.maxBackoff)
			continue
		}
		// The handshake takes a slot before the id listens again, so a
		// relay handing over replayed first messages gets at most MaxConns
		// answered at once (ADR 0033). The waits take none: one per id,
		// they'd leave the daemon's own id none to answer in.
		select {
		case s.pending <- struct{}{}:
		case <-ctx.Done():
			_ = c.Close()
			return
		}
		s.wg.Go(func() { // link is one of wg's: Close can't be waiting at zero
			defer func() { <-s.pending }()
			s.accept(ctx, c, id)
		})
	}
}

// short is an id's start, enough to tell the daemon's waits apart in the
// log.
func short(id string) string { return id[:min(8, len(id))] }

// jitter is d, give or take half.
func jitter(d time.Duration) time.Duration {
	n, _ := rand.Int(rand.Reader, big.NewInt(int64(d)))
	return d/2 + time.Duration(n.Int64())
}

func sleep(ctx context.Context, d time.Duration) {
	select {
	case <-ctx.Done():
	case <-time.After(d):
	}
}
