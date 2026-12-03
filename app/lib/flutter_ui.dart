// Flutter's Material and Cupertino libraries, which the app imports from
// here, never directly (tools/flutter-ui rewrites and checks the imports).
//
// Flutter 3.50 deprecates both for the material_ui and cupertino_ui
// packages, whose classes are copies of their own, not the same ones.
// re_editor, xterm2, flutter_markdown_plus and diff_view still build on
// Flutter's, so the app can't move before they do: these exports are the
// only place the deprecation is ignored. When all four have moved, export
// material_ui and cupertino_ui here instead, then import them directly and
// remove this file and tools/flutter-ui (docs/agents/conventions.md's Lint
// exclusions).

// Deprecated in Flutter 3.50; see above. Its RefreshCallback is another
// typedef of the same name as Material's, which the app uses.
// ignore: deprecated_member_use
export 'package:flutter/cupertino.dart' hide RefreshCallback;
// Deprecated in Flutter 3.50; see above.
// ignore: deprecated_member_use
export 'package:flutter/material.dart';
