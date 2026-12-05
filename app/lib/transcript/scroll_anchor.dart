import 'package:flutter/foundation.dart' show immutable;
import 'package:flutter/rendering.dart';

import 'package:nushi/chats/chat.dart';
import 'package:nushi/transcript/transcript_entries.dart' show entryItems;

// Where a chat's transcript was read, kept across launches as an anchor,
// never as a pixel offset (ADR 0154): an item and how far into it the
// view's top was. The app laid out anew (another width, font, a page
// more or less) still opens at that line.

/// Where a transcript's view was left: the item whose entry was at the
/// view's top ([item], its entry's first item), how far into that entry
/// the top was ([dy], logical pixels), and how many items the chat had
/// loaded ([items]), so the next load asks for as many and the item is
/// likely among them.
@immutable
final class ScrollAnchor {
  const new(this.item, this.dy, this.items);

  final String item;
  final double dy;
  final int items;

  /// The most items a kept anchor has the first load ask for.
  static const mostItems = 2000;

  /// [saved] as `app.json` holds it; null for anything else.
  static ScrollAnchor? read(Object? saved) => switch (saved) {
    {'item': final String item, 'dy': final num dy, 'items': final int n}
        when item.isNotEmpty && item.length <= 256 && dy >= 0 && n >= 0 =>
      ScrollAnchor(item, dy.toDouble(), n.clamp(0, mostItems)),
    _ => null,
  };

  Map<String, Object?> get json => {
    'item': item,
    'dy': (dy * 10).round() / 10,
    'items': items,
  };

  @override
  bool operator ==(Object other) =>
      other is ScrollAnchor &&
      other.item == item &&
      other.dy == dy &&
      other.items == items;

  @override
  int get hashCode => Object.hash(item, dy, items);
}

/// Each chat's anchor kept from the last launch until its transcript
/// opens on it, or as its transcript was left in this run.
final keptAnchor = Expando<ScrollAnchor>('kept anchor');

/// The shown transcript's anchor as it stands, by chat: the transcript
/// sets it while it shows, and its answer, null at the end, is the truth
/// then.
final liveAnchor = Expando<ScrollAnchor? Function()>('live anchor');

/// [chat]'s anchor now: its transcript's while one shows, else the one
/// kept.
ScrollAnchor? anchorOf(ChatState chat) => switch (liveAnchor[chat]) {
  final live? => live(),
  null => keptAnchor[chat],
};

/// The anchor of a list scrolled to [top] whose [entries] are [column]'s
/// children from [skip] on, the column [padTop] below the list's top:
/// the first entry whose bottom is below the top. [items] is how many
/// the chat has loaded.
ScrollAnchor? anchorIn(
  RenderFlex column,
  List<Object> entries, {
  required double top,
  required double padTop,
  required int skip,
  required int items,
}) {
  final boxes = column.getChildrenAsList();
  for (final (i, e) in entries.indexed) {
    final at = i + skip;
    if (at >= boxes.length) break;
    final box = boxes[at];
    if (!box.hasSize) break;
    final y = padTop + (box.parentData! as FlexParentData).offset.dy;
    if (y + box.size.height > top) {
      return ScrollAnchor(entryItems(e).first.id, top - y, items);
    }
  }
  return null;
}

/// Where the list scrolls to to put [anchor] back: its entry's top plus
/// its [ScrollAnchor.dy]; null while the entry isn't laid out.
double? anchorTo(
  ScrollAnchor anchor,
  RenderFlex column,
  List<Object> entries, {
  required double padTop,
  required int skip,
}) {
  final i = entries.indexWhere(
    (e) => entryItems(e).any((it) => it.id == anchor.item),
  );
  if (i < 0) return null;
  final boxes = column.getChildrenAsList();
  if (i + skip >= boxes.length || !boxes[i + skip].hasSize) return null;
  final box = boxes[i + skip];
  final y = padTop + (box.parentData! as FlexParentData).offset.dy;
  final into = anchor.dy.clamp(0, box.size.height).toDouble();
  return y + into;
}
