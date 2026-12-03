import 'package:meta/meta.dart';

/// A position as a line and a UTF-16 column, both from 0; ordered by line,
/// then column.
@immutable
final class CodePos implements Comparable<CodePos> {
  /// The position at [column] of [line].
  const new(this.line, this.column);

  /// The line, from 0.
  final int line;

  /// The UTF-16 column in [line], from 0.
  final int column;

  @override
  int compareTo(CodePos other) =>
      line != other.line ? line - other.line : column - other.column;

  @override
  bool operator ==(Object other) =>
      other is CodePos && other.line == line && other.column == column;

  @override
  int get hashCode => Object.hash(line, column);

  @override
  String toString() => 'CodePos($line, $column)';
}

/// A range of document offsets (logical UTF-16 units, each line break 1),
/// [start] <= [end].
@immutable
final class CodeRange {
  /// The units from [start] to [end].
  const new(this.start, this.end) : assert(start <= end, 'start > end');

  /// The empty range at [offset].
  const new collapsed(int offset) : start = offset, end = offset;

  /// The first offset.
  final int start;

  /// The offset just past the last unit.
  final int end;

  /// Whether the range holds no unit.
  bool get isEmpty => start == end;

  /// Whether [offset] lies in the range, its ends included.
  bool contains(int offset) => start <= offset && offset <= end;

  /// Whether the ranges share a unit or touch.
  bool intersects(CodeRange other) => start <= other.end && other.start <= end;

  @override
  bool operator ==(Object other) =>
      other is CodeRange && other.start == start && other.end == end;

  @override
  int get hashCode => Object.hash(start, end);

  @override
  String toString() => 'CodeRange($start, $end)';
}
