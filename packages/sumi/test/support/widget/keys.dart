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
  await t.sendKeyEvent(key);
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
/// caret starts, the selection the core's command gives from there (null
/// when the row moves no selection), and any further check.
typedef KeyRow = ({
  String name,
  LogicalKeyboardKey key,
  bool meta,
  bool control,
  bool alt,
  bool shift,
  int start,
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
