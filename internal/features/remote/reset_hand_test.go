package remote

import (
	"bytes"
	"context"
	"errors"
	"log/slog"
	"os"
	"path/filepath"
	"slices"
	"strings"
	"sync"
	"testing"
	"time"

	"github.com/afrase/nushi/internal/model"
	"github.com/afrase/nushi/internal/store"
	"github.com/afrase/nushi/internal/testcheck"
	"github.com/afrase/nushi/internal/webpush"
	"github.com/afrase/nushi/relay"
)

// device is a paired device named name, paired ago before now, with a
// push subscription.
func device(t *testing.T, id, name string, ago time.Duration) model.Device {
	t.Helper()
	sub := subscription(t)
	return model.Device{ID: id, Name: name, Key: newKey(t).Public, Paired: time.Now().Add(-ago),
		Push: &model.Push{Endpoint: sub.Endpoint, P256DH: sub.P256DH, Auth: sub.Auth}}
}

// seeded is remote access, off, on st with devices paired, and push on
// through p.
func seeded(t *testing.T, st Store, p *pushes, devices ...model.Device) *Service {
	t.Helper()
	if devices != nil {
		testcheck.NoErr(t, st.SaveDevices(devices))
	}
	s, err := newService(st, &relay.Dialer{}, echo, func() func() { return func() {} }, func(model.Event) {}, defaultTiming())
	testcheck.NoErr(t, err)
	t.Cleanup(s.Close)
	keys, err := webpush.NewKeys()
	testcheck.NoErr(t, err)
	s.UsePush(Push{Keys: keys, Send: p.send, Agent: func(string) (string, bool) { return "Claude", true }}, false)
	return s
}

func ids(devices []model.Device) []string {
	var out []string
	for _, d := range devices {
		out = append(out, d.ID)
	}
	return out
}

// Only a device connected now and paired before the lost one is kept: the
// lost one can't have added it, and its channel is one it opened to this
// daemon. It hears the new id there, its subscription (made with the old
// VAPID key) goes, and the id given up is waited at for it alone.
func TestResetKeepsConnectedOlderDevices(t *testing.T) {
	st := store.New(t.TempDir())
	s := seeded(t, st, &pushes{},
		device(t, "older-on", "Laptop browser", 72*time.Hour),
		device(t, "older-away", "Work tablet", 48*time.Hour),
		device(t, "lost", "Pocket phone", 24*time.Hour),
		device(t, "newer-on", "Spare phone", time.Hour))
	connect(t, s, "older-on")
	connect(t, s, "newer-on")
	connect(t, s, "lost")
	before := s.Get()

	kept, again, err := s.Reset("lost")
	testcheck.NoErr(t, err)
	if !slices.Equal(kept, []string{"Laptop browser"}) || !slices.Equal(again, []string{"Work tablet", "Spare phone"}) {
		t.Fatalf("kept %q, to pair again %q", kept, again)
	}
	r := s.Get()
	if got := ids(r.Devices); !slices.Equal(got, []string{"older-on"}) || r.Devices[0].Push != nil || !r.Devices[0].Connected {
		t.Fatalf("devices after: %+v", r.Devices)
	}
	if r.Rendezvous == before.Rendezvous || bytes.Equal(r.Key, before.Key) {
		t.Fatal("the id or key stayed")
	}
	if r.Reset == nil || !r.Reset.ByHand || r.Reset.Unfinished || !slices.Equal(r.Reset.PairAgain, again) ||
		!slices.Equal(r.Reset.NotMoved, []string{"Laptop browser"}) {
		t.Fatalf("the notice: %+v", r.Reset)
	}
	s.mu.Lock()
	told, moving := s.told, slices.Clone(s.moving)
	var open []string
	for _, d := range s.conns {
		open = append(open, d)
	}
	s.mu.Unlock()
	if !slices.Equal(open, []string{"older-on"}) {
		t.Errorf("channels left open: %q", open)
	}
	if len(told) != 1 || !told["older-on"] {
		t.Errorf("told %v", told)
	}
	if len(moving) != 1 || listenID(moving[0].Listen) != before.Rendezvous || !slices.Equal(moving[0].Devices, []string{"older-on"}) ||
		!bytes.Equal(moving[0].Public, before.Key) {
		t.Errorf("waits at %+v", moving)
	}
	saved, err := st.Devices()
	testcheck.NoErr(t, err)
	if !slices.Equal(ids(saved), []string{"older-on"}) || saved[0].Push != nil {
		t.Errorf("devices.json: %+v", saved)
	}
	k, _, err := st.RemoteKey()
	testcheck.NoErr(t, err)
	if k.Finish != nil || k.Reset == nil || !k.Reset.ByHand || len(k.Moving) != 1 {
		t.Errorf("remote-key.json: finish %v, reset %+v, %d ids given up", k.Finish, k.Reset, len(k.Moving))
	}
}

