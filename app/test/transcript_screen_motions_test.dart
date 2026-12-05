import 'package:diff_view/diff_view.dart' show SideBySideDiff;
import 'package:flutter_test/flutter_test.dart';
import 'package:nushi/flutter_ui.dart';
import 'package:nushi/gen/nushi/v1/nushi.pb.dart';
import 'package:nushi/transcript/vim/transcript_cursor.dart';
import 'package:nushi/transcript/vim/transcript_flat.dart';
import 'package:nushi/transcript/vim/transcript_screen_motions.dart';
import 'package:nushi/transcript/vim/transcript_text.dart';

import 'fake_daemon.dart';
import 'harness.dart';
import 'transcript_vim_fixture.dart';

const _style = TextStyle(fontSize: 14);

const _wrapped =
    'The first paragraph is long enough to wrap over several lines in a '
    'narrow column, so that j and k step through its screen lines one at a '
    'time and keep the column where each line allows.';

/// [s] moved by `j` ([down]) or `k`, at the sticky x a first move takes:
/// the glyph's left edge plus 2 px.
Spot _line(TranscriptWalk w, Spot s, {required bool down, double? x}) {
  final glyph = glyphAt(w, s);
  return lineBy(w, s, glyph: glyph, x: x ?? glyph.left + 2, down: down);
}

/// The text of [w] at [s], to the end of its word.
String _word(TranscriptWalk w, Spot s) {
  final text = w.flat(s.entry).text.substring(s.offset);
  return text.split(RegExp(r'[\s|]')).first;
}

