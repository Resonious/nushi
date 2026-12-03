import 'package:sumi/src/text/pos.dart';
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
final class ScriptWords implements WordBreaker {
  /// The rule.
  const new();

  @override
  CodeRange wordAt(String text, int column) => throw UnimplementedError();

  @override
  int? nextStop(String text, int column) => throw UnimplementedError();

  @override
  int? previousStop(String text, int column) => throw UnimplementedError();
}
