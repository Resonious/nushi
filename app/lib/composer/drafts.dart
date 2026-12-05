import 'dart:async';

import 'package:flutter/widgets.dart' show TextEditingValue, TextSelection;
import 'package:nushi/chats/chat.dart';
import 'package:nushi/gen/nushi/v1/nushi.pb.dart' show ImageData;
import 'package:nushi/motion/motion.dart';

/// Where [Drafts] keeps them: `drafts.json` on the Mac (drafts_mac.dart),
/// the browser's IndexedDB on the phone.
abstract interface class DraftStore {
  /// Every chat's draft as [save] kept it, by chat id.
  Future<Map<String, Map<String, Object?>>> load();

  /// Keeps [drafts], all of them, in place of what was kept.
  Future<void> save(Map<String, Map<String, Object?>> drafts);

  /// Only the boxes' text and the reply cards are kept (the phone).
  bool get textOnly;

  /// The name [image] is kept under, written now if it's new; null when it
  /// can't be kept.
  String? keepImage(ImageData image);

  /// The image kept as [name], if it's there.
  ImageData? image(String name);
}

/// Each chat's draft kept across a crash or restart: saved [delay] after
/// it stops changing, at once when it empties (sent or cleared) and on
/// [flush] (the app going to the background or quitting); put back when
/// the chat is [attach]ed, and dropped with the chat ([forget]). With
/// the composer's draft go two boxes of the chat's (ADR 0027's amendment
/// of 2026-12-02): its Changes view's commit message (`commit`), and its
/// side chat's box (`side`: its text and reply cards), which a side chat
/// of the chat takes back while its own box is empty.
final class Drafts {
  new(this.store, {this.delay = Waits.save}) {
    unawaited(_load());
  }

  final DraftStore store;
  final Duration delay;

  /// What's kept, by chat id: the last save's, or loaded and not yet put
  /// back.
  final _kept = <String, Map<String, Object?>>{};
  final _attached = <String, (ChatState, void Function())>{};

  /// The side chat whose box each chat's draft follows, by chat id.
  final _sides = <String, ChatState>{};
  final _dirty = <String>{};
  // Written to or forgotten before the load read what was kept.
  final _touched = <String>{};
  bool _loaded = false;
  bool _unread = false; // the load failed: no save until a load reads it
  bool _stale = false; // what's on disk has a draft gone since
  bool _restoring = false;
  Timer? _timer;

  /// The saves, one after another, the first after the load (so it can't
  /// write over drafts not loaded yet).
  late Future<void> _saving = loaded;

  /// Done once what was kept is loaded, or its load failed (and put back
  /// in chats attached meanwhile).
  Future<void> get loaded => _loadDone.future;
  final _loadDone = Completer<void>();

  Future<void> _load() async {
    await _read();
    _loadDone.complete();
  }

  /// Reads what was kept and puts it back in the chats attached. One that
  /// can't be read (a disk's or the browser's error; drafts.json that
  /// doesn't parse is set aside, and reads as none) leaves [_unread] set:
  /// drafts are kept in memory and nothing is saved over the store, until
  /// a save's read succeeds.
  Future<void> _read() async {
    final Map<String, Map<String, Object?>> kept;
    try {
      kept = await store.load();
    } on Object {
      _unread = true;
      _loaded = true;
      return;
    }
    _unread = false;
    // A chat written to or forgotten meanwhile wins.
    for (final MapEntry(:key, :value) in kept.entries) {
      if (_touched.contains(key)) {
        _stale = true; // its kept draft is out of date
      } else {
        _kept[key] = value;
      }
    }
    _touched.clear();
    _loaded = true;
    for (final (chat, _) in _attached.values) {
      _restore(chat);
    }
  }

  /// The chats with a draft kept.
  Iterable<String> get ids => _kept.keys;

  /// Follows [chat]'s draft, after putting back what was kept for it.
  void attach(ChatState chat) {
    final was = _attached[chat.id];
    if (identical(was?.$1, chat)) return;
    // The same chat on a new link (the phone paired again): this one now.
    if (was case (final old, final changed)?) _detach(old, changed);
    void changed() {
      _followSide(chat);
      _changed(chat);
    }

    _attached[chat.id] = (chat, changed);
    chat.draft.addListener(changed);
    chat.commitMessage.addListener(changed);
    chat.side.addListener(changed);
    _followSide(chat);
    if (_loaded) _restore(chat);
  }

  void _detach(ChatState chat, void Function() changed) {
    chat.draft.removeListener(changed);
    chat.commitMessage.removeListener(changed);
    chat.side.removeListener(changed);
    _sides.remove(chat.id)?.draft.removeListener(changed);
  }