// The ids an earlier revoke gave up stop being waited at: only the id the
// kept devices were told is.
func TestResetDropsOtherIDs(t *testing.T) {
	s := seeded(t, store.New(t.TempDir()), &pushes{},
		device(t, "away", "Work tablet", 72*time.Hour),
		device(t, "on", "Laptop browser", 48*time.Hour),
		device(t, "lost", "Pocket phone", time.Hour))
	addRevoke(t, s, "Old phone")
	s.mu.Lock()
	given := len(s.moving)
	s.mu.Unlock()
	if given != 1 {
		t.Fatalf("%d ids given up after a revoke", given)
	}
	connect(t, s, "on")
	at := s.Get().Rendezvous
	_, _, err := s.Reset("lost")
	testcheck.NoErr(t, err)
	s.mu.Lock()
	defer s.mu.Unlock()
	if len(s.moving) != 1 || listenID(s.moving[0].Listen) != at || !slices.Equal(s.moving[0].Devices, []string{"on"}) {
		t.Fatalf("waits at %d ids: %+v", len(s.moving), s.moving)
	}
}

// countingVAPID is the store, counting vapid.json's writes.
type countingVAPID struct {
	*store.Store
	mu    sync.Mutex
	saves int
}

func (c *countingVAPID) SaveVAPIDKey(k model.VAPIDKey) error {
	c.mu.Lock()
	c.saves++
	c.mu.Unlock()
	return c.Store.SaveVAPIDKey(k)
}

// A reset makes a new VAPID key: saved once, given to devices that ask,
// and the one the next push is signed with.
func TestResetMakesNewVAPIDKey(t *testing.T) {
	dir := t.TempDir()
	st := &countingVAPID{Store: store.New(dir)}
	p := &pushes{}
	s := seeded(t, st, p, device(t, "on", "Laptop browser", 48*time.Hour), device(t, "lost", "Pocket phone", time.Hour))
	connect(t, s, "on")
	old := s.PushKey()
	_, _, err := s.Reset("lost")
	testcheck.NoErr(t, err)
	if s.PushKey() == old || s.PushKey() == "" {
		t.Fatal("the push key stayed")
	}
	if st.saves != 1 {
		t.Errorf("vapid.json written %d times", st.saves)
	}
	saved, _, err := st.VAPIDKey()
	testcheck.NoErr(t, err)
	if (webpush.Keys{Private: saved.Private, Public: saved.Public}).PublicKey() != s.PushKey() {
		t.Error("vapid.json holds another key than the one given")
	}
	testcheck.NoErr(t, s.SetPush("on", subscription(t))) // turned on again there
	testcheck.NoErr(t, s.TestPush(context.Background(), "on"))
	p.mu.Lock()
	defer p.mu.Unlock()
	if len(p.keys) != 1 || p.keys[0] != s.PushKey() {
		t.Errorf("signed with %q, want %q", p.keys, s.PushKey())
	}
}

// failing is the store, failing a write: SaveRemoteKey's nth call after
// it's armed, or SaveVAPIDKey's or SaveDevices' first.
type failing struct {
	*store.Store
	mu    sync.Mutex
	armed bool
	what  string
	key   int // the SaveRemoteKey call to fail, counted from 1
	keys  int
}

var errDisk = errors.New("disk full")

func (f *failing) fails(what string) bool {
	f.mu.Lock()
	defer f.mu.Unlock()
	if !f.armed || f.what != what {
		return false
	}
	if what == "key" {
		f.keys++
		if f.keys != f.key {
			return false
		}
	}
	f.armed = false
	return true
}

func (f *failing) SaveRemoteKey(k model.RemoteKey) error {
	if f.fails("key") {
		return errDisk
	}
	return f.Store.SaveRemoteKey(k)
}

func (f *failing) SaveVAPIDKey(k model.VAPIDKey) error {
	if f.fails("vapid") {
		return errDisk
	}
	return f.Store.SaveVAPIDKey(k)
}

