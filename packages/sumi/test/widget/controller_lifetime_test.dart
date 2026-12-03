import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sumi/sumi.dart';
import 'package:sumi/testing.dart';

import '../support/widget/fakes.dart';
import '../support/widget/rows.dart';
import '../support/widget/surface.dart';

void main() {
  group('B-API', () {
    // B-API-1: a controller outlives its widget.
    testWidgets('detach and attach', (t) async {
      final c = CodeTextController(
        codeLines(2000),
        // Editable off the web; the web is read-only (decision 4).
        readOnly: kIsWeb,
        language: 'go',
        syntax: oneSpan,
      );
      await pumpCode(t, c);
      await settleWork(t);
      c
        ..selection = const CodeSelection.single(SelectionRange(10, 20))
        ..goTo(900);
      await t.pump();
      // Spans for the lines now in view (the web colours windows only).
      await settleWork(t);
      // History that is not empty (off the web, where edits exist) and a
      // fold.
      if (!kIsWeb) {
        modelOf(c).run((s) => insertText(s, '// note\n'));
        await t.pump();
        expect(c.canUndo, isTrue);
      }
      modelOf(c).scanFolds();
      await settleWork(t);
      expect(c.foldRanges.length, greaterThan(0));
      expect(c.fold(c.foldRanges[0].header), isTrue);
      c.selection = const CodeSelection.single(SelectionRange(10, 20));
      await t.pump();
      final place = c.place;
      final text = c.document;
      final selection = c.selection;
      final ranges = c.foldRanges;
      final folds = c.folds;

      await t.pumpWidget(const SizedBox());
      expect(c.document, same(text));
      expect(c.canUndo, !kIsWeb);
      expect(c.place, place, reason: 'the last known place');
      expect(c.globalRectOfLines(0, 10), isNull);
      // While detached a reveal is recorded and answered shown.
      final target = c.document.lineStart(1500);
      expect(c.reveal(CodeRange(target, target + 3)), Revealed.shown);

      await pumpCode(t, c);
      expect(pieceOf(t, 1500), isNotNull, reason: 'the reveal landed');
      expect(c.document, same(text));
      expect(c.selection, selection);
      expect(c.foldRanges, same(ranges));
      expect(c.folds, same(folds));
      expect(c.canUndo, !kIsWeb);
      expect(
        highlightsOf(c).spansAt(900, 0),
        isNotNull,
        reason: 'spans kept, none asked for again',
      );

      // A second CodeText on the same controller asserts.
      await pumpOnSurface(
        t,
        Column(
          children: [
            Expanded(
              child: CodeText(controller: c, theme: testTheme()),
            ),
            Expanded(
              child: CodeText(controller: c, theme: testTheme()),
            ),
          ],
        ),
      );
      expect(t.takeException(), isAssertionError);

      await t.pumpWidget(const SizedBox());
      c.dispose();
      expect(c.dispose, returnsNormally);
    });
  });
}
