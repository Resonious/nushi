package claude

import (
	"encoding/json"
	"errors"
	"math"
	"time"

	"github.com/afrase/nushi/internal/model"
)

// UsageModel is the model a usage_update names: claude-acp-go sends it
// under _claude/model with each one.
func (Harness) UsageModel(m meta) string {
	model, _ := m["_claude/model"].(string)
	return model
}

// Limits reads the account's rate limit a usage_update carries:
// claude-acp-go passes claude's rate_limit_event on as
// _claude/rateLimit, claude's rate_limit_info as it wrote it ({status,
// resetsAt, rateLimitType, utilization, overage…}). It's read leniently, as
// claude adds to it: a field of another type or missing is left out, the
// rest kept; with no status it's none.
func (Harness) Limits(m meta) []model.Limit {
	v, ok := m["_claude/rateLimit"]
	if !ok {
		return nil
	}
	// A map off the wire, or json.RawMessage when the agent runs in the
	// same process.
	b, err := json.Marshal(v)
	if err != nil {
		return nil
	}
	var info rateLimitInfo
	// A field of another type is left out and the rest read (encoding/json
	// goes on past it); anything else wrong is no limit.
	if err := json.Unmarshal(b, &info); err != nil && !errors.As(err, new(*json.UnmarshalTypeError)) {
		return nil
	}
	if info.Status == "" {
		return nil
	}
	l := model.Limit{Status: info.Status, Kind: info.RateLimitType}
	if u, ok := jsonNumber(info.Utilization); ok {
		l.Utilization = &u
	}
	if at, ok := jsonNumber(info.ResetsAt); ok && at > 0 {
		l.ResetsAt = epoch(at)
	}
	return []model.Limit{l}
}

// rateLimitInfo is what Nushi reads of claude's rate_limit_info. Its
// numbers stay raw until read (jsonNumber): decoded into a *float64, a
// value of another type would leave a zero behind.
type rateLimitInfo struct {
	Status        string          `json:"status"`
	RateLimitType string          `json:"rateLimitType"`
	Utilization   json.RawMessage `json:"utilization"`
	ResetsAt      json.RawMessage `json:"resetsAt"`
}

// jsonNumber is raw read as a number, and whether it is one.
func jsonNumber(raw json.RawMessage) (float64, bool) {
	var f float64
	if len(raw) == 0 || raw[0] != '-' && (raw[0] < '0' || raw[0] > '9') {
		return 0, false // none, null, or another type
	}
	return f, json.Unmarshal(raw, &f) == nil
}

// epoch is a time claude wrote as seconds since the epoch (the SDK's
// resetsAt), or in ms should it ever be: no reset is past the year 5000 in
// seconds.
func epoch(n float64) time.Time {
	if n > 1e11 {
		return time.UnixMilli(int64(n))
	}
	sec, frac := math.Modf(n)
	return time.Unix(int64(sec), int64(frac*1e9))
}
