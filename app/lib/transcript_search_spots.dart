import 'package:flutter/rendering.dart';
import 'package:markdown_view/markdown_view.dart' show TextMark;
import 'package:nushi/transcript_flat.dart';
import 'package:nushi/transcript_screen_motions.dart';
import 'package:nushi/transcript_text.dart';

// Where the transcript's Vim keys' search puts the cursor: on a find's
// match (its TextMark, as the find bar's matcher found it). It reads the
// entry the match is in alone.

/// The key of the entry a find's match [key] (`<entry> <n>`) is in.
String hitEntry(String key) => key.substring(0, key.lastIndexOf(' '));

/// The first character of [mark], a find's match, in [w]: the character
/// it begins with; folded away (a closed row's), or begun in a widget
/// span's own paragraph (a file chip's), the character nearest its box's
/// top left. Null when its entry isn't laid out in [w].
Spot? hitSpot(TranscriptWalk w, TextMark mark) {
  final e = w.indexOf(hitEntry(mark.key));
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
