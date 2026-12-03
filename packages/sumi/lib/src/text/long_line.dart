// The core counts its work in CoreStats, which is marked for tests so
// that hosts never read it (A.14).
// ignore_for_file: invalid_use_of_visible_for_testing_member

import 'dart:math';
import 'dart:typed_data';

import 'package:meta/meta.dart';
import 'package:sumi/src/stats.dart';
import 'package:sumi/src/unicode/clusters.dart';

/// A line longer than this many UTF-16 units is stored as chunks (A.2.2).
const int longLineUnits = 4096;

/// The length a chunk is cut at when a long line is built or re-cut.
const int chunkTarget = 2048;

/// A chunk shorter than this merges with a neighbour.
const int chunkMinUnits = 512;

/// A line over [longLineUnits] units, stored as chunks of about
/// [chunkTarget] units each cut on a grapheme cluster boundary of the line
/// (A.2.2). The chunks are the layout's chunks too (B.2.6).
@immutable
final class LongLine {
  /// A line of [chunks], which it owns; each starts and ends on a cluster
  /// boundary of the whole line.
  factory(List<String> chunks) {
    final ends = Int32List(chunks.length);
    var at = 0;
    for (var i = 0; i < chunks.length; i++) {
      at += chunks[i].length;
      ends[i] = at;
    }
    return LongLine._(List.unmodifiable(chunks), ends);
  }

  const new _(this.chunks, this._ends);

  /// The chunks in order, unmodifiable.
  final List<String> chunks;

  /// Where each chunk ends in the line.
  final Int32List _ends;

  /// The line's length in UTF-16 units.
  int get length => _ends.last;

  /// Where chunk [index] starts in the line.
  int startOf(int index) => index == 0 ? 0 : _ends[index - 1];

  /// The chunk holding [column] (`0 <= column < length`).
  int chunkAt(int column) {
    var lo = 0;
    var hi = _ends.length - 1;
    while (lo < hi) {
      final mid = (lo + hi) >> 1;
      if (_ends[mid] > column) {
        hi = mid;
      } else {
        lo = mid + 1;
      }
    }
    return lo;
  }
}

/// [entry]'s length: a line entry is a [String] or a [LongLine].
int entryLength(Object entry) => switch (entry) {
  final String s => s.length,
  final LongLine l => l.length,
  _ => throw ArgumentError.value(entry, 'entry'),
};

/// [entry]'s chunks: one string, or a long line's chunks.
List<String> entryChunks(Object entry) => switch (entry) {
  final String s => [s],
  final LongLine l => l.chunks,
  _ => throw ArgumentError.value(entry, 'entry'),
};

/// [entry]'s text; a long line's chunks are joined (counted in
/// CoreStats.unitsJoined).
String joinEntry(Object entry) {
  if (entry is String) return entry;
  final line = entry as LongLine;
  CoreStats.unitsJoined += line.length;
  return line.chunks.join();
}

/// Writes [entry]'s units from [from] up to [to] (or its end) to [out];
/// returns how many it wrote. Joins nothing.
int writeRange(StringBuffer out, Object entry, int from, int to) {
  final end = min(to, entryLength(entry));
  if (entry is String) {
    out.write(
      from == 0 && end == entry.length ? entry : entry.substring(from, end),
    );
    return end - from;
  }
  final line = entry as LongLine;
  if (from == end) return 0;
  for (var k = line.chunkAt(from); k < line.chunks.length; k++) {
    final start = line.startOf(k);
    if (start >= end) break;
    final chunk = line.chunks[k];
    final a = max(from - start, 0);
    final b = min(end - start, chunk.length);
    out.write(a == 0 && b == chunk.length ? chunk : chunk.substring(a, b));
  }
  return end - from;
}

/// [text] as a line entry, cut into chunks when it is long. Building a
/// document copies nothing an edit would count.
Object storeLine(String text) =>
    text.length <= longLineUnits ? text : LongLine(_cutAll(text));

