import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sumi/src/render/frame.dart';
import 'package:sumi/sumi.dart';

import 'surface.dart';

/// The first piece of [line] laid out, or null when it is not in view.
RowInView? pieceOf(WidgetTester t, int line) {
  for (final p in codeBox(t).rowsInView.pieces) {
    if (p.line == line) return p;
  }
  return null;
}

/// The box y of [line]'s first row; fails when it is not laid out.
double rowY(WidgetTester t, int line) {
  final p = pieceOf(t, line);
  if (p == null) fail('line $line is not laid out');
  return p.top;
}

/// The global point at [column] of [line] (the caret's x, the row's
/// middle), moved [dx] right.
Offset globalAt(WidgetTester t, int line, int column, {double dx = 0}) {
  final box = codeBox(t);
  final p = pieceOf(t, line);
  if (p == null) fail('line $line is not laid out');
  final caret = p.layout.caretRect(column, CaretBias.downstream);
  return box.localToGlobal(
    Offset(
      box.geometry!.textLeft + p.left + caret.left + dx,
      p.top + caret.center.dy,
    ),
  );
}

/// A mouse click at [at]; [count] clicks in a row.
Future<void> click(
  WidgetTester t,
  Offset at, {
  int count = 1,
  int buttons = kPrimaryMouseButton,
}) async {
  for (var i = 0; i < count; i++) {
    final g = await t.startGesture(
      at,
      kind: PointerDeviceKind.mouse,
      buttons: buttons,
    );
    await g.up();
    await t.pump(const Duration(milliseconds: 50));
  }
  await t.pump(const Duration(milliseconds: 500));
}
