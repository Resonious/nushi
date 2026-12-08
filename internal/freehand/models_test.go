package freehand

import (
	"os"
	"path/filepath"
	"slices"
	"testing"
)

func TestParseModelsOutput(t *testing.T) {
	out := "\nmeadow-1\nmeadow-2  (Meadow Two)\nmeadow-1\n  cedar-3  (Cedar (Preview))  \n"
	got := parseModelsOutput(out)
	want := []modelEntry{
		{ID: "meadow-1", Name: "meadow-1"},
		{ID: "meadow-2", Name: "Meadow Two"},
		{ID: "cedar-3", Name: "Cedar (Preview)"},
	}
	if !slices.Equal(got, want) {
		t.Fatalf("got %+v, want %+v", got, want)
	}
}

// What `freehand models` prints isn't recorded (docs/facts/freehand.md),
// so a line that isn't one slug, alone or before "  (<name>)", is no
// model: a heading, a sentence, a bullet, a table row or a warning is
// left out of the picker rather than offered as a model to write to the
// session's config.json.
func TestParseModelsOutputSkipsWhatIsNoSlug(t *testing.T) {
	out := "Available models:\n" +
		"meadow-1\n" +
		"- meadow-9\n" +
		"meadow-4 (Meadow Four)\n" +
		"No credentials found for this connection\n" +
		"warning: \x1b[33mcache is stale\x1b[0m\n" +
		"meadow\x07bell\n" +
		"meadow-5\tMeadow Five\n" +
		"  (Nameless)\n" +
		"oak/meadow-2@default  (Meadow Two)\n"
	want := []modelEntry{
		{ID: "meadow-1", Name: "meadow-1"},
		{ID: "oak/meadow-2@default", Name: "Meadow Two"},
	}
	if got := parseModelsOutput(out); !slices.Equal(got, want) {
		t.Fatalf("got %+v, want %+v", got, want)
	}
}

func TestEffortsForAndFit(t *testing.T) {
	cache := modelsCache{
		Efforts: map[string]map[string]string{
			"openai": {
				"meadow-1":   "low medium high",
				"plain-chat": "",
			},
			"anthropic": {
				"claude-birch": "none high",
			},
		},
	}
	if got := effortsFor(cache, "https://api.openai.com/v1", "meadow-1"); !slices.Equal(got, []string{"low", "medium", "high"}) {
		t.Errorf("openai meadow-1 = %v", got)
	}
	if got := effortsFor(cache, "https://api.openai.com/v1", "plain-chat"); len(got) != 0 {
		t.Errorf("plain-chat should have no efforts, got %v", got)
	}
	if got := effortsFor(cache, "https://api.anthropic.com/v1", "claude-birch"); !slices.Equal(got, []string{"none", "high"}) {
		t.Errorf("claude-birch = %v", got)
	}
	if got := effortLabel("high", []string{"none", "high"}); got != "On" {
		t.Errorf("toggle high label = %q, want On", got)
	}
	if got := effortsFor(cache, "https://example.invalid/v1", "unknown"); !slices.Equal(got, defaultEffortLevels) {
		t.Errorf("unknown model = %v, want %v", got, defaultEffortLevels)
	}
	if got := fitEffort("max", []string{"low", "medium", "high"}); got != "high" {
		t.Errorf("fitEffort(max) = %q, want high", got)
	}
	if got := fitEffort("low", []string{"none", "high"}); got != "high" {
		t.Errorf("fitEffort(low, [none high]) = %q, want high (never turns thinking off)", got)
	}
}

func TestGatewayRoute(t *testing.T) {
	gw := map[string]any{"api_base": "https://gateway.example.invalid/v1"}
	if p, b, ok := gatewayRoute("claude-birch-1", gw); !ok || p != "anthropic" || b != "https://gateway.example.invalid" {
		t.Errorf("claude route = %q, %q, %v", p, b, ok)
	}
	if p, b, ok := gatewayRoute("gemini-brook-1", gw); !ok || p != "openai-chat" || b != "https://gateway.example.invalid/v1" {
		t.Errorf("gemini route = %q, %q, %v", p, b, ok)
	}
	if p, b, ok := gatewayRoute("meadow-1", gw); !ok || p != "openai-responses" || b != "https://gateway.example.invalid/v1" {
		t.Errorf("default route = %q, %q, %v", p, b, ok)
	}
}

func TestSavedConnectionModels(t *testing.T) {
	home := t.TempDir()
	cfgJSON := `{
  "connections": {
    "work": {
      "models": ["meadow-2", "meadow-1", "meadow-2"],
      "config": {"provider": "openai-responses", "api_base": "https://api.openai.com/v1", "api_key_env": "OPENAI_API_KEY"}
    }
  }
}`
	if err := os.WriteFile(filepath.Join(home, "config.json"), []byte(cfgJSON), 0o600); err != nil {
		t.Fatal(err)
	}
	sessionCfg := map[string]any{
		"connection_id": "work",
		"provider":      "openai-responses",
		"api_base":      "https://api.openai.com/v1",
		"api_key_env":   "OPENAI_API_KEY",
	}
	if got := savedConnectionModels(home, sessionCfg); !slices.Equal(got, []string{"meadow-2", "meadow-1"}) {
		t.Errorf("matching connection = %v", got)
	}
	sessionCfg["api_base"] = "https://other.example.invalid/v1"
	if got := savedConnectionModels(home, sessionCfg); len(got) != 0 {
		t.Errorf("mismatched api_base should ignore saved models, got %v", got)
	}
}

func TestValidateSessionID(t *testing.T) {
	for _, good := range []string{"20261208-100000-abc123", "s1", "A_B.C-1"} {
		if err := validateSessionID(good); err != nil {
			t.Errorf("validateSessionID(%q) = %v, want nil", good, err)
		}
	}
	for _, bad := range []string{"", ".", "..", "../escape", "a/b", ".hidden", "-dash"} {
		if err := validateSessionID(bad); err == nil {
			t.Errorf("validateSessionID(%q) = nil, want error", bad)
		}
	}
}
