part of 'slots.dart';

// builder.dart's _kBlockTags, `pre` among them (also StreamingMarkdown's
// one block builder).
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

// After these, a text's leading spaces go (builder.dart's trimText).
const _stripAfter = {'ul', 'ol', 'li', 'p', 'br'};

final _softBreak = RegExp(r' ?\n *');

class _Block {
  new(this.element);

  final md.Element? element;
  final slots = <Slot>[];
  int nextListIndex = 0;

  String? get tag => element?.tag;
}

/// One inline element's widgets so far: text (merged later) or a widget
/// on its own.
class _Inline {
  final pieces = <Object>[]; // List<Segment> (a Text widget) or _Box
}

/// A widget that isn't text: an atom, or nothing to match (an image whose
/// address doesn't parse draws an empty box).
class _Box {
  new(this.atom);

  final AtomSlot? atom;
}

/// The builder's walk, making slots where it makes widgets.
class _Slots implements md.NodeVisitor {
  new(this.config);

  final MarkdownConfig config;
  final _blocks = <_Block>[];
  final _tables = <List<Slot>>[];
  final _inlines = <_Inline>[];
  final _lists = <String>[];
  String? _lastTag;

  List<Slot> build(List<md.Node> nodes) {
    _blocks.add(_Block(null));
    for (final n in nodes) {
      n.accept(this);
    }
    _flush();
    return _blocks.single.slots;
  }

  /// Whether the body has a builder of its own for [tag].
  bool _built(String? tag) => switch (tag) {
    'pre' || htmlImageTag => true,
    caretTag || freshTag => config.streaming,
    'code' || filePathTag => config.linking,
    headingMarkTag => config.headingMarks,
    'a' => config.chips,
    _ => false,
  };

  @override
  bool visitElementBefore(md.Element element) {
    final tag = element.tag;
    _lastTag = tag;
    if (_blockTags.contains(tag)) {
      _flush();
      final block = _Block(element);
      if (tag == 'ul' || tag == 'ol') {
        _lists.add(tag);
        if (element.attributes['start'] case final start?) {
          block.nextListIndex = int.parse(start) - 1;
        }
      } else if (tag == 'table') {
        _tables.add([]);
      }
      _blocks.add(block);
      return true;
    }
    // A link with no text and no alt text draws nothing at all.
    if (tag == 'a' && !_built('a') && _extractText(element) == null) {
      return false;
    }
    _parentInline();
    if (tag == 'td' && (element.children?.isEmpty ?? false)) {
      element.children!.add(md.Text(''));
    }
    _inlines.add(_Inline());
    return true;
  }

  @override
  void visitText(md.Text text) {
    final block = _blocks.last.tag;
    if (block == null) return;
    _parentInline();
    // A builder's own block (a code block) shows no text of the parse's.
    if (!_built(block)) _inlines.last.pieces.add(<Segment>[_trimmed(text)]);
    _lastTag = null;
  }

  @override
  void visitElementAfter(md.Element element) {
    final tag = element.tag;
    if (_blockTags.contains(tag)) {
      _flush();
      final current = _blocks.removeLast();
      var slots = switch (tag) {
        'pre' => <Slot>[AtomSlot(element)],
        'hr' => <Slot>[RuleSlot(element)],
        _ => current.slots,
      };
      if (tag == 'ul' || tag == 'ol') {
        _lists.removeLast();
      } else if (tag == 'li' && _lists.isNotEmpty) {
        final children = element.children!;
        if (children.isEmpty) children.add(md.Text(''));
        final first = children.first;
        final mark =
            first is md.Element && first.attributes['type'] == 'checkbox'
            ? BoxSlot(
                checked: first.attributes.containsKey('checked'),
                item: element,
              )
            : BulletSlot(
                _lists.last == 'ul'
                    ? '•'
                    : '${_blocks.last.nextListIndex + 1}.',
                element,
              );
        slots = [mark, ...slots];
      } else if (tag == 'table') {
        slots = _tables.removeLast();
      }
      _addBlockChild(slots);
    } else {
      final current = _inlines.removeLast();
      final parent = _inlines.last;
      if (_built(tag)) {
        if (_builtPiece(element) case final piece?) {
          current.pieces
            ..clear()
            ..add(piece);
        }
      } else if (tag == 'img') {
        final drawn = imageAtomOf(element) != null;
        current.pieces.add(_Box(drawn ? AtomSlot(element) : null));
      } else if (tag == 'br') {
        current.pieces.add(<Segment>[
          TextSegment(element, '\n', const [0]),
        ]);
      } else if (tag == 'th' || tag == 'td') {
        _tables.last.addAll(_merge(current.pieces, element));
      } else if (tag == 'sup' && current.pieces.lastOrNull is List<Segment>) {
        // Drawn again as the footnote's whole text.
        current.pieces
          ..removeLast()
          ..add(<Segment>[_whole(element)]);
      }
      parent.pieces.addAll(current.pieces);
    }
    _lastTag = tag;
  }

