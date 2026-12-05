import 'package:flutter_test/flutter_test.dart';
import 'package:nushi/composer/draft.dart';
import 'package:nushi/flutter_ui.dart';
import 'package:nushi/gen/nushi/v1/nushi.pb.dart';
import 'package:nushi/motion/motion.dart';
import 'package:nushi/theme/theme.dart';
import 'package:nushi/transcript/cards.dart';
import 'package:nushi/transcript/questions/question_card.dart';

import 'harness.dart';

// An answered permission or question settles into its answered line: the
// height eases (the fluidity review's idea 4), on the same card's fill
// (ADR 0111: waiting is the card's mark and pill, not its box).

Item _permission(String status) => Item(
  id: 'p',
  kind: ItemKind.ITEM_KIND_PERMISSION,
  status: status,
  title: 'npm install csv-stringify@6',
  answer: status == 'pending' ? '' : 'y',
  options: [
    Option(id: 'y', name: 'Allow once'),
    Option(id: 'a', name: 'Always allow'),
    Option(id: 'n', name: 'Reject'),
  ],
);

Item _question(String status) => Item(
  id: 'q',
  kind: ItemKind.ITEM_KIND_QUESTION,
  status: status,
  text: 'Which format?',
  fields: [
    Field(
      id: 'f',
      title: 'Format',
      description: 'Which format?',
      type: FieldType.FIELD_TYPE_CHOICE,
      options: [
        Option(id: 'csv', name: 'CSV'),
        Option(id: 'tsv', name: 'TSV'),
      ],
      values: status == 'answered' ? ['csv'] : const [],
    ),
  ],
);

// In a scroll, as in a transcript: the card takes its own height.
Widget _card(Item item) => themed(
  SingleChildScrollView(
    child: Align(
      alignment: Alignment.topLeft,
      child: SizedBox(
        width: 560,
        child: item.kind == ItemKind.ITEM_KIND_PERMISSION
            ? PermissionCard(item, onAnswer: (_) async {})
            : QuestionCard(
                item,
                agent: 'Claude',
                draft: QuestionDraft(),
                onAnswer: (_) async {},
              ),
      ),
    ),
  ),
);

/// The card's box: its fill, and whether anything outlines it.
(Color?, BoxBorder?) _box(WidgetTester tester, Finder card) {
  final box = tester
      .widgetList<Container>(
        find.descendant(of: card, matching: find.byType(Container)),
      )
      .map((c) => c.decoration)
      .whereType<BoxDecoration>()
      .first;
  return (box.color, box.border);
}

void main() {
  for (final (name, pending, answered, type) in [
    (
      'permission',
      _permission('pending'),
      _permission('answered'),
      PermissionCard,
    ),
    ('question', _question('pending'), _question('answered'), QuestionCard),
  ]) {
    testWidgets('an answered $name settles: its height eases, on the '
        'card’s fill', (tester) async {
      await tester.pumpWidget(_card(pending));
      await tester.pumpAndSettle();
      final card = find.byType(type);
      final tall = tester.getSize(card).height;
      expect(_box(tester, card), (Tokens.dark.raised, null));
      expect(find.text('Needs you'), findsOneWidget);

      await tester.pumpWidget(_card(answered));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 90));
      final mid = tester.getSize(card).height;
      await tester.pumpAndSettle();
      final short = tester.getSize(card).height;
      expect(short, lessThan(tall));
      expect(mid, inExclusiveRange(short, tall));
      expect(_box(tester, card), (Tokens.dark.raised, null));
      expect(find.text('Needs you'), findsNothing);
    });

    testWidgets('with Reduce Motion an answered $name changes at once', (
      tester,
    ) async {
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(reduceMotion: true);
      addTearDown(
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );
      await tester.pumpWidget(_card(pending));
      await tester.pumpAndSettle();
      final card = find.byType(type);
      await tester.pumpWidget(_card(answered));
      await tester.pump();
      final at = tester.getSize(card).height;
      expect(find.text('Needs you'), findsNothing);
      await tester.pump(Motion.standard);
      expect(tester.getSize(card).height, at);
    });
  }
}
