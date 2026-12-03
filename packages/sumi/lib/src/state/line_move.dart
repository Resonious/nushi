import 'package:sumi/src/change/change_set.dart';
import 'package:sumi/src/state/indent.dart';
import 'package:sumi/src/state/selection.dart';
import 'package:sumi/src/state/state.dart';
import 'package:sumi/src/text/line_ending.dart';

/// The body of `moveLines` (A.13.1, P1): the covered lines and the one
/// above ([up]) or below swap. It reads only those lines.
Transaction? moveLinesBy(CodeState s, {required bool up}) {
  final doc = s.doc;
  final (first, last) = coveredLines(doc, s.selection.primary.range);
  if (up ? first == 0 : last + 1 >= doc.lineCount) return null;
  return moveLineBlock(s, first, last, up ? first - 1 : last + 1);
}

/// Lines [first]..[last] swapped with the lines from them to [other]:
/// those above when [other] is before [first], else those below. One
/// change replaces both spans with their breaks, each line keeping its
/// ending (the one that becomes the document's last takes none, the one
/// that stops being last the dominant ending). Offsets in either span
/// move with their text; an offset at column 0 of the line after the
/// block (a selection's end that leaves that line out) stays right after
/// the block, so the same lines stay selected. O(lines in both spans).
Transaction moveLineBlock(CodeState s, int first, int last, int other) {
  final doc = s.doc;
  final r = s.selection.primary;
  final up = other < first;
  final (nFirst, nLast) = up ? (other, first - 1) : (last + 1, other);
  final lo = up ? nFirst : first;
  final hi = up ? last : nLast;
  final order = [
    if (!up)
      for (var l = nFirst; l <= nLast; l++) l,
    for (var l = first; l <= last; l++) l,
    if (up)
      for (var l = nFirst; l <= nLast; l++) l,
  ];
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
  final blockFrom = doc.lineStart(first);
  final blockLen = doc.lineEnd(last) - blockFrom;
  final otherFrom = doc.lineStart(nFirst);
  final otherLen = doc.lineEnd(nLast) - otherFrom;
  final newBlock = up ? otherFrom : blockFrom + otherLen + 1;
  final newOther = up ? otherFrom + blockLen + 1 : blockFrom;
  final blockIsLast = !up && lastInDoc;
  int moved(int o) {
    if (o >= blockFrom && o <= blockFrom + blockLen) {
      return newBlock + o - blockFrom;
    }
    if (o == blockFrom + blockLen + 1 && last + 1 < doc.lineCount) {
      return newBlock + blockLen + (blockIsLast ? 0 : 1);
    }
    if (o >= otherFrom && o <= otherFrom + otherLen) {
      return newOther + o - otherFrom;
    }
    return o;
  }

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
