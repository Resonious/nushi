package freehand

import (
	"cmp"
	"path/filepath"

	"github.com/afrase/nushi/internal/jsonsettings"
	"github.com/afrase/nushi/internal/model"
	"github.com/afrase/nushi/internal/realpath"
	"github.com/afrase/nushi/internal/skillfile"
)

// Trust is Freehand's side of the trust card (ADR 0023): it shows nothing.
// Freehand has no project configuration: a repository cannot change its
// settings, add hooks or add MCP servers, and opening a folder runs
// nothing from it (git runs with core.fsmonitor=false). Project
// instructions (AGENTS.md, CLAUDE.md) and project skills (.agents/skills,
// .freehand/skills) load only once the user has trusted the folder in
// Freehand (`projects` in ~/.freehand/config.json), and `freehand acp`
// never trusts a folder on its own (docs/facts/freehand.md).
type Trust struct{}

func (Trust) Runs(string) ([]model.FolderRun, string, error) { return nil, "", nil }

func (Trust) Key(string) string { return "" }

func (Trust) Trusted(string, []string) (bool, error) { return true, nil }

// Trusts says Freehand trusts folder so loads its AGENTS.md and project
// skills: `projects[key] == "trusted"` in $FREEHAND_HOME/config.json,
// where key is the folder's git root (matching `git rev-parse
// --show-toplevel` on its real path), else the folder's real path itself.
// A file that doesn't read decides nothing.
func Trusts(folder string) bool {
	var cfg struct {
		Projects map[string]string `json:"projects"`
	}
	if err := jsonsettings.Read(filepath.Join(Home(), "config.json"), &cfg); err != nil {
		return false
	}
	resolved := realpath.Of(folder)
	key := cmp.Or(skillfile.Top(resolved), resolved)
	return cfg.Projects[key] == "trusted"
}
