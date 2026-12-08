package freehand

import (
	"errors"
	"path/filepath"
	"testing"

	acp "github.com/afrase/acp-go/unstable"

	"github.com/afrase/nushi/internal/testcheck"
)

// sessionConfigIn is a session's config.json as Freehand might keep it:
// keys Nushi never reads (nested ones too) must come back as they were.
const sessionConfigIn = `{
  "provider": "openai-responses",
  "model": "meadow-1",
  "api_base": "https://gateway.example.invalid/v1",
  "reasoning_effort": "high",
  "context_window": 128000,
  "gateway": {"api_base": "https://gateway.example.invalid/v1", "headers": {"x-team": "otters"}},
  "model_defaults": {"context_window": 200000, "service_tier": "flex", "unknown_default": true},
  "model_options": {
    "claude-birch-2": {"max_output_tokens": 64000, "request_extra": {"thinking": {"budget": 2}}, "dropped": null},
    "meadow-1": {"service_tier": "auto"}
  },
  "workdir": "/work/otters",
  "history": [1, "two", {"three": 3}]
}`

// The bytes a model pick and an effort pick write to a session's
// config.json, exactly: every key Nushi doesn't know kept, keys sorted,
// one-space indents and a final newline, as Freehand's reload reads them.
// The model pick routes through the gateway, takes the defaults, the
// model's own options and the cache's context window, and fits the
// effort to what the model offers.
func TestSessionConfigBytes(t *testing.T) {
	home := t.TempDir()
	sid := "20261208-000001-a1b2c3"
	testcheck.Write(t, filepath.Join(home, "sessions", sid, "config.json"), sessionConfigIn)
	testcheck.Write(t, filepath.Join(home, "models.json"),
		`{"models":{"claude-birch-2":{"display_name":"Birch Two","context_window":300000}},"efforts":{"gateway.example.invalid":{"claude-birch-2":"low medium","meadow-1":"low medium high"}}}`)
	b := &bridge{cfg: Config{Home: home}}

	file, prev, next, err := b.prepareSessionConfig(sid, "model", "claude-birch-2")
	testcheck.NoErr(t, err)
	file.close()
	if file.name != filepath.Join(sid, "config.json") || file.mode != 0o600 || string(prev) != sessionConfigIn {
		t.Errorf("file %q (%v), prev %q", file.name, file.mode, prev)
	}
	want := `{
 "api_base": "https://gateway.example.invalid",
 "context_window": 300000,
 "gateway": {
  "api_base": "https://gateway.example.invalid/v1",
  "headers": {
   "x-team": "otters"
  }
 },
 "history": [
  1,
  "two",
  {
   "three": 3
  }
 ],
 "max_output_tokens": 64000,
 "model": "claude-birch-2",
 "model_defaults": {
  "context_window": 200000,
  "service_tier": "flex",
  "unknown_default": true
 },
 "model_options": {
  "claude-birch-2": {
   "dropped": null,
   "max_output_tokens": 64000,
   "request_extra": {
    "thinking": {
     "budget": 2
    }
   }
  },
  "meadow-1": {
   "service_tier": "auto"
  }
 },
 "provider": "anthropic",
 "reasoning_effort": "medium",
 "request_extra": {
  "thinking": {
   "budget": 2
  }
 },
 "service_tier": "flex",
 "workdir": "/work/otters"
}
`
	if string(next) != want {
		t.Errorf("model pick wrote\n%s\nwant\n%s", next, want)
	}

	file, _, next, err = b.prepareSessionConfig(sid, "reasoning_effort", "low")
	testcheck.NoErr(t, err)
	file.close()
	want = `{
 "api_base": "https://gateway.example.invalid/v1",
 "context_window": 128000,
 "gateway": {
  "api_base": "https://gateway.example.invalid/v1",
  "headers": {
   "x-team": "otters"
  }
 },
 "history": [
  1,
  "two",
  {
   "three": 3
  }
 ],
 "model": "meadow-1",
 "model_defaults": {
  "context_window": 200000,
  "service_tier": "flex",
  "unknown_default": true
 },
 "model_options": {
  "claude-birch-2": {
   "dropped": null,
   "max_output_tokens": 64000,
   "request_extra": {
    "thinking": {
     "budget": 2
    }
   }
  },
  "meadow-1": {
   "service_tier": "auto"
  }
 },
 "provider": "openai-responses",
 "reasoning_effort": "low",
 "workdir": "/work/otters"
}
`
	if string(next) != want {
		t.Errorf("effort pick wrote\n%s\nwant\n%s", next, want)
	}

	// A pick that moves a session with a transcript to another provider
	// is refused, and writes nothing.
	testcheck.Write(t, filepath.Join(home, "sessions", sid, "transcript.json"), `{"items":[{"role":"user"}]}`)
	_, prev, _, err = b.prepareSessionConfig(sid, "model", "claude-birch-2")
	if e, ok := errors.AsType[*acp.Error](err); !ok || e.Code != acp.ErrorCodeInvalidParams || prev != nil {
		t.Errorf("provider switch mid-session = %v, %q", err, prev)
	}
}
