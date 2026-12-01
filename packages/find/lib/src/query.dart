part of '../find.dart';

/// How a [Query] matches. Nothing to choose yet: match case, whole word
/// and a regular expression would come here, so the code that makes a
/// query doesn't change when they do.
@immutable
final class FindOptions {
  /// The one way there is: as typed, case aside.
  const new();

  @override
  bool operator ==(Object other) => other is FindOptions;

  @override
  int get hashCode => (FindOptions).hashCode;
}

/// What a find looks for, made once for each text typed. It finds the
/// text as typed, case aside: Unicode's simple case folding, as Dart's
/// regular expressions do it (the Greek sigma's three forms are one
/// letter, the Kelvin sign is a k, the dotted capital I only itself), the
/// rule the daemon's `internal/textfind` and the terminal's find keep too;
/// `internal/textfind/testdata/fold_vectors.json` holds the cases both
/// sides test.
@immutable
final class Query {
  /// [typed] as found with [options].
  new(this.typed, {this.options = const FindOptions()})
    : _pattern = typed.isEmpty
          ? null
          : RegExp(RegExp.escape(typed), caseSensitive: false, unicode: true);

  /// The text as typed.
  final String typed;

  /// How it matches.
  final FindOptions options;

  final RegExp? _pattern;

  /// Whether there is nothing to find: an empty query has no hits.
  bool get isEmpty => _pattern == null;

  /// Where the query is in [text], one after another, never overlapping:
  /// each hit's start and end in UTF-16 code units, as [String]'s offsets
  /// are. The text is neither copied nor lowered: the regular expression
  /// folds case as it reads.
  Iterable<(int, int)> hitsIn(String text) {
    final pattern = _pattern;
    if (pattern == null || text.isEmpty) return const [];
    return pattern.allMatches(text).map((m) => (m.start, m.end));
  }

  @override
  bool operator ==(Object other) =>
      other is Query && other.typed == typed && other.options == options;

  @override
  int get hashCode => Object.hash(typed, options);

  @override
  String toString() => 'Query($typed)';
}
