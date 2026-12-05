part of 'transcript_vim.dart';

/// What the mode's keys do: motions, Visual mode's changes, text objects
/// and leaving to the box.
extension _Moves on TranscriptVim {
  /// Moves the cursor by [motion], [count] times or until it stops
  /// moving; with [bottom] (`G`) the view is held at the transcript's
  /// bottom. Without [bell] (a motion to a place, as `0`, `$` and `gg`,
  /// which Vim doesn't beep for when already there) one that didn't move
  /// doesn't flash the pill.
  void _go(
    Spot Function(Texts, Spot) motion, {
    int count = 1,
    bool bottom = false,
    bool bell = true,
  }) {
    final w = _walk();
    final from = w == null ? null : _spot(w);
    if (w == null || from == null) return;
    _x = null;
    var to = from;
    for (var i = 0; i < count; i++) {
      final next = motion(w, to);
      if (next == to) break;
      to = next;
    }
    _place(w, to, from: bell ? from : null);
    if (bottom && follower.scroll.hasClients) {
      follower.hold(follower.scroll.position.maxScrollExtent);
    }
  }

  /// `j` and `k`: [count] screen lines, at the column kept while they
  /// repeat, or as far as there are lines.
  void _line({required bool down, int count = 1}) {
    final w = _walk();
    final from = w == null ? null : _spot(w);
    if (w == null || from == null) return;
    final x = _x ??= glyphAt(w, from).left + 2;
    var to = from;
    for (var i = 0; i < count; i++) {
      final next = lineBy(w, to, glyph: glyphAt(w, to), x: x, down: down);
      if (next == to) break;
      to = next;
    }
    _place(w, to, from: from);
  }

  /// `f`, `t`, `F` and `T` ([find], kept for `;` and `,`), and with
  /// [again] their repeats: the [count]th character on the line; with
  /// fewer there no move, and the pill flashes. A `t` found right next to
  /// the cursor stays, as Vim's, without the flash.
  void _find(LineFind find, {int count = 1, bool again = false}) {
    if (!again) _lastFind = find;
    final w = _walk();
    final from = w == null ? null : _spot(w);
    if (w == null || from == null) return;
    final to = findOnLine(w, from, find, count: count, again: again);
    if (to == null) return _flash(VimHint.nothing);
    _x = null;
    _place(w, to);
  }

  /// ⌃D and ⌃U: half a view, the view moving with the cursor; with
  /// [whole] (⌃F ⌃B, PageDown PageUp), [count] views less two lines, as
  /// Vim keeps two lines of the last in sight.
  void _page({required bool down, bool whole = false, int count = 1}) {
    final w = _walk();
    final from = w == null ? null : _spot(w);
    final l = layout();
    if (w == null || from == null || l == null) return;
    final glyph = glyphAt(w, from);
    final x = _x ??= glyph.left + 2;
    final height = viewOf(l.column).height;
    final step = whole
        ? max(glyph.height, height - 2 * glyph.height) * count
        : height / 2;
    final by = step * (down ? 1 : -1);
    final to = pageBy(w, from, glyph: glyph, x: x, by: by);
    if (follower.scroll.hasClients) {
      final p = follower.scroll.position;
      p.jumpTo((p.pixels + by).clamp(p.minScrollExtent, p.maxScrollExtent));
    }
    _place(w, to, from: from);
  }

  /// The cursor put at [to]: shown, the follower held so the view stays,
  /// the selection sent in Visual. A motion that didn't move from [from]
  /// flashes the pill.
  void _place(TranscriptWalk w, Spot to, {Spot? from}) {
    follower.hold();
    _cursor = TranscriptCursor.at(w, to);
    reveal(w, to);
    follower.hold();
    if (_visual) _select(w);
    if (to == from) _flash(VimHint.nothing);
    _changed();
  }

  /// `v` and `V`: into Visual mode [to], the anchor where the cursor is;
  /// from the other Visual mode, the same selection the other way; from
  /// [to] itself, back to Normal.
  void _toVisual(VimMode to) {
    final w = _walk();
    final at = w == null ? null : _spot(w);
    if (w == null || at == null) return;
    if (_mode == to) return _toNormal();
    if (!_visual) _anchor = TranscriptCursor.at(w, at);
    _cursor = TranscriptCursor.at(w, at);
    _mode = to;
    follower.hold();
    _select(w);
    _changed();
  }

  /// Back to Normal, the selection gone, the cursor where it was.
  void _toNormal() {
    _clear();
    _mode = VimMode.normal;
    _changed();
  }

  /// `o`: the cursor and the anchor swap ends.
  void _swap() {
    final w = _walk();
    if (w == null) return;
    final was = _cursor;
    _cursor = _anchor;
    _anchor = was;
    if (_cursor?.spotIn(w) case final at?) _place(w, at);
  }

  /// `i` and `a` ([inner]) then [key] (`iw`, `a(`): Visual on the text
  /// object at the cursor; none there flashes the pill.
  void _object(String key, {required bool inner}) {
    final w = _walk();
    final at = w == null ? null : _spot(w);
    if (w == null || at == null) return;
    final span = textObject(w, at, key, inner: inner);
    if (span == null) return _flash(VimHint.nothing);
    _anchor = TranscriptCursor.at(w, span.from);
    _mode = VimMode.visual;
    _place(w, span.to);
  }

  /// The cursor in [w]; in Normal, after the view scrolled away from it,
  /// moved onto the nearest line wholly in view, at its column.
  Spot? _spot(TranscriptWalk w) {
    final s = _cursor?.spotIn(w);
    final l = layout();
    if (s == null || l == null || _mode != VimMode.normal) return s;
    return intoView(w, s, viewOf(l.column), x: _x);
  }
}
