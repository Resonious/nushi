part of 'streaming_markdown.dart';

/// What a Markdown body of [StreamingMarkdown] is parsed and built with,
/// beside its text: one record, so a body's widgets and a later parse of
/// the same text (a copy's) can't differ.
@immutable
class MarkdownConfig {
  /// A body's choices; the defaults are a finished body with none of the
  /// extras.
  const new({
    this.streaming = false,
    this.lineBreaks = false,
    this.files = const {},
    this.headingMarks = false,
    this.chips = false,
  });

  /// The body may be incomplete: the stream's marks (the caret, fresh
  /// runs) are parsed and drawn.
  final bool streaming;

  /// A single newline breaks the line ([StreamingMarkdown.lineBreaks]).
  final bool lineBreaks;

  /// The paths drawn as file links, as written; empty for none.
  final Set<String> files;

  /// Each heading starts with a mark ([StreamingMarkdown.headingMark]).
  final bool headingMarks;

  /// Every link is built through [StreamingMarkdown.linkBuilder], drawn as
  /// a chip or as plain linked text.
  final bool chips;

  /// Whether files are linked.
  bool get linking => files.isNotEmpty;

  /// The block syntaxes a body parses with, beside GitHub's.
  List<md.BlockSyntax> get blockSyntaxes => [
    const _HtmlAsText(),
    if (headingMarks) ...const [_MarkedHeader(), _MarkedSetextHeader()],
  ];

  /// The inline syntaxes a body parses with, beside GitHub's.
  List<md.InlineSyntax> get inlineSyntaxes => [
    _HtmlImageSyntax(),
    if (linking) _FilePathSyntax(files),
    if (streaming) ...streamSyntaxes,
  ];

  /// [data] parsed as a body parses it (flutter_markdown_plus's
  /// `MarkdownWidget`: GitHub's extensions, HTML not encoded).
  List<md.Node> parse(String data) => md.Document(
    blockSyntaxes: blockSyntaxes,
    inlineSyntaxes: inlineSyntaxes,
    extensionSet: md.ExtensionSet.gitHubFlavored,
    encodeHtml: false,
  ).parseLines(const LineSplitter().convert(data));

  @override
  bool operator ==(Object other) =>
      other is MarkdownConfig &&
      other.streaming == streaming &&
      other.lineBreaks == lineBreaks &&
      other.headingMarks == headingMarks &&
      other.chips == chips &&
      other.files.length == files.length &&
      other.files.containsAll(files);

  @override
  int get hashCode => Object.hash(
    streaming,
    lineBreaks,
    headingMarks,
    chips,
    Object.hashAllUnordered(files),
  );
}
