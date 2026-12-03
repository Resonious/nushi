// Freeze stubs (stage S1): the lane building this file uses every
// parameter and removes this line.
// ignore_for_file: avoid_unused_constructor_parameters

import 'dart:typed_data';

import 'package:meta/meta.dart';

/// Kinds of characters the display replaces or marks (A.6).
enum SpecialKind {
  /// C0 controls but `\t`, DEL, C1 controls (NEL included), a lone `\r`:
  /// shown as U+00A0.
  control,

  /// U+2028, U+2029: shown as U+00A0.
  separator,

  /// Bidi controls (U+202A to U+202E, U+2066 to U+2069, U+200E, U+200F,
  /// U+061C): shown as U+00A0.
  bidi,

  /// U+200B, U+2060, U+FEFF, U+00AD forming their own cluster: kept, zero
  /// width.
  zeroWidth,
}

/// One line's (or one chunk's) display string and its column map (A.6):
/// the paragraph never sees a tab, a control or a bidi control raw.
///
/// A tab becomes spaces to the next stop, `k = tabSize − (cellsBefore mod
/// tabSize)`; a control, separator or bidi character becomes one U+00A0
/// (counting 1 cell); a zero-width special is kept (0 cells). Cells: a
/// cluster whose base is East Asian Wide or Fullwidth, or that holds
/// U+FE0F, an emoji modifier, a ZWJ sequence or a regional-indicator pair,
/// counts 2; a cluster of only Mn, Me or Cf counts 0; everything else 1.
@immutable
final class LineDisplay {
  /// Builds the display of [text] with tab stops every [tabSize] cells,
  /// counting from [startCells] (a long line's chunk continues its line's
  /// cells). Units read are counted (CoreStats.cellScanUnits).
  factory of(String text, {required int tabSize, int startCells = 0}) =>
      throw UnimplementedError();

  /// What the paragraph shapes.
  String get text => throw UnimplementedError();

  /// True when [text] is the model text itself (no tab, no special): the
  /// map is the identity.
  bool get isIdentity => throw UnimplementedError();

  /// Model column to display column. O(log tabs).
  int toDisplay(int column) => throw UnimplementedError();

  /// Display column to model column; inside a tab's spaces it rounds to the
  /// tab's start, or its end when [roundUp]. O(log tabs).
  int toModel(int displayColumn, {bool roundUp = false}) =>
      throw UnimplementedError();

  /// Model columns of the tabs, ascending (an unmodifiable view).
  Int32List get tabs => throw UnimplementedError();

  /// Specials as (model column, kind, original code unit), ascending.
  List<({int column, SpecialKind kind, int unit})> get specials =>
      throw UnimplementedError();

  /// Narrow cells of the whole display text (A.9's estimate input).
  int get narrowCells => throw UnimplementedError();

  /// Wide clusters of the whole display text (2 cells each).
  int get wideClusters => throw UnimplementedError();

  /// Cells at the end, counted from the line's start: the next chunk's
  /// startCells.
  int get endCells => throw UnimplementedError();
}
