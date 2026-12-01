package chats

import (
	"context"
	"encoding/json"
	"sync"
	"testing"
	"testing/synctest"
	"time"

	acp "github.com/afrase/acp-go/unstable"

	"github.com/afrase/nushi/internal/model"
	"github.com/afrase/nushi/internal/testcheck"
)

// clocked is a chat whose turn runs on a gated fake agent, in a synctest
// bubble (its clock stands still until the test sleeps), with the status
// published as each turn ended.
type clocked struct {
	svc   *Service
	agent *fakeAgent
	c     *chat
	from  time.Time // when the turn started

	mu    sync.Mutex
	ended []model.Status
}

// clockedTurn starts a chat and a turn that runs until released.
func clockedTurn(t *testing.T) *clocked {
	t.Helper()
	x := &clocked{agent: &fakeAgent{}}
	testcheck.NoErr(t, json.Unmarshal([]byte(`{"sessionId":"s1"}`), &x.agent.session))
	x.svc = newService(t, []Kind{{Harness: testHarness{Name: "claude"}, Launch: x.agent.launch}}, Options{Publish: func(e model.Event) {
		if e.Status != nil && e.Status.Ended != model.NotEnded {
			x.mu.Lock()
			x.ended = append(x.ended, *e.Status)
			x.mu.Unlock()
		}
	}})
	t.Cleanup(x.svc.Close)
	x.c = startChat(t, x.svc, t.TempDir())
	x.agent.gate = make(chan struct{})
	x.from = time.Now()
	testcheck.NoErr(t, x.svc.Prompt(t.Context(), x.c.id, model.Message{Text: "go"}, SendIdle))
	synctest.Wait()
	if st := x.status(); !st.Busy || !st.Started.Equal(x.from) {
		t.Fatalf("the turn didn't start: %+v", st)
	}
	return x
}

func (x *clocked) status() model.Status {
	x.c.mu.Lock()
	defer x.c.mu.Unlock()
	return x.c.statusLocked()
}

// worked checks the status's time worked: want before working, zero
// while its clock stands.
func (x *clocked) worked(t *testing.T, want time.Duration, working time.Time) {
	t.Helper()
	if st := x.status(); !st.Timed || st.Worked != want || !st.Working.Equal(working) {
		t.Errorf("worked %v since %v (timed %v); want %v since %v", st.Worked, st.Working, st.Timed, want, working)
	}
}

// end has the agent end the turn, and returns the status published as it
// ended.
func (x *clocked) end(t *testing.T) model.Status {
	t.Helper()
	x.agent.release()
	synctest.Wait()
	return x.endStatus(t)
}

func (x *clocked) endStatus(t *testing.T) model.Status {
	t.Helper()
	x.mu.Lock()
	defer x.mu.Unlock()
	if len(x.ended) != 1 {
		t.Fatalf("%d turn ends published, want 1", len(x.ended))
	}
	return x.ended[0]
}

// ask has the agent ask permission (or, with question, ask a question)
// until ctx ends; it returns the card's item id.
func (x *clocked) ask(ctx context.Context, t *testing.T, question bool) string {
	t.Helper()
	x.c.mu.Lock()
	before := len(x.c.items)
	x.c.mu.Unlock()
	go func() {
		if question {
			var form acp.CreateElicitationRequest
			if err := json.Unmarshal([]byte(`{"message":"Go on?","mode":"form","requestedSchema":{"type":"object","properties":{}},"sessionId":"s1"}`), &form); err != nil {
				t.Error(err)
				return
			}
			_, _ = x.c.createElicitation(ctx, &form)
			return
		}
		_, _ = x.c.requestPermission(ctx, &acp.RequestPermissionRequest{SessionID: "s1", ToolCall: acp.ToolCallUpdate{ToolCallID: "t1", Title: "make"},
			Options: []acp.PermissionOption{{OptionID: "yes", Name: "Yes", Kind: "allow_once"}}})
	}()
	synctest.Wait() // it waits for its answer
	x.c.mu.Lock()
	defer x.c.mu.Unlock()
	if len(x.c.items) != before+1 || !asking(x.c.items[before]) {
		t.Fatal("nothing was asked")
	}
	return x.c.items[before].ID
}

// A turn nobody waited in worked all its time.
func TestATurnWithNoWaitWorkedItsTime(t *testing.T) {
	synctest.Test(t, func(t *testing.T) {
		x := clockedTurn(t)
		x.worked(t, 0, x.from)
		time.Sleep(90 * time.Second)
		x.worked(t, 0, x.from) // worked is what came before working
		st := x.end(t)
		if st.Worked != 90*time.Second || !st.Working.IsZero() || !st.Timed || st.Busy {
			t.Errorf("as it ended: %+v", st)
		}
		x.worked(t, 90*time.Second, time.Time{}) // kept until the next turn
	})
}