func (f *failing) SaveDevices(d []model.Device) error {
	if f.fails("devices") {
		return errDisk
	}
	return f.Store.SaveDevices(d)
}

// A write that fails at the start of a reset changes nothing; one that
// fails later leaves it unfinished, said in Remote, with pairing refused
// (its QR code would hold a key the daemon may not keep); a second Reset
// finishes it, and a pairing then gives the new key.
func TestResetFailsAtEachStep(t *testing.T) {
	url := startRelay(t)
	for _, tc := range []struct {
		name, what string
		key        int
		says       string
	}{
		{"the key, first", "key", 1, "nothing changed"},
		{"the notifications key", "vapid", 0, "the notifications key couldn't be saved"},
		{"the devices", "devices", 0, "the device list couldn't be saved"},
		{"the key, last", "key", 2, "the key couldn't be saved"},
	} {
		t.Run(tc.name, func(t *testing.T) {
			dir := t.TempDir()
			st := &failing{Store: store.New(dir), what: tc.what, key: tc.key}
			s := seeded(t, st, &pushes{}, device(t, "on", "Laptop browser", 48*time.Hour), device(t, "lost", "Pocket phone", time.Hour))
			testcheck.NoErr(t, s.Set(true, url))
			testcheck.Wait(t, "the relay to connect", func() bool { return s.Get().State == "connected" })
			before := s.Get()
			files := map[string][]byte{}
			for _, f := range keyFiles {
				files[f], _ = os.ReadFile(filepath.Join(dir, f))
			}
			st.mu.Lock()
			st.armed = true
			st.mu.Unlock()

			_, _, err := s.Reset("lost")
			if err == nil || !strings.Contains(err.Error(), tc.says) {
				t.Fatalf("Reset: %v, want %q", err, tc.says)
			}
			r := s.Get()
			if tc.key == 1 {
				if r.Rendezvous != before.Rendezvous || !bytes.Equal(r.Key, before.Key) || len(r.Devices) != 2 || r.Reset != nil {
					t.Fatalf("changed: %+v", r)
				}
				for _, f := range keyFiles {
					if b, _ := os.ReadFile(filepath.Join(dir, f)); !bytes.Equal(b, files[f]) {
						t.Errorf("%s changed", f)
					}
				}
				if _, err := s.StartPairing(); err != nil {
					t.Errorf("pairing after nothing changed: %v", err)
				}
				return
			}
			if r.Reset == nil || !r.Reset.Unfinished || r.Rendezvous == before.Rendezvous {
				t.Fatalf("not marked unfinished: %+v", r.Reset)
			}
			if _, err := s.StartPairing(); !errors.Is(err, errResetting) {
				t.Fatalf("pairing while unfinished: %v", err)
			}
			if _, _, err := s.Reset("whatever"); err != nil { // finishes, whatever it names
				t.Fatalf("the second Reset: %v", err)
			}
			r = s.Get()
			if r.Reset == nil || r.Reset.Unfinished || !slices.Equal(r.Reset.PairAgain, []string{"Laptop browser"}) {
				t.Fatalf("after finishing: %+v", r.Reset)
			}
			k, _, err := st.RemoteKey()
			testcheck.NoErr(t, err)
			saved, err := st.Devices()
			testcheck.NoErr(t, err)
			if k.Finish != nil || len(saved) != 0 || !bytes.Equal(k.Public, r.Key) {
				t.Fatalf("files after finishing: finish %v, %d devices", k.Finish, len(saved))
			}
			qr, err := s.StartPairing()
			testcheck.NoErr(t, err)
			if !bytes.Equal(parseQR(t, qr).key, r.Key) {
				t.Error("a pairing after the reset doesn't give the new key")
			}
		})
	}
}

