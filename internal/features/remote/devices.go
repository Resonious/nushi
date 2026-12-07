package remote

import (
	"bytes"
	"context"
	"crypto/sha256"
	"encoding/hex"
	"errors"
	"log/slog"
	"net"
	"slices"
	"time"

	"github.com/afrase/nushi/internal/model"
	"github.com/afrase/nushi/noiseconn"
	"github.com/afrase/nushi/relay"
)

var errUnknown = errors.New("not a paired device")

// accept runs IK with a phone that came to id: only a paired device's key
// gets an answer (on an id given up, only a device still to move), and it
// counts as connected once its first transport message decrypts. It
// returns once the handshake has ended, and runs the API in a goroutine.
func (s *Service) accept(ctx context.Context, c *relay.Conn, id string) {
	timer := time.AfterFunc(s.timing.handshake, func() { _ = c.Close() })
	defer timer.Stop()
	stop := context.AfterFunc(ctx, func() { _ = c.Close() })
	defer stop()
	key, ok := s.staticKey(id)
	if !ok { // given up meanwhile
		_ = c.Close()
		return
	}
	conn, err := noiseconn.Respond(c, noiseconn.Config{Static: key, Prologue: prologue(id)}, func(peer []byte) error {
		if s.device(peer, id) == "" {
			return errUnknown
		}
		return nil
	})
	if err != nil || conn.Peek() != nil || !timer.Stop() || !stop() {
		if err != nil {
			slog.Info("device rejected", "err", err)
		}
		_ = c.Close()
		return
	}
	s.wg.Go(func() { s.run(conn, s.device(conn.Peer(), id), id) }) // accept is one of wg's
}

// device names the paired device with key that may come to id, or "".
func (s *Service) device(key []byte, id string) string {
	s.mu.Lock()
	defer s.mu.Unlock()
	for _, d := range s.devices {
		if bytes.Equal(d.Key, key) && (id == s.id || s.mayMove(d.ID, id)) {
			return d.ID
		}
	}
	return ""
}

// run serves the API to device on conn, which came to id, until it
// closes, if the device is still paired and the cap allows.
func (s *Service) run(conn *noiseconn.Conn, device, id string) {
	s.mu.Lock()
	i := s.deviceIndexLocked(device)
	if n := len(s.conns); i < 0 || !s.settings.On || n >= MaxConns {
		s.mu.Unlock()
		slog.Info("device turned away", "device", device, "connections", n)
		_ = conn.Close()
		return
	}
	slog.Info("device connected", "device", device, "moved", id != s.id)
	s.conns[conn] = device
	s.told[device] = true // Remote tells it s.id
	if id == s.id {
		s.moved(device)
	}
	s.seen(i)
	s.mu.Unlock()
	s.serve(&served{Conn: conn, s: s, device: device})
}

// seen moves device i's last-seen time and tells the clients. It writes
// nothing: the time is a convenience, kept in memory until the next write
// of the devices or [Service.Close], so a phone connecting holds s.mu,
// which chats wait on at each turn's end, across no fsync, and a channel
// that ends after Close writes nothing (the file may be the next daemon's
// by then). A crash loses only the times since the last write. Called
// with s.mu.
func (s *Service) seen(i int) {
	s.devices[i].LastSeen = time.Now()
	s.seenMoved = true
	s.changed()
}

// served is a device's channel given to the API; closing it forgets it.
type served struct {
	*noiseconn.Conn
	s      *Service
	device string
}

// Device is the paired device at the channel's other end.
func (c *served) Device() string { return c.device }

func (c *served) Close() error {
	s := c.s
	s.mu.Lock()
	if device, ok := s.conns[c.Conn]; ok {
		delete(s.conns, c.Conn)
		if !s.connectedLocked(device) {
			delete(s.views, device)
		}
		slog.Info("device disconnected", "device", device)
		if i := s.deviceIndexLocked(device); i >= 0 {
			s.seen(i)
		}
	}
	s.mu.Unlock()
	return c.Conn.Close()
}

var _ net.Conn = (*served)(nil)

// add pairs a device with key; unconfirmed marks one this Mac's own
// pairing dialog didn't allow. A key paired already keeps its first
// pairing's date: a reset keeps only devices paired before the lost one,
// which would otherwise look newer by pairing its own key again. Called
// with s.mu.
func (s *Service) add(name string, key []byte, unconfirmed bool) (string, error) {
	sum := sha256.Sum256(key)
	d := model.Device{ID: hex.EncodeToString(sum[:8]), Name: name, Key: key, Paired: time.Now(), Unconfirmed: unconfirmed}
	if i := s.deviceIndexLocked(d.ID); i >= 0 {
		d.Paired = s.devices[i].Paired
	}
	devices := append(slices.DeleteFunc(slices.Clone(s.devices), func(o model.Device) bool { return o.ID == d.ID }), d)
	if err := s.st.SaveDevices(devices); err != nil {
		return "", err
	}
	s.devices = devices
	s.told[d.ID] = true // its pairing's reply says s.id
	return d.ID, nil
}

// unpair forgets a device just added whose phone was never told so, and
// drops what it opened meanwhile, as Revoke does (ADR 0034): once it's off
// the list nothing could revoke it. A phone told no id needs no new one;
// one that was served at s.id knows it, so the id moves as on a revoke.
func (s *Service) unpair(id string) {
	s.mu.Lock()
	defer s.mu.Unlock()
	served, err := s.dropLocked(id)
	if err != nil {
		return
	}
	if served {
		err = s.rotate(id)
	} else {
		s.moved(id) // out of the ids given up
	}
	s.changed()
	slog.Info("pairing undone: the phone wasn't told", "device", id, "served", served, "err", err)
}

// Revoke unpairs a device and drops its connections at once.
func (s *Service) Revoke(id string) error {
	s.mu.Lock()
	defer s.mu.Unlock()
	if _, err := s.dropLocked(id); err != nil {
		return err
	}
	err := s.rotate(id) // the device knows the id
	s.changed()
	slog.Info("device revoked", "device", id, "err", err)
	return err
}

// MarkDeviceKnown clears device id's unconfirmed mark: the user says it's
// theirs (ADR 0159).
func (s *Service) MarkDeviceKnown(id string) error {
	s.mu.Lock()
	defer s.mu.Unlock()
	i := s.deviceIndexLocked(id)
	if i < 0 {
		return errors.New("no such device")
	}
	if !s.devices[i].Unconfirmed {
		return nil
	}
	devices := slices.Clone(s.devices)
	devices[i].Unconfirmed = false
	if err := s.st.SaveDevices(devices); err != nil {
		return err
	}
	s.devices = devices
	s.changed()
	slog.Info("device marked known", "device", id)
	return nil
}

// dropLocked takes the device with id off the saved list and closes its
// connections, and says whether it had any. Called with s.mu.
func (s *Service) dropLocked(id string) (served bool, err error) {
	devices := slices.DeleteFunc(slices.Clone(s.devices), func(d model.Device) bool { return d.ID == id })
	if len(devices) == len(s.devices) {
		return false, errors.New("no such device")
	}
	if err := s.st.SaveDevices(devices); err != nil {
		return false, err
	}
	s.devices = devices
	delete(s.views, id)
	delete(s.told, id)
	for c, d := range s.conns {
		if d == id {
			delete(s.conns, c)
			_ = c.Close()
			served = true
		}
	}
	return served, nil
}

// deviceIndexLocked is device's index in s.devices, or -1. Called with
// s.mu.
func (s *Service) deviceIndexLocked(device string) int {
	return slices.IndexFunc(s.devices, func(d model.Device) bool { return d.ID == device })
}
