part of 'write.dart';

// The blocks a selection touches, written one after another: paragraphs,
// headings, lists, quotes, rules and footnotes. Each block's markers
// follow the one rule; a list item's, also when the selection takes its
// bullet or crosses into another item, and then every touched item has
// its own.

/// builder.dart's block tags: the rest of a parse is inline.
const _blockTags = {
  'p',
  'h1',
  'h2',
  'h3',
  'h4',
  'h5',
  'h6',
  'li',
  'blockquote',
  'pre',
  'ol',
  'ul',
  'hr',
  'table',
  'thead',
  'tbody',
  'tr',
  'section',
};

bool _isBlock(md.Node n) => n is md.Element && _blockTags.contains(n.tag);

/// A line that starts a list item.
final _itemStart = RegExp(r'^(?:[-*+]|\d{1,9}[.)])(?: |$)');

extension on _Writer {
  /// The blocks of [nodes] the selection touches, a blank line between
  /// two, or a newline when [tight] (a tight list item's); inline nodes
  /// among them as one block.
  String flow(List<md.Node> nodes, {bool tight = false}) {
    final out = <String>[];
    final run = <md.Node>[];
    md.Element? last;
    void endRun() {
      if (run.isEmpty) return;
      final s = inline([...run]);
      if (s.isNotEmpty) out.add(s);
      run.clear();
      last = null;
    }

    for (final n in nodes) {
      if (!_isBlock(n)) {
        run.add(n);
        continue;
      }
      endRun();
      final e = n as md.Element;
      if (!touches(body.extentOf(e))) continue;
      var s = block(e);
      if (s.isEmpty) continue;
      // Two lists of a kind one after the other would be read as one: the
      // second takes the other marker (`*` for `-`, `)` for `.`), which
      // starts a new list in CommonMark and shows as one everywhere,
      // Nushi too, where an HTML comment would show as text.
      if (last case final l?
          when l.tag == e.tag &&
              (e.tag == 'ul' || e.tag == 'ol') &&
              _itemStart.hasMatch(out.last) &&
              _itemStart.hasMatch(s)) {
        s = _otherMarkers(s, out.last);
      }
      out.add(s);
      last = e;
    }
    endRun();
    return out.join(tight ? '\n' : '\n\n');
  }

  /// One block the selection touches.
  String block(md.Element e) => switch (e.tag) {
    'p' => inline(e.children ?? const []),
    'h1' || 'h2' || 'h3' || 'h4' || 'h5' || 'h6' => _heading(e),
    'blockquote' => _quote(e),
    'ul' || 'ol' => _list(e),
    'hr' => '---',
    'pre' => _codeBlock(e),
    'table' => _table(e),
    _ => flow(e.children ?? const []),
  };

  String _heading(md.Element e) {
    final children = e.children ?? const <md.Node>[];
    Extent? text;
    for (final c in children) {
      if (c is md.Element && c.tag == headingMarkTag) continue;
      text = join(text, body.extentOf(c));
    }
    final content = inline(children);
    if (inside(text)) return content;
    return '${'#' * int.parse(e.tag.substring(1))} $content';
  }

  String _quote(md.Element e) {
    final content = flow(e.children ?? const []);
    if (inside(body.extentOf(e))) return content;
    return _prefixed(content, '> ', '> ');
  }

  String _list(md.Element list) {
    final items = [
      for (final li in list.children ?? const <md.Node>[])
        if (li is md.Element &&
            (touches(body.extentOf(li)) || touches(body.glyphOf(li))))
          li,
    ];
    final loose = (list.children ?? const <md.Node>[]).any(
      (li) =>
          li is md.Element &&
          (li.children ?? const <md.Node>[]).any(
            (c) => c is md.Element && c.tag == 'p',
          ),
    );
    final out = <String>[];
    // An item whose own text isn't taken writes only its nested list, at
    // column 0. A numbered one there runs on into this list's next items,
    // which Markdown then numbers from the nested list's start: they take
    // the other delimiter (`)` for `.`) to start a list of their own.
    String? clamped;
    var after = false;
    for (final li in items) {
      var s = _item(li, list, loose: loose);
      if (s.isEmpty) continue;
      if (list.tag == 'ol' && markedItems.contains(li)) {
        if (clamped != null && (after || _itemStart.hasMatch(s))) {
          s = _otherMarkers(s, clamped);
          after = true;
        }
      } else if (list.tag == 'ol') {
        clamped = _lastItemLine(s);
      }
      out.add(s);
    }
    return out.join(loose ? '\n\n' : '\n');
  }

