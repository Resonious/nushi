import 'dart:async';
import 'dart:convert';

import 'package:fixnum/fixnum.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nushi/acts.dart' show Act, AppAction, actKeyTaken;
import 'package:nushi/chat.dart' show ChatTab;
import 'package:nushi/chat_keys.dart' show nextChatKey;
import 'package:nushi/conventions.dart';
import 'package:nushi/daemon.dart';
import 'package:nushi/flutter_ui.dart';
import 'package:nushi/gen/nushi/v1/nushi.pb.dart';
import 'package:nushi/key_choice.dart' show sameKey, shortcutText;
import 'package:nushi/main.dart';
import 'package:nushi/native.dart';
import 'package:nushi/settings.dart';
import 'package:nushi/sumi_keys.dart';
import 'package:nushi/sumi_view.dart';
import 'package:nushi/window_drag_linux.dart';
import 'package:sumi/sumi.dart';

import 'fake_daemon.dart';
import 'harness.dart';
import 'shown_source.dart';

// The code view's keys the app owns (spec C.1.5): Fold and Unfold on the
// keys chosen in Settings, ⌥⌘[ and ⌥⌘] (Ctrl+- and Ctrl+= on Linux) by
// default, and the app's own keys still reaching it from a focused code
// view. The code view's only: nothing to check under `codeTextReadOnly`
// false.

/// Go with ranges `0→4` and `1→2` (invented).
const _go =
    'func reader() int {\n'
    '\tif ready {\n'
    '\t\treturn 1\n'
    '\t}\n'
    '\treturn 0\n'
    '}\n';

/// A focused code view of [_go] with its ranges, the caret on line 2.
Future<CodeTextController> _focused(WidgetTester tester) async {
  await tester.pumpWidget(
    themed(
      const SizedBox(
        width: 600,
        height: 300,
        child: CodeTextView(_go, path: 'reader.go'),
      ),
    ),
  );
  await flushWork(tester);
  final view = find.byType(CodeText);
  tester
      .widget<Focus>(
        find.descendant(of: view, matching: find.byType(Focus)).first,
      )
      .focusNode!
      .requestFocus();
  await tester.pump();
  final c = tester.widget<CodeText>(view).controller;
  expect(c.foldRanges.length, 2);
  c.selection = CodeSelection.caret(c.document.lineStart(2) + 2);
  await tester.pump();
  return c;
}

