import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nushi/composer/replies.dart' show Reply;
import 'package:nushi/editor/source_menu.dart';
import 'package:nushi/editor/sumi_menu.dart';
import 'package:nushi/editor/sumi_theme.dart';
import 'package:nushi/flutter_ui.dart';
import 'package:sumi/sumi.dart';

import 'harness.dart';
import 'shown_source.dart' show flushWork;

// The code view's right-click menu (issue 75): sumi reports the press,
// placed as a text field places it, and the read-only source's rows open
// there, each doing its job on the view's text.

const _text =
    'package sample\n'
    '\n'
    'func reader() int {\n'
    '\treturn 42\n'
    '}\n';

/// The clipboard as the app sees it: what it was given; a paste reads
/// [pasted].
List<String> _clipboard(WidgetTester tester, {String pasted = ''}) {
  final copied = <String>[];
  tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
    SystemChannels.platform,
    (call) async => switch (call.method) {
      'Clipboard.setData' => () {
        copied.add((call.arguments as Map)['text'] as String);
      }(),
      'Clipboard.getData' => {'text': pasted},
      _ => null,
    },
  );
  return copied;
}

Finder _row(String label) =>
    find.ancestor(of: find.text(label), matching: find.byType(MenuItemButton));

bool _on(WidgetTester tester, String label) =>
    tester.widget<MenuItemButton>(_row(label)).onPressed != null;

final class _Menu {
  new(this.controller);

  final CodeTextController controller;
  final quoted = <Reply>[];
  final focus = FocusNode(debugLabel: 'code view');
  int found = 0;

  late final actions = SourceActions(
    folder: '/work/sample',
    path: '/work/sample/cmd/reader.go',
    onQuote: quoted.add,
    onReveal: () {},
    onOpen: () {},
  );

  /// The menu over a code view of [controller], with Find….
  Future<void> show(WidgetTester tester) async {
    await tester.pumpWidget(
      themed(
        CodeTextMenu(
          controller: controller,
          actions: actions,
          onFind: () => found++,
          builder: (context, onSecondaryTap) => CodeText(
            controller: controller,
            theme: codeTextTheme(context),
            focusNode: focus,
            onSecondaryTap: onSecondaryTap,
          ),
        ),
      ),
    );
  }

  /// A secondary press on [line], as sumi reports it.
  Future<void> press(WidgetTester tester, int line) async {
    final view = tester.widget<CodeText>(find.byType(CodeText));
    final at =
        tester.getTopLeft(find.byType(CodeText)) +
        Offset(120, 20.0 + 17 * line);
    view.onSecondaryTap!(
      CodeTap(
        global: at,
        line: line,
        column: 0,
        insideSelection: false,
        inGutter: false,
      ),
    );
    await tester.pumpAndSettle();
  }
}

