package freehand

import (
	"bytes"
	"cmp"
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"net/url"
	"os/exec"
	"path/filepath"
	"slices"
	"strings"
	"time"
	"unicode"

	"github.com/afrase/nushi/internal/procgroup"
	"github.com/afrase/nushi/internal/regularfile"
)

const (
	modelsTimeout   = 10 * time.Second
	modelsMaxOutput = 4 << 20
	cacheFileLimit  = 64 << 20
)

// modelEntry is one model Freehand can run: its slug (written to
// config.json) and its display name (shown in the picker).
type modelEntry struct {
	ID   string
	Name string
}

// allEffortLevels is Freehand's full ordered effort scale (modelmetadata.py).
var allEffortLevels = []string{"none", "low", "medium", "high", "xhigh", "max"}

// defaultEffortLevels is offered when a model has no published effort list.
var defaultEffortLevels = []string{"low", "medium", "high", "xhigh", "max"}

// hostProviders mirrors Freehand's modelmetadata.HOST_PROVIDERS.
var hostProviders = []struct{ suffix, name string }{
	{"api.openai.com", "openai"},
	{"chatgpt.com", "openai"},
	{"api.anthropic.com", "anthropic"},
	{"generativelanguage.googleapis.com", "google"},
	{"api.x.ai", "xai"},
	{"api.groq.com", "groq"},
	{"api.mistral.ai", "mistral"},
	{"amazonaws.com", "amazon-bedrock"},
	{"openai.azure.com", "azure"},
	{"services.ai.azure.com", "azure-cognitive-services"},
	{"services.ai.azure.com", "azure"},
	{"aiplatform.googleapis.com", "google-vertex"},
	{"aiplatform.googleapis.com", "google-vertex-anthropic"},
}

// listModels runs `freehand models`, for timeout at most (modelsTimeout),
// and parses its output. Freehand uses its own configured provider and
// credentials; Nushi never reads auth.json.
func listModels(ctx context.Context, bin string, timeout time.Duration) ([]modelEntry, error) {
	ctx, cancel := context.WithTimeout(ctx, timeout)
	defer cancel()
	cmd := exec.CommandContext(ctx, bin, "models")
	procgroup.Bound(cmd) // what it starts ends with it; on Windows, batchfile.Guard too
	var out, errBuf bytes.Buffer
	cmd.Stdout = &limitedWriter{w: &out, left: modelsMaxOutput}
	cmd.Stderr = &limitedWriter{w: &errBuf, left: 64 << 10}
	if err := cmd.Run(); err != nil {
		msg := strings.TrimSpace(errBuf.String())
		if msg != "" {
			return nil, fmt.Errorf("freehand models: %s", msg)
		}
		return nil, fmt.Errorf("freehand models: %w", err)
	}
	return parseModelsOutput(out.String()), nil
}

// modelSlug says id can be a slug in `freehand models`' lines: one word
// (no space, which the line's format puts between slug and name), with
// no control character and no parenthesis (which marks the name).
func modelSlug(id string) bool {
	return id != "" && !strings.ContainsFunc(id, func(r rune) bool {
		return unicode.IsSpace(r) || unicode.IsControl(r) || r == '(' || r == ')'
	})
}

type limitedWriter struct {
	w    io.Writer
	left int64
}

func (l *limitedWriter) Write(p []byte) (int, error) {
	if l.left <= 0 {
		return len(p), nil
	}
	if int64(len(p)) > l.left {
		p = p[:l.left]
	}
	n, err := l.w.Write(p)
	l.left -= int64(n)
	return n, err
}

