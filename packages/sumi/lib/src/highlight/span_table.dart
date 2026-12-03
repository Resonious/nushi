import 'dart:typed_data';

import 'package:sumi/src/change/line_table.dart';
import 'package:sumi/src/change/splices.dart';
import 'package:sumi/src/highlight/syntax_engine.dart';
import 'package:sumi/src/state/splice_log.dart';
import 'package:sumi/src/text/document.dart';
import 'package:sumi/src/work/messages.dart';

/// One line's spans as the UI holds them: [spans] for a line that is not
/// long, else [chunks] (one entry per chunk), and the span [version].
final class _LineSpans {
  const new(this.version, {this.spans, this.chunks});

  final int version;
  final LineSpans? spans;
  final List<LineSpans?>? chunks;
}

/// The latest spans of every line, kept in a [LineTable] that the model
/// shifts on every dispatch (B.7.2): a line a splice replaced has none
/// until the worker posts its new ones, and lines elsewhere keep theirs.
/// Each change of a line's spans gives it a new span version, never used
/// before by any line, so a layout-cache entry built on older spans is
/// rebuilt (B.2.7). Internal.
final class SpanTable {
  /// A table of [lineCount] lines with no spans.
  new(int lineCount) : table = LineTable<Object?>(lineCount, null);

  /// The table the model shifts; one entry a line, null for no spans.
  final LineTable<Object?> table;

  int _versions = 0;

  /// [line]'s spans for [chunk] (0 for a line that is not long); null when
  /// none have landed.
  LineSpans? spansAt(int line, int chunk) {
    if (line < 0 || line >= table.lineCount) return null;
    final entry = table[line];
    if (entry is! _LineSpans) return null;
    final chunks = entry.chunks;
    if (chunks == null) return chunk == 0 ? entry.spans : null;
    return chunk >= 0 && chunk < chunks.length ? chunks[chunk] : null;
  }

  /// [line]'s span version: 0 for no spans.
  int spanVersion(int line) {
    if (line < 0 || line >= table.lineCount) return 0;
    final entry = table[line];
    return entry is _LineSpans ? entry.version : 0;
  }

  /// Takes [result]'s spans onto [doc]: each entry's line moved through
  /// [hops] (the line splices from the result's version to [doc]'s, empty
  /// when it is current) and dropped when one of them replaced it. Adds
  /// the lines whose spans changed to [changed].
  void apply(
    SpansResult result,
    List<LineSplices> hops,
    CodeDocument doc,
    Set<int> changed,
  ) {
    final lines = result.lines;
    var i = 0;
    while (i < lines.length) {
      // One line's entries are consecutive: one, or one a chunk.
      final from = lines[i];
      var end = i + 1;
      while (end < lines.length && lines[end] == from) {
        end++;
      }
      final line = hops.isEmpty ? from : mapLineThrough(hops, from);
      if (line >= 0 && line < doc.lineCount) {
        _put(line, result, i, end, doc);
        changed.add(line);
      }
      i = end;
    }
  }

  /// Entries [start] to [end] of [result], all of [line].
  void _put(
    int line,
    SpansResult result,
    int start,
    int end,
    CodeDocument doc,
  ) {
    final version = ++_versions;
    if (!doc.isLongLine(line)) {
      table[line] = _LineSpans(version, spans: _spansOf(result, end - 1));
      return;
    }
    final count = doc.lineChunks(line).length;
    final old = table[line];
    final kept = old is _LineSpans ? old.chunks : null;
    final chunks = kept != null && kept.length == count
        ? List<LineSpans?>.of(kept)
        : List<LineSpans?>.filled(count, null);
    for (var k = start; k < end; k++) {
      final chunk = result.chunks[k];
      if (chunk < count) chunks[chunk] = _spansOf(result, k);
    }
    table[line] = _LineSpans(version, chunks: chunks);
  }

  /// Entry [k]'s spans, a view on the result's array; null when empty.
  static LineSpans? _spansOf(SpansResult result, int k) {
    final a = result.offsets[k];
    final b = result.offsets[k + 1];
    if (a == b) return null;
    return Uint32List.sublistView(result.spans, a, b).asUnmodifiableView();
  }
}
