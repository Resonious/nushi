import 'package:flutter_test/flutter_test.dart';
import 'package:markdown_view/markdown_view.dart';
import 'package:markdown_view/src/copy/slot_text.dart';
import 'package:markdown_view/src/copy/write.dart';

// The table test of a copy as Markdown: each row is a rule of the design
// (`copy-markdown/design_v2.md`'s section 4) with a source, a selection
// and the Markdown it copies.

/// One rule's row: a `source` drawn with a `config`, the selection written
/// as `[[` and `]]` around the selected part of a stretch of the body's
/// laid-out text (`SlotText.text`: slots end to end, a newline between
/// two, a space after a bullet or a box, a newline before the first and
/// after the last), and the `markdown` copied.
typedef CopyRow = ({
  String rule,
  String source,
  String selection,
  String markdown,
  MarkdownConfig config,
  bool chips,
  bool roundTrip,
});

/// A row of the table (see [CopyRow]). [chips] draws every link as a
/// chip. [roundTrip] off for a row whose copy shows other words than
/// were selected (a chip's address, a footnote's label).
CopyRow row(
  String rule,
  String source,
  String selection,
  String markdown, {
  MarkdownConfig config = const MarkdownConfig(),
  bool chips = false,
  bool roundTrip = true,
}) => (
  rule: rule,
  source: source,
  selection: selection,
  markdown: markdown,
  config: config,
  chips: chips,
  roundTrip: roundTrip,
);

/// What [r] copies.
String copy(CopyRow r) {
  final body = SlotText.of(r.source, r.config);
  final bare = r.selection.replaceAll('[[', '').replaceAll(']]', '');
  final at = body.text.indexOf(bare);
  expect(at, isNot(-1), reason: '"$bare" not in ${body.text}');
  expect(
    body.text.indexOf(bare, at + 1),
    -1,
    reason: '"$bare" twice in ${body.text}',
  );
  final start = at + r.selection.indexOf('[[');
  final end = at + r.selection.indexOf(']]') - 2;
  return markdownOf(body, start, end, chip: r.chips ? (_) => true : null);
}

/// The words a text shows, bullets, numbers, boxes and widgets aside.
List<String> _words(String shown) => [
  for (final w in shown.replaceAll('\u{FFFC}', '').split(RegExp(r'[\s|]+')))
    if (w.isNotEmpty && !RegExp(r'^(?:[•☐☑]|\d+\.)$').hasMatch(w)) w,
];

/// Runs [rows] as tests: each copies its Markdown, and that Markdown,
/// parsed again, shows the selected words in order.
void testRows(List<CopyRow> rows) {
  for (final r in rows) {
    test('${r.rule}: ${r.selection.replaceAll('\n', r'\n')}', () {
      final got = copy(r);
      expect(got, r.markdown);
      if (!r.roundTrip) return;
      final selected = RegExp(r'\[\[([\s\S]*)\]\]')
          .firstMatch(r.selection)![1]!;
      final shown = SlotText.of(got, r.config).text;
      expect(
        _words(shown).join(' '),
        contains(_words(selected).join(' ')),
        reason: 'the copy shows other words than were selected',
      );
    });
  }
}