// The clock stops while a permission prompt waits, and runs again once
// it's answered.
func TestTheTurnsClockStopsWhileItWaits(t *testing.T) {
	synctest.Test(t, func(t *testing.T) {
		x := clockedTurn(t)
		time.Sleep(10 * time.Second)
		id := x.ask(t.Context(), t, false)
		x.worked(t, 10*time.Second, time.Time{})
		time.Sleep(10 * time.Minute)
		if st := x.status(); !st.Waiting {
			t.Fatal("not waiting")
		}
		x.worked(t, 10*time.Second, time.Time{})
		testcheck.NoErr(t, x.svc.AnswerPermission(x.c.id, id, "yes"))
		synctest.Wait()
		x.worked(t, 10*time.Second, time.Now())
		time.Sleep(20 * time.Second)
		if st := x.end(t); st.Worked != 30*time.Second {
			t.Errorf("worked %v, want 30s", st.Worked)
		}
	})
}

// Two waits that overlap stop the clock from the first's start to the
// last's end.
func TestTheTurnsClockRunsOnlyWhenNothingWaits(t *testing.T) {
	synctest.Test(t, func(t *testing.T) {
		x := clockedTurn(t)
		time.Sleep(10 * time.Second)
		perm := x.ask(t.Context(), t, false)
		time.Sleep(time.Minute)
		question := x.ask(t.Context(), t, true)
		time.Sleep(time.Minute)
		testcheck.NoErr(t, x.svc.AnswerPermission(x.c.id, perm, "yes"))
		synctest.Wait()
		x.worked(t, 10*time.Second, time.Time{}) // the question still waits
		time.Sleep(time.Minute)
		testcheck.NoErr(t, x.svc.AnswerQuestion(x.c.id, question, map[string][]string{}))
		synctest.Wait()
		x.worked(t, 10*time.Second, time.Now())
		time.Sleep(5 * time.Second)
		if st := x.end(t); st.Worked != 15*time.Second {
			t.Errorf("worked %v, want 15s", st.Worked)
		}
	})
}

// Stop cancels the prompt the turn waits on: the wait isn't counted, and
// the turn's end is.
func TestAWaitStoppedIsntCounted(t *testing.T) {
	synctest.Test(t, func(t *testing.T) {
		x := clockedTurn(t)
		time.Sleep(10 * time.Second)
		x.ask(t.Context(), t, false)
		time.Sleep(2 * time.Minute)
		_, err := x.svc.Stop(t.Context(), x.c.id, false)
		testcheck.NoErr(t, err)
		synctest.Wait()
		if st := x.endStatus(t); st.Worked != 10*time.Second || st.Ended != model.TurnStopped {
			t.Errorf("as it ended: worked %v, %v", st.Worked, st.Ended)
		}
	})
}

// A turn that ends while a prompt still waits worked until the wait
// began.
func TestATurnEndingWhileItWaits(t *testing.T) {
	synctest.Test(t, func(t *testing.T) {
		x := clockedTurn(t)
		time.Sleep(10 * time.Second)
		ctx, cancel := context.WithCancel(t.Context())
		defer cancel()
		x.ask(ctx, t, false)
		time.Sleep(time.Minute)
		if st := x.end(t); st.Worked != 10*time.Second || !st.Working.IsZero() {
			t.Errorf("as it ended: worked %v since %v", st.Worked, st.Working)
		}
		time.Sleep(time.Minute)
		x.worked(t, 10*time.Second, time.Time{}) // the wait left, nothing runs
		cancel()
		synctest.Wait()
		x.worked(t, 10*time.Second, time.Time{})
	})
}

// A chat no turn ran in since the daemon started doesn't know a time.
func TestNoTurnNoTime(t *testing.T) {
	synctest.Test(t, func(t *testing.T) {
		agent := &fakeAgent{}
		testcheck.NoErr(t, json.Unmarshal([]byte(`{"sessionId":"s1"}`), &agent.session))
		svc := newService(t, []Kind{{Harness: testHarness{Name: "claude"}, Launch: agent.launch}}, Options{})
		t.Cleanup(svc.Close)
		c := startChat(t, svc, t.TempDir())
		c.mu.Lock()
		defer c.mu.Unlock()
		if st := c.statusLocked(); st.Timed || st.Worked != 0 || !st.Working.IsZero() {
			t.Errorf("status %+v", st)
		}
	})
}
