import 'package:fixnum/fixnum.dart';
import 'package:nushi/controls/widgets.dart';
import 'package:nushi/daemon/daemon.dart';
import 'package:nushi/daemon/restart_daemon.dart';
import 'package:nushi/flutter_ui.dart';
import 'package:nushi/gen/nushi/v1/nushi.connect.client.dart';
import 'package:nushi/gen/nushi/v1/nushi.pb.dart';
import 'package:nushi/native/conventions.dart';
import 'package:nushi/settings/remote.dart' show remoteState;
import 'package:nushi/text/clock.dart';
import 'package:nushi/theme/theme.dart';

/// The daemon's API from which it knows ResetRemote (ADR 0159).
const resetRemoteApi = 164;

/// Whether [daemon] knows ResetRemote; a section built without one (a test
/// of the section alone) takes it as the app's own.
bool resetsRemote(Daemon? daemon) =>
    daemon == null || daemon.daemonApi >= resetRemoteApi;

/// Settings › Forget this Mac, its spaces unbreakable so a wrap never
/// splits the path.
String get forgetThisMachine =>
    'Settings\u00a0›\u00a0Forget\u00a0this\u00a0${conventions.machine}';

/// The step for each device to pair again after a reset: Forget this Mac
/// first, as until then whoever has the old keys may answer it as this
/// Mac (ADR 0159).
String pairAgainStep(Iterable<String> names) =>
    'On ${listed(names)}: $forgetThisMachine first, then pair again.';

/// Names as a sentence lists them: "A", "A and B", "A, B and C".
String listed(Iterable<String> names) {
  final n = names.toList();
  return switch (n) {
    [] => '',
    [final one] => one,
    _ => '${n.sublist(0, n.length - 1).join(', ')} and ${n.last}',
  };
}

/// Revoke's dialog (ADR 0159): Revoke, or Revoke and reset for a lost
/// or stolen [lost], from [devices] as they were when it was pressed; or,
/// with no [lost], Start over. Its words come from that snapshot, and the
/// done step's from the daemon's reply.
Future<void> resetAsking(
  BuildContext context,
  NushiServiceClient client, {
  required List<Device> devices,
  required VoidCallback pair,
  Device? lost,
  Daemon? daemon,
}) => showDialog<void>(
  context: context,
  builder: (_) => RevokeDialog(
    client,
    devices: List.of(devices),
    lost: lost,
    daemon: daemon,
    pair: pair,
  ),
);

/// The dialog [resetAsking] shows.
class RevokeDialog extends StatefulWidget {
  const new(
    this.client, {
    required this.devices,
    required this.pair,
    this.lost,
    this.daemon,
    super.key,
  });

  final NushiServiceClient client;

  /// The devices as the dialog opened.
  final List<Device> devices;

  /// The device revoked; null for Start over.
  final Device? lost;
  final Daemon? daemon;

  /// Opens the pairing dialog, once this one has closed.
  final VoidCallback pair;

  @override
  State<RevokeDialog> createState() => _RevokeDialogState();
}

class _RevokeDialogState extends State<RevokeDialog> {
  /// The daemon's reply, once the reset is done.
  ResetRemoteResponse? _done;

  /// The press that runs, 'reset' or 'revoke': the other buttons wait,
  /// faded, while the pressed one shows its spinner.
  String? _running;

  Device? get _lost => widget.lost;

  /// Whether d would be kept, as the daemon decides it when the press
  /// comes (the done step says what it did): never one paired from
  /// somewhere else.
  bool _keeps(Device d) =>
      _lost != null &&
      d.connected &&
      d.paired < _lost!.paired &&
      !d.unconfirmed;

  Iterable<Device> get _others =>
      widget.devices.where((d) => d.id != _lost?.id);

  Future<void> _reset() => _run('reset', () async {
    final done = await widget.client.resetRemote(
      ResetRemoteRequest(lost: _lost?.id ?? ''),
    );
    if (mounted) setState(() => _done = done);
  });

