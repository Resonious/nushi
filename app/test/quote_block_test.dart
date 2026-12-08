import 'package:flutter_test/flutter_test.dart';
import 'package:nushi/composer/replies.dart';
import 'package:nushi/composer/reply_cards.dart';
import 'package:nushi/flutter_ui.dart';
import 'package:nushi/markdown/mermaid.dart';

import 'fake_daemon.dart' show loadFonts;
import 'harness.dart';

// A reply's quote: shown whole as Markdown, but with no picture or
// diagram drawn in it; cut short (a card's, the Reply box's) as the words
// it shows on as many lines, an ellipsis saying more follows.

const _image =
    'See ![a dot](data:image/png;base64,'
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwAD'
    'hgGAWjR9awAAAABJRU5ErkJggg==) here';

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
  });
}
