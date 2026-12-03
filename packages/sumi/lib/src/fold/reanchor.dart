// CoreStats is for tests only; counting is its one use here.
// ignore_for_file: invalid_use_of_visible_for_testing_member

import 'dart:typed_data';

import 'package:sumi/src/fold/fold_range.dart';
import 'package:sumi/src/fold/kept_fold.dart';
import 'package:sumi/src/fold/span_blocks.dart';
import 'package:sumi/src/stats.dart';
import 'package:sumi/src/text/document.dart';
import 'package:sumi/src/text/line_reader.dart';
import 'package:sumi/src/unicode/fnv.dart';

/// What a folded span keeps besides its lines: its kind and the hashes
/// that find it again (A.8.6).
typedef FoldMark = ({FoldKind kind, int headHash, int bodyHash});

/// How far from its old header a kept fold is looked for.
const int reanchorWindow = 200;

/// The hash of a trimmed blank line.
final int _blankHash = fnv1a32('');

/// The hashes of the fold `header→last` in [reader]'s document: the
/// trimmed header line, and the first non-blank hidden line trimmed (0
/// when none).
({int headHash, int bodyHash}) foldHashes(
  LineReader reader,
  int header,
  int last,
) {
  final headHash = fnv1a32(reader.textOf(header).trim());
  for (var l = header + 1; l <= last; l++) {
    final text = reader.textOf(l).trim();
    if (text.isNotEmpty) return (headHash: headHash, bodyHash: fnv1a32(text));
  }
  return (headHash: headHash, bodyHash: 0);
}

/// Finds each of [kept] again in [doc] against [ranges] (A.8.6): one map
/// from header hash to lines over the union of the windows of
/// [reanchorWindow] lines around the old headers, each line hashed once
/// (CoreStats.linesHashed); each fold takes the matching line nearest its
/// old header that starts a range and whose body hash matches too, else
/// the matching line nearest it (of two as near, the upper line), so a
/// nearer twin header (`} else {`) does not take a moved fold. Unmatched
/// folds are dropped.
List<Span<FoldMark>> reanchor(
  List<KeptFold> kept,
  CodeDocument doc,
  FoldRanges ranges,
) {
  if (kept.isEmpty || ranges.length == 0) return const [];
  final reader = doc.lineReader();
  final windows = _Windows(kept, doc.lineCount);
  final wanted = {for (final k in kept) k.headHash};
  final lines = <int, List<int>>{};
  for (var w = 0; w < windows.starts.length; w++) {
    final hashes = windows.hashes[w];
    for (var k = 0; k < hashes.length; k++) {
      final line = windows.starts[w] + k;
      final h = fnv1a32(reader.textOf(line).trim());
      CoreStats.linesHashed++;
      hashes[k] = h;
      if (wanted.contains(h)) (lines[h] ??= []).add(line);
    }
  }

  int hashAt(int line) {
    final known = windows.hashAt(line);
    if (known != null) return known;
    CoreStats.linesHashed++;
    return fnv1a32(reader.textOf(line).trim());
  }

  int bodyOf(FoldRange r) {
    for (var l = r.header + 1; l <= r.lastHidden; l++) {
      final h = hashAt(l);
      if (h != _blankHash) return h;
    }
    return 0;
  }

  final out = <Span<FoldMark>>[];
  for (final k in kept) {
    final candidates = lines[k.headHash];
    if (candidates == null) continue;
    // The nearest matching header whose body matches too; the nearest
    // matching header only when none does. Candidates ascend, so of two
    // as near the upper one is kept.
    FoldRange? best;
    var bestDistance = reanchorWindow + 1;
    FoldRange? same;
    var sameDistance = reanchorWindow + 1;
    for (final line in candidates) {
      final distance = (line - k.header).abs();
      if (distance > reanchorWindow) continue;
      if (distance >= bestDistance && distance >= sameDistance) continue;
      final range = ranges.startingAt(line);
      if (range == null) continue;
      if (distance < bestDistance) {
        best = range;
        bestDistance = distance;
      }
      if (distance < sameDistance && bodyOf(range) == k.bodyHash) {
        same = range;
        sameDistance = distance;
      }
    }
    best = same ?? best;
    if (best == null) continue;
    out.add((
      header: best.header,
      last: best.lastHidden,
      data: (kind: best.kind, headHash: k.headHash, bodyHash: bodyOf(best)),
    ));
  }
  return out;
}

/// The merged windows around the old headers, each with its lines'
/// hashes.
final class _Windows {
  factory(List<KeptFold> kept, int lineCount) {
    final headers = [for (final k in kept) k.header]..sort();
    final starts = <int>[];
    final ends = <int>[];
    for (final h in headers) {
      final from = h - reanchorWindow < 0 ? 0 : h - reanchorWindow;
      final to = h + reanchorWindow >= lineCount
          ? lineCount - 1
          : h + reanchorWindow;
      if (from > to) continue;
      if (ends.isNotEmpty && from <= ends.last + 1) {
        if (to > ends.last) ends.last = to;
      } else {
        starts.add(from);
        ends.add(to);
      }
    }
    return _Windows._(starts, [
      for (var w = 0; w < starts.length; w++)
        Uint32List(ends[w] - starts[w] + 1),
    ]);
  }

  new _(this.starts, this.hashes);

  final List<int> starts;
  final List<Uint32List> hashes;

  int? hashAt(int line) {
    var lo = 0;
    var hi = starts.length;
    while (lo < hi) {
      final mid = (lo + hi) >> 1;
      if (starts[mid] <= line) {
        lo = mid + 1;
      } else {
        hi = mid;
      }
    }
    if (lo == 0) return null;
    final k = line - starts[lo - 1];
    final h = hashes[lo - 1];
    return k < h.length ? h[k] : null;
  }
}