// parseModelsOutput reads `freehand models` stdout: one model per line,
// either "<slug>" or "<slug>  (<display name>)". That format isn't
// recorded in docs/facts/freehand.md, so a line whose slug isn't one
// (modelSlug) is skipped: a heading, a sentence or a warning is left out
// of the picker rather than offered as a model to write to a session's
// config.json.
func parseModelsOutput(out string) []modelEntry {
	var models []modelEntry
	seen := map[string]bool{}
	for line := range strings.SplitSeq(out, "\n") {
		line = strings.TrimSpace(line)
		if line == "" {
			continue
		}
		id, name := line, line
		if slug, rest, ok := strings.Cut(line, "  ("); ok && strings.HasSuffix(rest, ")") {
			id = strings.TrimSpace(slug)
			if disp := strings.TrimSpace(strings.TrimSuffix(rest, ")")); disp != "" {
				name = disp
			}
		}
		if !modelSlug(id) || seen[id] {
			continue
		}
		seen[id] = true
		models = append(models, modelEntry{ID: id, Name: name})
	}
	return models
}

// modelsCache holds what Freehand has cached in $FREEHAND_HOME/models.json:
// display names, context windows, and per-service reasoning effort tables.
type modelsCache struct {
	Models  map[string]cachedModel       `json:"models"`
	Efforts map[string]map[string]string `json:"efforts"`
}

type cachedModel struct {
	DisplayName   string `json:"display_name"`
	ContextWindow int    `json:"context_window"`
}

func readModelsCache(home string) modelsCache {
	if home == "" {
		return modelsCache{}
	}
	raw, err := regularfile.Read(filepath.Join(home, "models.json"), cacheFileLimit)
	if err != nil {
		return modelsCache{}
	}
	var c modelsCache
	if json.Unmarshal(raw, &c) != nil {
		return modelsCache{}
	}
	return c
}

// savedConnectionModels returns the explicit model list configured on the
// session's active connection in $FREEHAND_HOME/config.json, if any and if
// the connection still matches the session's provider/gateway.
func savedConnectionModels(home string, sessionCfg sessionConfig) []string {
	if home == "" {
		return nil
	}
	connID := sessionCfg.text("connection_id")
	if connID == "" {
		return nil
	}
	raw, err := regularfile.Read(filepath.Join(home, "config.json"), cacheFileLimit)
	if err != nil {
		return nil
	}
	var settings struct {
		Connections map[string]struct {
			Models []string      `json:"models"`
			Config sessionConfig `json:"config"`
		} `json:"connections"`
	}
	if json.Unmarshal(raw, &settings) != nil {
		return nil
	}
	profile, ok := settings.Connections[connID]
	if !ok || len(profile.Models) == 0 || profile.Config == nil {
		return nil
	}
	gateway, _ := sessionCfg.value("gateway")
	savedGateway, _ := profile.Config.value("gateway")
	if !sameJSON(gateway, savedGateway) {
		return nil
	}
	if gateway == nil && !sameConnection(sessionCfg, profile.Config) {
		return nil
	}
	var out []string
	seen := map[string]bool{}
	for _, m := range profile.Models {
		if m = strings.TrimSpace(m); m != "" && !seen[m] {
			seen[m] = true
			out = append(out, m)
		}
	}
	return out
}

func sameJSON(a, b any) bool {
	ab, errA := json.Marshal(a)
	bb, errB := json.Marshal(b)
	return errA == nil && errB == nil && bytes.Equal(ab, bb)
}

func sameConnection(a, b sessionConfig) bool {
	normBase := func(c sessionConfig) string {
		return strings.TrimRight(c.text("api_base"), "/")
	}
	return cmp.Or(a.text("provider"), "openai-responses") == cmp.Or(b.text("provider"), "openai-responses") &&
		normBase(a) == normBase(b) &&
		a.text("api_key_env") == b.text("api_key_env")
}

