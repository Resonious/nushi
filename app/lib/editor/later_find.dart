import 'package:find/find.dart';

import 'package:nushi/controls/transcript_find.dart';
import 'package:nushi/preview/preview_find.dart';

// ⌘F in a long text (a read-only source of megabytes, a CSV's every
// cell) without holding the UI thread: the view's find looks through its
// text with packages/find's Search (ADR 0152), a slice at a time, the
// rest after the frames and keys waiting, a later query dropping an
// earlier one's search unfinished; it keeps at most findCeiling matches,
// packed, and the bar says when there are more. What's in sight finds its
// own matches, all of them, with the same Query.

/// Where a step past the matches a [LaterFind] keeps goes on to look.
enum Beyond {
  /// On from the last one kept, which has more after it.
  after,

  /// Round to the top, from the last match of all.
  top,

  /// Back from the first one kept, which has more before it.
  before,

  /// Round to the end, from the first match of all.
  end,
}

/// A preview's find whose matches come a moment after its query, from a
/// [SlicedFind] ([LaterHits]).
class LaterFind extends PreviewFind with LaterHits;

/// A find whose matches come a moment after its query, from a
/// [SlicedFind]: the bar keeps the last count till they come, a ⏎
/// pressed meanwhile is taken once they have, and past [findCeiling] the
/// count says "10,000+". It keeps at most [findCeiling] matches at a time:
/// a step past them asks its view to look on ([onBeyond]) and goes on
/// into what that finds, so ⏎ and ⇧⏎ still reach every match. A
/// preview's ([LaterFind]) and the file editor's (`EditorFind`).
mixin LaterHits on Find {
  bool _looking = false;
  bool _more = false;
  int _base = 0;
  int _steps = 0;
  bool _ask = false;

  /// Looks on past the matches kept, the way given, and hands what it
  /// finds to [took]; null: a step goes round the matches kept.
  void Function(Beyond way)? onBeyond;

  /// Whether the matches for the query are still being looked for.
  bool get looking => _looking;

  /// How many matches come before the first one kept.
  int get base => _base;

  /// Whether there are matches after the last one kept.
  bool get more => _more;

  /// A search for the query has started: what the last one found past
  /// the ceiling isn't carried over to its count meanwhile.
  void look() {
    _looking = true;
    _more = _ask = false;
    _steps = _base = 0;
  }

  /// The search found [hits], the one at [at] current, [base] matches
  /// before them and [more] after.
  void took(List<String> hits, int at, {required bool more, int base = 0}) {
    _looking = false;
    _more = more;
    _base = base;
    final steps = _steps;
    final ask = _ask || steps != 0;
    _steps = 0;
    _ask = false;
    final n = hits.length;
    final to = at + steps;
    if (n == 0 || (to >= 0 && to < n)) return foundAt(hits, to, ask: ask);
    // The steps taken meanwhile go past these too.
    final edge = to < 0 ? 0 : n - 1;
    foundAt(hits, edge);
    step(to - edge);
  }

  /// The last query's count while it looks, nothing before the first:
  /// never "None" for a query not looked for yet. Past the ceiling, the
  /// count from the top and how many there are at least.
  @override
  String get count {
    if (_looking && hits.isEmpty) return '';
    if ((query ?? '').isEmpty || hits.isEmpty || (!_more && _base == 0)) {
      return super.count;
    }
    return countWords(
      typed: true,
      number: _base + order.number(at, hits.length),
      total: _base + hits.length,
      more: _more,
    );
  }

  @override
  void step(int by) {
    if (_looking) {
      _steps += by;
      return;
    }
    final n = hits.length;
    final to = at + by;
    final beyond = onBeyond;
    if (n == 0 || (to >= 0 && to < n) || (!_more && _base == 0)) {
      return super.step(by);
    }
    if (beyond == null) return super.step(by);
    _looking = _ask = true;
    if (to >= n) {
      _steps = to - n;
      beyond(_more ? Beyond.after : Beyond.top);
    } else {
      _steps = to + 1;
      beyond(_base > 0 ? Beyond.before : Beyond.end);
    }
  }

  @override
  void close() {
    _looking = _more = _ask = false;
    _base = _steps = 0;
    super.close();
  }
}

/// A hit a [SlicedFind] keeps: its segment and its characters there.
typedef SegmentHit = ({int segment, int start, int end});

/// A view's [LaterHits] find fed by a [Search] of the view's
/// [Haystack]: the query, the hits kept, the current one, and the look
/// past them that a step beyond them asks for ([LaterHits.onBeyond]).
/// [key] names a hit for the find's string hits; [start], given, picks
/// the current hit among those a search found.
class SlicedFind {
  new(this.find, {required this.key, this.start}) {
    find.onBeyond = _beyond;
  }

  /// The find it tells.
  final LaterHits find;

  /// Which of the hits a search found is current once it ends; null: the
  /// one current before if it's still a hit, else where the find reads
  /// from.
  final int Function(Found found)? start;

