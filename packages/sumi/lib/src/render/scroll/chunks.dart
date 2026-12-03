import 'package:sumi/src/display/long_line_rows.dart';
import 'package:sumi/src/text/document.dart';

// Where a long line's chunks start and sit (B.2.6): columns from the
// document's chunks, x from the row index's chunk widths (estimated, or
// measured), so placing a chunk shapes nothing.

/// The column each chunk of long [line] starts at, and the line's length
/// last.
List<int> chunkStarts(CodeDocument doc, int line) {
  final chunks = doc.lineChunks(line);
  final starts = List<int>.filled(chunks.length + 1, 0);
  for (var i = 0; i < chunks.length; i++) {
    starts[i + 1] = starts[i] + chunks[i].length;
  }
  return starts;
}

/// The chunk holding [column], given [starts] from [chunkStarts]: a
/// column on an edge belongs to the chunk it starts, the line's end to
/// the last chunk.
int chunkAt(List<int> starts, int column) {
  var lo = 0;
  var hi = starts.length - 2;
  while (lo < hi) {
    final mid = (lo + hi + 1) >> 1;
    if (starts[mid] <= column) {
      lo = mid;
    } else {
      hi = mid - 1;
    }
  }
  return lo;
}

/// The x of [chunk]'s left edge from the line's column 0 when the line is
/// unwrapped: the widths of the chunks before it.
double chunkLeft(LongLineRows long, int chunk) {
  var left = 0.0;
  for (var i = 0; i < chunk; i++) {
    left += long.chunkWidth(i);
  }
  return left;
}
