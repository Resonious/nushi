import 'dart:math';

import 'package:find/find.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

import 'package:nushi/controls/transcript_find.dart';
import 'package:nushi/editor/editor_haystack.dart';
import 'package:nushi/editor/editor_sight.dart';
import 'package:nushi/editor/later_find.dart';
import 'package:nushi/editor/whitespace_marks.dart' show EditorLines;
import 'package:re_editor/re_editor.dart';

part 'editor_find_bar.dart';

/// ⌘F in the preview's editor (ADR 0096), in the [FindBar] the transcript
/// has. Nushi finds, not re_editor (ADR 0152): packages/find's search
/// looks through the editor's lines ([EditorHaystack]) a slice at a time
/// between frames ([SlicedFind]), keeping at most 10,000 hits, and the
/// lines in sight find their own, which the editor paints as its find's
/// matches ([marking]); re_editor's own search is never given a pattern.
/// The current match is the editor's selection, set here from the caret
/// on, so it stays selected when the bar closes and the editor takes the
/// focus back. Only the bar's field takes the keys while it's open:
/// nothing typed there reaches the file.
class EditorFind extends Find with LaterHits {
  new(
    this.editor,
    this.editorFocus, {
    required EditorLines lines,
    required ScrollController down,
  }) : sight = EditorSight(lines: lines, down: down) {
    addListener(_changed);
    editor.addListener(_edited);
  }

  /// What of the text is in sight: the editor is built again as it
  /// leaves the matches painted.
  final EditorSight sight;

  /// The editor's text.
  final CodeLineEditingController editor;

  /// The editor's focus, which re_editor asks for as its find closes.
  final FocusNode editorFocus;

  late final _sliced = SlicedFind(
    this,
    key: (_, line, start) => '$line:$start',
    start: _fromCaret,
  );

  /// What the editor is given as its find: the matches in sight, less the
  /// one that's selected.
  late final CodeFindController marking = _Marking(this);

  /// The matches the editor was last given to paint.
  @visibleForTesting
  List<CodeLineSelection> get painted =>
      (marking as _Marking)._given ?? const [];

  /// Whether the text starts below the bar, for a match at the very top
  /// that no scroll takes out from under it; until the bar closes.
  final ValueNotifier<bool> roomAbove = ValueNotifier(false);

  /// Brings the current match into view for an ask ([asked]): the bar's,
  /// which knows where it covers the text.
  void Function(SegmentHit hit, int asked)? onReveal;

  /// The current match, as the editor's lines have it.
  CodeLineSelection? get match => switch (_sliced.current) {
    final hit? => _selectionOf(hit),
    null => null,
  };

  EditorHaystack? _lines;
  int _selected = 0; // the last ask whose match was selected

  /// The editor's lines as a haystack, its table made again only once
  /// the text has changed.
  EditorHaystack get haystack {
    final lines = editor.codeLines;
    if (_lines case final h? when identical(h.lines, lines)) return h;
    return _lines = EditorHaystack(lines);
  }

  static CodeLineSelection _selectionOf(SegmentHit hit) => CodeLineSelection(
    baseIndex: hit.segment,
    baseOffset: hit.start,
    extentIndex: hit.segment,
    extentOffset: hit.end,
  );

  @override
  void open() {
    // Non-null while the bar is open: re_editor gives the editor the
    // focus when its find has no value.
    marking.value ??= const CodeFindValue.empty();
    super.open();
  }

  /// The bar's text changed: looked for anew, and the lines in sight
  /// painted again; the match asked for selected.
  void _changed() {
    final q = query;
    if (q == null) return;
    if (q != _sliced.query.typed) {
      _sliced.look(haystack, Query(q));
      (marking as _Marking).redraw();
    }
    _select();
  }

  /// Once the matches are in, an ask's (the text typed, a step) becomes
  /// the editor's selection and comes into view: once an ask, by Nushi
  /// alone (re_editor's find has no current match to move them to).
  void _select() {
    if (query == null || looking || asked == _selected) return;
    _selected = asked;
    final hit = _sliced.current;
    if (hit == null) return;
    editor.selection = _selectionOf(hit);
    onReveal?.call(hit, asked);
  }

  /// The current hit among those [found]: the first that ends after the
  /// selection's start; past the last, the first, or with more past the
  /// ceiling the last kept, the nearest known.
  int _fromCaret(Found found) {
    final hits = found.hits;
    final s = editor.selection;
    var (lo, hi) = (0, hits.length);
    while (lo < hi) {
      final mid = (lo + hi) >> 1;
      final line = hits.segment(mid);
      if (line < s.startIndex ||
          line == s.startIndex && hits.end(mid) <= s.startOffset) {
        lo = mid + 1;
      } else {
        hi = mid;
      }
    }
    if (lo < hits.length) return lo;
    return found.more ? hits.length - 1 : 0;
  }

