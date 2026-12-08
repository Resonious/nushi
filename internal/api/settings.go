package api

import (
	"context"
	"errors"
	"log/slog"
	"time"

	"connectrpc.com/connect"

	nushiv1 "github.com/afrase/nushi/internal/gen/nushi/v1"
	"github.com/afrase/nushi/internal/model"
)

// Settings are the daemon's own settings (internal/store's settings.json):
// the debug log and transcripts' copies. A change is one write, so a
// request is applied whole or not at all; one that turns the debug log
// also sets the log's level.
type Settings interface {
	DebugLog() bool
	KeepTranscripts() bool
	TranscriptDays() int
	ChangeSettings(model.SettingsChange) error
}

func (s *server) GetSettings(context.Context, *connect.Request[nushiv1.GetSettingsRequest]) (*connect.Response[nushiv1.GetSettingsResponse], error) {
	set := &nushiv1.Settings{SleepAfterMinutes: int32(s.Chats.SleepAfter() / time.Minute)}
	set.DebugLog = s.Settings.DebugLog()
	keep, days := s.Settings.KeepTranscripts(), int32(s.Settings.TranscriptDays())
	set.KeepTranscripts, set.TranscriptDays = &keep, &days
	if s.Updates != nil {
		on := s.Updates.On()
		set.CheckUpdates = &on
	}
	return connect.NewResponse(&nushiv1.GetSettingsResponse{Settings: set}), nil
}

// SetSettings checks every field before anything is written, then makes
// the change in one write, then does what a changed value calls for.
// sleep_after_minutes and debug_log are always set (proto's Settings); the
// others only when given.
func (s *server) SetSettings(_ context.Context, req *connect.Request[nushiv1.SetSettingsRequest]) (*connect.Response[nushiv1.SetSettingsResponse], error) {
	set := req.Msg.GetSettings()
	switch {
	case set.GetSleepAfterMinutes() < 0:
		return nil, invalid(errors.New("sleep_after_minutes can't be negative"))
	case set.TranscriptDays != nil && *set.TranscriptDays < 0:
		return nil, invalid(errors.New("transcript_days can't be negative"))
	}
	sleep, debug := time.Duration(set.GetSleepAfterMinutes())*time.Minute, set.GetDebugLog()
	change := model.SettingsChange{SleepAfter: &sleep, DebugLog: &debug, KeepTranscripts: set.KeepTranscripts}
	if set.TranscriptDays != nil {
		change.TranscriptDays = new(int(*set.TranscriptDays))
	}
	turned := s.Updates != nil && set.CheckUpdates != nil && *set.CheckUpdates != s.Updates.On()
	if turned {
		change.CheckUpdates = set.CheckUpdates
	}
	debugWas, keepWas := s.Settings.DebugLog(), s.Settings.KeepTranscripts()
	if err := s.Settings.ChangeSettings(change); err != nil {
		return nil, connect.NewError(connect.CodeInternal, err)
	}
	if debug != debugWas {
		slog.Info("debug lines", "on", debug)
	}
	if keep := set.KeepTranscripts; keep != nil && *keep != keepWas {
		slog.Info("transcript copies", "keep", *keep)
	}
	if turned {
		s.Updates.Turned(*set.CheckUpdates)
	}
	return connect.NewResponse(&nushiv1.SetSettingsResponse{}), nil
}
