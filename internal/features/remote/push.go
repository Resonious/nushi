package remote

import (
	"bytes"
	"context"
	"crypto/sha256"
	"encoding/base64"
	"encoding/json"
	"errors"
	"log/slog"
	"net/url"
	"slices"
	"sync"
	"time"

	"github.com/afrase/nushi/internal/model"
	"github.com/afrase/nushi/internal/webpush"
)

// Push is how remote access notifies devices through Web Push (ADR 0054).
type Push struct {
	// Keys are the VAPID key pair pushes are signed with; a reset by hand
	// swaps them (Reset), under the service's lock.
	Keys  webpush.Keys
	Send  func(ctx context.Context, keys webpush.Keys, subject string, s webpush.Subscription, m webpush.Message) error
	Agent func(chatID string) (title string, ok bool) // a stored chat's agent, as people read it ("Claude")
}

// UsePush turns notifications on: devices may subscribe, and Follow sends.
// fresh says the VAPID key is new: subscriptions made with another one no
// longer work, so they're forgotten.
func (s *Service) UsePush(p Push, fresh bool) {
	s.mu.Lock()
	defer s.mu.Unlock()
	s.push = &p
	if !fresh {
		return
	}
	devices := slices.Clone(s.devices)
	for i := range devices {
		devices[i].Push = nil
	}
	if err := s.st.SaveDevices(devices); err == nil {
		s.devices = devices
	}
}

// PushKey is the VAPID public key, or "" without push.
func (s *Service) PushKey() string {
	s.mu.Lock()
	defer s.mu.Unlock()
	if s.push == nil {
		return ""
	}
	return s.push.Keys.PublicKey()
}

// SetPush keeps device's push subscription (nil: none), after checking
// it names a known push service.
func (s *Service) SetPush(device string, sub *webpush.Subscription) error {
	var p *model.Push
	if sub != nil {
		if err := webpush.CheckSubscription(*sub); err != nil {
			return err
		}
		p = &model.Push{Endpoint: sub.Endpoint, P256DH: sub.P256DH, Auth: sub.Auth}
	}
	s.mu.Lock()
	defer s.mu.Unlock()
	if s.push == nil && p != nil {
		return errors.New("this daemon doesn't send notifications")
	}
	i := s.deviceIndexLocked(device)
	if i >= 0 && samePush(s.devices[i].Push, p) {
		return nil // nothing to write or tell
	}
	if err := s.setPushLocked(device, p); err != nil {
		return err
	}
	slog.Info("push subscription", "device", device, "on", p != nil)
	return nil
}

func samePush(a, b *model.Push) bool {
	if a == nil || b == nil {
		return a == b
	}
	return a.Endpoint == b.Endpoint && bytes.Equal(a.P256DH, b.P256DH) && bytes.Equal(a.Auth, b.Auth)
}

// setPushLocked stores device's subscription. Called with s.mu.
func (s *Service) setPushLocked(device string, p *model.Push) error {
	i := s.deviceIndexLocked(device)
	if i < 0 {
		return errors.New("no such device")
	}
	devices := slices.Clone(s.devices)
	devices[i].Push = p
	if err := s.st.SaveDevices(devices); err != nil {
		return err
	}
	s.devices = devices
	s.changed()
	return nil
}

// view is the chat a device shows, and when it last said so.
type view struct {
	chat string
	at   time.Time
}

// SetView says which chat device shows ("" none); it gets no push for that
// chat while it's connected and keeps saying so (the view lease). A device's
// view goes with its last connection. The Mac is device "": its socket
// has no connection to lose, so only the lease ends its view.
func (s *Service) SetView(device, chatID string) {
	s.mu.Lock()
	defer s.mu.Unlock()
	if chatID == "" {
		delete(s.views, device)
	} else {
		s.views[device] = view{chatID, time.Now()}
	}
}

