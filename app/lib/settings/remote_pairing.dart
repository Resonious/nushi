import 'dart:async';

import 'package:flutter/services.dart';
import 'package:nushi/controls/widgets.dart';
import 'package:nushi/flutter_ui.dart';
import 'package:nushi/gen/nushi/v1/nushi.connect.client.dart';
import 'package:nushi/gen/nushi/v1/nushi.pb.dart';
import 'package:nushi/native/conventions.dart';
import 'package:nushi/run_state.dart';
import 'package:nushi/settings/remote.dart' show remoteState;
import 'package:nushi/theme/theme.dart';
import 'package:qr/qr.dart';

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
                    '${elsewhere.name} was paired, but not from this '
                    '${conventions.machine}. If it isn’t yours, revoke it.',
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
