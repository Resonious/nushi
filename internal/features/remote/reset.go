package remote

import (
	"errors"
	"fmt"
	"log/slog"
	"slices"
	"time"

	"github.com/afrase/nushi/internal/model"
	"github.com/afrase/nushi/internal/webpush"
)

// ErrNotPaired refuses a reset for a lost device that isn't paired.
var ErrNotPaired = errors.New("that device isn't paired")

// errResetting refuses a pairing while a reset by hand is unfinished: its
// QR code would hold a key the daemon may not keep.
var errResetting = errors.New("remote access is still being reset")

// noticeFor is how long a reset by hand's notice stands while devices it
// named haven't paired again: as long as an id given up is waited at.
const noticeFor = 30 * 24 * time.Hour

// Reset starts remote access over after lost ("" none: Start over) was lost
// or stolen, which may have read every key of remote access's (ADR 0159):
// a new Noise key, listen key and VAPID key; every device unpaired but
// those connected now, over a channel they opened to this daemon, that
// were paired before lost (so lost can't have added them through Nushi's
// pairing; one that pairs its own key again keeps its first date, add) and
// aren't marked as paired from somewhere else (Device.Unconfirmed), which
// move to the new id over that channel as on a revoke (rotate). The old
// ids go, but the one the kept devices still dial. A pairing under way
// ends. It returns the names of the devices kept and of those to pair
// again, which leave out the devices not paired from this Mac: the lost
// one may have added them, and nothing should say to pair them again.
//
// The new key is saved first, with a mark that the reset is unfinished
// (RemoteKey.Finish); then the VAPID key and the devices; then the mark
// goes. A failed first write changes nothing; a later one leaves the mark,
// and pairing is refused until a second Reset, or the daemon's next start,
// finishes it (finishReset).
func (s *Service) Reset(lost string) (kept, pairAgain []string, err error) {
	s.mu.Lock()
	defer s.mu.Unlock()
	if s.unfinished == nil {
		if err := s.resetLocked(lost); err != nil {
			return nil, nil, err
		}
	}
	for _, d := range s.devices {
		if slices.Contains(s.unfinished.Keep, d.ID) {
			kept = append(kept, d.Name)
		}
	}
	if s.reset != nil {
		pairAgain = slices.Clone(s.reset.PairAgain)
	}
	if err := s.finishLocked(); err != nil {
		return nil, nil, err
	}
	return kept, pairAgain, nil
}

// resetLocked is Reset up to its first write and what follows it in
// memory. Called with s.mu.
func (s *Service) resetLocked(lost string) error {
	var paired time.Time
	if lost != "" {
		i := s.deviceIndexLocked(lost)
		if i < 0 {
			return ErrNotPaired
		}
		paired = s.devices[i].Paired
	}
	var keep []model.Device
	var keepIDs, again []string
	for _, d := range s.devices {
		switch {
		case d.ID == lost:
		case lost != "" && s.connectedLocked(d.ID) && d.Paired.Before(paired) && !d.Unconfirmed:
			d.Push = nil // made with the VAPID key that goes
			keep, keepIDs = append(keep, d), append(keepIDs, d.ID)
		case d.Unconfirmed: // unpaired, but not one to pair again
		default:
			again = append(again, d.Name)
		}
	}
	keys, err := webpush.NewKeys()
	if err != nil {
		return err
	}
	devices, moving, reset := s.devices, s.moving, s.reset
	// rotate waits at the id given up for the devices left that were told
	// it: only the kept ones, all connected; every older id goes.
	s.devices, s.moving = keep, nil
	s.reset = &model.RemoteReset{At: time.Now(), ByHand: true, PairAgain: again, Kept: keepIDs}
	s.unfinished = &model.ResetFinish{Keep: keepIDs}
	// Closed before the keys change, as Revoke's are: a device that goes
	// is on no channel while the new id and key are made and told. They
	// stay closed if the keys can't be saved; a device still paired then
	// dials again.
	for c, d := range s.conns {
		if !slices.Contains(keepIDs, d) {
			delete(s.conns, c)
			_ = c.Close()
		}
	}
	if err := s.rotate(""); err != nil {
		s.devices, s.moving, s.reset, s.unfinished = devices, moving, reset, nil
		return fmt.Errorf("the new keys couldn't be saved, so nothing changed: %w", err)
	}
	s.vapid = model.VAPIDKey{Private: keys.Private, Public: keys.Public}
	if s.push != nil {
		s.push.Keys = keys
	}
	for d := range s.told {
		if !slices.Contains(keepIDs, d) {
			delete(s.told, d)
		}
	}
	for d := range s.views {
		if d != "" && !slices.Contains(keepIDs, d) { // "" is the Mac's
			delete(s.views, d)
		}
	}
	s.changed()
	slog.Info("remote access reset by hand", "kept", len(keep), "unpaired", len(devices)-len(keep))
	return nil
}

