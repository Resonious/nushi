// The core counts its work in CoreStats, which is marked for tests so
// that hosts never read it (A.14).
// ignore_for_file: invalid_use_of_visible_for_testing_member

import 'package:meta/meta.dart';
import 'package:sumi/src/stats.dart';
import 'package:sumi/src/text/line_ending.dart';
import 'package:sumi/src/text/line_reader.dart';
import 'package:sumi/src/text/long_line.dart';
import 'package:sumi/src/text/pos.dart';
import 'package:sumi/src/text/same_text.dart';
import 'package:sumi/src/text/tree.dart';
import 'package:sumi/src/text/tree_edit.dart';

/// An immutable document: lines without terminators in a balanced tree,
/// each line's ending kept (A.2). A snapshot is the object itself: O(1),
/// never copied.
///
/// Shape (A.2.2): leaves of 16 to 128 line entries (built at 64), branches
/// of 8 to 32 children (built at 32) with prefix sums of lines and lengths;
/// a line over 4,096 UTF-16 units is stored as chunks of about 2,048 units
/// cut on grapheme boundaries (a chunk splits above 4,096 and merges below
/// 512). An edit copies the path to the leaves it touches and shares every
/// other leaf with the old document.
///
/// Offsets are logical (A-D2): each line break counts one unit whatever its
/// ending, and [text] and [slice] give breaks as `\n`.
@immutable
final class CodeDocument {
  /// Splits [raw] on `\n` and `\r\n` only; a lone `\r` stays a character of
  /// its line (shown as a special, A.6). A trailing terminator gives an
  /// empty last line. Reads each unit once (CoreStats.unitsScanned).
  factory fromRaw(String raw) {
    final entries = <Object>[];
    final endings = <int>[];
    var at = 0;
    for (;;) {
      final nl = raw.indexOf('\n', at);
      if (nl < 0) {
        CoreStats.unitsScanned += raw.length - at;
        entries.add(storeLine(at == 0 ? raw : raw.substring(at)));
        endings.add(lfCode);
        break;
      }
      // indexOf read the line and its `\n`.
      CoreStats.unitsScanned += nl - at + 1;
      final crlf = nl > at && raw.codeUnitAt(nl - 1) == 0x0D;
      entries.add(storeLine(raw.substring(at, crlf ? nl - 1 : nl)));
      endings.add(crlf ? crlfCode : lfCode);
      at = nl + 1;
    }
    return CodeDocument._(buildTree(entries, endings));
  }

  /// A document of [lines] (no terminators), every break [ending]. For
  /// tests and hosts. At least one line; an empty iterable gives [empty].
  factory fromLines(
    Iterable<String> lines, {
    LineEnding ending = LineEnding.lf,
  }) {
    if (ending == LineEnding.none) {
      throw ArgumentError.value(ending, 'ending', 'a break is lf or crlf');
    }
    final entries = <Object>[
      for (final line in lines)
        if (line.contains('\n'))
          throw ArgumentError.value(line, 'lines', 'holds a line break')
        else
          storeLine(line),
    ];
    if (entries.isEmpty) return empty;
    final endings = List.filled(entries.length, ending.index);
    endings[entries.length - 1] = lfCode;
    return CodeDocument._(buildTree(entries, endings));
  }

  const new _(this._root);

  /// The empty document: one empty line.
  static final CodeDocument empty = CodeDocument.fromLines(const ['']);

  final TreeNode _root;

  /// The line tree, for the package's own readers ([LineReader]).
  @internal
  TreeNode get tree => _root;

  /// UTF-16 units of the logical text (each break counts 1). Cached, O(1).
  int get length => _root.length - 1;

  /// Lines, at least 1. Cached, O(1).
  int get lineCount => _root.lineCount;

  /// Line [line]'s text without its terminator. O(log n); a long line is
  /// joined (counted in CoreStats.unitsJoined).
  String lineText(int line) => joinEntry(_entry(line));

  /// Line [line] as stored: one string, or a long line's chunks in order.
  /// O(log n), no join.
  List<String> lineChunks(int line) => entryChunks(_entry(line));

  /// Where chunk [chunk] of line [line] starts in the line (0 for a line
  /// that is not long). O(log n), no join.
  @internal
  int chunkStart(int line, int chunk) => switch (_entry(line)) {
    final LongLine l => l.startOf(chunk),
    _ => 0,
  };

  /// The chunk of line [line] holding [column]: a column on a chunk edge
  /// belongs to the chunk it starts, the line's end to the last chunk (0
  /// for a line that is not long). O(log n), no join.
  @internal
  int chunkAt(int line, int column) => switch (_entry(line)) {
    final LongLine l => l.chunkAt(column),
    _ => 0,
  };

  /// Line [line]'s length in UTF-16 units. O(log n).
  int lineLength(int line) => entryLength(_entry(line));

  /// Whether line [line] is stored as chunks (over 4,096 units).
  bool isLongLine(int line) => _entry(line) is LongLine;

