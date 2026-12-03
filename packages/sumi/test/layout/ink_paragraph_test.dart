import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sumi/src/highlight/span_lookup.dart';
import 'package:sumi/src/layout/code_metrics.dart';
import 'package:sumi/src/layout/line_layout.dart';
import 'package:sumi/sumi.dart';

import '../support/widget/surface.dart';

/// Line 0's first three units in span style 0; no other spans.
final class _Spans implements SpanLookup {
  @override
  LineSpans? spansAt(int line, int chunk) =>
      line == 0 ? Uint32List.fromList([0, 3, 0]) : null;

  @override
  int spanVersion(int line) => 0;
}

/// Turns every ink black on [darkens], recording the fills it is asked
/// about.
final class _Ink implements InkOnFill {
  new(this.darkens);

  final Color darkens;
  final List<Color> asked = [];

  @override
  Color inkOn(Color ink, Color fill) {
    asked.add(fill);
    return fill == darkens ? const Color(0xFF000000) : ink;
  }
}

CodeTextTheme _theme(InkOnFill ink) {
  final t = testTheme();
  return CodeTextTheme(
    text: t.text,
    background: t.background,
    spanStyles: t.spanStyles,
    lineNumber: t.lineNumber,
    caretLineNumber: t.caretLineNumber,
    caret: t.caret,
    selection: t.selection,
    hit: t.hit,
    current: t.current,
    currentEdge: t.currentEdge,
    whitespace: t.whitespace,
    special: t.special,
    specialFill: t.specialFill,
    indentGuide: t.indentGuide,
    foldChevron: t.foldChevron,
    foldChevronFolded: t.foldChevronFolded,
    foldChip: t.foldChip,
    foldChipText: t.foldChipText,
    foldHover: t.foldHover,
    inkOnFill: ink,
  );
}

void main() {
  // B.3.3: an ink paragraph is built once per fill a line meets, and none
  // when no run's ink changes on that fill.
  testWidgets('ink is built once per fill', (t) async {
    final model = CodeModel('let value = 1;\nplain line\n');
    addTearDown(model.dispose);
    final ink = _Ink(const Color(0xFFFFE58F));
    final theme = _theme(ink);
    final layout = LineLayout(model, _Spans())
      ..configure(
        theme: theme,
        metrics: CodeMetrics.measure(theme, TextScaler.noScaling),
        tabSize: 4,
      );
    addTearDown(layout.dispose);
    final canvas = Canvas(ui.PictureRecorder());
    final line = layout.layout(0);
    final cache = layout.debugCache!;

    line
      ..paintInk(canvas, Offset.zero, const Color(0xFFFFE58F))
      ..paintInk(canvas, Offset.zero, const Color(0xFFFFE58F));
    expect(CodeTextStats.inkParagraphsBuilt, 1);
    expect(cache.paragraphs, 2);

    // The selection fill changes no ink: nothing built, the slot null.
    line.paintInk(canvas, Offset.zero, const Color(0xFFB6D7FF));
    expect(CodeTextStats.inkParagraphsBuilt, 1);
    final entry = cache.debugEntries.single;
    expect(entry.ink.containsKey(0xFFB6D7FF), isTrue);
    expect(entry.ink[0xFFB6D7FF], isNull);
    expect(cache.paragraphs, 2);

    // A translucent fill reads over the background.
    ink.asked.clear();
    line.paintInk(canvas, Offset.zero, const Color(0x80000000));
    expect(ink.asked, isNotEmpty);
    expect(
      ink.asked.every(
        (c) => c == Color.alphaBlend(const Color(0x80000000), theme.background),
      ),
      isTrue,
    );
  });
}
