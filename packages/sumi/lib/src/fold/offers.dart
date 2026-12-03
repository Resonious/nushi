import 'dart:typed_data';

import 'package:sumi/src/fold/fold_range.dart';

/// The fold scanner's best range per header line (A.8.3.3): the larger
/// `lastHidden` wins, and on a tie the later [FoldKind].
final class Offers {
  /// No offer yet on any of [lineCount] lines.
  new(int lineCount)
    : last = Int32List(lineCount)..fillRange(0, lineCount, -1),
      kind = Uint8List(lineCount);

  /// Each line's best `lastHidden`, -1 when none.
  final Int32List last;

  /// Each line's best kind, as `FoldKind.index`.
  final Uint8List kind;

  /// Offers `header→lastHidden` of [k]; one hiding nothing is ignored.
  void offer(int header, int lastHidden, FoldKind k) {
    if (lastHidden < header + 1) return;
    final best = last[header];
    if (lastHidden > best || (lastHidden == best && k.index > kind[header])) {
      last[header] = lastHidden;
      kind[header] = k.index;
    }
  }
}
