import 'dart:convert';
import 'dart:math';

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
import 'package:markdown/markdown.dart' as md;
import 'package:markdown_view/flutter_ui.dart';
import 'package:markdown_view/src/blocks.dart';
import 'package:markdown_view/src/copy/markers.dart';
import 'package:markdown_view/src/heal.dart';
import 'package:markdown_view/src/nested_fences.dart';
import 'package:markdown_view/src/stream_marks.dart';
import 'package:markdown_view/src/tags.dart';
import 'package:markdown_view/src/text_marks.dart';

part 'code_block.dart';
part 'file_link.dart';
part 'heading_mark.dart';
part 'html_images.dart';
part 'markdown_config.dart';

/// The colors and fonts of [StreamingMarkdown].
@immutable
class MarkdownStyle {
  /// The style with each of its colors and fonts.
  const new({
    required this.body,
    required this.code,
    required this.codeBackground,
    required this.codeRadius,
    required this.border,
    required this.muted,
    required this.link,
    required this.highlight,
    this.inlineCode,
    this.inlineCodeColor,
    this.quote,
    this.languageName,
  });

  /// Paragraph text.
  final TextStyle body;

  /// Code, inline and in blocks.
  final TextStyle code;

  /// Behind code blocks.
  final Color codeBackground;

  /// A code block's corners.
  final double codeRadius;

  /// Behind inline code: a tint, since a paragraph paints its selection
  /// under the text and an opaque background would hide it. Null takes the
  /// body's color, faintly.
  final Color? inlineCode;

  /// Inline code's text; null leaves it in [code]'s color.
  final Color? inlineCodeColor;

  /// A hairline: under a code block's bar, between a table's rows, and a
  /// rule.
  final Color border;

  /// Behind a quote: a tint, as [inlineCode] is, so it shows on whatever
  /// the text sits on. Null takes the body's color, faintly.
  final Color? quote;

  /// Quotes, a code block's language label and its copy button.
  final Color muted;

  /// Links.
  final Color link;

  /// A code block's code in its language, highlighted over the code's
  /// [TextStyle]; null leaves it plain (a language it doesn't know). Code
  /// blocks are kept by this function, so give the same one while the
  /// colors are the same.
  final TextSpan? Function(String language, String code, TextStyle style)
  highlight;

  /// A code block's language as its label shows it ("Ruby" for `rb`);
  /// null shows the fence's tag as written.
  final String Function(String language)? languageName;
}

/// Markdown that may still be streaming in: healed before it is parsed (see
/// [heal]), with highlighted code blocks that scroll sideways. Images are
/// what [imageBuilder] makes of them, or else their alt text: nothing is
/// fetched on its own; an HTML `<img>` is one too. Raw HTML otherwise shows
/// as the text it is. Put it in a
/// [SelectionArea] to select text.
///
/// While it streams, only its last block is parsed again as text comes:
/// the blocks before it ([lastBoundary]) are kept as they were parsed, in
/// pieces, each parsed once, as the cut moves on.
class StreamingMarkdown extends StatefulWidget {
  /// Markdown for [text], drawn in [style].
  const new(
    this.text, {
    required this.style,
    super.key,
    this.onTapLink,
    this.imageBuilder,
    this.streaming = true,
    this.lineBreaks = false,
    this.codeBlock,
    this.files,
    this.onTapFile,
    this.fresh = const [],
    this.caret,
    this.headingMark,
    this.linkBuilder,
  });

  /// The markdown so far.
  final String text;

  /// Its colors and fonts.
  final MarkdownStyle style;

  /// Whether [text] may still be incomplete, so it is healed first.
  final bool streaming;

  /// Whether a single newline breaks the line, as typed, rather than
  /// joining the lines into one paragraph.
  final bool lineBreaks;

  /// Runs when a link is clicked, with its destination and its text.
  final void Function(String href, String text)? onTapLink;

  /// Builds an image from its URL and alt text.
  final Widget Function(Uri uri, String? alt)? imageBuilder;

  /// Draws a fenced code block of its own, by its language (a diagram), or
  /// gives null for the usual [CodeBlockView]. `open` while the block is
  /// still streaming in (its closing fence not come yet).
  final Widget? Function(String language, String code, {required bool open})?
  codeBlock;

  /// Paths of files to make links of, once [text] has finished streaming:
  /// each as written, in inline code or plain text, to what [onTapFile]
  /// gets. Written elsewhere (in a word, a path or a URL) it stays text.
  final Map<String, String>? files;

