import 'dart:async';

import 'package:nushi/controls/widgets.dart';
import 'package:nushi/flutter_ui.dart';
import 'package:nushi/native/conventions.dart';
import 'package:nushi/phone/phone.dart';
import 'package:nushi/phone/subscription.dart';
import 'package:nushi/phone/ui.dart';
import 'package:nushi/settings/remote.dart' show keyFingerprint;
import 'package:nushi/settings/theme_preview.dart';
import 'package:nushi/text/plain_text.dart';
import 'package:nushi/theme/theme.dart';

/// The phone's settings: the relay, this device's name, notifications, the
/// theme, and Forget this Mac.
class SettingsScreen extends StatelessWidget {
  const new(this.phone, {super.key});

  final Phone phone;

  Future<void> _forget(BuildContext context) async {
    final machine = phoneHost.machine;
    final sure = await confirm(
      context,
      'Forget this $machine?',
      'This device forgets the $machine and its own key; pairing again makes '
          'a new one. Revoke it on the $machine too: until then the $machine '
          'lists it.',
      'Forget',
      destructive: true,
    );
    if (sure) {
      await phone.forget();
      if (context.mounted) Navigator.of(context).popUntil((r) => r.isFirst);
    }
  }

  @override
  Widget build(BuildContext context) {
    final machine = phoneHost.machine;
    final heading = capital(machine);
    return ListenableBuilder(
      listenable: Listenable.merge([phone, ?phone.daemon]),
      builder: (context, _) {
        final connected = phone.daemon?.connected ?? false;
        final note = switch (phone.push) {
          PushState.unsupported =>
            'Notifications work once Nushi is on the Home Screen.',
          PushState.denied =>
            'Notifications are off for Nushi in the phone’s Settings.',
          _ when !connected => 'Connect to the $machine to change this.',
          _ =>
            'When a chat finishes or needs you. They say only what '
                'happened, never what’s in the chat.',
        };
        // Whether notifications can be turned on or off now.
        final canFlip =
            phone.canPush && phone.push != PushState.denied && connected;
        return PhoneScreen(
          title: 'Settings',
          body: ListView(
            padding: const EdgeInsets.only(bottom: 24),
            children: [
              PhoneHeading(heading),
              _Line('Relay', phone.paired?.relay.toString() ?? ''),
              _Line(
                "$heading's key",
                phone.paired == null ? '' : keyFingerprint(phone.paired!.key),
              ),
              _Line('This device', phone.name),
              _Line('Connection', connected ? 'Connected' : 'Not connected'),
              const PhoneHeading('Notifications'),
              _PushRow(phone, note: note, canFlip: canFlip),
              const PhoneHeading('Theme'),
              _Themes(phone),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 28, 16, 0),
                child: PhoneButton(
                  phone.forgetting ? 'Forgetting…' : 'Forget this $machine',
                  destructive: true,
                  onTap: phone.forgetting ? null : () => _forget(context),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// Notifications' row: the app's one on/off (solid off track, the same
/// knob either way); the whole row flips it, as a switch's row did, so
/// the touch target is the row's, not the pill's. A flip shows at once
/// and holds while it's asked (the browser's question, then the
/// daemon's), a second flip meanwhile doing nothing; then the phone's
/// state wins, and a failure says why (ADR 0153).
class _PushRow extends StatefulWidget {
  const new(this.phone, {required this.note, required this.canFlip});

  final Phone phone;
  final String note;
  final bool canFlip;

  @override
  State<_PushRow> createState() => _PushRowState();
}

class _PushRowState extends State<_PushRow> {
  bool? _to; // what a flip asked for, while it's asked

  Future<void> _flip({required bool on}) async {
    if (_to != null) return;
    final toasts = Toasts.maybeOf(context);
    setState(() => _to = on);
    String? why;
    try {
      why = await widget.phone.setPush(on: on);
    } on Object catch (e) {
      why = errorText(e);
    }
    if (mounted) setState(() => _to = null);
    if (why != null) showFailure(toasts, why, replace: true);
  }

  @override
  Widget build(BuildContext context) {
    final t = NushiTheme.of(context).t;
    final on = _to ?? widget.phone.push == PushState.on;
    final canFlip = widget.canFlip;
    return MergeSemantics(
      // design: a switch's row, which a Tap would make a button
      child: ListTile(
        enabled: canFlip,
        // design: the toggle shows the flip at once; its errors are shown
        onTap: canFlip ? () => unawaited(_flip(on: !on)) : null,
        title: Text('Notifications', style: phoneText(context)),
        subtitle: Text(
          widget.note,
          style: phoneText(context, color: t.textMuted, size: 13),
        ),
        trailing: Toggle(
          value: on,
          onChanged: canFlip ? (to) => unawaited(_flip(on: to)) : null,
        ),
      ),
    );
  }
}

class _Line extends StatelessWidget {
  const new(this.label, this.value);

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final t = NushiTheme.of(context).t;
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: touch),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(width: 110, child: Text(label, style: phoneText(context))),
            Expanded(
              child: SelectableText(
                value,
                style: phoneText(context, color: t.textSecondary),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The built-in themes (ADR 0086), two across, each a picture of Nushi in
/// it (in the phone's brightness) over its name, the one picked ringed and
/// checked; a tap picks one at once.
class _Themes extends StatelessWidget {
  const new(this.phone);

  final Phone phone;

  @override
  Widget build(BuildContext context) {
    final t = NushiTheme.of(context).t;
    Widget card(ColorTheme c, {required bool picked}) => Semantics(
      selected: picked,
      label: c.name,
      child: Pressable(
        onTap: () => phone.pickTheme(c),
        builder: (context, look) => Container(
          padding: const EdgeInsets.all(6),
          decoration: BoxDecoration(
            // A card on the screen (ADR 0111), no outline; the picked one
            // keeps its ring, always as wide, so nothing inside moves.
            color: look.hover ? Color.alphaBlend(t.hover, t.raised) : t.raised,
            border: Border.all(
              color: picked ? t.accentInk : Colors.transparent,
              width: 2,
            ),
            borderRadius: BorderRadius.circular(NushiTheme.card),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 6,
            children: [
              framed(
                // A hairline where the picture meets the card: another
                // theme's window can be the card's own color.
                border: t.line,
                // Inside its card's padding (6) and ring.
                radius: NushiTheme.inner(NushiTheme.card, 8),
                child: ThemePreview(c.of(t.brightness), dark: c.dark),
              ),
              SizedBox(
                height: 24,
                child: Row(
                  children: [
                    const SizedBox(width: 2),
                    Expanded(
                      child: Text(
                        c.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: phoneText(context),
                      ),
                    ),
                    if (picked) Icon(Icons.check, size: 20, color: t.accentInk),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
    return ValueListenableBuilder(
      valueListenable: phone.theme,
      builder: (context, picked, _) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
        child: Column(
          spacing: 12,
          children: [
            for (var i = 0; i < builtInThemes.length; i += 2)
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 12,
                children: [
                  for (var j = i; j < i + 2; j++)
                    Expanded(
                      child: j < builtInThemes.length
                          ? card(
                              builtInThemes[j],
                              picked: builtInThemes[j].id == picked.id,
                            )
                          : const SizedBox(),
                    ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}
