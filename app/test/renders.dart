import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:nushi/flutter_ui.dart';

/// The folder `NUSHI_RENDERS` names, where [render] writes; null without it.
final String? rendersDir = switch (Platform.environment['NUSHI_RENDERS']) {
  final dir? when dir.isNotEmpty => dir,
  _ => null,
};

/// Whether this run writes renders (`make renders` sets NUSHI_RENDERS).
bool get rendering => rendersDir != null;

/// The themes a check runs in: dark, and light too only when [rendering].
/// A theme changes colours, not layout, so a light copy of a check proves
/// nothing the dark run didn't; only its picture differs. A test that
/// asserts a theme's colours, or compares a golden in each, loops over
/// `Brightness.values` itself.
List<Brightness> get renderThemes =>
    rendering ? Brightness.values : const [Brightness.dark];

/// Whether a test in [b] is a light copy that only a render needs: true
/// for light when not [rendering] (as [renderThemes]), for a loop that
/// also takes goldens and can't drop light as a whole.
bool lightCopy(Brightness b) => b == Brightness.light && !rendering;

/// A test that only draws pictures ([render]) and checks nothing a test
/// run without them doesn't: registered only when [rendering], so CI and
/// `make check` don't build a window for nothing, and nothing shows as
/// skipped. A check goes in an ordinary test.
void renderTest(
  String name,
  WidgetTesterCallback body, {
  TestVariant<Object?> variant = const DefaultTestVariant(),
}) {
  if (!rendering) {
    // A file of only these still runs its setUpAll (loadFonts), which
    // needs the binding a testWidgets would have made.
    TestWidgetsFlutterBinding.ensureInitialized();
    return;
  }
  testWidgets(name, body, variant: variant);
}

/// For a file of only [renderTest]s: when not [rendering], one skipped
/// test that says how to run them, so `flutter test <file>` passes rather
/// than ending in "No tests ran".
void rendersOnly() {
  if (!rendering) {
    test('renders', () {}, skip: 'only drawn: run make renders');
  }
}

/// Writes what [of] shows (the window: `find.byType(NushiApp)`) as
/// `<name>.png` to [rendersDir], to look at a view at full size; nothing
/// without it. A render is never compared or committed: only the views
/// docs/development.md's Goldens and renders lists keep a window golden.
/// It draws shadows as the app does: a test paints each as a solid block
/// (`debugDisableShadows`, which keeps goldens the same from machine to
/// machine), and a render is looked at, so the window is painted again
/// with real ones for the capture, then as it was.
Future<void> render(WidgetTester tester, Finder of, String name) async {
  final dir = rendersDir;
  if (dir == null) return;
  await withRealShadows(tester, () async {
    final capture = captureImage(of.evaluate().single);
    await tester.runAsync(() async {
      final image = await capture;
      try {
        final png = await image.toByteData(format: ui.ImageByteFormat.png);
        Directory(dir).createSync(recursive: true);
        File('$dir/$name.png').writeAsBytesSync(png!.buffer.asUint8List());
      } finally {
        image.dispose();
      }
    });
  });
}

/// Runs [body] with shadows drawn as the app draws them, then puts them
/// back as they were: for a picture that's looked at, never compared (a
/// render, the README's screenshots).
Future<void> withRealShadows(
  WidgetTester tester,
  Future<void> Function() body,
) async {
  final solid = debugDisableShadows;
  await _repaint(tester, solidShadows: false);
  try {
    await body();
  } finally {
    await _repaint(tester, solidShadows: solid);
  }
}

/// Paints everything on screen again with shadows solid or real: a shadow
/// is drawn as its box paints, and nothing else says it changed.
Future<void> _repaint(WidgetTester tester, {required bool solidShadows}) async {
  if (debugDisableShadows == solidShadows) return;
  debugDisableShadows = solidShadows;
  void again(RenderObject o) {
    o
      ..markNeedsPaint()
      ..visitChildren(again);
  }

  tester.binding.renderViews.forEach(again);
  await tester.pump();
}