// A daemon that stopped halfway through a reset finishes it as it starts,
// before usePush reads vapid.json: only the devices kept, without their
// subscriptions, a new VAPID key, the mark gone, and pairing allowed.
func TestStartFinishesUnfinishedReset(t *testing.T) {
	dir := t.TempDir()
	st := store.New(dir)
	k := newKey(t)
	oldVAPID := model.VAPIDKey{Private: bytes.Repeat([]byte{1}, 32), Public: bytes.Repeat([]byte{4}, 65)}
	testcheck.NoErr(t, st.SaveVAPIDKey(oldVAPID))
	testcheck.NoErr(t, st.SaveRemoteKey(model.RemoteKey{Private: k.Private, Public: k.Public, Listen: newListenKey(),
		Reset:  &model.RemoteReset{At: time.Now(), ByHand: true, PairAgain: []string{"Work tablet"}},
		Finish: &model.ResetFinish{Keep: []string{"on"}}}))
	testcheck.NoErr(t, st.SaveDevices([]model.Device{device(t, "on", "Laptop browser", 48*time.Hour), device(t, "away", "Work tablet", time.Hour)}))

	s := startRemote(t, dir, startRelay(t))
	r := s.Get()
	if !slices.Equal(ids(r.Devices), []string{"on"}) || r.Devices[0].Push != nil {
		t.Fatalf("devices: %+v", r.Devices)
	}
	if r.Reset == nil || r.Reset.Unfinished || !r.Reset.ByHand {
		t.Fatalf("the notice: %+v", r.Reset)
	}
	vapid, _, err := st.VAPIDKey()
	testcheck.NoErr(t, err)
	if bytes.Equal(vapid.Private, oldVAPID.Private) || len(vapid.Private) != 32 {
		t.Error("vapid.json kept the old key")
	}
	saved, _, err := st.RemoteKey()
	testcheck.NoErr(t, err)
	if saved.Finish != nil || !bytes.Equal(saved.Public, k.Public) {
		t.Errorf("remote-key.json: finish %v", saved.Finish)
	}
	qr, err := s.StartPairing()
	testcheck.NoErr(t, err)
	if !bytes.Equal(parseQR(t, qr).key, k.Public) {
		t.Error("the pairing doesn't give the reset's key")
	}
}

// A reset by hand's notice names the devices to pair again; each pairing
// takes its name off, the last clears it, and one 30 days old goes. A
// notice for a file set aside clears at any pairing (startOver's test).
func TestPairAgainNotice(t *testing.T) {
	url := startRelay(t)
	dir := t.TempDir()
	st := store.New(dir)
	k := newKey(t)
	testcheck.NoErr(t, st.SaveRemoteKey(model.RemoteKey{Private: k.Private, Public: k.Public, Listen: newListenKey(),
		Reset: &model.RemoteReset{At: time.Now(), ByHand: true, PairAgain: []string{"Work tablet", "Test phone"}}}))
	s := startRemote(t, dir, url)
	pairOne(t, s, newKey(t)) // "Test phone"
	testcheck.Wait(t, "its name to go", func() bool {
		r := s.Get().Reset
		return r != nil && slices.Equal(r.PairAgain, []string{"Work tablet"})
	})
	s.paired("Someone else")
	if r := s.Get().Reset; r == nil || !slices.Equal(r.PairAgain, []string{"Work tablet"}) {
		t.Fatalf("another name changed it: %+v", r)
	}
	s.paired("Work tablet")
	if r := s.Get().Reset; r != nil {
		t.Fatalf("all paired again, still: %+v", r)
	}
	if saved, _, _ := st.RemoteKey(); saved.Reset != nil {
		t.Errorf("remote-key.json keeps %+v", saved.Reset)
	}

	s.mu.Lock()
	s.reset = &model.RemoteReset{At: time.Now().Add(-noticeFor - time.Hour), ByHand: true, PairAgain: []string{"Work tablet"}}
	s.mu.Unlock()
	if r := s.Get().Reset; r != nil {
		t.Errorf("a notice past 30 days: %+v", r)
	}
	s.paired("Test phone")
	if saved, _, _ := st.RemoteKey(); saved.Reset != nil {
		t.Errorf("the next save keeps a notice past 30 days: %+v", saved.Reset)
	}
	if afterPairing(&model.RemoteReset{Files: []string{"devices.json.unreadable-1"}}, "Test phone") != nil {
		t.Error("a file's notice outlives a pairing")
	}
}

// A reset's notice stands while a device is still to pair again or to
// move, and not otherwise: the lost phone alone, or every other device
// kept and moved, leaves nothing to say.
func TestResetNoticeGoesWithNothingLeft(t *testing.T) {
	dir := t.TempDir()
	st := store.New(dir)
	s := seeded(t, st, &pushes{}, device(t, "lost", "Pocket phone", time.Hour))
	_, _, err := s.Reset("lost")
	testcheck.NoErr(t, err)
	if r := s.Get().Reset; r != nil {
		t.Fatalf("the lost phone alone, a notice: %+v", r)
	}

	s = seeded(t, store.New(t.TempDir()), &pushes{}, device(t, "on", "Laptop browser", 48*time.Hour), device(t, "lost", "Pocket phone", time.Hour))
	connect(t, s, "on")
	_, _, err = s.Reset("lost")
	testcheck.NoErr(t, err)
	if r := s.Get().Reset; r == nil || len(r.PairAgain) != 0 || !slices.Equal(r.NotMoved, []string{"Laptop browser"}) {
		t.Fatalf("a kept device not yet moved: %+v", r)
	}
	s.mu.Lock()
	s.moved("on") // it connected at the new id
	s.mu.Unlock()
	if r := s.Get().Reset; r != nil {
		t.Fatalf("moved, a notice still: %+v", r)
	}
}

