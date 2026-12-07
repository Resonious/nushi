import 'dart:async';

import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:nushi/controls/widgets.dart';
import 'package:nushi/daemon/daemon.dart';
import 'package:nushi/flutter_ui.dart';
import 'package:nushi/gen/nushi/v1/nushi.connect.client.dart';
import 'package:nushi/gen/nushi/v1/nushi.pb.dart';
import 'package:nushi/native/conventions.dart';
import 'package:nushi/run_state.dart';
import 'package:nushi/settings/remote_reset.dart';
import 'package:nushi/settings/remote_revoke.dart';
import 'package:nushi/settings/settings_rows.dart';
import 'package:nushi/text/clock.dart';
import 'package:nushi/theme/theme.dart';
import 'package:qr/qr.dart';

/// Remote access as the daemon last said (ADR 0034); null until it has.
final ValueNotifier<Remote?> remoteState = runValue(null);

const _states = {
  'connected': 'Connected',
  'connecting': 'Connecting…',
  'reconnecting': 'Reconnecting…',
  'off': 'Off',
  'error': "Can't reach the relay",
};

/// Settings › Remote access: that it was reset, if it was (RemoteResetLine),
/// the switch and the relay's state, the relay,
/// this computer's key, Start over, then the paired phones and Pair a
/// phone.
class RemoteSection extends StatefulWidget {
  const new(this.client, {this.daemon, super.key});

  final NushiServiceClient client;

  /// For its API version (Revoke and reset, Start over: ADR 0159) and
  /// Restart now; null in a test of the section alone, as the app's API.
  final Daemon? daemon;

  @override
  State<RemoteSection> createState() => _RemoteSectionState();
}

class _RemoteSectionState extends State<RemoteSection> {
  final _relay = TextEditingController();

  @override
  void initState() {
    super.initState();
    remoteState.addListener(_seed);
    _seed();
  }

  /// Fills the field with the saved relay once the daemon has said it,
  /// and never again: what the user types is theirs until submitted.
  void _seed() {
    final r = remoteState.value;
    if (r == null) return;
    remoteState.removeListener(_seed);
    _relay.text = r.relay;
  }

  @override
  void dispose() {
    remoteState.removeListener(_seed);
    _relay.dispose();
    super.dispose();
  }

  /// Opens the pairing dialog: Revoke's done step's Pair a phone, once
  /// that dialog has closed, from the section, which outlives a row.
  void _pairLater() => unawaited(pairPhone(context, widget.client));

  /// Turning on sends the field's relay (typed, then switched on);
  /// turning off sends the [saved] one, so an edit never submitted, or a
  /// cleared field, isn't saved by the switch.
  Future<void> _set(bool on, String saved) async {
    final relay = on ? _relay.text.trim() : saved;
    await widget.client.setRemote(SetRemoteRequest(on: on, relay: relay));
  }

  @override
  Widget build(BuildContext context) {
    final theme = NushiTheme.of(context);
    final t = theme.t;
    final daemon = widget.daemon;
    // The daemon too: Start over shows once it knows the call.
    return ListenableBuilder(
      listenable: Listenable.merge([remoteState, ?daemon]),
      builder: (context, _) {
        final r = remoteState.value;
        if (r == null) return const SizedBox.shrink();
        final state = switch (r.state) {
          'error' => "${_states['error']}: ${r.error} (trying again)",
          'reconnecting' when r.error.isNotEmpty =>
            '${_states['reconnecting']} The relay dropped the link: '
                '${r.error}',
          _ => _states[r.state] ?? r.state,
        };
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SettingsGroup(
              children: [
                if (r.hasWasReset())
                  RemoteResetLine(r.wasReset, client: widget.client),
                SettingsRow(
                  'Remote access',
                  description: state,
                  note: r.on ? 'Keeps the ${conventions.machine} awake' : null,
                  descriptionColor: r.state == 'error' ? t.crashed : null,
                  control: SettingsSwitch(
                    value: r.on,
                    run: ({required on}) => _set(on, r.relay),
                  ),
                ),
                SettingsRow(
                  'Relay',
                  // Narrow, the field goes under its label, as wide as the
                  // row allows, rather than leave the label a few points.
                  stackBelow: 440,
                  control: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 300),
                    child: TextField(
                      controller: _relay,
                      style: theme.code(t.text),
                      decoration: const InputDecoration(
                        // An example of what goes here.
                        hintText: 'For example wss://relay.example.com',
                        isDense: true,
                      ),
                      onSubmitted: (_) => r.on
                          ? tryOrShow(context, () => _set(true, r.relay))
                          : null,
                    ),
                  ),
                ),
                if (r.key.isNotEmpty)
                  SettingsRow(
                    "This ${conventions.machine}'s key",
                    description: 'A paired phone shows the same.',
                    control: Text(
                      keyFingerprint(r.key),
                      style: theme.code(t.textSecondary),
                    ),
                  ),
                if (resetsRemote(widget.daemon))
                  SettingsRow(
                    'Start over',
                    description:
                        'New keys for remote access and notifications, and '
                        'every device pairs again',
                    stackBelow: 520,
                    control: Button(
                      label: 'Reset…',
                      kind: ButtonKind.destructive,
                      onPressed: () => resetAsking(
                        context,
                        widget.client,
                        devices: r.devices,
                        daemon: widget.daemon,
                        pair: _pairLater,
                      ),
                    ),
                  ),
              ],
            ),
            SettingsGroup(
              title: 'Phones',
              actions: [
                Button(
                  label: 'Pair a phone',
                  icon: Icons.add,
                  tooltip: r.on ? '' : 'Turn on Remote access first',
                  onPressed: r.on
                      ? () => pairPhone(context, widget.client)
                      : null,
                ),
              ],
              empty: 'No phones paired',
              // Why a button is off, where its fade alone said nothing.
              footer: _phonesNote(r),
              children: [
                for (final d in r.devices)
                  _DeviceRow(
                    d,
                    r.devices,
                    widget.client,
                    widget.daemon,
                    pair: _pairLater,
                  ),
              ],
            ),
          ],
        );
      },
    );
  }
}

