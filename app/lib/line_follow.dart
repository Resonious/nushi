import 'package:sumi/sumi.dart';

/// Where a code view's lines were when a gutter column's cells were
/// worked out (the change marks, Blame), so the cells follow the edits
/// typed since, until the typing pause works them out again (spec L2).
/// The cells stay as they were; each row asks [oldLine] for the line its
/// cell is under. Each edit composes its changes onto those since the
/// cells' text, so a key costs what its own change does, whatever the
/// file.
final class LineFollow {
  CodeDocument? _doc;
  ChangeSet? _since;
  LineSplices _splices = LineSplices.none;

  /// Takes cells worked out on [doc], [version] of [controller]'s text:
  /// the edits since then are followed. False when the controller keeps
  /// no changes that far back (the cells are then stale).
  bool start(CodeTextController controller, CodeDocument doc, int version) {
    final since = controller.changesSince(version);
    _doc = since == null ? null : doc;
    _since = since;
    _splices = since == null ? LineSplices.none : since.splices(doc);
    return since != null;
  }

  /// Follows [changes], the next edit of the controller's text.
  void follow(ChangeSet changes) {
    final doc = _doc;
    final since = _since;
    if (doc == null || since == null) return;
    final next = since.compose(changes);
    _since = next;
    _splices = next.splices(doc);
  }

  /// The line [line] of the text now was on in the cells' text; -1 for a
  /// line an edit since made or split. A line edited in place, one line
  /// for one, keeps its line's cell until the cells are worked out again.
  /// O(splices since the cells).
  int oldLine(int line) {
    var delta = 0;
    for (final s in _splices.list) {
      final from = s.fromLine + delta;
      if (line < from) break;
      if (line < from + s.newCount) {
        return s.oldCount == s.newCount ? line - delta : -1;
      }
      delta += s.newCount - s.oldCount;
    }
    return line - delta;
  }
}
