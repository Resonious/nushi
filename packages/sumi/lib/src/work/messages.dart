import 'dart:typed_data';

import 'package:sumi/src/change/change_set.dart';
import 'package:sumi/src/work/doc_worker.dart';

// The DocWorker protocol (A.11.2). UI to worker: DocInit, DocChange,
// DocHint, DocSettingsChange, DocScanNow. Worker to UI: CellsResult,
// FoldScanResult, SpansResult, and a WorkReport for a slow step; each
// array is owned by its message and never reused by the worker.

/// The document's raw text, sent once per document.
final class DocInit {
  /// Version [version] of [raw] under [settings].
  const new(this.version, this.raw, this.settings);

  /// The version the text is.
  final int version;

  /// The raw text.
  final String raw;

  /// Tab size, language and highlighter.
  final DocSettings settings;
}

/// One transaction's changes, taking the worker's copy to [version].
final class DocChange {
  /// [changes] taking the document to [version].
  const new(this.version, this.changes);

  /// The version after.
  final int version;

  /// The changes, O(edit) in size.
  final ChangeSet changes;
}

/// The lines in view; only the newest hint is kept.
final class DocHint {
  /// Lines [firstLine] to [lastLine], inclusive.
  const new(this.firstLine, this.lastLine);

  /// First line in view.
  final int firstLine;

  /// Last line in view.
  final int lastLine;
}

/// New settings: no new text.
final class DocSettingsChange {
  /// The new [settings].
  const new(this.settings);

  /// Tab size, language and highlighter.
  final DocSettings settings;
}

/// Asks for a fold scan of [version]: the scan runs on request only
/// (A-D8).
final class DocScanNow {
  /// A scan of [version].
  const new(this.version);

  /// The version to scan.
  final int version;
}

/// Cells per line from [fromLine] on (narrow cells in the low 16 bits,
/// wide clusters in the high 16, `0xFFFFFFFF` for a long line), and each
/// long line's packed cells per chunk.
final class CellsResult {
  /// Cells of [version].
  const new(this.version, this.fromLine, this.cells, this.chunkCells);

  /// The version counted.
  final int version;

  /// The first line of [cells].
  final int fromLine;

  /// One entry a line.
  final Uint32List cells;

  /// Long lines' cells per chunk, by line.
  final Map<int, Uint32List> chunkCells;
}

/// A fold scan's ranges and every line's indent column.
final class FoldScanResult {
  /// The scan of [version].
  const new(
    this.version,
    this.headers,
    this.lastHidden,
    this.kinds,
    this.indentColumns,
  );

  /// The version scanned.
  final int version;

  /// Range headers, ascending.
  final Int32List headers;

  /// Each range's last hidden line.
  final Int32List lastHidden;

  /// Each range's `FoldKind.index`.
  final Uint8List kinds;

  /// Every line's indent column (0xFFFF blank, 0xFFFE continuation).
  final Uint16List indentColumns;
}

/// Only the lines whose spans changed since the worker last posted them:
/// [lines] ascending, [chunks] parallel to [lines] (the chunk index, 0 for
/// a line that is not long), [offsets] into [spans] (`lines.length + 1`
/// entries), the spans packed as LineSpans triples; a long line has one
/// entry per chunk, (line, chunk) ascending (B.7.2). One with [idle] set
/// is posted even when no line changed, so the UI knows when highlighting
/// of [version] is done (`debugSpansSettled`).
final class SpansResult {
  /// Spans of [version].
  const new(
    this.version,
    this.lines,
    this.chunks,
    this.offsets,
    this.spans, {
    required this.whole,
    required this.idle,
  });

  /// The version highlighted.
  final int version;

  /// Whether this is a whole-document pass's result.
  final bool whole;

  /// Whether the highlight job had no view window or whole pass left
  /// after it.
  final bool idle;

  /// The lines, ascending.
  final Int32List lines;

  /// Each entry's chunk.
  final Int32List chunks;

  /// Each entry's start in [spans], and the end.
  final Int32List offsets;

  /// The packed triples.
  final Uint32List spans;
}

/// A step or a message that took `DocSettings.reportOver` or longer in
/// the worker, for the package's log (`CodeLog`): only numbers and the
/// work's name, as every log line.
final class WorkReport {
  /// [what] took [micros] on a document of [lines] lines and [chars]
  /// UTF-16 units, spending [spent] units of its budget.
  const new(this.what, this.micros, this.spent, this.lines, this.chars);

  /// The work: `worker read`, `worker change`, `worker cells`,
  /// `worker fold scan`, `worker highlight view`, `worker highlight all`.
  final String what;

  /// How long it took, in microseconds.
  final int micros;

  /// Budget units the step used (0 for a message).
  final int spent;

  /// The worker's document: its lines.
  final int lines;

  /// The worker's document: its UTF-16 units.
  final int chars;
}
