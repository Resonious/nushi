package freehand

import (
	"cmp"
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"maps"
	"os"
	"path/filepath"
	"slices"

	acp "github.com/afrase/acp-go/unstable"

	"github.com/afrase/nushi/internal/atomicfile"
	"github.com/afrase/nushi/internal/regularfile"
)

// sessionConfig is a Freehand session's config.json, and a connection's
// config in $FREEHAND_HOME/config.json, which has the same keys. It is
// Freehand's own file, of any key, and a pick writes it back with every
// key it held (TestSessionConfigBytes), so it stays a map, read and
// changed only through the methods below (tools/go-rules/open-maps.txt).
type sessionConfig map[string]any

// text is the string under key, "" when key holds none.
func (c sessionConfig) text(key string) string {
	s, _ := c[key].(string)
	return s
}

// object is the object under key: the same map, so a change to it is a
// change to c; nil when key holds none.
func (c sessionConfig) object(key string) sessionConfig {
	o, _ := c[key].(map[string]any) // as encoding/json decodes an object
	return o
}

// value is what key holds, as encoding/json decoded it, and whether key
// is there at all.
func (c sessionConfig) value(key string) (any, bool) {
	v, ok := c[key]
	return v, ok
}

// set puts v under key.
func (c sessionConfig) set(key string, v any) {
	c[key] = v
}

// keys are c's keys, sorted.
func (c sessionConfig) keys() []string {
	return slices.Sorted(maps.Keys(c))
}

// sessionFile is a session's config.json, inside an os.Root of
// $FREEHAND_HOME/sessions: it is read, written and put back there, never
// through a link (docs/security/running-agents.md's Freehand bridge), so
// a link in the session's folder, or the folder swapped for one, can't
// send the write elsewhere.
type sessionFile struct {
	root *os.Root
	name string      // sessions/-relative: <sid>/config.json
	mode os.FileMode // the file's own, kept by a write
}

// write replaces the file with data, whole and atomically.
func (f sessionFile) write(data []byte) error {
	return atomicfile.ReplaceIn(f.root, f.name, data, f.mode)
}

// close lets go of the sessions folder.
func (f sessionFile) close() {
	_ = f.root.Close()
}

// readNoLink reads name inside root, a regular file of at most
// cacheFileLimit and not a link, with its mode.
func readNoLink(root *os.Root, name string) ([]byte, os.FileMode, error) {
	f, fi, err := regularfile.OpenIn(root, name, false)
	if err != nil {
		return nil, 0, err
	}
	defer f.Close() //nolint:errcheck // read-only
	raw, err := regularfile.ReadAll(f, fi, cacheFileLimit)
	return raw, fi.Mode().Perm(), err
}

// prepareSessionConfig reads $FREEHAND_HOME/sessions/<sid>/config.json,
// applies the model or reasoning_effort change, and returns the file (to
// write and close), previous bytes (for rollback), and updated JSON
// bytes.
func (b *bridge) prepareSessionConfig(sid, key, value string) (file sessionFile, prev, next []byte, err error) {
	root, err := os.OpenRoot(filepath.Join(b.cfg.Home, "sessions"))
	if err != nil {
		return sessionFile{}, nil, nil, fmt.Errorf("open sessions folder: %w", err)
	}
	file = sessionFile{root: root, name: filepath.Join(sid, "config.json")}
	fail := func(err error) (sessionFile, []byte, []byte, error) {
		file.close()
		return sessionFile{}, nil, nil, err
	}
	fi, err := root.Lstat(sid)
	if err != nil || fi.Mode()&os.ModeSymlink != 0 || !fi.IsDir() {
		return fail(&acp.Error{Code: acp.ErrorCodeInvalidParams, Message: "Session not found."})
	}
	prev, file.mode, err = readNoLink(root, file.name)
	if err != nil {
		return fail(&acp.Error{Code: acp.ErrorCodeInvalidParams, Message: "Session not found."})
	}
	var cfg sessionConfig
	if err := json.Unmarshal(prev, &cfg); err != nil || cfg == nil {
		return fail(&acp.Error{Code: acp.ErrorCodeInternalError, Message: "Session config is invalid JSON."})
	}
	cache := readModelsCache(b.cfg.Home)
	if err := applyConfigChange(root, sid, cfg, cache, key, value); err != nil {
		return fail(err)
	}
	next, err = json.MarshalIndent(cfg, "", " ")
	if err != nil {
		return fail(err)
	}
	next = append(next, '\n')
	return file, prev, next, nil
}

