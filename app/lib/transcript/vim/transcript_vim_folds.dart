part of 'transcript_vim.dart';

/// Vim mode's fold keys, in Normal: `zo`, `zc`, `za` and Enter.
extension _Folds on TranscriptVim {
  /// [key] on the fold at the cursor ([foldTurn]), through the fold's own
  /// state, as a click on its header sets it. The cursor stays on the
  /// header, or goes to it from what folds away, and the follower holds,
  /// so the header stays where it is on screen; the next press walks
  /// what opened. No fold there flashes the pill; one already as asked
  /// (`zo` on an open fold) does nothing, as Vim's.
  void _fold(FoldKey key) {
    final w = _walk();
    final at = w == null ? null : _spot(w);
    if (w == null || at == null) return;
    final turn = foldTurn(w, at, key);
    if (turn == null) return _flash(VimHint.nothing);
    if (turn.control.open == turn.open) return;
    turn.control.open = turn.open;
    _log.info('transcript Vim fold', {'open': '${turn.open}'});
    _x = null;
    _place(w, turn.to);
  }
}
