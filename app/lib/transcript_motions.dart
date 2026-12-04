import 'package:nushi/transcript_flat.dart';

// The transcript cursor's motions and text objects on its text alone,
// Vim's, each a function from a place to a place: text arithmetic, not
// pixels, so they hold on wrapped and right-to-left lines. A motion that
// can't move gives back the place it was given. Each reads the entry it
// starts in and, only when it crosses, the entries next to it. `j`, `k`,
// ⌃D and ⌃U go by the layout: transcript_screen_motions.dart.

/// `h`: a grapheme left, not past its line's start.
Spot left(Texts t, Spot s) {
  final f = t.flat(s.entry);
  if (s.offset <= f.lineStart(s.offset)) return s;
  return (entry: s.entry, offset: f.before(s.offset));
}

/// `l`: a grapheme right, not past its line's last character.
Spot right(Texts t, Spot s) {
  final f = t.flat(s.entry);
  final next = f.after(s.offset);
  if (next >= f.lineEnd(s.offset)) return s;
  return (entry: s.entry, offset: next);
}

/// `0`: its logical line's start.
Spot lineStart(Texts t, Spot s) =>
    (entry: s.entry, offset: t.flat(s.entry).lineStart(s.offset));

/// `$`: its logical line's last character but trailing blanks.
Spot lineEnd(Texts t, Spot s) {
  final f = t.flat(s.entry);
  final start = f.lineStart(s.offset);
  var end = f.lineEnd(s.offset);
  while (end > start &&
      f.classAt(f.graphemeStart(end - 1)) == WordClass.blank) {
    end = f.graphemeStart(end - 1);
  }
  return (entry: s.entry, offset: end == start ? start : f.before(end));
}

/// `gg`: the first character of the first entry with text.
Spot first(Texts t, Spot s) {
  final e = _withText(t, -1, 1);
  return e == null ? s : (entry: e, offset: t.flat(e).stop(0));
}

/// `G`: the last character of the last entry with text.
Spot last(Texts t, Spot s) {
  final e = _withText(t, t.length, -1);
  return e == null ? s : (entry: e, offset: t.flat(e).lastStop);
}

/// `w`: the next word's start, across lines and entries; an empty line
/// is a word. At the last word, the last character.
Spot wordForward(Texts t, Spot s) {
  var e = s.entry;
  var f = t.flat(e);
  var o = s.offset;
  final from = f.classAt(o);
  if (from != WordClass.blank) {
    while (o < f.length && f.classAt(o) == from) {
      o = f.after(o);
    }
  }
  while (true) {
    if (o >= f.length) {
      final next = _withText(t, e, 1);
      if (next == null) return (entry: e, offset: f.lastStop);
      e = next;
      f = t.flat(e);
      o = 0;
    }
    final moved = e != s.entry || o != s.offset;
    if (moved && f.isBreak(o) && f.emptyLine(o)) return (entry: e, offset: o);
    if (f.classAt(o) != WordClass.blank) return (entry: e, offset: o);
    o = f.after(o);
  }
}

/// `b`: the start of the word before, or of the one it's inside.
Spot wordBack(Texts t, Spot s) {
  var p = _back(t, s);
  if (p == null) return s;
  while (true) {
    final f = t.flat(p!.entry);
    if (f.classAt(p.offset) != WordClass.blank) break;
    if (f.isBreak(p.offset) && f.emptyLine(p.offset)) return p;
    final back = _back(t, p);
    if (back == null) return p;
    p = back;
  }
  final f = t.flat(p.entry);
  final kind = f.classAt(p.offset);
  var o = p.offset;
  while (o > 0 && f.classAt(f.before(o)) == kind) {
    o = f.before(o);
  }
  return (entry: p.entry, offset: o);
}

/// `e`: the end of this word, or of the next one when at an end already.
Spot wordEnd(Texts t, Spot s) {
  var p = _forward(t, s);
  if (p == null) return s;
  while (t.flat(p!.entry).classAt(p.offset) == WordClass.blank) {
    final next = _forward(t, p);
    if (next == null) return s;
    p = next;
  }
  final f = t.flat(p.entry);
  final kind = f.classAt(p.offset);
  var o = p.offset;
  while (f.after(o) < f.length && f.classAt(f.after(o)) == kind) {
    o = f.after(o);
  }
  return (entry: p.entry, offset: o);
}

