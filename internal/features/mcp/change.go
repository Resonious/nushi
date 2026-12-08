package mcp

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"path/filepath"
	"regexp"
	"slices"
	"strings"
	"unicode"

	"github.com/afrase/nushi/internal/model"
)

// serverConfig is an MCP server's config, as the app sends it and the
// agent's file holds it: JSON with any key the agent takes (Claude's,
// Ante's, PiG's, each its own), all of which must reach the agent as they
// came. So it stays an open object rather than a struct of the few keys
// Nushi masks. Masking is a walk over those keys by name (masked,
// unmasked): object and text read a nested object or a string as JSON
// decodes it, and a masked value is written back under its key.
type serverConfig map[string]any

// object is the object under key: the same map, so a change to it is a
// change to c; nil when key holds none.
func (c serverConfig) object(key string) serverConfig {
	o, _ := c[key].(map[string]any) // as encoding/json decodes an object
	return o
}

// text is the string under key, and whether key holds one.
func (c serverConfig) text(key string) (string, bool) {
	s, ok := c[key].(string)
	return s, ok
}

// decode reads a server's config, which must be a JSON object.
func decode(config string) (serverConfig, error) {
	var cfg serverConfig
	if err := json.Unmarshal([]byte(config), &cfg); err != nil || cfg == nil {
		return nil, errors.New("the config isn't a JSON object")
	}
	return cfg, nil
}

var validName = regexp.MustCompile(`^[A-Za-z0-9_-]+$`)

// target refuses a server the agent's CLI shouldn't be asked about: an
// unknown scope, a folder that isn't absolute and clean (it names the
// project, and the CLI runs in it), or a name that isn't letters, digits,
// - and _ (one starting with "-" would read as a flag).
func target(folder, scope, name string) error {
	switch {
	case !slices.Contains([]string{"user", "project", "local"}, scope):
		return fmt.Errorf("servers can't be changed in %q here", scope)
	case !filepath.IsAbs(folder) || filepath.Clean(folder) != folder:
		return fmt.Errorf("%q is not an absolute folder", folder)
	case !validName.MatchString(name) || strings.HasPrefix(name, "-"):
		return errors.New("a name can only have letters, digits, - and _, and can't start with -")
	}
	return nil
}

// check refuses what the agent would refuse anyway, with a clearer reason.
func check(folder, scope, name, config string) error {
	if err := target(folder, scope, name); err != nil {
		return err
	}
	_, err := decode(config)
	return err
}

// The changes below run to the end once begun, even if the app goes: a
// CLI killed while it writes the agent's config could leave it half written,
// and an edit stopped between its remove and its add would lose the server
// (its secrets the app never had).

// Add adds a server to a scope; folder names the project for project and
// local scope.
func (s *Service) Add(ctx context.Context, folder, scope, name, config string) error {
	ctx = context.WithoutCancel(ctx)
	if err := check(folder, scope, name, config); err != nil {
		return err
	}
	if err := s.config.Add(ctx, folder, scope, name, config); err != nil {
		return err
	}
	s.notify(folder, scope)
	return nil
}

// replacer is a Config that replaces a server's config in one write
// (Ante's: one change of its settings file, under its lock), so nothing
// between a remove and an add can lose the server.
type replacer interface {
	Replace(ctx context.Context, folder, scope, name, config string) error
}

// Edit replaces a server's config, keeping its name and scope. An env or
// header value left as Mask keeps the value it had. Where the Config can
// (replacer) it is one write; else (Claude's CLI has no edit) a remove
// and an add, and when the add fails, the old config is put back.
func (s *Service) Edit(ctx context.Context, folder, scope, name, config string) error {
	ctx = context.WithoutCancel(ctx)
	if err := check(folder, scope, name, config); err != nil {
		return err
	}
	old, err := s.stored(folder, scope, name)
	if err != nil {
		return err
	}
	if config, err = unmasked(config, old); err != nil {
		return err
	}
	if r, ok := s.config.(replacer); ok {
		if err := r.Replace(ctx, folder, scope, name, config); err != nil {
			return err
		}
		s.notify(folder, scope)
		return nil
	}
	if err := s.config.Remove(ctx, folder, scope, name); err != nil {
		return err
	}
	if err := s.config.Add(ctx, folder, scope, name, config); err != nil {
		if back := s.config.Add(ctx, folder, scope, name, old); back != nil {
			return fmt.Errorf("%w; putting the old config back failed too: %w", err, back)
		}
		return err
	}
	s.notify(folder, scope)
	return nil
}

