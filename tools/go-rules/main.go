// Command go-rules checks three of the Go conventions
// (docs/agents/conventions.md's Go) in the repository's hand-written Go:
//
//   - no map[string]any but in the declarations open-maps.txt names, each
//     with its reason: a message the code builds or reads is a struct, and
//     an open map stays only where unknown keys must survive (another
//     tool's file, an agent's _meta) or a library's own type is one,
//     behind a named type. It goes by types, not spelling: a map of string
//     keys to any values is found under any name (an alias, a named type,
//     a generic one instantiated). A type the list names may be named
//     anywhere, to pass a value on; building one (a literal, make, a
//     conversion) or touching one (an index, a range, delete, clear) is
//     allowed only in the declarations the list names, its accessors;
//   - no func named Main outside package main: a package run as a
//     subcommand exports one named for what it does;
//   - no os.Exit, os.Args, os.Stdin or log.Fatal outside package main:
//     one place decides how the process ends and what it reads.
//
// Test files, the test helper packages (helpers), testdata, generated
// code and the app are left out. Types are checked for each of systems,
// so a file built for one only is checked too. It prints each use where
// it may not be, and each entry of open-maps.txt that no longer names
// one, and exits 1. make lint-go runs it from the repository's root.
package main

import (
	"bufio"
	"cmp"
	"fmt"
	"go/ast"
	"go/parser"
	"go/token"
	"io/fs"
	"maps"
	"os"
	"path"
	"path/filepath"
	"slices"
	"strings"
)

// allowFile is the list of the open maps kept, relative to the root.
const allowFile = "tools/go-rules/open-maps.txt"

// skipped are folders never walked: the app, generated code, others'
// worktrees and the tools' own module.
var skipped = []string{".git", ".claude", "app", "bin", "node_modules", "internal/gen", "tools/lint"}

// helpers are the test helper packages, which tests alone import (fakes
// and their programs), with the folders below them: they may use maps
// as tests do. A new one is named here; a folder is never left out for
// its name alone.
var helpers = []string{
	"internal/acptest",
	"internal/ante/antetest",
	"internal/daemon/daemontest",
	"internal/keychain/keychaintest",
	"internal/pi/pitest",
}

func main() {
	root := "."
	if len(os.Args) > 1 {
		root = os.Args[1]
	}
	problems, err := check(root)
	if err != nil {
		fmt.Fprintln(os.Stderr, "go-rules:", err)
		os.Exit(2)
	}
	for _, p := range problems {
		fmt.Fprintln(os.Stderr, p)
	}
	if len(problems) > 0 {
		fmt.Fprintln(os.Stderr, "A message is a struct, a one-of a small type per variant; an open map stays only behind a named type "+
			"where unknown keys must survive or a library's type is one, built and read in the declarations "+allowFile+" names with its reason. "+
			"A package run as a subcommand exports a function named for what it does, not Main, and only package main "+
			"exits or reads os.Args and os.Stdin (docs/agents/conventions.md's Go).")
		os.Exit(1)
	}
}

// skip says the folder or file at rel (slash-separated, from the root) is
// left out.
func skip(rel string) bool {
	for p := rel; p != "." && p != "/" && p != ""; p = path.Dir(p) {
		if slices.Contains(skipped, p) || slices.Contains(helpers, p) || path.Base(p) == "testdata" {
			return true
		}
	}
	return false
}

