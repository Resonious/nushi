import 'package:find/find.dart';
import 'package:flutter/foundation.dart';

import 'package:nushi/controls/transcript_find.dart';
import 'package:nushi/editor/later_find.dart';

/// ⌘F in a chat's Changes view. The files with the text are listed and the
/// hits counted are those of the file shown (a diff isn't read for a file
/// that isn't); going past either end of them goes on to the next file with
/// [roll], which the view sets. The diff's hits come a moment after the
/// query, at most [findCeiling] kept, as the read-only source's do
/// ([LaterHits]; ADR 0152): a step past them looks on in the same file,
/// and only past its first or last hit of all does it roll.
class ChangesFind extends Find with LaterHits {
  /// Goes to the next file listed (given 1) or the one before (-1), round.
  ValueChanged<int>? roll;

  /// Which file of how many the view lists, for the bar.
  (int, int) files = (0, 0);
  int _arriving = 0; // the way a roll came, till the file's hits are in

  /// Whether a roll came back into the file shown, from the one after it:
  /// its search starts from its last hit.
  bool get fromEnd => _arriving < 0;

  @override
  bool get canStep => files.$2 > 1 || super.canStep;

  @override
  String get count {
    if (looking && hits.isEmpty) return '';
    final (at, of) = files;
    return countWords(
      typed: (query ?? '').isNotEmpty,
      number: base + order.number(this.at, hits.length),
      total: base + hits.length,
      more: more,
      tail: of > 1 ? ', file $at of $of' : '',
    );
  }

  @override
  void step(int by) {
    final next = at + by;
    final past = next >= hits.length && !more || next < 0 && base == 0;
    if (!looking && files.$2 > 1 && past) {
      roll?.call(by);
    } else {
      super.step(by);
    }
  }

  /// Another file comes: the last one's hits go, and its hits start at the
  /// end the step came to.
  void arrive(int by) {
    took(const [], 0, more: false);
    _arriving = by;
  }

  @override
  void took(List<String> hits, int at, {required bool more, int base = 0}) {
    _arriving = 0;
    super.took(hits, at, more: more, base: base);
  }
}