  Future<void> _revoke() => _run('revoke', () async {
    await widget.client.revokeDevice(RevokeDeviceRequest(id: _lost!.id));
    if (mounted) Navigator.pop(context);
  });

  /// Runs [call] with the other buttons off; its error is the pressed
  /// button's to show.
  Future<void> _run(String which, Future<void> Function() call) async {
    setState(() => _running = which);
    try {
      await call();
    } finally {
      if (mounted) setState(() => _running = null);
    }
  }

  /// [press], unless another press than [which] runs.
  Future<void> Function()? _unless(
    String which,
    Future<void> Function() press,
  ) => _running == null || _running == which ? press : null;

  @override
  Widget build(BuildContext context) {
    final daemon = widget.daemon;
    // The old daemon's form turns into the reset's once it restarts, and
    // Pair a phone follows remote access's switch.
    return ListenableBuilder(
      listenable: Listenable.merge([remoteState, ?daemon]),
      builder: (context, _) => _build(context),
    );
  }

  Widget _build(BuildContext context) {
    final lost = _lost;
    final others = _others.toList();
    final kept = [
      for (final d in others)
        if (_keeps(d)) d.name,
    ];
    final again = [
      for (final d in others)
        // One paired from somewhere else is unpaired, not paired again.
        if (!_keeps(d) && !d.unconfirmed) d.name,
    ];
    final done = _done;
    final ask = lost == null
        ? _startOver(context, again)
        : _revokeStep(context, lost, again);
    // The done step as the snapshot foresees it, so the dialog keeps one
    // size across the press; the daemon's answer, once it comes, is what
    // shows (it grows the dialog only if it says more than foreseen).
    // A daemon without the reset has no done step to make room for.
    final foreseen = resetsRemote(widget.daemon)
        ? _doneStep(context, ResetRemoteResponse(kept: kept, pairAgain: again))
        : null;
    final step = done == null ? ask : _doneStep(context, done);
    return nushiDialog(
      step.title,
      IndexedStack(
        index: done == null ? 0 : 2,
        children: [
          ask.content,
          foreseen?.content ?? const SizedBox.shrink(),
          if (done != null) step.content else const SizedBox.shrink(),
        ],
      ),
      step.actions,
    );
  }

  Button _cancel(BuildContext context) => Button(
    label: 'Cancel',
    roomFor: const ['Cancel', 'Done'],
    autofocus: true,
    onPressed: _running != null ? null : () => Navigator.pop(context),
  );

