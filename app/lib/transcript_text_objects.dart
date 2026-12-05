import 'package:nushi/transcript_flat.dart';

// The transcript cursor's text objects, Vim's, for Visual mode's `i` and
// `a`: each a span of one entry's text from a place in it. Text
// arithmetic, as the motions are (transcript_motions.dart).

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
