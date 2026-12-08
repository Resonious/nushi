package remote

import (
	"bytes"
	"context"
	"testing"

	"github.com/flynn/noise"

	"github.com/afrase/nushi/internal/testcheck"
	"github.com/afrase/nushi/internal/webpush"
)

// After Revoke and reset, through a real relay: the lost device's open
// channel is closed, its key gets no answer at the old id (still waited at
// for the device kept) nor at the new one, and no push reaches it; a
// device that wasn't connected is refused at both too, and pairs again.
// The kept device follows the new id and key as a phone does (it reads
// Remote.id and Remote.key, unchanged since 2026-11-04), after which the
// daemon no longer waits at the old id, across a restart too.
func TestARevokedDeviceIsRefusedAfterAReset(t *testing.T) {
	url := startRelay(t)
	dir := t.TempDir()
	s := startRemote(t, dir, url)
	p := &pushes{}
	keys, err := webpush.NewKeys()
	testcheck.NoErr(t, err)
	s.UsePush(Push{Keys: keys, Send: p.send, Agent: func(string) (string, bool) { return "Claude", true }}, false)
	kept, lost, away := newKey(t), newKey(t), newKey(t)
	o, oldID := pairOne(t, s, kept) // its pairing channel stays open: its live channel
	pairOne(t, s, lost)
	pairOne(t, s, away)
	byKey := map[string]string{}
	for _, d := range s.Get().Devices {
		byKey[string(d.Key)] = d.ID
		testcheck.NoErr(t, s.SetPush(d.ID, subscription(t)))
	}
	lostID, awayID := byKey[string(lost.Public)], byKey[string(away.Public)]
	lostConn, err := phoneConnect(url, oldID, o.key, lost)
	if err != nil || !talks(lostConn) {
		t.Fatal("the lost device couldn't connect before the reset", err)
	}
	// away is put away: its channel ends.
	s.mu.Lock()
	for c, d := range s.conns {
		if d == awayID {
			_ = c.Close()
			delete(s.conns, c)
		}
	}
	s.mu.Unlock()
	testcheck.Wait(t, "lost and kept to show connected", func() bool {
		n := 0
		for _, d := range s.Get().Devices {
			if d.Connected {
				n++
			}
		}
		return n == 2
	})

	keptNames, again, err := s.Reset(lostID)
	testcheck.NoErr(t, err)
	if len(keptNames) != 1 || len(again) != 1 {
		t.Fatalf("kept %q, again %q", keptNames, again)
	}
	got := s.Get()
	newID, newKey := got.Rendezvous, got.Key
	if got.Reset == nil || len(got.Reset.NotMoved) != 1 {
		t.Fatalf("the kept device isn't listed as not moved: %+v", got.Reset)
	}

	if talks(lostConn) {
		t.Error("the lost device's channel is still open")
	}
	for name, k := range map[string]noise.DHKey{"lost": lost, "away": away} {
		if !unanswered(url, oldID, o.key, k, nil) {
			t.Errorf("%s is answered at the old id", name)
		}
		if !unanswered(url, newID, newKey, k, nil) {
			t.Errorf("%s is answered at the new id", name)
		}
	}
	s.notify("c1", "finished", "") // no device with a subscription is left: nothing is queued
	if sent := p.take(); len(sent) != 0 {
		t.Errorf("pushed %d after the reset: the kept device's subscription was the old key's", len(sent))
	}
	if err := s.TestPush(context.Background(), lostID); err == nil {
		t.Error("a push to the lost device went")
	}
	if s.PushKey() == keys.PublicKey() {
		t.Error("the VAPID key stayed")
	}

	// The kept device moves as a phone does, to the id and key it heard.
	moved, err := phoneConnect(url, newID, newKey, kept)
	if err != nil || !talks(moved) {
		t.Fatal("the kept device can't reach the new id", err)
	}
	_ = moved.Close()
	testcheck.Wait(t, "the old id to go once the kept device moved", func() bool { return unanswered(url, oldID, o.key, kept, nil) })
	if r := s.Get().Reset; r == nil || len(r.NotMoved) != 0 || len(r.PairAgain) != 1 {
		t.Errorf("moved, the notice: %+v", r)
	}
	s.Close()
	s = startRemote(t, dir, url)
	if !unanswered(url, oldID, o.key, lost, nil) || !unanswered(url, newID, newKey, lost, nil) {
		t.Error("after a restart, the lost device is answered")
	}
	if c, err := phoneConnect(url, newID, newKey, kept); err != nil || !talks(c) {
		t.Error("after a restart, the kept device can't connect", err)
	} else {
		_ = c.Close()
	}
	if r := s.Get(); len(r.Devices) != 1 || bytes.Equal(r.Devices[0].Key, lost.Public) {
		t.Errorf("paired after a restart: %+v", r.Devices)
	}
}
