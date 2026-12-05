import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:nushi/transcript/vim/transcript_flat.dart';
import 'package:nushi/transcript/vim/transcript_text.dart';

/// Where the transcript's cursor stands: an entry, by its key, and an
/// offset in the entry's flattened text (`FlatText`). Not a render object
/// or a paragraph's index, so it outlives a paragraph splitting into a
/// list. Visual mode's anchor is one too.
@immutable
class TranscriptCursor {
  const new(this.entry, this.offset, {this.index = 0});

  /// The cursor at [spot] of [walk].
  factory at(TranscriptWalk walk, Spot spot) =>
      TranscriptCursor(walk.keys[spot.entry], spot.offset, index: spot.entry);

  /// The entry's key.
  final String entry;

  /// Where in the entry's flattened text.
  final int offset;

  /// Where the entry stood in the column when the cursor was put there:
  /// where it goes when its entry does (a failed send dropped, a run's
  /// key changing).
  final int index;

  /// This cursor in [walk]: its entry's offset moved onto a stop. With
  /// its entry gone, the first character of the entry now at [index]
  /// (the nearest one with text, later ones first). Null with no text in
  /// the transcript.
  Spot? spotIn(TranscriptWalk walk) {
    if (walk.length == 0) return null;
    final i = walk.indexOf(entry);
    if (i >= 0 && !walk.flat(i).isEmpty) {
      return (entry: i, offset: walk.flat(i).stop(offset));
    }
    final from = (i >= 0 ? i : index).clamp(0, walk.length - 1);
    for (var j = from; j < walk.length; j++) {
      if (!walk.flat(j).isEmpty) return (entry: j, offset: 0);
    }
    for (var j = from - 1; j >= 0; j--) {
      if (!walk.flat(j).isEmpty) return (entry: j, offset: 0);
    }
    return null;
  }

  @override
  bool operator ==(Object other) =>
      other is TranscriptCursor &&
      other.entry == entry &&
      other.offset == offset;

  @override
  int get hashCode => Object.hash(entry, offset);

  @override
  String toString() => 'TranscriptCursor($entry, $offset)';
}

/// The character at [spot] of [walk], its glyph's box in global
/// coordinates (a chip's whole box; a caret's on an empty line).
Rect glyphAt(TranscriptWalk walk, Spot spot) =>
    walk.text(spot.entry).glyph(spot.offset);

/// Whether [a] comes before [b] in reading order.
bool spotBefore(Spot a, Spot b) =>
    a.entry < b.entry || (a.entry == b.entry && a.offset < b.offset);

/// Where the transcript's cursor is drawn (`cursorBox`), in its column's
/// coordinates: the character's `rect`, the box of the scroll view
/// nearest it that cuts it off (`clip`: the transcript's, or a code
/// block's sideways one), and whether the character is a chip (`chip`),
/// which takes a ring round it in place of a block.
typedef CursorBox = ({Rect rect, Rect? clip, bool chip});

/// The [CursorBox] of [spot]'s character of [walk], in [column]'s
/// coordinates. At a line's end, where a caret has no width, the block
/// is half as wide as the line is high.
CursorBox cursorBox(TranscriptWalk walk, Spot spot, RenderBox column) {
  final text = walk.text(spot.entry);
  final (paragraph, _) = text.local(spot.offset);
  var glyph = text.localGlyph(spot.offset);
  if (glyph.width == 0) {
    glyph = Rect.fromLTWH(
      glyph.left,
      glyph.top,
      glyph.height / 2,
      glyph.height,
    );
  }
  final flat = text.flat.text;
  final view = switch (RenderAbstractViewport.maybeOf(paragraph)) {
    final RenderBox box => box,
    _ => null,
  };
  return (
    rect: MatrixUtils.transformRect(paragraph.getTransformTo(column), glyph),
    clip: view == null
        ? null
        : MatrixUtils.transformRect(
            view.getTransformTo(column),
            Offset.zero & view.size,
          ),
    chip:
        spot.offset < flat.length &&
        flat.codeUnitAt(spot.offset) == PlaceholderSpan.placeholderCodeUnit,
  );
}
