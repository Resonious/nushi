import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sumi/sumi.dart';
import 'package:sumi/testing.dart';

import '../support/widget/fakes.dart';
import '../support/widget/surface.dart';

/// The box's picture as RGBA bytes.
Future<List<int>> _pixels(WidgetTester t) async {
  final layer = codeBox(t).debugLayer! as OffsetLayer;
  final image = (await t.runAsync(
    () => layer.toImage(Offset.zero & testSurface),
  ))!;
  final bytes = (await t.runAsync(image.toByteData))!;
  image.dispose();
  return bytes.buffer.asUint8List();
}

void main() {
  // Conventions: value types compare by value. The styles are built at
  // run time, so no two are one canonical constant.
  test('span styles compare by value', () {
    final ink = int.parse('FF112233', radix: 16);
    SpanStyle fresh({bool italic = false}) =>
        SpanStyle(Color(ink), italic: italic);
    final a = fresh(italic: true);
    final b = fresh(italic: true);
    expect(identical(a, b), isFalse);
    expect(a, b);
    expect(a.hashCode, b.hashCode);
    expect(a, isNot(fresh()));
    expect(testTheme(), testTheme());
    expect(testTheme().hashCode, testTheme().hashCode);
    expect(testTheme(), isNot(testTheme(currentLine: const Color(0x10000000))));
  });

  // B-THEME-4.
  test('size and height required', () {
    CodeTextTheme without(TextStyle text) => CodeTextTheme(
      text: text,
      background: const Color(0xFFFFFFFF),
      spanStyles: const [],
      lineNumber: const TextStyle(),
      caretLineNumber: const Color(0xFF000000),
      caret: const Color(0xFF000000),
      selection: const Color(0xFF000000),
      hit: const Color(0xFF000000),
      current: const Color(0xFF000000),
      currentEdge: const Color(0xFF000000),
      whitespace: const Color(0xFF000000),
      special: const Color(0xFF000000),
      specialFill: const Color(0xFF000000),
      indentGuide: const Color(0xFF000000),
      foldChevron: const Color(0xFF000000),
      foldChevronFolded: const Color(0xFF000000),
      foldChip: const Color(0xFF000000),
      foldChipText: const Color(0xFF000000),
      foldHover: const Color(0xFF000000),
    );
    expect(() => without(const TextStyle(height: 1.4)), throwsAssertionError);
    expect(() => without(const TextStyle(fontSize: 12)), throwsAssertionError);
    expect(without(testText).selectionUnfocused, const Color(0xFF000000));
  });

  group('B-THEME', () {
    // B-THEME-1: a theme rebuilt from equal values keeps every cache.
    testWidgets('equal keeps caches', (t) async {
      final c = testController(codeLines(500), language: 'go', syntax: oneSpan);
      await pumpCode(t, c);
      await settleWork(t);
      final built = CodeTextStats.paragraphsBuilt;
      await pumpCode(t, c, theme: testTheme());
      expect(CodeTextStats.paragraphsBuilt, built);
      expect(CodeTextStats.inkParagraphsBuilt, 0);
    });

    // B-THEME-2: a colour change re-lays out the rows in view only.
    testWidgets('change costs a screen', (t) async {
      final c = testController(codeLines(300000));
      await pumpCode(t, c);
      CodeTextStats.linesShaped = 0;
      await pumpCode(
        t,
        c,
        theme: testTheme(background: const Color(0xFF202020)),
      );
      expect(CodeTextStats.linesShaped, greaterThan(0));
      expect(CodeTextStats.linesShaped, lessThanOrEqualTo(surfaceBudget));
    });

    // B-THEME-3: a style id past spanStyles draws plain.
    testWidgets('unknown id', (t) async {
      final plain = testController('let unknown = 1;\nsecond line\n');
      await pumpCode(t, plain);
      final expected = await _pixels(t);
      final odd = testController(
        'let unknown = 1;\nsecond line\n',
        language: 'go',
        syntax: unknownStyle,
      );
      await pumpCode(t, odd);
      await settleWork(t);
      expect(await _pixels(t), expected);
    });
  });
}