/// The part of [entry] before [column]: the whole chunks before it, and
/// the text of the chunk holding it up to [column].
(List<String>, String) headOf(Object entry, int column) {
  if (entry is String) return (const [], entry.substring(0, column));
  final line = entry as LongLine;
  if (column == line.length) return (line.chunks, '');
  final k = line.chunkAt(column);
  final cut = column - line.startOf(k);
  return (line.chunks.sublist(0, k), line.chunks[k].substring(0, cut));
}

/// The part of [entry] from [column]: the text of the chunk holding it
/// from [column], and the whole chunks after it.
(String, List<String>) tailOf(Object entry, int column) {
  if (entry is String) return (entry.substring(column), const []);
  final line = entry as LongLine;
  if (column == line.length) return ('', const []);
  final k = line.chunkAt(column);
  final cut = column - line.startOf(k);
  final rest = line.chunks.sublist(k + 1);
  return (cut == 0 ? line.chunks[k] : line.chunks[k].substring(cut), rest);
}

/// The line entry an edit leaves: the unchanged chunks [left], the new
/// text [middle] and the unchanged chunks [right], in order. Only
/// [middle] and the chunks next to it whose edges no longer fall on a
/// cluster boundary (or that are under [chunkMinUnits]) are cut again;
/// the other chunks are kept as they are (TX6, TX8). Counts the units of
/// every new string it stores (CoreStats.unitsCopied).
Object settleLine(List<String> left, String middle, List<String> right) {
  var total = middle.length;
  for (final c in left) {
    total += c.length;
  }
  for (final c in right) {
    total += c.length;
  }
  if (total <= longLineUnits) {
    final text = left.isEmpty && right.isEmpty
        ? middle
        : [...left, middle, ...right].join();
    CoreStats.unitsCopied += text.length;
    return text;
  }
  final before = [...left];
  final after = [...right];
  var mid = middle;
  while (before.isNotEmpty &&
      (mid.length < chunkMinUnits || !_edgeHolds(before.last, mid))) {
    mid = before.removeLast() + mid;
  }
  final cut = mid.isEmpty ? <String>[] : _cutAll(mid);
  var next = 0;
  while (next < after.length && cut.isNotEmpty) {
    final tail = cut.last;
    if (tail.length >= chunkMinUnits && _edgeHolds(tail, after[next])) break;
    cut
      ..removeLast()
      ..addAll(_cutAll(tail + after[next]));
    next++;
  }
  for (final c in cut) {
    CoreStats.unitsCopied += c.length;
  }
  return LongLine([...before, ...cut, ...after.skip(next)]);
}

/// Whether the edge between [head] (which starts on a cluster boundary)
/// and [next] is a cluster boundary. Only the code point after the edge
/// is read past it: a boundary never depends on later text.
bool _edgeHolds(String head, String next) {
  if (head.isEmpty || next.isEmpty) return true;
  final ahead = next.length < 2 ? next : next.substring(0, 2);
  return isClusterBoundary(head + ahead, head.length);
}

/// The units a chunk may be cut after: a space or one of `; , ) { }`.
bool _cutsAfter(int unit) =>
    unit == 0x20 ||
    unit == 0x3B ||
    unit == 0x2C ||
    unit == 0x29 ||
    unit == 0x7B ||
    unit == 0x7D;

/// [text] (which starts on a cluster boundary) as chunks: cut at about
/// [chunkTarget] units, after the last space or `; , ) { }` in the
/// window's second half, else at the last cluster boundary, while more
/// than [longLineUnits] units are left.
List<String> _cutAll(String text) {
  final out = <String>[];
  var at = 0;
  while (text.length - at > longLineUnits) {
    final cut = _cutPoint(text, at);
    out.add(text.substring(at, cut));
    at = cut;
  }
  out.add(at == 0 ? text : text.substring(at));
  return out;
}

/// Where the chunk starting at [at] ends.
int _cutPoint(String text, int at) {
  final end = at + chunkTarget;
  for (var i = end; i > at + chunkTarget ~/ 2; i--) {
    CoreStats.unitsScanned++;
    if (_cutsAfter(text.codeUnitAt(i - 1)) && isClusterBoundary(text, i)) {
      return i;
    }
  }
  final cut = previousClusterBoundary(text, end);
  // A cluster longer than a chunk is kept whole.
  return cut > at ? cut : nextClusterBoundary(text, end);
}