  /// Runs when one of [files] is clicked, with its path.
  final void Function(String path)? onTapFile;

  /// While streaming, text just revealed, drawn faded in its paragraph
  /// where that's safe ([markFresh]); elsewhere it just shows.
  final List<FreshRun> fresh;

  /// While streaming, drawn where the text ends, in its line and taking no
  /// room, when the text ends in a line of prose ([caretFits]).
  final Widget? caret;

  /// Draws a link in the line, once [text] has finished streaming: given
  /// its destination, its text and the link's style where it is, a widget
  /// (a chip), or null for a link as any. Given, every link of the text is
  /// built through it, and those it leaves are plain linked text.
  final Widget? Function(
    BuildContext context,
    String href,
    String text,
    TextStyle style,
  )?
  linkBuilder;

  /// Draws a mark at the start of each heading ([HeadingMarkBuilder]), once
  /// [text] has finished streaming.
  final HeadingMarkBuilder? headingMark;

  @override
  State<StreamingMarkdown> createState() => _StreamingMarkdownState();
}

class _StreamingMarkdownState extends State<StreamingMarkdown> {
  // While streaming: the finished blocks so far, in the pieces they were
  // cut in, and the text they make.
  final _pieces = <String>[];
  String _head = '';

  /// Moves the cut on to the last finished block, if it moved; back to
  /// none when the text isn't the same up to it (another message).
  void _cut(String text) {
    if (!text.startsWith(_head)) {
      _pieces.clear();
      _head = '';
    }
    if (hasReferences(text)) {
      // A link anywhere may refer to it: the whole is parsed as one.
      _pieces.clear();
      _head = '';
      return;
    }
    final at = lastBoundary(text, from: _head.length);
    if (at == null) return;
    _pieces.add(text.substring(_head.length, at));
    _head = text.substring(0, at);
  }

  // The text with its nested blocks' fences lengthened ([widenedFences]),
  // found once for each text, and where they grew.
  String? _given;
  bool _givenStreaming = false;
  String _text = '';
  List<(int, int)> _shifts = const [];

  String _nested(String text, {required bool streaming}) {
    if (!identical(text, _given) && text != _given ||
        streaming != _givenStreaming) {
      _given = text;
      _givenStreaming = streaming;
      final (nested, shifts) = widen(
        text,
        widenedFences(text, streaming: streaming),
      );
      _text = nested;
      _shifts = shifts;
    }
    return _text;
  }