void main() {
  setUpAll(loadFonts);

  group('fold keys', () {
    // The view's bindings put Fold and Unfold on the keys chosen in
    // Settings (their defaults: ⌥⌘[ and ⌥⌘]), and its fold column's
    // tooltips name them.
    testWidgets('the code view takes the chosen keys', (tester) async {
      var keys = codeTextKeys();
      expect(keys.overrides[CodeKey.fold], isNotEmpty);
      expect(keys.overrides[CodeKey.unfold], isNotEmpty);
      expect(keys.tooltipFor?.call(CodeKey.fold, 'Fold'), 'Fold ⌥⌘[');
      expect(keys.tooltipFor?.call(CodeKey.unfold, 'Unfold'), 'Unfold ⌥⌘]');
      shortcutKeys.value = {'fold': 'Alt+Cmd+F'};
      keys = codeTextKeys();
      expect(keys.tooltipFor?.call(CodeKey.fold, 'Fold'), 'Fold ⌥⌘F');
      final fold = keys.overrides[CodeKey.fold]!.single as SingleActivator;
      expect(
        (fold.trigger, fold.meta, fold.alt),
        (LogicalKeyboardKey.keyF, true, true),
      );
    }, variant: onMac);

    // The palette's rows act on the code view with the focus, and show
    // their keys; with none focused they are off.
    testWidgets('the palette folds the focused code view', (tester) async {
      expect([
        for (final a in codeFoldActions()) a.enabled,
      ], everyElement(false));
      final c = await _focused(tester);
      Map<String, AppAction> rows() => {
        for (final a in codeFoldActions()) a.title: a,
      };
      expect(rows()['Fold']!.shortcut, '⌥⌘[');
      expect(rows()['Unfold']!.shortcut, '⌥⌘]');
      expect(rows()['Unfold']!.enabled, isFalse);
      expect(rows()['Unfold all']!.enabled, isFalse);
      await rows()['Fold']!.run();
      expect([for (final b in c.folds.blocks) b.header], [1]);
      await rows()['Unfold']!.run();
      expect(c.folds.isEmpty, isTrue);
      await rows()['Fold all']!.run();
      expect(c.folds.blocks.length, 2);
      // Everything folded: Fold all has nothing left, and with the caret
      // on line 0 Fold has no range left to fold either.
      expect(rows()['Fold all']!.enabled, isFalse);
      expect(c.document.lineAt(c.selection.primary.head), 0);
      expect(rows()['Fold']!.enabled, isFalse);
      expect(rows()['Unfold']!.enabled, isTrue);
      await rows()['Unfold all']!.run();
      expect(c.folds.isEmpty, isTrue);
      // The caret on a line in no range: Fold and Unfold are off.
      c.selection = CodeSelection.caret(c.document.length);
      expect(rows()['Fold']!.enabled, isFalse);
      expect(rows()['Unfold']!.enabled, isFalse);
      expect(rows()['Fold all']!.enabled, isTrue);
    }, variant: onMac);
  });

  group('fold keys', () {
    // ⌥⌘[ folds the innermost range at the caret, again the next out;
    // ⌥⌘] unfolds the fold on the caret's row; on Linux Ctrl+- and
    // Ctrl+=.
    testWidgets('fold and unfold in a focused code view', (tester) async {
      if (!codeTextReadOnly) return;
      final mac = defaultTargetPlatform == TargetPlatform.macOS;
      // On Linux, its conventions (Control is the command key there).
      if (!mac) native.conventions = linuxConventions;
      final c = await _focused(tester);
      Future<void> fold() => mac
          ? press(tester, LogicalKeyboardKey.bracketLeft, cmd: true, alt: true)
          : press(tester, LogicalKeyboardKey.minus, ctrl: true);
      Future<void> unfold() => mac
          ? press(tester, LogicalKeyboardKey.bracketRight, cmd: true, alt: true)
          : press(tester, LogicalKeyboardKey.equal, ctrl: true);
      await fold();
      expect([for (final b in c.folds.blocks) b.header], [1]);
      await fold();
      expect([for (final b in c.folds.blocks) b.header], [0, 1]);
      await unfold();
      expect([for (final b in c.folds.blocks) b.header], [1]);
      // Unfold opens only the fold on the caret's row (spec B.8.3).
      await unfold();
      expect(c.folds.at(1), isNotNull);
      c.selection = CodeSelection.caret(c.document.lineEnd(1));
      await tester.pump();
      await unfold();
      expect(c.folds.isEmpty, isTrue);
    }, variant: const CodeViews({TargetPlatform.macOS, TargetPlatform.linux}));

    // On Linux, a binding given Ctrl+Shift+= in Settings keeps it: the
    // code view leaves that unfold extra out, so the key reaches the
    // app's shortcuts; the numpad's + still unfolds.
    testWidgets('an extra another binding holds is left out', (tester) async {
      native.conventions = linuxConventions;
      const shiftEqual = SingleActivator(
        LogicalKeyboardKey.equal,
        control: true,
        shift: true,
      );
      bool extra() => codeTextKeys().overrides[CodeKey.unfold]!.any(
        (a) => a is SingleActivator && sameKey(a, shiftEqual),
      );
      expect(extra(), isTrue);
      shortcutKeys.value = {'nextChat': shortcutText(shiftEqual)!};
      expect(nextChatKey.single, isNotNull);
      expect(extra(), isFalse);
      expect(codeTextKeys().overrides[CodeKey.unfold], hasLength(2));
    }, variant: onLinux);

    // A key chosen in Settings folds in its place.
    testWidgets('a chosen key folds', (tester) async {
      if (!codeTextReadOnly) return;
      shortcutKeys.value = {'fold': 'Alt+Cmd+F'};
      final c = await _focused(tester);
      await press(tester, LogicalKeyboardKey.keyF, cmd: true, alt: true);
      expect(c.folds.at(1), isNotNull);
    }, variant: macCodeViews);
  });

  group('comment and go to line keys', () {
    // ⌘/ and ⌃G as the app's settable keys; on Linux and Windows Ctrl+/
    // and Ctrl+Shift+G (Ctrl+G is GitHub's there).
    testWidgets('the code view takes their keys', (tester) async {
      final mac = defaultTargetPlatform == TargetPlatform.macOS;
      if (!mac) native.conventions = linuxConventions;
      final keys = codeTextKeys();
      SingleActivator one(CodeKey key) =>
          keys.overrides[key]!.single as SingleActivator;
      final comment = one(CodeKey.toggleComment);
      final go = one(CodeKey.goToLine);
      expect(comment.trigger, LogicalKeyboardKey.slash);
      expect((comment.meta, comment.control), (mac, !mac));
      expect(go.trigger, LogicalKeyboardKey.keyG);
      expect((go.meta, go.control, go.shift), (false, true, !mac));
      shortcutKeys.value = {'comment': 'Alt+Cmd+C', 'goToLine': ''};
      final chosen = codeTextKeys();
      final c = chosen.overrides[CodeKey.toggleComment]!.single;
      expect((c as SingleActivator).trigger, LogicalKeyboardKey.keyC);
      expect(
        chosen.overrides[CodeKey.goToLine],
        isNull,
        reason: 'no key: unbound',
      );
    }, variant: const TargetPlatformVariant({.macOS, .linux}));

    // Settings lists both in the View group, by name.
    testWidgets('Settings lists them', (tester) async {
      expect(Act.comment.keyName, 'Toggle line comment');
      expect(Act.goToLine.keyName, 'Go to line');
      expect(Act.comment.shortcut, '⌘/');
      expect(Act.goToLine.shortcut, '⌃G');
    }, variant: onMac);
  });

  group('the app’s keys from a code view', () {
    // A code view passes the app's keys on before its own (spec B.9.2
    // step 2): ⌘S, ⌘K, ⌃Tab and ⌥⌘↑ go; its own (⌘/, ⌘A) and the
    // default ⌥Z, which types in an editor, stay; a chosen wrap key goes.
    testWidgets('which keys it passes on', (tester) async {
      await _focused(tester);
      Future<bool> passes(
        LogicalKeyboardKey key, {
        bool meta = false,
        bool ctrl = false,
        bool alt = false,
      }) async {
        final held = [
          if (meta) LogicalKeyboardKey.metaLeft,
          if (ctrl) LogicalKeyboardKey.controlLeft,
          if (alt) LogicalKeyboardKey.altLeft,
        ];
        for (final k in held) {
          await tester.sendKeyDownEvent(k);
        }
        final passed = codeTextKeys().passThrough!(
          KeyDownEvent(
            physicalKey: PhysicalKeyboardKey.keyA,
            logicalKey: key,
            timeStamp: Duration.zero,
          ),
        );
        for (final k in held.reversed) {
          await tester.sendKeyUpEvent(k);
        }
        return passed;
      }

      expect(await passes(LogicalKeyboardKey.keyS, meta: true), isTrue);
      expect(await passes(LogicalKeyboardKey.keyK, meta: true), isTrue);
      expect(await passes(LogicalKeyboardKey.tab, ctrl: true), isTrue);
      expect(
        await passes(LogicalKeyboardKey.arrowUp, meta: true, alt: true),
        isTrue,
      );
      expect(await passes(LogicalKeyboardKey.slash, meta: true), isFalse);
      expect(await passes(LogicalKeyboardKey.keyA, meta: true), isFalse);
      expect(await passes(LogicalKeyboardKey.keyZ, alt: true), isFalse);
      shortcutKeys.value = {'wrap': 'Alt+Cmd+W'};
      expect(
        await passes(LogicalKeyboardKey.keyW, meta: true, alt: true),
        isTrue,
      );
    }, variant: onMac);

    // On Linux Alt+Left and Alt+Right are a focused code view's line
    // start and end, never Back and Forward.
    testWidgets('Linux’s Alt+arrows stay with it', (tester) async {
      native.conventions = linuxConventions;
      expect(actKeyTaken(Act.back), isFalse, reason: 'nothing focused');
      await _focused(tester);
      expect(actKeyTaken(Act.back), isTrue);
      expect(actKeyTaken(Act.forward), isTrue);
    }, variant: onLinux);

    // On Windows the code view binds no Alt+arrows (spec B.9.3, Linux
    // only), so Back and Forward keep them from a focused code view.
    testWidgets('Windows’ Alt+arrows stay Back and Forward', (tester) async {
      native.conventions = windowsConventions;
      await _focused(tester);
      expect(actKeyTaken(Act.back), isFalse);
      expect(actKeyTaken(Act.forward), isFalse);
    }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

    // ⌘G opens GitHub from a focused code view.
    testWidgets('⌘G opens GitHub from it', (tester) async {
      if (!codeTextReadOnly) return;
      final d = await _launch(tester);
      d.chats['c']!.openInFiles('src/reader.go');
      await tester.pumpAndSettle();
      await flushWork(tester);
      await tester.tap(find.byType(CodeText), kind: PointerDeviceKind.mouse);
      await tester.pumpAndSettle();
      await press(tester, LogicalKeyboardKey.keyG, cmd: true);
      expect(d.place, isA<GitHubPlace>());
      await closeView(tester, d);
    }, variant: macCodeViews);
  });

  // Ctrl+Shift+[ still goes to the previous tab from a focused code view
  // on Linux (the fold keys took Ctrl+- and Ctrl+=, nothing near it):
  // from the chat's first tab, it steps back round to its last.
  testWidgets('Ctrl+Shift+[ goes to the previous tab from a code view', (
    tester,
  ) async {
    if (!codeTextReadOnly) return;
    final d = await _launch(tester);
    final chat = d.chats['c']!..openInFiles('src/reader.go');
    await tester.pumpAndSettle();
    await flushWork(tester);
    expect(chat.tab.value, ChatTab.chat);
    await tester.tap(find.byType(CodeText), kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    final focused = FocusManager.instance.primaryFocus?.context;
    expect(
      focused != null &&
          find
              .ancestor(
                of: find.byWidget(focused.widget),
                matching: find.byType(CodeText),
              )
              .evaluate()
              .isNotEmpty,
      isTrue,
      reason: 'the code view has the focus',
    );
    await press(tester, LogicalKeyboardKey.bracketLeft, cmd: true, shift: true);
    expect(chat.tab.value, isNot(ChatTab.chat), reason: 'stepped back');
    await closeView(tester, d);
  }, variant: onLinux);
}

/// The app on chat c with its Files pane, whose files are all [_go].
Future<Daemon> _launch(WidgetTester tester) async {
  // On Linux, its window and conventions, as a real Linux machine has.
  if (defaultTargetPlatform == TargetPlatform.linux) {
    native
      ..window = const LinuxWindow()
      ..conventions = linuxConventions;
  }
  viewport(tester, const Size(1700, 900));
  final fake = FakeDaemon([chat('c', 'claude', 'Read the reader')]);
  final opened = <StreamController<Object?>>[];
  addTearDown(() {
    for (final s in opened) {
      unawaited(s.close());
    }
  });
  fake
    ..on(
      (input) => switch (input) {
        FindChatFilesRequest(:final paths) => FindChatFilesResponse(
          found: paths,
        ),
        _ => null,
      },
    )
    ..streams = (input) {
      if (input is! WatchChatFileRequest) return null;
      final s = StreamController<WatchChatFileResponse>()
        ..add(
          WatchChatFileResponse(
            path: '/Users/me/nushi/${input.path}',
            data: utf8.encode(_go),
            size: Int64(_go.length),
          ),
        );
      opened.add(s);
      return s.stream;
    };
  filesChats.value = {'c'};
  final d = await fake.connect(tester);
  d.select('c');
  await tester.pumpWidget(NushiApp(daemon: d));
  await tester.pumpAndSettle();
  return d;
}
