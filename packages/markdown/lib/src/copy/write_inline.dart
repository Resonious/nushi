part of 'write.dart';

// A block's inline content written back: code, emphasis, strike, links,
// chips, file links, images, hard breaks and footnote references, with
// the text between escaped as little as its parse allows.

/// One inline content being written: its Markdown, and the text it means
/// to show, to check the Markdown against.
class _Out {
  final written = StringBuffer();
  final shown = StringBuffer();

  /// The next text starts a line.
  bool lineStart = true;

  void markup(String s) {
    written.write(s);
    if (s.isNotEmpty) lineStart = false;
  }
}

extension on _Writer {
  /// [nodes], inline, as Markdown: the part of them from [range] (the
  /// selection's when null), each construct with its markers unless the
  /// selection is wholly inside it. Escaped at the lowest level whose
  /// parse shows the same text again; failing all, the text as shown.
  String inline(List<md.Node> nodes, {(int, int)? range}) {
    final r = range ?? (start, end);
    String? plain;
    for (var level = 1; level <= maxEscapeLevel; level++) {
      final out = _Out();
      for (final n in nodes) {
        _node(n, out, level, r);
      }
      final markdown = out.written.toString().trim();
      final shown = out.shown.toString();
      plain ??= shown.trim();
      if (_showsAs(markdown, shown)) return markdown;
    }
    return plain!;
  }

  void _node(md.Node n, _Out out, int level, (int, int) r) {
    final x = body.extentOf(n);
    if (x == null || !_within(x, r)) return;
    if (n is md.Text) {
      _text(n, out, level, r);
      return;
    }
    final e = n as md.Element;
    final segment = body.atomSegmentOf(e);
    switch (e.tag) {
      case headingMarkTag || caretTag || 'input':
        return;
      case 'a' when e.attributes['class'] == 'footnote-backref':
        return;
      case 'br':
        out
          ..markup('\\\n')
          ..shown.write('\n')
          ..lineStart = true;
      case 'sup' when e.attributes['class'] == 'footnote-ref':
        final label = _footnoteLabel(e);
        out
          ..markup('[^$label]')
          ..shown.write('[^$label]');
      case freshTag:
        _text(e, out, level, r);
      case 'img' || htmlImageTag:
        out.markup(_image(e));
      case 'code' || filePathTag when segment is AtomSegment:
        _fileLink(e, out, level);
      case 'code':
        _code(e, out, r);
      case 'em' || 'strong' || 'del':
        final mark = switch (e.tag) {
          'em' => '*',
          'strong' => '**',
          _ => '~~',
        };
        final marked = !inside(x);
        if (marked) out.markup(mark);
        for (final c in e.children ?? const <md.Node>[]) {
          _node(c, out, level, r);
        }
        if (marked) out.markup(mark);
      case 'a':
        _link(e, out, level, r, segment);
      default:
        for (final c in e.children ?? const <md.Node>[]) {
          _node(c, out, level, r);
        }
    }
  }

  /// The part of [node]'s shown text in [r], as its node has it (a soft
  /// break as its newline).
  String _raw(md.Node node, (int, int) r) {
    final (segment, at) = body.segmentOf(node)!;
    final (a, b) = r;
    final p = (a > at ? a : at) - at;
    final end = at + segment.shown.length;
    final q = (b < end ? b : end) - at;
    if (p >= q) return '';
    final text = node is md.Text ? node.text : node.textContent;
    return text.substring(segment.from[p], segment.from[q - 1] + 1);
  }

  void _text(md.Node node, _Out out, int level, (int, int) r) {
    final raw = _raw(node, r);
    if (raw.isEmpty) return;
    var written = escapeText(raw, level, lineStart: out.lineStart);
    // A body drawn with its newlines as breaks (a typed message): each is
    // a hard break, or anywhere else the lines would run together.
    if (body.config.lineBreaks) written = written.replaceAll('\n', '\\\n');
    out
      ..written.write(written)
      ..shown.write(raw)
      ..lineStart = raw.endsWith('\n');
  }

  /// Inline code: its selected code, bare when the selection is wholly
  /// inside it.
  void _code(md.Element e, _Out out, (int, int) r) {
    final code = [
      for (final c in e.children ?? const <md.Node>[])
        if (body.segmentOf(c) != null) _raw(c, r),
    ].join();
    out
      ..markup(inside(body.extentOf(e)) ? code : codeSpan(code))
      ..shown.write(code);
  }