func applyConfigChange(root *os.Root, sid string, cfg sessionConfig, cache modelsCache, key, value string) error {
	switch key {
	case "model":
		if gw := cfg.object("gateway"); gw != nil {
			if prov, base, routed := gatewayRoute(value, gw); routed {
				oldProv := cfg.text("provider")
				if oldProv != "" && oldProv != prov && sessionHasTranscript(root, sid) {
					return &acp.Error{
						Code:    acp.ErrorCodeInvalidParams,
						Message: fmt.Sprintf("Switching from %s to %s mid-session isn't supported over ACP; start a new chat.", oldProv, prov),
					}
				}
				cfg.set("provider", prov)
				cfg.set("api_base", base)
			}
		}
		cfg.set("model", value)
		applyModelOptions(cfg, cache, value)
		offered := effortsFor(cache, cfg.text("api_base"), value)
		if cur := cfg.text("reasoning_effort"); cur != "" {
			if fitted := fitEffort(cur, offered); fitted != "" {
				cfg.set("reasoning_effort", fitted)
			}
		}
		return nil
	case "reasoning_effort":
		modelName := cfg.text("model")
		offered := effortsFor(cache, cfg.text("api_base"), modelName)
		if len(offered) == 0 || !slices.Contains(offered, value) {
			return &acp.Error{
				Code:    acp.ErrorCodeInvalidParams,
				Message: fmt.Sprintf("%s does not accept reasoning effort %q.", modelName, value),
			}
		}
		cfg.set("reasoning_effort", value)
		return nil
	default:
		return &acp.Error{Code: acp.ErrorCodeInvalidParams, Message: fmt.Sprintf("unsupported config option %q", key)}
	}
}

func applyModelOptions(cfg sessionConfig, cache modelsCache, modelName string) {
	defaults := cfg.object("model_defaults")
	for _, k := range []string{"context_window", "max_output_tokens", "request_extra", "service_tier", "reasoning_effort"} {
		if v, exists := defaults.value(k); exists {
			cfg.set(k, v)
		}
	}
	perModel := cfg.object("model_options").object(modelName)
	for _, k := range perModel.keys() {
		if v, _ := perModel.value(k); v != nil {
			cfg.set(k, v)
		}
	}
	if m, ok := cache.Models[modelName]; ok && m.ContextWindow > 0 {
		cfg.set("context_window", m.ContextWindow)
	}
}

// sessionHasTranscript says the session's transcript.json holds turns.
// One that is there but a link, or not a regular file, isn't read and
// counts as holding them: a switch it would guard is refused rather than
// guessed.
func sessionHasTranscript(root *os.Root, sid string) bool {
	raw, _, err := readNoLink(root, filepath.Join(sid, "transcript.json"))
	if errors.Is(err, regularfile.ErrNotRegular) {
		return true
	}
	if err != nil {
		return false
	}
	var wrapped struct {
		Items []json.RawMessage `json:"items"`
	}
	if json.Unmarshal(raw, &wrapped) == nil && len(wrapped.Items) > 0 {
		return true
	}
	var bare []json.RawMessage
	return json.Unmarshal(raw, &bare) == nil && len(bare) > 0
}

