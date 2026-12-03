import 'package:sumi/src/testing/ops.dart';

/// The shortest sublist of [failing] for which [fails] still holds, found by
/// dropping halves, then quarters, and so on down to single ops (A.15).
/// [failing] must fail. The caller prints the seed and
/// `opsLiteral(shrink(...))` in its failure message, which pastes into
/// `regressions_test.dart` as a pinned case.
List<Op> shrink(List<Op> failing, bool Function(List<Op>) fails) {
  var current = failing;
  var chunk = current.length ~/ 2;
  while (chunk >= 1) {
    var dropped = false;
    for (var at = 0; at + chunk <= current.length;) {
      final candidate = [
        ...current.sublist(0, at),
        ...current.sublist(at + chunk),
      ];
      if (fails(candidate)) {
        current = candidate;
        dropped = true;
      } else {
        at += chunk;
      }
    }
    if (!dropped) chunk ~/= 2;
  }
  return current;
}

/// [ops] as a Dart list literal, for a failure message.
String opsLiteral(List<Op> ops) => '[${ops.join(', ')}]';
