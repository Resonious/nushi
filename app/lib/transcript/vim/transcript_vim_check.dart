part of 'transcript_vim.dart';

/// Visual mode's frame check: Flutter's selection keeps stale points when
/// a layout above shifts or a selected paragraph's text changes, so after
/// each frame the selection is sent again if what it was sent from moved.
extension _Check on TranscriptVim {
  /// Checks the selection after each frame while Visual is on: after
  /// the frame, then once the selection has taken in what the frame
  /// laid out (a post-frame callback alone runs before it does).
  void _watch() {
    if (_watching || !_visual || _gone) return;
    _watching = true;
    SchedulerBinding.instance.addPostFrameCallback((_) {
      _watching = false;
      if (!_visual || _gone) return;
      scheduleMicrotask(_check);
      _watch();
    });
  }

  /// Sends the selection again when its ends moved or their entries'
  /// text changed; waits while both are off screen (the next motion
  /// shows the cursor) or a pointer is down.
  void _check() {
    if (!_visual || _gone || pressing) return;
    final w = _walk();
    final l = layout();
    final ends = w == null ? null : _ends(w);
    if (w == null || l == null || ends == null) return;
    final (anchor, cursor) = ends;
    if (SentSelection.of(w, anchor, cursor) == _sent) return;
    _paint.value++;
    final view = viewOf(l.column);
    if (!shows(w, cursor, view) && !shows(w, anchor, view)) return;
    _resent++;
    _select(w);
  }
}
