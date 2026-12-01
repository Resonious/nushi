package ante

import (
	"encoding/json"
	"testing"

	acp "github.com/afrase/acp-go/unstable"

	"github.com/afrase/nushi/internal/ante/antetest"
)

// storedProviders are the providers the next bridge started (startOn) is
// told Ante has a credential stored for.
var storedProviders []string

// A provider is ready when it needs no credential, when a variable one of
// its references names is set, or when Ante has one stored for it; a
// catalog that doesn't say (0.2) offers none but the session's own.
func TestProviderReady(t *testing.T) {
	env := func(name string) (string, bool) {
		v, ok := map[string]string{"SET_KEY": "x", "EMPTY_KEY": ""}[name]
		return v, ok
	}
	for name, c := range map[string]struct {
		credential string
		stored     bool
		want       bool
	}{
		"none needed":          {`null`, false, true},
		"the catalog says not": {``, true, false},
		"its variable is set":  {`["env:SET_KEY","secret:p"]`, false, true},
		"an empty variable":    {`["env:EMPTY_KEY","secret:p"]`, false, false},
		"no variable":          {`["env:NO_KEY","secret:p"]`, false, false},
		"a stored secret":      {`["env:NO_KEY","secret:p"]`, true, true},
		"one sign-in, stored":  {`"oauth:p"`, true, true},
		"one sign-in, none":    {`"oauth:p"`, false, false},
		"not a reference":      {`{"x":1}`, true, false},
	} {
		p := provider{ID: "p", Credential: json.RawMessage(c.credential)}
		if got := p.ready(map[string]bool{"p": c.stored}, env); got != c.want {
			t.Errorf("%s: ready = %v, want %v", name, got, c.want)
		}
	}
}

// With one provider the model option is the plain list it was. Another
// that is ready makes it groups, one a provider, the session's first,
// every value naming its provider; picking another's model moves the
// session to it, and its group then comes first.
func TestAnotherProvidersModels(t *testing.T) {
	type group struct{ name, values string }
	groups := func(opts []acp.SessionConfigOption) (current string, out []group) {
		for _, o := range opts {
			if o.ID != "model" {
				continue
			}
			current = string(o.Select.CurrentValue)
			for _, v := range o.Select.Options.Ungrouped {
				out = append(out, group{"", string(v.Value)})
			}
			for _, g := range o.Select.Options.Grouped {
				for _, v := range g.Options {
					out = append(out, group{g.Name, string(v.Value)})
				}
			}
		}
		return current, out
	}
	same := func(t *testing.T, got, want []group) {
		t.Helper()
		if len(got) != len(want) {
			t.Fatalf("got %q, want %q", got, want)
		}
		for i := range want {
			if got[i] != want[i] {
				t.Errorf("value %d: %q, want %q", i, got[i], want[i])
			}
		}
	}

	t.Run("one provider", func(t *testing.T) {
		storedProviders = nil
		c := start(t, &antetest.Store{Home: t.TempDir()})
		got, err := c.NewSession(t.Context(), &acp.NewSessionRequest{Cwd: t.TempDir()})
		if err != nil {
			t.Fatal(err)
		}
		current, values := groups(got.ConfigOptions)
		if current != "m1" {
			t.Errorf("current %q", current)
		}
		same(t, values, []group{{"", "m1"}, {"", "m2"}})
	})

	t.Run("two", func(t *testing.T) {
		storedProviders = []string{"other"}
		t.Cleanup(func() { storedProviders = nil })
		c := start(t, &antetest.Store{Home: t.TempDir()})
		got, err := c.NewSession(t.Context(), &acp.NewSessionRequest{Cwd: t.TempDir()})
		if err != nil {
			t.Fatal(err)
		}
		current, values := groups(got.ConfigOptions)
		if current != "fake\x1fm1" {
			t.Errorf("current %q", current)
		}
		same(t, values, []group{{"Fake", "fake\x1fm1"}, {"Fake", "fake\x1fm2"}, {"Other", "other\x1fo1"}})

		set, err := c.SetSessionConfigOption(t.Context(), &acp.SetSessionConfigOptionRequest{SessionID: got.SessionID, ConfigID: "model",
			ValueID: &acp.SetSessionConfigOptionRequestValueID{Value: "other\x1fo1"}})
		if err != nil {
			t.Fatal(err)
		}
		current, values = groups(set.ConfigOptions)
		if current != "other\x1fo1" {
			t.Errorf("current %q after the move", current)
		}
		same(t, values, []group{{"Other", "other\x1fo1"}, {"Fake", "fake\x1fm1"}, {"Fake", "fake\x1fm2"}})

		// A model alone, as a chat picked before there were two, is the
		// session's provider's.
		set, err = c.SetSessionConfigOption(t.Context(), &acp.SetSessionConfigOptionRequest{SessionID: got.SessionID, ConfigID: "model",
			ValueID: &acp.SetSessionConfigOptionRequestValueID{Value: "o1"}})
		if err != nil {
			t.Fatal(err)
		}
		if current, _ = groups(set.ConfigOptions); current != "other\x1fo1" {
			t.Errorf("current %q after a model alone", current)
		}

		// And back.
		set, err = c.SetSessionConfigOption(t.Context(), &acp.SetSessionConfigOptionRequest{SessionID: got.SessionID, ConfigID: "model",
			ValueID: &acp.SetSessionConfigOptionRequestValueID{Value: "fake\x1fm2"}})
		if err != nil {
			t.Fatal(err)
		}
		current, values = groups(set.ConfigOptions)
		if current != "fake\x1fm2" {
			t.Errorf("current %q back on the first", current)
		}
		same(t, values, []group{{"Fake", "fake\x1fm1"}, {"Fake", "fake\x1fm2"}, {"Other", "other\x1fo1"}})
	})
}

// A usage update names the session's model by its id alone, whatever the
// model option's value looks like: the Usage page counts by it.
func TestUsageNamesTheModel(t *testing.T) {
	u := usageUpdate(10, 100, "o1")
	if got := (Harness{}).UsageModel(u.UsageUpdate.Meta); got != "o1" {
		t.Errorf("UsageModel = %q", got)
	}
	if got := (Harness{}).UsageModel(map[string]any{"other": 1}); got != "" {
		t.Errorf("UsageModel of another's _meta = %q", got)
	}
}
