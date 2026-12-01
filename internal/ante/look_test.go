package ante

import (
	"bytes"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"os"
	"path/filepath"
	"slices"
	"strings"
	"sync"
	"testing"
	"time"

	acp "github.com/afrase/acp-go/unstable"

	"github.com/afrase/nushi/internal/ante/antetest"
	"github.com/afrase/nushi/internal/testcheck"
)

// fakeCatalog is what a test's bridge reads of Ante's catalog and stored
// credentials: Fake's, which needs no credential, then Other's, which
// needs a stored secret, and any a test adds while the bridge runs, with
// how often each was read.
type fakeCatalog struct {
	mu        sync.Mutex
	providers []provider
	stored    []string
	// skipped is a catalog.json Ante couldn't parse: it lists its own
	// providers alone (Fake) and says so in words that quote the file.
	skipped               bool
	catReads, storedReads int
}

func newFakeCatalog(stored ...string) *fakeCatalog {
	return &fakeCatalog{stored: stored, providers: []provider{
		{ID: "fake", Name: "Fake", Credential: json.RawMessage(`null`), Models: []catalogModel{{ID: "m1", Description: "Model one"}, {ID: "m2", Description: "Model two"}}},
		{ID: "other", Name: "Other", Credential: json.RawMessage(`["env:NUSHI_TEST_NO_SUCH_KEY","secret:other"]`), Models: []catalogModel{{ID: "o1", Description: "Other one"}}},
	}}
}

func (f *fakeCatalog) read() ([]provider, error) {
	f.mu.Lock()
	defer f.mu.Unlock()
	f.catReads++
	if f.skipped {
		return slices.Clone(f.providers[:1]), fmt.Errorf("%w: %s", errCatalogSkipped, quoted)
	}
	return slices.Clone(f.providers), nil
}

func (f *fakeCatalog) readStored() ([]string, error) {
	f.mu.Lock()
	defer f.mu.Unlock()
	f.storedReads++
	return slices.Clone(f.stored), nil
}

// quoted stands for what an error about catalog.json could quote of it.
const quoted = "made-up-header-value-0451"

// set changes the catalog: Other's added or removed, a third provider
// that needs no credential added or removed, the file half written.
func (f *fakeCatalog) set(change func(f *fakeCatalog)) {
	f.mu.Lock()
	defer f.mu.Unlock()
	change(f)
}

func (f *fakeCatalog) reads() (int, int) {
	f.mu.Lock()
	defer f.mu.Unlock()
	return f.catReads, f.storedReads
}

// third is a provider a test adds to the catalog while the bridge runs.
var third = provider{ID: "third", Name: "Third", Credential: json.RawMessage(`null`), Models: []catalogModel{{ID: "t1"}}}

// lookAlways has every look read again, for the test.
func lookAlways(t *testing.T) {
	t.Helper()
	was := lookEvery
	lookEvery = 0
	t.Cleanup(func() { lookEvery = was })
}

// providersOf are the providers an options list's model option offers,
// by group, and "" for a plain list of one.
func providersOf(opts []acp.SessionConfigOption) []string {
	var out []string
	for _, o := range opts {
		if o.ID != "model" {
			continue
		}
		if len(o.Select.Options.Ungrouped) > 0 {
			out = append(out, "")
		}
		for _, g := range o.Select.Options.Grouped {
			out = append(out, string(g.Group))
		}
	}
	return out
}

func setMode(t *testing.T, c *peer, sid acp.SessionID, mode string) []acp.SessionConfigOption {
	t.Helper()
	got, err := c.SetSessionConfigOption(t.Context(), &acp.SetSessionConfigOptionRequest{SessionID: sid, ConfigID: "mode",
		ValueID: &acp.SetSessionConfigOptionRequestValueID{Value: acp.SessionConfigValueID(mode)}})
	if err != nil {
		t.Fatal(err)
	}
	return got.ConfigOptions
}

