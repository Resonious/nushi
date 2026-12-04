import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nushi/daemon.dart';
import 'package:nushi/flutter_ui.dart';
import 'package:nushi/gen/nushi/v1/nushi.pb.dart';
import 'package:nushi/main.dart' show NushiApp;
import 'package:nushi/theme/theme.dart';
import 'package:nushi/transcript_vim.dart';
import 'package:nushi/transcript_vim_view.dart';

import 'fake_daemon.dart';
import 'harness.dart';
import 'transcript_vim_app.dart';

// What the transcript's Vim keys show: the cursor's painted box.

/// An answer with a blank code line, a file's name and a code line
/// wider than the view.
final List<Item> _items = [
  userSays('u', 'Where is the setting?'),
  agentSays(
    'a',
    'It is in `tool.toml` now.\n\n'
        '```\n'
        'first = 1\n'
        '\n'
        'wide = "${List.filled(40, 'abcdefgh').join(' ')}"\n'
        '```',
  ),
];

/// The app on [items] (the cache answer by default) with the mode
/// entered: a click in the transcript, then Esc.
Future<(Daemon, TranscriptVim)> _normal(
  WidgetTester tester, {
  List<Item>? items,
  Size size = const Size(1400, 900),
  bool fork = false,
}) async {
  final (d, _) = await vimApp(
    tester,
    items: items,
    size: size,
    fork: fork,
    files: ['tool.toml'],
  );
  final at = items == null ? 'A second paragraph' : 'Where is the';
  await tester.tap(find.textContaining(at), kind: PointerDeviceKind.mouse);
  await tester.pump();
  await vimEsc(tester);
  expect(vimOf(d).mode, VimMode.normal);
  return (d, vimOf(d));
}

/// The cursor's painter's [CustomPaint].
final Finder _painted = find.byWidgetPredicate(
  (w) => w is CustomPaint && w.foregroundPainter is VimCursorPainter,
);

/// The transcript's column, which the cursor is painted over.
RenderBox _column(WidgetTester tester) =>
    tester.renderObject<RenderCustomPaint>(_painted).child!;

/// The cursor's painter drawing, for the `paints` matcher.
void Function(Canvas) _drawn(WidgetTester tester) {
  final paint = tester.widget<CustomPaint>(_painted);
  return (canvas) => paint.foregroundPainter!.paint(canvas, Size.zero);
}

/// [r], in the column's coordinates, made global.
Rect _global(WidgetTester tester, Rect r) =>
    MatrixUtils.transformRect(_column(tester).getTransformTo(null), r);

/// The global box of [text]'s [i]th character in the paragraph showing
/// it, as Flutter lays it out.
Rect _char(WidgetTester tester, String text, {int i = 0}) {
  final p = tester.renderObject<RenderParagraph>(
    find.textContaining(text, findRichText: true).last,
  );
  final at = p.text.toPlainText().indexOf(text) + i;
  final box = p
      .getBoxesForSelection(TextSelection(baseOffset: at, extentOffset: at + 1))
      .first
      .toRect();
  return MatrixUtils.transformRect(p.getTransformTo(null), box);
}