  /// Start over's question.
  _Step _startOver(BuildContext context, List<String> again) {
    final theme = NushiTheme.of(context);
    final body = theme.ui(theme.t.text);
    final machine = conventions.machine;
    return (
      title: 'Reset remote access?',
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 8,
        children: [
          Text(
            'This $machine gets new remote access keys, and every device is '
            'unpaired.',
            style: body,
          ),
          Text(
            'Use it when a device or these keys may be in someone else’s '
            'hands.',
            style: body,
          ),
          if (again.isNotEmpty)
            Text('After a reset, pair again: ${listed(again)}.', style: body),
        ],
      ),
      actions: [
        _cancel(context),
        Button(
          label: 'Reset',
          roomFor: const ['Reset', 'Pair a phone'],
          kind: ButtonKind.destructive,
          onPressed: _reset,
        ),
      ],
    );
  }

  /// Revoke's question: Revoke, or Revoke and reset with the devices that
  /// pair again; to a daemon without the reset, Revoke alone, with Restart
  /// daemon.
  _Step _revokeStep(BuildContext context, Device lost, List<String> again) {
    final theme = NushiTheme.of(context);
    final t = theme.t;
    final machine = conventions.machine;
    final body = theme.ui(t.text);
    final canReset = resetsRemote(widget.daemon);
    final revoke = Button(
      label: 'Revoke',
      roomFor: const ['Revoke'],
      kind: canReset ? ButtonKind.secondary : ButtonKind.destructive,
      onPressed: _unless('revoke', _revoke),
    );
    final daemon = widget.daemon;
    return (
      title: 'Revoke ${lost.name}?',
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 8,
        children: [
          Text(
            '${lost.name} will no longer be able to reach this $machine.',
            style: body,
          ),
          if (canReset) ...[
            Text(
              'If it was lost or stolen, or isn’t yours, use Revoke and '
              'reset. That also replaces this $machine’s remote access keys, '
              'which it could have copied.',
              style: body,
            ),
            if (again.isNotEmpty)
              Text('After a reset, pair again: ${listed(again)}.', style: body),
          ] else
            // Restarted, the daemon is the app's own, and this dialog
            // turns into the one with Revoke and reset.
            Text(
              'If it was lost or stolen, or isn’t yours, press Restart '
              'daemon first. Revoke and reset then shows here.',
              style: theme.ui(t.crashed),
            ),
        ],
      ),
      actions: [
        _cancel(context),
        if (canReset) ...[
          revoke,
          Button(
            label: 'Revoke and reset',
            roomFor: const ['Revoke and reset', 'Pair a phone'],
            kind: ButtonKind.destructive,
            onPressed: _unless('reset', _reset),
          ),
        ] else ...[
          if (daemon != null)
            RestartDaemonButton(daemon, label: 'Restart daemon'),
          revoke,
        ],
      ],
    );
  }

  /// The reset's done step: what happened, from [done], then what to do;
  /// Done where Cancel was and Pair a phone where the reset's button was,
  /// Revoke's place kept empty, so nothing moves.
  _Step _doneStep(BuildContext context, ResetRemoteResponse done) {
    final theme = NushiTheme.of(context);
    final machine = conventions.machine;
    final body = theme.ui(theme.t.text);
    final lost = _lost;
    final kept = done.kept;
    final again = done.pairAgain;
    final on = remoteState.value?.on ?? false;
    return (
      title: 'Remote access was reset',
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 8,
        children: [
          Text(
            lost == null
                ? 'This $machine has new remote access keys, and every device '
                      'is unpaired.'
                : 'This $machine has new remote access keys, and ${lost.name} '
                      'can no longer reach it.',
            style: body,
          ),
          if (again.isNotEmpty) Text(pairAgainStep(again), style: body),
          if (kept.isNotEmpty)
            // A kept device reads the new notifications key only on a new
            // channel, and moves to the new id with it. Named, so one that
            // isn't the user's is seen (ADR 0159).
            Text(
              'On ${listed(kept)}: reopen Nushi, then turn notifications on '
              'again.',
              style: body,
            ),
          // Signing out doesn't end a copied token: it is replaced.
          Text(
            'If someone else used ${lost?.name ?? 'a device'}, they could '
            'have run commands on this $machine: replace tokens and keys, and '
            'check login items and anything left running.',
            style: body,
          ),
        ],
      ),
      actions: [
        Button(
          label: 'Done',
          roomFor: const ['Cancel', 'Done'],
          autofocus: true,
          onPressed: () => Navigator.pop(context),
        ),
        if (lost != null)
          const Visibility.maintain(
            visible: false,
            child: Button(
              label: 'Revoke',
              roomFor: ['Revoke'],
              onPressed: null,
            ),
          ),
        Button(
          label: 'Pair a phone',
          roomFor: [
            if (lost == null) 'Reset' else 'Revoke and reset',
            'Pair a phone',
          ],
          kind: ButtonKind.primary,
          tooltip: on ? '' : 'Turn on Remote access first',
          onPressed: on
              ? () {
                  Navigator.pop(context);
                  widget.pair();
                }
              : null,
        ),
      ],
    );
  }
}

/// A step of the dialog: its title, content and actions.
typedef _Step = ({String title, Widget content, List<Widget> actions});

/// A pairing's or a reset's date as a row and the notice say it ("Nov
/// 12"), with the year when it isn't [now]'s.
String shortDate(Int64 ms, DateTime now) {
  final at = DateTime.fromMillisecondsSinceEpoch(ms.toInt());
  final day = '${months[at.month - 1].substring(0, 3)} ${at.day}';
  return at.year == now.year ? day : '$day, ${at.year}';
}
