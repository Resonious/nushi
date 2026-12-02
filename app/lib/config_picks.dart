import 'package:flutter/foundation.dart';

import 'package:nushi/chat.dart';
import 'package:nushi/gen/nushi/v1/nushi.pb.dart';

/// The values picked in a chat's mode, model and effort pills whose call
/// is still asked (ADR 0153): SetConfigOption answers nothing, so a pill
/// shows its pick at once, from the press until the call returns, then
/// the daemon's events win. A failure puts back what the daemon says; of
/// two picks of one option the later shows, whatever the earlier's call
/// does meanwhile.
class ConfigPicks extends ChangeNotifier {
  /// Picks for the options its argument gives, as the daemon says them
  /// now.
  new(this._daemon);

  /// [chat]'s, kept as long as it is.
  factory of(ChatState chat) => _of[chat] ??= ConfigPicks(() => chat.config);
  static final _of = Expando<ConfigPicks>('config picks');

  final List<ConfigOption> Function() _daemon;
  final _picks = <String, _Pick>{};

  /// Picks [value] of option [id] through [call]: shown at once, until the
  /// call returns and the daemon says otherwise; a failure takes it back
  /// and is [call]'s to show.
  Future<void> pick(
    String id,
    String value,
    Future<void> Function() call,
  ) async {
    final p = _picks[id] = _Pick(value);
    notifyListeners();
    try {
      await call();
    } on Object {
      if (_picks[id] == p) {
        _picks.remove(id);
        notifyListeners();
      }
      rethrow;
    }
    // Returned: it shows until the daemon's value moves from what it was
    // now (its event may come after the answer, or came before it).
    p.daemonHad = _daemon().where((o) => o.id == id).firstOrNull?.current;
  }

  /// [options] as the pills show them: each with its pick in its current
  /// value's place while that holds.
  List<ConfigOption> shown(List<ConfigOption> options) {
    if (_picks.isEmpty) return options;
    return [
      for (final o in options)
        switch (_picks[o.id]) {
          null => o,
          final p when p.daemonHad != null && o.current != p.daemonHad =>
            // The daemon spoke since the call returned: it wins.
            (_picks..remove(o.id), o).$2,
          final p => o.deepCopy()..current = p.value,
        },
    ];
  }
}

class _Pick {
  new(this.value);

  final String value;

  /// The daemon's value when the call returned; null while it's asked.
  String? daemonHad;
}
