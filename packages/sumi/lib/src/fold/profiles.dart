import 'package:meta/meta.dart';

/// Per-language lexing data for the fold scanner and the comment command
/// (A.8.2). A profile is data; [forLanguage] picks one by the app's
/// language id.
@immutable
final class LanguageProfile {
  /// A profile; every field has a default, which together make [generic].
  const new({
    this.lineComment,
    this.blockComment,
    this.quotes = '',
    this.multiLineStrings = const [],
    this.openers = '{[(',
    this.offSide = false,
    this.yamlSequences = false,
    this.hashComment = false,
    this.markdown = false,
  });

  /// The profile of the app's language id [id] (highlight.js keys, after
  /// the app's aliases, NU/app/lib/syntax_languages.dart:6-11): the table
  /// of A.8.2; [generic] for anything not listed or null.
  static LanguageProfile forLanguage(String? id) => throw UnimplementedError();

  /// Any other id, or null: indent and brackets only.
  static const LanguageProfile generic = LanguageProfile();

  /// The line comment token: '//', '#', '--'; null when none.
  final String? lineComment;

  /// The block comment pair and whether it nests; null when none.
  final ({String open, String close, bool nests})? blockComment;

  /// One-line string quotes, one character each.
  final String quotes;

  /// Strings that span lines; they fold as `block`.
  final List<({String open, String close, bool raw})> multiLineStrings;

  /// Brackets that fold.
  final String openers;

  /// Blank lines go to the block below.
  final bool offSide;

  /// `- ` counts one deeper.
  final bool yamlSequences;

  /// `#` starts a comment only at a word start.
  final bool hashComment;

  /// Headings, fences, lists.
  final bool markdown;
}