  /// The text changed (not only the selection) while there's a query:
  /// the hits before the first segment the edit touched stand, the rest
  /// are looked for again.
  void _edited() {
    if (query == null || _sliced.query.isEmpty) return;
    final was = _sliced.haystack;
    final now = haystack;
    if (was is! EditorHaystack || identical(was.lines, now.lines)) return;
    _sliced.refresh(now, from: now.changedFrom(was));
  }

  /// The editor takes the focus back from the bar's field (re_editor gives
  /// it the focus as its find closes). × closes it with the focus anywhere,
  /// or nowhere (a click outside a text field unfocuses it): it stays as it
  /// was, so what's typed next doesn't edit the file.
  @override
  void close() {
    final from = FocusManager.instance.primaryFocus;
    _sliced.cancel();
    marking.value = null;
    if (from != null && from != focus) {
      // Taken back from the editor first, for a scope's focus (nothing's)
      // that would otherwise go to the editor it last had.
      editorFocus.unfocus();
      from.requestFocus();
    }
    roomAbove.value = false;
    super.close();
  }

  @override
  void dispose() {
    _sliced.cancel();
    removeListener(_changed);
    editor.removeListener(_edited);
    marking.dispose();
    roomAbove.dispose();
    sight.dispose();
    super.dispose();
  }
}

/// The find the editor is given: re_editor draws its matches with its own
/// highlight painter, the only way it has to paint under its text. They
/// are the matches the lines in [EditorSight]'s window find with Nushi's
/// query, but for the one the selection is on, which shows as the
/// selection (the current match, in the transcript's colors). Its own
/// search never runs: that runs only for a pattern in its find input,
/// which is never given one, and it has no current match, so re_editor
/// never moves the selection or the scroll for it.
class _Marking extends ValueNotifier<CodeFindValue?>
    implements CodeFindController {
  new(this._find) : super(null);

  final EditorFind _find;
  List<CodeLineSelection>? _given;

  /// The query changed: the editor asks for the matches again. Never
  /// while closed, when a find told with no value gives the editor the
  /// focus.
  void redraw() {
    if (value != null) notifyListeners();
  }

  @override
  List<CodeLineSelection>? get allMatchSelections => _given = _inSight();

  List<CodeLineSelection>? _inSight() {
    final f = _find;
    final q = f._sliced.query;
    if (f.query == null || q.isEmpty) {
      f.sight.forget();
      return null;
    }
    final lines = f.haystack;
    final window = f.sight.take();
    final s = f.editor.selection;
    // Around a long line's cut, room for a match across its edge: a
    // letter takes two code units at most, and folds to one letter.
    final room = 2 * q.typed.length;
    final shown = <CodeLineSelection>[];
    final last = min(window.last, lines.length - 1);
    for (var i = max(0, window.first); i <= last; i++) {
      final text = lines.textOf(i);
      final range = f.sight.paints(window, i, text.length);
      if (range == null) continue;
      final from = max(0, range.start - room);
      final to = min(text.length, range.end + room);
      final part = from == 0 && to == text.length
          ? text
          : text.substring(from, to);
      for (final (a, b) in q.hitsIn(part)) {
        final (start, end) = (a + from, b + from);
        if (end < range.start || start > range.end) continue;
        if (s.startIndex == i &&
            s.endIndex == i &&
            s.startOffset == start &&
            s.endOffset == end) {
          continue;
        }
        shown.add(
          CodeLineSelection(
            baseIndex: i,
            baseOffset: start,
            extentIndex: i,
            extentOffset: end,
          ),
        );
      }
    }
    return shown;
  }

  /// re_editor would move the selection and the scroll to it on every
  /// change of the find: Nushi moves them ([EditorFind]), once an ask.
  @override
  CodeLineSelection? get currentMatchSelection => null;

  /// Never typed in: re_editor would look for what it holds.
  @override
  final TextEditingController findInputController = TextEditingController();
  @override
  final TextEditingController replaceInputController = TextEditingController();
  @override
  final FocusNode findInputFocusNode = FocusNode(debugLabel: 'unused find');
  @override
  final FocusNode replaceInputFocusNode = FocusNode(
    debugLabel: 'unused replace',
  );

  // re_editor's find keys are off (the editor's `_EditorKeys`): what they
  // would do goes to Nushi's find, or nowhere.
  @override
  void findMode() => _find.open();
  @override
  void replaceMode() {}
  @override
  void focusOnFindInput() {}
  @override
  void focusOnReplaceInput() {}
  @override
  void toggleMode() {}
  @override
  void close() => _find.close();
  @override
  void toggleRegex() {}
  @override
  void toggleCaseSensitive() {}
  @override
  void previousMatch() => _find.step(-1);
  @override
  void nextMatch() => _find.step(1);
  @override
  void replaceMatch() {}
  @override
  void replaceAllMatches() {}
  @override
  CodeLineSelection? convertMatchToSelection(CodeLineSelection match) => match;

  @override
  void dispose() {
    findInputController.dispose();
    replaceInputController.dispose();
    findInputFocusNode.dispose();
    replaceInputFocusNode.dispose();
    super.dispose();
  }
}
