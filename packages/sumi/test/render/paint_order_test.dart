import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sumi/sumi.dart';

import '../support/widget/fakes.dart';
import '../support/widget/paint.dart';
import '../support/widget/surface.dart';

/// The index of the first call [where] holds, or -1.
int _first(
  List<RecordedInvocation> calls,
  bool Function(RecordedInvocation) where,
) => calls.indexWhere(where);

bool Function(RecordedInvocation) _in(Color color) =>
    (c) => paintOf(c)?.color == color;

bool _paragraph(RecordedInvocation c) =>
    c.invocation.memberName == #drawParagraph;

void main() {
  group('B-PAINT', () {
    // B-PAINT-4: background, fills, selection, guides, text, ink, marks,
    // (composing and chips arrive at S3 and S4), gutter, caret.
    testWidgets('order', (t) async {
      // Code that does not read on the hit fill, so the hit draws an ink
      // paragraph (B.3.3).
      final base = testTheme();
      final theme = testTheme(
        currentLine: const Color(0xFFF6F8FA),
        inkOnFill: ContrastInk({base.hit}),
      );
      final c = testController(
        'func run() {\n\tvalue := 1\u202E\n\treturn value\n}\n',
        language: 'go',
      );
      final marks = FakeMarks({
        1: [(1, 6)],
      });
      final focus = FocusNode();
      addTearDown(focus.dispose);
      await pumpOnSurface(
        t,
        CodeText(
          controller: c,
          theme: theme,
          focusNode: focus,
          marks: [marks],
          whitespace: true,
          indentGuides: true,
        ),
      );
      focus.requestFocus();
      await settleWork(t);
      c.selection = CodeSelection.single(
        SelectionRange(c.document.lineStart(2), c.document.lineStart(2) + 4),
      );
      await t.pump();
      final calls = recordPaint(t);
      expect(CodeTextStats.inkParagraphsBuilt, greaterThan(0));
      // The hit's ink paragraph, as the cache holds it for line 1.
      final cache = codeBox(t).debugMeasurer!.debugCache!;
      final ink = cache.debugEntries
          .firstWhere((e) => identical(e.key.text, c.document.lineText(1)))
          .ink[theme.hit.toARGB32()];
      expect(ink, isNotNull);
      // The gutter's background: the last fill in the background colour.
      final gutter = calls.lastIndexWhere(_in(theme.background));
      final order = [
        _first(calls, _in(theme.background)),
        _first(calls, _in(theme.currentLine!)),
        _first(calls, _in(theme.hit)),
        _first(calls, _in(theme.selection)),
        _first(calls, _in(theme.indentGuide)),
        _first(calls, _paragraph),
        // The ink paragraph of the hit, found by its identity.
        calls.indexWhere(
          (c) =>
              _paragraph(c) &&
              identical(c.invocation.positionalArguments.first, ink),
        ),
        _first(calls, _in(theme.special)),
        gutter,
        _first(calls, _in(theme.caret)),
      ];
      expect(order.contains(-1), isFalse, reason: '$order');
      expect(order, [...order]..sort());
    });
  });

  group('B-PAINT', () {
    // B-PAINT-9: a MarkSource notification records the content once and
    // builds no paragraph and no layout.
    testWidgets('mark notify records once', (t) async {
      final c = testController('alpha beta\ngamma delta\n');
      final marks = FakeMarks({
        0: [(0, 5)],
      });
      await pumpCode(t, c, marks: [marks]);
      final records = CodeTextStats.contentRecords;
      final built = CodeTextStats.paragraphsBuilt;
      final cycles = CodeTextStats.layoutCycles;
      marks
        ..hits = {
          1: [(0, 5)],
        }
        ..changed();
      await t.pump();
      expect(CodeTextStats.contentRecords, records + 1);
      expect(CodeTextStats.paragraphsBuilt, built);
      expect(CodeTextStats.layoutCycles, cycles);
    });
  });
}