  /// What one of StreamingMarkdown's inline builders draws of [e]: a Text
  /// (segments) or a widget ([_Box]); null where it leaves the default.
  Object? _builtPiece(md.Element e) {
    switch (e.tag) {
      case htmlImageTag:
        return _Box(AtomSlot(e));
      case caretTag || headingMarkTag:
        return <Segment>[AtomSegment(e, 1)];
      case freshTag:
        return <Segment>[_whole(e)];
      case 'a':
        return <Segment>[ChipSegment(e, e.textContent)];
      case 'code' || filePathTag:
        final text = e.textContent;
        if (!config.files.contains(text.trim())) return null;
        return <Segment>[AtomSegment(e, filePieces(text).length)];
    }
    return null;
  }

  /// [e]'s whole text, as drawn without the builder's trimming.
  TextSegment _whole(md.Element e) {
    final text = e.textContent;
    return TextSegment(e, text, [for (var i = 0; i < text.length; i++) i]);
  }

  /// [t] as the builder shows it: leading spaces gone after some tags,
  /// soft line breaks as spaces unless the body keeps them.
  TextSegment _trimmed(md.Text t) {
    final text = t.text;
    var start = 0;
    if (_stripAfter.contains(_lastTag)) {
      while (start < text.length && text.codeUnitAt(start) == 0x20) {
        start++;
      }
    }
    final out = StringBuffer();
    final from = <int>[];
    void keep(int a, int b) {
      out.write(text.substring(a, b));
      for (var i = a; i < b; i++) {
        from.add(i);
      }
    }

    if (config.lineBreaks) {
      keep(start, text.length);
    } else {
      var at = start;
      for (final m in _softBreak.allMatches(text, start)) {
        keep(at, m.start);
        out.write(' ');
        from.add(text.indexOf('\n', m.start));
        at = m.end;
      }
      keep(at, text.length);
    }
    return TextSegment(t, out.toString(), from);
  }

  void _parentInline() {
    if (_inlines.isEmpty) _inlines.add(_Inline());
  }

  void _addBlockChild(List<Slot> slots) {
    _blocks.last
      ..slots.addAll(slots)
      ..nextListIndex += 1;
  }

  /// The inline content so far as the block's line (the builder's
  /// anonymous block).
  void _flush() {
    if (_inlines.isEmpty) return;
    final pieces = _inlines.first.pieces;
    if (pieces.isNotEmpty) {
      _addBlockChild(_merge(pieces, _blocks.last.element));
    }
    _inlines.clear();
  }

  /// [pieces] laid out in a line's Wrap: neighbouring texts merged into
  /// one paragraph, each widget on its own.
  List<Slot> _merge(List<Object> pieces, md.Element? block) {
    final out = <Slot>[];
    List<Segment>? run;
    for (final p in pieces) {
      if (p is List<Segment>) {
        (run ??= []).addAll(p);
        continue;
      }
      if (run != null) out.add(RunSlot(run, block));
      run = null;
      if ((p as _Box).atom case final atom?) out.add(atom);
    }
    if (run != null) out.add(RunSlot(run, block));
    return out;
  }
}

/// builder.dart's extractTextFromElement: null only for an element with
/// no children, some attributes and no alt text.
String? _extractText(md.Node e) =>
    e is md.Element && (e.children?.isNotEmpty ?? false)
    ? e.children!.map((c) => c is md.Text ? c.text : _extractText(c)).join()
    : (e is md.Element && e.attributes.isNotEmpty ? e.attributes['alt'] : '');