// check is every use under root that breaks a rule, and every entry of
// the allow list that names none.
func check(root string) ([]string, error) {
	root, err := filepath.Abs(root)
	if err == nil {
		root, err = filepath.EvalSymlinks(root) // as go list names its folders
	}
	if err != nil {
		return nil, err
	}
	allowed, err := readAllowed(filepath.Join(root, allowFile))
	if err != nil {
		return nil, err
	}
	found, types, err := syntaxUses(root, allowed)
	if err != nil {
		return nil, err
	}
	for _, goos := range systems {
		typed, err := typedUses(root, goos, types)
		if err != nil {
			return nil, err
		}
		found = append(found, typed...)
	}
	slices.SortFunc(found, func(a, b use) int {
		return cmp.Or(strings.Compare(a.file, b.file), cmp.Compare(a.line, b.line), strings.Compare(a.what, b.what))
	})
	found = slices.CompactFunc(found, func(a, b use) bool {
		return a.file == b.file && a.line == b.line && a.what == b.what && a.decl == b.decl
	})
	used := map[string]bool{}
	var problems []string
	for _, u := range found {
		key, whole := u.file+" "+u.decl, u.file+" *"
		switch {
		case u.main:
			problems = append(problems, fmt.Sprintf("%s:%d: func %s outside package main", u.file, u.line, u.decl))
		case u.exit:
			problems = append(problems, fmt.Sprintf("%s:%d: %s outside package main", u.file, u.line, u.what))
		case allowed[key]:
			used[key] = true
		case allowed[whole]:
			used[whole] = true
		default:
			problems = append(problems, fmt.Sprintf("%s:%d: %s in %s, not in %s", u.file, u.line, u.what, u.decl, allowFile))
		}
	}
	for _, key := range slices.Sorted(maps.Keys(allowed)) {
		if !used[key] {
			problems = append(problems, fmt.Sprintf("%s: %q holds no map[string]any now: take it out", allowFile, key))
		}
	}
	return problems, nil
}

// syntaxUses are the uses spelling shows in every hand-written file under
// root, whatever it is built for: a func named Main outside package main,
// and a map[string]any written out. With them come the open types the
// allow list names, by package path and name, which may be named
// anywhere.
func syntaxUses(root string, allowed map[string]bool) ([]use, map[string]bool, error) {
	module, err := modulePath(root)
	if err != nil {
		return nil, nil, err
	}
	types := map[string]bool{}
	var out []use
	err = filepath.WalkDir(root, func(p string, d fs.DirEntry, err error) error {
		if err != nil {
			return err
		}
		rel, _ := filepath.Rel(root, p)
		rel = filepath.ToSlash(rel)
		if d.IsDir() {
			if rel != "." && skip(rel) {
				return filepath.SkipDir
			}
			return nil
		}
		if !strings.HasSuffix(rel, ".go") || strings.HasSuffix(rel, "_test.go") {
			return nil
		}
		found, typeNames, err := uses(p)
		if err != nil {
			return err
		}
		for _, u := range found {
			u.file = rel
			out = append(out, u)
		}
		for _, name := range typeNames {
			if allowed[rel+" "+name] || allowed[rel+" *"] {
				types[path.Join(module, path.Dir(rel))+"."+name] = true
			}
		}
		return nil
	})
	return out, types, err
}

// modulePath is the module's path, from root's go.mod.
func modulePath(root string) (string, error) {
	b, err := os.ReadFile(filepath.Join(root, "go.mod"))
	if err != nil {
		return "", err
	}
	for line := range strings.Lines(string(b)) {
		if m, ok := strings.CutPrefix(strings.TrimSpace(line), "module "); ok {
			return strings.Trim(strings.TrimSpace(m), `"`), nil
		}
	}
	return "", fmt.Errorf("%s has no module line", filepath.Join(root, "go.mod"))
}

// readAllowed reads the allow list: a line is a file's path and a
// declaration's name in it (or * for all of the file's), then a colon
// and why the open map stays.
// Blank lines and # comments are skipped.
func readAllowed(path string) (map[string]bool, error) {
	f, err := os.Open(path)
	if err != nil {
		return nil, err
	}
	defer f.Close() //nolint:errcheck // read only
	out := map[string]bool{}
	sc := bufio.NewScanner(f)
	for n := 1; sc.Scan(); n++ {
		line := strings.TrimSpace(sc.Text())
		if line == "" || strings.HasPrefix(line, "#") {
			continue
		}
		entry, why, ok := strings.Cut(line, ":")
		fields := strings.Fields(entry)
		if !ok || len(fields) != 2 || strings.TrimSpace(why) == "" {
			return nil, fmt.Errorf("%s:%d: want <file> <declaration or *>: <why the open map stays>", path, n)
		}
		out[fields[0]+" "+fields[1]] = true
	}
	return out, sc.Err()
}

