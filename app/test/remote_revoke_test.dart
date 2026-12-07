import 'dart:async';

import 'package:connectrpc/connect.dart' show Code, ConnectException;
import 'package:fixnum/fixnum.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nushi/daemon/daemon.dart';
import 'package:nushi/flutter_ui.dart';
import 'package:nushi/gen/nushi/v1/nushi.pb.dart';
import 'package:nushi/motion/spinner.dart';
import 'package:nushi/settings/remote.dart';
import 'package:nushi/settings/remote_reset.dart';
import 'package:nushi/settings/remote_revoke.dart';
import 'package:nushi/settings/settings_rows.dart';
import 'package:nushi/theme/theme.dart';

import 'fake_daemon.dart' show FakeDaemon, loadFonts;
import 'harness.dart';
import 'settings_harness.dart';

Int64 _daysAgo(int days) =>
    Int64(fixtureNow.subtract(Duration(days: days)).millisecondsSinceEpoch);

/// Three devices, the names invented: Pixel 9 (lost), Work iPad (older,
/// away) and Chrome on the Mac (older, open now).
Remote _remote() => Remote(
  on: true,
  relay: 'wss://relay.example.com',
  state: 'connected',
  key: List.filled(32, 9),
  devices: [
    Device(id: 'w', name: 'Work iPad', kind: 'web', paired: _daysAgo(66)),
    Device(
      id: 'c',
      name: 'Chrome on the Mac',
      kind: 'web',
      paired: _daysAgo(25),
      connected: true,
      push: true,
    ),
    Device(
      id: 'p',
      name: 'Pixel 9',
      kind: 'web',
      paired: _daysAgo(7),
      connected: true,
      push: true,
    ),
  ],
);

/// Settings › Forget this Mac as the steps write it, never split by a wrap.
const _forget = 'Settings\u00a0›\u00a0Forget\u00a0this\u00a0Mac';

/// What the done step says of someone else having used [device].
String _used(String device) =>
    'If someone else used $device, they could have run commands on this '
    'Mac: replace tokens and keys, and check login items and anything left '
    'running.';

extension on FakeDaemon {
  Iterable<ResetRemoteRequest> get resets => calls.whereType();
}

/// The Revoke button of [device]'s row.
Finder _revokeOf(String device) => find.descendant(
  of: find.ancestor(of: find.text(device), matching: find.byType(SettingsRow)),
  matching: buttonLabeled('Revoke'),
);

/// The dialog's button labeled [label] (Settings has a Done of its own).
Finder _inDialog(String label) =>
    find.descendant(of: find.byType(Dialog), matching: buttonLabeled(label));

Future<Daemon> _open(
  WidgetTester tester,
  FakeDaemon fake, {
  Size size = const Size(1700, 1000),
  Brightness brightness = Brightness.dark,
}) async {
  final d = await pumpSettingsApp(
    tester,
    fake,
    SettingsSection.remote,
    size: size,
    brightness: brightness,
  );
  remoteState.value = _remote();
  await tester.pumpAndSettle();
  return d;
}