// A key paired again keeps its first pairing's date, so a lost phone can't
// look newer than a device of its own by pairing itself again.
func TestPairingAgainKeepsTheFirstDate(t *testing.T) {
	first := device(t, "", "Pocket phone", 72*time.Hour)
	s := seeded(t, store.New(t.TempDir()), &pushes{})
	s.mu.Lock()
	id, err := s.add(first.Name, first.Key, false)
	testcheck.NoErr(t, err)
	s.devices[0].Paired = first.Paired
	_, err = s.add(first.Name, first.Key, false)
	s.mu.Unlock()
	testcheck.NoErr(t, err)
	if r := s.Get(); len(r.Devices) != 1 || r.Devices[0].ID != id || !r.Devices[0].Paired.Equal(first.Paired) {
		t.Fatalf("paired again: %+v", r.Devices)
	}
}

// Off, a reset only saves the files: nothing is connected, so nothing is
// kept, and it stays off.
func TestResetWithRemoteOff(t *testing.T) {
	st := store.New(t.TempDir())
	s := seeded(t, st, &pushes{}, device(t, "older", "Laptop browser", 48*time.Hour), device(t, "lost", "Pocket phone", time.Hour))
	kept, again, err := s.Reset("lost")
	testcheck.NoErr(t, err)
	if len(kept) != 0 || !slices.Equal(again, []string{"Laptop browser"}) || s.Get().State != "off" || len(s.Get().Devices) != 0 {
		t.Fatalf("kept %q, again %q, %+v", kept, again, s.Get())
	}
	s.mu.Lock()
	defer s.mu.Unlock()
	if len(s.moving) != 0 || s.stopLink != nil {
		t.Errorf("off, with %d ids given up, linked %v", len(s.moving), s.stopLink != nil)
	}
}

// Start over (no lost device) keeps none, connected or not; a device that
// isn't paired is refused with words that say so.
func TestResetStartOverKeepsNone(t *testing.T) {
	s := seeded(t, store.New(t.TempDir()), &pushes{}, device(t, "on", "Laptop browser", 48*time.Hour), device(t, "away", "Work tablet", time.Hour))
	connect(t, s, "on")
	if _, _, err := s.Reset("gone"); !errors.Is(err, ErrNotPaired) {
		t.Fatalf("an unknown device: %v", err)
	}
	kept, again, err := s.Reset("")
	testcheck.NoErr(t, err)
	if len(kept) != 0 || !slices.Equal(again, []string{"Laptop browser", "Work tablet"}) || len(s.Get().Devices) != 0 {
		t.Fatalf("kept %q, again %q", kept, again)
	}
	s.mu.Lock()
	defer s.mu.Unlock()
	if len(s.conns) != 0 || len(s.moving) != 0 {
		t.Errorf("%d connections left, %d ids given up", len(s.conns), len(s.moving))
	}
}

// The log says what a reset did in counts, never a device's name.
func TestResetLogsNoNames(t *testing.T) {
	var log bytes.Buffer
	var logMu sync.Mutex
	defer slog.SetDefault(slog.Default())
	slog.SetDefault(slog.New(slog.NewTextHandler(writerFunc(func(p []byte) (int, error) {
		logMu.Lock()
		defer logMu.Unlock()
		return log.Write(p)
	}), nil)))
	s := seeded(t, store.New(t.TempDir()), &pushes{}, device(t, "on", "Laptop browser", 48*time.Hour), device(t, "lost", "Pocket phone", time.Hour))
	connect(t, s, "on")
	_, _, err := s.Reset("lost")
	testcheck.NoErr(t, err)
	logMu.Lock()
	defer logMu.Unlock()
	got := log.String()
	if !strings.Contains(got, `msg="remote access reset by hand" kept=1 unpaired=1`) || strings.Contains(got, "Laptop") || strings.Contains(got, "Pocket") {
		t.Errorf("log:\n%s", got)
	}
}
