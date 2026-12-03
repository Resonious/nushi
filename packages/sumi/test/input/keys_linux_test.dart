import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sumi/sumi.dart';

import '../support/widget/editing.dart';
import '../support/widget/folds.dart';
import '../support/widget/keys.dart';
import '../support/widget/surface.dart';

final TargetPlatformVariant _linux = TargetPlatformVariant.only(
  TargetPlatform.linux,
);

/// The caret's line.
int _line(CodeTextController c) => c.document.lineAt(c.selection.primary.head);

/// The move rows of B.9.3's Linux and Windows table (read-only, S2).
List<KeyRow> _moves() => [
  row(
    '←',
    LogicalKeyboardKey.arrowLeft,
    expect: move(Unit.grapheme, forward: false),
  ),
  row(
    '→',
    LogicalKeyboardKey.arrowRight,
    expect: move(Unit.grapheme, forward: true),
  ),
  row(
    'Shift+←',
    LogicalKeyboardKey.arrowLeft,
    shift: true,
    expect: move(Unit.grapheme, forward: false, extend: true),
  ),
  row(
    'Shift+→',
    LogicalKeyboardKey.arrowRight,
    shift: true,
    expect: move(Unit.grapheme, forward: true, extend: true),
  ),
  row(
    '↑',
    LogicalKeyboardKey.arrowUp,
    start: 40,
    check: (t, c, _) => expect(_line(c), 0),
  ),
  row(
    '↓',
    LogicalKeyboardKey.arrowDown,
    check: (t, c, _) => expect(_line(c), 1),
  ),
  row(
    'Ctrl+←',
    LogicalKeyboardKey.arrowLeft,
    control: true,
    start: 9,
    expect: move(Unit.word, forward: false),
  ),
  row(
    'Ctrl+→',
    LogicalKeyboardKey.arrowRight,
    control: true,
    expect: move(Unit.word, forward: true),
  ),
  row(
    'Ctrl+Shift+→',
    LogicalKeyboardKey.arrowRight,
    control: true,
    shift: true,
    expect: move(Unit.word, forward: true, extend: true),
  ),
  row('Home', LogicalKeyboardKey.home, expect: toOffset((d) => 0)),
  row('End', LogicalKeyboardKey.end, expect: toOffset((d) => d.lineEnd(0))),
  row(
    'Shift+End',
    LogicalKeyboardKey.end,
    shift: true,
    expect: toOffset((d) => d.lineEnd(0), extend: true),
  ),
  row(
    'Ctrl+Home',
    LogicalKeyboardKey.home,
    control: true,
    start: 60,
    expect: toOffset((d) => 0),
  ),
  row(
    'Ctrl+End',
    LogicalKeyboardKey.end,
    control: true,
    expect: toOffset((d) => d.length),
  ),
  row(
    'Ctrl+Shift+End',
    LogicalKeyboardKey.end,
    control: true,
    shift: true,
    expect: toOffset((d) => d.length, extend: true),
  ),
  row(
    'Page Down',
    LogicalKeyboardKey.pageDown,
    check: (t, c, _) {
      expect(c.selection.primary.isEmpty, isTrue);
      expect(_line(c), greaterThanOrEqualTo(surfaceRows - 1));
    },
  ),
  row(
    'Shift+Page Down',
    LogicalKeyboardKey.pageDown,
    shift: true,
    check: (t, c, _) {
      expect(c.selection.primary.anchor, 5);
      expect(_line(c), greaterThanOrEqualTo(surfaceRows - 1));
    },
  ),
  row(
    'Ctrl+A',
    LogicalKeyboardKey.keyA,
    control: true,
    expect: (s) => SelectionRange(0, s.doc.length),
  ),
];

/// A focused view of [goNested] with its ranges, the caret on line 2
/// (inside both ranges).
Future<CodeTextController> _nested(WidgetTester t) async {
  final c = testController(goNested, language: 'go');
  await pumpFocused(t, c);
  await settleWork(t);
  caretAt(c, c.document.lineStart(2) + 2);
  return c;
}

