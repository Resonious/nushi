import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sumi/sumi.dart';

import 'surface.dart';

/// Mixed ASCII, kana and kanji lines, then plain lines enough for pages
/// (invented text).
final String mixedFixture = [
  'let name = "日本語の文";',
  'かなとカナの行 mixed words here',
  '漢字 kanji 文字列 text',
  'plain ascii line for moves',
  for (var i = 0; i < 300; i++) 'filler line $i with words',
].join('\n');

/// Keys flutter_test's Linux key-code map lacks (its GLFW table has no
/// numpad - or +): sent with the Mac's raw data, which only maps scan
/// codes; the logical key the editor reads is the same.
final Set<LogicalKeyboardKey> _noGlfwCode = {
  LogicalKeyboardKey.numpadSubtract,
  LogicalKeyboardKey.numpadAdd,
};

/// [key] with modifiers held, down and up, then a frame.
Future<void> press(
  WidgetTester t,
  LogicalKeyboardKey key, {
  bool meta = false,
  bool control = false,
  bool alt = false,
  bool shift = false,
}) async {
  final held = [
    if (meta) LogicalKeyboardKey.metaLeft,
    if (control) LogicalKeyboardKey.controlLeft,
    if (alt) LogicalKeyboardKey.altLeft,
    if (shift) LogicalKeyboardKey.shiftLeft,
  ];
  for (final k in held) {
    await t.sendKeyDownEvent(k);
  }
  await t.sendKeyEvent(
    key,
    platform: _noGlfwCode.contains(key) ? 'macos' : null,
  );
  for (final k in held.reversed) {
    await t.sendKeyUpEvent(k);
  }
  await t.pump();
}

/// A focused view of [controller]; its focus node is disposed after the
/// test.
Future<FocusNode> pumpFocused(
  WidgetTester t,
  CodeTextController controller, {
  bool wrap = true,
  Size size = testSurface,
}) async {
  final focus = FocusNode();
  addTearDown(focus.dispose);
  await pumpCode(t, controller, focusNode: focus, wrap: wrap, size: size);
  focus.requestFocus();
  // The focus change lands after this frame; the view shows it in the next.
  await t.pump();
  await t.pump();
  return focus;
}

/// The caret at [offset].
void caretAt(CodeTextController c, int offset) =>
    c.selection = CodeSelection.caret(offset);

/// One row of a key table (B.9.3): the key with its modifiers, where the
/// caret starts, how the view is placed before the key (`scrollTo`
/// pixels, when given), the selection the core's command gives from there
/// (null when the row moves no selection), and any further check.
typedef KeyRow = ({
  String name,
  LogicalKeyboardKey key,
  bool meta,
  bool control,
  bool alt,
  bool shift,
  int start,
  double? scrollTo,
  SelectionRange? Function(CodeState before)? expect,
  void Function(WidgetTester t, CodeTextController c, double pixels)? check,
});

/// A [KeyRow] with every modifier up unless given.
KeyRow row(
  String name,
  LogicalKeyboardKey key, {
  bool meta = false,
  bool control = false,
  bool alt = false,
  bool shift = false,
  int start = 5,
  double? scrollTo,
  SelectionRange? Function(CodeState before)? expect,
  void Function(WidgetTester t, CodeTextController c, double pixels)? check,
}) => (
  name: name,
  key: key,
  meta: meta,
  control: control,
  alt: alt,
  shift: shift,
  start: start,
  scrollTo: scrollTo,
  expect: expect,
  check: check,
);

/// The core's move as the oracle of a row (A.13.1).
SelectionRange? Function(CodeState) move(
  Unit unit, {
  required bool forward,
  bool extend = false,
}) =>
    (s) => moveBy(s, unit, forward: forward, extend: extend)!.selection.primary;

/// A row whose caret lands at [offset] of the document, extending when
/// [extend].
SelectionRange? Function(CodeState) toOffset(
  int Function(CodeDocument doc) offset, {
  bool extend = false,
}) =>
    (s) => SelectionRange(
      extend ? s.selection.primary.anchor : offset(s.doc),
      offset(s.doc),
    );

