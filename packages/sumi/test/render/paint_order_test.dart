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

bool _clipPath(RecordedInvocation c) => c.invocation.memberName == #clipPath;

void main() {
  group('B-PAINT', () {
    // B-PAINT-4: background, fills, selection, guides, text, ink, marks,
    // (composing and chips arrive at S3 and S4), gutter, caret.
    testWidgets('order', (t) async {
      final theme = testTheme(currentLine: const Color(0xFFF6F8FA));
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
      // The gutter's background: the last fill in the background colour.
      final gutter = calls.lastIndexWhere(_in(theme.background));
      final clip = calls.indexWhere(_clipPath);
      final order = [
        _first(calls, _in(theme.background)),
        _first(calls, _in(theme.currentLine!)),
        _first(calls, _in(theme.hit)),
        _first(calls, _in(theme.selection)),
        _first(calls, _in(theme.indentGuide)),
        _first(calls, _paragraph),
        // The ink paragraph of the hit: drawn under a clip to its fill.
        if (clip < 0) -1 else calls.indexWhere(_paragraph, clip + 1),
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