  /// A hit's key among the find's hits, by the haystack it was found
  /// in, its segment and its start.
  final String Function(Haystack haystack, int segment, int start) key;

  /// Keys for [hits], found in [haystack]: each made when read, from the
  /// haystack they came from, whatever the view holds by then.
  List<String> _keys(Haystack haystack, PackedHits hits) =>
      hits.keys((segment, start) => key(haystack, segment, start));

  final _search = Search();
  PackedHits _hits = PackedHits();
  Query _query = Query('');
  Haystack? _haystack;

  /// What it looks for: the last query asked.
  Query get query => _query;

  /// The hits kept.
  PackedHits get hits => _hits;

  /// What the last search looked in; null before one, or while it waits
  /// for its haystack.
  Haystack? get haystack => _haystack;

  /// Looks for [query] in [haystack] anew, and tells the bar once the
  /// search ends; the current hit stays if it's still one. A haystack not
  /// ready yet (null; a table still being read) keeps the bar looking
  /// until it's asked again with one. [fromEnd] starts at the last match
  /// of all, as a step up into the haystack from the one after it does.
  void look(Haystack? haystack, Query query, {bool fromEnd = false}) {
    _query = query;
    _haystack = haystack;
    if (query.isEmpty) {
      _search.cancel();
      _hits = PackedHits();
      find.took(const [], 0, more: false);
      return;
    }
    find.look();
    if (haystack == null) return _search.cancel();
    if (fromEnd) return _beyond(Beyond.end);
    _search.start(haystack, query, done: (found) => _took(haystack, found));
  }

  /// The haystack changed from segment [from] on (null: nowhere, though
  /// it's another): the hits before it stand and the rest are looked for
  /// again, as long as the hits kept are the first ones and no search is
  /// under way; else it all is.
  void refresh(Haystack haystack, {required int? from}) {
    if (_query.isEmpty || from == null && !find.looking) {
      _haystack = haystack;
      return;
    }
    if (from == null || find.looking || find.base != 0) {
      return look(haystack, _query);
    }
    final kept = _hits.before(from);
    _haystack = haystack;
    find.look();
    _search.resume(
      haystack,
      _query,
      kept: kept,
      from: from,
      done: (found) => _took(haystack, found),
    );
  }

  /// A search of [haystack] from the top ended with [found].
  void _took(Haystack haystack, Found found) {
    final was = current;
    final hits = _hits = found.hits;
    final i =
        start?.call(found) ??
        (was == null ? -1 : hits.indexOf(was.segment, was.start));
    find.took(
      _keys(haystack, hits),
      i >= 0 ? i : find.order.start(hits.length),
      more: found.more,
    );
  }

  /// Looks on past the hits kept, [way], for a step that went past them;
  /// the find takes what it finds and steps into it.
  void _beyond(Beyond way) {
    final haystack = _haystack;
    if (haystack == null) return;
    final kept = _hits;
    final last = kept.length - 1;
    switch (way) {
      case Beyond.after || Beyond.top:
        _search.start(
          haystack,
          _query,
          from: way == Beyond.after && last >= 0
              ? (segment: kept.segment(last), start: kept.start(last))
              : null,
          done: (found) {
            _hits = found.hits;
            final base = way == Beyond.after ? find.base + kept.length : 0;
            find.took(_keys(haystack, _hits), 0, more: found.more, base: base);
          },
        );
      case Beyond.before || Beyond.end:
        _search.start(
          haystack,
          _query,
          order: SearchOrder.backward,
          from: way == Beyond.before && last >= 0
              ? (segment: kept.segment(0), start: kept.start(0))
              : null,
          done: (found) {
            _hits = found.hits;
            find.took(
              _keys(haystack, _hits),
              _hits.length - 1,
              more: way == Beyond.before,
              base: found.earlier,
            );
          },
        );
    }
  }

  /// The current hit, if any.
  SegmentHit? get current {
    if (_hits.isEmpty) return null;
    final i = find.at.clamp(0, _hits.length - 1);
    return (
      segment: _hits.segment(i),
      start: _hits.start(i),
      end: _hits.end(i),
    );
  }

  /// Drops the search under way: its result never reaches the find (a
  /// view going away, whose find goes with it).
  void cancel() => _search.cancel();

  /// Drops the search under way and no longer looks past the hits for the
  /// find: a view going away whose find stays, for a view after it, which
  /// may have taken the find's steps past its hits already.
  void leave() {
    _search.cancel();
    if (find.onBeyond == _beyond) find.onBeyond = null;
  }
}

/// A text's lines as a [Haystack], each cut at [cut] characters (as a
/// view shows them) and charged [segmentCharge] beyond them.
class LineHaystack implements Haystack {
  new(this.lines, {required this.cut});

  /// The lines, whole.
  final List<String> lines;

  /// How many characters of a line are looked in.
  final int cut;

  @override
  int get length => lines.length;

  @override
  String textOf(int segment) {
    final line = lines[segment];
    return line.length > cut ? line.substring(0, cut) : line;
  }

  @override
  int costOf(int segment) => segmentCharge;
}
