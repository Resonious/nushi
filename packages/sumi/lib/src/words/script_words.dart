import 'package:characters/characters.dart';

import 'package:sumi/src/text/pos.dart';
import 'package:sumi/src/unicode/clusters.dart';
import 'package:sumi/src/unicode/tables.dart';
import 'package:sumi/src/words/word_breaker.dart';

/// The built-in rule: runs of one class over grapheme clusters (A.10).
///
/// Classes, by a cluster's first code point (the generated tables):
/// **word** (letters, numbers, marks and `_`, full-width alphanumerics
/// included, minus the CJK classes); **han** (Han script plus `々 〆 ヶ`);
/// **hiragana**; **katakana** (full and half width; `ー` U+30FC and `ｰ`
/// U+FF70 join the run before them); **space** (white space with U+3000);
/// **emoji** (each cluster alone); **punctuation** (everything else, a run
/// per class). A word is one run.
///
/// A prolonged sound mark joins a word, han, hiragana or katakana run
/// before it; at the text's start or after any other class it is
/// katakana. An emoji is a cluster whose first code point is a symbol
/// (general category So) from U+1F000 up, or any symbol followed by
/// U+FE0F in its cluster. ⌥-arrow stops treat every class but space and
/// punctuation as a word run.
final class ScriptWords implements WordBreaker {
  /// The rule.
  const new();

  @override
  CodeRange wordAt(String text, int column) {
    RangeError.checkValueInInterval(column, 0, text.length, 'column');
    if (text.isEmpty) return const CodeRange.collapsed(0);
    var start = previousClusterBoundary(text, column);
    if (start == text.length) {
      start = previousClusterBoundary(text, text.length - 1);
    }
    final end = _clusterEnd(text, start);
    final kind = _effectiveKind(text, start, end);
    return CodeRange(_runStart(text, start, kind), _runEnd(text, end, kind));
  }

  @override
  int? nextStop(String text, int column) {
    RangeError.checkValueInInterval(column, 0, text.length, 'column');
    var at = previousClusterBoundary(text, column);
    if (at >= text.length) return null;
    final range = CharacterRange.at(text, at);
    while (range.moveNext()) {
      final end = text.length - range.stringAfterLength;
      final kind = _effectiveKind(text, at, end);
      if (kind.isWord) return _runEnd(text, end, kind);
      at = end;
    }
    return text.length;
  }

  @override
  int? previousStop(String text, int column) {
    RangeError.checkValueInInterval(column, 0, text.length, 'column');
    var at = nextClusterBoundary(text, column);
    if (at <= 0) return null;
    final range = CharacterRange.at(text, at);
    while (range.moveBack()) {
      final start = range.stringBeforeLength;
      final kind = _effectiveKind(text, start, at);
      if (kind.isWord) return _runStart(text, start, kind);
      at = start;
    }
    return 0;
  }
}

/// A cluster's class; [prolonged] is `ー` or `ｰ` before it has joined a
/// run.
enum _Kind {
  word(isLetter: true),
  han(isLetter: true),
  hiragana(isLetter: true),
  katakana(isLetter: true),
  prolonged(isLetter: false),
  space(isLetter: false),
  emoji(isLetter: false),
  punctuation(isLetter: false);

  new({required this.isLetter});

  /// Whether a prolonged sound mark joins a run of this class.
  final bool isLetter;

  /// Whether an ⌥-arrow stops at a run of this class.
  bool get isWord => this != space && this != punctuation;
}

/// The end of the cluster that starts at [start].
int _clusterEnd(String text, int start) {
  final range = CharacterRange.at(text, start)..moveNext();
  return text.length - range.stringAfterLength;
}

/// The start of the run of [kind] holding the cluster at [from].
int _runStart(String text, int from, _Kind kind) {
  if (kind == _Kind.emoji) return from;
  final range = CharacterRange.at(text, from);
  var start = from;
  var end = from;
  // The start of the prolonged marks just before [start], or -1: they join
  // the run only once the cluster before them shows which run that is.
  var marks = -1;
  while (range.moveBack()) {
    final at = range.stringBeforeLength;
    final cluster = _kindOf(text, at, end);
    end = at;
    if (cluster == _Kind.prolonged) {
      marks = at;
      continue;
    }
    if (marks >= 0) {
      final joined = cluster.isLetter ? cluster : _Kind.katakana;
      if (joined != kind) return start;
      start = marks;
      marks = -1;
    }
    if (cluster != kind) return start;
    start = at;
  }
  return marks >= 0 && kind == _Kind.katakana ? marks : start;
}

/// The end of the run of [kind] whose last known cluster ends at [from].
int _runEnd(String text, int from, _Kind kind) {
  if (kind == _Kind.emoji) return from;
  final range = CharacterRange.at(text, from);
  var end = from;
  while (range.moveNext()) {
    final next = text.length - range.stringAfterLength;
    final cluster = _kindOf(text, end, next);
    final joins =
        cluster == kind || (cluster == _Kind.prolonged && kind.isLetter);
    if (!joins) break;
    end = next;
  }
  return end;
}

/// The class of the cluster `text[start, end)`, a prolonged sound mark
/// resolved by the run before it.
_Kind _effectiveKind(String text, int start, int end) {
  final kind = _kindOf(text, start, end);
  if (kind != _Kind.prolonged) return kind;
  final range = CharacterRange.at(text, start);
  var at = start;
  while (range.moveBack()) {
    final before = range.stringBeforeLength;
    final cluster = _kindOf(text, before, at);
    if (cluster != _Kind.prolonged) {
      return cluster.isLetter ? cluster : _Kind.katakana;
    }
    at = before;
  }
  return _Kind.katakana;
}

/// The class of the cluster `text[start, end)` by its first code point.
_Kind _kindOf(String text, int start, int end) {
  final cp = _codePointAt(text, start, end);
  if (cp == 0x30FC || cp == 0xFF70) return _Kind.prolonged;
  // 〆 is Common and ヶ Katakana in Scripts.txt; A.10 counts both as han.
  if (cp == 0x3006 || cp == 0x30F6) return _Kind.han;
  switch (scriptOf(cp)) {
    case scriptHan:
      return _Kind.han;
    case scriptHiragana:
      return _Kind.hiragana;
    case scriptKatakana:
      return _Kind.katakana;
  }
  if (cp == 0x5F) return _Kind.word;
  final category = generalCategoryOf(cp);
  if (category >= gcLu && category <= gcNo) return _Kind.word;
  if ((cp >= 0x09 && cp <= 0x0D) ||
      cp == 0x85 ||
      category == gcZs ||
      category == gcZl ||
      category == gcZp) {
    return _Kind.space;
  }
  if (category == gcSo &&
      (cp >= 0x1F000 || _holdsVariationSelector(text, start, end))) {
    return _Kind.emoji;
  }
  return _Kind.punctuation;
}

/// Whether `text[start, end)` holds U+FE0F, emoji presentation.
bool _holdsVariationSelector(String text, int start, int end) {
  for (var i = start; i < end; i++) {
    if (text.codeUnitAt(i) == 0xFE0F) return true;
  }
  return false;
}

/// The code point at [i], a lone surrogate as itself; a pair is read only
/// when its trail is before [end].
int _codePointAt(String text, int i, int end) {
  final lead = text.codeUnitAt(i);
  if (lead >= 0xD800 && lead <= 0xDBFF && i + 1 < end) {
    final trail = text.codeUnitAt(i + 1);
    if (trail >= 0xDC00 && trail <= 0xDFFF) {
      return 0x10000 + ((lead - 0xD800) << 10) + (trail - 0xDC00);
    }
  }
  return lead;
}