  @override
  Widget build(BuildContext context) {
    final w = widget;
    final text = _nested(w.text, streaming: w.streaming);
    if (!w.streaming) {
      _pieces.clear();
      _head = '';
      return _body(text, MarkdownSourceKind.whole);
    }
    _cut(text);
    if (_pieces.isEmpty) return _body(_last(text, 0), MarkdownSourceKind.tail);
    final gap = SizedBox(height: (w.style.body.fontSize ?? 14) * 0.75);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final (i, piece) in _pieces.indexed) ...[
          if (i > 0) gap,
          KeyedSubtree(
            key: ValueKey(i),
            child: _body(piece, MarkdownSourceKind.piece),
          ),
        ],
        gap,
        KeyedSubtree(
          key: const ValueKey('last'),
          child: _body(
            _last(text.substring(_head.length), _head.length),
            MarkdownSourceKind.tail,
          ),
        ),
      ],
    );
  }

  /// The open block, [tail] (from [at] in the text), healed, with its
  /// fresh runs and caret marked.
  String _last(String tail, int at) {
    final w = widget;
    final fresh = _shifts.isEmpty
        ? w.fresh
        : [
            for (final r in w.fresh)
              (
                start: shifted(r.start, _shifts),
                end: shifted(r.end, _shifts),
                opacity: r.opacity,
              ),
          ];
    final healed = heal(markFresh(tail, at, fresh), markOpen: true);
    return w.caret != null && caretFits(healed, openMark)
        ? withCaret(healed)
        : healed;
  }

  /// What a body is built with: files, heading marks and chips only once
  /// the text has finished streaming.
  MarkdownConfig _config({required bool streaming}) {
    final w = widget;
    final files = streaming || w.onTapFile == null ? null : w.files;
    return MarkdownConfig(
      streaming: streaming,
      lineBreaks: w.lineBreaks,
      files: files == null ? const {} : files.keys.toSet(),
      headingMarks: !streaming && w.headingMark != null,
      chips: !streaming && w.linkBuilder != null,
    );
  }

  /// [data] as one Markdown body, [kind] of the message: parsed again only
  /// when it, or the style sheet, changes. Marked with what it was built
  /// from ([MarkdownSource]).
  Widget _body(String data, MarkdownSourceKind kind) {
    final c = _config(streaming: kind != MarkdownSourceKind.whole);
    return MarkdownSource(
      data: data,
      config: c,
      kind: kind,
      child: _markdownBody(data, c),
    );
  }

  /// The body of [data], built as [c] says.
  Widget _markdownBody(String data, MarkdownConfig c) {
    final w = widget;
    final s = w.style;
    final body = s.body;
    final heading = body.copyWith(fontWeight: FontWeight.w600);
    final size = body.fontSize ?? 14;
    final onTapLink = w.onTapLink;
    final imageBuilder = w.imageBuilder;
    final faint = (body.color ?? s.muted).withValues(alpha: 0.07);
    return MarkdownBody(
      // The body parses again only for new text or a new style sheet:
      // other links (files', or links drawn on their own), another body.
      key: c.linking || c.chips ? ValueKey(c) : null,
      data: data,
      softLineBreak: c.lineBreaks,
      blockSyntaxes: c.blockSyntaxes,
      inlineSyntaxes: c.inlineSyntaxes,
      builders: {
        'pre': _CodeBlockBuilder(s, w.codeBlock),
        _HtmlImageSyntax.tag: _HtmlImageBuilder(
          (uri, alt) =>
              imageBuilder?.call(uri, alt) ??
              Text(
                '[image: ${alt ?? uri}]',
                style: body.copyWith(color: s.muted),
              ),
        ),
        if (c.streaming) ...streamBuilders(w.caret),
        if (c.linking) ...{
          'code': _FileLinkBuilder(w.files!, w.onTapFile!),
          _FilePathSyntax.tag: _FileLinkBuilder(w.files!, w.onTapFile!),
        },
        if (c.headingMarks)
          _HeadingMark.markTag: _HeadingMarkBuilder(w.headingMark!),
        if (c.chips) 'a': _LinkBuilder(w.linkBuilder!, onTapLink),
      },
      // A task list's box ("- [x]"), as text so it lines up with the item.
      checkboxBuilder: (checked) => Padding(
        padding: const EdgeInsets.only(right: 6),
        child: Text(checked ? '☑' : '☐', style: body.copyWith(color: s.muted)),
      ),
      onTapLink: (text, href, _) {
        if (href != null) onTapLink?.call(href, text);
      },
      // Its own run in the line, not merged into the line's text: what
      // shows of an image is never matched as prose. Words a builder
      // shows it as take the body's muted style, as the line's text did.
      imageBuilder: (uri, title, alt) => MarkdownAtom(
        imageAtom(uri, title, alt),
        child: DefaultTextStyle.merge(
          style: body.copyWith(color: s.muted),
          child: imageBuilder?.call(uri, alt) ?? Text('[image: ${alt ?? uri}]'),
        ),
      ),
      styleSheet: MarkdownStyleSheet(
        p: body,
        a: body.copyWith(color: s.link, decoration: TextDecoration.underline),
        em: const TextStyle(fontStyle: FontStyle.italic),
        // Bolder than the body, also when the body is semibold.
        strong: TextStyle(
          fontWeight: (body.fontWeight ?? FontWeight.normal).value >= 600
              ? FontWeight.w800
              : FontWeight.w600,
        ),
        del: const TextStyle(decoration: TextDecoration.lineThrough),
        code: s.code.copyWith(
          color: s.inlineCodeColor,
          fontSize: size * 0.92,
          backgroundColor: s.inlineCode ?? faint,
        ),
        h1: heading.copyWith(fontSize: size * 1.45),
        h2: heading.copyWith(fontSize: size * 1.25),
        h3: heading.copyWith(fontSize: size * 1.1),
        h4: heading,
        h5: heading,
        h6: heading,
        h1Padding: const EdgeInsets.only(top: 6),
        h2Padding: const EdgeInsets.only(top: 6),
        h3Padding: const EdgeInsets.only(top: 4),
        blockSpacing: size * 0.75,
        listIndent: size * 1.6,
        listBullet: body,
        blockquote: body.copyWith(color: s.muted),
        // A quote is set in on a soft fill, no bar down its side; a code
        // block is its fill alone; a table has hairlines between its rows.
        blockquotePadding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
        blockquoteDecoration: BoxDecoration(
          color: s.quote ?? faint,
          borderRadius: BorderRadius.circular(s.codeRadius),
        ),
        codeblockDecoration: BoxDecoration(
          color: s.codeBackground,
          borderRadius: BorderRadius.circular(s.codeRadius),
        ),
        tableHead: const TextStyle(fontWeight: FontWeight.w600),
        tableBody: body,
        tableBorder: TableBorder(horizontalInside: BorderSide(color: s.border)),
        tableColumnWidth: const ContentFlexColumnWidth(),
        tableCellsPadding: const EdgeInsets.symmetric(
          horizontal: 8,
          vertical: 4,
        ),
        // A tint: as with inline code, nothing opaque between a find's
        // marks and the text; the body's own, so a colored inline code's
        // doesn't color the table.
        tableHeadCellsDecoration: BoxDecoration(color: faint),
        horizontalRuleDecoration: BoxDecoration(
          border: Border(top: BorderSide(color: s.border)),
        ),
      ),
    );
  }
}

