import 'package:flutter_test/flutter_test.dart';
import 'package:markdown_view/markdown_view.dart';
import 'package:nushi/flutter_ui.dart';
import 'package:nushi/transcript/fold_marks.dart';
import 'package:nushi/transcript/vim/transcript_cursor.dart';
import 'package:nushi/transcript/vim/transcript_flat.dart';
import 'package:nushi/transcript/vim/transcript_folds.dart';
import 'package:nushi/transcript/vim/transcript_line_finds.dart';
import 'package:nushi/transcript/vim/transcript_motions.dart';
import 'package:nushi/transcript/vim/transcript_screen_motions.dart';
import 'package:nushi/transcript/vim/transcript_search_spots.dart';
import 'package:nushi/transcript/vim/transcript_text.dart';
import 'package:nushi/transcript/vim/transcript_text_objects.dart';
import 'package:nushi/transcript/vim/transcript_vim_edges.dart';
import 'package:nushi/transcript/vim/transcript_vim_places.dart';

import 'fake_daemon.dart';
import 'harness.dart';
import 'transcript_vim_fixture.dart';

const _style = TextStyle(fontSize: 14);

/// An entry as a transcript's has them: a header that isn't selected, a
/// paragraph and a closing line.
Widget _entry(int i) => Column(
  crossAxisAlignment: CrossAxisAlignment.start,
  children: [
    SelectionContainer.disabled(child: Text('Header $i', style: _style)),
    Text(
      'Entry $i has a paragraph of words, long enough to say something.',
      style: _style,
    ),
    Text('Entry $i ends here.', style: _style),
  ],
);

/// A fold that is open, standing for a view's own state.
class _Open implements FoldControl {
  @override
  bool open = true;
}

/// [_entry] as an open fold: its paragraph the header, its closing line
/// what it holds.
Widget _folded(int i, FoldControl fold) => FoldMark(
  fold,
  child: Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      SelectionContainer.disabled(child: Text('Header $i', style: _style)),
      Text(
        'Entry $i has a paragraph of words, long enough to say something.',
        style: _style,
      ),
      FoldMark(
        fold,
        part: FoldPart.body,
        child: Text('Entry $i ends here.', style: _style),
      ),
    ],
  ),
);

