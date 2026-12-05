import 'dart:math' as math;

import 'package:sumi/src/fold/scan.dart' show indentBlank, indentCont;
import 'package:sumi/src/state/model.dart';

// Indent guide levels from the model's indent columns (B-PAINT-8, A.8.3):
// today's `indents()` rule (`NU/app/lib/editor/indent_guides.dart:28-37`) read
// from the scan's by-product instead of a pass over the text.

/// How far a blank or continuation line looks for the line it takes its
/// level from, each way; past that it has none (as `indents()`).
const _look = 200;

/// How many lines the guide unit is read from, as VS Code's
/// `detectIndentation` reads at most 10,000.
const _sample = 10000;

/// The guide unit last worked out for a model, with what it read.
typedef _Unit = ({Object doc, Object ranges, int tabSize, int unit});

final Expando<_Unit> _units = Expando('guide unit');

/// Cells one guide level is wide in [model]: a tab stop in a file that
/// indents with tabs (the model's `indent`); else the step lines with a
/// real indent column most often take from the line with one before
/// (2, 3, 4 or 8, a tie going to the tab size, as `indents()` picks), over
/// the first 10,000 lines. Continuation lines are left out, so a docstring
/// or a bracket's deeper lines do not widen the unit; with no step, the
/// model's own unit. Worked out once per document and scan.
int guideUnit(CodeModel model) {
  final size = model.tabSize;
  if (model.indent.tabs) return size;
  final doc = model.doc;
  final ranges = model.foldRanges;
  final kept = _units[model];
  if (kept != null &&
      identical(kept.doc, doc) &&
      identical(kept.ranges, ranges) &&
      kept.tabSize == size) {
    return kept.unit;
  }
  final steps = <int, int>{};
  var previous = 0;
  for (var l = 0; l < math.min(doc.lineCount, _sample); l++) {
    final c = model.indentColumn(l);
    if (c == indentBlank || c == indentCont) continue;
    if (c > previous) {
      steps.update(c - previous, (k) => k + 1, ifAbsent: () => 1);
    }
    previous = c;
  }
  var unit = math.max(1, model.indent.width);
  var most = 0;
  for (final u in const [2, 3, 4, 8]) {
    final k = steps[u] ?? 0;
    if (k > most || k == most && k > 0 && u == size) {
      most = k;
      unit = u;
    }
  }
  _units[model] = (doc: doc, ranges: ranges, tabSize: size, unit: unit);
  return unit;
}

/// Guide levels of one frame, each line's worked out once.
final class IndentLevels {
  /// Levels of the model's lines at its indent unit and tab size.
  new(this._model) : unit = guideUnit(_model);

  final CodeModel _model;
  final Map<int, int> _levels = {};

  /// Cells one level is wide ([guideUnit]).
  final int unit;

  /// [line]'s guide count: its indent column over [unit]; a blank line
  /// takes the lesser of the nearest lines with text above and below
  /// (none: 0); a continuation line (inside a comment, string or bracket)
  /// takes its own leading whitespace's, capped at the level of the line
  /// that opened the construct, the nearest line above with a real column.
  int of(int line) => _levels[line] ??= _levelOf(line);

  int _levelOf(int line) {
    final column = _model.indentColumn(line);
    if (column == indentBlank) {
      return math.min(_near(line, -1), _near(line, 1));
    }
    if (column != indentCont) return column ~/ unit;
    final opener = _opener(line);
    if (opener < 0) return 0;
    return math.min(_leading(line) ~/ unit, of(opener));
  }

  /// The level of the nearest non-blank line from [line] in direction
  /// [step]; 0 when none is within the look.
  int _near(int line, int step) {
    final count = _model.doc.lineCount;
    for (var k = 1; k <= _look; k++) {
      final l = line + k * step;
      if (l < 0 || l >= count) return 0;
      if (_model.indentColumn(l) != indentBlank) return of(l);
    }
    return 0;
  }

  /// The nearest line above [line] with a real indent column; -1 when
  /// none is within the look.
  int _opener(int line) {
    for (var l = line - 1; l >= math.max(0, line - _look); l--) {
      final c = _model.indentColumn(l);
      if (c != indentBlank && c != indentCont) return l;
    }
    return -1;
  }

  /// [line]'s leading spaces and tabs in cells (a tab to its next stop).
  int _leading(int line) {
    final doc = _model.doc;
    final text = doc.isLongLine(line)
        ? doc.lineChunks(line).first
        : doc.lineText(line);
    final size = _model.tabSize;
    var cells = 0;
    for (var i = 0; i < text.length; i++) {
      final c = text.codeUnitAt(i);
      if (c == 0x20) {
        cells++;
      } else if (c == 0x09) {
        cells += size - cells % size;
      } else {
        break;
      }
    }
    return cells;
  }
}