// showingLocked says whether device shows chatID now. Called with s.mu.
func (s *Service) showingLocked(device, chatID string) bool {
	v, ok := s.views[device]
	return ok && v.chat == chatID && time.Since(v.at) < s.timing.viewLease && (device == "" || s.connectedLocked(device))
}

// Shown says whether any client, the Mac or a device, shows chatID now.
func (s *Service) Shown(chatID string) bool {
	s.mu.Lock()
	defer s.mu.Unlock()
	for device := range s.views {
		if s.showingLocked(device, chatID) {
			return true
		}
	}
	return false
}

// connectedLocked says whether device has a connection open. Called with
// s.mu.
func (s *Service) connectedLocked(device string) bool {
	for _, d := range s.conns {
		if d == device {
			return true
		}
	}
	return false
}

// payload is what a push carries: what happened, never anything from the
// chat but its id.
type payload struct {
	Title string `json:"title"`          // "Claude finished"
	Kind  string `json:"kind"`           // "finished", "failed", "question", "permission", "test", "paired"
	Agent string `json:"agent,omitzero"` // "Claude"
	Chat  string `json:"chat,omitzero"`  // the chat to open
	// device is the device a "paired" push is about: its topic's, so two
	// pairings don't take one place. Never sent.
	device string
}

// TestPush sends device a test notification and says how it went.
func (s *Service) TestPush(ctx context.Context, device string) error {
	return s.send(ctx, device, payload{Title: "Nushi test notification", Kind: "test"})
}

// send pushes p to device, if it has a subscription. A subscription the
// push service no longer knows is forgotten.
func (s *Service) send(ctx context.Context, device string, p payload) error {
	s.mu.Lock()
	i := s.deviceIndexLocked(device)
	if i < 0 || s.devices[i].Push == nil || s.push == nil {
		s.mu.Unlock()
		return errors.New("notifications are off on that device")
	}
	sub := *s.devices[i].Push
	send, keys, subject := s.push.Send, s.push.Keys, subjectOf(s.settings.Relay)
	s.mu.Unlock()
	body, _ := json.Marshal(p)
	// A prompt or question goes stale: an hour; a turn's end can wait, and
	// a newer one, finished or failed, replaces it at the push service.
	ttl, ended := time.Hour, p.Kind == "finished" || p.Kind == "failed"
	slot := p.Kind
	if ended {
		slot = "ended"
	}
	about := p.Chat
	if p.Kind == "paired" {
		about = p.device
	}
	topic := sha256.Sum256([]byte(about + "\x00" + slot))
	switch {
	case ended:
		ttl = 4 * time.Hour
	case p.Kind == "paired":
		ttl = 24 * time.Hour // a phone away for a day still hears of it
	}
	m := webpush.Message{Payload: body, Topic: base64.RawURLEncoding.EncodeToString(topic[:24]), Urgent: !ended, TTL: ttl}
	ctx, cancel := context.WithTimeout(ctx, s.timing.push)
	defer cancel()
	err := send(ctx, keys, subject, webpush.Subscription{Endpoint: sub.Endpoint, P256DH: sub.P256DH, Auth: sub.Auth}, m)
	if errors.Is(err, webpush.ErrGone) {
		s.mu.Lock()
		// Only if it's still the subscription that's gone.
		if j := s.deviceIndexLocked(device); j >= 0 &&
			s.devices[j].Push != nil && s.devices[j].Push.Endpoint == sub.Endpoint {
			_ = s.setPushLocked(device, nil)
		}
		s.mu.Unlock()
		slog.Info("push subscription gone", "device", device)
		return errors.New("the device's push subscription has expired: turn notifications on again there")
	}
	if err != nil {
		slog.Warn("push failed", "device", device, "kind", p.Kind, "err", err)
	}
	return err
}

// subjectOf is the VAPID contact: the relay's own address, as https (RFC
// 8292 asks for https: or mailto:).
func subjectOf(relay string) string {
	if u, err := url.Parse(relay); err == nil && u.Host != "" {
		return "https://" + u.Host
	}
	return "mailto:nushi@users.noreply.github.com"
}

