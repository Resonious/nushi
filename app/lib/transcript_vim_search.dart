part of 'transcript_vim.dart';

/// Where the mode's search through the chat's find bar is.
class _Search {
  /// The find's listener while `/`'s bar has the focus, to take it off
  /// again; null otherwise.
  VoidCallback? watch;

  /// The cursor goes to the find's current match once the transcript
  /// shows it: after ⏎ in `/`'s bar, `n`, `N` and `*`, until another key.
  bool landing = false;

  /// Where the landing looks from: once the find's matches are laid out,
  /// it goes on to the `count`th match after (or before) that place,
  /// and the cursor lands there.
  Seek? from;

  /// Whether `/`'s bar has the focus.
  bool get open => watch != null;

  /// Lets go of a landing still due: another key, or a click.
  void drop() {
    landing = false;
    from = null;
  }
}

/// Where a search's landing looks from: the place (the cursor, or `*`'s
/// word's start), which way (`by` 1 down the text, -1 up) and how many
/// matches on.
typedef Seek = ({TranscriptCursor at, int by, int count});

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
  /// the cursor goes to the first match after it, round to the first (the
  /// bar stays, for `n` and `N`), or with nothing typed the bar closes;
  /// with Esc or × the cursor is brought back into view where it was.
  void _searchEnded({required bool found}) {
    _endSearch();
    _focus?.requestFocus();
    final find = chat.find;
    if (found && find.looking) {
      _land(1);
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

  /// `n` ([by] 1, down the text) and `N` (-1): the [count]th match after
  /// or before the cursor, round past either end, and the cursor on it.
  /// With no match to go to the pill flashes.
  void _searchStep(int by, {int count = 1}) {
    final find = chat.find;
    if (find.query == null || !find.canStep) return _flash(VimHint.nothing);
    _land(by, count: count);
  }

  /// A landing on the [count]th match after the cursor ([by] 1) or before
  /// it (-1), once the find's matches are laid out ([_landOn]).
  void _land(int by, {int count = 1}) {
    final w = _walk();
    final at = w == null ? null : _spot(w);
    _seek
      ..landing = true
      ..from = w == null || at == null
          ? null
          : (at: TranscriptCursor.at(w, at), by: by, count: count);
    chat.find.step(0);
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
      ..from = (at: TranscriptCursor.at(w, word.from), by: 1, count: 1);
    chat.find
      ..query = spanText(w, word)
      ..step(0);
  }

  /// [mark], the find's current match, was brought into view; [marks]
  /// are all of the find's as laid out. With a landing due, the cursor
  /// goes to its first character; one looking from a place ([Seek]) goes
  /// on first to the match it counts to from there.
  void _landOn(TextMark mark, List<TextMark> marks) {
    final w = _walk();
    if (w == null) return;
    final find = chat.find;
    if (_seek.from case final from?) {
      _seek.from = null;
      final to = _counted(w, from, marks);
      // The step shows that match, which lands as this one would.
      if (to != null && to != find.at) return find.step(to - find.at);
    }
    _seek.landing = false;
    final to = hitSpot(w, mark);
    if (to == null) return;
    _x = null;
    _place(w, to);
  }

  /// The index among the find's hits of the `count`th match from
  /// [from]'s place its way, round past either end to the first (or the
  /// last) hit, a match above what's loaded too; null with no hits.
  int? _counted(TranscriptWalk w, Seek from, List<TextMark> marks) {
    final hits = chat.find.hits;
    final at = from.at.spotIn(w);
    if (hits.isEmpty || at == null) return null;
    final i = hitNear(w, at, marks, by: from.by);
    final near = i == null ? -1 : hits.indexOf(marks[i].key);
    final first = near >= 0 ? near : (from.by > 0 ? 0 : hits.length - 1);
    return (first + from.by * (from.count - 1)) % hits.length;
  }
}
