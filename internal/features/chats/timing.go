package chats

import (
	"cmp"
	"time"
)

// Timing is how long the service waits and how often it looks
// (Options.Timing). A zero field is its default, so a chat made without a
// service has the defaults too; tests shorten them for their own service,
// so no package state changes under one that's running.
type Timing struct {
	// StopGrace is how long a stopping agent gets to end a turn, and then
	// its sessions (5 s).
	StopGrace time.Duration
	// WorkflowPoll is how often a running workflow's files are read (a
	// second; ADR 0127).
	WorkflowPoll time.Duration
	// SidesGrace is how long side chats outlive the last app following:
	// one that reconnects within it still has them (two minutes).
	// SidesAfter starts that grace (time.AfterFunc); a test replaces it to
	// see a grace begin and end it itself, not by a clock.
	SidesGrace time.Duration
	SidesAfter func(time.Duration, func()) *time.Timer
	// QuietAfter starts the wait for an own turn's quiet
	// (model.HarnessInfo.OwnTurnQuiet; time.AfterFunc when nil); a test
	// replaces it to end the wait itself, not by a clock.
	QuietAfter func(time.Duration, func()) *time.Timer
	// AnswerAfter starts the wait for an agent's answer to a background
	// task that ended (answerQuiet, answering.go; time.AfterFunc when
	// nil); a test replaces it to end the wait itself, not by a clock.
	AnswerAfter func(time.Duration, func()) *time.Timer
}

// answerAfter starts the wait for an answer to an ended task of d, f once
// it has passed.
func (t Timing) answerAfter(d time.Duration, f func()) *time.Timer {
	after := t.AnswerAfter
	if after == nil {
		after = time.AfterFunc
	}
	return after(d, f)
}

// quietAfter starts the wait for an own turn's quiet of d, f once it has
// passed.
func (t Timing) quietAfter(d time.Duration, f func()) *time.Timer {
	after := t.QuietAfter
	if after == nil {
		after = time.AfterFunc
	}
	return after(d, f)
}

// sidesAfter starts the side chats' grace, f once it has passed.
func (t Timing) sidesAfter(f func()) *time.Timer {
	after := t.SidesAfter
	if after == nil {
		after = time.AfterFunc
	}
	return after(cmp.Or(t.SidesGrace, 2*time.Minute), f)
}

func (t Timing) stopGrace() time.Duration    { return cmp.Or(t.StopGrace, 5*time.Second) }
func (t Timing) workflowPoll() time.Duration { return cmp.Or(t.WorkflowPoll, time.Second) }
