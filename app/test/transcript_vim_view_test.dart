import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nushi/composer/composer.dart';
import 'package:nushi/controls/controls.dart';
import 'package:nushi/daemon/daemon.dart';
import 'package:nushi/flutter_ui.dart';
import 'package:nushi/gen/nushi/v1/nushi.pb.dart';
import 'package:nushi/main.dart' show NushiApp;
import 'package:nushi/settings/settings.dart' show vimKeys;
import 'package:nushi/theme/theme.dart';
import 'package:nushi/transcript/jump_chip.dart';
import 'package:nushi/transcript/transcript_selection.dart';
import 'package:nushi/transcript/vim/transcript_vim.dart';
import 'package:nushi/transcript/vim/transcript_vim_view.dart';

import 'fake_daemon.dart';
import 'harness.dart';
import 'transcript_vim_app.dart';

// What the transcript's Vim keys show: the cursor's painted box, the
// focus ring round the pane and the pill naming the mode, with Visual's
// Reply and Side chat hints.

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

/// The pill's mode name.
String _pill(WidgetTester tester) =>
    tester.widget<NotePill>(find.byKey(const ValueKey('vim mode'))).label;

/// The pill's tone.
NoteTone _tone(WidgetTester tester) =>
    tester.widget<NotePill>(find.byKey(const ValueKey('vim mode'))).tone;

/// The words the pill shows, in order: the mode's name, then the rest.
List<String> _said(WidgetTester tester) => [
  for (final e
      in find
          .descendant(of: find.byType(VimCue), matching: find.byType(RichText))
          .evaluate())
    if ((e.widget as RichText).text.toPlainText() case final s
        when s.isNotEmpty && !_hidden(e))
      s,
];

/// Whether [e] is drawn only to take room (the pill's widest name).
bool _hidden(Element e) {
  var hidden = false;
  e.visitAncestorElements((a) {
    if (a.widget case Visibility(visible: false)) hidden = true;
    return !hidden && a.widget is! VimCue;
  });
  return hidden;
}

