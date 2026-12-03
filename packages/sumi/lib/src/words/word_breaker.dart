import 'package:sumi/src/text/pos.dart';

/// Word edges on one piece of a line, shared by double-click, ⌥-arrows, ⌥⌫
/// and a later whole-word find (A.10). `text` is the line, or for a long
/// line the chunk holding the column with its neighbour chunks (at most 3 ×
/// 4,096 units, columns relative to it): callers never join a long line. A
/// run that reaches the text's edge continues into the next piece only
/// when the caller asks again from there.
abstract interface class WordBreaker {
  /// The word or run holding [column] (a run of spaces or punctuation
  /// counts), ends on cluster boundaries.
  CodeRange wordAt(String text, int column);

  /// Where ⌥→ stops from [column]: the end of the next word run, skipping
  /// spaces and punctuation; null at the text's end.
  int? nextStop(String text, int column);

  /// Where ⌥← stops: the start of the previous word run; null at column 0.
  int? previousStop(String text, int column);
}
