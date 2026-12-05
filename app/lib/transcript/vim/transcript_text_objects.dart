import 'package:nushi/transcript/vim/transcript_flat.dart';

// The transcript cursor's text objects, Vim's, for Visual mode's `i` and
// `a`: each a span of one entry's text from a place in it. Text
// arithmetic, as the motions are (transcript_motions.dart). Each reads
// the cursor's entry alone.

/// A text object: its first and last character, both inside one entry.
typedef Span = ({Spot from, Spot to});

/// The text object `i` ([inner]) or `a` then [key] names at [s]: `w` and
/// `W` a word, `p` a block, a quote (`"` `'` and the backtick) the quoted
/// text on the line, a bracket (either of `()` `[]` `{}` `<>`) the pair
/// round [s]. Null for a key that names none, or where there is none.
Span? textObject(Texts t, Spot s, String key, {required bool inner}) =>
    switch (key) {
      'w' => (inner ? innerWord : aWord)(t, s),
      'W' => (inner ? innerBigWord : aBigWord)(t, s),
      'p' => block(t, s),
      '"' || "'" || '`' => quoted(t, s, key, inner: inner),
      '(' || ')' => bracketed(t, s, '(', ')', inner: inner),
      '[' || ']' => bracketed(t, s, '[', ']', inner: inner),
      '{' || '}' => bracketed(t, s, '{', '}', inner: inner),
      '<' || '>' => bracketed(t, s, '<', '>', inner: inner),
      _ => null,
    };

/// `iw`: the word [s] is on, or the run of blanks, inside its line.
Span innerWord(Texts t, Spot s) => _innerWord(t, s, big: false);

/// `iW`: [innerWord] by words of anything but blanks.
Span innerBigWord(Texts t, Spot s) => _innerWord(t, s, big: true);

/// `aw`: the word and the blanks after it on its line, or, with none
/// there, those before it; on blanks, them and the word after.
Span aWord(Texts t, Spot s) => _aWord(t, s, big: false);

/// `aW`: [aWord] by words of anything but blanks.
Span aBigWord(Texts t, Spot s) => _aWord(t, s, big: true);

Span _innerWord(Texts t, Spot s, {required bool big}) {
  final f = t.flat(s.entry);
  final (from, to) = _run(f, s.offset, big: big);
  return _span(s.entry, from, to);
}

