import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:nushi/actions/acts.dart';
import 'package:nushi/actions/run_action.dart';
import 'package:nushi/controls/widgets.dart';
import 'package:nushi/flutter_ui.dart';
import 'package:nushi/motion/motion.dart';
import 'package:nushi/motion/spinner.dart';

import 'fake_daemon.dart' show loadFonts;
import 'harness.dart';

// A press with no control left to show it (ADR 0153): runAction guards it
// by the action and its chat, says it in a toast past Waits.slow while
// its route is the top one, and shows its error.

const _justPast = Duration(milliseconds: 1);

/// The window's context, under its navigator, once it's shown.
Future<BuildContext> _window(WidgetTester tester, {Widget? beside}) async {
  late BuildContext at;
  await tester.pumpWidget(
    themed(
      Builder(
        builder: (context) {
          at = context;
          return Center(child: beside ?? const SizedBox.shrink());
        },
      ),
    ),
  );
  return at;
}

Finder _toast(String words) => find.widgetWithText(ToastLine, words);

Finder get _spinnerToast =>
    find.descendant(of: find.byType(ToastLine), matching: find.byType(Spinner));

void main() {
  setUpAll(loadFonts);

  testWidgets('two picks while it runs are one call', (tester) async {
    final context = await _window(tester);
    final call = Completer<void>();
    var calls = 0;
    final a = AppAction(
      .sleep,
      'Sleep chat',
      chat: 'c',
      running: 'Putting the chat to sleep…',
      run: () {
        calls++;
        return call.future;
      },
    );
    runAction(context, a);
    runAction(context, a);
    expect(calls, 1);
    // Another chat's is another press.
    runAction(
      context,
      AppAction(.sleep, 'Sleep chat', chat: 'd', run: () => calls++),
    );
    expect(calls, 2);
    call.complete();
    await tester.pump();
    runAction(context, a);
    expect(calls, 3, reason: 'pickable again once its call ended');
    await tester.pump();
  });

  testWidgets('its toast shows only past Waits.slow, says what is happening, '
      'and goes when the call ends', (tester) async {
    final context = await _window(tester);
    final call = Completer<void>();
    runAction(
      context,
      AppAction(
        .cleanUp,
        'Clean up the worktree…',
        run: () => call.future,
        running: 'Reading the pull request…',
      ),
    );
    await tester.pump(Waits.slow - _justPast);
    expect(find.byType(ToastLine), findsNothing);
    await tester.pump(_justPast);
    await tester.pump();
    expect(_toast('Reading the pull request…'), findsOne);
    expect(_spinnerToast, findsOne);
    call.complete();
    await tester.pumpAndSettle();
    expect(find.byType(ToastLine), findsNothing);
  });

  testWidgets('one that waits with no running words fails a debug assert, '
      'its label said in its place', (tester) async {
    final context = await _window(tester);
    final call = Completer<void>();
    runAction(context, AppAction(.sleep, 'Sleep chat', run: () => call.future));
    await tester.pump(Waits.slow);
    expect(tester.takeException(), isAssertionError);
    // One with empty words is one whose own effect says it: no toast.
    final quiet = Completer<void>();
    runAction(
      context,
      AppAction(.stop, 'Stop the turn', run: () => quiet.future, running: ''),
    );
    await tester.pump(Waits.slow * 2);
    expect(tester.takeException(), isNull);
    call.complete();
    quiet.complete();
    await tester.pumpAndSettle();
  });

  testWidgets('a quick call and one that returns nothing say nothing', (
    tester,
  ) async {
    final context = await _window(tester);
    runAction(context, AppAction(.pin, 'Pin chat', run: () async {}));
    var ran = false;
    runAction(context, AppAction(.rename, 'Rename', run: () => ran = true));
    expect(ran, isTrue);
    await tester.pump(Waits.slow * 2);
    expect(find.byType(ToastLine), findsNothing);
  });

  testWidgets('no toast while a dialog it opened is on top; shown again '
      'past Waits.slow once it closes and the work goes on', (tester) async {
    final context = await _window(tester);
    final work = Completer<void>();
    runAction(
      context,
      AppAction(
        .archive,
        'Archive chat',
        running: 'Archiving the chat…',
        run: () async {
          await showDialog<void>(
            context: context,
            builder: (_) => const Text('Archive it?'),
          );
          await work.future;
        },
      ),
    );
    await tester.pump();
    await tester.pump(Waits.slow * 4);
    expect(find.text('Archive it?'), findsOne);
    expect(find.byType(ToastLine), findsNothing);
    Navigator.of(context).pop();
    await tester.pump();
    expect(find.byType(ToastLine), findsNothing);
    await tester.pump(Waits.slow);
    await tester.pump();
    expect(_toast('Archiving the chat…'), findsOne);
    work.complete();
    await tester.pumpAndSettle();
    expect(find.byType(ToastLine), findsNothing);
  });

  testWidgets('a toast showing goes while a dialog opened later is up', (
    tester,
  ) async {
    final context = await _window(tester);
    final read = Completer<void>();
    final asked = Completer<void>();
    runAction(
      context,
      AppAction(
        .linkPull,
        'Link pull request…',
        running: 'Linking the pull request…',
        run: () async {
          await read.future;
          await showDialog<void>(
            context: context,
            builder: (_) => const Text('Which one?'),
          );
          asked.complete();
        },
      ),
    );
    await tester.pump(Waits.slow);
    await tester.pump();
    expect(_toast('Linking the pull request…'), findsOne);
    read.complete();
    await tester.pumpAndSettle();
    expect(find.text('Which one?'), findsOne);
    expect(find.byType(ToastLine), findsNothing);
    Navigator.of(context).pop();
    await tester.pumpAndSettle();
    expect(asked.isCompleted, isTrue);
    expect(find.byType(ToastLine), findsNothing);
  });

  testWidgets("its error is a failure toast in the spinner's place", (
    tester,
  ) async {
    final context = await _window(tester);
    final call = Completer<void>();
    runAction(
      context,
      AppAction(
        .wake,
        'Wake chat',
        run: () => call.future,
        running: 'Waking the chat…',
      ),
    );
    await tester.pump(Waits.slow);
    await tester.pump();
    expect(_toast('Waking the chat…'), findsOne);
    call.completeError(StateError('the agent would not start'));
    await tester.pump();
    await tester.pump(Motion.enter);
    expect(find.textContaining('the agent would not start'), findsOne);
    expect(_toast('Waking the chat…'), findsNothing);
    expect(_spinnerToast, findsNothing);
  });

  testWidgets('a quick error is shown too', (tester) async {
    final context = await _window(tester);
    runAction(
      context,
      AppAction(
        .wake,
        'Wake chat',
        run: () => Future<void>.error(StateError('no such chat')),
      ),
    );
    await tester.pump();
    await tester.pump(Motion.enter);
    expect(find.textContaining('no such chat'), findsOne);
  });

  testWidgets('a control guarded by the action is one press with it, and '
      'shows it busy', (tester) async {
    var call = Completer<void>();
    var calls = 0;
    final a = AppAction(
      .cleanUp,
      'Clean up the worktree…',
      chat: 'c',
      running: 'Reading the pull request…',
      run: () {
        calls++;
        return call.future;
      },
    );
    final context = await _window(
      tester,
      beside: Button(label: 'Clean up…', onPressed: a.run, guard: a.guard),
    );
    runAction(context, a);
    await tester.pump(Waits.loading);
    expect(
      find.descendant(of: find.byType(Button), matching: find.byType(Spinner)),
      findsOne,
    );
    await tester.tap(find.byType(Button));
    await tester.pump();
    expect(calls, 1);
    call.complete();
    await tester.pumpAndSettle();
    call = Completer<void>();
    await tester.tap(find.byType(Button));
    await tester.pump();
    expect(calls, 2);
    runAction(context, a);
    expect(calls, 2, reason: "the button's press holds the guard");
    await tester.pump(Waits.loading);
  });
}