  /// Follows the box of [chat]'s side chat, if it has one: a new one
  /// takes back what was kept of the last one's box, while its own is
  /// empty.
  void _followSide(ChatState chat) {
    final side = chat.side.value;
    final was = _sides[chat.id];
    if (identical(side, was)) return;
    final changed = _attached[chat.id]?.$2;
    if (changed == null) return;
    was?.draft.removeListener(changed);
    if (side == null) {
      _sides.remove(chat.id);
      return;
    }
    _sides[chat.id] = side;
    if (_kept[chat.id]?['side'] case final Map<String, Object?> j
        when _loaded && side.draft.isEmpty) {
      _restoring = true;
      try {
        side.draft.restore(j);
      } finally {
        _restoring = false;
      }
    }
    side.draft.addListener(changed);
  }

  /// Whether nothing is written in [chat]'s boxes that are kept.
  bool _empty(ChatState chat) =>
      chat.draft.isEmpty &&
      chat.commitMessage.text.trim().isEmpty &&
      (_sides[chat.id]?.draft.isEmpty ?? true);

  /// What's kept of [chat]'s boxes; null when nothing is written.
  Map<String, Object?>? _json(ChatState chat) {
    final commit = chat.commitMessage.value;
    final side = _sides[chat.id]?.draft;
    final j = {
      if (!chat.draft.isEmpty)
        ...chat.draft.toJson(image: store.keepImage, textOnly: store.textOnly),
      if (commit.text.trim().isNotEmpty)
        'commit': {
          'text': commit.text,
          if (commit.selection.isValid)
            'cursor': [
              commit.selection.baseOffset,
              commit.selection.extentOffset,
            ],
        },
      if (side != null && !side.isEmpty) 'side': side.toJson(textOnly: true),
      // A side chat's box kept from before, its side chat not back yet.
      if (_kept[chat.id]?['side'] case final Object kept when side == null)
        'side': kept,
    };
    return j.isEmpty ? null : j;
  }

  void _restore(ChatState chat) {
    final kept = _kept[chat.id];
    if (kept == null) return;
    _restoring = true;
    try {
      // Something written already (before the load) isn't overwritten.
      if (chat.draft.isEmpty) chat.draft.restore(kept, image: store.image);
      if (kept['commit'] case {'text': final String text} && final commit
          when chat.commitMessage.text.isEmpty) {
        final at = switch (commit['cursor']) {
          [final int b, final int e] => TextSelection(
            baseOffset: b.clamp(0, text.length),
            extentOffset: e.clamp(0, text.length),
          ),
          _ => TextSelection.collapsed(offset: text.length),
        };
        chat.commitMessage.value = TextEditingValue(text: text, selection: at);
      }
    } finally {
      _restoring = false;
    }
    _sides.remove(chat.id);
    _followSide(chat);
  }

  void _changed(ChatState chat) {
    if (_restoring) return;
    _dirty.add(chat.id);
    if (!_loaded || _unread) _touched.add(chat.id);
    _timer?.cancel();
    // Sent or cleared: off the disk now, not after a crash.
    if (_empty(chat) && _kept.containsKey(chat.id)) {
      unawaited(flush());
    } else {
      _timer = Timer(delay, () => unawaited(flush()));
    }
  }

  /// Stops following chat [id] and drops its draft (deleted or archived).
  void forget(String id) {
    if (_attached.remove(id) case (final chat, final changed)?) {
      _detach(chat, changed);
    }
    _dirty.remove(id);
    if (_kept.remove(id) != null) {
      _stale = true;
      unawaited(flush());
    } else if (!_loaded || _unread) {
      _touched.add(id);
      unawaited(flush()); // after the load, should it have one
    }
  }

  /// Saves the drafts changed since the last save, now (once loaded, and
  /// read: one whose load failed reads again first).
  Future<void> flush() {
    _timer?.cancel();
    return _saving = _saving.then((_) async {
      if (_unread) await _read();
      if (_unread) return; // kept in memory; the next save tries again
      var changed = _stale;
      _stale = false;
      for (final id in _dirty) {
        final chat = _attached[id]?.$1;
        final j = chat == null ? null : _json(chat);
        if (j == null) {
          changed |= _kept.remove(id) != null;
        } else {
          _kept[id] = j;
          changed = true;
        }
      }
      _dirty.clear();
      if (!changed) return; // an empty draft isn't written
      try {
        await store.save({..._kept});
      } on Object {
        _stale = true; // kept in memory; the next save tries again
      }
    });
  }
}
