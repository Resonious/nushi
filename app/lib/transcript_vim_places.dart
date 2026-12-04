import 'package:flutter/rendering.dart';
import 'package:nushi/transcript_cursor.dart';
import 'package:nushi/transcript_flat.dart';
import 'package:nushi/transcript_screen_motions.dart';
import 'package:nushi/transcript_text.dart';

// Where the transcript's Vim keys put the cursor besides its motions: as
// the mode starts, after the view scrolled away from it, and Visual
// line's ends. Each reads the entries at the places it looks at only.

/// Whether [glyph] is wholly in [view], half a pixel either way.
bool whollyIn(Rect glyph, Rect view) =>
    glyph.top >= view.top - .5 && glyph.bottom <= view.bottom + .5;

/// Where Normal mode starts in [w] seen through [view]: [kept] (the
/// chat's cursor when it was last left) if it shows, else the newest
/// entry's first character if it shows, else the first character of the
/// topmost line wholly in view. Null with no text.
Spot? startSpot(TranscriptWalk w, Rect view, {Spot? kept}) {
  bool full(Spot s) => whollyIn(glyphAt(w, s), view);
  if (kept != null && full(kept)) return kept;
  for (var e = w.length - 1; e >= 0; e--) {
    final f = w.flat(e);
    if (f.isEmpty) continue;
    final s = (entry: e, offset: f.stop(0));
    if (full(s)) return s;
    break;
  }
  final top = spotAt(w, Offset(view.left, view.top + 1));
  if (top == null) return null;
  final g = glyphAt(w, top);
  if (g.top >= view.top - .5) return top;
  return lineBy(w, top, glyph: g, x: view.left, down: true);
}

/// [s] if its character is wholly in [view]; else, the view scrolled
/// away from it, the nearest line wholly in view at [x] (the column kept,
/// else the character's own).
Spot intoView(TranscriptWalk w, Spot s, Rect view, {double? x}) {
  final glyph = glyphAt(w, s);
  if (whollyIn(glyph, view)) return s;
  final at = (x ?? glyph.left + 2).clamp(view.left, view.right);
  final above = glyph.center.dy < view.center.dy;
  final near = spotAt(w, Offset(at, above ? view.top + 1 : view.bottom - 1));
  if (near == null) return s;
  final g = glyphAt(w, near);
  if (whollyIn(g, view)) return near;
  return lineBy(w, near, glyph: g, x: at, down: above);
}

/// Visual line's ends for [anchor] and [cursor], each kept on its side:
/// the earlier at its logical line's start, the later at its line's last
/// character.
(Spot, Spot) lineEnds(Texts t, Spot anchor, Spot cursor) {
  Spot start(Spot s) =>
      (entry: s.entry, offset: t.flat(s.entry).lineStart(s.offset));
  Spot end(Spot s) {
    final f = t.flat(s.entry);
    return (entry: s.entry, offset: f.stop(f.lineEnd(s.offset)));
  }

  return spotBefore(cursor, anchor)
      ? (end(anchor), start(cursor))
      : (start(anchor), end(cursor));
}
