import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nushi/controls/widgets.dart';
import 'package:nushi/flutter_ui.dart';
import 'package:nushi/motion/motion.dart';
import 'package:nushi/motion/spinner.dart';
import 'package:nushi/theme/theme.dart';

import 'fake_daemon.dart' show loadFonts;
import 'harness.dart';

// A press whose handler returns a Future (ADR 0153): one press until it
// ends, the pressed tint kept, a spinner in the button's content's place
// past Waits.loading while its route is on top, its error shown.

const _label = 'Water the ferns';

Finder get _button => find.widgetWithText(Button, _label);

Finder get _spinner =>
    find.descendant(of: _button, matching: find.byType(Spinner));

/// A button on its own in the app's theme.
Future<void> _show(WidgetTester tester, Widget button) =>
    tester.pumpWidget(themed(Center(child: button)));

/// A button of a kind, pressed to [_Make]'s call.
typedef _Make = Button Function(ButtonKind kind, FutureOr<void> Function());

/// The time past which a running press is busy.
const _justPast = Duration(milliseconds: 1);

void main() {
  setUpAll(loadFonts);

  testWidgets('running at once, busy past Waits.loading, ended with its '
      'call; a screen reader hears busy, not disabled', (tester) async {
    final handle = tester.ensureSemantics();
    final call = Completer<void>();
    var calls = 0;
    await _show(
      tester,
      Button(
        label: _label,
        onPressed: () {
          calls++;
          return call.future;
        },
      ),
    );
    await tester.tap(_button);
    await tester.pump();
    expect(calls, 1);
    expect(_spinner, findsNothing);
    await tester.pump(Waits.loading - _justPast);
    expect(_spinner, findsNothing);
    await tester.pump(_justPast);
    expect(_spinner, findsOne);
    // Its words are laid out, unseen, and still heard.
    expect(find.text(_label), findsOne);
    expect(
      tester.getSemantics(_button),
      matchesSemantics(
        label: _label,
        value: 'Busy',
        isButton: true,
        hasEnabledState: true,
        isEnabled: true,
        isFocusable: true,
        hasTapAction: true,
        hasFocusAction: true,
      ),
    );
    call.complete();
    await tester.pump(Duration.zero);
    expect(_spinner, findsNothing);
    await tester.tap(_button);
    await tester.pump();
    expect(calls, 2, reason: 'pressable again once its call ended');
    handle.dispose();
  });

  testWidgets('a keyboard press keeps the pressed tint while it runs; a '
      "Pressable that doesn't draw busy is at half strength", (tester) async {
    final call = Completer<void>();
    ControlLook? look;
    await _show(
      tester,
      Pressable(
        onTap: () => call.future,
        builder: (context, l) {
          look = l;
          return const SizedBox.square(dimension: 40);
        },
      ),
    );
    Finder half() => find.descendant(
      of: find.byType(Pressable),
      matching: find.byWidgetPredicate((w) => w is Opacity && w.opacity == 0.5),
    );
    await press(tester, LogicalKeyboardKey.tab);
    await press(tester, LogicalKeyboardKey.enter);
    await tester.pump();
    expect(
      (look!.pressed, look!.running, look!.busy, look!.focus),
      (true, true, false, true),
    );
    expect(half(), findsNothing);
    await tester.pump(Waits.loading);
    expect((look!.pressed, look!.running, look!.busy), (true, true, true));
    expect(half(), findsOne);
    call.complete();
    await tester.pump(Duration.zero);
    expect((look!.pressed, look!.running, look!.busy), (false, false, false));
    expect(half(), findsNothing);
  });

  testWidgets('a second click, Enter and Space do nothing while it runs, '
      "and the focus stays on it, not on the dialog's Cancel", (tester) async {
    final call = Completer<void>();
    var calls = 0;
    var cancels = 0;
    const home = ValueKey('home');
    await tester.pumpWidget(themed(const SizedBox(key: home)));
    final context = tester.element(find.byKey(home));
    unawaited(
      showDialog<void>(
        context: context,
        builder: (_) => nushiDialog(
          'Water the ferns now?',
          const Text('The bed by the shed is dry.'),
          [
            Button(
              label: 'Cancel',
              autofocus: true,
              onPressed: () => cancels++,
            ),
            Button(
              label: _label,
              kind: ButtonKind.primary,
              onPressed: () {
                calls++;
                return call.future;
              },
            ),
          ],
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(focusedButton(tester), 'Cancel');
    await press(tester, LogicalKeyboardKey.tab);
    await tester.pump();
    expect(focusedButton(tester), _label);
    await press(tester, LogicalKeyboardKey.enter);
    await tester.pump();
    expect(calls, 1);
    await tester.tap(_button);
    await press(tester, LogicalKeyboardKey.enter);
    await press(tester, LogicalKeyboardKey.space);
    await tester.pump(Waits.loading);
    expect(_spinner, findsOne);
    expect((calls, cancels), (1, 0));
    expect(focusedButton(tester), _label);
    call.complete();
    await tester.pump(Duration.zero);
    expect(focusedButton(tester), _label);
    await press(tester, LogicalKeyboardKey.enter);
    expect((calls, cancels), (2, 0));
  });

  testWidgets("an error the call doesn't catch is shown, and it ends", (
    tester,
  ) async {
    await _show(
      tester,
      Button(
        label: _label,
        onPressed: () async {
          await Future<void>.delayed(Waits.slow);
          throw StateError('The hose is kinked');
        },
      ),
    );
    await tester.tap(_button);
    await tester.pump(Waits.slow);
    await tester.pumpAndSettle();
    expect(find.text('Bad state: The hose is kinked'), findsOne);
    expect(_spinner, findsNothing);
    await tester.pump(failureFor);
    await tester.pumpAndSettle();
  });

  testWidgets('nothing looks pressed while a dialog its call opened is up; '
      'pressed and busy again once it closes if the call goes on', (
    tester,
  ) async {
    final work = Completer<void>();
    ControlLook? look;
    await tester.pumpWidget(
      themed(
        Center(
          child: Builder(
            builder: (context) => Pressable(
              onTap: () async {
                await showDialog<void>(
                  context: context,
                  builder: (context) => nushiDialog(
                    'Which bed?',
                    const Text('The ferns by the pond.'),
                    [
                      Button(
                        label: 'Done',
                        onPressed: () => Navigator.pop(context),
                      ),
                    ],
                  ),
                );
                await work.future;
              },
              builder: (context, l) {
                look = l;
                return const SizedBox.square(dimension: 40);
              },
            ),
          ),
        ),
      ),
    );
    await press(tester, LogicalKeyboardKey.tab);
    await press(tester, LogicalKeyboardKey.enter);
    await tester.pump();
    await tester.pump(Waits.loading * 2);
    expect(find.text('Which bed?'), findsOne);
    expect((look!.pressed, look!.running, look!.busy), (false, false, false));
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    expect((look!.pressed, look!.running, look!.busy), (true, true, true));
    work.complete();
    await tester.pump(Duration.zero);
    expect((look!.pressed, look!.running, look!.busy), (false, false, false));
  });

  testWidgets('nothing busy while a dialog its call opened is up; busy '
      'again once it closes if the call goes on', (tester) async {
    final work = Completer<void>();
    await tester.pumpWidget(
      themed(
        Center(
          child: Builder(
            builder: (context) => Button(
              label: _label,
              onPressed: () async {
                await showDialog<void>(
                  context: context,
                  builder: (context) => nushiDialog(
                    'Which bed?',
                    const Text('The ferns by the pond.'),
                    [
                      Button(
                        label: 'Done',
                        onPressed: () => Navigator.pop(context),
                      ),
                    ],
                  ),
                );
                await work.future;
              },
            ),
          ),
        ),
      ),
    );
    await tester.tap(_button);
    await tester.pump();
    await tester.pump(Waits.loading * 2);
    expect(find.text('Which bed?'), findsOne);
    expect(_spinner, findsNothing);
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    expect(find.text('Which bed?'), findsNothing);
    expect(_spinner, findsOne);
    work.complete();
    await tester.pump(Duration.zero);
    expect(_spinner, findsNothing);
  });

  testWidgets('the same size and place at rest, running and busy, for '
      'every kind, size and part', (tester) async {
    final parts = <String, _Make>{
      'plain': (kind, tap) => Button(label: _label, kind: kind, onPressed: tap),
      'icon': (kind, tap) => Button(
        label: _label,
        kind: kind,
        icon: Icons.water_drop,
        onPressed: tap,
      ),
      'hint': (kind, tap) =>
          Button(label: _label, kind: kind, hint: '⌘W', onPressed: tap),
      'menu': (kind, tap) =>
          Button(label: _label, kind: kind, menu: true, onPressed: tap),
      'wrap': (kind, tap) => Button(
        label: '$_label by the shed, the pond and the old stone wall',
        kind: kind,
        wrap: true,
        onPressed: tap,
      ),
      'roomFor': (kind, tap) => Button(
        label: _label,
        kind: kind,
        roomFor: const ['Watering the ferns…'],
        onPressed: tap,
      ),
    };
    for (final kind in ButtonKind.values) {
      for (final size in ControlSize.values) {
        for (final MapEntry(key: part, value: make) in parts.entries) {
          final call = Completer<void>();
          final button = ControlScale(
            size: size,
            child: make(kind, () => call.future),
          );
          await _show(
            tester,
            SizedBox(
              width: 220,
              child: Center(
                // A phone's: its wrap and its target.
                child: size == ControlSize.touch
                    ? TouchTargets(child: button)
                    : button,
              ),
            ),
          );
          final face = find.byType(Button);
          final what = '$kind $size $part';
          final rest = tester.getRect(face);
          await tester.tap(face);
          await tester.pump();
          expect(tester.getRect(face), rest, reason: '$what running');
          await tester.pump(Waits.loading);
          expect(
            find.descendant(of: face, matching: find.byType(Spinner)),
            findsOne,
            reason: '$what busy',
          );
          expect(tester.getRect(face), rest, reason: '$what busy');
          call.complete();
          await tester.pump(Duration.zero);
          expect(tester.getRect(face), rest, reason: '$what ended');
        }
      }
    }
  });

  testWidgets('two controls with one guard are one press, and a row built '
      'anew keeps it', (tester) async {
    var call = Completer<void>();
    var calls = 0;
    Future<void> water() {
      calls++;
      return call.future;
    }

    Widget pair({required Key first}) => Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Button(key: first, label: _label, guard: #water, onPressed: water),
        Button(label: 'Water them', guard: #water, onPressed: water),
      ],
    );
    await _show(tester, pair(first: const ValueKey(1)));
    await tester.tap(_button);
    await tester.pump();
    await tester.tap(find.text('Water them'));
    await tester.pump(Waits.loading);
    expect(calls, 1);
    expect(find.byType(Spinner), findsNWidgets(2));
    // The first built anew, as a lazy list recycles a row: still running.
    await _show(tester, pair(first: const ValueKey(2)));
    expect(find.byType(Spinner), findsNWidgets(2));
    await tester.tap(_button);
    await tester.pump();
    expect(calls, 1);
    call.complete();
    await tester.pump(Duration.zero);
    expect(find.byType(Spinner), findsNothing);
    call = Completer();
    await tester.tap(find.text('Water them'));
    await tester.pump();
    expect(calls, 2);
    call.complete();
    await tester.pump(Duration.zero);
  });

  testWidgets('a handler that returns nothing starts no timer and no '
      'rebuild', (tester) async {
    var builds = 0;
    var calls = 0;
    await _show(
      tester,
      Pressable(
        onTap: () => calls++,
        builder: (context, look) {
          builds++;
          return const SizedBox.square(dimension: 40);
        },
      ),
    );
    final face = find.byType(Pressable);
    // Focused from the keyboard: Enter presses it with no pointer's tint.
    await press(tester, LogicalKeyboardKey.tab);
    await tester.pump();
    final before = builds;
    var timers = 0;
    await runZoned(
      () => press(tester, LogicalKeyboardKey.enter),
      zoneSpecification: ZoneSpecification(
        createTimer: (self, parent, zone, duration, f) {
          timers++;
          return parent.createTimer(zone, duration, f);
        },
      ),
    );
    await tester.pump(Waits.loading * 2);
    expect((calls, timers, builds - before), (1, 0, 0));
    // A click: its press's tint, down and up in one frame, and nothing
    // more.
    final clicked = builds;
    await tester.tap(face);
    await tester.pump(Waits.loading * 2);
    expect((calls, builds - clicked), (2, 1));
  });

  testWidgets('gone while its call runs: its timer goes, and the call '
      'ending touches nothing', (tester) async {
    final call = Completer<void>();
    await _show(tester, Button(label: _label, onPressed: () => call.future));
    await tester.tap(_button);
    await tester.pump();
    await _show(tester, const SizedBox());
    await tester.pump(Waits.loading * 2);
    call.complete();
    await tester.pump(Duration.zero);
    // The test's end fails on a timer left pending.
  });
}
