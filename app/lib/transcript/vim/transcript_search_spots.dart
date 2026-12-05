import 'package:flutter/rendering.dart';
import 'package:markdown_view/markdown_view.dart' show TextMark;
import 'package:nushi/transcript/vim/transcript_cursor.dart';
import 'package:nushi/transcript/vim/transcript_flat.dart';
import 'package:nushi/transcript/vim/transcript_screen_motions.dart';
import 'package:nushi/transcript/vim/transcript_text.dart';
import 'package:nushi/transcript/vim/transcript_text_objects.dart';

// Where the transcript's Vim keys' search puts the cursor: on a find's
// match (its TextMark, as the find bar's matcher found it), and which
// match after or before the cursor `n`, `N` and `*` go to. Each reads the
// entry the match or the cursor is in alone.

/// The key of the entry a find's match [key] (`<entry> <n>`) is in.
String _hitEntry(String key) => key.substring(0, key.lastIndexOf(' '));

/// The first character of [mark], a find's match, in [w]: the character
/// it begins with; folded away (a closed row's), or begun in a widget
/// span's own paragraph (a file chip's), the character nearest its box's
/// top left. Null when its entry isn't laid out in [w].
Spot? hitSpot(TranscriptWalk w, TextMark mark) {
  final e = w.indexOf(_hitEntry(mark.key));
  if (e < 0) return null;
  final text = w.text(e);
  if (mark.start case (final paragraph, final offset)) {
    for (final (i, part) in text.parts.indexed) {
      if (identical(part.paragraph, paragraph)) {
        return (entry: e, offset: text.flat.stop(text.offsetIn(i, offset)));
      }
    }
  }
  final (box, rect) = mark.place;
  if (!box.attached) return null;
  final global = MatrixUtils.transformRect(box.getTransformTo(null), rect);
  return spotAt(w, global.topLeft + const Offset(1, 1));
}

/// The word `*` looks for at [s]: the word [s] is on, else the next one
/// after it on its logical line, a word being a run of letters, digits,
/// marks and `_` (or of Han, Hiragana or Katakana). Null with none.
Span? searchWord(Texts t, Spot s) {
  final f = t.flat(s.entry);
  final end = f.lineEnd(s.offset);
  var at = s.offset;
  while (at < end && !_wordy(f.classAt(at))) {
    at = f.after(at);
  }
  if (at >= end) return null;
  return innerWord(t, (entry: s.entry, offset: at));
}

/// [span]'s text, its last character included.
String spanText(Texts t, Span span) {
  final f = t.flat(span.from.entry);
  return f.text.substring(span.from.offset, f.after(span.to.offset));
}

/// Which of [marks] (a find's, in reading order) is the first after [s]
/// in [w] ([by] 1, down the text) or the last before it (-1), as Vim's
/// `n` and `N` look from the cursor; null with none that way. A match in
/// another entry is placed by its entry's index alone; only those in
/// [s]'s entry are read, so it walks [s]'s entry alone.
int? hitNear(
  TranscriptWalk w,
  Spot s,
  List<TextMark> marks, {
  required int by,
}) {
  final index = {for (final (i, k) in w.keys.indexed) k: i};
  final order = by > 0
      ? marks.indexed
      : [for (var i = marks.length - 1; i >= 0; i--) (i, marks[i])];
  for (final (i, m) in order) {
    final e = index[_hitEntry(m.key)];
    if (e == null || (e - s.entry) * by < 0) continue;
    if (e != s.entry) return i;
    final at = hitSpot(w, m);
    if (at != null && (by > 0 ? spotBefore(s, at) : spotBefore(at, s))) {
      return i;
    }
  }
  return null;
}

bool _wordy(WordClass c) => switch (c) {
  WordClass.word ||
  WordClass.han ||
  WordClass.hiragana ||
  WordClass.katakana => true,
  _ => false,
};