void main() {
  setUpAll(loadFonts);

  for (final (width, b) in [
    (1700.0, Brightness.dark),
    (720.0, Brightness.dark),
    (1700.0, Brightness.light),
    (720.0, Brightness.light),
  ]) {
    testWidgets('Revoke asks whether it was lost; Revoke and reset shows a '
        "spinner in place, then the daemon's answer, nothing moving "
        '($width, ${b.name})', (tester) async {
      if (lightCopy(b)) return;
      final reply = Completer<ResetRemoteResponse>();
      final fake = settingsFake()
        ..on((input) => input is ResetRemoteRequest ? reply.future : null);
      final d = await _open(
        tester,
        fake,
        size: Size(width, 1000),
        brightness: b,
      );
      final tag = 'remote_revoke_${width.toInt()}_${b.name}';

      await tester.tap(_revokeOf('Pixel 9'));
      await tester.pumpAndSettle();
      expect(find.text('Revoke Pixel 9?'), findsOne);
      expect(
        find.text('Pixel 9 will no longer be able to reach this Mac.'),
        findsOne,
      );
      expect(
        find.text(
          'If it was lost or stolen, or isn’t yours, use Revoke and reset. '
          'That also replaces this Mac’s remote access keys, which it could '
          'have copied.',
        ),
        findsOne,
      );
      // The device kept is not named before the press, only after it.
      expect(
        find.descendant(
          of: find.byType(Dialog),
          matching: find.textContaining('Chrome on the Mac'),
        ),
        findsNothing,
      );
      expect(find.text('After a reset, pair again: Work iPad.'), findsOne);
      expect(_inDialog('Revoke'), findsOne);
      expect(fake.calls.whereType<RevokeDeviceRequest>(), isEmpty);
      expectTextInside(tester, width);
      await render(tester, find.byType(MaterialApp), '${tag}_ask');

      final cancel = tester.getRect(_inDialog('Cancel'));
      final reset = tester.getRect(_inDialog('Revoke and reset'));
      // The snapshot holds while the dialog shows: a device going away
      // behind it changes nothing in it.
      remoteState.value = _remote()..devices.removeAt(0);
      await tester.pump();
      expect(find.text('After a reset, pair again: Work iPad.'), findsOne);

      await tester.tap(_inDialog('Revoke and reset'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      expect(
        find.descendant(
          of: _inDialog('Revoke and reset'),
          matching: find.byType(Spinner),
        ),
        findsOne,
      );
      expect(tester.getRect(_inDialog('Revoke and reset')), reset);
      await render(tester, find.byType(MaterialApp), '${tag}_busy');

      reply.complete(
        ResetRemoteResponse(
          kept: ['Chrome on the Mac'],
          pairAgain: ['Work iPad'],
        ),
      );
      await tester.pumpAndSettle();
      expect(fake.resets.single.lost, 'p');
      expect(find.text('Remote access was reset'), findsOne);
      expect(
        find.text(
          'This Mac has new remote access keys, and Pixel 9 can no longer '
          'reach it.',
        ),
        findsOne,
      );
      expect(
        find.text('On Work iPad: $_forget first, then pair again.'),
        findsOne,
      );
      expect(
        find.text(
          'On Chrome on the Mac: reopen Nushi, then turn notifications on '
          'again.',
        ),
        findsOne,
      );
      expect(find.text(_used('Pixel 9')), findsOne);
      expect(tester.getRect(_inDialog('Done')), cancel);
      expect(tester.getRect(_inDialog('Pair a phone')), reset);
      expectTextInside(tester, width);
      await render(tester, find.byType(MaterialApp), '${tag}_done');
      await tester.tap(_inDialog('Done'));
      await tester.pumpAndSettle();
      expect(find.text('Remote access was reset'), findsNothing);
      await closeView(tester, d);
    }, variant: onMac);
  }

  testWidgets('with no other device, the dialog names none to pair again; '
      'Revoke revokes', (tester) async {
    final fake = settingsFake()
      ..on(
        (input) => input is RevokeDeviceRequest ? RevokeDeviceResponse() : null,
      );
    final d = await _open(tester, fake);
    remoteState.value = Remote(
      on: true,
      state: 'connected',
      devices: [Device(id: 'p', name: 'Pixel 9', paired: _daysAgo(7))],
    );
    await tester.pumpAndSettle();
    await tester.tap(_revokeOf('Pixel 9'));
    await tester.pumpAndSettle();
    expect(find.textContaining('pair again'), findsNothing);
    await tester.tap(_inDialog('Revoke'));
    await tester.pumpAndSettle();
    expect(fake.calls.whereType<RevokeDeviceRequest>().single.id, 'p');
    expect(fake.resets, isEmpty);
    expect(find.text('Revoke Pixel 9?'), findsNothing);
    await closeView(tester, d);
  }, variant: onMac);

  testWidgets('the done step says what the daemon did, not what the '
      'snapshot guessed, each device list in one line', (tester) async {
    final fake = settingsFake()
      ..on(
        (input) => input is ResetRemoteRequest
            ? ResetRemoteResponse(
                kept: ['Chrome on the Mac', 'Old tablet'],
                pairAgain: ['Work iPad'],
              )
            : null,
      );
    final d = await _open(tester, fake);
    await tester.tap(_revokeOf('Pixel 9'));
    await tester.pumpAndSettle();
    await tester.tap(_inDialog('Revoke and reset'));
    await tester.pumpAndSettle();
    expect(
      find.text('On Work iPad: $_forget first, then pair again.'),
      findsOne,
    );
    expect(
      find.text(
        'On Chrome on the Mac and Old tablet: reopen Nushi, then turn '
        'notifications on again.',
      ),
      findsOne,
    );
    await tester.tap(_inDialog('Done'));
    await tester.pumpAndSettle();
    await closeView(tester, d);
  }, variant: onMac);

  testWidgets("a failed reset keeps the dialog's first step and its names, "
      'and a second press goes again', (tester) async {
    final lost = <String>[];
    final fake = settingsFake()
      ..on((input) {
        if (input is! ResetRemoteRequest) return null;
        lost.add(input.lost);
        if (lost.length == 1) {
          return Future<Object>.error(
            ConnectException(
              Code.internal,
              'remote access is almost reset, but the notifications key '
              "couldn't be saved: disk full. Press Reset again to finish",
            ),
          );
        }
        return ResetRemoteResponse(pairAgain: ['Work iPad']);
      });
    final d = await _open(tester, fake);
    await tester.tap(_revokeOf('Pixel 9'));
    await tester.pumpAndSettle();
    remoteState.value = _remote()..devices.clear();
    await tester.tap(_inDialog('Revoke and reset'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Press Reset again to finish'), findsOne);
    expect(find.text('Revoke Pixel 9?'), findsOne);
    expect(find.text('After a reset, pair again: Work iPad.'), findsOne);
    await tester.tap(_inDialog('Revoke and reset'));
    await tester.pumpAndSettle();
    expect(lost, ['p', 'p']);
    expect(find.text('Remote access was reset'), findsOne);
    await tester.pump(const Duration(seconds: 10));
    await closeView(tester, d);
  }, variant: onMac);

  for (final (width, b) in [
    (1700.0, Brightness.dark),
    (720.0, Brightness.dark),
    (1700.0, Brightness.light),
    (720.0, Brightness.light),
  ]) {
    testWidgets('an older daemon: the plain choice, Restart daemon, and the '
        'reset once it is back at the new API ($width, ${b.name})', (
      tester,
    ) async {
      if (lightCopy(b)) return;
      var api = resetRemoteApi - 1;
      final fake = FakeDaemon([])
        ..on(
          (input) =>
              input is PingRequest ? PingResponse(apiVersion: api) : null,
        );
      final d = (await fake.connect(tester))..daemonApi = api;
      viewport(tester, Size(width, 900), brightness: b);
      remoteState.value = _remote();
      // The section alone: the whole app below its API shows the update's
      // own screen instead.
      await tester.pumpWidget(
        themed(
          Padding(
            padding: const EdgeInsets.all(16),
            child: RemoteSection(d.client, daemon: d),
          ),
          tokens: b == Brightness.dark ? Tokens.dark : Tokens.light,
          banner: false,
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Start over'), findsNothing);
      await tester.tap(_revokeOf('Pixel 9'));
      await tester.pumpAndSettle();
      expect(
        find.text(
          'If it was lost or stolen, or isn’t yours, press Restart daemon '
          'first. Revoke and reset then shows here.',
        ),
        findsOne,
      );
      expect(_inDialog('Restart daemon'), findsOne);
      expectTextInside(tester, width);
      expect(_inDialog('Revoke and reset'), findsNothing);
      await render(
        tester,
        find.byType(MaterialApp),
        'remote_revoke_old_daemon_${width.toInt()}_${b.name}',
      );
      api = resetRemoteApi;
      d
        ..daemonApi = api
        ..listChanged();
      await tester.pumpAndSettle();
      expect(_inDialog('Revoke and reset'), findsOne);
      expect(find.text('After a reset, pair again: Work iPad.'), findsOne);
      expect(find.text('Start over'), findsOne);
      await tester.tap(_inDialog('Cancel'));
      await tester.pumpAndSettle();
      await closeView(tester, d);
    }, variant: onMac);
  }

  for (final (width, b) in [
    (1700.0, Brightness.dark),
    (720.0, Brightness.dark),
    (1700.0, Brightness.light),
    (720.0, Brightness.light),
  ]) {
    testWidgets('Start over resets with no device named, and the notices '
        'name the devices to pair again, then Finish an unfinished one '
        '($width, ${b.name})', (tester) async {
      if (lightCopy(b)) return;
      // The dark renders keep their first names.
      final tag = '$width${b == Brightness.light ? '_light' : ''}';
      final fake = settingsFake()
        ..on(
          (input) => input is ResetRemoteRequest
              ? ResetRemoteResponse(
                  pairAgain: ['Work iPad', 'Chrome on the Mac', 'Pixel 9'],
                )
              : null,
        );
      final d = await _open(
        tester,
        fake,
        size: Size(width, 1000),
        brightness: b,
      );
      await tester.tap(buttonLabeled('Reset…'));
      await tester.pumpAndSettle();
      expect(find.text('Reset remote access?'), findsOne);
      expect(
        find.text(
          'This Mac gets new remote access keys, and every device is '
          'unpaired.',
        ),
        findsOne,
      );
      expect(
        find.text(
          'After a reset, pair again: Work iPad, Chrome on the Mac and '
          'Pixel 9.',
        ),
        findsOne,
      );
      expectTextInside(tester, width);
      await render(
        tester,
        find.byType(MaterialApp),
        'remote_start_over_ask_$tag',
      );
      await tester.tap(_inDialog('Reset'));
      await tester.pumpAndSettle();
      expect(fake.resets.single.lost, '');
      expect(
        find.text(
          'This Mac has new remote access keys, and every device is '
          'unpaired.',
        ),
        findsOne,
      );
      expect(
        find.text(
          'On Work iPad, Chrome on the Mac and Pixel 9: $_forget first, then '
          'pair again.',
        ),
        findsOne,
      );
      expect(find.text(_used('a device')), findsOne);
      expect(find.textContaining('reopen Nushi'), findsNothing);
      expectTextInside(tester, width);
      await render(
        tester,
        find.byType(MaterialApp),
        'remote_start_over_done_$tag',
      );
      await tester.tap(_inDialog('Done'));
      await tester.pumpAndSettle();

      final at = Int64(fixtureNow.millisecondsSinceEpoch);
      remoteState.value = Remote(
        on: true,
        state: 'connected',
        wasReset: RemoteReset(
          at: at,
          byHand: true,
          pairAgain: ['Work iPad', 'Pixel 9'],
          notMoved: ['Chrome on the Mac'],
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.text('Remote access was reset on ${shortDate(at, fixtureNow)}.'),
        findsOne,
      );
      expect(
        find.text('On Work iPad and Pixel 9: $_forget first, then pair again.'),
        findsOne,
      );
      expect(
        find.text(
          'On Chrome on the Mac: reopen Nushi. If this notice still names it, '
          'forget this Mac there and pair again.',
        ),
        findsOne,
      );
      expect(
        find.text('Remote access was reset. Pair your phones again.'),
        findsNothing,
      ); // no toast
      expectTextInside(tester, width);
      await render(
        tester,
        find.byType(MaterialApp),
        'remote_notice_by_hand_$tag',
      );

      remoteState.value = Remote(
        on: true,
        state: 'connected',
        wasReset: RemoteReset(at: at, byHand: true, unfinished: true),
      );
      await tester.pumpAndSettle();
      expect(
        find.text('The reset didn’t finish. No phone can pair until it does.'),
        findsOne,
      );
      expectTextInside(tester, width);
      await render(
        tester,
        find.byType(MaterialApp),
        'remote_notice_unfinished_$tag',
      );
      await tester.tap(buttonLabeled('Finish'));
      await tester.pumpAndSettle();
      // An id no device has: a reset that finished meanwhile is refused,
      // never started over.
      expect(fake.resets.last.lost, isNotEmpty);
      expect(find.byType(RemoteResetLine), findsOne);
      await closeView(tester, d);
    }, variant: onMac);
  }

  testWidgets('a reset by hand names each list only when it has devices, '
      'and words two not moved yet for either', (tester) async {
    final at = Int64(fixtureNow.millisecondsSinceEpoch);
    final day = 'Remote access was reset on ${shortDate(at, fixtureNow)}.';
    const reopen =
        'On Work iPad and Pixel 9: reopen Nushi. If this notice still names '
        'one, forget this Mac on it and pair it again.';
    expect(
      handResetWords(
        RemoteReset(at: at, byHand: true, notMoved: ['Work iPad', 'Pixel 9']),
      ),
      [day, reopen],
    );
    expect(
      handResetWords(
        RemoteReset(at: at, byHand: true, pairAgain: ['Work iPad']),
      ),
      [day, 'On Work iPad: $_forget first, then pair again.'],
    );
  }, variant: onMac);
}
