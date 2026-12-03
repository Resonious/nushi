import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:sumi/sumi.dart';

import 'surface.dart';

// Fold fixtures the S3 view tests share (invented code): Go whose ranges
// are known by line, and Python for an indent fold.

/// Go with two bracket ranges, `2→5` (reader) and `8→9` (writer), and
/// a nested pair in [goNested].
const String goFolds =
    'package sample\n' // 0
    '\n' // 1
    'func reader() int {\n' // 2
    '\tcount := 1\n' // 3
    '\tcount++\n' // 4
    '\treturn count\n' // 5
    '}\n' // 6
    '\n' // 7
    'func writer() {\n' // 8
    '\twrite()\n' // 9
    '}\n' // 10
    'var tail = 1'; // 11

/// Go with ranges `0→4` (the function) and `1→2` (the `if` inside it).
const String goNested =
    'func reader() int {\n' // 0
    '\tif ready {\n' // 1
    '\t\treturn 1\n' // 2
    '\t}\n' // 3
    '\treturn 0\n' // 4
    '}\n' // 5
    'var tail = 1'; // 6

/// Python with indent ranges `0→2` (brew, its trailing blank to the
/// block below) and `4→5` (pour).
const String pythonFolds =
    'def brew(tea):\n' // 0
    '    hot = tea\n' // 1
    '    return hot\n' // 2
    '\n' // 3
    'def pour():\n' // 4
    '    pass\n' // 5
    'done = True'; // 6

/// A view of [raw] in [language] with its first fold scan landed.
Future<CodeTextController> pumpScanned(
  WidgetTester t,
  String raw, {
  String language = 'go',
  bool wrap = true,
  List<MarkSource> marks = const [],
  Size size = testSurface,
}) async {
  final c = testController(raw, language: language);
  await pumpCode(t, c, wrap: wrap, marks: marks, size: size);
  await settleWork(t);
  expect(c.foldRanges.length, greaterThan(0), reason: 'the scan landed');
  return c;
}

/// A mouse that hovers; removed after the test.
Future<TestPointer> mouse(WidgetTester t) async {
  final p = TestPointer(1, PointerDeviceKind.mouse);
  await t.sendEventToBinding(p.hover(Offset.zero));
  addTearDown(() => t.sendEventToBinding(p.removePointer()));
  return p;
}

/// [p] hovered to [global], then a frame.
Future<void> hoverTo(WidgetTester t, TestPointer p, Offset global) async {
  await t.sendEventToBinding(p.hover(global));
  await t.pump();
}

/// The global centre of the fold column on [line]'s first row.
Offset chevronPoint(WidgetTester t, int line) {
  final box = codeBox(t);
  final fold = box.geometry!.gutter.fold;
  final top = box.rowsInView.pieces.firstWhere((p) => p.line == line).top;
  return box.localToGlobal(Offset(fold.center.dx, top + 8));
}

/// The bounds of every stroke (a line or a path) [calls] draw in [color].
List<Rect> strokesIn(List<RecordedInvocation> calls, Color color) => [
  for (final c in calls)
    for (final arg in [c.invocation.positionalArguments])
      if (arg.whereType<Paint>().any(
        (p) => p.color.toARGB32() == color.toARGB32(),
      ))
        if (arg.first case final Path path)
          path.getBounds()
        else if (arg case [final Offset a, final Offset b, ...])
          Rect.fromPoints(a, b),
];
