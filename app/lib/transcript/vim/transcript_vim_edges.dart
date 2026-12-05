import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:nushi/transcript/vim/transcript_cursor.dart';
import 'package:nushi/transcript/vim/transcript_flat.dart';
import 'package:nushi/transcript/vim/transcript_text.dart';

/// The transcript's scroll physics: the platform's (its parent, from the
/// scroll configuration), but a selection's edge past the view doesn't
/// scroll it while [byKeys] is on, the keys moving the selection (Vim
/// keys' mode). Read live: one object always, so the mode coming and
/// going never swaps the scroll position. Off, an edge sent off screen
/// would start the drag's auto-scroll.
class TranscriptScrollPhysics extends ScrollPhysics {
  const new(this.byKeys, {super.parent});

  final ValueListenable<bool> byKeys;

  @override
  TranscriptScrollPhysics applyTo(ScrollPhysics? ancestor) =>
      TranscriptScrollPhysics(byKeys, parent: buildParent(ancestor));

  @override
  bool get allowSelectionEdgeScrolling =>
      !byKeys.value && super.allowSelectionEdgeScrolling;
}

/// The transcript's root selection delegate, read from [underArea]: a
/// context directly under its `SelectionArea` and above its scroll view,
/// where the delegate is Flutter's [StaticSelectionContainerDelegate]
/// (the scroll view's own is a private type that tracks drags). Selecting
/// through it is not a public contract of Flutter's: the canary test
/// fails on an upgrade that changes it. Null, and an assert, otherwise.
SelectionContainerDelegate? rootDelegate(BuildContext underArea) {
  final registrar = SelectionContainer.maybeOf(underArea);
  assert(
    registrar is StaticSelectionContainerDelegate,
    'the transcript selects through the delegate directly under its '
    'SelectionArea, not ${registrar.runtimeType}',
  );
  return registrar is StaticSelectionContainerDelegate ? registrar : null;
}

/// Where a selection's start edge goes to take in the character whose
/// glyph box is [glyph] (global): just inside its left, level with its
/// middle.
Offset startPoint(Rect glyph) => Offset(glyph.left + .5, glyph.center.dy);

/// Where a selection's end edge goes to take in [glyph]'s character: just
/// inside its right. A caret's past the line's end overshoots to the
/// paragraph's end on its widest line.
Offset endPoint(Rect glyph) => Offset(glyph.right - .5, glyph.center.dy);

/// Selects from [anchor] to [cursor] of [walk], both characters included
/// whichever comes first (Vim's Visual mode), through [root]: the
/// selection cleared, then both edges, the cursor's first, or the
/// anchor's with [anchorFirst]. The first must be on screen ([reveal]
/// the cursor first): the first edge after a clear, sent off screen, is
/// put at the content's start by the scroll view. The other may be
/// anywhere while [TranscriptScrollPhysics] holds the edge scrolling off.
void selectSpots(
  SelectionContainerDelegate root,
  TranscriptWalk walk, {
  required Spot anchor,
  required Spot cursor,
  bool anchorFirst = false,
}) {
  final cursorStarts = !spotBefore(anchor, cursor);
  final from = cursorStarts ? cursor : anchor;
  final to = cursorStarts ? anchor : cursor;
  final start = SelectionEdgeUpdateEvent.forStart(
    globalPosition: startPoint(glyphAt(walk, from)),
  );
  final end = SelectionEdgeUpdateEvent.forEnd(
    globalPosition: endPoint(glyphAt(walk, to)),
  );
  root.dispatchSelectionEvent(const ClearSelectionEvent());
  (cursorStarts != anchorFirst ? [start, end] : [end, start]).forEach(
    root.dispatchSelectionEvent,
  );
}

/// Clears the selection [root] holds.
void clearSpots(SelectionContainerDelegate root) =>
    root.dispatchSelectionEvent(const ClearSelectionEvent());

/// The lines of room [reveal] keeps round the cursor, as Vim's
/// `scrolloff`.
const revealRoom = 3;

/// Scrolls [spot]'s character of [walk] into view with [revealRoom]
/// lines' room round it: the transcript and a code block's sideways
/// scroll in one call. A transcript following its bottom is held first by
/// the caller, or the follower takes it back down.
void reveal(TranscriptWalk walk, Spot spot) {
  final text = walk.text(spot.entry);
  final (paragraph, _) = text.local(spot.offset);
  final glyph = text.localGlyph(spot.offset);
  paragraph.showOnScreen(rect: glyph.inflate(revealRoom * glyph.height));
}

/// The box [column] (the transcript's) is seen through, in global
/// coordinates: its scroll view's.
Rect viewOf(RenderBox column) {
  final view = RenderAbstractViewport.of(column) as RenderBox;
  return MatrixUtils.transformRect(
    view.getTransformTo(null),
    Offset.zero & view.size,
  );
}

/// Whether [spot]'s character of [walk] is seen: its middle inside
/// [view] and inside the scroll view nearest it (a code block's own).
bool shows(TranscriptWalk walk, Spot spot, Rect view) {
  final text = walk.text(spot.entry);
  final middle = text.glyph(spot.offset).center;
  if (!view.contains(middle)) return false;
  final (paragraph, _) = text.local(spot.offset);
  final inner = RenderAbstractViewport.maybeOf(paragraph);
  if (inner is! RenderBox) return true;
  final box = inner! as RenderBox;
  return MatrixUtils.transformRect(
    box.getTransformTo(null),
    Offset.zero & box.size,
  ).contains(middle);
}

/// What a selection was sent from ([selectSpots]): its ends' glyphs and
/// their entries' paragraphs and texts, by identity. Flutter's selection
/// keeps stale global points when a layout above shifts or a selected
/// paragraph's text changes, so a change in any means it may no longer
/// show what was sent, and it is sent again.
@immutable
class SentSelection {
  const new _(this.anchor, this.cursor, this.parts);

  /// The selection from [anchor] to [cursor] of [w], as laid out now.
  factory of(TranscriptWalk w, Spot anchor, Spot cursor) =>
      SentSelection._(glyphAt(w, anchor), glyphAt(w, cursor), [
        for (final e in {anchor.entry, cursor.entry})
          for (final p in w.text(e).parts) ...[p.paragraph, p.paragraph.text],
      ]);

  final Rect anchor;
  final Rect cursor;
  final List<Object> parts;

  @override
  bool operator ==(Object other) =>
      other is SentSelection &&
      other.anchor == anchor &&
      other.cursor == cursor &&
      other.parts.length == parts.length &&
      Iterable<int>.generate(parts.length)
          .every((i) => identical(other.parts[i], parts[i]));

  @override
  int get hashCode => Object.hash(anchor, cursor, parts.length);
}