  /// Offset of line [line]'s first unit. O(log n).
  int lineStart(int line) {
    _checkLine(line);
    final at = findLine(_root, line);
    var offset = at.offset;
    for (var i = 0; i < at.index; i++) {
      offset += entryLength(at.leaf.entries[i]) + 1;
    }
    return offset;
  }

  /// Offset just past line [line]'s last unit (before its break). O(log n).
  int lineEnd(int line) => lineStart(line) + lineLength(line);

  /// The line holding [offset]; an offset on a break belongs to the line
  /// before it. O(log n).
  int lineAt(int offset) => _find(offset).line;

  /// [offset] as a line and a column. O(log n).
  CodePos posAt(int offset) {
    final at = _find(offset);
    return CodePos(at.line, offset - at.lineStart);
  }

  /// [pos] as an offset; a column past the line's end is clamped. O(log n).
  int offsetAt(CodePos pos) {
    final start = lineStart(pos.line);
    final column = pos.column.clamp(0, lineLength(pos.line));
    return start + column;
  }

  /// The logical text from [start] to [end], breaks as `\n`.
  /// O(log n + end - start).
  String slice(int start, int end) {
    RangeError.checkValidRange(start, end, length);
    if (start == end) return '';
    final first = _find(start);
    final entry = first.leaf.entries[first.index];
    final from = start - first.lineStart;
    if (entry is String && end - first.lineStart <= entry.length) {
      return entry.substring(from, end - first.lineStart);
    }
    final out = StringBuffer();
    var left = end - start;
    var column = from;
    var line = first.line;
    for (final leaf in leavesFrom(_root, line)) {
      for (
        var i = line == first.line ? first.index : 0;
        i < leaf.entries.length && left > 0;
        i++, line++
      ) {
        left -= writeRange(out, leaf.entries[i], column, column + left);
        column = 0;
        if (left > 0) {
          out.write('\n');
          left--;
        }
      }
      if (left == 0) break;
    }
    return out.toString();
  }

  /// Line [line]'s ending. O(log n).
  LineEnding lineEnding(int line) {
    _checkLine(line);
    if (line == lineCount - 1) return LineEnding.none;
    final at = findLine(_root, line);
    return LineEnding.values[at.leaf.endingAt(at.index)];
  }

  /// The ending with more lines (a tie takes line 0's); `lf` for a one-line
  /// document. O(1).
  LineEnding get dominantEnding {
    final crlf = _root.crlfCount;
    final lf = lineCount - 1 - crlf;
    if (crlf > lf) return LineEnding.crlf;
    if (lf > crlf || lf == 0) return LineEnding.lf;
    return lineEnding(0);
  }

  /// Whether both `lf` and `crlf` occur. O(1).
  bool get hasMixedEndings {
    final crlf = _root.crlfCount;
    return crlf > 0 && lineCount - 1 - crlf > 0;
  }

  /// Longest line in UTF-16 units. O(1).
  int get maxLineLength => _root.maxLength;

  /// The logical text, breaks as `\n`. O(n); counted
  /// (CoreStats.unitsJoined).
  String get text => _join(raw: false);

  /// A short description, never the text: `CodeDocument(lines: n, length:
  /// m)`. O(1), so asserts, logs, the inspector and test failure messages
  /// never join.
  @override
  String toString() => 'CodeDocument(lines: $lineCount, length: $length)';

  /// The file's text, each line with its own terminator. Byte for byte the
  /// inverse of [CodeDocument.fromRaw]. O(n); counted.
  String toRawString() => _join(raw: true);

  /// The raw text as leaf-sized strings in order, terminators included; no
  /// join.
  Iterable<String> rawChunks() sync* {
    final last = lineCount - 1;
    var line = 0;
    for (final leaf in leavesFrom(_root)) {
      CoreStats.leafVisits++;
      final out = StringBuffer();
      for (var i = 0; i < leaf.entries.length; i++, line++) {
        final entry = leaf.entries[i];
        if (entry is LongLine) {
          if (out.isNotEmpty) yield out.toString();
          out.clear();
          yield* entry.chunks;
        } else {
          out.write(entry);
        }
        if (line < last) out.write(_terminator(leaf.endingAt(i)));
      }
      if (out.isNotEmpty) yield out.toString();
    }
  }

  /// One string a line from [from] to [to] (exclusive; the last line when
  /// null), its terminator included (the last line has none).
  Iterable<String> rawLines([int from = 0, int? to]) sync* {
    final end = RangeError.checkValidRange(from, to, lineCount);
    if (from == end) return;
    final last = lineCount - 1;
    var line = from;
    var index = findLine(_root, from).index;
    for (final leaf in leavesFrom(_root, from)) {
      CoreStats.leafVisits++;
      for (; index < leaf.entries.length && line < end; index++, line++) {
        final text = joinEntry(leaf.entries[index]);
        yield line == last ? text : text + _terminator(leaf.endingAt(index));
      }
      if (line == end) return;
      index = 0;
    }
  }

