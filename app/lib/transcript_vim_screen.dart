part of 'transcript_vim.dart';

/// The mode's keys by the view: `H` `M` `L`, `zz` `zt` `zb`, and a view
/// down or up (⌃F ⌃B on the Mac, PageDown PageUp everywhere, in `_page`).
/// Each walks the entries in view, and the cursor's.
extension _Screen on TranscriptVim {
  /// `H`, `M` and `L`: the cursor on the top, middle or bottom line in
  /// view ([at]); with `H` and `L`, the [count]th line in, but where the
  /// view goes on that way never nearer its edge than [revealRoom] lines,
  /// as Vim's `scrolloff` has it, so the view stays as the cursor is
  /// shown.
  void _viewLine(ViewLine at, {int count = 1}) {
    final w = _walk();
    final l = layout();
    final from = w == null ? null : _spot(w);
    if (w == null || l == null || from == null) return;
    final p = follower.scroll.hasClients ? follower.scroll.position : null;
    final more = switch (at) {
      _ when p == null => false,
      ViewLine.top => p.pixels > p.minScrollExtent + .5,
      ViewLine.bottom => p.pixels < p.maxScrollExtent - .5,
      ViewLine.middle => false,
    };
    final to = viewLine(
      w,
      viewOf(l.column),
      at,
      count: more ? max(count, 1 + revealRoom) : count,
    );
    if (to == null) return;
    _x = null;
    _place(w, to, from: from);
  }

  /// `zz`, `zt` and `zb`: the view scrolled until the cursor's line is at
  /// its middle, top or bottom ([at]), [revealRoom] lines in from the
  /// top or bottom as Vim's `scrolloff` keeps them (so the next `j` or
  /// `k` doesn't scroll), or as far as it goes, and held there; the
  /// cursor stays. A view that can't move flashes the pill.
  void _scrollTo(ViewLine at) {
    final w = _walk();
    final l = layout();
    final s = w == null ? null : _spot(w);
    if (w == null || l == null || s == null || !follower.scroll.hasClients) {
      return;
    }
    final view = viewOf(l.column);
    final g = glyphAt(w, s);
    final room = revealRoom * g.height;
    final by = switch (at) {
      ViewLine.top => g.top - room - view.top,
      ViewLine.middle => g.center.dy - view.center.dy,
      ViewLine.bottom => g.bottom + room - view.bottom,
    };
    final p = follower.scroll.position;
    final to = (p.pixels + by).clamp(p.minScrollExtent, p.maxScrollExtent);
    _cursor = TranscriptCursor.at(w, s);
    if ((to - p.pixels).abs() < .5) return _flash(VimHint.nothing);
    follower.hold(to);
    _changed();
  }
}
