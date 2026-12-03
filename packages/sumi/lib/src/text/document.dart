// Freeze stubs (stage S1): the lane building this file uses every
// parameter and removes this line.
// ignore_for_file: avoid_unused_constructor_parameters

import 'package:meta/meta.dart';

import 'package:sumi/src/text/line_ending.dart';
import 'package:sumi/src/text/line_reader.dart';
import 'package:sumi/src/text/pos.dart';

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
  factory fromRaw(String raw) => throw UnimplementedError();

  /// A document of [lines] (no terminators), every break [ending]. For
  /// tests and hosts. At least one line; an empty iterable gives [empty].
  factory fromLines(
    Iterable<String> lines, {
    LineEnding ending = LineEnding.lf,
  }) => throw UnimplementedError();

  /// The empty document: one empty line.
  static final CodeDocument empty = CodeDocument.fromLines(const ['']);

  /// UTF-16 units of the logical text (each break counts 1). Cached, O(1).
  int get length => throw UnimplementedError();

  /// Lines, at least 1. Cached, O(1).
  int get lineCount => throw UnimplementedError();

  /// Line [line]'s text without its terminator. O(log n); a long line is
  /// joined (counted in CoreStats.unitsJoined).
  String lineText(int line) => throw UnimplementedError();

  /// Line [line] as stored: one string, or a long line's chunks in order.
  /// O(log n), no join.
  List<String> lineChunks(int line) => throw UnimplementedError();

  /// Line [line]'s length in UTF-16 units. O(log n).
  int lineLength(int line) => throw UnimplementedError();

  /// Whether line [line] is stored as chunks (over 4,096 units).
  bool isLongLine(int line) => throw UnimplementedError();

  /// Offset of line [line]'s first unit. O(log n).
  int lineStart(int line) => throw UnimplementedError();

  /// Offset just past line [line]'s last unit (before its break). O(log n).
  int lineEnd(int line) => throw UnimplementedError();

  /// The line holding [offset]; an offset on a break belongs to the line
  /// before it. O(log n).
  int lineAt(int offset) => throw UnimplementedError();

  /// [offset] as a line and a column. O(log n).
  CodePos posAt(int offset) => throw UnimplementedError();

  /// [pos] as an offset; a column past the line's end is clamped. O(log n).
  int offsetAt(CodePos pos) => throw UnimplementedError();

  /// The logical text from [start] to [end], breaks as `\n`.
  /// O(log n + end - start).
  String slice(int start, int end) => throw UnimplementedError();

  /// Line [line]'s ending. O(log n).
  LineEnding lineEnding(int line) => throw UnimplementedError();

  /// The ending with more lines (a tie takes line 0's); `lf` for a one-line
  /// document. O(1).
  LineEnding get dominantEnding => throw UnimplementedError();

  /// Whether both `lf` and `crlf` occur. O(1).
  bool get hasMixedEndings => throw UnimplementedError();

  /// Longest line in UTF-16 units. O(1).
  int get maxLineLength => throw UnimplementedError();

  /// The logical text, breaks as `\n`. O(n); counted
  /// (CoreStats.unitsJoined).
  String get text => throw UnimplementedError();

  /// A short description, never the text: `CodeDocument(lines: n, length:
  /// m)`. O(1), so asserts, logs, the inspector and test failure messages
  /// never join.
  @override
  String toString() => throw UnimplementedError();

  /// The file's text, each line with its own terminator. Byte for byte the
  /// inverse of [CodeDocument.fromRaw]. O(n); counted.
  String toRawString() => throw UnimplementedError();

  /// The raw text as leaf-sized strings in order, terminators included; no
  /// join.
  Iterable<String> rawChunks() => throw UnimplementedError();

  /// One string a line from [from] to [to] (exclusive; the last line when
  /// null), its terminator included (the last line has none).
  Iterable<String> rawLines([int from = 0, int? to]) =>
      throw UnimplementedError();

  /// Same raw text as [other]: O(1) when identical or when lengths or CRLF
  /// counts differ, else a parallel walk that skips shared subtrees. Never
  /// builds a String.
  bool sameText(CodeDocument other) => throw UnimplementedError();

  /// Same raw text as [raw]: length first, then a chunk compare. Never
  /// joins.
  bool sameString(String raw) => throw UnimplementedError();

  /// A reader for reading many lines near each other cheaply (A.12).
  LineReader lineReader() => throw UnimplementedError();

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
  ) => throw UnimplementedError();

  /// The ending-only edit under `Change.ending` (internal): line [line]
  /// (never the last) takes [ending]; text, offsets and every other line
  /// unchanged.
  @internal
  CodeDocument withEnding(int line, LineEnding ending) =>
      throw UnimplementedError();

  /// Leaves in the tree, for cost tests (FN1, K12). O(1).
  @internal
  int get leafCount => throw UnimplementedError();

  /// Levels of the tree, a lone leaf being 1 (TX4). O(1).
  @internal
  int get depth => throw UnimplementedError();

  /// The leaf objects in order, for TX5's `identical` checks; a test reads
  /// them, nothing else does.
  @visibleForTesting
  List<Object> get debugLeaves => throw UnimplementedError();

  /// Null when every leaf holds 16 to 128 entries (a lone root leaf may hold
  /// fewer) and every branch 8 to 32 children (a root branch at least 2),
  /// else a description of the first node out of bounds (TX4).
  @visibleForTesting
  String? debugShapeError() => throw UnimplementedError();
}
