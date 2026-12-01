import 'dart:async';

import 'package:find/find.dart';
import 'package:test/test.dart';

/// Lines as a haystack, each charged one more for its break.
final class _Lines implements Haystack {
  new(this.lines, {this.cost = 1});

  final List<String> lines;
  final int cost;

  @override
  int get length => lines.length;

  @override
  String textOf(int segment) => lines[segment];

  @override
  int costOf(int segment) => cost;
}

/// An event loop the test turns by hand: the timers made in [run] wait
/// in [queue] until [next] runs the first, so each slice of a search is
/// seen alone, with no clock.
final class _Loop {
  final queue = <void Function()>[];

  void run(void Function() body) => runZoned(
    body,
    zoneSpecification: ZoneSpecification(
      createTimer: (self, parent, zone, duration, f) {
        queue.add(zone.bindCallback(f));
        return _Timer();
      },
    ),
  );

  /// Runs the first timer waiting; false with none.
  bool next() {
    if (queue.isEmpty) return false;
    queue.removeAt(0)();
    return true;
  }

  /// Runs every timer, those the ones run make too.
  void drain() {
    while (next()) {}
  }
}

final class _Timer implements Timer {
  @override
  void cancel() {}

  @override
  bool get isActive => false;

  @override
  int get tick => 0;
}

/// A megabyte in 200 lines, "zq" and "b" once on each: more than a slice.
final List<String> _long = [for (var i = 0; i < 200; i++) 'zq b ${'x' * 5000}'];

/// [n] lines, line `i` saying "zq" [each] times, among others.
List<String> _zq(int n, {int each = 1}) => [
  for (var i = 0; i < n; i++)
    'line $i: ${List.filled(each, 'a zq b').join(' ')}',
];

