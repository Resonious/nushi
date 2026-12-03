// Freeze stubs (stage S1): the lane building this file uses every
// parameter and removes this line.
// ignore_for_file: avoid_unused_constructor_parameters

import 'package:sumi/src/change/splices.dart';

/// A per-line side table in blocks (A.3.2): blocks of 32 to 128 lines
/// (target 64) holding the values, with a Fenwick tree over the blocks'
/// line counts, the shape of `RowIndex`. A splice rewrites only the blocks
/// it touches: at most 3 × 128 + 2b writes (CoreStats.sideTableWrites),
/// plus 2B on a block split or merge. Internal: `CodeModel` keeps a
/// registry of them (`registerTable`) and shifts each on every dispatch.
final class LineTable<T> {
  /// A table of [lineCount] lines, each [fill].
  new(int lineCount, this.fill) {
    throw UnimplementedError();
  }

  /// The value new lines take when a splice adds them.
  final T fill;

  /// Lines in the table: the document's line count after every splice.
  int get lineCount => throw UnimplementedError();

  /// Line [line]'s value. O(log B).
  T operator [](int line) => throw UnimplementedError();

  /// Sets line [line]'s value. O(log B); one write.
  void operator []=(int line, T value) => throw UnimplementedError();

  /// Shifts the table through [splices]: untouched lines keep their values
  /// at their mapped lines, each splice's new lines take [fill].
  void applySplices(LineSplices splices) => throw UnimplementedError();

  /// Replaces every value with [values] (one a line; its length becomes
  /// [lineCount]), rebuilding the blocks. O(n).
  void replaceAll(Iterable<T> values) => throw UnimplementedError();
}
