import 'package:flutter/rendering.dart';
import 'package:nushi/transcript/vim/transcript_cursor.dart';
import 'package:nushi/transcript/vim/transcript_flat.dart';
import 'package:nushi/transcript/vim/transcript_screen_motions.dart';
import 'package:nushi/transcript/vim/transcript_text.dart';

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
  return edgeLine(w, view, top: above, x: at) ?? s;
}

/// The character at [x] on the top line wholly in [view] ([top]), or on
/// the bottom one. Null with no text.
Spot? edgeLine(TranscriptWalk w, Rect view, {required bool top, double? x}) {
  final at = x ?? view.left;
  final near = spotAt(w, Offset(at, top ? view.top + 1 : view.bottom - 1));
  if (near == null) return null;
  final g = glyphAt(w, near);
  if (whollyIn(g, view)) return near;
  return lineBy(w, near, glyph: g, x: at, down: top);
}

/// The lines `H`, `M` and `L` go to in the view.
enum ViewLine { top, middle, bottom }

/// `H`, `M` and `L` ([at]) in [view]: the first character of the top
/// line wholly in it, or of the line [count] - 1 lines below that while
/// they are wholly in it; the same up from the bottom line; or the line
/// midway between those two, [count] aside. Walks the entries in view
/// alone. Null with no text.
Spot? viewLine(TranscriptWalk w, Rect view, ViewLine at, {int count = 1}) {
  final top = edgeLine(w, view, top: true);
  final bottom = edgeLine(w, view, top: false);
  if (top == null || bottom == null) return null;
  if (at == ViewLine.middle) {
    final y = (glyphAt(w, top).top + glyphAt(w, bottom).bottom) / 2;
    return spotAt(w, Offset(view.left, y)) ?? top;
  }
  final down = at == ViewLine.top;
  var s = down ? top : bottom;
  for (var i = 1; i < count; i++) {
    final next = lineBy(w, s, glyph: glyphAt(w, s), x: view.left, down: down);
    if (next == s || !whollyIn(glyphAt(w, next), view)) break;
    s = next;
  }
  return s;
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
