package remote

import (
	"slices"
	"testing"
	"time"

	"github.com/afrase/nushi/internal/model"
	"github.com/afrase/nushi/internal/store"
	"github.com/afrase/nushi/internal/testcheck"
	"github.com/afrase/nushi/internal/webpush"
)

// A device the Mac's own dialog allowed isn't marked; one allowed by
// something else holding the token is, on disk too, until the user marks
// it known.
func TestConfirmHereOrElsewhere(t *testing.T) {
	url := startRelay(t)
	dir := t.TempDir()
	s := startRemote(t, dir, url)
	here, elsewhere := newKey(t), newKey(t)
	pairWith(t, s, here, true)
	pairWith(t, s, elsewhere, false)
	marks := func(devices []model.Device) map[string]bool {
		out := map[string]bool{}
		for _, d := range devices {
			out[string(d.Key)] = d.Unconfirmed
		}
		return out
	}
	got := marks(s.Get().Devices)
	if got[string(here.Public)] || !got[string(elsewhere.Public)] {
		t.Fatalf("marks: here %v, elsewhere %v", got[string(here.Public)], got[string(elsewhere.Public)])
	}
	saved, err := store.New(dir).Devices()
	testcheck.NoErr(t, err)
	if m := marks(saved); m[string(here.Public)] || !m[string(elsewhere.Public)] {
		t.Fatal("devices.json doesn't keep the mark")
	}

	var flagged string
	for _, d := range s.Get().Devices {
		if d.Unconfirmed {
			flagged = d.ID
		}
	}
	testcheck.NoErr(t, s.MarkDeviceKnown(flagged))
	if slices.ContainsFunc(s.Get().Devices, func(d model.Device) bool { return d.Unconfirmed }) {
		t.Error("still marked")
	}
	saved, err = store.New(dir).Devices()
	testcheck.NoErr(t, err)
	if slices.ContainsFunc(saved, func(d model.Device) bool { return d.Unconfirmed }) {
		t.Error("devices.json still marks it")
	}
	if s.MarkDeviceKnown("gone") == nil {
		t.Error("marked a device that isn't paired")
	}
}

// Every pairing is pushed to the other devices with notifications on,
// each pairing under a topic of its own, so two while a phone is away
// both arrive.
func TestPairingPushed(t *testing.T) {
	url := startRelay(t)
	dir := t.TempDir()
	st := store.New(dir)
	testcheck.NoErr(t, st.SaveDevices([]model.Device{
		device(t, "on", "Laptop browser", 48*time.Hour),
		{ID: "off", Name: "Work tablet", Key: newKey(t).Public, Paired: time.Now()},
	}))
	s := startRemote(t, dir, url)
	p := &pushes{}
	keys, err := webpush.NewKeys()
	testcheck.NoErr(t, err)
	s.UsePush(Push{Keys: keys, Send: p.send, Agent: func(string) (string, bool) { return "Claude", true }}, false)
	pairWith(t, s, newKey(t), false)
	testcheck.Wait(t, "the pairing to end", func() bool { return s.Get().Pairing == nil })
	pairWith(t, s, newKey(t), true)
	testcheck.Wait(t, "both pushes", func() bool { p.mu.Lock(); defer p.mu.Unlock(); return len(p.sent) == 2 })
	p.mu.Lock()
	defer p.mu.Unlock()
	for _, sent := range p.sent {
		if sent.Kind != "paired" || sent.Title != "New device paired: Test phone" || sent.Chat != "" {
			t.Errorf("pushed %+v", sent)
		}
	}
	if p.topics[0] == p.topics[1] {
		t.Error("two pairings share a topic")
	}
}

// A device marked as paired from somewhere else is never kept by a reset,
// connected and older or not, nor named to pair again: the lost phone may
// have paired it.
func TestResetDropsAFlaggedDevice(t *testing.T) {
	flagged := device(t, "flagged", "Spare tablet", 72*time.Hour)
	flagged.Unconfirmed = true
	away := device(t, "away", "Work tablet", 48*time.Hour)
	away.Unconfirmed = true
	s := seeded(t, store.New(t.TempDir()), &pushes{}, flagged, away, device(t, "lost", "Pocket phone", time.Hour))
	connect(t, s, "flagged")
	kept, again, err := s.Reset("lost")
	testcheck.NoErr(t, err)
	if len(kept) != 0 || len(again) != 0 || len(s.Get().Devices) != 0 {
		t.Fatalf("kept %q, again %q, paired %+v", kept, again, s.Get().Devices)
	}
	if r := s.Get().Reset; r != nil {
		t.Errorf("nothing to pair again, a notice: %+v", r)
	}
}
