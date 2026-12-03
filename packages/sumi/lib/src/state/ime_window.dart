import 'dart:math' as math;

import 'package:meta/meta.dart';
import 'package:sumi/src/state/selection.dart';
import 'package:sumi/src/text/document.dart';
import 'package:sumi/src/text/pos.dart';
import 'package:sumi/src/unicode/clusters.dart';

/// The text the IME and the semantics node see, at most `maxUnits` units
/// (A.4). Internal: Part B's input client and semantics read it.
@immutable
final class ImeWindow {
  /// A window starting at [start].
  const new({
    required this.start,
    required this.text,
    required this.selectionStart,
    required this.selectionEnd,
    required this.composingStart,
    required this.composingEnd,
  });

  /// Document offset of `text[0]`.
  final int start;

  /// Logical text (breaks as `\n`).
  final String text;

  /// The selection's anchor in the window, clipped (a `TextSelection`'s
  /// base, so a selection made backwards stays backwards).
  final int selectionStart;

  /// The selection's head in the window, clipped (the extent).
  final int selectionEnd;

  /// Composing start in the window; -1 when none.
  final int composingStart;

  /// Composing end in the window; -1 when none.
  final int composingEnd;

  @override
  bool operator ==(Object other) =>
      other is ImeWindow &&
      other.start == start &&
      other.text == text &&
      other.selectionStart == selectionStart &&
      other.selectionEnd == selectionEnd &&
      other.composingStart == composingStart &&
      other.composingEnd == composingEnd;

  @override
  int get hashCode => Object.hash(
    start,
    text,
    selectionStart,
    selectionEnd,
    composingStart,
    composingEnd,
  );
}

/// The window for [selection] in [doc] (decision 8, B.9.1's rule): when
/// the selection is not collapsed and the lines it covers, first line's
/// start to last line's end with their breaks, total at most [maxUnits],
/// those lines; else the caret line when it is at most [maxUnits]; else a
/// [maxUnits] slice around the caret (half before when possible), cut on
/// grapheme boundaries, always holding text before the caret. The
/// selection is clipped to the window; [composing] is clipped into it, -1
/// when none is left. O(log n + maxUnits): it reads only the window.
ImeWindow imeWindow(
  CodeDocument doc,
  CodeSelection selection,
  CodeRange? composing, {
  int maxUnits = 4096,
}) {
  final r = selection.primary;
  if (!r.isEmpty) {
    final from = doc.lineStart(doc.lineAt(r.start));
    final to = doc.lineEnd(doc.lineAt(r.end));
    if (to - from <= maxUnits) {
      return _clipped(doc, from, to, selection, composing);
    }
  }
  final line = doc.lineAt(r.head);
  final start = doc.lineStart(line);
  final length = doc.lineLength(line);
  if (length <= maxUnits) {
    return _clipped(doc, start, start + length, selection, composing);
  }
  final (from, to) = _slice(doc, start, length, r.head - start, maxUnits);
  return _clipped(doc, start + from, start + to, selection, composing);
}

/// Columns [from, to) of a line of [length] units starting at [start],
/// at most [maxUnits] around [caret], half before when the line allows
/// (so a caret past column 0 always has text before it), both ends on
/// cluster boundaries.
(int, int) _slice(
  CodeDocument doc,
  int start,
  int length,
  int caret,
  int maxUnits,
) {
  final rawFrom = math.max(
    0,
    math.min(caret - maxUnits ~/ 2, length - maxUnits),
  );
  final rawTo = rawFrom + maxUnits;
  // Cluster edges are found in the slice with a margin either side; a
  // cluster longer than the margin is cut, which no text a person types
  // holds.
  const margin = 64;
  final readFrom = math.max(0, rawFrom - margin);
  final readTo = math.min(length, rawTo + margin);
  final around = doc.slice(start + readFrom, start + readTo);
  return (
    readFrom + nextClusterBoundary(around, rawFrom - readFrom),
    readFrom + previousClusterBoundary(around, rawTo - readFrom),
  );
}

ImeWindow _clipped(
  CodeDocument doc,
  int start,
  int end,
  CodeSelection selection,
  CodeRange? composing,
) {
  final r = selection.primary;
  final length = end - start;
  int clip(int offset) => (offset - start).clamp(0, length);
  var composingStart = -1;
  var composingEnd = -1;
  if (composing != null && !composing.isEmpty) {
    final a = clip(composing.start);
    final b = clip(composing.end);
    if (a < b) (composingStart, composingEnd) = (a, b);
  }
  return ImeWindow(
    start: start,
    text: doc.slice(start, end),
    selectionStart: clip(r.anchor),
    selectionEnd: clip(r.head),
    composingStart: composingStart,
    composingEnd: composingEnd,
  );
}