// A provider added to the catalog while the bridge runs is offered from
// the next look: in an option's answer, to an open session as an update,
// and after a prompt.
func TestAProviderAddedShows(t *testing.T) {
	lookAlways(t)
	cat := newFakeCatalog()
	c, _ := startWith(t, &antetest.Store{Home: t.TempDir()}, io.Discard, cat)
	a, err := c.NewSession(t.Context(), &acp.NewSessionRequest{Cwd: t.TempDir()})
	testcheck.NoErr(t, err)
	b, err := c.NewSession(t.Context(), &acp.NewSessionRequest{Cwd: t.TempDir()})
	testcheck.NoErr(t, err)
	if got := providersOf(a.ConfigOptions); !slices.Equal(got, []string{""}) {
		t.Fatalf("before: %q", got)
	}

	cat.set(func(f *fakeCatalog) { f.providers = append(f.providers, third) })
	if got := providersOf(setMode(t, c, a.SessionID, "auto")); !slices.Equal(got, []string{"fake", "third"}) {
		t.Errorf("an option's answer offers %q", got)
	}
	testcheck.Wait(t, "the other session told", func() bool {
		return slices.Equal(providersOf(c.lastOptions(b.SessionID)), []string{"fake", "third"})
	})

	// Signed in to Other in a terminal: a prompt looks.
	cat.set(func(f *fakeCatalog) { f.stored = []string{"other"} })
	prompt(t, c, b.SessionID, "hello")
	testcheck.Wait(t, "a prompt's look", func() bool {
		return slices.Equal(providersOf(c.lastOptions(b.SessionID)), []string{"fake", "other", "third"})
	})
}

// A provider removed from the catalog leaves the menu of a session not on
// it; a session on it keeps it, its own, and keeps working.
func TestAProviderRemovedGoes(t *testing.T) {
	lookAlways(t)
	cat := newFakeCatalog("other")
	c, _ := startWith(t, &antetest.Store{Home: t.TempDir()}, io.Discard, cat)
	on, err := c.NewSession(t.Context(), &acp.NewSessionRequest{Cwd: t.TempDir()})
	testcheck.NoErr(t, err)
	off, err := c.NewSession(t.Context(), &acp.NewSessionRequest{Cwd: t.TempDir()})
	testcheck.NoErr(t, err)
	_, err = c.SetSessionConfigOption(t.Context(), &acp.SetSessionConfigOptionRequest{SessionID: on.SessionID, ConfigID: "model",
		ValueID: &acp.SetSessionConfigOptionRequestValueID{Value: "other\x1fo1"}})
	testcheck.NoErr(t, err)

	cat.set(func(f *fakeCatalog) { f.providers, f.stored = f.providers[:1], nil })
	if got := providersOf(setMode(t, c, off.SessionID, "auto")); !slices.Equal(got, []string{""}) {
		t.Errorf("the session not on it offers %q", got)
	}
	testcheck.Wait(t, "the session on it told", func() bool {
		return slices.Equal(providersOf(c.lastOptions(on.SessionID)), []string{"other", "fake"})
	})
	for _, o := range c.lastOptions(on.SessionID) {
		if o.ID == "model" && o.Select.CurrentValue != "other\x1fo1" {
			t.Errorf("the session on it is on %q", o.Select.CurrentValue)
		}
	}
	if r := prompt(t, c, on.SessionID, "still here"); r.StopReason != "end_turn" {
		t.Errorf("a turn on the removed provider: %q", r.StopReason)
	}
}

// A burst of opens, picks and prompts reads Ante's catalog and
// credentials once: the first opens look together, and the rest find that
// look recent.
func TestABurstLooksOnce(t *testing.T) {
	was := lookEvery
	lookEvery = time.Hour // however slow the machine, the burst is inside it
	t.Cleanup(func() { lookEvery = was })
	cat := newFakeCatalog()
	c, _ := startWith(t, &antetest.Store{Home: t.TempDir()}, io.Discard, cat)
	sids := make([]acp.SessionID, 5)
	var wg sync.WaitGroup
	for i := range sids {
		wg.Go(func() {
			s, err := c.NewSession(t.Context(), &acp.NewSessionRequest{Cwd: t.TempDir()})
			testcheck.NoErr(t, err)
			sids[i] = s.SessionID
		})
	}
	wg.Wait()
	for i := range 20 {
		wg.Go(func() { setMode(t, c, sids[i%len(sids)], modeNames[i%len(modeNames)].id) })
	}
	wg.Wait()
	prompt(t, c, sids[0], "hello")
	if cats, stored := cat.reads(); cats != 1 || stored != 1 {
		t.Errorf("read the catalog %d times and the credentials %d", cats, stored)
	}
}

