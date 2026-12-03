import 'dart:math' as math;

import 'package:sumi/src/state/commands.dart';
import 'package:sumi/src/state/model.dart';
import 'package:sumi/src/state/selection.dart';
import 'package:sumi/src/state/state.dart';
import 'package:sumi/src/text/document.dart';
import 'package:sumi/src/text/pos.dart';

/// What a drag extends by (B.9.5): graphemes after a click, words after a
/// double click, lines after a triple click or in the gutter.
enum DragUnit {
  /// Graphemes.
  grapheme,

  /// Words, by the core's word rule (A.10).
  word,

  /// Logical lines with their breaks.
  line,
}

/// What the press that started a drag selected: the range a drag grows
/// from, in its unit.
final class DragOrigin {
  const new _(this.range, this.unit, {this.gutter = false});

  /// A click's caret at [offset].
  factory caret(int offset) =>
      DragOrigin._(CodeRange(offset, offset), DragUnit.grapheme);

  /// A double click's word at [offset].
  factory word(CodeState state, int offset) =>
      DragOrigin._(_wordAt(state, offset), DragUnit.word);

  /// A triple click's [line] with its break, or a press on its number
  /// ([gutter]).
  factory lines(CodeDocument doc, int line, {bool gutter = false}) =>
      DragOrigin._(_lineRange(doc, line), DragUnit.line, gutter: gutter);

  /// A drag after a shift-click grows from the selection's anchor.
  factory fromSelection(CodeModel model, DragUnit unit) {
    final anchor = model.selection.primary.anchor;
    final doc = model.doc;
    return unit == DragUnit.line
        ? DragOrigin.lines(doc, doc.lineAt(anchor), gutter: true)
        : DragOrigin.caret(anchor);
  }

  /// The range the press selected.
  final CodeRange range;

  /// [range] as the selection the press makes.
  SelectionRange get selection => SelectionRange(range.start, range.end);

  /// The unit the drag extends by.
  final DragUnit unit;

  /// Whether the drag started on a line number.
  final bool gutter;

  /// The selection from the origin to [offset], or to [line] in line
  /// units: it always holds the origin and grows by whole units.
  SelectionRange extendTo(CodeState state, {int? offset, int? line}) {
    final doc = state.doc;
    final CodeRange to;
    switch (unit) {
      case DragUnit.grapheme:
        return SelectionRange(range.start, offset ?? doc.lineStart(line!));
      case DragUnit.word:
        to = _wordAt(state, offset ?? doc.lineStart(line!));
      case DragUnit.line:
        to = _lineRange(doc, line ?? doc.lineAt(offset!));
    }
    return to.start >= range.start
        ? SelectionRange(range.start, math.max(range.end, to.end))
        : SelectionRange(range.end, math.min(range.start, to.start));
  }

  /// A shift-press on the origin line's number: [current]'s anchor stays
  /// and the head takes in that line whole.
  SelectionRange extendFrom(SelectionRange current, CodeDocument doc) {
    final anchorLine = doc.lineAt(current.anchor);
    final line = doc.lineAt(range.start);
    return line >= anchorLine
        ? SelectionRange(current.anchor, range.end)
        : SelectionRange(current.anchor, range.start);
  }

  static CodeRange _wordAt(CodeState state, int offset) =>
      selectWordAt(state, offset)?.selection.primary.range ??
      state.selection.primary.range;

  static CodeRange _lineRange(CodeDocument doc, int line) => CodeRange(
    doc.lineStart(line),
    line + 1 < doc.lineCount ? doc.lineStart(line + 1) : doc.lineEnd(line),
  );
}
