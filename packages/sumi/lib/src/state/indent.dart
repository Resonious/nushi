import 'package:meta/meta.dart';

import 'package:sumi/src/text/document.dart';

/// How a file indents: tabs, or spaces of a [width].
@immutable
final class IndentUnit {
  /// Tabs; [width] 0.
  const new tabs() : tabs = true, width = 0;

  /// Spaces, [width] of them a step.
  const new spaces(this.width) : tabs = false;

  /// The file's unit: tabs when more lines start with a tab than with
  /// spaces; else spaces of the step lines most often indent by from one
  /// line to the next (2, 3, 4 or 8, VS Code's detectIndentation, as the
  /// app's `indents()` does today, NU/app/lib/indent_guides.dart:28-37),
  /// else spaces([tabSize]). A tie between tabs and spaces takes spaces.
  /// O(lines), once per base. This is the only detector: the app passes
  /// `IndentUnit.tabs()` only for its file-name rule (Makefile, *.mk, Go:
  /// T1), otherwise null.
  static IndentUnit detect(CodeDocument doc, {required int tabSize}) =>
      throw UnimplementedError();

  /// Whether the unit is a tab.
  final bool tabs;

  /// Spaces a step; 0 for tabs.
  final int width;

  /// One step as text: `\t`, or [width] spaces.
  String get text => tabs ? '\t' : ' ' * width;

  @override
  bool operator ==(Object other) =>
      other is IndentUnit && other.tabs == tabs && other.width == width;

  @override
  int get hashCode => Object.hash(tabs, width);

  @override
  String toString() => tabs ? 'IndentUnit.tabs()' : 'IndentUnit.spaces($width)';
}
