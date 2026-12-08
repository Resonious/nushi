import 'package:flutter_test/flutter_test.dart';
import 'package:nushi/composer/replies.dart';
import 'package:nushi/composer/reply_cards.dart';
import 'package:nushi/flutter_ui.dart';
import 'package:nushi/markdown/mermaid.dart';

import 'fake_daemon.dart' show loadFonts;
import 'harness.dart';

// A reply's quote: shown whole as Markdown, but with no picture or
// diagram drawn in it.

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
}
