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

/// A recorded paint as a test compares it: `Paint.color` hands back its
/// colour through 32-bit floats, so it never equals the `Color` a theme
/// was built with; [color] rebuilds that one from its ARGB value.
extension type const SeenPaint(Paint paint) {
  /// The colour as the theme gave it.
  Color get color => Color(paint.color.toARGB32());

  /// Fill or stroke.
  PaintingStyle get style => paint.style;
}

/// The paint an invocation draws with, if it takes one.
SeenPaint? paintOf(RecordedInvocation call) {
  for (final arg in call.invocation.positionalArguments) {
    if (arg is Paint) return SeenPaint(arg);
  }
  return null;
}

/// Whether [call] draws in [color]. A paint keeps its colour as 32-bit
/// floats, so colours compare by their 8-bit channels.
bool drawsIn(RecordedInvocation call, Color color) =>
    paintOf(call)?.color.toARGB32() == color.toARGB32();

/// The rects drawn (or rounded rects' outer rects) in [color].
List<Rect> rectsIn(List<RecordedInvocation> calls, Color color) => [
  for (final c in calls)
    if (drawsIn(c, color))
      if (c.invocation.positionalArguments.first case final Rect r)
        r
      else if (c.invocation.positionalArguments.first case final RRect r)
        r.outerRect,
];
