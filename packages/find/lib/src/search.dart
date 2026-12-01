part of '../find.dart';

/// The most hits a search keeps; past it the bar counts "10,000+".
const findCeiling = 10000;

/// How many characters a slice looks through before it lets a frame in:
/// a millisecond or two, in a debug build, with hits all along.
const int sliceChars = 1 << 18;

/// What a line costs a slice beyond its characters, its break included,
/// so a slice is bounded in lines as well as characters: a text of short
/// lines (300,000 of one character) took 20 to 28 ms a key at a charge of
/// 1, its slices 87,000 lines long. Measured with
/// `test/slice_bench_test.dart` (JIT, best of 15): a line costs a slice 55
/// to 95 ns whatever its length, a character 1.4 ns with no hits to 5 ns
/// with many. At 32, a slice of empty or one-character lines (7,900 of
/// them, 0.4 to 0.75 ms) costs what one of plain text with no hits does
/// (0.37 ms) and less than one with hits (1.4 to 3.3 ms): no text costs a
/// key more than plain text does. Code's lines of 30 to 40 characters
/// read about half as far a slice.
const int segmentCharge = 32;

/// What a search looks through: segments (a file's lines, a table's
/// cells, files' texts), each a text of its own, so no hit crosses two.
abstract interface class Haystack {
  /// How many segments there are.
  int get length;

  /// Segment [segment]'s text. A search reads each once, in order, so it
  /// must come quickly, a slice's worth of them between two frames.
  String textOf(int segment);

  /// What reading segment [segment] costs beyond its characters (a line's
  /// break, a cell's separator), charged to the slice that reads it.
  int costOf(int segment);
}

/// Which way a [Search] goes.
enum SearchOrder {
  /// From the top down, or on from a hit.
  forward,

  /// Up from the end, or back from a hit.
  backward,
}

/// What a search found: at most its ceiling of hits, in the haystack's
/// order; `more`, going forward, when there were more after them; and
/// `earlier`, going backward, how many come before the first kept,
/// counted to the top, so its number is known.
typedef Found = ({PackedHits hits, bool more, int earlier});

/// Work done a slice at a time on the event loop: the first slice at once,
/// each next one once what waits on it (frames, keys) has run, a later run
/// or a [cancel] dropping the one under way.
final class Slices {
  int _run = 0;

  /// Drops the run under way, if any: its end never comes.
  void cancel() => _run++;

  /// Runs [look] on each of [count] steps (its own count, from 0), a
  /// slice of [sliceChars] at a time, then [end], unless overtaken.
  /// [look] answers the characters it looked at, or null to end there;
  /// each is counted in [Search.looked].
  void run(int count, int? Function(int k) look, void Function() end) {
    final run = ++_run;
    var k = 0;
    void slice() {
      if (run != _run) return;
      var left = sliceChars;
      while (k < count && left > 0) {
        final n = look(k);
        if (n == null) break;
        left -= n;
        Search.looked += n;
        k++;
      }
      if (k < count && left <= 0) return Timer.run(slice);
      // Done before it's told: what it tells may start the next run.
      _run++;
      end();
    }

    slice();
  }
}

/// One search at a time through a [Haystack]: the first slice runs on the
/// call (the key that typed the query), each next one once what waits has
/// run, a later search or a [cancel] dropping the earlier one unfinished.
/// It keeps at most its ceiling of hits, and says when there were more.
final class Search {
  final _slices = Slices();

  /// The characters looked at since a test last set it to 0, by every
  /// search and every [Slices] run: a key's own slice is at most
  /// [sliceChars] and one segment past it.
  @visibleForTesting
  static int looked = 0;

  /// Drops the search under way, if any: its result never comes.
  void cancel() => _slices.cancel();

  /// Looks for [query] in [haystack] the [order] given: forward from the
  /// top, or from past the hit at [from]; backward from the end, or from
  /// before the hit at [from]. [done] takes what it found ([Found]):
  /// going forward the first [ceiling] hits and whether there were more,
  /// going backward the last [ceiling] and how many come before them;
  /// unless another search or a [cancel] came first. An empty query finds
  /// nothing, at once.
  void start(
    Haystack haystack,
    Query query, {
    required void Function(Found found) done,
    SearchOrder order = SearchOrder.forward,
    Spot? from,
    int ceiling = findCeiling,
  }) {
    if (query.isEmpty) {
      cancel();
      return done((hits: PackedHits(), more: false, earlier: 0));
    }
    switch (order) {
      case SearchOrder.forward:
        _forward(haystack, query, done, from, ceiling);
      case SearchOrder.backward:
        _backward(haystack, query, done, from, ceiling);
    }
  }

  /// Goes on with a forward search of [query] whose haystack changed
  /// from segment [from] on: the hits before it, [kept], stand, and it
  /// looks again from [from]'s start. [done] takes the kept hits and those
  /// it finds after them, the first [ceiling] of all, and whether there
  /// were more; unless another search or a [cancel] came first.
  void resume(
    Haystack haystack,
    Query query, {
    required PackedHits kept,
    required int from,
    required void Function(Found found) done,
    int ceiling = findCeiling,
  }) {
    if (query.isEmpty) return start(haystack, query, done: done);
    _forward(haystack, query, done, null, ceiling, kept: kept, from: from);
  }

  void _forward(
    Haystack haystack,
    Query query,
    void Function(Found found) done,
    Spot? after,
    int ceiling, {
    PackedHits? kept,
    int? from,
  }) {
    final hits = PackedHits._of(kept?._at ?? const []);
    var more = false;
    final first = from ?? after?.segment ?? 0;
    _slices.run(haystack.length - first, (k) {
      final i = first + k;
      final text = haystack.textOf(i);
      for (final (start, end) in query.hitsIn(text)) {
        if (i == after?.segment && start <= after!.start) continue;
        if (hits.length == ceiling) {
          more = true;
          return null;
        }
        hits._add(i, start, end);
      }
      return text.length + haystack.costOf(i);
    }, () => done((hits: hits, more: more, earlier: 0)));
  }

  void _backward(
    Haystack haystack,
    Query query,
    void Function(Found found) done,
    Spot? before,
    int ceiling,
  ) {
    final kept = <int>[]; // end, start, segment, from the last kept up
    var earlier = 0;
    final last = before?.segment ?? haystack.length - 1;
    _slices.run(
      last + 1,
      (k) {
        final i = last - k;
        final text = haystack.textOf(i);
        for (final (start, end) in query.hitsIn(text).toList().reversed) {
          if (i == before?.segment && start >= before!.start) continue;
          if (kept.length < ceiling * 3) {
            kept.addAll([end, start, i]);
          } else {
            earlier++;
          }
        }
        return text.length + haystack.costOf(i);
      },
      () => done((
        hits: PackedHits._of(kept.reversed),
        more: false,
        earlier: earlier,
      )),
    );
  }
}
