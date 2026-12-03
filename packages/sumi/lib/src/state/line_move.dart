import 'package:sumi/src/change/change_set.dart';
import 'package:sumi/src/state/indent.dart';
import 'package:sumi/src/state/selection.dart';
import 'package:sumi/src/state/state.dart';
import 'package:sumi/src/text/line_ending.dart';

/// The body of `moveLines` (A.13.1, P1): the covered lines and the one
/// above ([up]) or below swap. One change replaces those lines with their
/// breaks, each line keeping its ending (the one that becomes the
/// document's last takes none, the one that stops being last the
/// dominant ending); offsets inside the moved block move with it. It
/// reads only those lines.
Transaction? moveLinesBy(CodeState s, {required bool up}) {
  final doc = s.doc;
  final r = s.selection.primary;
  final (first, last) = coveredLines(doc, r.range);
  if (up ? first == 0 : last + 1 >= doc.lineCount) return null;
  final lo = up ? first - 1 : first;
  final hi = up ? last : last + 1;
  final order = up
      ? [for (var l = first; l <= last; l++) l, lo]
      : [hi, for (var l = first; l <= last; l++) l];
  final lastInDoc = hi + 1 == doc.lineCount;
  final text = StringBuffer();
  final endings = <LineEnding>[];
  for (var i = 0; i < order.length; i++) {
    text.write(doc.lineText(order[i]));
    if (lastInDoc && i == order.length - 1) break;
    final ending = doc.lineEnding(order[i]);
    text.write('\n');
    endings.add(ending == LineEnding.none ? doc.dominantEnding : ending);
  }
  final from = doc.lineStart(lo);
  final to = lastInDoc ? doc.lineEnd(hi) : doc.lineStart(hi + 1);
  final other = up ? lo : hi;
  final shift = (doc.lineLength(other) + 1) * (up ? -1 : 1);
  final blockFrom = doc.lineStart(first);
  final blockTo = last + 1 < doc.lineCount
      ? doc.lineStart(last + 1)
      : doc.lineEnd(last);
  int moved(int offset) =>
      offset >= blockFrom && offset <= blockTo ? offset + shift : offset;
  return s.update(
    changes: ChangeSet([
      Change(from, to, text.toString(), endings: endings),
    ], doc.length),
    selection: CodeSelection.single(
      SelectionRange(moved(r.anchor), moved(r.head)),
    ),
    event: EditEvent.moveLines,
    scrollIntoView: true,
  );
}
