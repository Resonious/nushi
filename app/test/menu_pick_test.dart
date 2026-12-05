import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nushi/controls/controls.dart';
import 'package:nushi/controls/menu.dart';
import 'package:nushi/controls/toast.dart';
import 'package:nushi/flutter_ui.dart';
import 'package:nushi/motion/motion.dart';
import 'package:nushi/motion/spinner.dart';

import 'fake_daemon.dart' show loadFonts;
import 'harness.dart';

// A menu's pick goes through runAction's PressPlace (ADR 0153): no control
// is left to show it, so a slow call says so in a toast, its error shows,
// and a guard key holds past the menu's close, though the pick took away
// what opened it.

Finder _toast(String words) => find.widgetWithText(ToastLine, words);

/// A ⋯ that opens [entries], gone while [shown] says so: a pick may take
/// it away, as archiving takes a chat's sidebar row.
class _Opener extends StatelessWidget {
  const new(this.shown, this.entries, {this.beside});

  final ValueNotifier<bool> shown;
  final List<MenuEntry> entries;
  final Widget? beside;

  @override
  Widget build(BuildContext context) => Center(
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        ValueListenableBuilder(
          valueListenable: shown,
          builder: (context, on, _) => on
              ? MenuIcon(Icons.more_horiz, tooltip: 'More', entries: entries)
              : const SizedBox(width: 30, height: 30),
        ),
        ?beside,
      ],
    ),
  );
}

void main() {
  setUpAll(loadFonts);

  testWidgets('a pick that takes away its opener still runs, says it past '
      'Waits.slow, holds its guard and shows its error', (tester) async {
    final shown = ValueNotifier(true);
    addTearDown(shown.dispose);
    var call = Completer<void>();
    var calls = 0;
    Future<void> archive() {
      calls++;
      shown.value = false;
      return call.future;
    }

    const guard = ('archive', 'fern');
    await tester.pumpWidget(
      themed(
        _Opener(shown, [
          MenuEntry(
            'Archive',
            onPick: archive,
            guard: guard,
            running: 'Archiving…',
          ),
        ], beside: Button(label: 'Archive', onPressed: archive, guard: guard)),
      ),
    );
    await tester.tap(find.byIcon(Icons.more_horiz));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(MenuItemButton, 'Archive'));
    await tester.pump();
    await tester.pump();
    expect(calls, 1);
    expect(find.byIcon(Icons.more_horiz), findsNothing);
    await tester.pump(Waits.slow);
    await tester.pump();
    expect(_toast('Archiving…'), findsOne);
    // The button guarded by the same key is the same press: busy, and
    // a press of it does nothing.
    expect(
      find.descendant(of: find.byType(Button), matching: find.byType(Spinner)),
      findsOne,
    );
    await tester.tap(find.byType(Button));
    await tester.pump();
    expect(calls, 1);
    call.completeError(StateError('the folder is locked'));
    await tester.pump();
    await tester.pump(Motion.enter);
    expect(find.textContaining('the folder is locked'), findsOne);
    expect(_toast('Archiving…'), findsNothing);
    call = Completer<void>();
    await tester.tap(find.byType(Button));
    await tester.pump();
    expect(calls, 2, reason: 'pressable again once the pick ended');
    call.complete();
    await tester.pumpAndSettle(const Duration(seconds: 10));
  });

  testWidgets("a digit's pick and a quick one say nothing; a slow one says "
      'what is happening', (tester) async {
    final call = Completer<void>();
    var quick = 0;
    final shown = ValueNotifier(true);
    addTearDown(shown.dispose);
    await tester.pumpWidget(
      themed(
        Center(
          child: Menu(
            digits: true,
            entries: [
              MenuEntry('Quick', onPick: () async => quick++),
              MenuEntry(
                'Link pull request…',
                onPick: () => call.future,
                running: 'Linking the pull request…',
              ),
            ],
            builder: (context, open) =>
                Button(label: 'Open', onPressed: () => open()),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.digit1);
    await tester.pump(Waits.slow * 2);
    expect(quick, 1);
    expect(find.byType(ToastLine), findsNothing);
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.digit2);
    await tester.pump(Waits.slow);
    await tester.pump();
    expect(_toast('Linking the pull request…'), findsOne);
    call.complete();
    await tester.pumpAndSettle();
    expect(find.byType(ToastLine), findsNothing);
  });

  testWidgets('a long, filtered menu and a row picked in the tap go the '
      'same way', (tester) async {
    final call = Completer<void>();
    await tester.pumpWidget(
      themed(
        Center(
          child: MenuIcon(
            Icons.add,
            tooltip: 'Add',
            entries: [
              MenuEntry(
                'Add files',
                inTap: true,
                onPick: () => call.future,
                running: 'Adding the files…',
              ),
            ],
          ),
        ),
      ),
    );
    await tester.tap(find.byIcon(Icons.add));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add files'));
    await tester.pump(Waits.slow);
    await tester.pump();
    expect(_toast('Adding the files…'), findsOne);
    call.complete();
    await tester.pumpAndSettle();

    final picked = Completer<void>();
    await tester.pumpWidget(
      themed(
        MenuField(
          label: const Text('open'),
          entries: [
            for (var i = 0; i < 12; i++)
              MenuEntry(
                'Fern $i',
                onPick: () => picked.future,
                running: 'Potting fern $i…',
              ),
          ],
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Fern 7');
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump(Waits.slow);
    await tester.pump();
    expect(_toast('Potting fern 7…'), findsOne);
    picked.complete();
    await tester.pumpAndSettle();
  });
}
