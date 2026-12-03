import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';

import 'surface.dart';

/// What the box paints in its last layout, every layer and the caret, as
/// a recording canvas sees it.
List<RecordedInvocation> recordPaint(WidgetTester t) {
  final canvas = TestRecordingCanvas();
  codeBox(t).debugPaintAll(canvas);
  return canvas.invocations;
}

/// The paint an invocation draws with, if it takes one.
Paint? paintOf(RecordedInvocation call) {
  for (final arg in call.invocation.positionalArguments) {
    if (arg is Paint) return arg;
  }
  return null;
}

/// The rects drawn (or rounded rects' outer rects) in [color].
List<Rect> rectsIn(List<RecordedInvocation> calls, Color color) => [
  for (final c in calls)
    if (paintOf(c)?.color == color)
      if (c.invocation.positionalArguments.first case final Rect r)
        r
      else if (c.invocation.positionalArguments.first case final RRect r)
        r.outerRect,
];
