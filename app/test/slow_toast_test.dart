import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:nushi/controls/widgets.dart';
import 'package:nushi/flutter_ui.dart';
import 'package:nushi/motion/motion.dart';

import 'fake_daemon.dart' show loadFonts;
import 'harness.dart';

// A slow call's spinner toast (runAndSay's) never sits over a dialog the
// call opened and waits on (ADR 0153), and goes as its own toast, not
// another's.

Future<BuildContext> _window(WidgetTester tester) async {
  late BuildContext at;
  await tester.pumpWidget(
    themed(
      Builder(
        builder: (context) {
          at = context;
          return const SizedBox.shrink();
        },
      ),
    ),
  );
  return at;
}

Finder _toast(String words) => find.widgetWithText(ToastLine, words);

void main() {
  setUpAll(loadFonts);

  testWidgets("runAndSay's spinner waits under a dialog its call opened, "
      'and shows again once the work goes on', (tester) async {
    final context = await _window(tester);
    final work = Completer<void>();
    unawaited(
      runAndSay(
        context,
        () async {
          await showDialog<void>(
            context: context,
            builder: (_) => const Text('Reload it?'),
          );
          await work.future;
        },
        running: 'Reloading Fern notes…',
        done: 'Reloaded Fern notes',
      ),
    );
    await tester.pump();
    await tester.pump(Waits.slow * 3);
    expect(find.text('Reload it?'), findsOne);
    expect(find.byType(ToastLine), findsNothing);
    Navigator.of(context).pop();
    await tester.pump(Waits.slow);
    await tester.pump();
    expect(_toast('Reloading Fern notes…'), findsOne);
    work.complete();
    await tester.pump();
    await tester.pump(Motion.enter);
    expect(_toast('Reloaded Fern notes'), findsOne);
    expect(_toast('Reloading Fern notes…'), findsNothing);
    await tester.pumpAndSettle(const Duration(seconds: 5));
  });

  testWidgets('its end takes its own spinner away, not a toast that took '
      'its place', (tester) async {
    final context = await _window(tester);
    final work = Completer<void>();
    unawaited(
      runAndSay(context, () => work.future, running: 'Checking the pots…'),
    );
    await tester.pump(Waits.slow);
    await tester.pump();
    expect(_toast('Checking the pots…'), findsOne);
    showToast(Toasts.maybeOf(context), 'Fern watered', replace: true);
    await tester.pump();
    await tester.pump(Motion.enter);
    expect(_toast('Fern watered'), findsOne);
    work.complete();
    await tester.pump();
    await tester.pump(Motion.exit);
    expect(_toast('Fern watered'), findsOne);
    await tester.pumpAndSettle(const Duration(seconds: 5));
  });
}
