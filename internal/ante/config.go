package ante

import (
	"bytes"
	"cmp"
	"context"
	"encoding/json"
	"fmt"
	"os"
	"slices"
	"strings"

	acp "github.com/afrase/acp-go/unstable"
)

// provider is one of Ante's catalog's providers (`ante catalog`): its
// name, its models, which the protocol doesn't carry, and where its
// credential comes from.
type provider struct {
	ID   string `json:"id"`
	Name string `json:"display_name"`
	// Credential is null for a provider that needs none, else one
	// reference or a list of them, the first that's there used:
	// "env:<NAME>", "secret:<name>", "oauth:<name>" (0.3 on; a 0.2 catalog
	// has no such key).
	Credential json.RawMessage `json:"credential"`
	Models     []catalogModel  `json:"preferred_models"`
}

// catalogModel is one of a provider's models in the catalog.
type catalogModel struct {
	ID          string   `json:"id"`
	Description string   `json:"description"`
	Effort      string   `json:"effort"`
	Supported   []string `json:"supported_efforts"`
}

// ready says the provider can run a turn as things stand: it needs no
// credential, or one of its references is there, an environment variable
// set (env) or a secret or sign-in Ante has stored for it (stored, by
// provider id: credentials). Nothing here reads a credential's value.
func (p provider) ready(stored map[string]bool, env func(string) (string, bool)) bool {
	raw := bytes.TrimSpace(p.Credential)
	if len(raw) == 0 {
		return false // a catalog that doesn't say
	}
	if string(raw) == "null" {
		return true
	}
	var refs []string
	if json.Unmarshal(raw, &refs) != nil {
		var one string
		if json.Unmarshal(raw, &one) != nil {
			return false
		}
		refs = []string{one}
	}
	for _, ref := range refs {
		if name, ok := strings.CutPrefix(ref, "env:"); ok {
			if v, set := env(name); set && v != "" {
				return true
			}
		}
	}
	return stored[p.ID]
}

// otherProvider parts a model option's value into its provider and its
// model, "<provider>\x1f<model>", when the option offers several
// providers: every value then names its provider, the session's own too,
// so the model picked for a chat says where it runs, and a new chat
// started on what was last picked goes to that provider. With one
// provider a value is the model's id alone, as before there were others.
// No provider or model id holds the unit separator.
const otherProvider = "\x1f"

// offered are the providers whose models the session's model option
// lists: its own first, then the catalog's others that are ready and have
// models, in the catalog's order.
func (b *bridge) offered(in info) []provider {
	stored := b.stored()
	var own, others []provider
	for _, p := range b.catalog() {
		switch {
		case p.ID == in.Provider.ID:
			own = append(own, p)
		case len(p.Models) > 0 && p.ready(stored, os.LookupEnv):
			others = append(others, p)
		}
	}
	if len(own) == 0 {
		own = []provider{{ID: in.Provider.ID, Name: in.Provider.Name}}
	}
	return append(own, others...)
}

// ladder is Ante's effort scale; a model that reasons takes any of it
// (Ante rounds down to what the model has) unless it names its own.
var ladder = []string{"min", "low", "medium", "high", "xhigh", "max"}

// permissionMode is one of Ante's permission modes: its id, its name and
// what it does.
type permissionMode struct{ id, name, about string }

// modeNames are Ante's permission modes, in order.
var modeNames = []permissionMode{
	{"strict", "Strict", "Asks before a tool call unless it's provably safe"},
	{"auto", "Auto", "Runs a tool call unless it's provably dangerous"},
	{"yolo", "Yolo", "Never asks, deny rules included"},
}

