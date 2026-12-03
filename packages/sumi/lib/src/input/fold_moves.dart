import 'package:sumi/src/state/commands.dart';
import 'package:sumi/src/state/model.dart';
import 'package:sumi/src/state/selection.dart';

// Moves that take a fold as one unit (B.8.4, B-D10), shared by the keys'
// caret moves and the semantics' move actions.

/// The core's move by [unit] on [model], a fold taken as one unit
/// (B.8.4, B-D10): a head that would land on a hidden line goes on past
/// the fold, or back to its header's end ([outOfFolds]), so the move
/// opens nothing. Document moves land where they land and open what
/// holds the end. The keys and the semantics' move actions share it.
void moveOverFolds(
  CodeModel model,
  Unit unit, {
  required bool forward,
  required bool extend,
}) {
  final tr = moveBy(model.state, unit, forward: forward, extend: extend);
  if (tr == null) return;
  final r = tr.selection.primary;
  final head = unit == Unit.document
      ? r.head
      : outOfFolds(model, r.head, forward: forward);
  if (head == r.head) {
    model.dispatch(tr);
    return;
  }
  model.dispatch(
    model.state.update(
      selection: CodeSelection.single(
        SelectionRange(extend ? r.anchor : head, head),
      ),
      event: tr.event,
      scrollIntoView: tr.scrollIntoView,
    ),
  );
}

/// [offset], or when a fold of [model] hides its line the first offset a
/// move going [forward] meets past the fold: the start of the line after
/// the outermost folded block hiding it, or going back (or with no line
/// after it) its header's end. O(log F).
int outOfFolds(CodeModel model, int offset, {required bool forward}) {
  final doc = model.doc;
  final block = model.folds.hiding(doc.lineAt(offset));
  if (block == null) return offset;
  if (forward && block.lastHidden + 1 < doc.lineCount) {
    return doc.lineStart(block.lastHidden + 1);
  }
  return doc.lineEnd(block.header);
}

/// The header of the fold a delete from a caret at [offset] would reach
/// into (B.8.4): going back, from the start of the row after a fold;
/// going [forward], from a folded header's end. Null when no fold sits
/// there. O(log n + log F).
int? foldAtDeleteEdge(CodeModel model, int offset, {required bool forward}) {
  final doc = model.doc;
  final line = doc.lineAt(offset);
  if (forward) {
    final folded = offset == doc.lineEnd(line) && model.folds.at(line) != null;
    return folded ? line : null;
  }
  if (line == 0 || offset != doc.lineStart(line)) return null;
  return model.folds.hiding(line - 1)?.header;
}

/// Opens every fold holding a line of [first]..[last], or headed there:
/// what a line move takes apart (A.13.1's `moveLines`, A.8.5). O(lines ×
/// log F).
void openFoldsOn(CodeModel model, int first, int last) {
  for (var line = first; line <= last; line++) {
    for (var h = model.unfoldTarget(line); h != null;) {
      model.unfold(h);
      h = model.unfoldTarget(line);
    }
  }
}
