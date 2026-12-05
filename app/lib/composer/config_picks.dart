import 'dart:async';

import 'package:flutter/foundation.dart';

import 'package:nushi/chats/chat.dart';
import 'package:nushi/gen/nushi/v1/nushi.pb.dart';
import 'package:nushi/motion/motion.dart';

/// The values picked in a chat's mode, model and effort pills whose call
/// is still asked (ADR 0153): SetConfigOption answers nothing, so a pill
/// shows its pick at once, from the press until the call returns; then
/// until the daemon's value moves or [Waits.handover] has passed,
/// whichever is first (its event may come just after the answer, so the
/// old value doesn't flash back; an agent that kept or changed the value
/// sends none, and its value shows once the wait is over); then the
/// daemon's value shows. A failure puts back what the daemon says; of two
/// picks of one option the later shows, whatever the earlier's call does
/// meanwhile.
class ConfigPicks extends ChangeNotifier {
  /// Picks for the options its argument gives, as the daemon says them
  /// now.
  new(this._daemon);

  /// [chat]'s, kept until [forget].
  factory of(ChatState chat) => _of[chat] ??= ConfigPicks(() => chat.config);
  static final _of = Expando<ConfigPicks>('config picks');

  /// Ends [chat]'s, if it has one: its waits cancelled (the chat is gone).
  static void forget(ChatState chat) {
    _of[chat]?.dispose();
    _of[chat] = null;
  }

  final List<ConfigOption> Function() _daemon;
  final _picks = <String, _Pick>{};
  bool _disposed = false;

  /// Picks [value] of option [id] through [call]: shown at once, until the
  /// call returns and then as long as this class says; a failure takes it
  /// back and is [call]'s to show.
  Future<void> pick(
    String id,
    String value,
    Future<void> Function() call,
  ) async {
    _picks[id]?.wait?.cancel();
    final p = _picks[id] = _Pick(value);
    notifyListeners();
    try {
      await call();
    } on Object {
      _drop(id, p);
      rethrow;
    }
    if (_disposed || _picks[id] != p) return;
    // Returned: it shows until the daemon's value moves from what it is
    // now, or the wait is over.
    p
      ..returned = true
      ..daemonHad = _daemon().where((o) => o.id == id).firstOrNull?.current
      ..wait = Timer(Waits.handover, () => _drop(id, p));
  }

  void _drop(String id, _Pick p) {
    p.wait?.cancel();
    if (_disposed || _picks[id] != p) return;
    _picks.remove(id);
    notifyListeners();
  }

  /// [options] as the pills show them: each with its pick in its current
  /// value's place while that holds.
  List<ConfigOption> shown(List<ConfigOption> options) {
    if (_picks.isEmpty) return options;
    final shown = <ConfigOption>[];
    for (final o in options) {
      final p = _picks[o.id];
      if (p != null && p.returned && o.current != p.daemonHad) {
        // The daemon spoke since the call returned: it wins. Dropped here,
        // as it's built; nothing else needs telling.
        p.wait?.cancel();
        _picks.remove(o.id);
      }
      shown.add(switch (_picks[o.id]) {
        null => o,
        final p => o.deepCopy()..current = p.value,
      });
    }
    return shown;
  }

  @override
  void dispose() {
    _disposed = true;
    for (final p in _picks.values) {
      p.wait?.cancel();
    }
    _picks.clear();
    super.dispose();
  }
}

class _Pick {
  new(this.value);

  final String value;

  /// Whether its call has returned, the daemon's value then, and the
  /// most it waits after for the daemon to say it.
  bool returned = false;
  String? daemonHad;
  Timer? wait;
}