// effortsFor returns the reasoning effort levels Freehand offers for model
// at apiBase: an empty slice when the model cannot set effort, or
// defaultEffortLevels when no table specifies it.
func effortsFor(cache modelsCache, apiBase, model string) []string {
	if model == "" {
		return nil
	}
	host := ""
	if u, err := url.Parse(apiBase); err == nil {
		host = strings.ToLower(u.Hostname())
	}
	if host != "" && len(cache.Efforts) > 0 {
		var services []string
		for _, hp := range hostProviders {
			if host == hp.suffix || strings.HasSuffix(host, "."+hp.suffix) {
				services = append(services, hp.name)
			}
		}
		services = append(services, host)
		plain, _, _ := strings.Cut(model, "@")
		bare := plain
		if _, after, ok := strings.CutLast(plain, "/"); ok {
			bare = after
		}
		names := []string{model, plain, bare, plain + "@default"}
		for _, svc := range services {
			table := cache.Efforts[svc]
			if len(table) == 0 {
				continue
			}
			for _, name := range names {
				if raw, ok := table[name]; ok {
					return parseEffortList(raw)
				}
			}
		}
	}
	return slices.Clone(defaultEffortLevels)
}

func parseEffortList(raw string) []string {
	var out []string
	for f := range strings.FieldsSeq(raw) {
		if slices.Contains(allEffortLevels, f) && !slices.Contains(out, f) {
			out = append(out, f)
		}
	}
	return out
}

func effortLabel(level string, offered []string) string {
	switch level {
	case "none":
		return "Off"
	case "low":
		return "Low"
	case "medium":
		return "Medium"
	case "high":
		if slices.Equal(offered, []string{"none", "high"}) {
			return "On"
		}
		return "High"
	case "xhigh":
		return "Extra high"
	case "max":
		return "Max"
	default:
		return level
	}
}

// fitEffort mirrors Freehand's session.fit_effort: the offered level
// nearest to effort (higher on a tie), never turning thinking off when
// another level exists.
func fitEffort(effort string, offered []string) string {
	if len(offered) == 0 || slices.Contains(offered, effort) {
		return effort
	}
	at := slices.Index(allEffortLevels, effort)
	if at < 0 {
		at = slices.Index(allEffortLevels, "high")
	}
	var choices []string
	for _, e := range offered {
		if e != "none" {
			choices = append(choices, e)
		}
	}
	if len(choices) == 0 {
		choices = offered
	}
	best := choices[0]
	bestDist := absInt(slices.Index(allEffortLevels, best) - at)
	for _, c := range choices[1:] {
		idx := slices.Index(allEffortLevels, c)
		dist := absInt(idx - at)
		if dist < bestDist || (dist == bestDist && idx > slices.Index(allEffortLevels, best)) {
			best, bestDist = c, dist
		}
	}
	return best
}

func absInt(x int) int {
	if x < 0 {
		return -x
	}
	return x
}

// gatewayRoute mirrors Freehand's session.gateway_route for a gateway
// config object (with non-empty api_base).
func gatewayRoute(model string, gw sessionConfig) (provider, apiBase string, ok bool) {
	base := strings.TrimRight(gw.text("api_base"), "/")
	if base == "" {
		return "", "", false
	}
	if strings.Contains(model, "claude-") {
		anthBase := gw.text("anthropic_api_base")
		if anthBase == "" {
			anthBase = strings.TrimSuffix(base, "/v1")
		}
		return "anthropic", anthBase, true
	}
	if strings.Contains(model, "gemini-") {
		return "openai-chat", base, true
	}
	return "openai-responses", base, true
}

// validateSessionID matches Freehand's ACP regex `[A-Za-z0-9][A-Za-z0-9_.-]*`.
func validateSessionID(sid string) error {
	if sid == "" || sid == "." || sid == ".." {
		return errors.New("invalid sessionId")
	}
	for i := range len(sid) {
		c := sid[i]
		alnum := (c >= 'A' && c <= 'Z') || (c >= 'a' && c <= 'z') || (c >= '0' && c <= '9')
		extra := i > 0 && (c == '_' || c == '.' || c == '-')
		if !alnum && !extra {
			return errors.New("invalid sessionId")
		}
	}
	return nil
}
