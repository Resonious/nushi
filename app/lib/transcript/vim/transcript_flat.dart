import 'package:flutter/widgets.dart' show CharacterRange, PlaceholderSpan;

/// A place in the transcript's text as a press reads it: an entry's index
/// in the column and an offset in its [FlatText].
typedef Spot = ({int entry, int offset});

/// The transcript's entries' texts by index, as motions read them.
abstract interface class Texts {
  /// How many entries there are.
  int get length;

  /// Entry [i]'s text, flattened.
  FlatText flat(int i);
}

/// An entry's selectable text, flattened: its parts' texts (one a
/// paragraph) in reading order with a line break between two. Offsets in
/// [text] are where the transcript's cursor stands; the arithmetic here
/// is on text alone, so it holds on wrapped and right-to-left lines.
///
/// A logical line runs from one line break to the next: a paragraph, a
/// list item, a table cell or one code line. A stop is a place the cursor
/// may stand: a grapheme's start that isn't a line's break, or an empty
/// line's.
class FlatText {
  new(List<String> parts) : text = parts.join('\n'), starts = _starts(parts);

  final String text;

  /// Where each part starts in [text].
  final List<int> starts;

  int get length => text.length;

  bool get isEmpty => text.isEmpty;

  /// The part [offset] is in; a separator between two parts counts as
  /// the first's, as its line's end.
  int partOf(int offset) {
    var lo = 0;
    var hi = starts.length - 1;
    while (lo < hi) {
      final mid = (lo + hi + 1) >> 1;
      if (starts[mid] <= offset) {
        lo = mid;
      } else {
        hi = mid - 1;
      }
    }
    return lo;
  }

  /// Where part [i] ends in [text] (its separator, or the text's end).
  int partEnd(int i) => i + 1 < starts.length ? starts[i + 1] - 1 : length;

  /// The next grapheme's start after the one at [offset], or [length].
  int after(int offset) {
    if (offset >= length) return length;
    final r = CharacterRange.at(text, offset)..moveNext();
    return r.stringBeforeLength + r.current.length;
  }

  /// The grapheme before the one at [offset]: its start, or -1 at 0.
  int before(int offset) {
    if (offset <= 0) return -1;
    final r = CharacterRange.at(text, offset)..moveBack();
    return r.stringBeforeLength;
  }

  /// [offset] moved back to its grapheme's start.
  int graphemeStart(int offset) => offset >= length
      ? length
      : CharacterRange.at(text, offset).stringBeforeLength;

  /// The grapheme at [offset], empty at the end.
  String graphemeAt(int offset) => offset >= length
      ? ''
      : (CharacterRange.at(text, offset)..moveNext()).current;

  /// Whether [offset] is a line's break (a part's end or a line break in
  /// its text).
  bool isBreak(int offset) =>
      offset < length && text.codeUnitAt(offset) == 0x0A;

  /// The start of [offset]'s logical line.
  int lineStart(int offset) {
    if (offset <= 0) return 0;
    return text.lastIndexOf('\n', offset - 1) + 1;
  }

  /// The end of [offset]'s logical line: its break, or [length].
  int lineEnd(int offset) {
    final i = text.indexOf('\n', offset.clamp(0, length));
    return i < 0 ? length : i;
  }

  /// Whether [offset]'s line is empty.
  bool emptyLine(int offset) => lineStart(offset) == lineEnd(offset);

  /// The stop at or before [offset]: on its grapheme's start, and off a
  /// line's break back to the line's last character, unless the line is
  /// empty. -1 with no text.
  int stop(int offset) {
    if (isEmpty) return -1;
    final at = graphemeStart(offset.clamp(0, length - 1));
    if (!isBreak(at) || emptyLine(at)) return at;
    return before(at);
  }

  /// The last stop.
  int get lastStop => stop(length - 1);

  /// The blocks `{` `}` and `ip` go by: each part, a list's marker (a
  /// part of one to three characters, none a letter) joined to the part
  /// after it. Each is its first offset and its end (exclusive).
  List<(int, int)> get blocks {
    final out = <(int, int)>[];
    int? from;
    for (var i = 0; i < starts.length; i++) {
      from ??= starts[i];
      final end = partEnd(i);
      final last = i == starts.length - 1;
      if (last || !_marker.hasMatch(text.substring(starts[i], end))) {
        out.add((from, end));
        from = null;
      }
    }
    return out;
  }

  /// The block [offset] is in, by its index in [blocks].
  int blockOf(int offset) {
    final all = blocks;
    for (var i = 0; i < all.length; i++) {
      if (offset < all[i].$2 || i == all.length - 1) return i;
    }
    return 0;
  }

  /// The Vim word class of the grapheme at [offset] (see [WordClass]);
  /// with [big], as Vim's `W`, `B`, `E` and `iW` read it, where a word
  /// is any run of what isn't blank: [WordClass.blank] or
  /// [WordClass.word].
  WordClass classAt(int offset, {bool big = false}) {
    final c = wordClass(graphemeAt(offset));
    return big && c != WordClass.blank ? WordClass.word : c;
  }

  static List<int> _starts(List<String> parts) {
    final starts = <int>[];
    var at = 0;
    for (final p in parts) {
      starts.add(at);
      at += p.length + 1;
    }
    return starts;
  }
}

/// What a list's marker is: as `selectionLines` has it.
final _marker = RegExp(r'^\s*[^\p{L}\s]{1,3}\s*$', unicode: true);

/// The kinds of character Vim's `w`, `b` and `e` tell words apart by: a
/// word is a run of one class but [blank]. Letters, digits, marks and `_`
/// are [word]; other symbols [punctuation]; a widget span's chip one of
/// its own; emoji and flags theirs; and, as in Vim, Han, Hiragana and
/// Katakana each a class of their own, so a Japanese sentence breaks
/// where its script changes.
enum WordClass {
  blank,
  punctuation,
  word,
  chip,
  emoji,
  han,
  hiragana,
  katakana,
}

final _blank = RegExp(r'^\s');
final _han = RegExp(r'^\p{Script=Han}', unicode: true);
final _hiragana = RegExp(r'^\p{Script=Hiragana}', unicode: true);
final _katakana = RegExp('^[\\p{Script=Katakana}\u{30FC}]', unicode: true);
final _word = RegExp(r'^[\p{L}\p{N}\p{M}_]', unicode: true);

/// [grapheme]'s [WordClass]; an empty one (the text's end) is blank.
WordClass wordClass(String grapheme) {
  if (grapheme.isEmpty || _blank.hasMatch(grapheme)) return WordClass.blank;
  // A widget span (a file link's chip) is one character: one stop.
  if (grapheme.codeUnitAt(0) == PlaceholderSpan.placeholderCodeUnit) {
    return WordClass.chip;
  }
  if (_han.hasMatch(grapheme)) return WordClass.han;
  if (_hiragana.hasMatch(grapheme)) return WordClass.hiragana;
  if (_katakana.hasMatch(grapheme)) return WordClass.katakana;
  if (_word.hasMatch(grapheme)) return WordClass.word;
  if (_emoji(grapheme.runes.first)) return WordClass.emoji;
  return WordClass.punctuation;
}

/// Whether [rune] is in the blocks of emoji, pictographs and flags'
/// halves (Miscellaneous Symbols and Dingbats, and U+1F000 to U+1FAFF).
bool _emoji(int rune) =>
    (rune >= 0x1F000 && rune <= 0x1FAFF) || (rune >= 0x2600 && rune <= 0x27BF);