/// Runs [row] on a focused read-only view of [mixedFixture].
Future<void> runRow(WidgetTester t, KeyRow row, {bool wrap = false}) async {
  final c = testController(mixedFixture);
  await pumpFocused(t, c, wrap: wrap);
  caretAt(c, row.start);
  await t.pump();
  if (row.scrollTo case final to?) {
    verticalOf(t).jumpTo(to);
    await t.pump();
  }
  final before = modelOf(c).state;
  final pixels = verticalOf(t).pixels;
  final expected = row.expect?.call(before);
  await press(
    t,
    row.key,
    meta: row.meta,
    control: row.control,
    alt: row.alt,
    shift: row.shift,
  );
  if (expected != null) {
    final got = c.selection.primary;
    expect((got.anchor, got.head), (expected.anchor, expected.head));
  }
  row.check?.call(t, c, pixels);
  expect(c.document, same(before.doc), reason: 'read-only: no edit');
}

/// The caret's line.
int caretLine(CodeTextController c) =>
    c.document.lineAt(c.selection.primary.head);

/// The move rows of B.9.3's Linux and Windows table (read-only, S2), which
/// both platforms share.
List<KeyRow> pcMoves() => [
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
    check: (t, c, _) => expect(caretLine(c), 0),
  ),
  row(
    '↓',
    LogicalKeyboardKey.arrowDown,
    check: (t, c, _) => expect(caretLine(c), 1),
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
      expect(caretLine(c), greaterThanOrEqualTo(surfaceRows - 1));
    },
  ),
  row(
    'Shift+Page Down',
    LogicalKeyboardKey.pageDown,
    shift: true,
    check: (t, c, _) {
      expect(c.selection.primary.anchor, 5);
      expect(caretLine(c), greaterThanOrEqualTo(surfaceRows - 1));
    },
  ),
  row(
    'Ctrl+A',
    LogicalKeyboardKey.keyA,
    control: true,
    expect: (s) => SelectionRange(0, s.doc.length),
  ),
  row(
    'Shift+↑',
    LogicalKeyboardKey.arrowUp,
    shift: true,
    start: 40,
    check: (t, c, _) {
      expect(c.selection.primary.anchor, 40);
      expect(caretLine(c), 0);
    },
  ),
  row(
    'Shift+↓',
    LogicalKeyboardKey.arrowDown,
    shift: true,
    check: (t, c, _) {
      expect(c.selection.primary.anchor, 5);
      expect(caretLine(c), 1);
    },
  ),
  row(
    'Ctrl+Shift+←',
    LogicalKeyboardKey.arrowLeft,
    control: true,
    shift: true,
    start: 9,
    expect: move(Unit.word, forward: false, extend: true),
  ),
  row(
    'Shift+Home',
    LogicalKeyboardKey.home,
    shift: true,
    expect: toOffset((d) => 0, extend: true),
  ),
  row(
    'Ctrl+Shift+Home',
    LogicalKeyboardKey.home,
    control: true,
    shift: true,
    start: 60,
    expect: toOffset((d) => 0, extend: true),
  ),
  row(
    'Page Up',
    LogicalKeyboardKey.pageUp,
    start: pageUpStart,
    check: (t, c, _) {
      expect(c.selection.primary.isEmpty, isTrue);
      expect(caretLine(c), pageUpLanding(c));
    },
  ),
  row(
    'Shift+Page Up',
    LogicalKeyboardKey.pageUp,
    shift: true,
    start: pageUpStart,
    check: (t, c, _) {
      expect(c.selection.primary.anchor, pageUpStart);
      expect(caretLine(c), pageUpLanding(c));
    },
  ),
];

/// Where the Page Up rows start: about line 100 of [mixedFixture].
const int pageUpStart = 2500;

/// The line Page Up lands on from [pageUpStart], unwrapped: the rows in
/// view less one above it (B.6.2).
int pageUpLanding(CodeTextController c) =>
    c.document.lineAt(pageUpStart) - (surfaceRows - 1);
