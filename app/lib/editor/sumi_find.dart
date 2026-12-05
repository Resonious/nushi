import 'package:find/find.dart';
import 'package:flutter/widgets.dart';
import 'package:nushi/actions/app_actions.dart' show findKey;
import 'package:nushi/controls/transcript_find.dart' show FindBar;
import 'package:nushi/editor/find_marks.dart';
import 'package:nushi/editor/later_find.dart';
import 'package:nushi/preview/preview_find.dart' hide Revealed;
import 'package:nushi/theme/theme.dart';
import 'package:sumi/sumi.dart';

// ⌘F in the code view (issue 63, ADR 0152), one rule in both modes: the
// Files pane's FindSlot holds the view's find, the transcript's bar shows
// at the view's top right ([FindFrame]), the search runs over the view's
// document ([DocHaystack]) and its hits are the view's range marks
// ([FindMarks]); the current match is selected and marked current
// (sumi's reveal with `select`), a third of the way down unless it shows
// clear of the bar, and it stays selected when the bar closes. An edit or
// a re-read looks again from its first changed line. The phone has no
// slot, so no find.

/// A code view's find, for the state of a view with a [FindSlot] above it
/// (none on the phone): [findIn] is the view's controller, which it reads
/// and selects in, and [findFrame] wraps the view in the bar.
mixin CodeFind<T extends StatefulWidget> on FindInSlot<T> {
  late LaterFind _later;
  SlicedFind? _sliced;
  FindMarks? _marks;
  List<MarkSource> _markList = const [];
  int _shownAsk = -1;

  /// The view's controller, the find's text and selection.
  CodeTextController get findIn;

  /// Whether the text starts below the bar, for a match at the very top
  /// that no scroll takes out from under it; until the bar closes.
  final ValueNotifier<bool> roomAbove = ValueNotifier(false);

  /// The find's marks for `CodeText.marks`: one list while the view
  /// lives, so a rebuild subscribes nothing again.
  List<MarkSource> get findMarks => _markList;

  @override
  LaterFind makeFind() {
    final f = _later = LaterFind();
    final sliced = _sliced = SlicedFind(
      f,
      key: (_, line, start) => '$line:$start',
      start: _fromCaret,
    );
    final marks = _marks = FindMarks(sliced, () => findIn.document);
    _markList = [marks];
    return f;
  }

  /// The current hit among those [found]: the first that ends after the
  /// selection's start; past the last, the first, or with more past the
  /// ceiling the last kept, the nearest known (the editor's rule).
  int _fromCaret(Found found) {
    final hits = found.hits;
    final doc = findIn.document;
    final at = findIn.selection.primary.start;
    final line = doc.lineAt(at);
    final column = at - doc.lineStart(line);
    var (lo, hi) = (0, hits.length);
    while (lo < hi) {
      final mid = (lo + hi) >> 1;
      final s = hits.segment(mid);
      if (s < line || s == line && hits.end(mid) <= column) {
        lo = mid + 1;
      } else {
        hi = mid;
      }
    }
    if (lo < hits.length) return lo;
    return found.more ? hits.length - 1 : 0;
  }

  @override
  void findChanged() {
    final f = find!;
    final sliced = _sliced!;
    final q = f.query;
    if (q == null) {
      roomAbove.value = false;
      _shownAsk = f.asked;
      return;
    }
    if (q != sliced.query.typed) {
      sliced.look(DocHaystack(findIn.document), Query(q));
    }
    _showCurrent();
  }

  /// The view's text changed from [firstLine] on (an edit, a re-read):
  /// the hits before it stand and the rest are looked for again; null
  /// looks through it all (another text).
  void findTextChanged(int? firstLine) {
    final sliced = _sliced;
    if (sliced == null || find?.query == null) return;
    sliced.refresh(DocHaystack(findIn.document), from: firstLine);
  }

  /// Once the matches are in, an ask's (the text typed, a step) becomes
  /// the selection, marked current, and comes into view clear of the bar.
  void _showCurrent() {
    final f = _later;
    if (f.looking || f.asked == _shownAsk) return;
    _shownAsk = f.asked;
    final hit = _sliced!.current;
    if (hit == null) return;
    final start = findIn.document.lineStart(hit.segment);
    final shown = findIn.reveal(
      CodeRange(start + hit.start, start + hit.end),
      select: true,
      clearOf: _barCover(),
    );
    if (shown == Revealed.needsRoom) roomAbove.value = true;
  }

  /// What the bar covers of the view, in its coordinates: its top right.
  Rect? _barCover() {
    if (roomAbove.value) return null;
    final size = context.size;
    if (size == null) return null;
    final right = size.width - NushiTheme.gutter;
    return Rect.fromLTRB(right - FindBar.width, 0, right, findBarCover);
  }

  /// [view] under the bar while the find is open, ⌘F in it opening it.
  Widget findFrame(Widget view) {
    final f = find;
    if (f == null) return view;
    return FindFrame(
      find: f,
      child: CallbackShortcuts(bindings: {findKey: f.open}, child: view),
    );
  }

  @override
  void dispose() {
    // A search still going would tell the find, disposed by the slot's
    // mixin after this.
    _sliced?.cancel();
    _marks?.dispose();
    roomAbove.dispose();
    super.dispose();
  }
}