void main() {
  group('B-TABLE-2', () {
    for (final r in [..._moves(), ...pcMoreMoves()]) {
      testWidgets(r.name, (t) => runRow(t, r), variant: _linux);
    }
  });

  group('B-KEY', () {
    // B-KEY-6: Linux Alt+← and Alt+→ are the editor's line start and end,
    // not the app's Back and Forward.
    testWidgets('alt arrows', (t) async {
      await runRow(
        t,
        row(
          'Alt+←',
          LogicalKeyboardKey.arrowLeft,
          alt: true,
          expect: toOffset((d) => 0),
        ),
      );
      await runRow(
        t,
        row(
          'Alt+→',
          LogicalKeyboardKey.arrowRight,
          alt: true,
          expect: toOffset((d) => d.lineEnd(0)),
        ),
      );
    }, variant: _linux);

    // B-KEY-8's moves: Ctrl+Home and Ctrl+End, Ctrl+← (S2); the deletes
    // are S4's.
    testWidgets('Ctrl+Home goes to document start', (t) async {
      await runRow(
        t,
        row(
          'Ctrl+Home',
          LogicalKeyboardKey.home,
          control: true,
          start: 70,
          expect: toOffset((d) => 0),
        ),
      );
      await runRow(
        t,
        row(
          'Ctrl+End',
          LogicalKeyboardKey.end,
          control: true,
          expect: toOffset((d) => d.length),
        ),
      );
      await runRow(
        t,
        row(
          'Ctrl+←',
          LogicalKeyboardKey.arrowLeft,
          control: true,
          start: 9,
          expect: move(Unit.word, forward: false),
        ),
      );
    }, variant: _linux);
  });

  group('B-FOLD-8', () {
    // Ctrl+- folds and Ctrl+= unfolds; the numpad's - and + too.
    testWidgets('fold keys', (t) async {
      final c = await _nested(t);
      await press(t, LogicalKeyboardKey.minus, control: true);
      expect(c.folds.at(1), isNotNull);
      await press(t, LogicalKeyboardKey.numpadSubtract, control: true);
      expect(c.folds.at(0), isNotNull);
      await press(t, LogicalKeyboardKey.equal, control: true);
      expect(c.folds.at(0), isNull);
      caretAt(c, c.document.lineEnd(1));
      await press(t, LogicalKeyboardKey.numpadAdd, control: true);
      expect(c.folds.isEmpty, isTrue);
    }, variant: _linux);

    // On JIS `=` is Shift+`-`: Ctrl+Shift with the logical `=` unfolds.
    testWidgets('unfold with shifted equal', (t) async {
      final c = await _nested(t);
      await press(t, LogicalKeyboardKey.minus, control: true);
      expect(c.folds.at(1), isNotNull);
      await press(t, LogicalKeyboardKey.equal, control: true, shift: true);
      expect(c.folds.isEmpty, isTrue);
    }, variant: _linux);
  });

  group('B-TABLE-2 (editable moves)', () {
    // The move rows on an editable view: handled in Dart, by key (the
    // engine's own Home, End and arrows act on the input window only).
    // The web is read-only (decision 4).
    for (final r in [..._moves(), ...pcMoreMoves()]) {
      testWidgets(r.name, (t) async {
        if (kIsWeb) return;
        await runEditableRow(t, r);
      }, variant: _linux);
    }
  });

  group('B-KEY-4', () {
    // Linux editable: Escape, not composing, reaches the ancestor; Home
    // and End are the editor's, in Dart.
    testWidgets('escape and home', (t) async {
      if (kIsWeb) return;
      final c = testController('alpha beta\ngamma', readOnly: false);
      final focus = FocusNode();
      addTearDown(focus.dispose);
      var escapes = 0;
      await pumpOnSurface(
        t,
        CallbackShortcuts(
          bindings: {
            const SingleActivator(LogicalKeyboardKey.escape): () => escapes++,
          },
          child: CodeText(controller: c, theme: testTheme(), focusNode: focus),
        ),
      );
      focus.requestFocus();
      await t.pump();
      await t.pump();
      caretAt(c, 4);
      await t.pump();
      await press(t, LogicalKeyboardKey.escape);
      expect(escapes, 1);
      await press(t, LogicalKeyboardKey.end);
      expect(c.selection.primary.head, 10);
      await press(t, LogicalKeyboardKey.home);
      expect(c.selection.primary.head, 0);
      await press(t, LogicalKeyboardKey.end, control: true);
      expect(c.selection.primary.head, c.document.length);
      expect(c.document.text, 'alpha beta\ngamma');
    }, variant: _linux);
  });
}