/// The Phones group's note of why its buttons are off, if any are: Pair
/// a phone while Remote access is off, a test notification for a phone
/// whose notifications are off.
Widget? _phonesNote(Remote r) {
  final lines = [
    if (!r.on) 'Turn on Remote access to pair a phone.',
    if (r.devices.any((d) => !d.push))
      'A test notification needs the phone’s notifications on.',
  ];
  return lines.isEmpty ? null : Text(lines.join(' '));
}

/// A paired device (always the web app, ADR 0054): its name, whether it
/// gets notifications, and when it was last seen; Send a test notification
/// and Revoke.
class _DeviceRow extends StatelessWidget {
  const new(this.d, this.all, this.client, this.daemon, {required this.pair});

  final Device d;

  /// Every paired device, for Revoke's dialog.
  final List<Device> all;
  final NushiServiceClient client;
  final Daemon? daemon;

  /// Opens the pairing dialog from the section, which outlives this row.
  final VoidCallback pair;

  Future<void> _test(BuildContext context) async {
    var sent = false;
    await tryOrShow(context, () async {
      await client.sendTestPush(SendTestPushRequest(deviceId: d.id));
      sent = true;
    });
    if (sent && context.mounted) {
      showToast(
        Toasts.maybeOf(context),
        'Sent a test notification to ${d.name}',
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final seen = d.connected
        ? 'connected'
        : d.lastSeen > 0
        ? agoAt(d.lastSeen.toInt(), clock())
        : '';
    final paired = d.paired > 0 ? ', paired ${pairedWhen(d, clock())}' : '';
    return SettingsRow(
      d.name,
      // Narrow, the buttons go under the words rather than wrap them to
      // three lines.
      stackBelow: d.unconfirmed ? 760 : 520,
      description:
          'Notifications ${d.push ? 'on' : 'off'}'
          '${seen.isEmpty ? '' : ', $seen'}$paired',
      control: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 6,
        children: [
          if (d.unconfirmed) ...[
            // Paired without this Mac's Allow (ADR 0159): unmistakable,
            // with It's mine and Revoke beside it.
            NotePill(
              'Not paired from this ${conventions.machine}',
              tone: NoteTone.needs,
              icon: Icons.warning_amber_rounded,
            ),
            Button(
              label: 'It’s mine',
              onPressed: () =>
                  client.markDeviceKnown(MarkDeviceKnownRequest(id: d.id)),
            ),
          ] else
            Button(
              label: 'Send a test notification',
              tooltip: d.push ? '' : 'Notifications are off on this device',
              onPressed: d.push ? () => _test(context) : null,
            ),
          Button(
            label: 'Revoke',
            kind: ButtonKind.destructive,
            // Asks first whether it's lost, with Revoke and reset (ADR
            // 0159).
            onPressed: () => resetAsking(
              context,
              client,
              devices: all,
              lost: d,
              daemon: daemon,
              pair: pair,
            ),
          ),
        ],
      ),
    );
  }
}

/// When [d] was paired, as its row says it: "today" or a date, and for a
/// device paired from somewhere else the time too ("Dec 5, 03:12").
String pairedWhen(Device d, DateTime now) {
  final at = DateTime.fromMillisecondsSinceEpoch(d.paired.toInt());
  final today =
      at.year == now.year && at.month == now.month && at.day == now.day;
  final day = today ? 'today' : shortDate(d.paired, now);
  return d.unconfirmed ? '$day, ${two(at.hour)}:${two(at.minute)}' : day;
}

/// The daemon's key as both the Mac and a paired phone show it: the first
/// 8 bytes of its SHA-256, in four groups ("3f9a c2e0 71b4 08d6"). A phone
/// that shows another Mac's was paired with someone else's daemon.
String keyFingerprint(List<int> key) {
  final hex = sha256.convert(key).toString().substring(0, 16);
  return [for (var i = 0; i < 16; i += 4) hex.substring(i, i + 4)].join(' ');
}

/// Shows the QR code, then, once a phone has connected, its name and the
/// code to compare, with Allow and Deny. The QR code is the daemon's link
/// to the relay's web app (StartPairingResponse.link, ADR 0054): the
/// pairing's parameters in the fragment, so they never reach a server.
Future<void> pairPhone(BuildContext context, NushiServiceClient client) async {
  final StartPairingResponse start;
  try {
    start = await client.startPairing(StartPairingRequest());
  } on Object catch (e) {
    if (context.mounted) showError(context, e);
    return;
  }
  if (!context.mounted) return;
  await _show(context, client, start.link);
}

/// Whether a pairing dialog is open.
final ValueNotifier<bool> _open = runValue(false);

/// Opens Settings › Remote access, from the pairing dialog watchPairings
/// shows outside Settings; null while none is watched.
VoidCallback? _openRemote;

Future<void> _show(
  BuildContext context,
  NushiServiceClient client,
  String link,
) async {
  _open.value = true;
  try {
    await showDialog<void>(
      context: context,
      builder: (_) => _Pairing(client, link, openRemote: _openRemote),
    );
  } finally {
    _open.value = false;
  }
}

/// Asks Allow or Deny whenever a pairing reaches its code, whoever started
/// it, unless a pairing dialog is open already; [openRemote] opens
/// Settings › Remote access from that dialog.
/// Returns what stops it watching.
VoidCallback watchPairings(
  GlobalKey<NavigatorState> navigator,
  NushiServiceClient client, {
  VoidCallback? openRemote,
}) {
  var asked = '';
  _openRemote = openRemote;
  void changed() {
    final r = remoteState.value;
    final code = r != null && r.hasPairing() ? r.pairing.code : '';
    final context = navigator.currentContext;
    if (code.isEmpty || code == asked || _open.value || context == null) return;
    asked = code;
    unawaited(_show(context, client, ''));
  }

  remoteState.addListener(changed);
  return () {
    remoteState.removeListener(changed);
    _openRemote = null;
  };
}

class _Pairing extends StatefulWidget {
  const new(this.client, this.link, {this.openRemote});

