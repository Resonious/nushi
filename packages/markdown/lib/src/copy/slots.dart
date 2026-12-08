import 'package:markdown/markdown.dart' as md;
import 'package:markdown_view/src/copy/markers.dart';
import 'package:markdown_view/src/streaming_markdown.dart';
import 'package:markdown_view/src/tags.dart';

part 'slot_walk.dart';

// A body's parse read as flutter_markdown_plus 1.0.12 draws it
// (`MarkdownBuilder`, builder.dart): what each laid-out paragraph will
// show, in order, each character tied to the node it came from, and where
// a thing that isn't prose sits. The builder's rules are followed one for
// one, its state too (the last tag visited strips a text's leading
// spaces); the fidelity canary (`copy_canary_test.dart`) fails when an
// upgrade changes them. A copy as Markdown matches a body's paragraphs to
// these slots ([matchSlots]) to find where a selection starts and ends in
// the parse.

/// The placeholder a paragraph's text holds for each widget in it.
const placeholder = '\u{FFFC}';

/// What one laid-out thing of a body shows, in the order they're laid out.
sealed class Slot {
  /// The text it shows; [placeholder] for each widget in the line, and a
  /// link that may be a chip as its text.
  String get shown;
}

/// A list item's bullet (`•`) or number (`3.`), a paragraph of its own.
final class BulletSlot extends Slot {
  /// [item]'s bullet, showing [shown].
  new(this.shown, this.item);

  @override
  final String shown;

  /// The list item (`li`).
  final md.Element item;
}

/// A task item's box, `☐` or `☑` (StreamingMarkdown's checkbox builder).
final class BoxSlot extends Slot {
  /// [item]'s box, ticked when [checked].
  new({required this.checked, required this.item});

  /// The task is done.
  final bool checked;

  /// The list item (`li`).
  final md.Element item;

  @override
  String get shown => checked ? '☑' : '☐';
}

/// One paragraph of inline content: the merged text of a block's line (a
/// paragraph's, a heading's, an item's, a cell's) up to anything that
/// isn't text.
final class RunSlot extends Slot {
  /// A run of [segments] in [block].
  new(this.segments, this.block);

  /// What it is made of, in order.
  final List<Segment> segments;

  /// The block it is the inline content of (`p`, `h2`, `li`, `td`, …).
  final md.Element? block;

  @override
  String get shown => segments.map((s) => s.shown).join();
}

/// Something not prose laid out on its own: a code block, an image. It
/// is drawn under a [MarkdownAtom] of its [element].
final class AtomSlot extends Slot {
  /// The atom of [element].
  new(this.element);

  /// The element of the parse.
  final md.Element element;

  @override
  String get shown => '';
}

/// A rule (`hr`): nothing laid out that can be selected, but a place a
/// selection crosses.
final class RuleSlot extends Slot {
  /// The rule [element].
  new(this.element);

  /// The `hr` of the parse.
  final md.Element element;

  @override
  String get shown => '';
}

/// A part of a [RunSlot].
sealed class Segment {
  /// What it shows in the run.
  String get shown;
}

/// Text from [node]: a text node's, or an element's whole text where the
/// builder draws that (a link's or a fresh run's, a footnote's number).
final class TextSegment extends Segment {
  /// [shown] from [node], each character at its offset in [from].
  new(this.node, this.shown, this.from);

  /// The node it comes from.
  final md.Node node;

  @override
  final String shown;

  /// Each shown character's offset in the node's text: a soft line break
  /// shows as a space, leading spaces go.
  final List<int> from;
}

/// Widgets in the line drawing [element]: [count] placeholders, each
/// under a [MarkdownAtom] of it (a file link's pieces, a heading's mark,
/// the caret).
final class AtomSegment extends Segment {
  /// [count] widgets of [element].
  new(this.element, this.count);

  /// The element of the parse.
  final md.Element element;

  /// How many widgets draw it.
  final int count;

  @override
  String get shown => placeholder * count;
}

/// A link built by the link builder: one widget under a [MarkdownAtom]
/// (a chip) or its [text], as the app decides when it builds it.
final class ChipSegment extends Segment {
  /// The link [element], showing [text] when it isn't a chip.
  new(this.element, this.text);

  /// The link (`a`).
  final md.Element element;

  /// Its text, as drawn when not a chip.
  final String text;

  @override
  String get shown => text;
}

/// [data] parsed with [config], as its body lays it out.
List<Slot> slotsOf(String data, MarkdownConfig config) =>
    slotsIn(config.parse(data), config);

/// [nodes], [config]'s parse of a body, as the body lays it out.
List<Slot> slotsIn(List<md.Node> nodes, MarkdownConfig config) =>
    _Slots(config).build(nodes);

/// Whether [drawn], an atom's element, is [parsed] of another parse of
/// the same text: the same tag, attributes and text; an image as its
/// builder got it ([imageAtomOf]).
bool sameAtom(md.Element drawn, md.Element parsed) {
  final p = parsed.tag == 'img' ? imageAtomOf(parsed) : parsed;
  if (p == null || drawn.tag != p.tag) return false;
  final a = drawn.attributes;
  final b = p.attributes;
  return a.length == b.length &&
      a.entries.every((e) => b[e.key] == e.value) &&
      drawn.textContent == p.textContent;
}
