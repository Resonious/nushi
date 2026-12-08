part of 'write.dart';

// The blocks a selection touches, written one after another.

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

extension on _Writer {
  /// The blocks of [nodes] the selection touches, a blank line between
  /// two; inline nodes among them as one block.
  String flow(List<md.Node> nodes) {
    final out = <String>[];
    final run = <md.Node>[];
    void endRun() {
      if (run.isEmpty) return;
      final s = inline([...run]);
      if (s.isNotEmpty) out.add(s);
      run.clear();
    }

    for (final n in nodes) {
      if (!_isBlock(n)) {
        run.add(n);
        continue;
      }
      endRun();
      if (!touches(body.extentOf(n))) continue;
      final s = block(n as md.Element);
      if (s.isNotEmpty) out.add(s);
    }
    endRun();
    return out.join('\n\n');
  }

  /// One block the selection touches.
  String block(md.Element e) => switch (e.tag) {
    'p' ||
    'h1' ||
    'h2' ||
    'h3' ||
    'h4' ||
    'h5' ||
    'h6' => inline(e.children ?? const []),
    _ => flow(e.children ?? const []),
  };
}