  /// A linked file: its path, in a code span when it was one and the
  /// selection reaches out of it.
  void _fileLink(md.Element e, _Out out, int level) {
    final path = e.textContent;
    final alone = inside(body.extentOf(e));
    if (e.tag == 'code' && !alone) {
      out.markup(codeSpan(path));
    } else if (alone) {
      out.markup(path);
    } else {
      out
        ..written.write(escapeText(path, level, lineStart: out.lineStart))
        ..lineStart = false;
    }
    out.shown.write(path);
  }

  void _link(
    md.Element e,
    _Out out,
    int level,
    (int, int) r,
    Segment? segment,
  ) {
    final x = body.extentOf(e)!;
    final href = e.attributes['href'] ?? '';
    // A chip selected alone is its address.
    if (segment is ChipSegment &&
        isChip(e) &&
        start == x.start &&
        end == x.end) {
      out
        ..markup(href)
        ..shown.write(href);
      return;
    }
    final inner = _Out()..lineStart = out.lineStart;
    if (segment is ChipSegment) {
      // Built whole by the link builder: its text, as plain text.
      final (a, b) = r;
      final from = (a > x.start ? a : x.start) - x.start;
      final to = (b < x.end ? b : x.end) - x.start;
      final text = segment.text.substring(from, to);
      inner
        ..written.write(escapeText(text, level, lineStart: inner.lineStart))
        ..shown.write(text);
    } else {
      for (final c in e.children ?? const <md.Node>[]) {
        _node(c, inner, level, r);
      }
    }
    final text = inner.shown.toString();
    out.shown.write(text);
    if (inside(x)) {
      out
        ..written.write(inner.written)
        ..lineStart = inner.lineStart;
    } else if (text == href && _bareUrl.hasMatch(href)) {
      out.markup(href);
    } else {
      out.markup('[${inner.written}](${_destination(e)})');
    }
  }
}

/// Whether [written], parsed, shows [shown]: the same characters,
/// whitespace aside (how it breaks lines is the writer's choice).
bool _showsAs(String written, String shown) {
  final again = SlotText.of(written, const MarkdownConfig()).text;
  return _squeezed(again) == _squeezed(shown);
}

String _squeezed(String s) =>
    s.replaceAll(placeholder, '').replaceAll(_spaces, ' ').trim();

final _spaces = RegExp(r'\s+');

final _bareUrl = RegExp(r'^(?:https?|ftp)://[^\s<>]+$');

/// [code] in a code span: a run of backticks one longer than any inside,
/// with a space inside each end when it would otherwise be lost or join
/// the run.
String codeSpan(String code) {
  var longest = 0;
  for (final m in RegExp('`+').allMatches(code)) {
    if (m[0]!.length > longest) longest = m[0]!.length;
  }
  final fence = '`' * (longest + 1);
  final pad =
      code.startsWith('`') ||
      code.endsWith('`') ||
      code.length > 1 &&
          code.startsWith(' ') &&
          code.endsWith(' ') &&
          code.trim().isNotEmpty;
  return pad ? '$fence $code $fence' : '$fence$code$fence';
}

/// A link's address and title, as written after its text.
String _destination(md.Element e) {
  final href = e.attributes['href'] ?? '';
  final title = e.attributes['title'];
  final dest = href.isEmpty || href.contains(RegExp(r'[\s()<>]'))
      ? '<${href.replaceAll('<', r'\<').replaceAll('>', r'\>')}>'
      : href;
  return title == null || title.isEmpty
      ? dest
      : '$dest "${title.replaceAll('"', r'\"')}"';
}

/// An image, Markdown's or HTML's, as Markdown.
String _image(md.Element e) {
  final alt = (e.attributes['alt'] ?? '').replaceAllMapped(
    RegExp(r'[\[\]\\]'),
    (m) => '\\${m[0]}',
  );
  final src = e.attributes['src'] ?? '';
  final title = e.tag == 'img' ? e.attributes['title'] : null;
  final link = md.Element.empty('a')
    ..attributes['href'] = src
    ..attributes['title'] = title ?? '';
  return '![$alt](${_destination(link)})';
}

/// A footnote reference's label, from its link to `#fn-label`.
String _footnoteLabel(md.Element sup) {
  final a = sup.children?.whereType<md.Element>().firstOrNull;
  final href = a?.attributes['href'] ?? '';
  return Uri.decodeComponent(href.replaceFirst('#fn-', ''));
}
