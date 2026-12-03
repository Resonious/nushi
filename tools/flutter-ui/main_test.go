package main

import (
	"os"
	"path/filepath"
	"slices"
	"testing"
)

const uri = "'package:pad/flutter_ui.dart'"

func TestRewrite(t *testing.T) {
	for _, c := range []struct {
		name     string
		in, want []string
		changed  bool
	}{
		{"material", []string{"import 'package:flutter/material.dart';", "", "void main() {}"},
			[]string{"import " + uri + ";", "", "void main() {}"}, true},
		{"its combinators stay", []string{`import "package:flutter/material.dart" show ThemeMode;`},
			[]string{"import " + uri + " show ThemeMode;"}, true},
		{"an export", []string{"export 'package:flutter/material.dart';"},
			[]string{"export " + uri + ";"}, true},
		{"cupertino beside material is one import", []string{"import 'package:flutter/cupertino.dart';", "import 'package:flutter/material.dart';"},
			[]string{"import " + uri + ";"}, true},
		{"run again, nothing", []string{"import " + uri + ";", "import 'package:flutter/widgets.dart';"},
			[]string{"import " + uri + ";", "import 'package:flutter/widgets.dart';"}, false},
		{"another library of Flutter's stays", []string{"import 'package:flutter/services.dart';", "// package:flutter/material.dart"},
			[]string{"import 'package:flutter/services.dart';", "// package:flutter/material.dart"}, false},
	} {
		got, changed := rewrite(c.in, uri)
		if !slices.Equal(got, c.want) || changed != c.changed {
			t.Errorf("%s: rewrite = %q, %v; want %q, %v", c.name, got, changed, c.want, c.changed)
		}
	}
}

func TestCheck(t *testing.T) {
	root := t.TempDir()
	for path, text := range map[string]string{
		"pubspec.yaml":                   "name: pad\n",
		"lib/flutter_ui.dart":            "// ignore: deprecated_member_use\nexport 'package:flutter/material.dart';\n",
		"lib/view.dart":                  "import 'package:pad/flutter_ui.dart';\n",
		"lib/old.dart":                   "import 'package:flutter/widgets.dart';\nimport 'package:flutter/material.dart';\n",
		"test/old_test.dart":             "import 'package:flutter/cupertino.dart' show CupertinoIcons;\n",
		"integration_test/app.dart":      "export 'package:flutter/material.dart';\n",
		"lib/gen/x.pb.dart":              "import 'package:flutter/material.dart';\n",
		"tool/not_a_dart_folder.dart":    "import 'package:flutter/material.dart';\n",
		"lib/notes.txt":                  "import 'package:flutter/material.dart';\n",
		"test/comment_only_test.dart":    "// not 'package:flutter/material.dart'\n",
		"bin/run.dart":                   "import 'package:pad/flutter_ui.dart' show Colors;\n",
		"lib/phone/also_fine.dart":       "import 'package:flutter/rendering.dart';\n",
		"test/widgets_only_test.dart":    "import 'package:flutter/widgets.dart';\n",
		"lib/phone/material_ish.dart":    "import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';\n",
		"test/sub/deep/nested_test.dart": "  import 'package:flutter/material.dart' as m;\n",
	} {
		full := filepath.Join(root, path)
		if err := os.MkdirAll(filepath.Dir(full), 0o700); err != nil {
			t.Fatal(err)
		}
		if err := os.WriteFile(full, []byte(text), 0o600); err != nil {
			t.Fatal(err)
		}
	}
	uses, err := check(root)
	if err != nil {
		t.Fatal(err)
	}
	var got []string
	for _, u := range uses {
		rel, _ := filepath.Rel(root, u.Path)
		got = append(got, filepath.ToSlash(rel))
		if want := "Flutter's Material or Cupertino library directly; import package:pad/flutter_ui.dart instead"; u.What != want {
			t.Errorf("%s: %q, want %q", rel, u.What, want)
		}
	}
	slices.Sort(got)
	want := []string{"integration_test/app.dart", "lib/old.dart", "test/old_test.dart", "test/sub/deep/nested_test.dart"}
	if !slices.Equal(got, want) {
		t.Errorf("check found %q, want %q", got, want)
	}
}