void main() {
  setUpAll(loadFonts);

  testWidgets("the cursor's block sits on a character's box, the line's "
      'full height, cut off by the transcript', (tester) async {
    final (d, vim) = await _normal(tester);
    final at = vim.cursorAt()!;
    expect(at.chip, isFalse);
    final block = _global(tester, at.rect);
    final t = _char(tester, 'The cache');
    expect((block.left, block.right), (t.left, t.right));
    expect(block.top, lessThanOrEqualTo(t.top));
    expect(block.bottom, greaterThanOrEqualTo(t.bottom));
    expect(at.clip!.contains(at.rect.center), isTrue);
    final tokens = NushiTheme.of(tester.element(_painted)).t;
    expect(
      _drawn(tester),
      paints
        ..clipRect(rect: at.clip)
        ..rect(rect: at.rect, color: tokens.text.withValues(alpha: .4)),
    );

    // A character on: the block moves with it.
    await vimType(tester, 'l');
    final h = _char(tester, 'The cache', i: 1);
    expect(_global(tester, vim.cursorAt()!.rect).left, h.left);

    // Off, nothing is drawn.
    await vimType(tester, 'i');
    expect(vim.cursorAt(), isNull);
    expect(_drawn(tester), paintsNothing);
    await closeView(tester, d);
  }, variant: onMac);

  testWidgets('on a blank line, where a caret has no width, the block is '
      "half as wide as the line is high; on a file's chip it's a ring", (
    tester,
  ) async {
    final (d, vim) = await _normal(tester, items: _items);
    // From the answer's first character: It, is, in, the chip.
    expect(vim.cursor!.entry, 'a');
    await vimType(tester, 'www');
    expect(vimFrom(tester, vim.cursor!), startsWith('\u{FFFC} now'));
    final chip = vim.cursorAt()!;
    expect(chip.chip, isTrue);
    final name = tester.getRect(find.text('tool.toml'));
    expect(_global(tester, chip.rect).contains(name.center), isTrue);
    expect(chip.rect.width, greaterThanOrEqualTo(name.width));
    final tokens = NushiTheme.of(tester.element(_painted)).t;
    expect(
      _drawn(tester),
      paints..rrect(
        rrect: RRect.fromRectAndRadius(
          chip.rect.inflate(1),
          const Radius.circular(NushiTheme.control),
        ),
        color: tokens.focus,
        strokeWidth: 2,
        style: PaintingStyle.stroke,
      ),
    );

    // Down into the code block, to its blank line.
    await vimType(tester, 'jj');
    expect(vimFrom(tester, vim.cursor!), startsWith('\nwide'));
    final blank = vim.cursorAt()!;
    expect(blank.chip, isFalse);
    expect(blank.rect.width, blank.rect.height / 2);
    final first = _char(tester, 'first = 1');
    final wide = _char(tester, 'wide = ');
    final box = _global(tester, blank.rect);
    expect(box.left, first.left);
    expect(box.top, greaterThanOrEqualTo(first.bottom - 1));
    expect(box.bottom, lessThanOrEqualTo(wide.top + 1));
    await closeView(tester, d);
  }, variant: onMac);

  testWidgets('in a code block scrolled sideways the block is cut off by '
      "the block's own view, and draws again as it scrolls", (tester) async {
    final (d, vim) = await _normal(tester, items: _items);
    await vimType(tester, r'jjj$');
    expect(vimFrom(tester, vim.cursor!), '"');
    final end = vim.cursorAt()!;
    final view = end.clip!;
    expect(view.contains(end.rect.center), isTrue);
    // The code block's own view, narrower than the transcript's.
    final column = _column(tester);
    expect(view.width, lessThan(column.size.width));

    var paints = 0;
    vim.paints.addListener(() => paints++);
    final code = tester
        .stateList<ScrollableState>(find.byType(Scrollable))
        .firstWhere((s) => s.position.axis == Axis.horizontal)
        .position;
    expect(code.pixels, greaterThan(0));
    code.jumpTo(0);
    await tester.pump();
    expect(paints, greaterThan(0));
    final back = vim.cursorAt()!;
    expect(back.clip, view);
    expect(back.rect.left, greaterThan(view.right)); // cut off, not drawn
    await closeView(tester, d);
  }, variant: onMac);

  for (final size in const [Size(1700, 1000), Size(720, 900)]) {
    renderTest('render: Normal, Visual and a chip in the transcript at '
        '${size.width.round()}', (tester) async {
      for (final brightness in renderThemes) {
        final (d, _) = await vimApp(
          tester,
          items: _items,
          size: size,
          brightness: brightness,
          files: ['tool.toml'],
        );
        await tester.tap(
          find.textContaining('Where is the'),
          kind: PointerDeviceKind.mouse,
        );
        await tester.pump();
        await vimEsc(tester);
        final theme = brightness.name;
        final at = size.width.round();
        await render(tester, find.byType(NushiApp), 'vim_normal_${at}_$theme');
        await vimType(tester, 'www');
        await render(tester, find.byType(NushiApp), 'vim_chip_${at}_$theme');
        await vimType(tester, 'jjjv0');
        await render(tester, find.byType(NushiApp), 'vim_visual_${at}_$theme');
        await closeView(tester, d);
      }
    }, variant: onMac);
  }
}