// notifier turns chats' events into pushes: a turn's end as the chat
// judged it, "finished" or "failed" (none for a stopped one), unless the
// agent went straight on, and each permission prompt or question when it
// comes.
type notifier struct {
	mu        sync.Mutex
	asked     map[string]map[string]bool // per chat, prompts already pushed
	finishing map[string]chan struct{}   // turns' ends waiting timing.finished; closed: the wait is off
	outbox    map[string]*outbox         // per device, the pushes waiting on the one in flight
}

// outbox is one device's pushes: one in flight at a time, and those that
// come meanwhile wait in order. Only a chat's push of the same kind takes
// the place of one waiting: the push service and the phone keep only the
// newest of each anyway (the Topic, the notification's tag), and another
// chat's must still be heard.
type outbox struct {
	waiting []payload
}

// add puts p in line, unless the same chat's push of its kind waits.
func (ob *outbox) add(p payload) {
	if !slices.ContainsFunc(ob.waiting, func(w payload) bool { return w.Chat == p.Chat && w.Kind == p.Kind && w.device == p.device }) {
		ob.waiting = append(ob.waiting, p)
	}
}

// Follow sees every event (the hub's subscriber) and pushes what a device
// should hear of.
func (s *Service) Follow(e model.Event) {
	n := &s.notes
	n.mu.Lock()
	defer n.mu.Unlock()
	if n.asked == nil {
		n.asked, n.finishing = map[string]map[string]bool{}, map[string]chan struct{}{}
	}
	if n.outbox == nil { // queue may have made it first, for a pairing's push
		n.outbox = map[string]*outbox{}
	}
	chat := e.ChatID
	if chat == "" {
		return
	}
	if e.Removed {
		delete(n.asked, chat)
		n.unfinishLocked(chat)
		return
	}
	switch {
	case e.Status != nil && !e.Status.Started.IsZero():
		n.unfinishLocked(chat) // the agent went on: no "finished"
	case e.Status != nil && e.Status.Ended != model.NotEnded:
		delete(n.asked, chat)
		n.unfinishLocked(chat)
		kind := map[model.TurnEnd]string{model.TurnDone: "finished", model.TurnFailed: "failed"}[e.Status.Ended]
		if kind != "" {
			off := make(chan struct{})
			n.finishing[chat] = off
			if !s.spawn(func() { s.finish(chat, kind, off) }) { // closed
				delete(n.finishing, chat)
			}
		}
	case e.WorkflowEnded && e.Item != nil && e.Item.Workflow != nil:
		// A workflow's end, once (ADR 0141): in a turn's end's slot, so
		// the turn of Claude's own that follows a finished run replaces
		// it, as a newer turn's end does.
		kind, words := workflowEnd(e.Item.Workflow.State)
		s.spawn(func() { s.notify(chat, kind, words) })
	case e.Item != nil && (e.Item.Kind == model.Permission || e.Item.Kind == model.Question) && e.Item.Status == "pending":
		if n.asked[chat] == nil {
			n.asked[chat] = map[string]bool{}
		}
		if n.asked[chat][e.Item.ID] {
			return
		}
		n.asked[chat][e.Item.ID] = true
		kind := "question"
		if e.Item.Kind == model.Permission {
			kind = "permission"
		}
		s.spawn(func() { s.notify(chat, kind, "") }) // not under n.mu: queue takes it
	}
}

// finish pushes kind ("finished" or "failed") for chatID once its turn's
// end has waited timing.finished, unless the wait is called off (off
// closed: the agent went on, or the chat went) or the service closes
// first.
func (s *Service) finish(chatID, kind string, off <-chan struct{}) {
	wait := time.NewTimer(s.timing.finished)
	defer wait.Stop()
	select {
	case <-wait.C:
	case <-off:
		return
	case <-s.ctx.Done():
		return
	}
	n := &s.notes
	n.mu.Lock()
	waited := n.finishing[chatID] == off
	if waited {
		delete(n.finishing, chatID)
	}
	n.mu.Unlock()
	if waited {
		s.notify(chatID, kind, "")
	}
}

