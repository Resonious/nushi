import 'dart:typed_data';

import 'package:meta/meta.dart';
import 'package:sumi/src/display/line_display.dart';

/// A run of text's display cells as a function of the cells before it
/// (A.9, A-D24): a long line's chunk, or several chunks composed.
///
/// A tab's width depends on where it starts, but only the first tab of a
/// run does: it ends on a stop, so everything after it counts the same
/// from any start. A run is therefore [head] cells before its first tab,
/// then (when [tabbed]) that tab to the next stop and [tail] cells after
/// it. This is the closed form of the spec's table of cells by start
/// residue, and it composes the same way.
@immutable
final class CellRun {
  /// A run of [head] cells, then, when [tabbed], a tab and [tail] cells;
  /// [wide] clusters in all.
  const new(this.head, this.tail, this.wide, {required this.tabbed});

  /// A run of [cells] narrow cells and no tab: a length estimate.
  const new plain(int cells) : this(cells, 0, 0, tabbed: false);

  /// Scans [text] once with A.6's rules for tab stops every [tabSize]
  /// cells (CoreStats.cellScanUnits counts its units).
  factory scan(String text, int tabSize) {
    final tab = text.indexOf('\t');
    if (tab < 0) {
      final all = LineDisplay.of(text, tabSize: tabSize);
      return CellRun(all.endCells, 0, all.wideClusters, tabbed: false);
    }
    // A tab is a cluster of its own (UAX 29 GB4, GB5), so the cut is on a
    // cluster edge; from 0 the first tab takes a whole stop.
    final head = LineDisplay.of(text.substring(0, tab), tabSize: tabSize);
    final rest = LineDisplay.of(text.substring(tab), tabSize: tabSize);
    return CellRun(
      head.endCells,
      rest.endCells - tabSize,
      head.wideClusters + rest.wideClusters,
      tabbed: true,
    );
  }

  /// The run packed at [index] of [packed] by [packInto].
  factory unpack(Uint32List packed, int index) {
    final cells = packed[2 * index];
    final more = packed[2 * index + 1];
    return CellRun(
      cells & 0xFFFF,
      cells >>> 16,
      more & 0xFFFF,
      tabbed: more >= 0x10000,
    );
  }

  /// Every chunk of a long line scanned and packed, two entries a chunk:
  /// the form of `CellsResult.chunkCells`.
  static Uint32List packChunks(List<String> chunks, int tabSize) {
    final out = Uint32List(2 * chunks.length);
    for (var i = 0; i < chunks.length; i++) {
      CellRun.scan(chunks[i], tabSize).packInto(out, i);
    }
    return out;
  }

  /// Cells before the first tab, or every cell when there is none.
  final int head;

  /// Cells after the first tab's stop; 0 when not [tabbed].
  final int tail;

  /// Wide clusters (2 cells each) in the run.
  final int wide;

  /// Whether the run holds a tab.
  final bool tabbed;

  /// Writes the run at [index] of [out]: head and tail (each at most
  /// 0xFFFF) in the first entry, wide clusters and the tab flag in the
  /// second.
  void packInto(Uint32List out, int index) {
    out[2 * index] = _clip(head) + _clip(tail) * 0x10000;
    out[2 * index + 1] = _clip(wide) + (tabbed ? 0x10000 : 0);
  }

  /// Cells at the run's end when it starts at [start] cells, tab stops
  /// every [tabSize].
  int endCells(int start, int tabSize) {
    if (!tabbed) return start + head;
    final before = start + head;
    return before + tabSize - before % tabSize + tail;
  }

  /// Narrow cells of the run when it starts at [start]: the estimate's
  /// input (a wide cluster counts in [wide] instead).
  int narrowFrom(int start, int tabSize) =>
      endCells(start, tabSize) - start - 2 * wide;

  /// This run followed by [next].
  CellRun then(CellRun next, int tabSize) {
    if (!next.tabbed) {
      return tabbed
          ? CellRun(head, tail + next.head, wide + next.wide, tabbed: true)
          : CellRun(head + next.head, 0, wide + next.wide, tabbed: false);
    }
    if (!tabbed) {
      return CellRun(
        head + next.head,
        next.tail,
        wide + next.wide,
        tabbed: true,
      );
    }
    // After this run's first tab everything sits on a stop, so the next
    // run's first tab lands as it would from 0.
    final before = tail + next.head;
    return CellRun(
      head,
      before + tabSize - before % tabSize + next.tail,
      wide + next.wide,
      tabbed: true,
    );
  }

  static int _clip(int x) => x > 0xFFFF ? 0xFFFF : x;

  @override
  bool operator ==(Object other) =>
      other is CellRun &&
      other.head == head &&
      other.tail == tail &&
      other.wide == wide &&
      other.tabbed == tabbed;

  @override
  int get hashCode => Object.hash(head, tail, wide, tabbed);
}