/// A link drawn by [StreamingMarkdown.linkBuilder], or as linked text in
/// its place: with a builder for links, the Markdown body draws none of
/// its own.
class _LinkBuilder extends MarkdownElementBuilder {
  new(this.build, this.onTap);

  final Widget? Function(BuildContext, String, String, TextStyle) build;
  final void Function(String href, String text)? onTap;

  @override
  Widget? visitElementAfterWithContext(
    BuildContext context,
    md.Element element,
    TextStyle? preferredStyle,
    TextStyle? parentStyle,
  ) {
    final href = element.attributes['href'] ?? '';
    final text = element.textContent;
    final style = (parentStyle ?? const TextStyle()).merge(preferredStyle);
    final built = build(context, href, text, style);
    if (built != null) {
      return Text.rich(
        TextSpan(
          children: [
            WidgetSpan(
              alignment: PlaceholderAlignment.middle,
              child: MarkdownAtom(element, child: built),
            ),
          ],
        ),
      );
    }
    return Text.rich(
      TextSpan(
        text: text,
        style: style,
        recognizer: TapGestureRecognizer()
          ..onTap = () => onTap?.call(href, text),
      ),
    );
  }
}

/// An HTML block (a line that starts with a tag, such as
/// `<persisted-output>`, through the next blank line) as a paragraph of
/// its lines, as written: the default makes it a bare text node, which
/// draws nothing.
class _HtmlAsText extends md.HtmlBlockSyntax {
  /// The one way it sizes columns.
  const new();

  @override
  md.Node parse(md.BlockParser parser) {
    final lines = parseChildLines(parser)
        .map((l) => l.content.trimRight())
        .toList();
    while (lines.isNotEmpty && lines.last.isEmpty) {
      lines.removeLast();
    }
    if (lines.any(_imgTag.hasMatch)) return _htmlImageBlock(lines);
    return md.Element('p', [
      for (final (i, line) in lines.indexed) ...[
        if (i > 0) md.Element.empty('br'),
        md.Text(line),
      ],
    ]);
  }
}

/// A table's column given a share of the table's room by its content:
/// its flex is its widest cell's natural width (48 to 480 points), so a
/// table fits the width it has, a column of short cells stays narrow and
/// long cells wrap (CSS's fixed layout, by content) instead of pushing
/// the table wider than its room. A column is never narrower than its
/// longest word ([wordRoom] at most), whatever its share: beside three
/// columns of sentences a column of names got so little that each name
/// broke every two letters.
class ContentFlexColumnWidth extends TableColumnWidth {
  /// The one way it sizes columns.
  const new();

  /// The most a column keeps for its longest word; a longer one (a URL, a
  /// path) breaks where it must.
  static const wordRoom = 180.0;

  double _word(Iterable<RenderBox> cells) {
    var widest = 0.0;
    for (final c in cells) {
      widest = max(widest, c.getMinIntrinsicWidth(double.infinity));
    }
    return min(widest, wordRoom);
  }

  @override
  double minIntrinsicWidth(Iterable<RenderBox> cells, double containerWidth) =>
      _word(cells);

  @override
  double maxIntrinsicWidth(Iterable<RenderBox> cells, double containerWidth) =>
      _word(cells);

  @override
  double flex(Iterable<RenderBox> cells) {
    var widest = 0.0;
    for (final c in cells) {
      widest = max(widest, c.getMaxIntrinsicWidth(double.infinity));
    }
    return widest.clamp(48, 480);
  }
}
