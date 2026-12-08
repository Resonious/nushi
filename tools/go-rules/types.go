package main

import (
	"bytes"
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"go/ast"
	"go/importer"
	"go/parser"
	"go/token"
	"go/types"
	"io"
	"os"
	"os/exec"
	"path/filepath"
	"runtime"
	"slices"
)

// systems are the GOOS values the type pass checks each package for, so a
// file built for one only (foo_windows.go) is checked too. One not the
// host's is built without cgo, as make lint-linux and lint-windows do.
var systems = []string{"darwin", "linux", "windows"}

// listed is what go list says of a package.
type listed struct {
	ImportPath string
	Name       string
	Dir        string
	Export     string
	GoFiles    []string
	CgoFiles   []string
	ImportMap  map[string]string
	DepOnly    bool
	Standard   bool
	Error      *struct{ Err string }
}

// typedUses are the uses of open maps and of the process's own exits and
// inputs that only types show, in the module's packages under root as
// built for goos: a map[string]any reached through any name (an alias, a
// named type, a generic one instantiated), built (a literal, make, a
// conversion) or touched (indexed, ranged over, deleted from, cleared);
// os.Exit, os.Args, os.Stdin or log.Fatal outside package main. A type
// named in the allow list may be named anywhere (passed on), but not
// built or touched outside the allow list's declarations. kept are the
// types the list names, by their package's path and name.
func typedUses(root, goos string, kept map[string]bool) ([]use, error) {
	pkgs, err := list(root, goos)
	if err != nil {
		return nil, err
	}
	fset := token.NewFileSet()
	exports := map[string]string{}
	for _, p := range pkgs {
		exports[p.ImportPath] = p.Export
	}
	gc := importer.ForCompiler(fset, "gc", func(path string) (io.ReadCloser, error) {
		f, ok := exports[path]
		if !ok || f == "" {
			return nil, fmt.Errorf("no export data for %s", path)
		}
		return os.Open(f)
	})
	var out []use
	for _, p := range pkgs {
		rel, err := filepath.Rel(root, p.Dir)
		if err != nil || p.DepOnly || p.Standard || skip(filepath.ToSlash(rel)) {
			continue
		}
		if p.Error != nil {
			if len(p.GoFiles)+len(p.CgoFiles) == 0 {
				continue // nothing of it is built for goos
			}
			return nil, fmt.Errorf("%s for %s: %s", p.ImportPath, goos, p.Error.Err)
		}
		found, err := checkPackage(root, fset, p, gc, kept)
		if err != nil {
			return nil, fmt.Errorf("%s for %s: %w", p.ImportPath, goos, err)
		}
		out = append(out, found...)
	}
	return out, nil
}

// list is go list's word on the packages under root, and all they import,
// as built for goos, each with its export data.
func list(root, goos string) ([]listed, error) {
	cmd := exec.CommandContext(context.Background(), "go", "list", "-e", "-export", "-deps", "-json", "./...")
	cmd.Dir = root
	cmd.Env = append(os.Environ(), "GOOS="+goos, "GOWORK=off")
	if goos != runtime.GOOS {
		cmd.Env = append(cmd.Env, "CGO_ENABLED=0")
	}
	var stderr bytes.Buffer
	cmd.Stderr = &stderr
	b, err := cmd.Output()
	if err != nil {
		return nil, fmt.Errorf("go list for %s: %w: %s", goos, err, stderr.String())
	}
	var out []listed
	for dec := json.NewDecoder(bytes.NewReader(b)); ; {
		var p listed
		if err := dec.Decode(&p); errors.Is(err, io.EOF) {
			return out, nil
		} else if err != nil {
			return nil, err
		}
		out = append(out, p)
	}
}

// importerFunc is a types.Importer of a function.
type importerFunc func(path string) (*types.Package, error)

func (f importerFunc) Import(path string) (*types.Package, error) { return f(path) }

// checkPackage type-checks p's files and gives its uses.
func checkPackage(root string, fset *token.FileSet, p listed, gc types.Importer, kept map[string]bool) ([]use, error) {
	var files []*ast.File
	for _, name := range slices.Concat(p.GoFiles, p.CgoFiles) {
		f, err := parser.ParseFile(fset, filepath.Join(p.Dir, name), nil, parser.ParseComments|parser.SkipObjectResolution)
		if err != nil {
			return nil, err
		}
		if !ast.IsGenerated(f) {
			files = append(files, f)
		}
	}
	info := &types.Info{Types: map[ast.Expr]types.TypeAndValue{}, Uses: map[*ast.Ident]types.Object{}}
	var typeErr error
	conf := types.Config{
		FakeImportC: true,
		Importer: importerFunc(func(path string) (*types.Package, error) {
			if m, ok := p.ImportMap[path]; ok {
				path = m
			}
			return gc.Import(path)
		}),
		Error: func(err error) { typeErr = cmpErr(typeErr, err) },
	}
	_, _ = conf.Check(p.ImportPath, fset, files, info)
	if typeErr != nil {
		return nil, typeErr
	}
	var out []use
	for _, f := range files {
		rel, _ := filepath.Rel(root, fset.Position(f.Pos()).Filename)
		rel = filepath.ToSlash(rel)
		for _, d := range named(f.Decls) {
			for _, u := range declUses(d.node, info, kept, p.Name == "main") {
				u.file, u.decl, u.line = rel, d.name, fset.Position(u.pos).Line
				out = append(out, u)
			}
		}
	}
	return out, nil
}

