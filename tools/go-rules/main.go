// Command go-rules checks two of the Go conventions
// (docs/agents/conventions.md's Go) in the repository's hand-written Go:
//
//   - no map[string]any (or map[string]interface{}) but in the
//     declarations open-maps.txt names, each with its reason: a message
//     the code builds or reads is a struct, and an open map stays only
//     where unknown keys must survive (another tool's file, an agent's
//     _meta) or a library's own type is one, behind a named type;
//   - no func named Main outside package main: a package run as a
//     subcommand exports one named for what it does.
//
// Test files, test helper packages (a folder named *test: acptest,
// pitest…), testdata, generated code and the app are left out. It prints
// each use where it may not be, and each entry of open-maps.txt that no
// longer names one, and exits 1. make lint-go runs it from the
// repository's root.
package main

import (
	"bufio"
	"fmt"
	"go/ast"
	"go/parser"
	"go/token"
	"io/fs"
	"maps"
	"os"
	"path/filepath"
	"slices"
	"strings"
)

// allowFile is the list of the open maps kept, relative to the root.
const allowFile = "tools/go-rules/open-maps.txt"

// skipped are folders never walked: the app, generated code, others'
// worktrees and the tools' own module.
var skipped = []string{".git", ".claude", "app", "bin", "node_modules", "internal/gen", "tools/lint"}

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
			"where unknown keys must survive or a library's type is one, named in "+allowFile+" with its reason. "+
			"A package run as a subcommand exports a function named for what it does, not Main (docs/agents/conventions.md's Go).")
		os.Exit(1)
	}
}

// check is every use under root that breaks a rule, and every entry of
// the allow list that names none.
func check(root string) ([]string, error) {
	allowed, err := readAllowed(filepath.Join(root, allowFile))
	if err != nil {
		return nil, err
	}
	used := map[string]bool{}
	var problems []string
	err = filepath.WalkDir(root, func(path string, d fs.DirEntry, err error) error {
		if err != nil {
			return err
		}
		rel, _ := filepath.Rel(root, path)
		rel = filepath.ToSlash(rel)
		if d.IsDir() {
			if slices.Contains(skipped, rel) || d.Name() == "testdata" || rel != "." && strings.HasSuffix(d.Name(), "test") {
				return filepath.SkipDir
			}
			return nil
		}
		if !strings.HasSuffix(rel, ".go") || strings.HasSuffix(rel, "_test.go") {
			return nil
		}
		found, err := uses(path)
		if err != nil {
			return err
		}
		for _, u := range found {
			key := rel + " " + u.decl
			switch {
			case u.main:
				problems = append(problems, fmt.Sprintf("%s:%d: func %s outside package main", rel, u.line, u.decl))
			case allowed[key]:
				used[key] = true
			default:
				problems = append(problems, fmt.Sprintf("%s:%d: map[string]any in %s, not in %s", rel, u.line, u.decl, allowFile))
			}
		}
		return nil
	})
	if err != nil {
		return nil, err
	}
	for _, key := range slices.Sorted(maps.Keys(allowed)) {
		if !used[key] {
			problems = append(problems, fmt.Sprintf("%s: %q holds no map[string]any now: take it out", allowFile, key))
		}
	}
	return problems, nil
}

// readAllowed reads the allow list: a line is a file's path and a
// declaration's name in it, then a colon and why the open map stays.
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
			return nil, fmt.Errorf("%s:%d: want <file> <declaration>: <why the open map stays>", path, n)
		}
		out[fields[0]+" "+fields[1]] = true
	}
	return out, sc.Err()
}

// use is a place in a file that a rule is about: a map[string]any in a
// top-level declaration, or a func named Main outside package main.
type use struct {
	decl string // the declaration's name: a type, a func, Type.Method, or a var's or const's first name
	line int
	main bool
}

// uses are the file's uses; a generated file has none.
func uses(path string) ([]use, error) {
	fset := token.NewFileSet()
	f, err := parser.ParseFile(fset, path, nil, parser.ParseComments|parser.SkipObjectResolution)
	if err != nil {
		return nil, err
	}
	if ast.IsGenerated(f) {
		return nil, nil
	}
	var out []use
	for _, d := range named(f.Decls) {
		if fn, ok := d.node.(*ast.FuncDecl); ok && fn.Name.Name == "Main" && f.Name.Name != "main" {
			out = append(out, use{decl: d.name, line: fset.Position(fn.Pos()).Line, main: true})
		}
		ast.Inspect(d.node, func(n ast.Node) bool {
			if m, ok := n.(*ast.MapType); ok && openMap(m) {
				out = append(out, use{decl: d.name, line: fset.Position(m.Pos()).Line})
			}
			return true
		})
	}
	return out, nil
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