// finishLocked finishes the reset under way: the VAPID key and the devices
// saved, then the key without its mark. Called with s.mu.
func (s *Service) finishLocked() error {
	k := model.RemoteKey{Private: s.key.Private, Public: s.key.Public, Listen: s.listen, Moving: s.moving, Reset: s.noticeAs(false), Finish: s.unfinished}
	if err := finishReset(s.st, &k, s.devices, s.vapid); err != nil {
		s.changed() // Remote.was_reset.unfinished
		slog.Warn("remote access reset: unfinished", "err", err)
		return err
	}
	s.unfinished, s.vapid = nil, model.VAPIDKey{}
	s.changed()
	return nil
}

// finishReset finishes the reset k marks: it saves vapid (a new one when
// empty), then devices, then k without its mark. It's the daemon's start
// (newService, before usePush reads vapid.json) and a second Reset after a
// failed write.
func finishReset(st Store, k *model.RemoteKey, devices []model.Device, vapid model.VAPIDKey) error {
	if len(vapid.Private) == 0 {
		keys, err := webpush.NewKeys()
		if err != nil {
			return err
		}
		vapid = model.VAPIDKey{Private: keys.Private, Public: keys.Public}
	}
	if err := st.SaveVAPIDKey(vapid); err != nil {
		return almost("the notifications key", err)
	}
	if err := st.SaveDevices(devices); err != nil {
		return almost("the device list", err)
	}
	finish := k.Finish
	k.Finish = nil
	if err := st.SaveRemoteKey(*k); err != nil {
		k.Finish = finish
		return almost("the key", err)
	}
	return nil
}

func almost(what string, err error) error {
	return fmt.Errorf("remote access is almost reset, but %s couldn't be saved: %w. Press Reset again to finish", what, err)
}

// keptOnly is devices, from devices.json, as an unfinished reset left
// them: only those it kept, without their push subscriptions.
func keptOnly(devices []model.Device, f *model.ResetFinish) []model.Device {
	kept := []model.Device{}
	for _, d := range devices {
		if slices.Contains(f.Keep, d.ID) {
			d.Push = nil
			kept = append(kept, d)
		}
	}
	return kept
}

// notice is the reset's notice as it stands: a reset by hand's only while
// it is unfinished, or names a device still to pair again or to move, and
// for noticeFor at most (the next saveKey drops it). Called with s.mu.
func (s *Service) notice() *model.RemoteReset { return s.noticeAs(s.unfinished != nil) }

// noticeAs is notice with the reset unfinished or not: finishing saves the
// notice as it will stand once finished. Called with s.mu.
func (s *Service) noticeAs(unfinished bool) *model.RemoteReset {
	r := s.reset
	if r == nil || !r.ByHand || unfinished {
		return r
	}
	if time.Since(r.At) > noticeFor || len(r.PairAgain) == 0 && len(s.notMovedLocked()) == 0 {
		return nil
	}
	return r
}

// notMovedLocked is the names of the devices the reset by hand kept that
// are still paired and haven't connected at the new id yet. Called with
// s.mu.
func (s *Service) notMovedLocked() []string {
	var names []string
	if s.reset == nil {
		return nil
	}
	for _, d := range s.devices {
		if slices.Contains(s.reset.Kept, d.ID) {
			names = append(names, d.Name)
		}
	}
	return names
}

// arrived takes device off the reset's devices not yet moved, as it came
// to the new id, and says whether it was there. Called with s.mu.
func (s *Service) arrived(device string) bool {
	r := s.reset
	if r == nil || !slices.Contains(r.Kept, device) {
		return false
	}
	next := *r
	next.Kept = slices.DeleteFunc(slices.Clone(r.Kept), func(d string) bool { return d == device })
	s.reset = &next
	return true
}

// afterPairing is notice r once a device named name has paired: a reset
// by hand's without name among those to pair again, none once that list is
// empty; any other reset's none, as the first pairing does its work.
func afterPairing(r *model.RemoteReset, name string) *model.RemoteReset {
	if r == nil || !r.ByHand {
		return nil
	}
	i := slices.Index(r.PairAgain, name)
	if i < 0 {
		return r
	}
	if len(r.PairAgain) == 1 {
		return nil
	}
	next := *r
	next.PairAgain = slices.Delete(slices.Clone(r.PairAgain), i, i+1)
	return &next
}