// A catalog.json Ante couldn't parse keeps the providers last read whole,
// says so once, without its words, and the file put right is read again.
func TestABrokenCatalogKeepsTheLast(t *testing.T) {
	lookAlways(t)
	var log lockedBuffer
	was := warnTo
	warnTo = &log
	t.Cleanup(func() { warnTo = was })
	cat := newFakeCatalog()
	cat.set(func(f *fakeCatalog) { f.providers = append(f.providers, third) })
	c, _ := startWith(t, &antetest.Store{Home: t.TempDir()}, io.Discard, cat)
	s, err := c.NewSession(t.Context(), &acp.NewSessionRequest{Cwd: t.TempDir()})
	testcheck.NoErr(t, err)

	cat.set(func(f *fakeCatalog) { f.skipped = true })
	for range 3 {
		if got := providersOf(setMode(t, c, s.SessionID, "auto")); !slices.Equal(got, []string{"fake", "third"}) {
			t.Fatalf("a half-written catalog.json offers %q", got)
		}
	}
	if n := strings.Count(log.String(), "catalog.json"); n != 1 {
		t.Errorf("said so %d times: %q", n, log.String())
	}
	if strings.Contains(log.String(), quoted) {
		t.Errorf("the log quotes the file: %q", log.String())
	}

	cat.set(func(f *fakeCatalog) { f.skipped, f.providers = false, f.providers[:1] })
	if got := providersOf(setMode(t, c, s.SessionID, "strict")); !slices.Equal(got, []string{""}) {
		t.Errorf("the file put right offers %q", got)
	}
}

// A first catalog without catalog.json is Ante's own providers: better
// than none.
func TestABrokenCatalogFirst(t *testing.T) {
	var log lockedBuffer
	was := warnTo
	warnTo = &log
	t.Cleanup(func() { warnTo = was })
	cat := newFakeCatalog()
	cat.set(func(f *fakeCatalog) { f.skipped = true })
	c, _ := startWith(t, &antetest.Store{Home: t.TempDir()}, io.Discard, cat)
	s, err := c.NewSession(t.Context(), &acp.NewSessionRequest{Cwd: t.TempDir()})
	testcheck.NoErr(t, err)
	for _, o := range s.ConfigOptions {
		if o.ID == "model" && len(o.Select.Options.Ungrouped) != 2 {
			t.Errorf("models %+v", o.Select.Options.Ungrouped)
		}
	}
}

// lockedBuffer is a log the bridge's goroutines write while a test reads.
type lockedBuffer struct {
	mu sync.Mutex
	b  bytes.Buffer
}

func (l *lockedBuffer) Write(p []byte) (int, error) {
	l.mu.Lock()
	defer l.mu.Unlock()
	return l.b.Write(p)
}

func (l *lockedBuffer) String() string {
	l.mu.Lock()
	defer l.mu.Unlock()
	return l.b.String()
}

// The real reader takes Ante's warning that it skipped catalog.json as
// errCatalogSkipped, with the providers it listed, and keeps none of the
// warning's words; another entry skipped is a catalog read whole.
func TestCatalogSkippedIsKnown(t *testing.T) {
	const out = `{"providers":[{"id":"fake","display_name":"Fake","credential":null,"preferred_models":[{"id":"m1"}]}]}`
	for warning, skipped := range map[string]bool{
		"warning: skipped catalog entry /x/catalog.json: Failed to parse catalog from JSON: EOF while parsing a string \"" + quoted: true,
		"warning: skipped catalog entry providers.mine: unknown variant `" + quoted + "`":                                           false,
		"": false,
	} {
		bin := filepath.Join(t.TempDir(), "ante")
		testcheck.Write(t, bin, "#!/bin/sh\necho '"+warning+"' >&2\necho '"+out+"'\n")
		testcheck.NoErr(t, os.Chmod(bin, 0o700))
		got, err := catalog(bin)
		if len(got) != 1 || got[0].ID != "fake" || errors.Is(err, errCatalogSkipped) != skipped || skipped && strings.Contains(err.Error(), quoted) {
			t.Errorf("%q: %+v, %v", warning, got, err)
		}
	}
}