// Remove removes a server from a scope.
func (s *Service) Remove(ctx context.Context, folder, scope, name string) error {
	ctx = context.WithoutCancel(ctx)
	if err := target(folder, scope, name); err != nil {
		return err
	}
	if err := s.config.Remove(ctx, folder, scope, name); err != nil {
		return err
	}
	s.notify(folder, scope)
	return nil
}

// stored is a server's config as the agent has it.
func (s *Service) stored(folder, scope, name string) (string, error) {
	servers, err := s.config.Servers(folder)
	if err != nil {
		return "", err
	}
	for _, sv := range servers {
		if sv.Scope == scope && sv.Name == name {
			return sv.Config, nil
		}
	}
	return "", fmt.Errorf("no %s server %q", scope, name)
}

// notify tells the chats the change reaches: every chat for user scope;
// for project and local scope the chats in folder's project or below
// folder (a .mcp.json counts for the folders under it), or in folder
// alone for an agent that reads only its own (ownFolder).
func (s *Service) notify(folder, scope string) {
	if s.changed == nil {
		return
	}
	if scope == "user" {
		s.changed(s.agent, func(string) bool { return true })
		return
	}
	if o, ok := s.config.(ownFolder); ok && o.OwnFolderOnly() {
		s.changed(s.agent, func(f string) bool { return f == folder })
		return
	}
	project := s.config.Project(folder)
	s.changed(s.agent, func(f string) bool {
		return f == folder || strings.HasPrefix(f, folder+"/") || s.config.Project(f) == project
	})
}

// ownFolder is a Config whose project servers count in their folder
// alone, not in the folders under it (PiG reads only the session's own
// .pig/mcp.json, docs/facts/pig.md), so a change there tells only that
// folder's chats.
type ownFolder interface{ OwnFolderOnly() bool }

// SetOn turns a server on or off: a project server for folder's project
// (on approves it), a local one there, and one of yours where the shape's
// UserSwitch says (for the project, or everywhere). Any other scope is refused by
// target; the agent's Config refuses what it can't turn off. An empty
// scope is project, as before scopes were asked.
func (s *Service) SetOn(ctx context.Context, folder, scope, name string, on bool) error {
	ctx = context.WithoutCancel(ctx)
	if scope == "" {
		scope = "project"
	}
	if err := target(folder, scope, name); err != nil {
		return err
	}
	if scope != "project" { // the server must be one of the scope asked
		if _, err := s.stored(folder, scope, name); err != nil {
			return err
		}
	}
	if err := s.config.SetOn(ctx, folder, scope, name, on); err != nil {
		return err
	}
	reach := "project" // per project, whatever the scope (Claude's /mcp)
	if scope == "user" && s.config.Shape().UserSwitch == model.SwitchEverywhere {
		reach = "user" // in your own file (PiG's): every chat
	}
	s.notify(folder, reach)
	return nil
}

// Login signs in to a server that needs it (any scope: a plugin's or a
// connector's name too), waiting until the browser is done; Logout forgets
// the sign-in. A sign-in counts wherever the server is used.
func (s *Service) Login(ctx context.Context, folder, name string) error {
	return s.account(ctx, folder, name, s.config.Login)
}

func (s *Service) Logout(ctx context.Context, folder, name string) error {
	return s.account(ctx, folder, name, s.config.Logout)
}

func (s *Service) account(ctx context.Context, folder, name string, do func(context.Context, string, string) error) error {
	if !filepath.IsAbs(folder) || filepath.Clean(folder) != folder {
		return fmt.Errorf("%q is not an absolute folder", folder)
	}
	if name == "" || strings.HasPrefix(name, "-") || strings.ContainsFunc(name, unicode.IsControl) {
		return fmt.Errorf("%q is not a server's name", name)
	}
	if err := do(ctx, folder, name); err != nil {
		return errors.New(maskText(err.Error())) // the agent's last line: the browser's or a server's words
	}
	s.notify(folder, "user")
	return nil
}