/// The focus ring round the transcript's pane, if shown.
Finder _ring() => find.descendant(
  of: find.byType(VimCue),
  matching: find.byWidgetPredicate(
    (w) =>
        w is DecoratedBox &&
        w.decoration is BoxDecoration &&
        (w.decoration as BoxDecoration).border != null,
  ),
);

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

  testWidgets('the pill names the mode, with Reply and Side chat beside it '
      'in Visual alone; the ring and pill come and go without moving '
      'anything against the setting off', (tester) async {
    final (d, _) = await vimApp(tester, fork: true, on: false);
    final box = find.descendant(
      of: find.byType(Composer),
      matching: find.byType(EditableText),
    );
    final text = find.textContaining('The cache', findRichText: true).last;
    final pane = find.byType(TranscriptSelection);
    Object rects() =>
        (tester.getRect(box), tester.getRect(text), tester.getRect(pane));
    final off = rects();
    vimKeys.value = true;
    await tester.pump();
    expect(rects(), off);
    expect(_ring(), findsNothing);

    await tester.tap(
      find.textContaining('A second paragraph'),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump();
    await vimEsc(tester);
    final vim = vimOf(d);
    expect(_pill(tester), 'Normal');
    expect(_ring(), findsOne);
    final ring = tester.widget<DecoratedBox>(_ring());
    final border = (ring.decoration as BoxDecoration).border! as Border;
    final t = NushiTheme.of(tester.element(_ring())).t;
    expect((border.top.color, border.top.width), (t.focus, 2));
    expect(_said(tester), ['Normal'], reason: "Vim's own keys go unsaid");
    expect(rects(), off);
    final pill = tester.getRect(find.byKey(const ValueKey('vim mode')));

    await vimType(tester, 'v');
    expect(_said(tester), ['Visual', 'r', 'Reply', 's', 'Side chat']);
    // As wide in every mode.
    expect(tester.getRect(find.byKey(const ValueKey('vim mode'))), pill);

    await vimType(tester, 'V');
    expect(_pill(tester), 'Visual line');
    expect(tester.getRect(find.byKey(const ValueKey('vim mode'))), pill);

    // A key with no meaning: the pill turns amber, without words.
    await vimType(tester, 'x');
    expect(vim.hint, VimHint.nothing);
    expect(_tone(tester), NoteTone.needs);
    expect(_said(tester), ['Visual line', 'r', 'Reply', 's', 'Side chat']);
    expect(tester.getRect(find.byKey(const ValueKey('vim mode'))), pill);
    await tester.pump(const Duration(milliseconds: 1300));
    expect(_tone(tester), NoteTone.accent);

    await vimEsc(tester);
    expect(_said(tester), ['Normal']);
    await vimType(tester, 'i');
    expect(vim.mode, VimMode.off);
    expect(find.byKey(const ValueKey('vim mode')), findsNothing);
    expect(_ring(), findsNothing);
    expect(rects(), off);
    await closeView(tester, d);
  }, variant: onMac);

  testWidgets('a chat without a side chat leaves out its hint', (tester) async {
    final (d, _) = await _normal(tester);
    await vimType(tester, 'v');
    expect(_said(tester), ['Visual', 'r', 'Reply']);
    await closeView(tester, d);
  }, variant: onMac);

  testWidgets('in a narrow pane the pill shows alone, and still says what '
      'a press did', (tester) async {
    final (d, vim) = await _normal(
      tester,
      size: const Size(400, 800),
      fork: true,
    );
    expect(
      tester.getSize(find.byType(TranscriptSelection)).width,
      lessThan(vimHintsFrom),
    );
    await vimType(tester, 'v');
    expect(_said(tester), ['Visual']);
    await vimType(tester, 'x');
    expect(_tone(tester), NoteTone.needs);
    expect(vim.mode, VimMode.visual);
    await tester.pump(const Duration(milliseconds: 1300));
    expect(_tone(tester), NoteTone.accent);
    await closeView(tester, d);
  }, variant: onMac);

  testWidgets('words too long for the room left of the Jump chip wrap, the '
      'pill growing upwards, never past the chip', (tester) async {
    final question = Item(
      id: 'q',
      kind: ItemKind.ITEM_KIND_QUESTION,
      status: 'pending',
      text: 'Which format?',
      fields: [
        Field(
          id: 'f',
          title: 'Format',
          type: FieldType.FIELD_TYPE_CHOICE,
          options: [Option(id: 'csv', name: 'CSV')],
        ),
      ],
    );
    final (d, _) = await vimApp(
      tester,
      items: [...vimItems, question],
      waiting: true,
      size: const Size(560, 900),
    );
    expect(
      tester.getSize(find.byType(TranscriptSelection)).width,
      greaterThanOrEqualTo(vimHintsFrom),
    );
    await tester.tap(
      find.textContaining('A second paragraph'),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump();
    await vimEsc(tester);
    final name = tester.getRect(find.byKey(const ValueKey('vim mode')));
    await vimType(tester, '2');
    final words = find.text('Click the question to answer');
    expect(words, findsOne);
    expect(tester.takeException(), isNull);
    final chip = tester.getRect(find.byType(JumpChip));
    expect(tester.getRect(words).right, lessThan(chip.left));
    expect(tester.getRect(words).height, greaterThan(name.height));
    // The name keeps its place along, the pill its bottom edge.
    final now = tester.getRect(find.byKey(const ValueKey('vim mode')));
    expect((now.left, now.width), (name.left, name.width));
    expect(tester.getRect(words).bottom, lessThan(name.bottom + 4));
    await tester.pump(const Duration(milliseconds: 1300));
    await closeView(tester, d);
  }, variant: onMac);

  for (final waiting in [false, true]) {
    testWidgets('the pill keeps left of the Jump chip '
        '(${waiting ? 'its wide Needs you look' : 'its round face'}), '
        'showing the hints that fit whole', (tester) async {
      final (d, _) = await vimApp(
        tester,
        fork: true,
        waiting: waiting,
        size: const Size(720, 900),
      );
      await tester.tap(
        find.textContaining('A second paragraph'),
        kind: PointerDeviceKind.mouse,
      );
      await tester.pump();
      await vimEsc(tester);
      await vimType(tester, 'v');
      await tester.pumpAndSettle();
      final chip = tester.getRect(find.byType(JumpChip));
      final said = _said(tester);
      // What doesn't fit whole isn't drawn at all.
      expect(said, ['Visual', 'r', 'Reply']);
      expect(tester.getRect(find.text(said.last)).right, lessThan(chip.left));
      expect(tester.takeException(), isNull);
      await closeView(tester, d);
    }, variant: onMac);
  }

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