  String _item(md.Element li, md.Element list, {required bool loose}) {
    final content = flow(li.children ?? const [], tight: !loose);
    if (!markedItems.contains(li)) return content;
    final first = li.children?.firstOrNull;
    final task = first is md.Element && first.attributes['type'] == 'checkbox'
        ? first.attributes.containsKey('checked')
              ? '[x] '
              : '[ ] '
        : null;
    final String marker;
    final int indent;
    final label = body.parentOf(list)?.tag == 'section'
        ? Uri.decodeComponent(
            (li.attributes['id'] ?? '').replaceFirst('fn-', ''),
          )
        : null;
    // A footnote's definition shows only beside its reference: without
    // one in the copy it is written as it showed, a numbered item.
    if (label != null && _referenced(label)) {
      marker = '[^$label]: ';
      indent = 4;
    } else if (list.tag == 'ol') {
      final glyph = body.glyphOf(li)!;
      marker = '${body.text.substring(glyph.start, glyph.end - 1)}. ';
      indent = marker.length;
    } else {
      marker = '- ${task ?? ''}';
      indent = 2;
    }
    return _prefixed(content, marker, ' ' * indent).trimRight();
  }

  /// Whether the selection takes a reference to footnote [label].
  bool _referenced(String label) {
    var found = false;
    void visit(md.Node n) {
      if (found || n is! md.Element) return;
      if (n.tag == 'sup' &&
          n.attributes['class'] == 'footnote-ref' &&
          _footnoteLabel(n) == label &&
          touches(body.extentOf(n))) {
        found = true;
        return;
      }
      n.children?.forEach(visit);
    }

    body.nodes.forEach(visit);
    return found;
  }

  /// The items whose markers are written: every touched one once the
  /// selection takes a bullet, touches two items, or reaches out of the
  /// one it touches; else none.
  Set<md.Element> findMarkedItems() {
    final touched = <md.Element>{};
    var glyph = false;
    void visit(md.Node n) {
      if (n is! md.Element) return;
      if (n.tag == 'li') {
        Extent? own;
        for (final c in n.children ?? const <md.Node>[]) {
          if (c is md.Element && (c.tag == 'ul' || c.tag == 'ol')) continue;
          own = join(own, body.extentOf(c));
        }
        final takesGlyph = touches(body.glyphOf(n));
        glyph = glyph || takesGlyph;
        if (takesGlyph || touches(own)) touched.add(n);
      }
      n.children?.forEach(visit);
    }

    body.nodes.forEach(visit);
    final listed =
        glyph ||
        touched.length > 1 ||
        touched.length == 1 && !inside(body.extentOf(touched.single));
    return listed ? touched : const {};
  }
}

/// [list], written, with the other markers than [before]'s at its top
/// level: an item's line starts at column 0, its other lines indented.
String _otherMarkers(String list, String before) {
  final dash = before.startsWith('-');
  final dot = RegExp(r'^\d+\.').hasMatch(before);
  return list
      .split('\n')
      .map(
        (line) => line
            .replaceFirstMapped(
              RegExp(r'^([-*])(?= |$)'),
              (m) => dash ? '*' : '-',
            )
            .replaceFirstMapped(
              RegExp(r'^(\d+)[.)](?= |$)'),
              (m) => '${m[1]}${dot ? ')' : '.'}',
            ),
      )
      .join('\n');
}

/// The last numbered item's line at column 0 of [written], or null when
/// it ends in none.
String? _lastItemLine(String written) {
  final line = written
      .split('\n')
      .lastWhere(_itemStart.hasMatch, orElse: () => '');
  return line.startsWith(RegExp(r'\d')) ? line : null;
}

/// [text] with [first] before its first line and [rest] before each
/// other line that isn't blank (a blank one gets [rest] trimmed).
String _prefixed(String text, String first, String rest) {
  final lines = text.split('\n');
  return [
    for (final (i, line) in lines.indexed)
      if (i == 0)
        '$first$line'
      else if (line.isEmpty)
        rest.trimRight()
      else
        '$rest$line',
  ].join('\n');
}
