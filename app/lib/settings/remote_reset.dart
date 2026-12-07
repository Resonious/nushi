import 'package:nushi/controls/widgets.dart';
import 'package:nushi/daemon/daemon.dart';
import 'package:nushi/flutter_ui.dart';
import 'package:nushi/gen/nushi/v1/nushi.connect.client.dart';
import 'package:nushi/gen/nushi/v1/nushi.pb.dart';
import 'package:nushi/native/conventions.dart';
import 'package:nushi/settings/remote.dart' show remoteState;
import 'package:nushi/settings/remote_revoke.dart';
import 'package:nushi/settings/settings.dart';
import 'package:nushi/text/clock.dart';
import 'package:nushi/theme/theme.dart';

/// What each of remote access's files holds, as the reset says it.
const _what = {
  'remote-key.json': 'its key file',
  'devices.json': 'its list of paired phones',
  'vapid.json': "its notifications' key file",
};

/// Why remote access was reset and what to do (ADR 0034's 2026-11-22
/// amendment): which files couldn't be read, Pair your phones again, and
/// where the old files went; [RemoteResetLine] names them under it.
String resetWords(RemoteReset r) {
  final what = [
    for (final f in r.files) _what[f.split('.unreadable-').first] ?? f,
  ];
  final which = switch (what) {
    [] => 'a file of it',
    [final one] => one,
    _ => '${what.sublist(0, what.length - 1).join(', ')} and ${what.last}',
  };
  final kept = switch (r.files) {
    [] => '',
    [_] => ' The old file is kept in the data folder as:',
    _ => ' The old files are kept in the data folder as:',
  };
  return "Remote access was reset because $which couldn't be read. "
      'Pair your phones again.$kept';
}

/// A reset by hand's words (ADR 0159), a paragraph each: when it was, the
/// devices still to pair again and the kept ones still to move; or,
/// unfinished, that pairing waits for Finish.
List<String> handResetWords(RemoteReset r) {
  if (r.unfinished) {
    return ['The reset didn’t finish. No phone can pair until it does.'];
  }
  final machine = conventions.machine;
  // A kept device that hasn't come to the new id: its channel may have
  // ended before it heard it, and then it dials the old one.
  final moving = r.notMoved.length == 1
      ? 'On ${r.notMoved.single}: reopen Nushi. If this notice still names it, '
            'forget this $machine there and pair again.'
      : 'On ${listed(r.notMoved)}: reopen Nushi. If this notice still names '
            'one, forget this $machine on it and pair it again.';
  return [
    'Remote access was reset on ${shortDate(r.at, clock())}.',
    if (r.pairAgain.isNotEmpty) pairAgainStep(r.pairAgain),
    if (r.notMoved.isNotEmpty) moving,
  ];
}

/// A device id no device has (they're hex): Finish names it, so a reset
/// that finished meanwhile is refused ("that device isn't paired") rather
/// than started over, as an empty one would.
const _finishOnly = 'finish';

/// Settings › Remote access's line saying remote access was reset, at the
/// top of its first group, its icon and words on a soft fill, so it can't
/// be missed. A file that couldn't be read: in the failure's red, the old
/// files' names under the words in code's type, each on a line, until a
/// phone is paired again. A reset by hand (ADR 0159): in the warning's
/// amber, the devices to pair again, until they have; unfinished, in red,
/// with Finish.
class RemoteResetLine extends StatelessWidget {
  const new(this.reset, {this.client, super.key});

  final RemoteReset reset;

  /// For Finish; null where there's none to press.
  final NushiServiceClient? client;

  @override
  Widget build(BuildContext context) {
    final theme = NushiTheme.of(context);
    final t = theme.t;
    final warning = reset.byHand && !reset.unfinished;
    final ink = warning ? t.needs : t.crashed;
    final client = this.client;
    return ColoredBox(
      color: warning ? t.needsSoft : t.crashedSoft,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 8,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 1),
              child: Icon(
                warning ? Icons.warning_amber_rounded : Icons.error_outline,
                size: 16,
                color: ink,
              ),
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 4,
                children: [
                  if (reset.byHand)
                    for (final p in handResetWords(reset))
                      Text(p, style: theme.ui(ink))
                  else
                    Text(resetWords(reset), style: theme.ui(ink)),
                  if (!reset.byHand)
                    for (final f in reset.files)
                      Text(f, style: theme.code(t.crashed, size: 12)),
                ],
              ),
            ),
            if (reset.unfinished && client != null)
              Button(
                label: 'Finish',
                onPressed: () =>
                    client.resetRemote(ResetRemoteRequest(lost: _finishOnly)),
              ),
          ],
        ),
      ),
    );
  }
}

/// Says once, in a failure toast, that remote access was reset, the first
/// time the app sees a reset while remote access is on; [remoteResetToasted]
/// keeps which one, so a later launch says nothing more of it. Its
/// Settings button opens Settings › Remote access, which says it until a
/// phone is paired again.
class RemoteResetToast extends StatefulWidget {
  const new(this.daemon, {required this.child, super.key});

  final Daemon daemon;
  final Widget child;

  @override
  State<RemoteResetToast> createState() => _RemoteResetToastState();
}

class _RemoteResetToastState extends State<RemoteResetToast> {
  @override
  void initState() {
    super.initState();
    remoteState.addListener(_changed);
    _changed();
  }

  @override
  void dispose() {
    remoteState.removeListener(_changed);
    super.dispose();
  }

  void _changed() {
    final r = remoteState.value;
    // A reset by hand was the user's own, said in its dialog.
    if (r == null || !r.on || !r.hasWasReset() || r.wasReset.byHand) return;
    final at = r.wasReset.at.toInt();
    if (at == remoteResetToasted.value) return;
    remoteResetToasted.value = at;
    // After the frame: a remote event can come as the tree builds.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      showFailure(
        Toasts.maybeOf(context),
        'Remote access was reset. Pair your phones again.',
        key: const ValueKey('remote-reset'),
        duration: const Duration(seconds: 10),
        action: (
          label: 'Settings',
          onPressed: () =>
              widget.daemon.openSettings(section: SettingsSection.remote),
        ),
      );
    });
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