void main() {
  testWidgets('read-only: Copy and Quote want a selection, Copy path the '
      "line pressed; no Cut or Paste; Find… opens the view's find", (
    tester,
  ) async {
    final c = CodeTextController(_text, readOnly: true);
    addTearDown(c.dispose);
    final copied = _clipboard(tester);
    final m = _Menu(c);
    await m.show(tester);
    await m.press(tester, 3);
    expect(find.text('Cut'), findsNothing);
    expect(find.text('Paste'), findsNothing);
    expect(_on(tester, 'Copy'), isFalse);
    expect(_on(tester, 'Quote in reply'), isFalse);
    expect(_on(tester, 'Find…'), isTrue);
    await tester.tap(_row('Copy path'));
    await tester.pumpAndSettle();
    expect(copied, ['cmd/reader.go:4']);
    await m.press(tester, 0);
    await tester.tap(_row('Find…'));
    await tester.pumpAndSettle();
    expect(m.found, 1);
  });

  testWidgets('with a selection: Copy copies it, Copy path takes its first '
      "line, Quote in reply quotes its lines; Select All's is line 1", (
    tester,
  ) async {
    final c = CodeTextController(_text, readOnly: true);
    addTearDown(c.dispose);
    final copied = _clipboard(tester);
    final m = _Menu(c);
    await m.show(tester);
    final start = c.document.lineStart(2);
    c.selection = CodeSelection.single(
      SelectionRange(start, c.document.lineEnd(3)),
    );
    await m.press(tester, 4);
    await tester.tap(_row('Copy'));
    await tester.pumpAndSettle();
    expect(copied, ['func reader() int {\n\treturn 42']);
    await m.press(tester, 4);
    await tester.tap(_row('Copy path'));
    await tester.pumpAndSettle();
    expect(copied.last, 'cmd/reader.go:3');
    await m.press(tester, 4);
    await tester.tap(_row('Quote in reply'));
    await tester.pumpAndSettle();
    expect(m.quoted.single.quote, contains('cmd/reader.go'));
    expect(m.quoted.single.quote, contains('\treturn 42'));
    c.selectAll();
    await m.press(tester, 4);
    await tester.tap(_row('Copy path'));
    await tester.pumpAndSettle();
    expect(copied.last, 'cmd/reader.go:1');
  });

  testWidgets('editable: Cut wants a selection and Paste is there; turned '
      'read-only, both go', (tester) async {
    final c = CodeTextController(_text, readOnly: false);
    addTearDown(c.dispose);
    final m = _Menu(c);
    await m.show(tester);
    await m.press(tester, 0);
    expect(_on(tester, 'Cut'), isFalse);
    expect(_on(tester, 'Paste'), isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    c.selection = const CodeSelection.single(SelectionRange(0, 7));
    await m.press(tester, 0);
    expect(_on(tester, 'Cut'), isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    c.readOnly = true;
    await m.press(tester, 0);
    expect(find.text('Cut'), findsNothing);
    expect(find.text('Paste'), findsNothing);
    expect(_on(tester, 'Copy'), isTrue);
  });

  testWidgets('the view keeps the focus with the menu open, so ⌘C copies; '
      'Esc closes it', (tester) async {
    final copied = _clipboard(tester);
    final c = CodeTextController(_text, readOnly: true);
    addTearDown(c.dispose);
    final m = _Menu(c);
    await m.show(tester);
    final focus = m.focus..requestFocus();
    addTearDown(focus.dispose);
    await tester.pump();
    c.selection = const CodeSelection.single(SelectionRange(0, 7));
    await tester.pump();
    await m.press(tester, 1);
    expect(find.text('Copy path'), findsOne);
    expect(focus.hasFocus, isTrue);
    await press(tester, LogicalKeyboardKey.keyC, cmd: true, settle: false);
    expect(copied, ['package']);
    expect(find.text('Copy path'), findsOne);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.text('Copy path'), findsNothing);
  }, variant: onMac);

  // Fold all and Unfold all (spec C.1.3, S3): Fold all is off while the
  // text has no range to fold, Unfold all while nothing is folded; each
  // does its job on the view's text.
  group('fold rows', () {
    testWidgets('Fold all folds every range, Unfold all opens them', (
      tester,
    ) async {
      final c = CodeTextController(_text, readOnly: true, language: 'go');
      addTearDown(c.dispose);
      final m = _Menu(c);
      await m.show(tester);
      await flushWork(tester);
      expect(c.foldRanges.length, greaterThan(0));
      await m.press(tester, 0);
      expect(_on(tester, 'Fold all'), isTrue);
      expect(_on(tester, 'Unfold all'), isFalse);
      await tester.tap(_row('Fold all'));
      await tester.pumpAndSettle();
      expect(c.folds.at(2), isNotNull);
      await m.press(tester, 0);
      expect(_on(tester, 'Fold all'), isFalse, reason: 'all folded');
      expect(_on(tester, 'Unfold all'), isTrue);
      await tester.tap(_row('Unfold all'));
      await tester.pumpAndSettle();
      expect(c.folds.isEmpty, isTrue);
    });

    // A fold made while the menu is open (a key, a chevron) turns Unfold
    // all on there and then.
    testWidgets('the rows follow a fold made with the menu open', (
      tester,
    ) async {
      final c = CodeTextController(_text, readOnly: true, language: 'go');
      addTearDown(c.dispose);
      final m = _Menu(c);
      await m.show(tester);
      await flushWork(tester);
      await m.press(tester, 0);
      expect(_on(tester, 'Unfold all'), isFalse);
      expect(c.fold(2), isTrue);
      await tester.pumpAndSettle();
      expect(_on(tester, 'Unfold all'), isTrue);
      c.unfold(2);
      await tester.pumpAndSettle();
      expect(_on(tester, 'Unfold all'), isFalse);
    });

    testWidgets('Fold all is off with nothing to fold', (tester) async {
      final c = CodeTextController('one line\nanother', readOnly: true);
      addTearDown(c.dispose);
      final m = _Menu(c);
      await m.show(tester);
      await flushWork(tester);
      await m.press(tester, 0);
      expect(_on(tester, 'Fold all'), isFalse);
      expect(_on(tester, 'Unfold all'), isFalse);
    });
  });
}
