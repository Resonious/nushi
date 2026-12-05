import 'dart:typed_data';

/// Spans of one line: (start, length, styleId) triples in UTF-16 units of
/// the line's model text, sorted, non-overlapping (diff_view's encoding).
/// styleId indexes the theme's span styles; an id past the list is plain.
typedef LineSpans = Uint32List;

/// A highlighter, built inside the document's worker by a
/// [SyntaxFactory] (B.7.1).
abstract interface class SyntaxEngine {
  /// Spans of every line of [lines] from a cold start at the first one.
  /// The only call v1 makes (B.7.2), whatever the engine.
  List<LineSpans?> highlightLines(List<String> lines);

  /// The largest document, in UTF-16 units, this engine takes in one
  /// whole-document call; null for no limit. Above it only view windows
  /// run.
  int? get wholePassLimit;
}

/// Builds the engine for [language] (the controller's language id). A
/// top-level or static function, so an isolate can call it; compared by
/// identity when the syntax is set again, and sent to the worker in
/// `DocSettings` (A.11.2).
typedef SyntaxFactory = SyntaxEngine Function(String language);
