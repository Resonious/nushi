import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sumi/sumi.dart';

import '../support/widget/fakes.dart';
import '../support/widget/surface.dart';

/// Darkens every ink on the hit fill; reads on every other fill.
@immutable
final class _OnHit implements InkOnFill {
  const new(this.hit);

  final Color hit;

  @override
  Color inkOn(Color ink, Color fill) =>
      fill == hit ? const Color(0xFF000000) : ink;

  @override
  bool operator ==(Object other) => other is _OnHit && other.hit == hit;

  @override
  int get hashCode => hit.hashCode;
}

/// The opaque colours [paragraph] draws, as ARGB values.
Future<Set<int>> _colours(ui.Paragraph paragraph) async {
  final w = paragraph.maxIntrinsicWidth.ceil() + 1;
  final h = paragraph.height.ceil() + 1;
  final recorder = ui.PictureRecorder();
  ui.Canvas(recorder).drawParagraph(paragraph, ui.Offset.zero);
  final image = await recorder.endRecording().toImage(w, h);
  final bytes = await image.toByteData();
  image.dispose();
  final out = <int>{};
  for (var i = 0; i + 3 < bytes!.lengthInBytes; i += 4) {
    if (bytes.getUint8(i + 3) != 255) continue;
    out.add(
      0xFF000000 |
          bytes.getUint8(i) << 16 |
          bytes.getUint8(i + 1) << 8 |
          bytes.getUint8(i + 2),
    );
  }
  return out;
}

void main() {
  group('B-PAINT-7', () {
    // An ink paragraph keeps the plain one's runs with colours from
    // inkOn; a fill on which no run's ink changes builds nothing.
    testWidgets('runs kept, colours replaced', (t) async {
      final base = testTheme();
      final theme = CodeTextTheme(
        text: base.text,
        background: base.background,
        spanStyles: base.spanStyles,
        lineNumber: base.lineNumber,
        caretLineNumber: base.caretLineNumber,
        caret: base.caret,
        selection: base.selection,
        hit: base.hit,
        current: base.current,
        currentEdge: base.currentEdge,
        whitespace: base.whitespace,
        special: base.special,
        specialFill: base.specialFill,
        indentGuide: base.indentGuide,
        foldChevron: base.foldChevron,
        foldChevronFolded: base.foldChevronFolded,
        foldChip: base.foldChip,
        foldChipText: base.foldChipText,
        foldHover: base.foldHover,
        inkOnFill: _OnHit(base.hit),
      );
      final c = testController(
        'let value = compute(1);\nlet other = 2;\n',
        language: 'go',
        syntax: oneSpan,
      );
      final marks = FakeMarks({
        0: [(4, 9)],
      });
      await pumpCode(t, c, theme: theme, marks: [marks]);
      await settleWork(t);
      final cache = codeBox(t).debugMeasurer!.debugCache!;
      final entry = cache.debugEntries.firstWhere(
        (e) => identical(e.key.text, c.document.lineText(0)),
      );
      final ink = entry.ink[base.hit.toARGB32()]!;
      for (var i = 0; i < entry.display.text.length; i++) {
        expect(
          ink.getBoxesForRange(i, i + 1),
          entry.plain.getBoxesForRange(i, i + 1),
          reason: 'glyph $i',
        );
      }
      expect(
        ink.getLineMetricsAt(0)?.width,
        entry.plain.getLineMetricsAt(0)?.width,
      );
      // The colours are inkOn's: the ink paragraph draws _OnHit's black,
      // which no plain run has.
      final plainInk = await t.runAsync(() => _colours(entry.plain));
      final hitInk = await t.runAsync(() => _colours(ink));
      expect(plainInk, isNot(contains(0xFF000000)));
      expect(hitInk, contains(0xFF000000));

      // The selection fill reads for every run: its slot is null and
      // nothing is built.
      final built = CodeTextStats.inkParagraphsBuilt;
      c.selection = const CodeSelection.single(SelectionRange(0, 8));
      await t.pump();
      expect(entry.ink[base.selection.toARGB32()], isNull);
      expect(CodeTextStats.inkParagraphsBuilt, built);
    });
  });
}
