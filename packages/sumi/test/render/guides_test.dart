import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:sumi/sumi.dart';

import '../support/widget/paint.dart';
import '../support/widget/surface.dart';

/// The guides drawn on [line]'s first row, as their x.
List<double> _guides(WidgetTester t, List<RecordedInvocation> calls, int line) {
  final box = codeBox(t);
  final p = box.rowsInView.pieces.firstWhere((p) => p.line == line);
  final xs = <double>[];
  for (final c in calls) {
    if (paintOf(c)?.color != testTheme().indentGuide) continue;
    final args = c.invocation.positionalArguments;
    final (x, top) = switch (args.first) {
      final Offset o => (o.dx, o.dy),
      final Rect r => (r.left, r.top),
      _ => (double.nan, double.nan),
    };
    if (top >= p.top && top < p.top + 17) xs.add(x);
  }
  return xs..sort();
}

/// The guide x of indent cell [cells]: `ceil(x) + 0.5`.
double _at(WidgetTester t, int cells) {
  final box = codeBox(t);
  return (box.geometry!.textLeft + cells * box.metrics!.narrowAdvance)
          .ceilToDouble() +
      0.5;
}

void main() {
  group('B-PAINT-8', () {
    // Guides follow the model's indent columns, the blank-line rule of
    // indents() included, on a line's first row only.
    testWidgets('the indents() vectors', (t) async {
      final c = testController(
        'func a() {\n\tif x {\n\t\ty()\n\n\t\tz()\n\t}\n}\n',
        language: 'go',
      );
      await pumpCode(t, c, indentGuides: true);
      await settleWork(t);
      final calls = recordPaint(t);
      expect(_guides(t, calls, 0), isEmpty);
      expect(_guides(t, calls, 1), [_at(t, 0)]);
      expect(_guides(t, calls, 2), [_at(t, 0), _at(t, 4)]);
      // The blank line takes the guides of the block around it.
      expect(_guides(t, calls, 3), [_at(t, 0), _at(t, 4)]);
      expect(_guides(t, calls, 5), [_at(t, 0)]);
      expect(_guides(t, calls, 6), isEmpty);
    });

    // A continuation line draws the guides of its own leading whitespace,
    // capped at the level of the line that opened the construct.
    testWidgets('continuation lines', (t) async {
      final go = testController(
        'func a() {\n\t/*\n\t\t\t\tdeep comment\n\t*/\n}\n',
        language: 'go',
      );
      await pumpCode(t, go, indentGuides: true);
      await settleWork(t);
      var calls = recordPaint(t);
      expect(_guides(t, calls, 2), [_at(t, 0)]);

      final py = testController(
        'def f():\n    """\n            text\n    """\n    d = {\n'
        '            "k": 1,\n    }\n',
        language: 'python',
      );
      await pumpCode(t, py, indentGuides: true);
      await settleWork(t);
      calls = recordPaint(t);
      expect(_guides(t, calls, 2), [_at(t, 0)]);
      expect(_guides(t, calls, 5), [_at(t, 0)]);
    });

    // The scan's indent columns notify no listener: the view records its
    // content again when they land, so the guides show with nothing else
    // changing.
    testWidgets('drawn once the scan lands', (t) async {
      final c = testController('def brew(tea):\n    if tea:\n        pour()\n');
      await pumpCode(t, c, indentGuides: true);
      await t.pump();
      final records = CodeTextStats.contentRecords;
      await settleWork(t);
      expect(CodeTextStats.contentRecords, greaterThan(records));
      expect(_guides(t, recordPaint(t), 2), [_at(t, 0), _at(t, 4)]);
    });
  });
}
