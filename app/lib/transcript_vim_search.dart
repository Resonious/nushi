part of 'transcript_vim.dart';

/// Where the mode's search through the chat's find bar is.
class _Search {
  /// The find's listener while `/`'s bar has the focus, to take it off
  /// again; null otherwise.
  VoidCallback? watch;

  /// The cursor goes to the find's current match once the transcript
  /// shows it: after ⏎ in `/`'s bar, `n`, `N` and `*`, until another key.
  bool landing = false;

  /// `*`'s word's start: once its matches are found, the find goes on to
  /// the first after it, and the cursor lands there.
  TranscriptCursor? after;

  /// Whether `/`'s bar has the focus.
  bool get open => watch != null;

  /// Lets go of a landing still due: another key, or a click.
  void drop() {
    landing = false;
    after = null;
  }
}

/// `/`, `n`, `N` and `*` through the chat's find bar and its matcher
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
    _seek.drop();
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
  /// cursor on it. With no match to go to the pill flashes.
  void _searchStep(int by, {int count = 1}) {
    final find = chat.find;
    if (find.query == null || !find.canStep) return _flash(VimHint.nothing);
    _seek.landing = true;
    find.step(by * count);
  }

  /// `*`: the word at the cursor, or the next on its line, looked for in
  /// the find bar (opened, the focus staying here); the cursor goes to
  /// the first match after the word, round to the first.
  void _searchWord() {
    final w = _walk();
    final at = w == null ? null : _spot(w);
    if (w == null || at == null) return;
    final word = searchWord(w, at);
    if (word == null) return _flash(VimHint.nothing);
    _seek
      ..landing = true
      ..after = TranscriptCursor.at(w, word.from);
    chat.find
      ..query = spanText(w, word)
      ..step(0);
  }

  /// [mark], the find's current match, was brought into view; [marks]
  /// are all of the find's as laid out. With a landing due, the cursor
  /// goes to its first character; `*`'s first goes on to the match after
  /// its word.
  void _landOn(TextMark mark, List<TextMark> marks) {
    final w = _walk();
    if (w == null) return;
    final find = chat.find;
    if (_seek.after case final after?) {
      _seek.after = null;
      final from = after.spotIn(w);
      final i = from == null ? null : hitAfter(w, from, marks);
      final to = i == null ? -1 : find.hits.indexOf(marks[i].key);
      // The step shows that match, which lands as this one would.
      if (to >= 0 && to != find.at) return find.step(to - find.at);
    }
    _seek.landing = false;
    final to = hitSpot(w, mark);
    if (to == null) return;
    _x = null;
    _place(w, to);
  }
}
