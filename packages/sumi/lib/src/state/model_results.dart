import 'dart:typed_data';

import 'package:sumi/src/change/splices.dart';
import 'package:sumi/src/display/row_index.dart';
import 'package:sumi/src/fold/fold_range.dart';
import 'package:sumi/src/state/splice_log.dart';
import 'package:sumi/src/work/messages.dart';

/// Internal: the fold ranges a `CodeModel` holds: the built-in scan's and
/// each host source's latest, every one mapped to the current version, and
/// their merge (host ranges win on an equal header, A-D15).
final class ModelRanges {
  /// Ranges for [sources] host sources, none landed yet.
  new(int sources) : _hosted = List.filled(sources, null);

  FoldRanges _scanned = FoldRanges.none;
  List<FoldRanges?> _hosted;

  /// The merged ranges, mapped to the current version.
  FoldRanges get ranges => _ranges;
  FoldRanges _ranges = FoldRanges.none;

  /// The version the last built-in scan ran on; -1 before any.
  int get scannedVersion => _scannedVersion;
  int _scannedVersion = -1;

  /// Every kept set through one transaction's [splices], to [version].
  /// The merge is the scan's own set when no host range has landed, and
  /// is then mapped once.
  void map(LineSplices splices, int version) {
    final merged = !identical(_ranges, _scanned);
    _scanned = _scanned.map(splices, version);
    for (var i = 0; i < _hosted.length; i++) {
      _hosted[i] = _hosted[i]?.map(splices, version);
    }
    _ranges = merged ? _ranges.map(splices, version) : _scanned;
  }

  /// A built-in scan of [scanVersion], already mapped to the current
  /// version.
  void scanned(FoldRanges mapped, int scanVersion) {
    _scanned = mapped;
    _scannedVersion = scanVersion;
    _merge();
  }

  /// Host source [index]'s ranges, already mapped.
  void hosted(int index, FoldRanges mapped) {
    _hosted[index] = mapped;
    _merge();
  }

  /// The host sources were replaced by [count] new ones: their ranges go.
  void replaceSources(int count) {
    _hosted = List.filled(count, null);
    _merge();
  }

  void _merge() {
    final host = [
      for (final h in _hosted)
        if (h != null)
          for (var i = 0; i < h.length; i++) h[i],
    ];
    _ranges = host.isEmpty ? _scanned : _scanned.merge(host);
  }
}

/// A fold scan's ranges moved through [hops].
FoldRanges rangesOfScan(FoldScanResult r, List<LineSplices> hops) => _through(
  FoldRanges.fromArrays(r.version, r.headers, r.lastHidden, r.kinds),
  hops,
  r.version,
);

/// A host source's [list], asked for at [asked], moved through [hops]. A
/// range past the document's [lineCount] then is left out.
FoldRanges rangesOfHost(
  List<FoldRange> list,
  int asked,
  int lineCount,
  List<LineSplices> hops,
) {
  final kept = [
    for (final r in list)
      if (r.header >= 0 && r.lastHidden < lineCount && r.hiddenCount > 0) r,
  ]..sort((a, b) => a.header.compareTo(b.header));
  final unique = <FoldRange>[];
  for (final r in kept) {
    if (unique.isEmpty || unique.last.header != r.header) unique.add(r);
  }
  return _through(
    FoldRanges.fromArrays(
      asked,
      Int32List.fromList([for (final r in unique) r.header]),
      Int32List.fromList([for (final r in unique) r.lastHidden]),
      Uint8List.fromList([for (final r in unique) r.kind.index]),
    ),
    hops,
    asked,
  );
}

FoldRanges _through(FoldRanges ranges, List<LineSplices> hops, int from) {
  var out = ranges;
  var v = from;
  for (final s in hops) {
    out = out.map(s, ++v);
  }
  return out;
}

/// Writes a cells result computed [hops] versions ago into [rows]: each
/// line a later splice left alone, at its current line.
void setCellsThrough(RowIndex rows, CellsResult r, List<LineSplices> hops) {
  if (hops.isEmpty) {
    rows.setCells(r.fromLine, r.cells, chunkCells: r.chunkCells);
    return;
  }
  var runStart = -1;
  var runLine = -1;
  void flush(int end) {
    if (runStart < 0) return;
    final chunks = <int, Uint32List>{
      for (var i = runStart; i < end; i++)
        runLine + i - runStart: ?r.chunkCells[r.fromLine + i],
    };
    rows.setCells(
      runLine,
      Uint32List.sublistView(r.cells, runStart, end),
      chunkCells: chunks,
    );
    runStart = -1;
  }

  for (var i = 0; i < r.cells.length; i++) {
    final line = mapLineThrough(hops, r.fromLine + i);
    if (line < 0) {
      flush(i);
    } else if (runStart < 0 || line != runLine + i - runStart) {
      flush(i);
      runStart = i;
      runLine = line;
    }
  }
  flush(r.cells.length);
}
