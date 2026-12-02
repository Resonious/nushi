// Package omptrust says what a folder brings along for oh-my-pi to run
// there (omp 18.12.6, read in its source; ADR 0031). omp keeps no record
// of trusted folders, and loads a project's code without asking:
// extensions, hooks, custom tools, command modules, LSP servers and debug
// adapters, from
// its own .omp and from .claude, .codex, .gemini and .opencode, and
// settings (which can name more extensions, and the shell) from those and
// .cursor. MCP configs it ignores in ACP mode. The card shows every such
// file whole, in each folder from the repository's root down to the chat's
// (the folder alone outside a repository); instructions (AGENTS.md,
// skills, rules, .md commands) it leaves out, as Claude's card does.
//
// omp 19 runs only .omp's modules (docs/facts/omp.md), but the card keeps
// the other agents' folders: it doesn't know the installed omp's version,
// and showing a file omp 19 skips is safe where leaving out one omp 18
// runs isn't.
package omptrust

import (
	"errors"
	"io/fs"
	"os"
	"path/filepath"
	"slices"
	"strings"

	"github.com/afrase/nushi/internal/folderfiles"
	"github.com/afrase/nushi/internal/git"
	"github.com/afrase/nushi/internal/model"
	"github.com/afrase/nushi/internal/realpath"
)

// Trust reads what a folder has omp run.
type Trust struct{}

// Key is what "Start anyway" for omp is kept under (folderfiles.Key).
func (Trust) Key(folder string) string { return folderfiles.Key("omp", folder, files(folder)) }

// Trusted is false: omp keeps no trust record, and the trust feature
// looks for Start anyway's key itself.
func (Trust) Trusted(string, []string) (bool, error) { return false, nil }

// Runs shows every file omp loads code or settings from for folder.
func (Trust) Runs(folder string) ([]model.FolderRun, string, error) {
	fs := files(folder)
	var out []model.FolderRun
	for _, f := range fs {
		out = append(out, folderfiles.Run(f, "Loaded by omp"))
	}
	return out, folderfiles.Key("omp", folder, fs), nil
}

// servers are language server configs and dap debug adapter configs, each a
// program omp starts (the debug tool's, which bash runs as `debug`,
// asked first as a bash command; docs/facts/omp.md), read in the folder
// and in each agent's config folder there, as omp reads them.
var servers = []string{
	"lsp.json", "lsp.yaml", "lsp.yml", ".lsp.json", ".lsp.yaml", ".lsp.yml",
	"dap.json", "dap.yaml", "dap.yml", ".dap.json", ".dap.yaml", ".dap.yml",
}

func files(folder string) []folderfiles.File {
	resolved := realpath.Of(folder)
	top, _ := git.TrustRoot(resolved)
	dirs := []string{resolved}
	for dir := resolved; top != "" && dir != top && dir != filepath.Dir(dir); {
		dir = filepath.Dir(dir)
		dirs = append([]string{dir}, dirs...)
	}
	home, _ := os.UserHomeDir()
	home = realpath.Of(home)
	var roots []string
	var bad []folderfiles.File // folders that couldn't be read: nothing to vouch for
	add := func(dir string, names ...string) {
		for _, n := range names {
			roots = append(roots, filepath.Join(dir, n))
		}
	}
	for _, dir := range dirs {
		if dir == home { // omp's and the other agents' own config, never a project's
			continue
		}
		add(dir, ".omp", "opencode.json", "opencode.jsonc", "ssh.json", ".ssh.json")
		add(dir, servers...)
		for _, c := range []string{".claude", ".codex", ".gemini", ".opencode", ".cursor"} {
			cdir := filepath.Join(dir, c)
			if fi, err := os.Lstat(cdir); err != nil {
				continue
			} else if fi.Mode()&fs.ModeSymlink != 0 { // omp follows it: can't vouch for it
				roots = append(roots, cdir)
				continue
			}
			add(cdir, "extensions", "hooks", "tools", "plugins", "settings.json", "config.toml", "opencode.json", "opencode.jsonc")
			add(cdir, servers...)
			bad = append(bad, commandModules(filepath.Join(cdir, "commands"), &roots)...)
		}
	}
	return append(folderfiles.Walk(roots, "omp"), bad...)
}

// commandModules adds to roots the command modules in commands
// (<name>/index.{ts,js,mjs,cjs}); a link among them is added as it is, so
// it shows as one. It returns what it couldn't read, to show as such.
// (It reads folders rather than globbing: the folder's own path may hold
// a pattern's characters.)
func commandModules(commands string, roots *[]string) []folderfiles.File {
	if fi, err := os.Lstat(commands); errors.Is(err, fs.ErrNotExist) {
		return nil
	} else if err == nil && fi.Mode()&fs.ModeSymlink != 0 {
		*roots = append(*roots, commands)
		return nil
	}
	entries, err := os.ReadDir(commands)
	if err != nil {
		return []folderfiles.File{{Path: commands, Text: []byte("couldn't read it: " + err.Error())}}
	}
	var bad []folderfiles.File
	for _, e := range entries {
		dir := filepath.Join(commands, e.Name())
		switch {
		case e.Type()&fs.ModeSymlink != 0:
			*roots = append(*roots, dir)
		case e.IsDir():
			files, err := os.ReadDir(dir)
			if err != nil {
				bad = append(bad, folderfiles.File{Path: dir, Text: []byte("couldn't read it: " + err.Error())})
			}
			for _, f := range files {
				name := f.Name()
				if strings.HasPrefix(name, "index.") && slices.Contains([]string{".ts", ".js", ".mjs", ".cjs"}, filepath.Ext(name)) {
					*roots = append(*roots, filepath.Join(dir, name))
				}
			}
		}
	}
	return bad
}
