import 'package:flutter_test/flutter_test.dart';
import 'package:nushi/composer/replies.dart';
import 'package:nushi/composer/reply_cards.dart';
import 'package:nushi/flutter_ui.dart';
import 'package:nushi/gen/nushi/v1/nushi.pb.dart';
import 'package:nushi/markdown/mermaid.dart';
import 'package:nushi/settings/settings.dart';

import 'fake_daemon.dart';
import 'harness.dart';

// A reply's quote: shown whole as Markdown, but with no picture or
// diagram drawn in it; cut short (a card's, the Reply box's) as the words
// it shows on as many lines, an ellipsis saying more follows.

/// A one-pixel PNG, as a data URL.
const _dot =
    'data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAA'
    'DUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==';

const _image = 'See ![a dot]($_dot) here';

/// A failed check's quote, its log fenced.
const _checkLog =
    'Check tests / unit: failure\nIts log:\n```\nRan 1 test\n.E\n'
    '====\nERROR: test_x\n----\n* note\n```';

const _diagram = '```mermaid\ngraph TD; A-->B\n```';

void main() {
  setUpAll(loadFonts);

  testWidgets('a quote shown whole draws no image and no diagram: an '
      "image's words, a diagram's code", (tester) async {
    await tester.pumpWidget(
      themed(
        const Column(children: [QuoteBlock(_image), QuoteBlock(_diagram)]),
      ),
    );
    await tester.pump();
    expect(
      find.descendant(
        of: find.byType(QuoteBlock),
        matching: find.byType(Image),
      ),
      findsNothing,
    );
    expect(find.byType(MermaidBlock), findsNothing);
    expect(find.textContaining('a dot', findRichText: true), findsOneWidget);
    expect(
      find.textContaining('graph TD; A-->B', findRichText: true),
      findsOneWidget,
    );
  });

  testWidgets('cards quoting a diagram, a code block and a list fit', (
    tester,
  ) async {
    final replies = ValueNotifier<List<Reply>>([
      for (final quote in [
        _diagram,
        '```sh\nmake lint\n```',
        '- first long item\n- second item\n- third item',
        _image,
      ])
        (quote: quote, text: '', from: ''),
    ]);
    addTearDown(replies.dispose);
    await tester.pumpWidget(
      themed(SizedBox(width: 600, child: ReplyCards(replies, onDone: () {}))),
    );
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(find.byType(MermaidBlock), findsNothing);
  });

  testWidgets('a quote cut short shows its words on as many lines, an '
      'ellipsis after; a code block its code', (tester) async {
    await tester.pumpWidget(
      themed(
        const SizedBox(
          width: 200,
          child: Column(
            children: [
              QuoteBlock(
                '- first long item here\n- second item\n- third item\n'
                '- fourth item',
                maxLines: 2,
              ),
              QuoteBlock('```sh\nmake lint\n```\n\nThen more.', maxLines: 1),
              QuoteBlock(_image, maxLines: 1),
            ],
          ),
        ),
      ),
    );
    await tester.pump();
    final list = tester.widget<Text>(find.textContaining('first long item'));
    expect(
      list.data,
      '• first long item here • second item • third item '
      '• fourth item',
    );
    expect(list.maxLines, 2);
    expect(list.overflow, TextOverflow.ellipsis);
    final code = tester.widget<Text>(find.textContaining('make lint'));
    expect(code.data, 'make lint Then more.');
    expect(code.maxLines, 1);
    expect(find.text('See [image: a dot] here'), findsOne);
  });

  for (final size in const [Size(1700, 1000), Size(720, 900)]) {
    for (final b in Brightness.values) {
      final name = '${size.width.round()}-${b.name}';
      renderTest('quotes in the box and sent: $name', (tester) async {
        showDetails.value = false;
        const quotes = [
          '- first long item of the list\n- second item\n- third item',
          _checkLog,
          _image,
          _diagram,
          '```sh\nmake lint\n```\n\nThen the rest.',
        ];
        final replies = [
          for (final (i, q) in quotes.indexed)
            (quote: q, text: 'Note ${i + 1}.', from: ''),
        ];
        final c = chat('c', 'claude', 'Quotes');
        final fake = FakeDaemon([c])
          ..chatItems['c'] = [
            Item(
              id: 'u1',
              kind: ItemKind.ITEM_KIND_USER_MESSAGE,
              text: withReplies(replies, 'And the rest?'),
            ),
          ];
        final d = await openApp(tester, fake, size: size, brightness: b);
        d.chats['c']!.draft.replies.value = replies;
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(find.byType(MermaidBlock), findsNothing);
        await render(tester, find.byType(MaterialApp), 'quotes-$name');
        await closeView(tester, d);
      }, variant: onMac);
    }
  }
}