  /// Same raw text as [other]: O(1) when identical or when lengths or CRLF
  /// counts differ, else a parallel walk that skips shared subtrees. Never
  /// builds a String.
  bool sameText(CodeDocument other) => sameTree(_root, other._root);

  /// Same raw text as [raw]: length first, then a chunk compare. Never
  /// joins.
  bool sameString(String raw) =>
      raw.length == length + _root.crlfCount && sameRaw(_root, raw);

  /// A reader for reading many lines near each other cheaply (A.12).
  // The name is the spec's (A.2.3), not a conversion.
  // ignore: use_to_and_as_if_applicable
  LineReader lineReader() => LineReader(this);

  /// The tree edit under `ChangeSet.apply` (internal; lane (b) calls it,
  /// hosts never do): offsets [from]..[to] become [insert] (logical text,
  /// breaks as `\n`), the i-th `\n` of [insert] taking `endings[i]`
  /// (`endings.length` equals the count of `\n`, none of them `none`). A
  /// removed break's line joins the next and keeps the ending of the break
  /// that remains (A.5). Path copy: touches only the leaves holding the
  /// range, and in a long line only the chunks it touches (TX5, TX8).
  @internal
  CodeDocument replace(
    int from,
    int to,
    String insert,
    List<LineEnding> endings,
  ) {
    RangeError.checkValidRange(from, to, length);
    final pieces = insert.split('\n');
    if (endings.length != pieces.length - 1) {
      throw ArgumentError.value(endings, 'endings', 'one a break of insert');
    }
    if (endings.contains(LineEnding.none)) {
      throw ArgumentError.value(endings, 'endings', 'none is never inserted');
    }
    final a = _find(from);
    final b = _find(to);
    final (left, head) = headOf(a.leaf.entries[a.index], from - a.lineStart);
    final (tail, right) = tailOf(b.leaf.entries[b.index], to - b.lineStart);
    final last = pieces.length - 1;
    final entries = last == 0
        ? [settleLine(left, head + insert + tail, right)]
        : [
            settleLine(left, head + pieces.first, const []),
            for (var i = 1; i < last; i++)
              settleLine(const [], pieces[i], const []),
            settleLine(const [], pieces[last] + tail, right),
          ];
    final codes = [for (final e in endings) e.index, b.leaf.endingAt(b.index)];
    return CodeDocument._(replaceLines(_root, a.line, b.line, entries, codes));
  }

  /// The ending-only edit under `Change.ending` (internal): line [line]
  /// (never the last) takes [ending]; text, offsets and every other line
  /// unchanged.
  @internal
  CodeDocument withEnding(int line, LineEnding ending) {
    if (line < 0 || line >= lineCount - 1) {
      throw RangeError.range(line, 0, lineCount - 2, 'line');
    }
    if (ending == LineEnding.none) {
      throw ArgumentError.value(ending, 'ending', 'none is never inserted');
    }
    final at = findLine(_root, line);
    if (at.leaf.endingAt(at.index) == ending.index) return this;
    final entry = at.leaf.entries[at.index];
    return CodeDocument._(
      replaceLines(_root, line, line, [entry], [ending.index]),
    );
  }

  /// Leaves in the tree, for cost tests (FN1, K12). O(1).
  @internal
  int get leafCount => _root.leafCount;

  /// Levels of the tree, a lone leaf being 1 (TX4). O(1).
  @internal
  int get depth => _root.height;

  /// The leaf objects in order, for TX5's `identical` checks; a test reads
  /// them, nothing else does.
  @visibleForTesting
  List<Object> get debugLeaves => leavesFrom(_root).toList();

  /// Null when every leaf holds 16 to 128 entries (a lone root leaf may hold
  /// fewer) and every branch 8 to 32 children (a root branch at least 2),
  /// else a description of the first node out of bounds (TX4).
  @visibleForTesting
  String? debugShapeError() => shapeError(_root);

  /// Line [line]'s stored entry.
  Object _entry(int line) {
    _checkLine(line);
    final at = findLine(_root, line);
    return at.leaf.entries[at.index];
  }

  ({TreeLeaf leaf, int index, int line, int lineStart}) _find(int offset) {
    RangeError.checkValueInInterval(offset, 0, length, 'offset');
    return findOffset(_root, offset);
  }

  void _checkLine(int line) =>
      RangeError.checkValueInInterval(line, 0, lineCount - 1, 'line');

  /// Every line in order, breaks as `\n` or (when [raw]) as the file has
  /// them; the units joined are counted.
  String _join({required bool raw}) {
    final out = StringBuffer();
    final last = lineCount - 1;
    var line = 0;
    for (final leaf in leavesFrom(_root)) {
      CoreStats.leafVisits++;
      for (var i = 0; i < leaf.entries.length; i++, line++) {
        entryChunks(leaf.entries[i]).forEach(out.write);
        if (line < last) {
          out.write(raw ? _terminator(leaf.endingAt(i)) : '\n');
        }
      }
    }
    CoreStats.unitsJoined += out.length;
    return out.toString();
  }

  static String _terminator(int code) => code == crlfCode ? '\r\n' : '\n';
}