void main() {
  setUpAll(loadFonts);

  testWidgets('j and k step a wrapped paragraph’s screen lines, keeping '
      'the column', (tester) async {
    final tree = await vimTree(tester, [
      ('p', const Text(_wrapped, style: _style)),
      ('q', const Text('Next entry.', style: _style)),
    ], size: const Size(320, 600));
    final w = tree.walk();
    var s = (entry: 0, offset: 4); // "first"
    final x = glyphAt(w, s).left + 2;
    final tops = <double>[glyphAt(w, s).top];
    while (s.entry == 0) {
      s = _line(w, s, down: true, x: x);
      tops.add(glyphAt(w, s).top);
      if (s.entry == 0) {
        expect(glyphAt(w, s).left, closeTo(x, 12), reason: 'column kept');
      }
    }
    expect(tops.length, greaterThan(4), reason: 'it wraps');
    for (var i = 1; i < tops.length; i++) {
      expect(tops[i], greaterThan(tops[i - 1]));
    }
    expect(s.entry, 1, reason: 'then the next entry');
    expect(glyphAt(w, s).left, closeTo(x, 12), reason: 'column kept');
    // Back up the same lines.
    for (var i = tops.length - 2; i >= 0; i--) {
      s = _line(w, s, down: false, x: x);
      expect(glyphAt(w, s).top, tops[i]);
    }
    expect(s, (entry: 0, offset: 4));
    // At the transcript's ends there is no line to go to.
    expect(_line(w, (entry: 0, offset: 1), down: false), (entry: 0, offset: 1));
    expect(_line(w, (entry: 1, offset: 3), down: true), (entry: 1, offset: 3));
  }, variant: onMac);

  testWidgets('past a shorter line’s end, j and k take its last character', (
    tester,
  ) async {
    final tree = await vimTree(tester, [
      ('p', const Text(_wrapped, style: _style)),
      ('s', const Text('Short.', style: _style)),
      ('l', const Text('A longer line of text below.', style: _style)),
    ], size: const Size(320, 600));
    final w = tree.walk();
    final f = w.flat(2);
    final end = (entry: 2, offset: f.lastStop);
    final up = _line(w, end, down: false);
    expect(up, (entry: 1, offset: 5), reason: 'the full stop of "Short."');
    // Up again from far right: the wrapped paragraph's last line's last
    // character, not the start of a line below it.
    final last = _line(w, up, down: false, x: glyphAt(w, end).left + 2);
    expect(last, (entry: 0, offset: w.flat(0).lastStop));
    // The end of a wrapped line, not the next one's first character.
    final wrapEnd = _line(w, (entry: 0, offset: 0), down: true, x: 310);
    final next = _line(w, wrapEnd, down: true, x: 0);
    expect(glyphAt(w, wrapEnd).top, lessThan(glyphAt(w, next).top));
    expect(
      glyphAt(w, wrapEnd).top,
      greaterThan(glyphAt(w, (entry: 0, offset: 0)).top),
    );
  }, variant: onMac);

  testWidgets('j and k cross entries over text that can’t be selected', (
    tester,
  ) async {
    final tree = await vimTree(tester, [
      ('a', const Text('Above it all.', style: _style)),
      (
        'b',
        const Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SelectionContainer.disabled(child: Text('Header', style: _style)),
            SizedBox(height: 60, child: Placeholder()),
            Text('Below the drawing.', style: _style),
          ],
        ),
      ),
      ('c', const SizedBox(height: 40, child: Placeholder())),
      ('d', const Text('Last words.', style: _style)),
    ]);
    final w = tree.walk();
    var s = _line(w, (entry: 0, offset: 0), down: true);
    expect(_word(w, s), 'Below');
    s = _line(w, s, down: true);
    expect(s.entry, 3);
    s = _line(w, s, down: false);
    expect(s.entry, 1);
    s = _line(w, s, down: false);
    expect(s, (entry: 0, offset: 0));
  }, variant: onMac);

  testWidgets('j and k step over an open diff and a folded thought to the '
      'text past them', (tester) async {
    final tree = await vimTree(
      tester,
      await itemEntries(tester, [
        agentSays('a', 'Before the edit.'),
        Item(
          id: 'e',
          kind: ItemKind.ITEM_KIND_TOOL_CALL,
          toolKind: 'edit',
          title: 'Edit lib/tool.dart',
          paths: ['lib/tool.dart'],
          status: 'completed',
          diffs: [
            FileChange(
              path: 'lib/tool.dart',
              oldText: 'alpha = 1\nbeta = 2\n',
              newText: 'alpha = 1\nbeta = 3\n',
            ),
          ],
        ),
        Item(
          id: 't',
          kind: ItemKind.ITEM_KIND_THOUGHT,
          text: 'A thought kept folded.',
        ),
        agentSays('z', 'After the edit.'),
      ]),
      size: const Size(800, 900),
    );
    // The card opened: its diff shows under its title.
    await tester.tap(
      find.textContaining('Edit lib/tool.dart', findRichText: true).first,
    );
    await tester.pumpAndSettle();
    expect(find.byType(SideBySideDiff), findsOne);
    final w = tree.walk();
    expect(w.flat(1).text, startsWith('Edit lib/tool.dart'));
    expect(w.flat(1).text, isNot(contains('beta'))); // the diff's no part
    expect(w.flat(2).text, isNot(contains('folded'))); // its header only

    var s = _line(w, (entry: 0, offset: 0), down: true);
    expect(s, (entry: 1, offset: 0));
    s = _line(w, s, down: true);
    expect(s.entry, 2);
    s = _line(w, s, down: true);
    expect(s.entry, 3);
    s = _line(w, s, down: false);
    expect(s.entry, 2);
    s = _line(w, s, down: false);
    expect(s.entry, 1);
  }, variant: onMac);

  testWidgets('j and k go cell to cell in a table and past a list’s marker', (
    tester,
  ) async {
    final tree = await vimTree(
      tester,
      await itemEntries(tester, [
        agentSays(
          'a',
          '| Head | Other |\n|---|---|\n| left | right |\n\n'
              '- item one\n- item two',
        ),
      ]),
    );
    final w = tree.walk();
    final text = w.flat(0).text;
    Spot at(String word) => (entry: 0, offset: text.indexOf(word));
    // Header cells sit centred: the nearest cell below, at its nearest
    // character.
    final right = text.indexOf('right');
    expect(
      _line(w, at('Other'), down: true).offset,
      inInclusiveRange(right, right + 4),
    );
    expect(_word(w, _line(w, at('right'), down: false)), 'Other');
    expect(_word(w, _line(w, at('left'), down: false)), 'Head');
    expect(_word(w, _line(w, at('item one'), down: true)), 'item');
    expect(_line(w, at('item one'), down: true), at('item two'));
  }, variant: onMac);

  testWidgets('⌃D and ⌃U move half a view, across entries, and stop at the '
      'ends', (tester) async {
    final tree = await vimTree(tester, [
      for (var i = 0; i < 40; i++)
        ('e$i', Text('Entry $i of the long transcript.', style: _style)),
    ]);
    final w = tree.walk();
    const from = (entry: 10, offset: 0);
    final glyph = glyphAt(w, from);
    final down = pageBy(w, from, glyph: glyph, x: glyph.left + 2, by: 300);
    expect(down.entry, greaterThan(10));
    expect(
      glyphAt(w, down).center.dy,
      closeTo(glyph.center.dy + 300, glyph.height * 2),
    );
    final back = glyphAt(w, down);
    final up = pageBy(w, down, glyph: back, x: back.left + 2, by: -300);
    expect(up, from);
    final end = pageBy(w, from, glyph: glyph, x: 0, by: 1e5);
    expect(end.entry, 39);
    final start = pageBy(w, from, glyph: glyph, x: 0, by: -1e5);
    expect(start, (entry: 0, offset: 0));
  }, variant: onMac);
}