// use is a place in a file that a rule is about: an open map's type,
// literal or touch in a top-level declaration, a func named Main outside
// package main, or one of the process's exits or inputs outside it.
type use struct {
	file string    // slash-separated, from the root
	decl string    // the declaration's name: a type, a func, Type.Method, or a var's or const's first name
	line int       // the line in file
	pos  token.Pos // where, before line is known
	what string    // what is used there, as the report says it
	main bool      // a func named Main
	exit bool      // os.Exit and its kin (processName)
}

// uses are the uses spelling shows in the file, and the names of its
// top-level types; a generated file has none.
func uses(path string) ([]use, []string, error) {
	fset := token.NewFileSet()
	f, err := parser.ParseFile(fset, path, nil, parser.ParseComments|parser.SkipObjectResolution)
	if err != nil {
		return nil, nil, err
	}
	if ast.IsGenerated(f) {
		return nil, nil, nil
	}
	var out []use
	var typeNames []string
	for _, d := range named(f.Decls) {
		if _, ok := d.node.(*ast.TypeSpec); ok {
			typeNames = append(typeNames, d.name)
		}
		if fn, ok := d.node.(*ast.FuncDecl); ok && fn.Name.Name == "Main" && f.Name.Name != "main" {
			out = append(out, use{decl: d.name, line: fset.Position(fn.Pos()).Line, main: true})
		}
		ast.Inspect(d.node, func(n ast.Node) bool {
			if m, ok := n.(*ast.MapType); ok && openMap(m) {
				out = append(out, use{decl: d.name, line: fset.Position(m.Pos()).Line, what: "the type map[string]any"})
				return false
			}
			return true
		})
	}
	return out, typeNames, nil
}

// decl is a top-level declaration and its name as the allow list has it:
// a type's, a func's, Type.Method, or a var's or const's first name. A
// grouped type (…) or var (…) is a declaration for each of its specs.
type decl struct {
	name string
	node ast.Node
}

func named(decls []ast.Decl) []decl {
	var out []decl
	for _, d := range decls {
		switch d := d.(type) {
		case *ast.FuncDecl:
			name := d.Name.Name
			if d.Recv != nil && len(d.Recv.List) > 0 {
				name = recvName(d.Recv.List[0].Type) + "." + name
			}
			out = append(out, decl{name, d})
		case *ast.GenDecl:
			for _, s := range d.Specs {
				switch s := s.(type) {
				case *ast.TypeSpec:
					out = append(out, decl{s.Name.Name, s})
				case *ast.ValueSpec:
					out = append(out, decl{s.Names[0].Name, s})
				}
			}
		}
	}
	return out
}

// openMap says m is map[string]any or map[string]interface{}.
func openMap(m *ast.MapType) bool {
	if k, ok := m.Key.(*ast.Ident); !ok || k.Name != "string" {
		return false
	}
	switch v := m.Value.(type) {
	case *ast.Ident:
		return v.Name == "any"
	case *ast.InterfaceType:
		return v.Methods == nil || len(v.Methods.List) == 0
	}
	return false
}

// recvName is a method's receiver's type name, without a pointer or type
// parameters.
func recvName(e ast.Expr) string {
	switch e := e.(type) {
	case *ast.StarExpr:
		return recvName(e.X)
	case *ast.IndexExpr:
		return recvName(e.X)
	case *ast.IndexListExpr:
		return recvName(e.X)
	case *ast.Ident:
		return e.Name
	}
	return "?"
}
