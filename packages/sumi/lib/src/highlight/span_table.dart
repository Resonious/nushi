// The span table counts the chunks its remap looks at in CoreStats,
// marked for tests so hosts never read it (A.14).
// ignore_for_file: invalid_use_of_visible_for_testing_member

import 'dart:typed_data';

import 'package:sumi/src/change/change_set.dart';
import 'package:sumi/src/change/line_table.dart';
import 'package:sumi/src/change/splices.dart';
import 'package:sumi/src/highlight/syntax_engine.dart';
import 'package:sumi/src/state/model_types.dart';
import 'package:sumi/src/state/splice_log.dart';
import 'package:sumi/src/stats.dart';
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
/// shifts on every dispatch (B.7.2): lines elsewhere keep theirs; a line
/// edited in place keeps its old spans mapped through the edit ([remap]:
/// spans after it shift, spans over it are cut; in a long line only the
/// touched chunk's) until the worker posts its new ones, so text never
/// flashes plain; lines a splice added or joined have none until then.
/// Each change of a line's spans gives it a new span version, never used
/// before by any line, so a layout-cache entry built on older spans is
/// rebuilt (B.2.7). Internal.
final class SpanTable {
  /// A table of [lineCount] lines with no spans.
  new(int lineCount)
    : table = LineTable<Object?>(lineCount, null, carry: _carried);

  /// A line replaced by one keeps its entry until [remap] maps it.
  static Object? _carried(Object? old) => old;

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

  /// Maps the spans of each line [update] edited in place (one line
  /// replaced by one) through its changes, and drops a long line's chunks
  /// when the chunking changed. O(spans of the touched lines or chunks).
  void remap(CodeUpdate update) {
    if (!update.docChanged) return;
    final before = update.before.doc;
    final after = update.after.doc;
    final changes = update.changes;
    var delta = 0;
    for (final s in update.splices.list) {
      final line = s.fromLine + delta;
      delta += s.newCount - s.oldCount;
      if (s.oldCount != 1 || s.newCount != 1) continue;
      final entry = table[line];
      if (entry is! _LineSpans) continue;
      table[line] = _remapped(entry, s.fromLine, line, before, after, changes);
    }
  }

  _LineSpans? _remapped(
    _LineSpans entry,
    int oldLine,
    int line,
    CodeDocument before,
    CodeDocument after,
    ChangeSet changes,
  ) {
    final oldStart = before.lineStart(oldLine);
    final newStart = after.lineStart(line);
    final chunks = entry.chunks;
    final long = after.isLongLine(line);
    if (chunks == null) {
      if (long) return null;
      return _LineSpans(
        ++_versions,
        spans: _map(entry.spans, changes, oldStart, newStart),
      );
    }
    final count = after.lineChunks(line).length;
    if (!long || before.lineChunks(oldLine).length != count) return null;
    // Only the chunks a change meets, each found by its column (a change
    // at a chunk's edge meets the chunk before it too); the entry's list
    // is taken over, as the entry it belonged to is replaced.
    final oldLength = before.lineLength(oldLine);
    var done = -1;
    for (final c in changes.textChanges) {
      final a = c.from - oldStart;
      final b = c.to - oldStart;
      if (b < 0 || a > oldLength) continue;
      var k = before.chunkAt(oldLine, a < 0 ? 0 : a);
      if (k > 0 && before.chunkStart(oldLine, k) == a) k--;
      final last = before.chunkAt(oldLine, b > oldLength ? oldLength : b);
      for (k = k > done ? k : done + 1; k <= last && k < count; k++) {
        CoreStats.spanChunksVisited++;
        chunks[k] = _map(
          chunks[k],
          changes,
          oldStart + before.chunkStart(oldLine, k),
          newStart + after.chunkStart(line, k),
        );
        done = k;
      }
    }
    return _LineSpans(++_versions, chunks: chunks);
  }

  /// [spans] at columns from [oldStart] mapped through [changes] to
  /// columns from [newStart]: a span's ends move with text typed at them
  /// (it grows), and a span the change removed goes.
  static LineSpans? _map(
    LineSpans? spans,
    ChangeSet changes,
    int oldStart,
    int newStart,
  ) {
    if (spans == null) return null;
    final out = <int>[];
    for (var i = 0; i + 2 < spans.length; i += 3) {
      final a = changes.mapPos(oldStart + spans[i], assoc: Assoc.after);
      final b = changes.mapPos(oldStart + spans[i + 1], assoc: Assoc.after);
      if (b > a) out.addAll([a - newStart, b - newStart, spans[i + 2]]);
    }
    return out.isEmpty ? null : Uint32List.fromList(out).asUnmodifiableView();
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
