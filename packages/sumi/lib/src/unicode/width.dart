import 'package:characters/characters.dart';

import 'package:sumi/src/stats.dart';
import 'package:sumi/src/unicode/tables.dart';

/// Display cells of [text] by A.6's rule: a cluster whose base is East
/// Asian Wide or Fullwidth, or that holds U+FE0F, an emoji modifier, a ZWJ
/// sequence or a regional-indicator pair, counts 2; a cluster of only Mn,
/// Me or Cf counts 0; everything else, Ambiguous included, counts 1. A tab
/// counts 1 here (tab stops are `LineDisplay`'s).
///
/// A character the display shows as U+00A0 (a control, a separator or a
/// bidi control) counts 1 whatever its own class, as `LineDisplay` counts
/// it. Units read are counted (CoreStats.cellScanUnits).
int cellsOf(String text) {
  // CoreStats is visibleForTesting for callers; the core counts its
  // work in it (A.14).
  // ignore: invalid_use_of_visible_for_testing_member
  CoreStats.cellScanUnits += text.length;
  var cells = 0;
  final range = CharacterRange(text);
  while (range.moveNext()) {
    final start = range.stringBeforeLength;
    final end = text.length - range.stringAfterLength;
    cells += shownAsBlank(text.codeUnitAt(start))
        ? end - start
        : clusterCells(text, start, end);
  }
  return cells;
}

/// Cells of the one cluster `text[start, end)` by [cellsOf]'s rule, before
/// any special is replaced: 0, 1 or 2.
///
/// A ZWJ sequence is a U+200D followed, in the same cluster, by a symbol
/// (general category So), so an emoji sequence counts 2 and an Indic
/// conjunct joined by U+200D does not. A cluster of only marks counts 0
/// even when it holds U+FE0F.
int clusterCells(String text, int start, int end) {
  var onlyMarks = true;
  var wide = false;
  var regional = 0;
  var afterZwj = false;
  for (var i = start; i < end;) {
    final cp = _codePointAt(text, i, end);
    final category = generalCategoryOf(cp);
    if (i == start) wide = isWide(cp);
    if (category != gcMn && category != gcMe && category != gcCf) {
      onlyMarks = false;
    }
    if (cp == 0xFE0F || (cp >= 0x1F3FB && cp <= 0x1F3FF)) {
      wide = true;
    } else if (cp >= 0x1F1E6 && cp <= 0x1F1FF) {
      regional++;
      if (regional == 2) wide = true;
    } else if (afterZwj && category == gcSo) {
      wide = true;
    }
    afterZwj = cp == 0x200D;
    i += cp > 0xFFFF ? 2 : 1;
  }
  if (onlyMarks) return 0;
  return wide ? 2 : 1;
}

/// Whether [unit] is a C0 control but the tab, DEL, a C1 control (NEL
/// included) or a lone CR: shown as U+00A0 (A.6).
bool isControlUnit(int unit) =>
    (unit < 0x20 && unit != 0x09) || (unit >= 0x7F && unit <= 0x9F);

/// Whether [unit] is U+2028 or U+2029: shown as U+00A0 (A.6).
bool isSeparatorUnit(int unit) => unit == 0x2028 || unit == 0x2029;

/// Whether [unit] is a bidi control (U+202A to U+202E, U+2066 to U+2069,
/// U+200E, U+200F, U+061C): shown as U+00A0 (A.6).
bool isBidiUnit(int unit) =>
    (unit >= 0x202A && unit <= 0x202E) ||
    (unit >= 0x2066 && unit <= 0x2069) ||
    unit == 0x200E ||
    unit == 0x200F ||
    unit == 0x061C;

/// Whether [unit] is U+200B, U+2060, U+FEFF or U+00AD: kept, zero width,
/// and marked when it forms its own cluster (A.6).
bool isZeroWidthUnit(int unit) =>
    unit == 0x200B || unit == 0x2060 || unit == 0xFEFF || unit == 0x00AD;

/// Whether the display shows [unit] as one U+00A0 counting 1 cell: a
/// control, a separator or a bidi control.
bool shownAsBlank(int unit) =>
    isControlUnit(unit) || isSeparatorUnit(unit) || isBidiUnit(unit);

/// The code point at [i], a lone surrogate as itself; a pair is read only
/// when its trail is before [end].
int _codePointAt(String text, int i, int end) {
  final lead = text.codeUnitAt(i);
  if (lead >= 0xD800 && lead <= 0xDBFF && i + 1 < end) {
    final trail = text.codeUnitAt(i + 1);
    if (trail >= 0xDC00 && trail <= 0xDFFF) {
      return 0x10000 + ((lead - 0xD800) << 10) + (trail - 0xDC00);
    }
  }
  return lead;
}