void main() {
  setUpAll(loadFonts);

  testWidgets('a press walks the cursor’s entry and its neighbours, not a '
      '2,000-entry transcript', (tester) async {
    final fold = _Open();
    final tree = await vimTree(tester, [
      for (var i = 0; i < 2000; i++)
        ('e$i', i == 1000 ? _folded(i, fold) : _entry(i)),
    ]);
    // An entry's own cost.
    final one = tree.walk()..text(1000);
    final entry = one.visited;
    expect(entry, greaterThan(3));

    const from = (entry: 1000, offset: 12);
    final cost = <String, int>{};
    void measure(String name, Spot Function(TranscriptWalk, Spot) motion) {
      final w = tree.walk();
      motion(w, from);
      cost[name] = w.visited;
    }

    Spot vertical(TranscriptWalk w, Spot s, {double? by, bool down = true}) {
      final glyph = glyphAt(w, s);
      final x = glyph.left + 2;
      return by == null
          ? lineBy(w, s, glyph: glyph, x: x, down: down)
          : pageBy(w, s, glyph: glyph, x: x, by: by);
    }

    measure('h', left);
    measure('l', right);
    measure('0', lineStart);
    measure(r'$', lineEnd);
    measure('w', wordForward);
    measure('b', wordBack);
    measure('e', wordEnd);
    measure('{', blockStart);
    measure('}', blockEnd);
    measure('gg', first);
    measure('G', last);
    measure('W', bigWordForward);
    measure('B', bigWordBack);
    measure('E', bigWordEnd);
    measure('ge', wordEndBack);
    measure('gE', bigWordEndBack);
    measure('^', firstNonBlank);
    measure(r'3$', (w, s) => lineEnd(w, linesDown(w, s, 2)));
    for (final (name, forward, till) in [
      ('f', true, false),
      ('t', true, true),
      ('F', false, false),
      ('T', false, true),
    ]) {
      final find = (char: 'z', forward: forward, till: till);
      measure(name, (w, s) => findOnLine(w, s, find, count: 2) ?? s);
      measure('$name;', (w, s) => findOnLine(w, s, find, again: true) ?? s);
    }
    measure('iw', (w, s) => innerWord(w, s).to);
    measure('iW', (w, s) => innerBigWord(w, s).to);
    measure('aW', (w, s) => aBigWord(w, s).to);
    for (final key in ['"', '(', '{', '[', '<']) {
      measure('i$key', (w, s) => textObject(w, s, key, inner: true)?.to ?? s);
      measure('a$key', (w, s) => textObject(w, s, key, inner: false)?.to ?? s);
    }
    measure('aw', (w, s) => aWord(w, s).to);
    measure('ip', (w, s) => block(w, s).to);
    measure('j', vertical);
    measure('k', (w, s) => vertical(w, s, down: false));
    measure('⌃D', (w, s) => vertical(w, s, by: 300));
    measure('⌃U', (w, s) => vertical(w, s, by: -300));
    measure('⌃F', (w, s) => vertical(w, s, by: 560));
    measure('⌃B', (w, s) => vertical(w, s, by: -560));
    measure('zz', (w, s) {
      glyphAt(w, s);
      return s;
    });
    measure('*', (w, s) => searchWord(w, s)!.from);
    measure('cursor', (w, s) => const TranscriptCursor('e1000', 4).spotIn(w)!);
    measure('select', (w, s) {
      selectSpots(
        rootDelegate(tree.root)!,
        w,
        anchor: (entry: 999, offset: 0),
        cursor: s,
      );
      return s;
    });
    measure('yy', (w, s) {
      final (from, to) = lineEnds(w, s, s);
      selectSpots(
        rootDelegate(tree.root)!,
        w,
        anchor: from,
        cursor: to,
        anchorFirst: true,
      );
      clearSpots(rootDelegate(tree.root)!);
      return s;
    });
    // The fold keys, on the fold's header and inside what it holds.
    for (final (name, key) in [
      ('zo', FoldKey.open),
      ('zc', FoldKey.close),
      ('za', FoldKey.toggle),
    ]) {
      measure(name, (w, s) => foldTurn(w, s, key)!.to);
      measure('$name inside', (w, s) {
        final body = (entry: s.entry, offset: w.flat(s.entry).starts.last);
        return foldTurn(w, body, key)!.to;
      });
    }
    expect(cost.keys, containsAll(['zo', 'zc inside', 'za']));
    for (final MapEntry(:key, :value) in cost.entries) {
      expect(value, lessThanOrEqualTo(3 * entry), reason: key);
    }
  }, variant: onMac);
  testWidgets('a search lands walking the match’s entry alone, and H M L '
      'the entries in view, of a 2,000-entry transcript', (tester) async {
    final marks = TextMarks();
    addTearDown(marks.dispose);
    final tree = await vimTree(tester, [
      for (var i = 0; i < 2000; i++)
        (
          'e$i',
          TextMarksScope(
            marks: marks,
            child: Marks(entry: 'e$i', child: _entry(i)),
          ),
        ),
    ]);
    marks.look(
      'entry 1000 ',
      tree.keys,
      hit: const Color(0x00000000),
      now: const Color(0x00000000),
      edge: const Color(0x00000000),
    );
    tester.binding.scheduleFrame();
    await tester.pump();
    await tester.pump();
    expect(marks.marks, hasLength(2));
    final entry = (tree.walk()..text(1000)).visited;

    final hit = tree.walk();
    final spot = hitSpot(hit, marks.marks.last);
    expect(hit.visited, lessThanOrEqualTo(entry));
    expect(spot!.entry, 1000);
    expect(hit.flat(1000).text.substring(spot.offset), 'Entry 1000 ends here.');
    final after = tree.walk();
    expect(hitNear(after, (entry: 1000, offset: 0), marks.marks, by: 1), 1);
    expect(after.visited, lessThanOrEqualTo(entry));
    final before = tree.walk();
    expect(hitNear(before, (entry: 1001, offset: 0), marks.marks, by: -1), 1);
    expect(hitNear(before, (entry: 999, offset: 0), marks.marks, by: -1), null);
    expect(before.visited, 0, reason: 'no match in the entries looked from');

    final box = tree.walk().box(1000);
    tree.scroll.jumpTo(tree.scroll.offset + box.top);
    await tester.pump();
    final column = tree.walk();
    final view = viewOf(column.boxes.first.parent! as RenderBox);
    var shown = 0;
    for (var e = 0; e < column.length; e++) {
      if (column.box(e).overlaps(view)) shown++;
    }
    expect(shown, inInclusiveRange(2, 30));
    for (final at in ViewLine.values) {
      final w = tree.walk();
      expect(viewLine(w, view, at, count: 4), isNotNull);
      expect(w.visited, lessThanOrEqualTo(shown * entry), reason: '$at');
    }
  }, variant: onMac);
}
