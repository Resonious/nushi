import 'dart:math';

import 'package:find/find.dart';
import 'package:flutter/foundation.dart';
import 'package:nushi/editor/later_find.dart';
import 'package:sumi/sumi.dart';

// ⌘F in the code view (ADR 0152): packages/find's search looks through
// the view's document a slice at a time ([DocHaystack] over a snapshot),
// and the view paints the hits as sumi's range marks ([FindMarks]): the
// ones the search keeps, found by a binary search to the line, and where
// those don't reach (while it looks, past the 10,000 kept) the line's own,
// found with the same query in the columns in sight.

/// A code view's document as find's [Haystack]: a held snapshot, read in
/// order through its [LineReader], each line charged [segmentCharge] as
/// the read-only source's lines were, so a slice of short lines stays
/// bounded (K16).
final class DocHaystack implements Haystack {
  /// [doc]'s lines.
  new(this.doc) : _lines = doc.lineReader();

  /// The snapshot searched; an edit never changes it.
  final CodeDocument doc;
  final LineReader _lines;

  /// Lines read since a test last set it to 0.
  @visibleForTesting
  static int read = 0;

  @override
  int get length => _lines.lineCount;

  @override
  String textOf(int segment) {
    read++;
    return _lines.textOf(segment);
  }

  @override
  int costOf(int segment) => segmentCharge;
}

/// A find's hits as sumi's range marks: [sliced]'s, the current one as
/// [MarkRole.current], told to the view as the find changes. The view asks
/// for one line's marks in the columns in sight ([collect]); the kept hits
/// are found by a binary search, at most 14 comparisons over 10,000
/// (K11). A line they don't speak for, while the search looks or past
/// the hits kept, finds its own in [document]'s line with the query, so
/// a line in sight always shows all its matches.
final class FindMarks extends ChangeNotifier implements MarkSource {
  /// The marks of [sliced]'s find over the view's [document].
  new(this.sliced, this.document) {
    sliced.find.addListener(notifyListeners);
  }

  /// The search and its find.
  final SlicedFind sliced;

  /// The view's document now.
  final CodeDocument Function() document;

  /// Comparisons of hits' places since a test last set it to 0.
  @visibleForTesting
  static int comparisons = 0;

  /// Marks handed to the view since a test last set it to 0.
  @visibleForTesting
  static int marked = 0;

  LaterHits get _find => sliced.find;

  bool get _shown => _find.query != null && !sliced.query.isEmpty;

  /// Whether the kept hits are this query's and speak for [line].
  bool _keptHas(int line) {
    if (_find.looking) return false;
    final hits = sliced.hits;
    if (_find.base == 0 && hits.length < findCeiling) return true;
    if (hits.isEmpty) return false;
    return line >= hits.segment(0) && line <= hits.segment(hits.length - 1);
  }

  /// The first kept hit on [line] or after it.
  int _firstFrom(int line) {
    final hits = sliced.hits;
    var (lo, hi) = (0, hits.length);
    while (lo < hi) {
      final mid = (lo + hi) >> 1;
      comparisons++;
      if (hits.segment(mid) < line) {
        lo = mid + 1;
      } else {
        hi = mid;
      }
    }
    return lo;
  }

  @override
  void collect(int line, int from, int to, MarkSink sink) {
    if (!_shown) return;
    final now = sliced.current;
    MarkRole role(int start) =>
        now != null && now.segment == line && now.start == start
        ? MarkRole.current
        : MarkRole.hit;
    if (_keptHas(line)) {
      final hits = sliced.hits;
      for (var i = _firstFrom(line); i < hits.length; i++) {
        if (hits.segment(i) != line) break;
        final (start, end) = (hits.start(i), hits.end(i));
        if (end < from) continue;
        if (start > to) break;
        marked++;
        sink.add(CodeMark(start, end, role(start)));
      }
      return;
    }
    final doc = document();
    if (line >= doc.lineCount) return;
    final text = doc.lineText(line);
    // Around the columns in sight, room for a match across their edge: a
    // letter takes two code units at most, and folds to one letter.
    final room = 2 * sliced.query.typed.length;
    final a = max(0, from - room);
    final b = min(text.length, to + room);
    if (a >= b) return;
    final part = a == 0 && b == text.length ? text : text.substring(a, b);
    for (final (s, e) in sliced.query.hitsIn(part)) {
      final (start, end) = (s + a, e + a);
      if (end < from || start > to) continue;
      marked++;
      sink.add(CodeMark(start, end, role(start)));
    }
  }

  @override
  bool anyIn(int firstLine, int lastLine, MarkRole role) {
    if (!_shown) return false;
    switch (role) {
      case MarkRole.current:
        final now = sliced.current;
        return now != null &&
            now.segment >= firstLine &&
            now.segment <= lastLine;
      case MarkRole.hit:
        final hits = sliced.hits;
        final i = _firstFrom(firstLine);
        return i < hits.length && hits.segment(i) <= lastLine;
      case MarkRole.custom:
        return false;
    }
  }

  @override
  void dispose() {
    sliced.find.removeListener(notifyListeners);
    super.dispose();
  }
}
