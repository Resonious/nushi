import 'package:fixnum/fixnum.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:markdown_view/markdown_view.dart';
import 'package:nushi/flutter_ui.dart';
import 'package:nushi/gen/nushi/v1/nushi.pb.dart';
import 'package:nushi/transcript/tool_parts.dart';
import 'package:nushi/transcript/vim/transcript_cursor.dart';

import 'fake_daemon.dart';
import 'harness.dart';
import 'transcript_vim_fixture.dart';

const _style = TextStyle(fontSize: 14);

void main() {
  setUpAll(loadFonts);

  testWidgets('an entry’s text is what the selection takes, in order, a '
      'chip one character', (tester) async {
    final entries = await itemEntries(
      tester,
      [
        agentSays(
          'a',
          'Para one.\n\n- item one\n- item two\n\n```dart\nretries = 3\n'
              '```\n\n| Head | Other |\n|---|---|\n| left | right |\n\n'
              'pin it in `tool.toml` now.',
        ),
        userSays('u', 'A question.'),
      ],
      files: ['tool.toml'],
    );
    final tree = await vimTree(tester, entries);
    // The code block's header shows its language, but it isn't selected.
    final label = tester.widget<Text>(
      find
          .descendant(
            of: find.byType(CodeBlockView),
            matching: find.byType(Text),
          )
          .first,
    );
    expect(label.data, isNotEmpty);
    final w = tree.walk();
    expect(
      w.flat(0).text,
      'Para one.\n•\nitem one\n•\nitem two\nretries = 3\nHead\nOther\n'
      'left\nright\npin it in \u{FFFC} now.',
    );
    expect(w.flat(1).text, 'A question.');
    expect(w.flat(0).text, isNot(contains(label.data)));

    // The chip's glyph is its whole box.
    final chipAt = w.flat(0).text.indexOf('\u{FFFC}');
    final glyph = glyphAt(w, (entry: 0, offset: chipAt));
    final name = tester.getRect(find.text('tool.toml'));
    expect(glyph.contains(name.center), isTrue);
    expect(glyph.width, greaterThanOrEqualTo(name.width));
  }, variant: onMac);

  testWidgets('a hovered message’s time is no part of its text', (
    tester,
  ) async {
    final sent = Item(
      id: 'u',
      kind: ItemKind.ITEM_KIND_USER_MESSAGE,
      text: 'Run the suite',
      sent: Int64(fixtureNow.millisecondsSinceEpoch - 75 * 60 * 1000),
    );
    final tree = await vimTree(tester, await itemEntries(tester, [sent]));
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    addTearDown(mouse.removePointer);
    await mouse.moveTo(tester.getCenter(find.text('Run the suite')));
    await tester.pumpAndSettle();
    expect(find.text('1h ago'), findsOneWidget);
    expect(tree.walk().flat(0).text, 'Run the suite');
  }, variant: onMac);

  testWidgets('disabled text, a drawing and what is offstage are skipped', (
    tester,
  ) async {
    final tree = await vimTree(tester, [
      (
        'e',
        const Column(
          children: [
            Text('Before', style: _style),
            SelectionContainer.disabled(child: Text('Header', style: _style)),
            SizedBox(height: 40, child: Placeholder()),
            Offstage(child: Text('Hidden', style: _style)),
            Text('After', style: _style),
          ],
        ),
      ),
    ]);
    expect(tree.walk().flat(0).text, 'Before\nAfter');
  }, variant: onMac);

  testWidgets('a cut paragraph’s text ends where it stops showing', (
    tester,
  ) async {
    const long =
        'A tool title long enough to be cut by its ellipsis well before '
        'the end of the line it would need';
    final tree = await vimTree(tester, [
      (
        'title',
        const Align(
          alignment: Alignment.centerLeft,
          child: SizedBox(
            width: 220,
            child: Text(
              long,
              style: _style,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ),
      ),
      (
        'folded',
        const FoldedText(
          'first line\nsecond line\nthird line\nfourth line',
          style: _style,
          folded: 2,
          padding: EdgeInsets.zero,
        ),
      ),
    ]);
    final w = tree.walk();
    final title = w.flat(0);
    expect(title.length, inInclusiveRange(5, long.length - 10));
    expect(long, startsWith(title.text));
    // Each character left in shows, the last one inside the cut box.
    final box = w.text(0).partBox(0);
    final last = glyphAt(w, (entry: 0, offset: title.lastStop));
    expect(last.width, greaterThan(0));
    expect(last.right, lessThanOrEqualTo(box.right + .5));
    expect(w.flat(1).text, startsWith('first line\nsecond line'));
    expect(w.flat(1).text, isNot(contains('third')));
  }, variant: onMac);

  testWidgets('a cursor whose entry went lands on the entry now in its '
      'place', (tester) async {
    final tree = await vimTree(tester, [
      ('a', const Text('Alpha words', style: _style)),
      ('b', const Text('Beta words', style: _style)),
      ('c', const Text('Gamma words', style: _style)),
    ]);
    final w = tree.walk();
    expect(const TranscriptCursor('b', 99).spotIn(w), (entry: 1, offset: 9));
    expect(const TranscriptCursor('gone', 4, index: 2).spotIn(w), (
      entry: 2,
      offset: 0,
    ));
    expect(const TranscriptCursor('gone', 4, index: 9).spotIn(w), (
      entry: 2,
      offset: 0,
    ));
    final at = TranscriptCursor.at(w, (entry: 1, offset: 3));
    expect(at, const TranscriptCursor('b', 3));
    expect(at.index, 1);
  }, variant: onMac);
}
