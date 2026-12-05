part of 'transcript_vim.dart';

/// Where the mode's search through the chat's find bar is.
class _Search {
  /// The find's listener while `/`'s bar has the focus, to take it off
  /// again; null otherwise.
  VoidCallback? watch;

  /// The cursor goes to the find's current match once the transcript
  /// shows it: after ⏎ in `/`'s bar, `n` and `N`, until another key.
  bool landing = false;

  /// Whether `/`'s bar has the focus.
  bool get open => watch != null;
}

/// `/`, `n` and `N` through the chat's find bar and its matcher
/// (ChatFind): the transcript brings the find's current match into view
/// as it does for the bar, then tells the mode ([TranscriptVim.hitShown]),
/// which puts the cursor on its first character. Visual extends to it.
extension _Searching on TranscriptVim {
  /// `/`: the find bar opens, or takes the focus back, its field focused;
  /// the mode stays on, the cursor where it is, until ⏎ (to the find's
  /// current match), Esc or × (back where it was) in the bar.
  void _openSearch() {
    final find = chat.find;
    void watch() {
      if (find.query == null) _searchEnded(found: false);
    }

    _seek.watch = watch;
    find
      ..submit = (() => _searchEnded(found: true))
      ..addListener(watch)
      ..open();
    _changed();
  }

  /// `/`'s bar gives the focus back to the transcript: with ⏎ ([found])
  /// the cursor goes to the find's current match (the bar stays, for `n`
  /// and `N`), or with nothing typed the bar closes; with Esc or × the
  /// cursor is brought back into view where it was.
  void _searchEnded({required bool found}) {
    _endSearch();
    _focus?.requestFocus();
    final find = chat.find;
    if (found && find.looking) {
      _seek.landing = true;
      find.step(0);
    } else if (found) {
      find.close();
    } else if (_walk() case final w?) {
      if (_cursor?.spotIn(w) case final at?) _place(w, at);
    }
    _changed();
  }

  /// Lets go of `/`'s bar: its ⏎ steps again and the mode stops watching
  /// it.
  void _endSearch() {
    final watch = _seek.watch;
    if (watch == null) return;
    _seek.watch = null;
    chat.find
      ..removeListener(watch)
      ..submit = null;
  }

  /// Lets go of all the search holds: as the mode ends.
  void _stopSearch() {
    _endSearch();
    _seek.landing = false;
  }

  /// Whether [now], the focus, keeps the mode on while `/`'s bar is
  /// open: its field; or the transcript, or nothing (a click outside the
  /// field lets go of its focus first: on the bar's ×, in the
  /// transcript), which are as Esc in the bar, the bar left as it is.
  bool _searchHolds(FocusNode now) {
    if (!_seek.open) return false;
    if (now == chat.find.focus) return true;
    if (now != _focus && now is! FocusScopeNode) return false;
    _searchEnded(found: false);
    return true;
  }

  /// `n` ([by] 1, down the text) and `N` (-1), [count] times: the find's
  /// next match, round past either end as the bar's arrows go, and the
  /// cursor on it. With no match to go to the hints flash.
  void _searchStep(int by, {int count = 1}) {
    final find = chat.find;
    if (find.query == null || !find.canStep) return _flash(VimHint.edge);
    _seek.landing = true;
    find.step(by * count);
  }

  /// [mark], the find's current match, was brought into view: with a
  /// landing due, the cursor goes to its first character.
  void _landOn(TextMark mark) {
    final w = _walk();
    if (w == null) return;
    _seek.landing = false;
    final to = hitSpot(w, mark);
    if (to == null) return;
    _x = null;
    _place(w, to);
  }
}
