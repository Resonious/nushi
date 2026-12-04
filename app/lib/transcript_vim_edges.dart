import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:nushi/transcript_cursor.dart';
import 'package:nushi/transcript_flat.dart';
import 'package:nushi/transcript_text.dart';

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
/// selection cleared, then both edges, the cursor's first. The cursor's
/// must be on screen ([reveal] it first): the first edge after a clear,
/// sent off screen, is put at the content's start by the scroll view.
/// The anchor's may be anywhere while [TranscriptScrollPhysics] holds
/// the edge scrolling off.
void selectSpots(
  SelectionContainerDelegate root,
  TranscriptWalk walk, {
  required Spot anchor,
  required Spot cursor,
}) {
  final cursorFirst = !spotBefore(anchor, cursor);
  final from = cursorFirst ? cursor : anchor;
  final to = cursorFirst ? anchor : cursor;
  final start = SelectionEdgeUpdateEvent.forStart(
    globalPosition: startPoint(glyphAt(walk, from)),
  );
  final end = SelectionEdgeUpdateEvent.forEnd(
    globalPosition: endPoint(glyphAt(walk, to)),
  );
  root.dispatchSelectionEvent(const ClearSelectionEvent());
  (cursorFirst ? [start, end] : [end, start]).forEach(
    root.dispatchSelectionEvent,
  );
}

/// Clears the selection [root] holds.
void clearSpots(SelectionContainerDelegate root) =>
    root.dispatchSelectionEvent(const ClearSelectionEvent());

/// Scrolls [spot]'s character of [walk] into view with three lines'
/// room round it: the transcript and a code block's sideways scroll in
/// one call. A transcript following its bottom is held first by the
/// caller, or the follower takes it back down.
void reveal(TranscriptWalk walk, Spot spot) {
  final text = walk.text(spot.entry);
  final (paragraph, _) = text.local(spot.offset);
  final glyph = text.localGlyph(spot.offset);
  paragraph.showOnScreen(rect: glyph.inflate(3 * glyph.height));
}
