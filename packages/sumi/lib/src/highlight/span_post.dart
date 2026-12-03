import 'dart:typed_data';

import 'package:sumi/src/change/line_table.dart';
import 'package:sumi/src/change/splices.dart';
import 'package:sumi/src/highlight/syntax_engine.dart';
import 'package:sumi/src/text/document.dart';
import 'package:sumi/src/work/messages.dart';

/// The hash of no spans.
const int _emptyHash = 17;

/// A hash of [spans] (null is none), below 2^30 and the same on every
/// compiler.
int hashSpans(LineSpans? spans) {
  var h = _emptyHash;
  if (spans == null) return h;
  for (final v in spans) {
    h = (h * 31 + v) % 0x3FFFFFFB;
  }
  return h;
}

/// The hash of the spans the worker last posted, per line and, for a long
/// line, per chunk (B.7.2), shifted by every splice. A line a splice
/// touched has no hash, so its next spans are posted whatever they are.
/// Kept in a [LineTable], so a splice rewrites only the blocks it touches
/// (A.3.2: the worker runs on the UI thread on the web).
final class SpanHashes {
  /// [lines] lines with no spans, as the UI starts.
  new(int lines) : _lines = LineTable<Object?>(lines, null) {
    _lines.replaceAll(List.filled(lines, _emptyHash));
  }

  /// An `int` for a line, an `Int32List` per chunk for a long one; null
  /// when unknown.
  final LineTable<Object?> _lines;

  /// Shifts the lines through [splices].
  void splice(LineSplices splices) => _lines.applySplices(splices);

  /// Stores [hash] for [chunk] of [line] (of [chunks] chunks, 0 for a line
  /// that is not long); whether it differs from the stored one.
  bool update(int line, int chunk, int chunks, int hash) {
    final entry = _lines[line];
    if (chunks == 0) {
      _lines[line] = hash;
      return entry != hash;
    }
    final perChunk = entry is Int32List && entry.length == chunks
        ? entry
        : (_lines[line] = Int32List(chunks)..fillRange(0, chunks, -1));
    final changed = perChunk[chunk] != hash;
    perChunk[chunk] = hash;
    return changed;
  }
}

/// The (line, chunk) entries one call changed, gathered for one
/// `SpansResult`.
final class SpanPost {
  /// Entries checked against [_hashes].
  new(this._hashes);

  final SpanHashes _hashes;
  final List<int> _lines = [];
  final List<int> _chunks = [];
  final List<int> _offsets = [0];
  final List<int> _spans = [];

  /// Whether no entry changed.
  bool get isEmpty => _lines.isEmpty;

  /// Entries posted.
  int get length => _lines.length;

  /// Keeps [spans] of [chunk] of [line] (of [chunks] chunks, 0 for a line
  /// that is not long) when they differ from those last posted. Calls
  /// come in (line, chunk) order.
  void offer(int line, int chunk, int chunks, LineSpans? spans) {
    if (!_hashes.update(line, chunk, chunks, hashSpans(spans))) return;
    _lines.add(line);
    _chunks.add(chunk);
    if (spans != null) _spans.addAll(spans);
    _offsets.add(_spans.length);
  }

  /// The result, its arrays its own.
  SpansResult build(int version, {required bool whole, required bool idle}) =>
      SpansResult(
        version,
        Int32List.fromList(_lines),
        Int32List.fromList(_chunks),
        Int32List.fromList(_offsets),
        Uint32List.fromList(_spans),
        whole: whole,
        idle: idle,
      );
}

/// The triples of [spans] inside `[start, end)`, cut at its edges and
/// moved to start at 0: one chunk's share of a long line's spans.
LineSpans spansIn(LineSpans spans, int start, int end) {
  final out = <int>[];
  for (var i = 0; i + 2 < spans.length; i += 3) {
    final a = spans[i] < start ? start : spans[i];
    final b = spans[i] + spans[i + 1] > end ? end : spans[i] + spans[i + 1];
    if (a < b) out.addAll([a - start, b - a, spans[i + 2]]);
  }
  return Uint32List.fromList(out);
}

/// One piece of a window: a line, or a long line's chunk.
typedef WindowPiece = ({int line, int chunk, int chunks, String text});

/// A view window's pieces (B.7.2 step 1): lines around the view in
/// document order, a long line as its chunks, at most [cap] units in all.
final class WindowPieces {
  /// An empty window on [_doc].
  new(this._doc, this.cap);

  final CodeDocument _doc;

  /// Most units the pieces hold.
  final int cap;

  final List<WindowPiece> _above = [];
  final List<WindowPiece> _main = [];
  int _top = 0;
  int _bottom = -1;
  bool _full = false;

  /// Units held.
  int units = 0;

  /// The pieces in document order.
  List<WindowPiece> get pieces => [..._above.reversed, ..._main];

  /// Adds lines [first] to [last], piece by piece until the cap.
  void addView(int first, int last) {
    _top = first;
    _bottom = first - 1;
    for (var line = first; line <= last && !_full; line++) {
      final pieces = _piecesOf(line);
      for (final p in pieces) {
        if (units + p.text.length > cap && _main.isNotEmpty) {
          _full = true;
          break;
        }
        _main.add(p);
        units += p.text.length;
      }
      if (!_full) _bottom = line;
    }
  }

  /// Adds the line above, when it is at or below [top] and fits; false
  /// when it does not.
  bool prepend(int top) {
    final line = _top - 1;
    if (_full || line < top) return false;
    final pieces = _piecesOf(line);
    if (!_fits(pieces)) return false;
    _above.addAll(pieces.reversed);
    _top = line;
    return true;
  }

  /// Adds the line below, when it is at or above [bottom] and fits; false
  /// when it does not.
  bool append(int bottom) {
    final line = _bottom + 1;
    if (_full || line > bottom) return false;
    final pieces = _piecesOf(line);
    if (!_fits(pieces)) return false;
    _main.addAll(pieces);
    _bottom = line;
    return true;
  }

  bool _fits(List<WindowPiece> pieces) {
    var n = 0;
    for (final p in pieces) {
      n += p.text.length;
    }
    if (units + n > cap) return false;
    units += n;
    return true;
  }

  List<WindowPiece> _piecesOf(int line) {
    if (!_doc.isLongLine(line)) {
      return [(line: line, chunk: 0, chunks: 0, text: _doc.lineText(line))];
    }
    final chunks = _doc.lineChunks(line);
    return [
      for (var k = 0; k < chunks.length; k++)
        (line: line, chunk: k, chunks: chunks.length, text: chunks[k]),
    ];
  }
}