// options are the session's model, when the model reasons its effort, and
// its permission mode: a config option of category mode, as other agents
// give theirs (ADR 0030), not ACP's legacy modes. The models are the
// session's provider's, from Ante's catalog; with other providers ready
// (offered) each one's are a group under its name, the session's first,
// and picking one of another's moves the session to that provider (ADR
// 0151).
func (b *bridge) options(in info) []acp.SessionConfigOption {
	type value struct {
		Value string `json:"value"`
		Name  string `json:"name"`
		About string `json:"description"`
	}
	choices := func(values []value) []acp.SessionConfigSelectOption {
		var opts []acp.SessionConfigSelectOption
		for _, v := range values {
			opts = append(opts, acp.SessionConfigSelectOption{Value: acp.SessionConfigValueID(v.Value), Name: v.Name, Description: v.About})
		}
		return opts
	}
	var groups []acp.SessionConfigSelectGroup
	for i, p := range b.offered(in) {
		var models []value
		for _, m := range p.Models {
			models = append(models, value{m.ID, cmp.Or(m.Description, m.ID), ""})
		}
		if i == 0 && !slices.ContainsFunc(models, func(v value) bool { return v.Value == in.Model.ID }) {
			models = append([]value{{in.Model.ID, in.Model.ID, ""}}, models...)
		}
		groups = append(groups, acp.SessionConfigSelectGroup{Group: acp.SessionConfigGroupID(p.ID), Name: cmp.Or(p.Name, p.ID), Options: choices(models)})
	}
	efforts := b.efforts(in)
	option := func(id, name, category, current string, values []value) acp.SessionConfigOption {
		return acp.SessionConfigOption{ID: acp.SessionConfigID(id), Name: name, Category: acp.SessionConfigOptionCategory(category),
			Select: &acp.SessionConfigSelect{CurrentValue: acp.SessionConfigValueID(current), Options: acp.SessionConfigSelectOptions{Ungrouped: choices(values)}}}
	}
	model := option("model", "Model", "model", in.Model.ID, nil)
	if len(groups) == 1 { // one provider: a plain list, as it was
		model.Select.Options = acp.SessionConfigSelectOptions{Ungrouped: groups[0].Options}
	} else {
		for _, g := range groups {
			for i := range g.Options {
				g.Options[i].Value = acp.SessionConfigValueID(string(g.Group) + otherProvider + string(g.Options[i].Value))
			}
		}
		model.Select.CurrentValue = acp.SessionConfigValueID(in.Provider.ID + otherProvider + in.Model.ID)
		model.Select.Options = acp.SessionConfigSelectOptions{Grouped: groups}
	}
	out := []acp.SessionConfigOption{model}
	if len(efforts) > 0 {
		var values []value
		for _, e := range efforts {
			values = append(values, value{e, e, ""})
		}
		out = append(out, option("effort", "Effort", "thought_level", in.Model.Effort, values))
	}
	var modes []value
	for _, m := range modeNames {
		modes = append(modes, value{m.id, m.name, m.about})
	}
	return append(out, option("mode", "Mode", "mode", in.PermissionMode, modes))
}

// efforts are the session's model's effort levels: its own, else its
// catalog entry's, else Ante's whole ladder when it reasons at all.
func (b *bridge) efforts(in info) []string {
	efforts := in.Model.Supported
	for _, p := range b.catalog() {
		for _, m := range p.Models {
			if p.ID == in.Provider.ID && m.ID == in.Model.ID && len(efforts) == 0 {
				efforts = m.Supported
			}
		}
	}
	if len(efforts) == 0 && in.Model.Effort != "" {
		efforts = ladder
	}
	return efforts
}

// configUpdates tell the client the session's options, its mode among
// them, as Ante now has them.
func (b *bridge) configUpdates(in info) []acp.SessionUpdate {
	return []acp.SessionUpdate{{SessionUpdate: "config_option_update", ConfigOptionUpdate: &acp.ConfigOptionUpdate{ConfigOptions: b.options(in)}}}
}

// setOption changes the model (at its catalog effort; a value that names
// a provider takes the session to it, otherProvider) or the effort,
// which Ante takes from the next turn on, or the mode, at once; none
// writes Ante's settings.
func (s *session) setOption(ctx context.Context, id, value string) ([]acp.SessionConfigOption, error) {
	s.mu.Lock()
	model := map[string]any{"id": s.info.Model.ID}
	s.mu.Unlock()
	var err error
	switch id {
	case "model":
		provider, of, other := strings.Cut(value, otherProvider)
		if !other {
			provider, of = "", value
		}
		model["id"] = of
		_, err = s.updateModel(ctx, model, provider)
	case "effort":
		model["effort"] = value
		_, err = s.updateModel(ctx, model, "")
	case "mode":
		err = s.setMode(ctx, value)
	default:
		return nil, fmt.Errorf("no option %q", id)
	}
	if err != nil {
		return nil, err
	}
	s.b.look() // a provider added or signed in to since shows in the options
	s.mu.Lock()
	defer s.mu.Unlock()
	return s.b.options(s.info), nil
}

// updateModel changes the session's model or its effort, on provider if
// one is named, else its own (UpdateSession: a model alone stays on the
// session's provider, whatever its id), then asks Ante how full the
// context is again (ContextReport, which handle keeps): another model has
// another limit, and an image's room goes by it (imageRoom).
func (s *session) updateModel(ctx context.Context, model map[string]any, provider string) (event, error) {
	update := map[string]any{"model": model}
	if provider != "" {
		update["provider"] = provider
	}
	ev, err := s.await(ctx, map[string]any{"UpdateSession": update}, "SessionUpdated")
	if err != nil {
		return ev, err
	}
	_, _ = s.await(ctx, "ContextReport", "ContextReport") // the change is made; without an answer the old limit stays
	return ev, nil
}

// setMode changes the permission mode, at once.
func (s *session) setMode(ctx context.Context, mode string) error {
	if !slices.ContainsFunc(modeNames, func(m permissionMode) bool { return m.id == mode }) {
		return fmt.Errorf("no mode %q", mode)
	}
	_, err := s.await(ctx, map[string]any{"UpdateSession": map[string]any{"permission_mode": mode}}, "SessionUpdated")
	return err
}
