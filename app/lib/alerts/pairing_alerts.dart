import 'dart:async';

import 'package:nushi/alerts/alerts.dart';
import 'package:nushi/native/conventions.dart';
import 'package:nushi/native/native.dart';
import 'package:nushi/settings/remote.dart' show remoteState;

/// The chat a pairing's notification names, which no chat id can be: a
/// click on it opens Settings › Remote access ([ChatAlerts]).
const remoteAlertTarget = ':remote';

/// A notification for each device paired without this Mac's Allow (ADR
/// 0159), once per run of the app: the row and the pairing dialog say it
/// where they show; this is for when they don't. It goes whatever
/// Settings › General's notification switches say: it's rare, and about
/// who can reach the Mac.
class PairingAlerts {
  new({AlertCenter? center}) : center = center ?? native.alerts {
    remoteState.addListener(_changed);
    _changed();
  }

  final AlertCenter center;

  /// The devices notified of in this run.
  final _told = <String>{};

  void dispose() => remoteState.removeListener(_changed);

  void _changed() {
    final r = remoteState.value;
    if (r == null) return;
    for (final d in r.devices) {
      if (!d.unconfirmed || !_told.add(d.id)) continue;
      unawaited(
        center
            .post(
              id: 'paired:${d.id}',
              chat: remoteAlertTarget,
              title: 'New device paired',
              body:
                  '${d.name} was paired, but not from this '
                  '${conventions.machine}. If it isn’t yours, revoke it in '
                  'Settings › Remote access.',
              sound: true,
            )
            .then((_) {}, onError: (Object _) => _told.remove(d.id)),
      );
    }
  }
}
