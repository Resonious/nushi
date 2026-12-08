import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nushi/composer/replies.dart' show Reply;
import 'package:nushi/controls/menu.dart' show MenuEntry;
import 'package:nushi/editor/source_menu.dart';
import 'package:nushi/editor/sumi_menu.dart';
import 'package:nushi/editor/sumi_theme.dart';
import 'package:nushi/flutter_ui.dart';
import 'package:nushi/native/conventions.dart';
import 'package:sumi/sumi.dart';

import 'harness.dart';
import 'shown_source.dart' show flushWork, menuItem, menuItemOn;

// The code view's right-click menu (issue 75): sumi reports the press,
// placed as a text field places it, and the read-only source's rows open
// there, each doing its job on the view's text.

const _text =
    'package sample\n'
    '\n'
    'func reader() int {\n'
    '\treturn 42\n'
    '}\n';

final class _Menu {
  new(this.controller, {this.blame});

  final CodeTextController controller;
  final MenuEntry? Function()? blame;
  bool quotable = true; // whether the chat has a box to quote into
  final quoted = <Reply>[];
  final focus = FocusNode(debugLabel: 'code view');
  int found = 0;

  late final actions = SourceActions(
    folder: '/work/sample',
    path: '/work/sample/cmd/reader.go',
    onQuote: (r) {
      quoted.add(r);
      return true;
    },
    onReveal: () {},
    onOpen: () {},
    blame: blame,
    quotable: () => quotable,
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
    final copied = clipboardCopies(tester);
    final m = _Menu(c);
    await m.show(tester);
    await m.press(tester, 3);
    expect(find.text('Cut'), findsNothing);
    expect(find.text('Paste'), findsNothing);
    expect(menuItemOn(tester, 'Copy'), isFalse);
    expect(menuItemOn(tester, 'Quote in reply'), isFalse);
    expect(menuItemOn(tester, 'Find…'), isTrue);
    await tester.tap(menuItem('Copy path'));
    await tester.pumpAndSettle();
    expect(copied, ['cmd/reader.go:4']);
    await m.press(tester, 0);
    await tester.tap(menuItem('Find…'));
    await tester.pumpAndSettle();
    expect(m.found, 1);
  });

  testWidgets('with a selection: Copy copies it, Copy path takes its first '
      "line, Quote in reply quotes its lines; Select All's is line 1", (
    tester,
  ) async {
    final c = CodeTextController(_text, readOnly: true);
    addTearDown(c.dispose);
    final copied = clipboardCopies(tester);
    final m = _Menu(c);
    await m.show(tester);
    final start = c.document.lineStart(2);
    c.selection = CodeSelection.single(
      SelectionRange(start, c.document.lineEnd(3)),
    );
    await m.press(tester, 4);
    await tester.tap(menuItem('Copy'));
    await tester.pumpAndSettle();
    expect(copied, ['func reader() int {\n\treturn 42']);
    await m.press(tester, 4);
    await tester.tap(menuItem('Copy path'));
    await tester.pumpAndSettle();
    expect(copied.last, 'cmd/reader.go:3');
    await m.press(tester, 4);
    await tester.tap(menuItem('Quote in reply'));
    await tester.pumpAndSettle();
    expect(m.quoted.single.quote, contains('cmd/reader.go'));
    expect(m.quoted.single.quote, contains('\treturn 42'));
    // A chat with no box (archived, or its session gone) offers none.
    m.quotable = false;
    await m.press(tester, 4);
    expect(menuItemOn(tester, 'Quote in reply'), isFalse);
    expect(menuItemOn(tester, 'Copy'), isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    c.selectAll();
    await m.press(tester, 4);
    await tester.tap(menuItem('Copy path'));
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
    expect(menuItemOn(tester, 'Cut'), isFalse);
    expect(menuItemOn(tester, 'Paste'), isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    c.selection = const CodeSelection.single(SelectionRange(0, 7));
    await m.press(tester, 0);
    expect(menuItemOn(tester, 'Cut'), isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    c.readOnly = true;
    await m.press(tester, 0);
    expect(find.text('Cut'), findsNothing);
    expect(find.text('Paste'), findsNothing);
    expect(menuItemOn(tester, 'Copy'), isTrue);
  });

  testWidgets('the view keeps the focus with the menu open, so ⌘C copies; '
      'Esc closes it', (tester) async {
    final copied = clipboardCopies(tester);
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
      expect(menuItemOn(tester, 'Fold all'), isTrue);
      expect(menuItemOn(tester, 'Unfold all'), isFalse);
      await tester.tap(menuItem('Fold all'));
      await tester.pumpAndSettle();
      expect(c.folds.at(2), isNotNull);
      await m.press(tester, 0);
      expect(menuItemOn(tester, 'Fold all'), isFalse, reason: 'all folded');
      expect(menuItemOn(tester, 'Unfold all'), isTrue);
      await tester.tap(menuItem('Unfold all'));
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
      expect(menuItemOn(tester, 'Unfold all'), isFalse);
      expect(c.fold(2), isTrue);
      await tester.pumpAndSettle();
      expect(menuItemOn(tester, 'Unfold all'), isTrue);
      c.unfold(2);
      await tester.pumpAndSettle();
      expect(menuItemOn(tester, 'Unfold all'), isFalse);
    });

    testWidgets('Fold all is off with nothing to fold', (tester) async {
      final c = CodeTextController('one line\nanother', readOnly: true);
      addTearDown(c.dispose);
      final m = _Menu(c);
      await m.show(tester);
      await flushWork(tester);
      await m.press(tester, 0);
      expect(menuItemOn(tester, 'Fold all'), isFalse);
      expect(menuItemOn(tester, 'Unfold all'), isFalse);
    });
  });

  // The file's Blame row (issue #78): where the Files pane's file has
  // Blame, last in the view's group with Fold all and Unfold all; none
  // where it has none.
  group('the Blame row', () {
    testWidgets('after Unfold all, before Show in Finder; picking it runs '
        'its pick', (tester) async {
      var picked = 0;
      final c = CodeTextController(_text, readOnly: true);
      addTearDown(c.dispose);
      final m = _Menu(
        c,
        blame: () => MenuEntry('Show blame', onPick: () => picked++),
      );
      await m.show(tester);
      await m.press(tester, 0);
      double y(String label) => tester.getCenter(menuItem(label)).dy;
      expect(y('Unfold all'), lessThan(y('Show blame')));
      expect(y('Show blame'), lessThan(y(conventions.reveal)));
      await tester.tap(menuItem('Show blame'));
      await tester.pumpAndSettle();
      expect(picked, 1);
      expect(menuItem('Show blame'), findsNothing);
    });

    testWidgets('none without Blame', (tester) async {
      for (final blame in [null, () => null]) {
        final c = CodeTextController(_text, readOnly: true);
        addTearDown(c.dispose);
        final m = _Menu(c, blame: blame);
        await m.show(tester);
        await m.press(tester, 0);
        expect(menuItem('Fold all'), findsOneWidget);
        expect(find.text('Show blame'), findsNothing);
        expect(find.text('Hide blame'), findsNothing);
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
      }
    });
  });
}
