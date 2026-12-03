// The core counts its work in CoreStats, which is marked for tests so
// that hosts never read it (A.14).
// ignore_for_file: invalid_use_of_visible_for_testing_member

import 'dart:math' as math;
import 'dart:typed_data';

import 'package:sumi/src/display/line_display.dart';
import 'package:sumi/src/display/long_line_rows.dart';
import 'package:sumi/src/display/wrap_metrics.dart';
import 'package:sumi/src/stats.dart';
import 'package:sumi/src/text/document.dart';
import 'package:sumi/src/text/long_line.dart';
import 'package:sumi/src/text/tree.dart';

/// Fewest lines a block holds (but a lone block).
const int blockMin = 32;

/// Most lines a block holds.
const int blockMax = 128;

/// Lines a block is built with.
const int blockTarget = 64;

/// `own`'s top bit: the rows were measured at the current metrics.
const int measuredBit = 0x80000000;

/// `own`'s bit 30: the line's fold chip takes a row of its own.
const int chipBit = 0x40000000;

/// `own`'s row count.
const int rowsMask = 0x3FFFFFFF;

/// `cells` of a long line, whose cells live per chunk.
const int longCells = 0xFFFFFFFF;

/// One line as a block rebuild writes it.
typedef SplicedLine = ({int display, int own, int cells, LongLineRows? long});

/// [own]'s rows.
int rowsOf(int own) => own & rowsMask;

/// Rows a shown line of [own] takes: its rows and its chip row.
int shownRows(int own) => (own & rowsMask) + ((own & chipBit) == 0 ? 0 : 1);

/// [narrow] cells and [wide] clusters packed, narrow clipped to 16 bits.
int packCells(int narrow, int wide) =>
    math.min(narrow, 0xFFFF) + math.min(wide, 0x7FFF) * 0x10000;

/// The estimated rows of a line of [cells] (counted in rowsEstimated).
int estimateOwn(int cells, WrapMetrics metrics) {
  CoreStats.rowsEstimated++;
  return metrics.estimate(cells & 0xFFFF, cells >>> 16);
}

/// The estimated width in pixels of a line of [cells].
double pxOf(int cells, WrapMetrics metrics) =>
    (cells & 0xFFFF) * metrics.narrowAdvance +
    (cells >>> 16) * metrics.wideAdvance;

/// A long line's `own`: its chunk sum, measured once every chunk is, with
/// the chip bit of [old].
int longOwn(LongLineRows long, int old) =>
    long.rows | (old & chipBit) | (long.measured ? measuredBit : 0);

/// Block sizes for [n] lines: one block up to [blockMax], else even runs
/// of about [blockTarget].
List<int> blockSizes(int n) => n <= blockMax
    ? [if (n > 0) n]
    : [for (final (a, b) in evenSpans(n, blockTarget)) b - a];

/// Blocks of [sizes] lines filled in order from [lines]: three writes a
/// line.
List<RowBlock> fillBlocks(
  Iterable<SplicedLine> lines,
  List<int> sizes,
  WrapMetrics metrics,
) {
  final it = lines.iterator;
  return [for (final size in sizes) RowBlock._fill(it, size, metrics)];
}

/// One block of the row index: its lines' typed arrays (exactly sized, so
/// the index holds 12 bytes a line), their row sum, its widest line and
/// its long lines by slot.
final class RowBlock {
  new _(this.display, this.own, this.cells);

  factory _fill(Iterator<SplicedLine> lines, int size, WrapMetrics metrics) {
    final b = RowBlock._(Int32List(size), Int32List(size), Uint32List(size));
    for (var i = 0; i < size; i++) {
      lines.moveNext();
      final line = lines.current;
      b.display[i] = line.display;
      b.own[i] = line.own;
      b.cells[i] = line.cells;
      b.rows += line.display;
      final long = line.long;
      if (long != null) (b.longs ??= {})[i] = long;
      b.widest = math.max(b.widest, long?.width ?? pxOf(line.cells, metrics));
    }
    CoreStats.indexWrites += 3 * size;
    return b;
  }

  /// Rows each line shows: 0 when hidden.
  final Int32List display;

  /// Each line's rows unfolded, with the chip and measured bits.
  final Int32List own;

  /// Each line's packed cells, or [longCells].
  final Uint32List cells;

  /// The sum of [display].
  int rows = 0;

  /// The widest line in pixels: estimated, raised by measured widths.
  double widest = 0;

  /// The block's position in the index.
  int index = 0;

  /// Long lines' chunk rows by slot.
  Map<int, LongLineRows>? longs;

  /// Lines in the block.
  int get length => display.length;

  /// Recomputes [rows] from [display] and answers it.
  int sum() {
    var rows = 0;
    for (var i = 0; i < display.length; i++) {
      rows += display[i];
    }
    return this.rows = rows;
  }

  /// The widest line by its estimate at [metrics].
  double estimatedWidest(WrapMetrics metrics) {
    var widest = 0.0;
    for (var i = 0; i < cells.length; i++) {
      widest = math.max(widest, longs?[i]?.width ?? pxOf(cells[i], metrics));
    }
    return widest;
  }

  /// Lines [from] to [to] (exclusive, default the end) as they are, for a
  /// rebuild.
  Iterable<SplicedLine> lines([int from = 0, int? to]) sync* {
    for (var i = from; i < (to ?? length); i++) {
      yield (
        display: display[i],
        own: own[i],
        cells: cells[i],
        long: longs?[i],
      );
    }
  }
}

/// Line entries of [doc] from [line] on, in order.
Iterable<Object> lineEntries(CodeDocument doc, int line) sync* {
  var skip = findLine(doc.tree, line).index;
  for (final leaf in leavesFrom(doc.tree, line)) {
    for (var i = skip; i < leaf.entries.length; i++) {
      yield leaf.entries[i];
    }
    skip = 0;
  }
}

/// The exact or length cells and the first estimate of a line entry ([String]
/// or [LongLine]); a long line [reuse]s the chunks it shares with the line
/// it replaces.
SplicedLine freshLine(
  Object entry,
  WrapMetrics metrics,
  int tabSize, {
  required bool exact,
  LongLineRows? reuse,
}) {
  if (entry is LongLine) {
    final long =
        reuse?.edited(entry.chunks, exact: exact) ??
        LongLineRows.of(entry.chunks, metrics, tabSize, exact: exact);
    reuse?.onChange = null;
    final own = longOwn(long, 0);
    return (display: shownRows(own), own: own, cells: longCells, long: long);
  }
  final text = entry as String;
  final int cells;
  if (exact) {
    final d = LineDisplay.of(text, tabSize: tabSize);
    cells = packCells(d.narrowCells, d.wideClusters);
  } else {
    cells = packCells(text.length, 0);
  }
  final own = estimateOwn(cells, metrics);
  return (display: own, own: own, cells: cells, long: null);
}
