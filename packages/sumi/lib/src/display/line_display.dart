import 'dart:typed_data';

import 'package:characters/characters.dart';
import 'package:meta/meta.dart';

import 'package:sumi/src/stats.dart';
import 'package:sumi/src/unicode/width.dart';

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
  factory of(String text, {required int tabSize, int startCells = 0}) {
    if (tabSize < 1) throw RangeError.range(tabSize, 1, null, 'tabSize');
    RangeError.checkNotNegative(startCells, 'startCells');
    // CoreStats is visibleForTesting for callers; the core counts its
    // work in it (A.14).
    // ignore: invalid_use_of_visible_for_testing_member
    CoreStats.cellScanUnits += text.length;
    final tabs = <int>[];
    final added = <int>[];
    final specials = <({int column, SpecialKind kind, int unit})>[];
    StringBuffer? shown;
    var copied = 0;
    var cells = startCells;
    var narrow = 0;
    var wide = 0;
    final range = CharacterRange(text);
    while (range.moveNext()) {
      final start = range.stringBeforeLength;
      final end = text.length - range.stringAfterLength;
      final unit = text.codeUnitAt(start);
      if (unit == 0x09 && end - start == 1) {
        final k = tabSize - cells % tabSize;
        (shown ??= StringBuffer())
          ..write(text.substring(copied, start))
          ..write(' ' * k);
        copied = end;
        tabs.add(start);
        added.add((added.isEmpty ? 0 : added.last) + k - 1);
        cells += k;
        narrow += k;
      } else if (shownAsBlank(unit)) {
        // Controls are clusters of their own (UAX 29 GB4, GB5) but for CR
        // LF, so each unit of the cluster is one special.
        shown ??= StringBuffer();
        for (var i = start; i < end; i++) {
          final u = text.codeUnitAt(i);
          shown
            ..write(text.substring(copied, i))
            ..writeCharCode(0xA0);
          copied = i + 1;
          specials.add((column: i, kind: _kindOf(u), unit: u));
        }
        cells += end - start;
        narrow += end - start;
      } else if (isZeroWidthUnit(unit) && end - start == 1) {
        specials.add((column: start, kind: SpecialKind.zeroWidth, unit: unit));
      } else {
        final c = clusterCells(text, start, end);
        cells += c;
        if (c == 2) {
          wide++;
        } else {
          narrow += c;
        }
      }
    }
    return LineDisplay._(
      text: shown == null
          ? text
          : (shown..write(text.substring(copied))).toString(),
      tabs: Int32List.fromList(tabs),
      added: Int32List.fromList(added),
      specials: specials.isEmpty ? const [] : List.unmodifiable(specials),
      narrowCells: narrow,
      wideClusters: wide,
      endCells: cells,
    );
  }

  new _({
    required this.text,
    required Int32List tabs,
    required this._added,
    required this.specials,
    required this.narrowCells,
    required this.wideClusters,
    required this.endCells,
  }) : _tabs = tabs,
       tabs = tabs.asUnmodifiableView();

  /// What the paragraph shapes.
  final String text;

  /// Model columns of the tabs, ascending (an unmodifiable view).
  final Int32List tabs;

  /// Specials as (model column, kind, original code unit), ascending.
  final List<({int column, SpecialKind kind, int unit})> specials;

  /// Narrow cells of the whole display text (A.9's estimate input).
  final int narrowCells;

  /// Wide clusters of the whole display text (2 cells each).
  final int wideClusters;

  /// Cells at the end, counted from the line's start: the next chunk's
  /// startCells.
  final int endCells;

  final Int32List _tabs;

  /// Display units added up to and including each tab (its `k − 1`
  /// summed).
  final Int32List _added;

  /// True when [text] is the model text itself (no tab, no special): the
  /// map is the identity.
  bool get isIdentity => _tabs.isEmpty && specials.isEmpty;

  /// Model column to display column. O(log tabs).
  int toDisplay(int column) {
    final before = _tabsBefore(column);
    return before == 0 ? column : column + _added[before - 1];
  }

  /// Display column to model column; inside a tab's spaces it rounds to the
  /// tab's start, or its end when [roundUp]. O(log tabs).
  int toModel(int displayColumn, {bool roundUp = false}) {
    // The last tab starting before displayColumn, by binary search over
    // the tabs' display starts (ascending).
    var lo = 0;
    var hi = _tabs.length;
    while (lo < hi) {
      final mid = (lo + hi) >> 1;
      if (_displayStart(mid) < displayColumn) {
        lo = mid + 1;
      } else {
        hi = mid;
      }
    }
    final tab = lo - 1;
    if (tab < 0) return displayColumn;
    final tabEnd = _tabs[tab] + 1 + _added[tab];
    if (displayColumn < tabEnd) return roundUp ? _tabs[tab] + 1 : _tabs[tab];
    return displayColumn - _added[tab];
  }

  /// Display column where tab [i] starts.
  int _displayStart(int i) => _tabs[i] + (i == 0 ? 0 : _added[i - 1]);

  /// How many tabs sit before model [column].
  int _tabsBefore(int column) {
    var lo = 0;
    var hi = _tabs.length;
    while (lo < hi) {
      final mid = (lo + hi) >> 1;
      if (_tabs[mid] < column) {
        lo = mid + 1;
      } else {
        hi = mid;
      }
    }
    return lo;
  }

  static SpecialKind _kindOf(int unit) {
    if (isSeparatorUnit(unit)) return SpecialKind.separator;
    if (isBidiUnit(unit)) return SpecialKind.bidi;
    return SpecialKind.control;
  }
}