/// `}`: its block's last character, or the next block's when there.
Spot blockEnd(Texts t, Spot s) {
  final f = t.flat(s.entry);
  final blocks = f.blocks;
  final b = f.blockOf(s.offset);
  final end = f.stop(blocks[b].$2 - 1);
  if (end > s.offset) return (entry: s.entry, offset: end);
  if (b + 1 < blocks.length) {
    return (entry: s.entry, offset: f.stop(blocks[b + 1].$2 - 1));
  }
  final next = _withText(t, s.entry, 1);
  if (next == null) return s;
  final n = t.flat(next);
  return (entry: next, offset: n.stop(n.blocks.first.$2 - 1));
}

/// `{`: its block's first character, or the block before's when there.
Spot blockStart(Texts t, Spot s) {
  final f = t.flat(s.entry);
  final blocks = f.blocks;
  final b = f.blockOf(s.offset);
  if (blocks[b].$1 < s.offset) return (entry: s.entry, offset: blocks[b].$1);
  if (b > 0) return (entry: s.entry, offset: blocks[b - 1].$1);
  final back = _withText(t, s.entry, -1);
  if (back == null) return s;
  return (entry: back, offset: t.flat(back).blocks.last.$1);
}

/// A text object: its first and last character, both inside one entry.
typedef Span = ({Spot from, Spot to});

/// `iw`: the word [s] is on, or the run of blanks, inside its line.
Span innerWord(Texts t, Spot s) {
  final f = t.flat(s.entry);
  final (from, to) = _run(f, s.offset);
  return _span(s.entry, from, to);
}

/// `aw`: the word and the blanks after it on its line, or, with none
/// there, those before it; on blanks, them and the word after.
Span aWord(Texts t, Spot s) {
  final f = t.flat(s.entry);
  var (from, to) = _run(f, s.offset);
  final end = f.lineEnd(s.offset);
  if (f.classAt(s.offset) == WordClass.blank) {
    final next = f.after(to);
    if (next < end) to = _run(f, next).$2;
    return _span(s.entry, from, to);
  }
  final next = f.after(to);
  if (next < end && f.classAt(next) == WordClass.blank) {
    return _span(s.entry, from, _run(f, next).$2);
  }
  final start = f.lineStart(s.offset);
  if (from > start && f.classAt(f.before(from)) == WordClass.blank) {
    from = _run(f, f.before(from)).$1;
  }
  return _span(s.entry, from, to);
}

/// `ip` and `ap`: the block [s] is in. A transcript has no blank lines
/// between blocks for `ap` to take as well.
Span block(Texts t, Spot s) {
  final f = t.flat(s.entry);
  final (from, end) = f.blocks[f.blockOf(s.offset)];
  return _span(s.entry, from, f.stop(end - 1));
}

/// The run of one [WordClass] [offset] is in, inside its line: its first
/// grapheme's start and its last's.
(int, int) _run(FlatText f, int offset) {
  if (f.isBreak(offset)) return (offset, offset);
  final kind = f.classAt(offset);
  final start = f.lineStart(offset);
  final end = f.lineEnd(offset);
  var from = offset;
  while (from > start && f.classAt(f.before(from)) == kind) {
    from = f.before(from);
  }
  var to = offset;
  while (f.after(to) < end && f.classAt(f.after(to)) == kind) {
    to = f.after(to);
  }
  return (from, to);
}

Span _span(int entry, int from, int to) =>
    (from: (entry: entry, offset: from), to: (entry: entry, offset: to));

/// The grapheme after [s], across entries (an entry's end is a blank
/// between them); null at the transcript's end.
Spot? _forward(Texts t, Spot s) {
  final f = t.flat(s.entry);
  final next = f.after(s.offset);
  if (next < f.length) return (entry: s.entry, offset: next);
  final e = _withText(t, s.entry, 1);
  return e == null ? null : (entry: e, offset: 0);
}

/// The grapheme before [s], across entries; null at the start.
Spot? _back(Texts t, Spot s) {
  if (s.offset > 0) {
    return (entry: s.entry, offset: t.flat(s.entry).before(s.offset));
  }
  final e = _withText(t, s.entry, -1);
  return e == null ? null : (entry: e, offset: t.flat(e).lastStop);
}

/// The next entry from [from] in [step]'s direction with text.
int? _withText(Texts t, int from, int step) {
  for (var e = from + step; e >= 0 && e < t.length; e += step) {
    if (!t.flat(e).isEmpty) return e;
  }
  return null;
}
