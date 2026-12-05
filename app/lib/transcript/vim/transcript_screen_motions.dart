import 'package:flutter/rendering.dart';
import 'package:nushi/transcript/vim/transcript_flat.dart';
import 'package:nushi/transcript/vim/transcript_text.dart';

// The transcript cursor's motions by its laid-out lines, as Vim's `gj`
// and `gk`: `j`, `k`, ⌃D and ⌃U, on public RenderParagraph calls. The
// column is a sticky x the caller keeps across presses (a glyph's left
// edge plus 2 px: the nearest caret to its middle is one character
// right). Each walks the entry it starts in and the entries it lands in;
// those it passes over are passed by their boxes, their text not walked.

/// `j` and `k`: a screen line down ([down]) or up, at [x] (global), from
/// [glyph], the cursor's character's box (global). The line is the
/// paragraph's next one, or the first (or last) line of the next
/// paragraph with text below (or above), across entries and over text
/// that can't be selected. On the transcript's last (or first) line, the
/// character of that line at [x].
Spot lineBy(
  TranscriptWalk w,
  Spot s, {
  required Rect glyph,
  required double x,
  required bool down,
}) {
  final half = glyph.height / 2;
  return _level(
    w,
    s,
    x: x,
    y: down ? glyph.bottom + half : glyph.top - half,
    past: down ? glyph.bottom + .5 : glyph.top - .5,
    down: down,
  );
}

/// ⌃D and ⌃U: [by] pixels down (positive) or up from [glyph], at [x]; past
/// the transcript's text, its last (or first) line.
Spot pageBy(
  TranscriptWalk w,
  Spot s, {
  required Rect glyph,
  required double x,
  required double by,
}) {
  final y = glyph.center.dy + by;
  return _level(w, s, x: x, y: y, past: y, down: by > 0);
}

/// The place level with [y] at [x], looking from [s] [down] or up past
/// [past]: in the first paragraph not wholly on the near side of [past],
/// at [y] if it holds it, else at its nearest line; among paragraphs side
/// by side (a table's cells, a list's marker and its text) the one
/// nearest [x]. With none, the far line of the farthest paragraph. An
/// entry wholly on the near side of [past] is passed by its box, its
/// text not walked.
Spot _level(
  TranscriptWalk w,
  Spot s, {
  required double x,
  required double y,
  required double past,
  required bool down,
}) {
  bool near(Rect r) => down ? r.bottom <= past : r.top >= past;
  double? row;
  (int, int, Rect)? best; // entry, part, box
  var bestDx = double.infinity;
  final step = down ? 1 : -1;
  var farthest = s.entry;
  for (var e = s.entry; e >= 0 && e < w.length; e += step) {
    if (e != s.entry) {
      final box = w.box(e);
      if (row != null && (down ? box.top > row : box.bottom <= row)) break;
      farthest = e;
      if (near(box)) continue;
    }
    final text = w.text(e);
    final parts = text.parts.length;
    var i = e == s.entry ? text.flat.partOf(s.offset) : (down ? 0 : parts - 1);
    for (; i >= 0 && i < parts; i += step) {
      final r = text.partBox(i);
      if (near(r)) continue;
      final at = row ??= y.clamp(r.top + .5, r.bottom - .5);
      if (down ? r.top > at : r.bottom <= at) break;
      if (r.top <= at && at < r.bottom) {
        final dx = x < r.left ? r.left - x : (x > r.right ? x - r.right : 0.0);
        if (dx < bestDx) {
          bestDx = dx;
          best = (e, i, r);
        }
      }
    }
  }
  if (best case (final e, final i, final r)) {
    return _spotAt(w, e, i, r, x, row!);
  }
  for (var e = farthest; e != s.entry - step; e -= step) {
    final parts = w.text(e).parts.length;
    if (parts == 0) continue;
    final i = down ? parts - 1 : 0;
    final r = w.text(e).partBox(i);
    return _spotAt(w, e, i, r, x, down ? r.bottom - .5 : r.top + .5);
  }
  return s;
}

Spot _spotAt(TranscriptWalk w, int e, int i, Rect r, double x, double y) {
  final text = w.text(e);
  final at = text.offsetAt(i, Offset(x.clamp(r.left, r.right - .5), y));
  return (entry: e, offset: text.flat.stop(at));
}

/// The place at [global] (a click, a line at the view's edge): in the
/// first entry with text whose box reaches below it, found by halving
/// (entries are laid out top to bottom), the character there, else the
/// nearest on the line level with it, or on that entry's nearest line.
/// Among paragraphs side by side the one nearest its x. Null with no
/// text at or below it, nor above.
Spot? spotAt(TranscriptWalk w, Offset global) {
  var lo = 0;
  var hi = w.length;
  while (lo < hi) {
    final mid = (lo + hi) >> 1;
    if (w.box(mid).bottom <= global.dy) {
      lo = mid + 1;
    } else {
      hi = mid;
    }
  }
  int? e;
  for (var i = lo; i < w.length && e == null; i++) {
    if (w.text(i).parts.isNotEmpty) e = i;
  }
  for (var i = lo - 1; i >= 0 && e == null; i--) {
    if (w.text(i).parts.isNotEmpty) e = i;
  }
  if (e == null) return null;
  final text = w.text(e);
  (int, Rect)? best;
  var bestD = (double.infinity, double.infinity);
  for (var i = 0; i < text.parts.length; i++) {
    final r = text.partBox(i);
    final dy = _off(global.dy, r.top, r.bottom);
    final dx = _off(global.dx, r.left, r.right);
    if (dy < bestD.$1 || dy == bestD.$1 && dx < bestD.$2) {
      bestD = (dy, dx);
      best = (i, r);
    }
  }
  final (i, r) = best!;
  return _spotAt(
    w,
    e,
    i,
    r,
    global.dx,
    global.dy.clamp(r.top + .5, r.bottom - .5),
  );
}

/// How far [v] is outside [from] to [to]; 0 inside.
double _off(double v, double from, double to) =>
    v < from ? from - v : (v > to ? v - to : 0);
