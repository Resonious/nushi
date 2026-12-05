import 'package:flutter_test/flutter_test.dart';
import 'package:nushi/flutter_ui.dart';
import 'package:nushi/transcript/vim/transcript_cursor.dart';
import 'package:nushi/transcript/vim/transcript_flat.dart';
import 'package:nushi/transcript/vim/transcript_screen_motions.dart';
import 'package:nushi/transcript/vim/transcript_text.dart';
import 'package:nushi/transcript/vim/transcript_vim_edges.dart';
import 'package:nushi/transcript/vim/transcript_vim_places.dart';

import 'fake_daemon.dart';
import 'harness.dart';
import 'transcript_vim_fixture.dart';

const _style = TextStyle(fontSize: 14);

/// [n] entries of one line each, "Entry i says hello.".
List<(String, Widget)> _lines(int n) => [
  for (var i = 0; i < n; i++)
    ('e$i', Text('Entry $i says hello.', style: _style)),
];

/// The text of [w] from [s] on.
String _from(TranscriptWalk w, Spot s) =>
    w.flat(s.entry).text.substring(s.offset);

/// The view of the tree's transcript, as the mode reads it.
Rect _view(WidgetTester tester) =>
    viewOf(tester.renderObject(find.byType(Column).first));

void main() {
  setUpAll(loadFonts);

  testWidgets('spotAt: the character at a point, the nearest entry with '
      'text from a gap or past the end', (tester) async {
    final tree = await vimTree(tester, [
      ('a', const Text('First entry here.', style: _style)),
      ('b', const SizedBox(height: 40)),
      ('c', const Text('First entry there.', style: _style)),
    ]);
    final w = tree.walk();
    final a = glyphAt(w, (entry: 0, offset: 6)); // "entry"
    expect(spotAt(w, a.center), (entry: 0, offset: 6));
    // In the empty entry's box: the next with text.
    expect(spotAt(w, Offset(a.left, w.box(1).center.dy))?.entry, 2);
    // Below everything: the last line, at the point's column.
    final last = spotAt(w, Offset(a.left + 1, 590))!;
    expect((last.entry, _from(w, last)), (2, 'entry there.'));
  }, variant: onMac);

  testWidgets('startSpot: the kept cursor or the newest entry when they '
      'show, else the topmost line wholly in view', (tester) async {
    final tree = await vimTree(tester, _lines(120));
    var w = tree.walk();
    var view = _view(tester);
    // At the top, the newest entry far below: the first line.
    expect(glyphAt(w, (entry: 119, offset: 0)).top, greaterThan(view.bottom));
    expect(startSpot(w, view), (entry: 0, offset: 0));

    // Scrolled to the end: the newest entry shows.
    tree.scroll.jumpTo(tree.scroll.position.maxScrollExtent);
    await tester.pump();
    w = tree.walk();
    view = _view(tester);
    expect(startSpot(w, view), (entry: 119, offset: 0));
    const kept = (entry: 115, offset: 6);
    expect(startSpot(w, view, kept: kept), kept);

    // Up the middle, a line cut by the view's top: the next line's start.
    tree.scroll.jumpTo(1500 + 8);
    await tester.pump();
    w = tree.walk();
    view = _view(tester);
    final s = startSpot(w, view, kept: kept)!;
    expect(s.offset, 0);
    expect(whollyIn(glyphAt(w, s), view), isTrue);
    final above = (entry: s.entry - 1, offset: 0);
    expect(whollyIn(glyphAt(w, above), view), isFalse);
  }, variant: onMac);

  testWidgets('intoView: a cursor the view scrolled away from comes onto '
      'the nearest line wholly in view, at its column', (tester) async {
    final tree = await vimTree(tester, _lines(120));
    const cursor = (entry: 2, offset: 6);
    tree.scroll.jumpTo(1500);
    await tester.pump();
    var w = tree.walk();
    var view = _view(tester);
    var s = intoView(w, cursor, view);
    expect(whollyIn(glyphAt(w, s), view), isTrue);
    expect(
      whollyIn(glyphAt(w, (entry: s.entry - 1, offset: 0)), view),
      isFalse,
    );
    expect(_from(w, s), startsWith('${s.entry} says'));

    tree.scroll.jumpTo(0);
    await tester.pump();
    w = tree.walk();
    view = _view(tester);
    const low = (entry: 110, offset: 6);
    s = intoView(w, low, view);
    expect(whollyIn(glyphAt(w, s), view), isTrue);
    expect(
      whollyIn(glyphAt(w, (entry: s.entry + 1, offset: 0)), view),
      isFalse,
    );
    // One that shows stays.
    expect(intoView(w, s, view), s);
  }, variant: onMac);

  test("lineEnds: Visual line's ends either way round", () {
    final t = _Texts([
      FlatText(['one two', 'three four']),
      FlatText(['five six']),
    ]);
    expect(lineEnds(t, (entry: 0, offset: 9), (entry: 1, offset: 5)), (
      (entry: 0, offset: 8),
      (entry: 1, offset: 7),
    ));
    expect(lineEnds(t, (entry: 1, offset: 5), (entry: 0, offset: 2)), (
      (entry: 1, offset: 7),
      (entry: 0, offset: 0),
    ));
  });

  testWidgets('shows: in the view, and in a code block scrolled sideways '
      'only in its own view', (tester) async {
    final wide = 'value${' wide' * 60} tail';
    final tree = await vimTree(
      tester,
      await itemEntries(tester, [
        agentSays('a', 'Before the block.\n\n```\n$wide\n```\n\nAfter.'),
      ]),
    );
    final w = tree.walk();
    final view = _view(tester);
    final text = w.flat(0).text;
    expect(shows(w, (entry: 0, offset: text.indexOf('value')), view), isTrue);
    expect(shows(w, (entry: 0, offset: text.indexOf('tail')), view), isFalse);
  }, variant: onMac);

  testWidgets('selectSpots with the anchor first: a cursor off screen is '
      'taken in right', (tester) async {
    final tree = await vimTree(tester, _lines(120));
    tree.scroll.jumpTo(1500);
    await tester.pump();
    final root = rootDelegate(tree.root)!;
    final w = tree.walk();
    final view = _view(tester);
    final shown = [
      for (var i = 0; i < w.length; i++)
        if (whollyIn(w.box(i), view)) i,
    ].first;
    final anchor = (entry: shown + 2, offset: 0);
    const cursor = (entry: 3, offset: 6); // off screen above
    selectSpots(root, w, anchor: anchor, cursor: cursor, anchorFirst: true);
    await tester.pump();
    expect(tree.selected(), startsWith('3 says'));
    expect(tree.scroll.offset, 1500);
  }, variant: onMac);
}

class _Texts implements Texts {
  new(this.all);

  final List<FlatText> all;

  @override
  int get length => all.length;

  @override
  FlatText flat(int i) => all[i];
}
