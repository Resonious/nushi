import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:nushi/controls/menu.dart';
import 'package:nushi/controls/widgets.dart';
import 'package:nushi/flutter_ui.dart';
import 'package:nushi/motion/motion.dart';
import 'package:nushi/motion/spinner.dart';
import 'package:nushi/phone/ui.dart';

import 'fake_daemon.dart' show loadFonts;
import 'harness.dart';

// Every control's busy look (ADR 0153): pressed with a call that hasn't
// ended, past Waits.loading it shows the spinner in its content's place
// (a row and a working IconTap none of their own), and nothing moves.

/// A control pressed to `tap`, and how many busy faces it shows busy
/// (its content unseen, a spinner in its place).
typedef _Case = ({
  Widget Function(FutureOr<void> Function() tap) make,
  int spinners,
});

final _cases = <String, _Case>{
  'PillButton': (
    make: (tap) => PillButton(label: 'Queue', onPressed: tap),
    spinners: 1,
  ),
  'PillButton, small, on': (
    make: (tap) =>
        PillButton(label: 'Preview', small: true, on: true, onPressed: tap),
    spinners: 1,
  ),
  'RoundButton': (
    make: (tap) => RoundButton(
      glyph: (c) => Icon(Icons.arrow_upward, size: 16, color: c),
      tooltip: 'Send',
      kind: RoundKind.primary,
      onPressed: tap,
    ),
    spinners: 1,
  ),
  'SplitButton': (
    make: (tap) => SplitButton(
      label: 'Squash and merge',
      entries: const [MenuEntry('Rebase and merge', onPick: _none)],
      onPressed: tap,
    ),
    spinners: 1,
  ),
  'LinkText': (
    make: (tap) => LinkText('Settings › Agents', onTap: tap),
    spinners: 1,
  ),
  'IconTap': (
    make: (tap) => IconTap(Icons.refresh, tooltip: 'Reload', onTap: tap),
    spinners: 1,
  ),
  'IconTap, held': (
    make: (tap) =>
        IconTap(Icons.push_pin, tooltip: 'Unpin', held: true, onTap: tap),
    spinners: 1,
  ),
  'IconTap, lit': (
    make: (tap) => IconTap.line(
      LineIcon.details,
      tooltip: 'Details',
      lit: true,
      onTap: tap,
    ),
    spinners: 1,
  ),
  'IconTap, danger': (
    make: (tap) =>
        IconTap(Icons.stop, tooltip: 'Stop', danger: true, onTap: tap),
    spinners: 1,
  ),
  'IconTap.line, header': (
    make: (tap) => IconTap.line(
      LineIcon.terminal,
      tooltip: 'Terminal',
      padding: IconTap.header,
      onTap: tap,
    ),
    spinners: 1,
  ),
  // Its own spinner at rest, ✕ under the pointer and pressed: none.
  'IconTap.working': (
    make: (tap) => IconTap.working(
      (size, color) => SizedBox.square(
        dimension: size,
        child: Spinner(color: color),
      ),
      Icons.close,
      tooltip: 'Stop',
      onTap: tap,
    ),
    spinners: 0,
  ),
  'Tap': (
    make: (tap) => Tap(onTap: tap, child: const Text('Water the ferns')),
    spinners: 0,
  ),
  'PhoneIcon': (
    make: (tap) => PhoneIcon(Icons.refresh, label: 'Reload', onTap: tap),
    spinners: 1,
  ),
  'PhoneLink': (make: (tap) => PhoneLink('Try again', onTap: tap), spinners: 1),
  'PhoneButton': (
    make: (tap) => SizedBox(
      width: 200,
      child: PhoneButton('Pair', primary: true, onTap: tap),
    ),
    spinners: 1,
  ),
};

void _none() {}

void main() {
  setUpAll(loadFonts);

  testWidgets('each control busy: the spinner in its place, nothing moved, '
      'one press until its call ends', (tester) async {
    for (final MapEntry(key: name, value: c) in _cases.entries) {
      var call = Completer<void>();
      var calls = 0;
      final face = c.make(() {
        calls++;
        return call.future;
      });
      await tester.pumpWidget(themed(Center(child: face)));
      final control = find.byWidget(face);
      final rest = tester.getRect(control);
      // busyFace's: the content laid out unseen, a spinner over it.
      final spinners = find.descendant(
        of: control,
        matching: find.byWidgetPredicate((w) => w is Opacity && w.opacity == 0),
      );
      final before = spinners.evaluate().length;
      await tester.tap(control);
      await tester.pump();
      await tester.tap(control, warnIfMissed: false);
      await tester.pump(Waits.loading);
      expect(calls, 1, reason: name);
      expect(
        spinners.evaluate().length - before,
        c.spinners,
        reason: '$name busy',
      );
      expect(tester.getRect(control), rest, reason: '$name busy');
      call.complete();
      await tester.pump(Duration.zero);
      expect(spinners.evaluate().length, before, reason: '$name ended');
      expect(tester.getRect(control), rest, reason: '$name ended');
      call = Completer();
      await tester.tap(control);
      await tester.pump();
      expect(calls, 2, reason: '$name again');
      call.complete();
      await tester.pump(Duration.zero);
    }
  });

  testWidgets("a busy link in a line keeps its text's room: what follows "
      "doesn't move", (tester) async {
    final call = Completer<void>();
    await tester.pumpWidget(
      themed(
        Center(
          child: SizedBox(
            width: 260,
            child: Wrap(
              spacing: 4,
              children: [
                const Text('#537 merged into main,'),
                LinkText('Clean up…', onTap: () => call.future),
                const Text('then water the ferns by the shed'),
              ],
            ),
          ),
        ),
      ),
    );
    final link = find.byType(LinkText);
    final after = find.text('then water the ferns by the shed');
    final (linkAt, afterAt) = (tester.getRect(link), tester.getRect(after));
    await tester.tap(link);
    await tester.pump(Waits.loading);
    final spinner = find.descendant(of: link, matching: find.byType(Spinner));
    expect(spinner, findsOne);
    // At the text's start, as wide as its room was.
    expect(tester.getRect(spinner).left, linkAt.left);
    expect((tester.getRect(link), tester.getRect(after)), (linkAt, afterAt));
    call.complete();
    await tester.pump(Duration.zero);
  });
}
