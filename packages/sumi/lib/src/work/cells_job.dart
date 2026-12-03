import 'dart:typed_data';

import 'package:sumi/src/change/change_set.dart';
import 'package:sumi/src/display/cell_run.dart';
import 'package:sumi/src/display/line_display.dart';
import 'package:sumi/src/display/row_blocks.dart';
import 'package:sumi/src/text/document.dart';
import 'package:sumi/src/text/long_line.dart';
import 'package:sumi/src/work/doc_worker.dart';
import 'package:sumi/src/work/line_runs.dart';
import 'package:sumi/src/work/messages.dart';

/// The worker's cells job (A.11.3): exact cells of every line at init and
/// at a tab size change, and of the new lines of a splice over 64 lines
/// (smaller ones the UI counts itself, A-D10). The hinted lines go first.
///
/// Work is a run of contiguous lines scanned over as many steps as it
/// takes, a long line chunk by chunk, and posted as one `CellsResult`
/// when it ends, so the results do not depend on the budget. A change
/// arriving mid-run closes the run: what was scanned is posted at the old
/// version (the model maps it), the rest goes back to the pending lines.
final class CellsJob implements DocJob {
  /// A job waiting for its document.
  new();

  /// Splices of more lines than this are counted here, not on the UI.
  static const int uiLines = 64;

  late CodeDocument _doc;
  int _version = 0;
  int _tabSize = 4;
  LineRuns _pending = const [];
  ({int first, int last})? _hint;
  final List<CellsResult> _ready = [];

  // The run in progress: lines [_from, _to), the next line, the next chunk
  // of that line when it is long.
  int _from = -1;
  int _to = -1;
  int _next = -1;
  int _chunk = 0;
  Uint32List? _cells;
  Map<int, Uint32List> _chunkCells = {};
  Iterator<Object>? _entries;

  /// Whether there is anything to scan or post.
  bool get hasWork => _ready.isNotEmpty || _from >= 0 || _pending.isNotEmpty;

  @override
  void init(CodeDocument doc, int version, DocSettings settings) {
    _doc = doc;
    _version = version;
    _tabSize = settings.tabSize;
    _ready.clear();
    _drop();
    _pending = [0, doc.lineCount];
  }

  @override
  void changed(ChangeSet changes, CodeDocument after, int version) {
    final splices = changes.splices(_doc);
    _close();
    _pending = mapRuns(_pending, splices);
    var delta = 0;
    for (final s in splices.list) {
      if (s.newCount > uiLines) {
        final from = s.fromLine + delta;
        _pending = addRun(_pending, from, from + s.newCount);
      }
      delta += s.newCount - s.oldCount;
    }
    _doc = after;
    _version = version;
  }

  @override
  void settings(DocSettings settings) {
    if (settings.tabSize == _tabSize) return;
    _tabSize = settings.tabSize;
    _ready.clear();
    _drop();
    _pending = [0, _doc.lineCount];
  }

  @override
  void hint(int firstLine, int lastLine) =>
      _hint = (first: firstLine, last: lastLine);

  @override
  int step(int budget, void Function(Object result) post) {
    _ready
      ..forEach(post)
      ..clear();
    if (_from < 0 && !_begin()) return 0;
    var used = 0;
    while (_next < _to && (used == 0 || used < budget)) {
      used += _scanOne();
    }
    if (_next == _to) {
      post(CellsResult(_version, _from, _cells!, _chunkCells));
      _drop();
    }
    return used;
  }

  /// Starts a run on the hinted pending lines, else the first pending
  /// ones; false when nothing is pending.
  bool _begin() {
    if (_pending.isEmpty) return false;
    var from = _pending[0];
    var to = _pending[1];
    final hint = _hint;
    if (hint != null) {
      for (var i = 0; i < _pending.length; i += 2) {
        final a = _pending[i] > hint.first ? _pending[i] : hint.first;
        final b = _pending[i + 1] < hint.last + 1
            ? _pending[i + 1]
            : hint.last + 1;
        if (a < b) {
          (from, to) = (a, b);
          break;
        }
      }
    }
    _pending = removeRun(_pending, from, to);
    _from = _next = from;
    _to = to;
    _chunk = 0;
    _cells = Uint32List(to - from);
    _chunkCells = {};
    _entries = lineEntries(_doc, from).iterator..moveNext();
    return true;
  }

  /// Scans the next line, or the next chunk of a long line; the units
  /// used.
  int _scanOne() {
    final entries = _entries!;
    final entry = entries.current;
    final at = _next - _from;
    if (entry is String) {
      final d = LineDisplay.of(entry, tabSize: _tabSize);
      _cells![at] = packCells(d.narrowCells, d.wideClusters);
      _advance(entries);
      return entry.length + 32;
    }
    final chunks = (entry as LongLine).chunks;
    final packed = _chunkCells[_next] ??= Uint32List(2 * chunks.length);
    CellRun.scan(chunks[_chunk], _tabSize).packInto(packed, _chunk);
    final units = chunks[_chunk].length + (_chunk == 0 ? 32 : 0);
    if (++_chunk == chunks.length) {
      _cells![at] = longCells;
      _advance(entries);
    }
    return units;
  }

  void _advance(Iterator<Object> entries) {
    _next++;
    _chunk = 0;
    if (_next < _to) entries.moveNext();
  }

  /// Ends the run before a change: posts the whole lines scanned, puts the
  /// rest back.
  void _close() {
    if (_from < 0) return;
    if (_next > _from) {
      final cells = Uint32List.sublistView(_cells!, 0, _next - _from);
      _chunkCells.remove(_next);
      _ready.add(CellsResult(_version, _from, cells, _chunkCells));
    }
    _pending = addRun(_pending, _next, _to);
    _drop();
  }

  void _drop() {
    _from = _to = _next = -1;
    _chunk = 0;
    _cells = null;
    _chunkCells = {};
    _entries = null;
  }
}
