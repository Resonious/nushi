part of 'transcript_vim.dart';

/// What the mode's keys do: motions, Visual mode's changes, text objects
/// and leaving to the box.
extension _Moves on TranscriptVim {
  /// What [k] does now: after a pending `g`, `i` or `a`, its second key;
  /// else by the mode. A key with no meaning here flashes a hint.
  void _press(VimKey k) {
    final pending = _pending;
    _pending = null;
    if (pending == VimKey.g) {
      return k == VimKey.g ? _go(first) : _flash(VimHint.write);
    }
    if (pending != null) {
      return switch (k) {
        VimKey.word => _object(pending == VimKey.inner ? innerWord : aWord),
        VimKey.block => _object(block),
        _ => _flash(VimHint.write),
      };
    }
    switch (k) {
      case VimKey.left:
        _go(left);
      case VimKey.right:
        _go(right);
      case VimKey.down || VimKey.up:
        _line(down: k == VimKey.down);
      case VimKey.word:
        _go(wordForward);
      case VimKey.wordBack:
        _go(wordBack);
      case VimKey.wordEnd:
        _go(wordEnd);
      case VimKey.lineStart:
        _go(lineStart);
      case VimKey.lineEnd:
        _go(lineEnd);
      case VimKey.blockStart:
        _go(blockStart);
      case VimKey.blockEnd:
        _go(blockEnd);
      case VimKey.halfDown || VimKey.halfUp:
        _page(down: k == VimKey.halfDown);
      case VimKey.last:
        _go(last, bottom: true);
      case VimKey.g:
        _pending = k;
      case VimKey.visual:
        _toVisual(VimMode.visual);
      case VimKey.visualLine:
        _toVisual(VimMode.visualLine);
      case VimKey.swap when _visual:
        _swap();
      case VimKey.inner || VimKey.around when _visual:
        _pending = k;
      case VimKey.inner || VimKey.around || VimKey.append || VimKey.insert
          when !_visual:
        leave(toBox: true);
      case VimKey.escape when _visual:
        _toNormal();
      case VimKey.yank || VimKey.copy when _visual:
        _yank();
      case VimKey.reply when _visual:
        _reply();
      case VimKey.side when _visual:
        _side();
      case VimKey.count:
        _flash(_questionWaits ? VimHint.question : VimHint.noCounts);
      case _:
        _flash(VimHint.write);
    }
  }

  /// Moves the cursor by [motion]; with [bottom] (`G`) the view is held
  /// at the transcript's bottom.
  void _go(Spot Function(Texts, Spot) motion, {bool bottom = false}) {
    final w = _walk();
    final from = w == null ? null : _spot(w);
    if (w == null || from == null) return;
    _x = null;
    _place(w, motion(w, from), from: from);
    if (bottom && follower.scroll.hasClients) {
      follower.hold(follower.scroll.position.maxScrollExtent);
    }
  }

  /// `j` and `k`: a screen line, at the column kept while they repeat.
  void _line({required bool down}) {
    final w = _walk();
    final from = w == null ? null : _spot(w);
    if (w == null || from == null) return;
    final glyph = glyphAt(w, from);
    final x = _x ??= glyph.left + 2;
    _place(
      w,
      lineBy(w, from, glyph: glyph, x: x, down: down),
      from: from,
    );
  }

  /// ⌃D and ⌃U: half a view, the view moving with the cursor.
  void _page({required bool down}) {
    final w = _walk();
    final from = w == null ? null : _spot(w);
    final l = layout();
    if (w == null || from == null || l == null) return;
    final glyph = glyphAt(w, from);
    final x = _x ??= glyph.left + 2;
    final by = viewOf(l.column).height / 2 * (down ? 1 : -1);
    final to = pageBy(w, from, glyph: glyph, x: x, by: by);
    if (follower.scroll.hasClients) {
      final p = follower.scroll.position;
      p.jumpTo((p.pixels + by).clamp(p.minScrollExtent, p.maxScrollExtent));
    }
    _place(w, to, from: from);
  }

  /// The cursor put at [to]: shown, the follower held so the view stays,
  /// the selection sent in Visual. A motion that didn't move from [from]
  /// flashes the hints.
  void _place(TranscriptWalk w, Spot to, {Spot? from}) {
    follower.hold();
    _cursor = TranscriptCursor.at(w, to);
    reveal(w, to);
    follower.hold();
    if (_visual) _select(w);
    if (to == from) _flash(VimHint.edge);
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

  /// `iw`, `aw`, `ip`, `ap`: Visual on the text object at the cursor.
  void _object(Span Function(Texts, Spot) of) {
    final w = _walk();
    final at = w == null ? null : _spot(w);
    if (w == null || at == null) return;
    final span = of(w, at);
    _anchor = TranscriptCursor.at(w, span.from);
    _mode = VimMode.visual;
    _place(w, span.to);
  }

  /// Whether a question card waits for its answer: the newest prompt
  /// still waiting is a question. Looked for from the newest item back,
  /// only while the chat waits on the user, so the look stops near the
  /// end, at that prompt.
  bool get _questionWaits {
    if (!chat.waiting) return false;
    final newest = chat.items.reversed.followedBy(chat.asksBefore.reversed);
    for (final it in newest) {
      if (it.status != 'pending') continue;
      if (it.kind == ItemKind.ITEM_KIND_QUESTION) return true;
      if (it.kind == ItemKind.ITEM_KIND_PERMISSION) return false;
    }
    return false;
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

/// Whether [k] acts again while held.
bool _repeats(VimKey k) => switch (k) {
  VimKey.left ||
  VimKey.right ||
  VimKey.down ||
  VimKey.up ||
  VimKey.word ||
  VimKey.wordBack ||
  VimKey.wordEnd ||
  VimKey.blockStart ||
  VimKey.blockEnd ||
  VimKey.halfDown ||
  VimKey.halfUp => true,
  _ => false,
};