  final NushiServiceClient client;
  final String link; // empty when another client started the pairing
  final VoidCallback? openRemote;

  @override
  State<_Pairing> createState() => _PairingState();
}

class _PairingState extends State<_Pairing> {
  /// The devices paired when the dialog opened: one flagged that comes
  /// after was paired from somewhere else while it showed (ADR 0159).
  final Set<String> _before = {...?remoteState.value?.devices.map((d) => d.id)};

  @override
  Widget build(BuildContext context) {
    final theme = NushiTheme.of(context);
    final t = theme.t;
    final client = widget.client;
    final link = widget.link;
    Future<void> answer(String code, {required bool allow}) async {
      await tryOrShow(
        context,
        () => client.confirmPairing(
          // here: this Mac's own dialog answered (ADR 0159).
          ConfirmPairingRequest(code: code, allow: allow, here: true),
        ),
      );
      if (context.mounted) Navigator.pop(context);
    }

    return ValueListenableBuilder(
      valueListenable: remoteState,
      builder: (context, r, _) {
        final p = r?.hasPairing() ?? false ? r!.pairing : null;
        final close = Button(
          label: 'Close',
          onPressed: () => Navigator.pop(context),
        );
        final elsewhere = r?.devices
            .where((d) => d.unconfirmed && !_before.contains(d.id))
            .firstOrNull;
        if (p == null && elsewhere != null) {
          final open = widget.openRemote;
          return nushiDialog(
            'Pair a phone',
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 8,
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: 1),
                  child: Icon(
                    Icons.warning_amber_rounded,
                    size: 16,
                    color: t.needs,
                  ),
                ),
                Expanded(
                  child: Text(
                    '${elsewhere.name} was paired, but not from this dialog. '
                    'Not yours? Revoke it.',
                    style: theme.ui(t.text),
                  ),
                ),
              ],
            ),
            [
              close,
              if (open != null)
                Button(
                  label: 'Open Remote access',
                  kind: ButtonKind.primary,
                  onPressed: () {
                    Navigator.pop(context);
                    open();
                  },
                ),
            ],
          );
        }
        if (p == null || p.code.isEmpty && link.isEmpty) {
          return nushiDialog(
            'Pair a phone',
            Text(
              'This code is used up or has expired.',
              style: theme.ui(t.textSecondary),
            ),
            [
              close,
              if (r?.on ?? false)
                Button(
                  label: 'New code',
                  onPressed: () {
                    final nav = Navigator.of(context)..pop();
                    // design: the dialog closes first; the next one shows it
                    unawaited(pairPhone(nav.context, client));
                  },
                ),
            ],
          );
        }
        if (p.code.isEmpty) {
          return nushiDialog(
            'Pair a phone',
            Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  // design: a QR code is read dark on white.
                  color: Colors.white,
                  padding: const EdgeInsets.all(12),
                  child: SizedBox.square(
                    dimension: 220,
                    // The web app's link (parameters in the fragment): the
                    // iPhone's Camera opens it, and Nushi's Scan reads it.
                    child: CustomPaint(painter: _QrPainter(link)),
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  'Scan it with Scan in Nushi on the phone’s Home Screen, or '
                  'copy the link and paste it there.',
                  textAlign: TextAlign.center,
                  style: theme.ui(t.textSecondary),
                ),
              ],
            ),
            [_CopyLink(link), close],
          );
        }
        return nushiDialog(
          'Pair ${p.name}?',
          Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                p.code,
                // design: the pairing code, large to read off
                style: theme.code(t.text, size: 32).copyWith(letterSpacing: 4),
              ),
              const SizedBox(height: 8),
              Text(
                'Allow only if the phone shows this code.',
                style: theme.ui(t.textSecondary),
              ),
            ],
          ),
          [
            Button(
              label: 'Deny',
              onPressed: () => answer(p.code, allow: false),
            ),
            Button(
              label: 'Allow',
              kind: ButtonKind.primary,
              onPressed: () => answer(p.code, allow: true),
            ),
          ],
        );
      },
    );
  }
}

