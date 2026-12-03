/// Rows of one long line's chunks (A.9): chunk cells and chunk rows with a
/// Fenwick tree over chunks; the line's `own` rows are the chunk sum. Each
/// chunk keeps its cell count per start residue (`startCells mod
/// tabSize`, at most 8 entries) with its end residue, so the startCells of
/// any chunk is O(log chunks) and an edit rescans only its own chunk.
/// Internal.
final class LongLineRows {
  /// Chunks of the line, the document's own.
  int get chunkCount => throw UnimplementedError();

  /// First row of [chunk] within the line.
  int rowOfChunk(int chunk) => throw UnimplementedError();

  /// The chunk showing [rowInLine] and the row within it.
  ({int chunk, int rowInChunk}) chunkAtRow(int rowInLine) =>
      throw UnimplementedError();

  /// Records [chunk]'s laid-out rows, and its width when unwrapped.
  void setMeasured(int chunk, int rows, {double? widthPx}) =>
      throw UnimplementedError();

  /// The display cells before [chunk], counted from the line's start
  /// (RW12).
  int startCellsOf(int chunk) => throw UnimplementedError();
}
