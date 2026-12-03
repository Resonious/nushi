import 'package:flutter_test/flutter_test.dart';
import 'package:sumi/src/render/frame.dart';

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
