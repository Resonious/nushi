import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nushi/flutter_ui.dart';
import 'package:nushi/markdown/markdown_outline.dart';
import 'package:nushi/settings/settings.dart';
import 'package:nushi/transcript/copy_selection.dart';
import 'package:nushi/transcript/copy_selection_area.dart';

import 'fake_daemon.dart' show loadFonts;
import 'harness.dart';
import 'pull_fixture.dart';
import 'pull_overview_fixture.dart';

// The views that show Markdown outside a chat copy a selection as the
// transcript does (CopySelectionArea): a `.md` preview and a pull
// request's description here; a GitHub issue, a pull request's comments
// and a Jira issue use the same area.

/// [text] in a `.md` preview's view, alone in the window.
Future<void> _preview(WidgetTester tester, String text) async {
  viewport(tester, const Size(1000, 700));
  await tester.pumpWidget(
    themed(
      OutlinedMarkdown(
        text,
        images: (_, _) => const SizedBox.shrink(),
        padding: const EdgeInsets.all(24),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

/// Where [word] starts and ends in the paragraph that has it.
(Offset, Offset) _ends(WidgetTester tester, String word) {
  final text = tester.renderObject<RenderParagraph>(
    find.textContaining(word, findRichText: true).last,
  );
  final i = text.text.toPlainText().indexOf(word);
  final boxes = text.getBoxesForSelection(
    TextSelection(baseOffset: i, extentOffset: i + word.length),
  );
  return (
    text.localToGlobal(boxes.first.toRect().centerLeft + const Offset(1, 0)),
    text.localToGlobal(boxes.last.toRect().centerRight - const Offset(1, 0)),
  );
}

/// A mouse's drag from [from]'s start to [to]'s end.
Future<void> _select(WidgetTester tester, String from, String to) async {
  final start = _ends(tester, from).$1;
  final end = _ends(tester, to).$2;
  final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
  await mouse.addPointer(location: start);
  await mouse.down(start);
  await tester.pump();
  await mouse.moveTo(Offset.lerp(start, end, .5)!);
  await tester.pump();
  await mouse.moveTo(end);
  await tester.pump();
  await mouse.up();
  await tester.pump();
  await mouse.removePointer();
  await tester.pump();
}

/// ⌘C, with Shift when [shift].
Future<void> _copy(WidgetTester tester, {bool shift = false}) => press(
  tester,
  LogicalKeyboardKey.keyC,
  cmd: true,
  shift: shift,
  settle: false,
);

void main() {
  setUpAll(loadFonts);

  testWidgets('a .md preview: ⌘C as Markdown, its heading and list kept; '
      '⇧⌘C as shown; the menu has both', (tester) async {
    final copied = clipboardCopies(tester);
    await _preview(
      tester,
      '# Notes\n\n'
      '- Run **the linter** with `FAST=1` set.\n'
      '- Then `make test`.\n',
    );
    expect(find.byType(CopySelectionArea), findsOne);
    await _select(tester, 'Notes', 'test');
    await _copy(tester);
    expect(
      copied.last,
      '# Notes\n\n- Run **the linter** with `FAST=1` set.\n- Then `make test`',
    );
    await _copy(tester, shift: true);
    expect(
      copied.last,
      allOf(startsWith('Notes'), contains('• Then make test')),
    );

    // Wholly inside one code span: the bare code.
    await _select(tester, 'FAST', '=1');
    await _copy(tester);
    expect(copied.last, 'FAST=1');

    copySelectionAs.value = CopyForm.shown;
    await _select(tester, 'Run', 'set.');
    await tester.tapAt(
      _ends(tester, 'linter').$1,
      buttons: kSecondaryMouseButton,
      kind: PointerDeviceKind.mouse,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Copy as Markdown'));
    await tester.pumpAndSettle();
    expect(copied.last, 'Run **the linter** with `FAST=1` set.');
  }, variant: onMac);

  testWidgets("a pull request's description copies its code spans", (
    tester,
  ) async {
    final copied = clipboardCopies(tester);
    final (d, _) = await openPullTab(
      tester,
      overviewPull()
        ..body = 'When a session expires, `RequireSession` loops.'
        ..bodySource = 'When a session expires, `RequireSession` loops.',
      size: const Size(1700, 1000),
    );
    await _select(tester, 'When', 'loops.');
    await _copy(tester);
    expect(copied.last, 'When a session expires, `RequireSession` loops.');
    await _copy(tester, shift: true);
    expect(copied.last, 'When a session expires, RequireSession loops.');
    d.dispose();
  }, variant: onMac);
}
