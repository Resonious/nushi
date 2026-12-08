import 'package:diff_view/diff_view.dart';
import 'package:find/find.dart' show PackedHits, Query, findCeiling;
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

import 'package:nushi/changes/changes_find.dart';
import 'package:nushi/changes/diff_find.dart';
import 'package:nushi/editor/later_find.dart';
import 'package:nushi/editor/syntax.dart';

/// A `DiffBox`'s part of ⌘F: what was found, for which text in which
/// lines; the hits in sight marked, the current one gone to, and kept
/// where it was across a switch of views (ADR 0107). The lines are looked
/// through between frames, a slice at a time, and at most [findCeiling]
/// hits are kept, as in the read-only source ([SlicedFind]; ADR 0152): a
/// key looks at a slice at most, and the count comes once the search ends.
class DiffBoxFind {
  SlicedFind? _sliced;
  (String, SyntaxLines)? _foundFor;
  DiffHaystack? _haystack; // of _haystackOf, made once for its lines
  SyntaxLines? _haystackOf;
  Query? _query; // what the lines in sight mark
  String? _shown; // the hit last gone to

  /// The find's current hit, once its hits for the query are in.
  DiffHit? _now(ChangesFind f) {
    final (s, haystack) = (_sliced, _haystack);
    if (s == null || haystack == null || f.looking || s.query != _query) {
      return null;
    }
    if (!identical(s.haystack, haystack) || f.hits.length != s.hits.length) {
      return null;
    }
    final h = s.current;
    return h == null ? null : haystack.hit(h.segment, h.start, h.end);
  }

  /// Where the find's current hit, named by its [key], is among the
  /// [hits] a search found, or -1. By its side, line and start, not its
  /// segment: an edit above it (an unchanged line made two) moves the
  /// segments, and a box made again for the file has no hits of its own.
  int _keptAt(String? key, PackedHits hits) {
    final haystack = _haystack;
    final parts = key?.split(':');
    if (haystack == null || parts == null || parts.length != 3) return -1;
    final [side, line, start] = [for (final p in parts) int.tryParse(p)];
    if (side == null || line == null || start == null) return -1;
    if (side < 0 || side >= PaneSide.values.length) return -1;
    final segment = haystack.segmentOf(PaneSide.values[side], line);
    return segment < 0 ? -1 : hits.indexOf(segment, start);
  }

  /// Finds and marks what [f] asks for in [c]'s [lines], and goes to its
  /// current hit. [alive] says whether the box is still there once the
  /// frame ends, when a search asked for while building starts.
  void show(
    ChangesFind f,
    SyntaxLines lines,
    DiffViewController c,
    bool Function() alive,
  ) {
    final q = f.query ?? '';
    final s = _sliced ??= SlicedFind(
      f,
      key: (haystack, segment, start) {
        final h = haystack as DiffHaystack;
        return '${h.sideOf(segment).index}:${h.lineOf(segment)}:$start';
      },
      start: (found) => _keptAt(f.current, found.hits),
    );
    // Not while building: the end of a search tells the bar, which
    // rebuilds it. Dropped if another query came meanwhile.
    void soon(void Function() look) {
      final asked = _foundFor;
      if (SchedulerBinding.instance.schedulerPhase !=
          SchedulerPhase.persistentCallbacks) {
        return look();
      }
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (alive() && _foundFor == asked) look();
      });
    }

    if (q.isEmpty) {
      if (_foundFor != null) {
        _foundFor = null;
        lines.mark(null, null);
        soon(() => s.look(null, Query('')));
      }
      _shown = _query = null;
      return;
    }
    if (_foundFor != (q, lines)) {
      _foundFor = (q, lines);
      if (!identical(_haystackOf, lines)) {
        final doc = c.document;
        _haystackOf = lines;
        _haystack = DiffHaystack(
          lines.plainAt,
          doc.oldLineCount,
          doc.newLineCount,
        );
      }
      final (haystack, query) = (_haystack, _query = Query(q));
      final fromEnd = f.fromEnd;
      soon(() => s.look(haystack, query, fromEnd: fromEnd));
    }
    final now = _now(f);
    lines.mark(_query, now);
    if (now != null && f.current != _shown) {
      _shown = f.current;
      c.jumpToLine(now.side, now.line);
    }
  }

  /// The box is going: its search stops, and the find no longer looks
  /// past its hits through it.
  void leave() => _sliced?.leave();

  /// [c]'s view is switching, from the unified one if [unified]: the
  /// find's current hit, if the leaving view shows it, stays where it is.
  /// The view only keeps the line a third of the way down, and a row more
  /// or less above it (an inserted line, a deleted one) can push the hit
  /// out. [current] says, once the frame ends, whether [c] is still the
  /// box's view.
  void keepHit(
    ChangesFind f,
    DiffViewController c, {
    required bool unified,
    required bool Function() current,
  }) {
    final now = _now(f);
    if (now == null) return;
    // Where the leaving view, still laid out, shows it.
    final y = c.viewportYOfLine(now.side, now.line);
    final p = unified ? c.unifiedScroll : c.scroll(now.side);
    if (y == null || !p.hasClients || y < 0) return;
    if (y + c.resources.lineHeight > p.position.viewportDimension) return;
    // Before the leaving view's own keep, which this one replaces.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (current()) c.jumpToLine(now.side, now.line, viewportY: y);
    });
  }
}
