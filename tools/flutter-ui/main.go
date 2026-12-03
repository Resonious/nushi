// Command flutter-ui points each Dart package's imports of Flutter's
// Material and Cupertino libraries at the package's own lib/flutter_ui.dart,
// which re-exports them under the one ignore of their deprecation.
//
// Flutter 3.50 deprecates package:flutter/material.dart and
// package:flutter/cupertino.dart for the separate material_ui and
// cupertino_ui packages, and make lint-dart fails on any info. Nushi can't
// move yet: re_editor, xterm2, flutter_markdown_plus and diff_view still
// build on Flutter's own copies of the classes, which material_ui's are
// not. Until all four move, every import goes through flutter_ui.dart, and
// when they have, that file's exports turn into the new packages' and this
// command goes (docs/agents/conventions.md's Lint exclusions).
//
// Run from the repository root with the packages' folders (app and
// packages/markdown when given none), it rewrites each such import or
// export in their lib, test, integration_test and bin folders, drops a
// second plain import of flutter_ui.dart that leaves, then sorts the
// changed files' directives (dart fix, directives_ordering) and formats
// them; run again, it changes nothing. With -check it changes nothing and
// prints each direct import left, naming the file to import instead, and
// exits 1 (make lint-dart).
package main

import (
	"bufio"
	"context"
	"errors"
	"flag"
	"fmt"
	"io/fs"
	"os"
	"os/exec"
	"path/filepath"
	"regexp"
	"strings"

	"github.com/afrase/nushi/tools/dartcheck"
)

// direct is an import or export of Flutter's Material or Cupertino
// library: what's before its URI, and what's after.
var direct = regexp.MustCompile(`^(\s*(?:import|export)\s+)['"]package:flutter/(?:material|cupertino)\.dart['"](.*)$`)

// folders are a package's folders that hold its Dart.
var folders = []string{"lib", "test", "integration_test", "bin"}

// shim is each package's re-export file, relative to the package.
const shim = "lib/flutter_ui.dart"

func main() {
	checkOnly := flag.Bool("check", false, "print the direct imports left and exit 1 if there are any; change nothing")
	flag.Parse()
	packages := flag.Args()
	if len(packages) == 0 {
		packages = []string{"app", "packages/markdown"}
	}
	if *checkOnly {
		// dartcheck.Run takes its roots from the command line, the flag left out.
		os.Args = append(os.Args[:1], packages...)
		os.Exit(dartcheck.Run("flutter-ui", "Flutter's Material and Cupertino libraries are deprecated: import the package's own "+
			"flutter_ui.dart, which re-exports them, in their place (go run ./tools/flutter-ui rewrites them; "+
			"docs/agents/conventions.md's Lint exclusions).", check))
	}
	if err := rewriteAll(packages); err != nil {
		fmt.Fprintln(os.Stderr, "flutter-ui:", err)
		os.Exit(2)
	}
}

// check lists the direct imports and exports in the package at root,
// its re-export file left out.
func check(root string) ([]dartcheck.Use, error) {
	name, err := packageName(root)
	if err != nil {
		return nil, err
	}
	instead := "package:" + name + "/flutter_ui.dart"
	var uses []dartcheck.Use
	err = walk(root, func(path string) error {
		lines, err := readLines(path)
		for i, line := range lines {
			if direct.MatchString(line) {
				uses = append(uses, dartcheck.Use{Path: path, Line: i + 1, What: "Flutter's Material or Cupertino library directly; import " + instead + " instead"})
			}
		}
		return err
	})
	return uses, err
}

// rewriteAll rewrites each package's files, then sorts and formats those
// it changed.
func rewriteAll(packages []string) error {
	var changed []string
	for _, root := range packages {
		name, err := packageName(root)
		if err != nil {
			return err
		}
		if _, err := os.Stat(filepath.Join(root, shim)); err != nil {
			return fmt.Errorf("%s: no %s to import: %w", root, shim, err)
		}
		uri := "'package:" + name + "/flutter_ui.dart'"
		err = walk(root, func(path string) error {
			lines, err := readLines(path)
			if err != nil {
				return err
			}
			out, ok := rewrite(lines, uri)
			if !ok {
				return nil
			}
			changed = append(changed, path)
			return os.WriteFile(path, []byte(strings.Join(out, "\n")+"\n"), 0o644)
		})
		if err != nil {
			return err
		}
	}
	if len(changed) == 0 {
		fmt.Fprintln(os.Stderr, "flutter-ui: nothing to rewrite")
		return nil
	}
	// The new URI sorts elsewhere among a file's package imports.
	for _, root := range packages {
		var in []string
		for _, path := range changed {
			if strings.HasPrefix(path, root+string(filepath.Separator)) {
				in = append(in, path)
			}
		}
		if len(in) == 0 {
			continue
		}
		if err := run(root, "dart", "fix", "--apply", "--code=directives_ordering", "."); err != nil {
			return err
		}
	}
	if err := run("", "dart", append([]string{"format", "--output=write"}, changed...)...); err != nil {
		return err
	}
	fmt.Fprintf(os.Stderr, "flutter-ui: %d files rewritten\n", len(changed))
	return nil
}

// rewrite is lines with each direct import or export pointed at uri, and a
// later plain import of uri dropped; ok is whether anything changed.
func rewrite(lines []string, uri string) (out []string, ok bool) {
	plain := "import " + uri + ";"
	seen := false
	for _, line := range lines {
		if m := direct.FindStringSubmatch(line); m != nil {
			line, ok = m[1]+uri+m[2], true
		}
		if strings.TrimSpace(line) == plain {
			if seen {
				ok = true
				continue
			}
			seen = true
		}
		out = append(out, line)
	}
	return out, ok
}

// walk calls f with each Dart file in root's folders but the re-export
// file and generated code.
func walk(root string, f func(path string) error) error {
	skip := filepath.Join(root, shim)
	for _, folder := range folders {
		err := filepath.WalkDir(filepath.Join(root, folder), func(path string, d fs.DirEntry, err error) error {
			switch {
			case errors.Is(err, fs.ErrNotExist) && path == filepath.Join(root, folder):
				return fs.SkipDir
			case err != nil:
				return err
			case d.IsDir() || !strings.HasSuffix(path, ".dart") || dartcheck.Generated(path) || path == skip:
				return nil
			}
			return f(path)
		})
		if err != nil {
			return err
		}
	}
	return nil
}

// packageName is the name in root's pubspec.yaml.
func packageName(root string) (string, error) {
	lines, err := readLines(filepath.Join(root, "pubspec.yaml"))
	if err != nil {
		return "", err
	}
	for _, line := range lines {
		if name, ok := strings.CutPrefix(line, "name:"); ok {
			return strings.TrimSpace(name), nil
		}
	}
	return "", fmt.Errorf("%s/pubspec.yaml names no package", root)
}

func readLines(path string) ([]string, error) {
	f, err := os.Open(path)
	if err != nil {
		return nil, err
	}
	defer f.Close() //nolint:errcheck // read-only
	var lines []string
	s := bufio.NewScanner(f)
	s.Buffer(make([]byte, 0, 64*1024), 4*1024*1024)
	for s.Scan() {
		lines = append(lines, s.Text())
	}
	return lines, s.Err()
}

func run(dir, name string, args ...string) error {
	cmd := exec.CommandContext(context.Background(), name, args...)
	cmd.Dir = dir
	cmd.Stdout, cmd.Stderr = os.Stdout, os.Stderr
	if err := cmd.Run(); err != nil {
		return fmt.Errorf("%s %s: %w", name, strings.Join(args, " "), err)
	}
	return nil
}
