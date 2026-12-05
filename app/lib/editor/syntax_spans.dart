import 'package:nushi/editor/syntax.dart';
import 'package:sumi/core.dart';

/// The largest text, in UTF-16 units, the code view highlights in one
/// whole-document call: re_highlight 0.0.3 slows down quadratically past
/// it (O29). Larger files get the view's windows only. Null once the
/// linear fix is in the build.
const int syntaxWholePassLimit = 200000;

/// The code view's highlighter for [language] (the code view's
/// `SyntaxFactory`; `sourceLanguage` picks the language): today's engine
/// and every grammar of `syntax_languages.dart`, with diff_view's capture
/// ids (`Capture.index`), so a file's colours are the ones the source
/// view and the diffs give it. Built in the document's worker, where it
/// runs on that isolate's highlighter.
SyntaxEngine nushiSyntax(String language) => _NushiSyntax(language);

/// A whole-text engine: each call highlights the lines given joined by
/// newlines in one cold start, as `highlightSides` highlights a file.
final class _NushiSyntax implements SyntaxEngine {
  const new(this._language);

  final String _language;

  @override
  LineTokenizer? get lineTokenizer => null;

  @override
  int? get wholePassLimit => syntaxWholePassLimit;

  @override
  List<LineSpans?> highlightLines(List<String> lines) =>
      textLineSpans(_language, lines.join('\n'));
}