void main() {
  setUp(() => Search.looked = 0);

  test('the first slice runs on the call, each next one once what waits '
      'has run, and no slice looks at more than a slice and a line', () {
    const width = 10000;
    final lines = [for (var i = 0; i < 100; i++) '${'x' * (width - 7)} needle'];
    final loop = _Loop();
    Found? found;
    loop.run(
      () => Search().start(
        _Lines(lines),
        Query('needle'),
        done: (f) => found = f,
      ),
    );
    var slices = 1;
    var before = 0;
    while (true) {
      final slice = Search.looked - before;
      expect(slice, lessThanOrEqualTo(sliceChars + width + 1));
      if (found != null) break;
      expect(slice, greaterThanOrEqualTo(sliceChars));
      expect(loop.queue, hasLength(1), reason: 'one slice waits at a time');
      before = Search.looked;
      expect(loop.next(), isTrue);
      slices++;
    }
    expect(slices, (100 * (width + 1) / sliceChars).ceil());
    expect(Search.looked, 100 * (width + 1));
    expect(found!.hits.length, 100);
    expect(found!.more, isFalse);
    expect(loop.queue, isEmpty);
  });

  test("a slice is charged each segment's cost beside its characters", () {
    final loop = _Loop();
    Found? found;
    loop.run(
      () => Search().start(
        _Lines(['ab', 'cd'], cost: 1000),
        Query('d'),
        done: (f) => found = f,
      ),
    );
    expect(found, isNotNull);
    expect(Search.looked, 2 + 1000 + 2 + 1000);
  });

  test('hits are packed in order: segment, start and end', () {
    Found? found;
    _Loop().run(
      () => Search().start(
        _Lines(['A zq Zq', 'none', 'zQ']),
        Query('zq'),
        done: (f) => found = f,
      ),
    );
    final hits = found!.hits;
    expect(hits.length, 3);
    expect(
      [
        for (var i = 0; i < hits.length; i++)
          (hits.segment(i), hits.start(i), hits.end(i)),
      ],
      [(0, 2, 4), (0, 5, 7), (2, 0, 2)],
    );
    expect(hits.indexOf(0, 5), 1);
    expect(hits.indexOf(2, 0), 2);
    expect(hits.indexOf(1, 0), -1);
    expect(hits.keys((s, start) => '$s:$start'), ['0:2', '0:5', '2:0']);
  });

  test('a later search drops the one under way; a cancel drops it too', () {
    final loop = _Loop();
    final told = <String>[];
    final search = Search();
    final big = _Lines(_long);
    loop
      ..run(() {
        search
          ..start(big, Query('zq'), done: (_) => told.add('first'))
          ..start(big, Query('b'), done: (_) => told.add('second'));
      })
      ..drain();
    expect(told, ['second']);
    loop
      ..run(() {
        search
          ..start(big, Query('zq'), done: (_) => told.add('third'))
          ..cancel();
      })
      ..drain();
    expect(told, ['second']);
  });

  test('an empty query finds nothing at once, and drops the search under '
      'way', () {
    final loop = _Loop();
    final told = <Found>[];
    final search = Search();
    loop.run(() {
      search
        ..start(_Lines(_long), Query('zq'), done: told.add)
        ..start(_Lines(['zq']), Query(''), done: told.add);
    });
    expect(told, hasLength(1));
    expect(told.single.hits.isEmpty, isTrue);
    loop.drain();
    expect(told, hasLength(1));
  });

  test('past the ceiling it stops and says there are more; on from the '
      'last kept it finds the rest', () {
    final lines = _Lines(_zq(25));
    final loop = _Loop();
    final search = Search();
    final found = <Found>[];
    Spot? from;
    for (var i = 0; i < 3; i++) {
      loop
        ..run(
          () => search.start(
            lines,
            Query('zq'),
            ceiling: 10,
            from: from,
            done: found.add,
          ),
        )
        ..drain();
      final hits = found.last.hits;
      final last = hits.length - 1;
      from = (segment: hits.segment(last), start: hits.start(last));
    }
    expect([for (final f in found) f.hits.length], [10, 10, 5]);
    expect([for (final f in found) f.more], [true, true, false]);
    expect(found[1].hits.segment(0), 10);
    expect(found[2].hits.segment(4), 24);
  });

  test('resumed after a change, the hits before it stand and the rest '
      'are found again from its segment, the slice charged only for those', () {
    final loop = _Loop();
    final search = Search();
    Found? found;
    final was = _Lines(['zq a', 'zq', 'b zq', 'zq']);
    loop
      ..run(() => search.start(was, Query('zq'), done: (f) => found = f))
      ..drain();
    expect(found!.hits.length, 4);
    final kept = found!.hits.before(2);
    expect(kept.length, 2);
    expect(found!.hits.before(0).isEmpty, isTrue);
    expect(found!.hits.before(9).length, 4);
    // Lines 2 on changed: one fewer, the last now two hits.
    final now = _Lines(['zq a', 'zq', 'zq ZQ']);
    Search.looked = 0;
    loop
      ..run(
        () => search.resume(
          now,
          Query('zq'),
          kept: kept,
          from: 2,
          done: (f) => found = f,
        ),
      )
      ..drain();
    final hits = found!.hits;
    expect(
      [for (var i = 0; i < hits.length; i++) (hits.segment(i), hits.start(i))],
      [(0, 0), (1, 0), (2, 0), (2, 3)],
    );
    expect(Search.looked, 'zq ZQ'.length + 1);
    expect(kept.length, 2, reason: 'what it was given stays as it was');
  });

  test('resumed with the ceiling kept, it says whether there are more', () {
    final loop = _Loop();
    final search = Search();
    final lines = _Lines(_zq(12));
    Found? found;
    loop
      ..run(
        () => search.start(
          lines,
          Query('zq'),
          ceiling: 10,
          done: (f) => found = f,
        ),
      )
      ..drain();
    for (final (from, more) in [(10, true), (11, true)]) {
      loop
        ..run(
          () => search.resume(
            lines,
            Query('zq'),
            kept: found!.hits.before(from),
            from: from,
            ceiling: 10,
            done: (f) => found = f,
          ),
        )
        ..drain();
      expect((found!.hits.length, found!.more), (10, more));
    }
    loop
      ..run(
        () => search.resume(
          _Lines(_zq(10)),
          Query('zq'),
          kept: found!.hits.before(10),
          from: 10,
          ceiling: 10,
          done: (f) => found = f,
        ),
      )
      ..drain();
    expect((found!.hits.length, found!.more), (10, false));
  });

  test('on from a hit skips those at or before it in its segment', () {
    Found? found;
    _Loop().run(
      () => Search().start(
        _Lines(['zq zq zq', 'zq']),
        Query('zq'),
        from: (segment: 0, start: 3),
        done: (f) => found = f,
      ),
    );
    final hits = found!.hits;
    expect(
      [for (var i = 0; i < hits.length; i++) (hits.segment(i), hits.start(i))],
      [(0, 6), (1, 0)],
    );
  });

  test('backward it keeps the last hits, in order, and counts those '
      'before them; back from the first kept it finds the ones before', () {
    final lines = _Lines(_zq(25, each: 2));
    final loop = _Loop();
    final search = Search();
    Found? found;
    loop
      ..run(
        () => search.start(
          lines,
          Query('zq'),
          order: SearchOrder.backward,
          ceiling: 10,
          done: (f) => found = f,
        ),
      )
      ..drain();
    var hits = found!.hits;
    expect(hits.length, 10);
    expect(found!.earlier, 40);
    expect((hits.segment(0), hits.segment(9)), (20, 24));
    expect(hits.start(0) < hits.start(1), isTrue, reason: 'in order');
    loop
      ..run(
        () => search.start(
          lines,
          Query('zq'),
          order: SearchOrder.backward,
          ceiling: 10,
          from: (segment: hits.segment(0), start: hits.start(0)),
          done: (f) => found = f,
        ),
      )
      ..drain();
    hits = found!.hits;
    expect(hits.length, 10);
    expect(found!.earlier, 30);
    expect((hits.segment(0), hits.segment(9)), (15, 19));
  });
}
