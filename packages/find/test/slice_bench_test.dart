import 'dart:async';
import 'dart:io';

import 'package:find/find.dart';
import 'package:test/test.dart';

// What a slice costs, to read, not to check: a slice of plain text of
// sliceChars characters against one of only empty or one-character lines,
// each line charged [segmentCharge] beyond its characters. The charge is
// chosen so the two take about the same time (search.dart's segmentCharge
// says how). Runs only with NUSHI_FIND_BENCH set:
//
//   NUSHI_FIND_BENCH=1 dart test test/slice_bench_test.dart

final bool _skip = !Platform.environment.containsKey('NUSHI_FIND_BENCH');

/// Lines as a haystack, each charged [cost] beyond its characters.
final class _Lines implements Haystack {
  new(this.lines, this.cost);

  final List<String> lines;
  final int cost;

  @override
  int get length => lines.length;

  @override
  String textOf(int segment) => lines[segment];

  @override
  int costOf(int segment) => cost;
}

/// The first slice of a search of [lines] for [q], each line charged
/// [cost]: its time in microseconds, the best of [runs], and how many
/// lines it read.
(int, int) _slice(List<String> lines, String q, int cost, {int runs = 15}) {
  var best = 1 << 62;
  var read = 0;
  for (var r = 0; r < runs; r++) {
    final w = Stopwatch();
    runZoned(
      () {
        Search.looked = 0;
        w.start();
        Search().start(_Lines(lines, cost), Query(q), done: (_) {});
        w.stop();
      },
      zoneSpecification: ZoneSpecification(
        // The later slices never run: only the first, the key's.
        createTimer: (self, parent, zone, duration, f) =>
            parent.createTimer(zone, Duration.zero, () {}),
      ),
    );
    if (w.elapsedMicroseconds < best) best = w.elapsedMicroseconds;
    read = Search.looked;
  }
  return (best, read);
}

void main() {
  test('a slice of tiny lines against one of plain text', () {
    const words =
        'select the second slot, seen twice, resent; settled early, never '
        'set, see the earlier entry ';
    final plain = [
      for (var i = 0; i < sliceChars ~/ 80 + 1; i++) words.substring(0, 79),
    ];
    final tiny = [
      for (var i = 0; i < 400000; i++)
        if (i.isEven) 'k' else '',
    ];
    final oneS = [for (var i = 0; i < 400000; i++) 's'];
    // The report is printed, to read.
    // ignore: avoid_print
    void say(String s) => print(s);
    for (final q in ['s', 'se', 'sel', 'zq']) {
      final (t, _) = _slice(plain, q, 1);
      say('plain, "$q": ${t / 1000} ms a slice of $sliceChars characters');
    }
    for (final cost in {1, 8, 16, 64, segmentCharge}) {
      for (final (what, lines) in [('tiny', tiny), ('one s each', oneS)]) {
        for (final q in ['s', 'zq']) {
          final (t, read) = _slice(lines, q, cost);
          final n = read ~/ (cost + 1);
          say(
            '$what, charge $cost, "$q": ${t / 1000} ms, ~$n lines, '
            '${(t * 1000 / n).toStringAsFixed(0)} ns a line',
          );
        }
      }
    }
  }, skip: _skip);
}
