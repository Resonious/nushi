import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sumi/sumi.dart';

import '../support/widget/folds.dart';
import '../support/widget/keys.dart';
import '../support/widget/surface.dart';

final TargetPlatformVariant _mac = TargetPlatformVariant.only(
  TargetPlatform.macOS,
);

/// The caret's line.
int _line(CodeTextController c) => c.document.lineAt(c.selection.primary.head);

/// The rows of B.9.3's macOS table that read-only mode keeps, by key and
/// named by selector (B-TABLE-1's read-only half).
final _rows = <KeyRow>[
  row(
    'moveLeft:',
    LogicalKeyboardKey.arrowLeft,
    expect: move(Unit.grapheme, forward: false),
  ),
  row(
    'moveRight:',
    LogicalKeyboardKey.arrowRight,
    expect: move(Unit.grapheme, forward: true),
  ),
  row(
    'moveLeftAndModifySelection:',
    LogicalKeyboardKey.arrowLeft,
    shift: true,
    expect: move(Unit.grapheme, forward: false, extend: true),
  ),
  row(
    'moveRightAndModifySelection:',
    LogicalKeyboardKey.arrowRight,
    shift: true,
    expect: move(Unit.grapheme, forward: true, extend: true),
  ),
  row(
    'moveUp:',
    LogicalKeyboardKey.arrowUp,
    start: 40,
    check: (t, c, _) => expect(_line(c), 0),
  ),
  row(
    'moveDown:',
    LogicalKeyboardKey.arrowDown,
    check: (t, c, _) => expect(_line(c), 1),
  ),
  row(
    'moveUpAndModifySelection:',
    LogicalKeyboardKey.arrowUp,
    shift: true,
    start: 40,
    check: (t, c, _) {
      expect(c.selection.primary.anchor, 40);
      expect(_line(c), 0);
    },
  ),
  row(
    'moveDownAndModifySelection:',
    LogicalKeyboardKey.arrowDown,
    shift: true,
    check: (t, c, _) {
      expect(c.selection.primary.anchor, 5);
      expect(_line(c), 1);
    },
  ),
  row(
    'moveWordLeftAndModifySelection:',
    LogicalKeyboardKey.arrowLeft,
    alt: true,
    shift: true,
    start: 9,
    expect: move(Unit.word, forward: false, extend: true),
  ),
  row(
    'moveWordRightAndModifySelection:',
    LogicalKeyboardKey.arrowRight,
    alt: true,
    shift: true,
    expect: move(Unit.word, forward: true, extend: true),
  ),
  row(
    'moveToLeftEndOfLineAndModifySelection:',
    LogicalKeyboardKey.arrowLeft,
    meta: true,
    shift: true,
    expect: toOffset((d) => 0, extend: true),
  ),
  row(
    'moveToRightEndOfLineAndModifySelection:',
    LogicalKeyboardKey.arrowRight,
    meta: true,
    shift: true,
    expect: toOffset((d) => d.lineEnd(0), extend: true),
  ),
  row(
    'moveToBeginningOfDocumentAndModifySelection: (⌘⇧↑)',
    LogicalKeyboardKey.arrowUp,
    meta: true,
    shift: true,
    start: 60,
    expect: toOffset((d) => 0, extend: true),
  ),
  row(
    'moveToEndOfDocumentAndModifySelection: (⌘⇧↓)',
    LogicalKeyboardKey.arrowDown,
    meta: true,
    shift: true,
    expect: toOffset((d) => d.length, extend: true),
  ),
  row(
    'moveToBeginningOfParagraphAndModifySelection:',
    LogicalKeyboardKey.keyA,
    control: true,
    shift: true,
    expect: toOffset((d) => 0, extend: true),
  ),
  row(
    'moveToEndOfParagraphAndModifySelection:',
    LogicalKeyboardKey.keyE,
    control: true,
    shift: true,
    expect: toOffset((d) => d.lineEnd(0), extend: true),
  ),
  row(
    'moveForwardAndModifySelection:',
    LogicalKeyboardKey.keyF,
    control: true,
    shift: true,
    expect: move(Unit.grapheme, forward: true, extend: true),
  ),
  row(
    'moveBackwardAndModifySelection:',
    LogicalKeyboardKey.keyB,
    control: true,
    shift: true,
    expect: move(Unit.grapheme, forward: false, extend: true),
  ),
  row(
    'moveDownAndModifySelection: (⇧⌃N)',
    LogicalKeyboardKey.keyN,
    control: true,
    shift: true,
    check: (t, c, _) {
      expect(c.selection.primary.anchor, 5);
      expect(_line(c), 1);
    },
  ),
  row(
    'moveUpAndModifySelection: (⇧⌃P)',
    LogicalKeyboardKey.keyP,
    control: true,
    shift: true,
    start: 40,
    check: (t, c, _) {
      expect(c.selection.primary.anchor, 40);
      expect(_line(c), 0);
    },
  ),
  row(
    'moveWordForwardAndModifySelection:',
    LogicalKeyboardKey.keyF,
    control: true,
    alt: true,
    shift: true,
    expect: move(Unit.word, forward: true, extend: true),
  ),
  row(
    'moveWordBackwardAndModifySelection:',
    LogicalKeyboardKey.keyB,
    control: true,
    alt: true,
    shift: true,
    start: 9,
    expect: move(Unit.word, forward: false, extend: true),
  ),
  row(
    'moveWordLeft:',
    LogicalKeyboardKey.arrowLeft,
    alt: true,
    start: 9,
    expect: move(Unit.word, forward: false),
  ),
  row(
    'moveWordRight:',
    LogicalKeyboardKey.arrowRight,
    alt: true,
    expect: move(Unit.word, forward: true),
  ),
  row(
    'moveToLeftEndOfLine:',
    LogicalKeyboardKey.arrowLeft,
    meta: true,
    expect: toOffset((d) => 0),
  ),
  row(
    'moveToRightEndOfLine:',
    LogicalKeyboardKey.arrowRight,
    meta: true,
    expect: toOffset((d) => d.lineEnd(0)),
  ),
  row(
    'moveToBeginningOfDocument:',
    LogicalKeyboardKey.arrowUp,
    meta: true,
    start: 60,
    expect: toOffset((d) => 0),
  ),
  row(
    'moveToEndOfDocument:',
    LogicalKeyboardKey.arrowDown,
    meta: true,
    expect: toOffset((d) => d.length),
  ),
  row(
    'moveBackward:moveToBeginningOfParagraph:',
    LogicalKeyboardKey.arrowUp,
    alt: true,
    start: 40,
    expect: toOffset((d) => d.lineStart(1)),
  ),
  row(
    'moveForward:moveToEndOfParagraph:',
    LogicalKeyboardKey.arrowDown,
    alt: true,
    expect: toOffset((d) => d.lineEnd(0)),
  ),
  row(
    'moveParagraphBackwardAndModifySelection:',
    LogicalKeyboardKey.arrowUp,
    alt: true,
    shift: true,
    start: 40,
    expect: toOffset((d) => d.lineStart(1), extend: true),
  ),
  row(
    'moveParagraphForwardAndModifySelection:',
    LogicalKeyboardKey.arrowDown,
    alt: true,
    shift: true,
    expect: toOffset((d) => d.lineEnd(0), extend: true),
  ),
  row(
    'moveToBeginningOfParagraph:',
    LogicalKeyboardKey.keyA,
    control: true,
    expect: toOffset((d) => 0),
  ),
  row(
    'moveToEndOfParagraph:',
    LogicalKeyboardKey.keyE,
    control: true,
    expect: toOffset((d) => d.lineEnd(0)),
  ),
  row(
    'moveForward:',
    LogicalKeyboardKey.keyF,
    control: true,
    expect: move(Unit.grapheme, forward: true),
  ),
  row(
    'moveBackward:',
    LogicalKeyboardKey.keyB,
    control: true,
    expect: move(Unit.grapheme, forward: false),
  ),
  row(
    'moveDown: (⌃N)',
    LogicalKeyboardKey.keyN,
    control: true,
    check: (t, c, _) => expect(_line(c), 1),
  ),
  row(
    'moveUp: (⌃P)',
    LogicalKeyboardKey.keyP,
    control: true,
    start: 40,
    check: (t, c, _) => expect(_line(c), 0),
  ),
  row(
    'moveWordForward:',
    LogicalKeyboardKey.keyF,
    control: true,
    alt: true,
    expect: move(Unit.word, forward: true),
  ),
  row(
    'moveWordBackward:',
    LogicalKeyboardKey.keyB,
    control: true,
    alt: true,
    start: 9,
    expect: move(Unit.word, forward: false),
  ),
  row(
    'scrollPageDown:',
    LogicalKeyboardKey.pageDown,
    expect: toOffset((d) => 5),
    check: (t, c, pixels) => expect(verticalOf(t).pixels, greaterThan(pixels)),
  ),
  row(
    'scrollPageUp:',
    LogicalKeyboardKey.pageUp,
    scrollTo: 17.0 * 150,
    expect: toOffset((d) => 5),
    check: (t, c, pixels) =>
        expect(verticalOf(t).pixels, pixels - 17.0 * (surfaceRows - 1)),
  ),
  row(
    'pageUpAndModifySelection:',
    LogicalKeyboardKey.pageUp,
    shift: true,
    start: pageUpStart,
    check: (t, c, _) {
      expect(c.selection.primary.anchor, pageUpStart);
      expect(caretLine(c), pageUpLanding(c));
    },
  ),
  row(
    'pageUp:',
    LogicalKeyboardKey.pageUp,
    alt: true,
    start: pageUpStart,
    check: (t, c, _) {
      expect(c.selection.primary.isEmpty, isTrue);
      expect(caretLine(c), pageUpLanding(c));
    },
  ),
  row(
    'pageDownAndModifySelection: (⇧⌃V)',
    LogicalKeyboardKey.keyV,
    control: true,
    shift: true,
    check: (t, c, _) {
      expect(c.selection.primary.anchor, 5);
      expect(_line(c), greaterThanOrEqualTo(surfaceRows - 1));
    },
  ),
  row(
    'pageDownAndModifySelection:',
    LogicalKeyboardKey.pageDown,
    shift: true,
    check: (t, c, _) {
      expect(c.selection.primary.anchor, 5);
      expect(_line(c), greaterThanOrEqualTo(surfaceRows - 1));
    },
  ),
  row(
    'pageDown:',
    LogicalKeyboardKey.pageDown,
    alt: true,
    check: (t, c, _) {
      expect(c.selection.primary.isEmpty, isTrue);
      expect(_line(c), greaterThanOrEqualTo(surfaceRows - 1));
    },
  ),
  row(
    'pageDown: (⌃V)',
    LogicalKeyboardKey.keyV,
    control: true,
    check: (t, c, _) => expect(_line(c), greaterThanOrEqualTo(surfaceRows - 1)),
  ),
  row(
    'scrollToEndOfDocument:',
    LogicalKeyboardKey.end,
    expect: toOffset((d) => 5),
    check: (t, c, _) =>
        expect(verticalOf(t).pixels, verticalOf(t).maxScrollExtent),
  ),
  row(
    'scrollToBeginningOfDocument:',
    LogicalKeyboardKey.home,
    scrollTo: 17.0 * 150,
    expect: toOffset((d) => 5),
    check: (t, c, pixels) {
      expect(pixels, greaterThan(0));
      expect(verticalOf(t).pixels, 0);
    },
  ),
  row(
    'moveToEndOfDocumentAndModifySelection:',
    LogicalKeyboardKey.end,
    shift: true,
    expect: toOffset((d) => d.length, extend: true),
  ),
  row(
    'moveToBeginningOfDocumentAndModifySelection:',
    LogicalKeyboardKey.home,
    shift: true,
    start: 60,
    expect: toOffset((d) => 0, extend: true),
  ),
  row(
    'centerSelectionInVisibleArea:',
    LogicalKeyboardKey.keyL,
    control: true,
    start: 2500,
    check: (t, c, _) {
      // The caret's row at the middle of the viewport.
      final line = _line(c);
      final top = codeBox(t).rowsInView.pieces
          .firstWhere((p) => p.line == line)
          .top;
      expect(top, 0.5 * testSurface.height);
    },
  ),
  row(
    'selectAll (⌘A)',
    LogicalKeyboardKey.keyA,
    meta: true,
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
  group('B-TABLE-1', () {
    for (final r in _rows) {
      testWidgets(r.name, (t) => runRow(t, r), variant: _mac);
    }
  });

  group('B-TABLE-1', () {
    // B.5.2: ⌃G calls onGoToLine once, and moves nothing.
    testWidgets('⌃G asks for a line', (t) async {
      final c = testController(mixedFixture);
      final focus = FocusNode();
      addTearDown(focus.dispose);
      var asked = 0;
      await pumpOnSurface(
        t,
        CodeText(
          controller: c,
          theme: testTheme(),
          focusNode: focus,
          onGoToLine: () => asked++,
        ),
      );
      focus.requestFocus();
      await t.pump();
      caretAt(c, 5);
      await press(t, LogicalKeyboardKey.keyG, control: true);
      expect(asked, 1);
      expect(c.selection.primary.head, 5);
    }, variant: _mac);
  });

  group('B-SEL-6', () {
    // ⌘→ twice on a wrapped row that is not the line's last stays at that
    // row's end, drawn there (bias upstream).
    testWidgets('row end on a wrapped row', (t) async {
      final long = List.filled(60, 'word').join(' ');
      final c = testController('$long\nnext');
      await pumpFocused(t, c, size: const Size(400, 300));
      caretAt(c, 2);
      await press(t, LogicalKeyboardKey.arrowRight, meta: true);
      final first = c.selection.primary;
      expect(first.bias, CaretBias.upstream);
      await press(t, LogicalKeyboardKey.arrowRight, meta: true);
      expect(c.selection.primary.head, first.head);
      final piece = codeBox(t).rowsInView.pieces.first.layout;
      expect(piece.caretRect(first.head, CaretBias.upstream).top, 0);
    }, variant: _mac);
  });

  group('B-KEY-7', () {
    // Under a WidgetsApp (whose ⌘ arrows are ScrollIntents) ⌘↓ moves the
    // caret to the end and the view follows; ⌥⌘↓ still reaches an
    // ancestor.
    testWidgets('⌘↓ moves the caret under a WidgetsApp', (t) async {
      final c = testController(mixedFixture);
      final focus = FocusNode();
      addTearDown(focus.dispose);
      var ancestor = 0;
      await t.pumpWidget(
        WidgetsApp(
          color: const Color(0xFF000000),
          builder: (context, _) => CallbackShortcuts(
            bindings: {
              const SingleActivator(
                LogicalKeyboardKey.arrowDown,
                meta: true,
                alt: true,
              ): () =>
                  ancestor++,
            },
            child: CodeText(
              controller: c,
              theme: testTheme(),
              focusNode: focus,
            ),
          ),
        ),
      );
      focus.requestFocus();
      await t.pump();
      await press(t, LogicalKeyboardKey.arrowDown, meta: true);
      expect(c.selection.primary.head, c.document.length);
      expect(verticalOf(t).pixels, verticalOf(t).maxScrollExtent);
      await press(t, LogicalKeyboardKey.arrowDown, meta: true, alt: true);
      expect(ancestor, 1);
    }, variant: _mac);
  });

  group('B-FOLD-8', () {
    // ⌥⌘[ folds the innermost range holding the caret, again the next
    // one out; ⌥⌘] unfolds the fold on the caret's row.
    testWidgets('fold keys', (t) async {
      final c = await _nested(t);
      await press(t, LogicalKeyboardKey.bracketLeft, meta: true, alt: true);
      expect(c.folds.at(1), isNotNull);
      expect(c.document.lineAt(c.selection.primary.head), 1);
      await press(t, LogicalKeyboardKey.bracketLeft, meta: true, alt: true);
      expect(c.folds.at(0), isNotNull);
      await press(t, LogicalKeyboardKey.bracketRight, meta: true, alt: true);
      expect(c.folds.at(0), isNull);
      expect(c.folds.at(1), isNotNull, reason: 'the inner one stays');
      // No fold on the caret's row: nothing opens, not even one inside.
      await press(t, LogicalKeyboardKey.bracketRight, meta: true, alt: true);
      expect(c.folds.at(1), isNotNull, reason: 'a fold off the row stays');
      caretAt(c, c.document.lineEnd(1));
      await press(t, LogicalKeyboardKey.bracketRight, meta: true, alt: true);
      expect(c.folds.isEmpty, isTrue);
    }, variant: _mac);
  });
}