// cmpErr keeps the first error.
func cmpErr(first, err error) error {
	if first != nil {
		return first
	}
	return err
}

// declUses are the uses in one top-level declaration.
func declUses(n ast.Node, info *types.Info, kept map[string]bool, isMain bool) []use {
	var out []use
	add := func(pos token.Pos, what string, exit bool) {
		out = append(out, use{pos: pos, what: what, exit: exit})
	}
	ast.Inspect(n, func(n ast.Node) bool {
		switch n := n.(type) {
		case *ast.SelectorExpr:
			if !isMain {
				if name := processName(info.Uses[n.Sel]); name != "" {
					add(n.Pos(), name, true)
				}
			}
		case *ast.CompositeLit:
			// One whose type is written out is that type's use, below.
			if t := info.TypeOf(n); openType(t) && (n.Type == nil || passedOn(n.Type, info, kept)) {
				add(n.Pos(), "a literal of "+typeName(t), false)
			}
		case *ast.IndexExpr:
			if tv, ok := info.Types[n.X]; ok && tv.IsValue() && openType(tv.Type) {
				add(n.Pos(), "an index of "+typeName(tv.Type), false)
			}
		case *ast.RangeStmt:
			if t := info.TypeOf(n.X); openType(t) {
				add(n.Pos(), "a range over "+typeName(t), false)
			}
		case *ast.CallExpr:
			if what := openCall(n, info); what != "" {
				add(n.Pos(), what, false)
			}
		}
		if e, ok := n.(ast.Expr); ok {
			if tv, ok := info.Types[e]; ok && tv.IsType() && openType(tv.Type) && !passedOn(e, info, kept) {
				add(e.Pos(), "the type "+typeName(tv.Type), false)
				return false // its parts are this one
			}
		}
		return true
	})
	return out
}

// openCall says what call n is of an open map: make, delete or clear of
// one, or a conversion to one; "" when none.
func openCall(n *ast.CallExpr, info *types.Info) string {
	if tv, ok := info.Types[n.Fun]; ok && tv.IsType() && openType(tv.Type) {
		return "a conversion to " + typeName(tv.Type)
	}
	id, ok := ast.Unparen(n.Fun).(*ast.Ident)
	if !ok || len(n.Args) == 0 {
		return ""
	}
	if b, ok := info.Uses[id].(*types.Builtin); ok && slices.Contains([]string{"make", "delete", "clear"}, b.Name()) {
		if t := info.TypeOf(n.Args[0]); openType(t) {
			return b.Name() + " of " + typeName(t)
		}
	}
	return ""
}

// passedOn says e is a type's name, not a map type written out: a named
// type or an alias the allow list names, or an alias of one, which may be
// named anywhere to pass a value on.
func passedOn(e ast.Expr, info *types.Info, kept map[string]bool) bool {
	var id *ast.Ident
	switch e := ast.Unparen(e).(type) {
	case *ast.Ident:
		id = e
	case *ast.SelectorExpr:
		id = e.Sel
	default:
		return false
	}
	obj, ok := info.Uses[id].(*types.TypeName)
	if !ok {
		return false
	}
	for {
		if obj.Pkg() != nil && kept[obj.Pkg().Path()+"."+obj.Name()] {
			return true
		}
		a, ok := obj.Type().(*types.Alias)
		if !ok {
			return false
		}
		switch rhs := a.Rhs().(type) {
		case *types.Alias:
			obj = rhs.Obj()
		case *types.Named:
			obj = rhs.Obj()
		default:
			return false
		}
	}
}

// openType says t is a map of string keys to values of any type, by
// whatever name.
func openType(t types.Type) bool {
	if t == nil {
		return false
	}
	m, ok := t.Underlying().(*types.Map)
	if !ok {
		return false
	}
	k, ok := m.Key().Underlying().(*types.Basic)
	if !ok || k.Kind() != types.String {
		return false
	}
	if _, ok := types.Unalias(m.Elem()).(*types.TypeParam); ok {
		return false
	}
	i, ok := m.Elem().Underlying().(*types.Interface)
	return ok && i.Empty()
}

// typeName is t as the report writes it: map[string]any for the bare
// one, else its name with its package's.
func typeName(t types.Type) string {
	if _, ok := t.(*types.Map); ok {
		return "map[string]any"
	}
	return types.TypeString(t, func(p *types.Package) string { return p.Name() })
}

// processName is obj's name when it is one of the process's own exits
// and inputs, which only package main may use: os.Exit, os.Args,
// os.Stdin, log.Fatal and its kin; "" otherwise.
func processName(obj types.Object) string {
	if obj == nil || obj.Pkg() == nil || obj.Parent() != obj.Pkg().Scope() {
		return ""
	}
	name := obj.Pkg().Path() + "." + obj.Name()
	switch name {
	case "os.Exit", "os.Args", "os.Stdin", "log.Fatal", "log.Fatalf", "log.Fatalln":
		return name
	}
	return ""
}
