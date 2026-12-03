// Freeze stubs (stage S1): the lane building this file uses every
// parameter and removes this line.
// ignore_for_file: avoid_unused_constructor_parameters

import 'dart:typed_data';

import 'package:sumi/src/fold/profiles.dart';
import 'package:sumi/src/text/document.dart';

/// An indent column for a blank line.
const int indentBlank = 0xFFFF;

/// An indent column for a continuation line (inside a comment, string or
/// fence, after a `\`, or a YAML block scalar).
const int indentCont = 0xFFFE;

/// The built-in fold scanner (A.8.3): two passes over a document's lines in
/// order through a `LineReader` (pass 1 lexing forward, pass 2 indentation
/// backward, the `offer` rule and the nesting pass), resumable per line and
/// budgeted in units (UTF-16 units read plus 32 a line,
/// CoreStats.foldScanUnits). Internal: the worker's fold-scan job runs it.
///
/// Its output, once [done]: one range per header in [headers],
/// [lastHidden] and [kinds] (`FoldKind.index`), headers ascending, nested
/// or disjoint; and every line's indent column in [indentColumns]
/// ([indentBlank], [indentCont]). Running in steps of any budget gives the
/// same arrays as one run (FS5).
final class FoldScan {
  /// A scan of [doc] by [profile] with tab stops every [tabSize] columns.
  new(CodeDocument doc, LanguageProfile profile, {required int tabSize}) {
    throw UnimplementedError();
  }

  /// Whether the output is complete.
  bool get done => throw UnimplementedError();

  /// Does at most [budget] units of work (finishing the line it is on);
  /// returns the units used, 0 when [done].
  int step(int budget) => throw UnimplementedError();

  /// Runs to the end; returns `this`.
  FoldScan run() => throw UnimplementedError();

  /// Range headers, ascending. Valid once [done]; the arrays are handed
  /// over, never reused.
  Int32List get headers => throw UnimplementedError();

  /// Each range's last hidden line.
  Int32List get lastHidden => throw UnimplementedError();

  /// Each range's `FoldKind.index`.
  Uint8List get kinds => throw UnimplementedError();

  /// Every line's indent column.
  Uint16List get indentColumns => throw UnimplementedError();
}