// unfinishLocked calls off chatID's wait for its turn's end, if one runs.
// Called with n.mu.
func (n *notifier) unfinishLocked(chatID string) {
	if off := n.finishing[chatID]; off != nil {
		close(off)
		delete(n.finishing, chatID)
	}
}

// workflowEnd is the push for a workflow that ended in state: its kind
// (a turn's end's, "finished" or "failed", which the phone's service
// worker knows) and the words after the agent's name.
func workflowEnd(state model.RunState) (kind, words string) {
	switch state {
	case model.RunDone:
		return "finished", "'s workflow finished"
	case model.RunFailed:
		return "failed", "'s workflow failed"
	case model.RunStopped:
		return "failed", "'s workflow stopped"
	default:
		return "failed", "'s workflow ended"
	}
}

// notify pushes what happened in chatID to every device with notifications
// on, but not one connected and showing that chat: kind's words after the
// agent's name, or words when given.
func (s *Service) notify(chatID, kind, words string) {
	s.mu.Lock()
	if s.push == nil {
		s.mu.Unlock()
		return
	}
	agent := s.push.Agent
	var to []string
	for _, d := range s.devices {
		if d.Push != nil && !s.showingLocked(d.ID, chatID) {
			to = append(to, d.ID)
		}
	}
	s.mu.Unlock()
	if len(to) == 0 {
		return
	}
	title, ok := agent(chatID)
	if !ok {
		return // a side chat, or one that's gone
	}
	if words == "" {
		words = map[string]string{"finished": " finished", "failed": "'s turn failed", "question": " has a question", "permission": " needs you"}[kind]
	}
	p := payload{Kind: kind, Agent: title, Chat: chatID, Title: title + words}
	for _, d := range to {
		s.queue(d, p)
	}
}

// announce pushes a new pairing to every other device with notifications
// on, whoever allowed it (ADR 0159): "New device paired: <name>". It can
// be replaced on a phone by a later push from someone holding the old
// VAPID key, or the test push, while today's phone gives every push one
// tag; the Mac's own mark (Device.Unconfirmed) is the one to trust.
func (s *Service) announce(device, name string) {
	s.mu.Lock()
	var to []string
	for _, d := range s.devices {
		if d.Push != nil && d.ID != device {
			to = append(to, d.ID)
		}
	}
	on := s.push != nil
	s.mu.Unlock()
	if !on {
		return
	}
	p := payload{Kind: "paired", Title: "New device paired: " + name, device: device}
	for _, d := range to {
		s.queue(d, p)
	}
}

// queue sends p to device, one push at a time per device: one that comes
// while another is in flight waits its turn (outbox).
func (s *Service) queue(device string, p payload) {
	n := &s.notes
	n.mu.Lock()
	if n.outbox == nil { // before Follow's first event: a pairing's push
		n.outbox = map[string]*outbox{}
	}
	if ob := n.outbox[device]; ob != nil {
		ob.add(p)
		n.mu.Unlock()
		return
	}
	n.outbox[device] = &outbox{}
	n.mu.Unlock()
	sending := s.spawn(func() {
		for next := p; ; {
			_ = s.send(s.ctx, device, next) // its failure is logged
			n.mu.Lock()
			ob := n.outbox[device]
			if len(ob.waiting) == 0 || s.ctx.Err() != nil {
				delete(n.outbox, device)
				n.mu.Unlock()
				return
			}
			next, ob.waiting = ob.waiting[0], ob.waiting[1:]
			n.mu.Unlock()
		}
	})
	if !sending {
		n.mu.Lock()
		delete(n.outbox, device)
		n.mu.Unlock()
	}
}

// spawn runs f in a goroutine Close waits for, unless the service is
// closed.
func (s *Service) spawn(f func()) bool {
	s.mu.Lock()
	defer s.mu.Unlock()
	return s.goLocked(f)
}
