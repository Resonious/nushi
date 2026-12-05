import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:markdown_view/markdown_view.dart';
import 'package:nushi/flutter_ui.dart';
import 'package:nushi/transcript/vim/transcript_cursor.dart';
import 'package:nushi/transcript/vim/transcript_flat.dart';
import 'package:nushi/transcript/vim/transcript_text.dart';
import 'package:nushi/transcript/vim/transcript_vim_edges.dart';

import 'fake_daemon.dart';
import 'harness.dart';
import 'transcript_vim_fixture.dart';

const _style = TextStyle(fontSize: 14);

/// [n] entries of one line each, "Entry i says hello.".
List<(String, Widget)> _lines(int n) => [
  for (var i = 0; i < n; i++)
    ('e$i', Text('Entry $i says hello.', style: _style)),
];

/// The place of [word] in [tree]'s entry [key].
Spot _spot(TranscriptWalk w, VimTree tree, String key, String word) {
  final i = tree.at(key);
  return (entry: i, offset: w.flat(i).text.indexOf(word));
}

/// Frames pumped one after another, as a drag's auto-scroll would run.
Future<void> _frames(WidgetTester tester) async {
  for (var i = 0; i < 20; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

void main() {
  setUpAll(loadFonts);

  testWidgets('canary: a selection sent through the root delegate reads '
      'right, and only that delegate is taken', (tester) async {
    final tree = await vimTree(
      tester,
      await itemEntries(
        tester,
        [
          agentSays('a', 'The cache is warm. Tests pass.'),
          agentSays('b', 'Open `tool.toml` then\n\n```\nrun it\n```'),
          userSays('u', 'Later words.'),
        ],
        files: ['tool.toml'],
      ),
    );
    final root = rootDelegate(tree.root)!;
    final w = tree.walk();
    final region = tester.state<SelectableRegionState>(
      find.byType(SelectableRegion),
    );

    // Forward, one entry: from "cache" through "warm".
    selectSpots(
      root,
      w,
      anchor: _spot(w, tree, 'a', 'cache'),
      cursor: _spot(w, tree, 'a', 'm.'),
    );
    expect(tree.selected(), 'cache is warm');
    final anchors = region.contextMenuAnchors;
    final cache = tester.getRect(find.textContaining('cache')).top;
    expect(anchors.primaryAnchor.dy, closeTo(cache, 30));

    // Backward past the anchor, across entries, a chip, a code block's
    // header and its text.
    selectSpots(
      root,
      w,
      anchor: _spot(w, tree, 'u', 'Later'),
      cursor: _spot(w, tree, 'a', 'Tests'),
    );
    expect(
      tree.selected(),
      'Tests pass.\n\nOpen tool.toml then\n\nrun it\n\nL',
    );

    // One character: the anchor and the cursor on it.
    final one = _spot(w, tree, 'a', 'w');
    selectSpots(root, w, anchor: one, cursor: one);
    expect(tree.selected(), 'w');

    clearSpots(root);
    expect(tree.selected(), isEmpty);

    // A context inside the scroll view has the scroll view's delegate.
    final inside = tester.element(find.text('Later words.'));
    expect(() => rootDelegate(inside), throwsAssertionError);
  }, variant: onMac);

  testWidgets('an anchor far off screen, above or below: nothing scrolls '
      'and the text is right', (tester) async {
    final tree = await vimTree(tester, _lines(120));
    tree.scroll.jumpTo(1500);
    await tester.pump();
    final root = rootDelegate(tree.root)!;
    final w = tree.walk();
    // The first entry fully on screen.
    final shown = [
      for (var i = 0; i < w.length; i++)
        if (w.box(i).top >= 0) i,
    ].first;
    final cursor = (entry: shown + 2, offset: 6);
    for (final anchor in [(entry: 3, offset: 0), (entry: 110, offset: 4)]) {
      selectSpots(root, w, anchor: anchor, cursor: cursor);
      await _frames(tester);
      expect(tree.scroll.offset, 1500);
      final text = tree.selected();
      final (from, to) = spotBefore(anchor, cursor)
          ? (anchor, cursor)
          : (cursor, anchor);
      expect(text, startsWith(w.flat(from.entry).text.substring(from.offset)));
      expect(text, endsWith(w.flat(to.entry).text.substring(0, to.offset + 1)));
      expect(text.split('\n\n'), hasLength(to.entry - from.entry + 1));
    }
  }, variant: onMac);

  testWidgets('without the physics, an anchor off screen scrolls the view; '
      'sent first, it is cut to the content’s start', (tester) async {
    // What the physics and the edges' order guard against.
    final tree = await vimTree(tester, _lines(120));
    tree.scroll.jumpTo(1500);
    await tester.pump();
    final root = rootDelegate(tree.root)!;
    final w = tree.walk();
    final shown = [
      for (var i = 0; i < w.length; i++)
        if (w.box(i).top >= 0) i,
    ].first;
    final cursor = (entry: shown + 2, offset: 0);
    const below = (entry: 110, offset: 4);

    tree.byKeys.value = false;
    selectSpots(root, w, anchor: below, cursor: cursor);
    await _frames(tester);
    expect(tree.scroll.offset, greaterThan(1500));
    clearSpots(root);
    tree.byKeys.value = true;
    tree.scroll.jumpTo(1500);
    await tester.pump();

    // The anchor's edge first, off screen above: the start is put at the
    // content's start, not at the anchor.
    const above = (entry: 3, offset: 6);
    root
      ..dispatchSelectionEvent(const ClearSelectionEvent())
      ..dispatchSelectionEvent(
        SelectionEdgeUpdateEvent.forStart(
          globalPosition: startPoint(glyphAt(w, above)),
        ),
      )
      ..dispatchSelectionEvent(
        SelectionEdgeUpdateEvent.forEnd(
          globalPosition: endPoint(glyphAt(w, cursor)),
        ),
      );
    expect(tree.selected(), startsWith('Entry 0 says'));
    selectSpots(root, w, anchor: above, cursor: cursor);
    expect(tree.selected(), startsWith('3 says'));
  }, variant: onMac);

  testWidgets('an anchor in a code block scrolled sideways out of view', (
    tester,
  ) async {
    final wide = 'value${' wide' * 60} tail';
    final tree = await vimTree(
      tester,
      await itemEntries(tester, [
        agentSays('a', 'Before the block.\n\n```\n$wide\n```\n\nAfter.'),
      ]),
    );
    final root = rootDelegate(tree.root)!;
    final w = tree.walk();
    final code = find.descendant(
      of: find.byType(CodeBlockView),
      matching: find.byType(Scrollable),
    );
    final sideways = tester.state<ScrollableState>(code).position;
    final t = _spot(w, tree, 'a', 'tail');
    final tail = (entry: t.entry, offset: t.offset + 3); // its last letter
    expect(glyphAt(w, tail).left, greaterThan(800), reason: 'out of view');
    reveal(w, tail);
    await tester.pump();
    expect(sideways.pixels, greaterThan(0));
    expect(glyphAt(w, tail).right, lessThan(800));
    // Back to the block's start: the anchor at "tail" goes out of view.
    final start = _spot(w, tree, 'a', 'value');
    reveal(w, start);
    await tester.pump();
    expect(sideways.pixels, 0);
    expect(glyphAt(w, tail).left, greaterThan(800));
    selectSpots(root, w, anchor: tail, cursor: start);
    await _frames(tester);
    expect(sideways.pixels, 0);
    expect(tree.scroll.offset, 0);
    expect(tree.selected(), wide);
  }, variant: onMac);

  testWidgets('reveal brings the cursor into view with room round it', (
    tester,
  ) async {
    final tree = await vimTree(tester, _lines(120));
    final w = tree.walk();
    const far = (entry: 80, offset: 0);
    expect(glyphAt(w, far).top, greaterThan(600));
    reveal(w, far);
    await tester.pump();
    final glyph = glyphAt(w, far);
    expect(glyph.top, greaterThanOrEqualTo(3 * glyph.height));
    expect(glyph.bottom, lessThanOrEqualTo(600 - 3 * glyph.height));
  }, variant: onMac);

  testWidgets('the physics reads the mode live and keeps its position', (
    tester,
  ) async {
    final tree = await vimTree(tester, _lines(60));
    final position = tree.scroll.position;
    final physics = tester
        .state<ScrollableState>(find.byType(Scrollable).first)
        .resolvedPhysics!;
    expect(physics, isA<TranscriptScrollPhysics>());
    expect(physics.allowSelectionEdgeScrolling, isFalse);
    tree.byKeys.value = false;
    await tester.pump();
    expect(physics.allowSelectionEdgeScrolling, isTrue);
    expect(tree.scroll.position, same(position));
    // The platform's own physics stays its parent.
    expect(physics.parent, isNotNull);
  }, variant: onMac);
}