/// Copies the pairing link, for the web app (AirDrop or Universal
/// Clipboard to the phone).
class _CopyLink extends StatefulWidget {
  const new(this.link);

  final String link;

  @override
  State<_CopyLink> createState() => _CopyLinkState();
}

class _CopyLinkState extends State<_CopyLink> {
  bool _copied = false;

  @override
  Widget build(BuildContext context) => Button(
    label: _copied ? 'Copied' : 'Copy link',
    // It keeps its width as it reads Copied, so Close beside it stays put.
    roomFor: const ['Copy link', 'Copied'],
    icon: Icons.link,
    onPressed: () async {
      await Clipboard.setData(ClipboardData(text: widget.link));
      if (mounted) setState(() => _copied = true);
    },
  );
}

class _QrPainter extends CustomPainter {
  new(String text)
    : _image = QrImage(QrCode(payload: QrPayload.fromString(text)));

  final QrImage _image;

  @override
  void paint(Canvas canvas, Size size) {
    final n = _image.moduleCount;
    final cell = size.width / n;
    // design: a QR code is read dark on white.
    final dark = Paint()..color = Colors.black;
    for (var y = 0; y < n; y++) {
      for (var x = 0; x < n; x++) {
        if (_image.isDark(y, x)) {
          canvas.drawRect(
            Rect.fromLTWH(x * cell, y * cell, cell + 0.5, cell + 0.5),
            dark,
          );
        }
      }
    }
  }

  @override
  bool shouldRepaint(_QrPainter old) => false;
}

/// The status bar's mark while remote access is on, in red when it can't
/// reach the relay.
class RemoteMark extends StatelessWidget {
  const new({super.key});

  @override
  Widget build(BuildContext context) {
    final t = NushiTheme.of(context).t;
    return ValueListenableBuilder(
      valueListenable: remoteState,
      builder: (context, r, _) {
        if (r == null || !r.on) return const SizedBox.shrink();
        final phones = r.devices.where((d) => d.connected).length;
        return tooltip(
          context,
          'Remote access: ${_states[r.state] ?? r.state}'
          '${phones > 0 ? ', $phones connected' : ''}',
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6),
            child: Icon(
              Icons.phone_iphone,
              size: 12,
              color: r.state == 'error'
                  ? t.crashed
                  : (phones > 0 ? t.running : t.textSecondary),
            ),
          ),
        );
      },
    );
  }
}