func (b *bridge) readSessionConfig(sid string) sessionConfig {
	if err := validateSessionID(sid); err != nil || b.cfg.Home == "" {
		return nil
	}
	root, err := os.OpenRoot(filepath.Join(b.cfg.Home, "sessions"))
	if err != nil {
		return nil
	}
	defer root.Close() //nolint:errcheck // read-only root
	fi, err := root.Lstat(sid)
	if err != nil || fi.Mode()&os.ModeSymlink != 0 || !fi.IsDir() {
		return nil
	}
	raw, _, err := readNoLink(root, filepath.Join(sid, "config.json"))
	if err != nil {
		return nil
	}
	var cfg sessionConfig
	if json.Unmarshal(raw, &cfg) != nil {
		return nil
	}
	return cfg
}

func (b *bridge) buildOptions(ctx context.Context, sid string) []acp.SessionConfigOption {
	cfg := b.readSessionConfig(sid)
	if cfg == nil {
		return nil
	}
	currentModel := cfg.text("model")
	apiBase := cfg.text("api_base")
	currentEffort := cfg.text("reasoning_effort")
	cache := readModelsCache(b.cfg.Home)

	var entries []modelEntry
	if saved := savedConnectionModels(b.cfg.Home, cfg); len(saved) > 0 {
		for _, id := range saved {
			name := id
			if cm, ok := cache.Models[id]; ok && cm.DisplayName != "" {
				name = cm.DisplayName
			}
			entries = append(entries, modelEntry{ID: id, Name: name})
		}
	} else {
		entries = slices.Clone(b.discoveredModels(ctx))
	}
	for _, id := range cfg.object("model_options").keys() {
		if id != "" && !slices.ContainsFunc(entries, func(e modelEntry) bool { return e.ID == id }) {
			entries = append(entries, modelEntry{ID: id, Name: id})
		}
	}
	if currentModel != "" && !slices.ContainsFunc(entries, func(e modelEntry) bool { return e.ID == currentModel }) {
		name := currentModel
		if cm, ok := cache.Models[currentModel]; ok && cm.DisplayName != "" {
			name = cm.DisplayName
		}
		entries = append([]modelEntry{{ID: currentModel, Name: name}}, entries...)
	}
	if len(entries) == 0 {
		return nil
	}
	if currentModel == "" {
		currentModel = entries[0].ID
	}

	modelOpts := make([]acp.SessionConfigSelectOption, 0, len(entries))
	for _, e := range entries {
		modelOpts = append(modelOpts, acp.SessionConfigSelectOption{
			Value: acp.SessionConfigValueID(e.ID),
			Name:  cmp.Or(e.Name, e.ID),
		})
	}
	out := []acp.SessionConfigOption{{
		ID:       "model",
		Name:     "Model",
		Category: acp.SessionConfigOptionCategoryModel,
		Type:     "select",
		Select: &acp.SessionConfigSelect{
			CurrentValue: acp.SessionConfigValueID(currentModel),
			Options:      acp.SessionConfigSelectOptions{Ungrouped: modelOpts},
		},
	}}

	offered := effortsFor(cache, apiBase, currentModel)
	if len(offered) > 0 {
		if currentEffort == "" || !slices.Contains(offered, currentEffort) {
			currentEffort = fitEffort(currentEffort, offered)
		}
		effortOpts := make([]acp.SessionConfigSelectOption, 0, len(offered))
		for _, lvl := range offered {
			effortOpts = append(effortOpts, acp.SessionConfigSelectOption{
				Value: acp.SessionConfigValueID(lvl),
				Name:  effortLabel(lvl, offered),
			})
		}
		out = append(out, acp.SessionConfigOption{
			ID:       "reasoning_effort",
			Name:     "Reasoning effort",
			Category: acp.SessionConfigOptionCategoryThoughtLevel,
			Type:     "select",
			Select: &acp.SessionConfigSelect{
				CurrentValue: acp.SessionConfigValueID(currentEffort),
				Options:      acp.SessionConfigSelectOptions{Ungrouped: effortOpts},
			},
		})
	}
	return out
}
