import 'dart:async';

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart' show WidgetsBinding;

import 'package:nushi/chats/chat.dart';
import 'package:nushi/daemon/daemon.dart';
import 'package:nushi/motion/bottom_follower.dart';
import 'package:nushi/transcript/scroll_anchor.dart';

// A transcript put back where it was read as the app last quit (ADR
// 0154): all it holds of the anchor, so the transcript only says when it
// opens, when it's left, when it has laid out, and asks whether it's
// still being placed.

/// What a transcript has laid out, as an anchor reads it: `column`'s
/// children from `skip` on are `entries`, the column `padTop` below the
/// list's top.
typedef AnchorLayout = ({
  RenderFlex column,
  List<Object> entries,
  double padTop,
  int skip,
});

/// A transcript's anchor: the one kept from the last launch, put back
/// once its entry is laid out and unseen until then ([placing]), and
/// where the list is read as it shows ([liveAnchor]) and as it's left
/// ([keptAnchor]).
final class TranscriptAnchor {
  new(
    this.chat,
    this._daemon,
    this._follower, {
    required this.layout,
    required this.changed,
  });

  /// The chat the transcript shows, for its whole life.
  final ChatState chat;
  final Daemon _daemon;
  final BottomFollower _follower;

  /// What the transcript has laid out; null while there's none to read
  /// (not laid out, or being put back in this run by its distance from
  /// the bottom, [ChatState.kept]).
  final AnchorLayout? Function() layout;

  /// Builds the transcript again, if it's still there.
  final void Function() changed;

  /// Where the list is to be put back, while it fills in and pages to
  /// there; and whether a page was asked for it.
  ScrollAnchor? _anchor;
  bool _paged = false;

  /// Whether the list is being put back at an anchor, unseen till then.
  bool get placing => _anchor != null;

  /// The item the list is being put back at, while it is ([placing]).
  String? get item => _anchor?.item;

  /// Opens on the anchor kept from the last launch, unless the chat goes
  /// back to where it was left in this run ([inRun]) or needs you; from
  /// then on [anchorOf] asks this one. Whether it holds the list for it.
  bool open({required bool inRun}) {
    final kept = keptAnchor[chat];
    keptAnchor[chat] = null;
    liveAnchor[chat] = now;
    if (inRun || kept == null || chat.waiting) return false;
    _follower.hold();
    _anchor = kept;
    return true;
  }

  /// Keeps where the list is as it's left, for the next launch
  /// ([keptAnchor], saved as the app goes to the back or quits).
  void leave() {
    keptAnchor[chat] = now();
    if (liveAnchor[chat] == now) liveAnchor[chat] = null;
  }

  /// Where the list is read now ([ScrollAnchor]): null at its bottom,
  /// following it.
  ScrollAnchor? now() {
    if (_anchor case final a?) return a;
    final s = _follower.scroll;
    final l = layout();
    if (_follower.following ||
        _follower.gliding ||
        !s.hasClients ||
        l == null) {
      return null;
    }
    return anchorIn(
      l.column,
      l.entries,
      top: s.position.pixels,
      padTop: l.padTop,
      skip: l.skip,
      items: chat.items.length,
    );
  }

  /// Puts the list back at the anchor once its entry is laid out, unseen
  /// until then: paging to it if it's above what's loaded, once. Gone
  /// (the chat was rewound past it), the list opens at its bottom.
  void afterLayout() {
    if (_anchor == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final a = _anchor;
      final l = layout();
      if (a == null || !_follower.scroll.hasClients || l == null) return;
      final to = anchorTo(
        a,
        l.column,
        l.entries,
        padTop: l.padTop,
        skip: l.skip,
      );
      if (to != null) {
        final p = _follower.scroll.position;
        _anchor = null;
        changed();
        _follower.hold(to.clamp(p.minScrollExtent, p.maxScrollExtent));
        return;
      }
      if (!chat.loaded || chat.olderLoad != null) return; // on its way
      // Above what's built while it fills in: the next frames build it.
      if (chat.items.any((it) => it.id == a.item)) return;
      if (!_paged && chat.older > 0) {
        _paged = true;
        unawaited(
          _daemon
              .loadOlder(chat, through: [a.item], reach: true)
              .whenComplete(changed),
        );
        return;
      }
      _anchor = null;
      changed();
      _follower.follow();
    });
  }
}
