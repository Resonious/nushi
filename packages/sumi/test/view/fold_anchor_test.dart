import 'package:flutter_test/flutter_test.dart';
import 'package:sumi/sumi.dart';

import '../support/widget/folds.dart';
import '../support/widget/keys.dart';
import '../support/widget/rows.dart';
import '../support/widget/surface.dart';

/// 200 invented Go functions of four lines each: function `i` heads line
/// `4i`, its range `4i → 4i + 2` hides its two body lines.
final String _funcs = [
  for (var i = 0; i < 200; i++) ...[
    'func step$i() int {',
    '\tvalue := $i',
    '\treturn value',
    '}',
  ],
].join('\n');

/// A view of [_funcs] with its ranges, scrolled so line [top] is the top
/// row.
Future<CodeTextController> _scrolledTo(
  WidgetTester t,
  int top, {
  bool focused = false,
}) async {
  final c = testController(_funcs, language: 'go');
  if (focused) {
    await pumpFocused(t, c);
  } else {
    await pumpCode(t, c);
  }
  await settleWork(t);
  expect(c.foldRanges.startingAt(4)?.lastHidden, 6);
  verticalOf(t).jumpTo(top * 17.0);
  await t.pump();
  expect(topLine(t), top);
  return c;
}

void main() {
  // B.5.1 with folds (B.8.3, B.8.4): a fold that opens or closes above,
  // at or below the viewport leaves the row the view holds where it was.
  group('fold anchors', () {
    testWidgets('a fold above the viewport moves nothing in view', (t) async {
      final c = await _scrolledTo(t, 200);
      final y = rowY(t, 230);
      expect(c.toggleFold(4), isTrue);
      await t.pump();
      expect(rowY(t, 230), y);
      expect(topLine(t), 200);
      expect(c.toggleFold(4), isTrue);
      await t.pump();
      expect(rowY(t, 230), y);
    });

    testWidgets('a fold below the viewport moves nothing in view', (t) async {
      final c = await _scrolledTo(t, 200);
      final y = rowY(t, 230);
      expect(c.toggleFold(600), isTrue);
      await t.pump();
      expect(rowY(t, 230), y);
      expect(topLine(t), 200);
    });

    // The top row's line hidden by a fold: its header takes its y.
    testWidgets('a hidden top line gives its y to its header', (t) async {
      final c = await _scrolledTo(t, 201);
      final y = rowY(t, 201);
      expect(c.fold(200), isTrue);
      await t.pump();
      expect(rowY(t, 200), y);
      expect(rowY(t, 203), y + 17, reason: 'the closer under the header');
      expect(c.unfold(200), isTrue);
      await t.pump();
      expect(rowY(t, 200), y, reason: 'the header stays where it was');
    });

    // Focused with the caret in view, the caret's row holds.
    testWidgets('the caret row holds through a fold above', (t) async {
      final c = await _scrolledTo(t, 200, focused: true);
      caretAt(c, c.document.lineStart(232) + 1);
      await t.pump();
      final y = rowY(t, 232);
      c.fold(196);
      await t.pump();
      expect(rowY(t, 232), y);
      c.unfold(196);
      await t.pump();
      expect(rowY(t, 232), y);
    });

    // Near the end, Fold all leaves less than a screen below: the anchor
    // keeps its place through the offset's clamp, as far as the extent
    // allows.
    testWidgets('fold all near the end keeps the view on its rows', (t) async {
      final c = await _scrolledTo(t, 700);
      c.foldAll();
      await t.pump();
      final v = verticalOf(t);
      expect(v.pixels, lessThanOrEqualTo(v.maxScrollExtent));
      expect(pieceOf(t, 700), isNotNull, reason: 'its header is laid out');
      c.unfoldAll();
      await t.pump();
      expect(pieceOf(t, 700), isNotNull);
    });
  });

  // Chevrons with a fold far away keep their place: the fold column is
  // reserved whether a range is near or not (B-GUT-4).
  testWidgets('a fold keeps the chevron column in place', (t) async {
    final c = await pumpScanned(t, goFolds);
    final fold = codeBox(t).geometry!.gutter.fold;
    c.fold(2);
    await t.pump();
    expect(codeBox(t).geometry!.gutter.fold, fold);
  });
}
