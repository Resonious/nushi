part of 'write.dart';

// Code blocks and tables of a selection: a block's code bare when the
// selection is wholly inside it, fenced when it reaches out; a table's
// cells as their inline Markdown, a row's cells joined, or rows as a
// table.

extension on _Writer {
  /// A code block: the selected code exactly, or fenced with its info
  /// string when the selection reaches out of it (a block still streaming
  /// in is closed, heal's mark left out).
  String _codeBlock(md.Element pre) {
    final x = body.extentOf(pre)!;
    final code = body.text.substring(
      start > x.start ? start : x.start,
      end < x.end ? end : x.end,
    );
    if (inside(x)) return code;
    final fence = fenceFor(code);
    final info = _info(pre);
    if (code.isEmpty) return '$fence$info\n$fence';
    return '$fence$info\n$code${code.endsWith('\n') ? '' : '\n'}$fence';
  }

  /// A table: one cell's inline Markdown when the selection is inside it;
  /// the touched cells of one body row joined with ` | `; else the header,
  /// the delimiter row with the table's alignment and every touched row
  /// whole.
  String _table(md.Element table) {
    final rows = <(md.Element, bool)>[
      for (final part in table.children ?? const <md.Node>[])
        if (part is md.Element)
          for (final tr in part.children ?? const <md.Node>[])
            if (tr is md.Element) (tr, part.tag == 'thead'),
    ];
    List<md.Element> cells(md.Element tr) =>
        (tr.children ?? const <md.Node>[]).whereType<md.Element>().toList();
    final touched = [
      for (final r in rows)
        if (touches(body.extentOf(r.$1))) r,
    ];
    if (touched.isEmpty) return '';
    for (final (tr, _) in touched) {
      for (final cell in cells(tr)) {
        if (inside(body.extentOf(cell))) {
          return inline(cell.children ?? const []);
        }
      }
    }
    if (touched.length == 1 && !touched.single.$2) {
      return [
        for (final cell in cells(touched.single.$1))
          // A cell's own pipe told apart from the join's.
          if (touches(body.extentOf(cell)))
            inline(cell.children ?? const []).replaceAll('|', r'\|'),
      ].join(' | ');
    }
    String line(md.Element tr) {
      final written = [
        for (final cell in cells(tr))
          switch (body.extentOf(cell)) {
            final x? => inline(
              cell.children ?? const [],
              range: (x.start, x.end),
            ).replaceAll('|', r'\|'),
            null => '',
          },
      ];
      return '| ${written.join(' | ')} |';
    }

    final header = rows.firstWhere((r) => r.$2, orElse: () => rows.first).$1;
    final delimiter = [
      for (final cell in cells(header))
        switch (cell.attributes['align']) {
          'left' => ':---',
          'right' => '---:',
          'center' => ':---:',
          _ => '---',
        },
    ];
    return [
      line(header),
      '| ${delimiter.join(' | ')} |',
      for (final (tr, isHeader) in touched)
        if (!isHeader) line(tr),
    ].join('\n');
  }
}

/// A code block's info string: its language and the rest of its fence
/// line, heal's mark of a block still open left out.
String _info(md.Element pre) {
  final code = pre.children?.firstOrNull;
  final cls = code is md.Element ? code.attributes['class'] ?? '' : '';
  final language = cls.startsWith('language-')
      ? cls.substring('language-'.length)
      : '';
  return [language, pre.attributes['data-metadata'] ?? '']
      .map((s) => s.replaceAll(openMark, '').trim())
      .where((s) => s.isNotEmpty)
      .join(' ');
}
