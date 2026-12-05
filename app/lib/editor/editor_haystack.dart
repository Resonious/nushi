import 'dart:math';

import 'package:find/find.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:re_editor/re_editor.dart';

/// The file editor's lines as a [Haystack] (ADR 0152): a line a segment,
/// read through a table of re_editor's own segments of 256 lines, made
/// once for each text. re_editor's `CodeLines[i]` walks its segments from
/// the first, and its `length` adds them all up, so reading the lines by
/// index would cost the square of their number: a 300,000 line file's
/// count took 11.5 s that way (#130). Its segments are copy on write: an
/// edit makes new ones where it changed the text and keeps the others'
/// lists of lines, which is how [changedFrom] finds where two texts part.
class EditorHaystack implements Haystack {
  new(this.lines)
    : _parts = [for (final s in lines.segments) s.codeLines],
      _starts = List.filled(lines.segments.length + 1, 0) {
    tables++;
    for (var k = 0; k < _parts.length; k++) {
      _starts[k + 1] = _starts[k] + _parts[k].length;
    }
  }

  /// The text it reads.
  final CodeLines lines;

  /// How many tables were made, and how many lines were looked up by
  /// halves (not in the segment read last or the next), since a test
  /// last set them to 0.
  @visibleForTesting
  static int tables = 0;
  @visibleForTesting
  static int halvings = 0;

  /// Each segment's lines, and the line each starts at (one more: the
  /// line count).
  final List<List<CodeLine>> _parts;
  final List<int> _starts;

  /// The segment last read: a search reads the lines in turn.
  int _at = 0;

  @override
  int get length => _starts.last;

  @override
  String textOf(int segment) {
    var k = _at;
    if (segment < _starts[k] || segment >= _starts[k + 1]) {
      k = _at = _partOf(segment);
    }
    return _parts[k][segment - _starts[k]].text;
  }

  /// Each line's reading, its break included ([segmentCharge]).
  @override
  int costOf(int segment) => segmentCharge;

  /// The segment line [line] is in: the next one's, else by halves.
  int _partOf(int line) {
    final next = _at + 1;
    if (next < _parts.length &&
        line >= _starts[next] &&
        line < _starts[next + 1]) {
      return next;
    }
    halvings++;
    var (lo, hi) = (0, _parts.length - 1);
    while (lo < hi) {
      final mid = (lo + hi + 1) >> 1;
      if (_starts[mid] <= line) {
        lo = mid;
      } else {
        hi = mid - 1;
      }
    }
    return lo;
  }

  /// The first line from which this text may differ from [was]'s, the
  /// start of the first segment that isn't [was]'s own list of lines as
  /// it was; null when none differs.
  int? changedFrom(EditorHaystack was) {
    final n = min(_parts.length, was._parts.length);
    for (var k = 0; k < n; k++) {
      final same =
          identical(_parts[k], was._parts[k]) &&
          _parts[k].length == was._starts[k + 1] - was._starts[k];
      if (!same) return _starts[k];
    }
    return _parts.length == was._parts.length ? null : _starts[n];
  }
}