Span _aWord(Texts t, Spot s, {required bool big}) {
  final f = t.flat(s.entry);
  var (from, to) = _run(f, s.offset, big: big);
  final end = f.lineEnd(s.offset);
  if (f.classAt(s.offset) == WordClass.blank) {
    final next = f.after(to);
    if (next < end) to = _run(f, next, big: big).$2;
    return _span(s.entry, from, to);
  }
  final next = f.after(to);
  if (next < end && f.classAt(next) == WordClass.blank) {
    return _span(s.entry, from, _run(f, next, big: big).$2);
  }
  final start = f.lineStart(s.offset);
  if (from > start && f.classAt(f.before(from)) == WordClass.blank) {
    from = _run(f, f.before(from), big: big).$1;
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

/// `i"` and `a"` (and the other quotes, [quote]): the text between two
/// of [quote] on [s]'s logical line, one after a backslash not counted,
/// as Vim's `current_quote` finds them. On a quote, the pair it opens or
/// closes, counted from the line's start; elsewhere, the quote before
/// [s] to the quote after it (between two quoted strings, the text
/// between them), or with none before, the first pair after [s]. `a`
/// takes the quotes and the blanks after them, or, with none there,
/// those before. Null with no pair, and for `i` an empty one.
Span? quoted(Texts t, Spot s, String quote, {required bool inner}) {
  final f = t.flat(s.entry);
  final start = f.lineStart(s.offset);
  final end = f.lineEnd(s.offset);
  final text = f.text;
  final at = <int>[
    for (
      var o = text.indexOf(quote, start);
      o >= 0 && o < end;
      o = text.indexOf(quote, o + 1)
    )
      if (o == start || text[o - 1] != r'\') o,
  ];
  final before = at.where((o) => o < s.offset).length;
  final on = at.indexOf(s.offset);
  final first = switch (on) {
    >= 0 => on - on % 2,
    _ when before > 0 => before - 1,
    _ => 0,
  };
  if (first + 1 >= at.length) return null;
  final (open, close) = (at[first], at[first + 1]);
  if (inner) {
    return open + 1 < close ? _span(s.entry, open + 1, f.before(close)) : null;
  }
  var (from, to) = (open, close);
  final after = f.after(close);
  if (after < end && f.classAt(after) == WordClass.blank) {
    to = _run(f, after, big: false).$2;
  } else if (open > start && f.classAt(f.before(open)) == WordClass.blank) {
    from = _run(f, f.before(open), big: false).$1;
  }
  return _span(s.entry, from, to);
}

/// `i(` and `a(` (and the other brackets, [open] and [close]): the pair
/// round [s] in its entry, nested pairs of the same kind counted, [s] on
/// either bracket being in it; with none round it, the first pair after
/// [s] on its logical line. `a` takes both brackets. `i` takes what is
/// between, less the line break just inside each when a bracket sits on
/// its own line, as Vim's `i{` leaves those. Null with no pair, and for
/// `i` an empty one.
Span? bracketed(
  Texts t,
  Spot s,
  String open,
  String close, {
  required bool inner,
}) {
  final f = t.flat(s.entry);
  final text = f.text;
  final o = s.offset;
  var from = text.startsWith(open, o) ? o : _unclosed(text, o, open, close);
  var to = from == null ? null : _closing(text, from, open, close);
  if (to == null) {
    final end = f.lineEnd(o);
    for (var i = text.indexOf(open, o); i >= 0 && i < end;) {
      to = _closing(text, i, open, close);
      if (to != null) {
        from = i;
        break;
      }
      i = text.indexOf(open, i + 1);
    }
  }
  if (from == null || to == null) return null;
  if (!inner) return _span(s.entry, from, to);
  var first = from + 1;
  if (f.isBreak(first) && first < to) first++;
  final last = f.lineStart(to);
  final alone = last > first && text.substring(last, to).trim().isEmpty;
  final stop = alone ? last - 1 : to;
  if (first >= stop) return null;
  return _span(s.entry, first, f.stop(stop - 1));
}

/// Where the [open] bracket that [o] is inside starts, looking back from
/// [o] over pairs closed before it; null with none. On a [close] bracket,
/// the one it closes.
int? _unclosed(String text, int o, String open, String close) {
  var depth = 0;
  for (var i = o - 1; i >= 0; i--) {
    if (text.startsWith(close, i)) {
      depth++;
    } else if (text.startsWith(open, i)) {
      if (depth == 0) return i;
      depth--;
    }
  }
  return null;
}

/// Where the [close] bracket closing the [open] one at [from] is; null
/// with none.
int? _closing(String text, int from, String open, String close) {
  var depth = 0;
  for (var i = from + 1; i < text.length; i++) {
    if (text.startsWith(open, i)) {
      depth++;
    } else if (text.startsWith(close, i)) {
      if (depth == 0) return i;
      depth--;
    }
  }
  return null;
}

/// The run of one [WordClass] [offset] is in, inside its line (of what
/// isn't blank, with [big]): its first grapheme's start and its last's.
(int, int) _run(FlatText f, int offset, {required bool big}) {
  if (f.isBreak(offset)) return (offset, offset);
  final kind = f.classAt(offset, big: big);
  final start = f.lineStart(offset);
  final end = f.lineEnd(offset);
  var from = offset;
  while (from > start && f.classAt(f.before(from), big: big) == kind) {
    from = f.before(from);
  }
  var to = offset;
  while (f.after(to) < end && f.classAt(f.after(to), big: big) == kind) {
    to = f.after(to);
  }
  return (from, to);
}

Span _span(int entry, int from, int to) =>
    (from: (entry: entry, offset: from), to: (entry: entry, offset: to));
