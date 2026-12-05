import 'dart:math';
import 'dart:ui' show BoxHeightStyle;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:nushi/transcript/fold_marks.dart';
import 'package:nushi/transcript/vim/transcript_flat.dart';

/// One selectable paragraph of an entry and where its text starts in the
/// entry's [FlatText].
typedef TextPart = ({RenderParagraph paragraph, int start, int length});

/// An entry's selectable paragraphs (those whose text joins the
/// transcript's selection: what the mouse can select, the cursor can
/// reach) and their text flattened.
class EntryText {
  new _(this.parts, this.flat, this.folds);

  /// Walks [entry]'s render tree in reading order, calling [visit] for
  /// each render object it looks at. Text under
  /// `SelectionContainer.disabled` has no registrar and drops out; a
  /// paragraph's own children (a widget span's chip) are not walked, the
  /// chip being one character of it. What a fold shows only open or
  /// only closed drops out while it doesn't ([RenderFoldMark.shows]),
  /// though it stays laid out as it folds away.
  factory read(RenderObject entry, void Function() visit) {
    final parts = <TextPart>[];
    final texts = <String>[];
    final folds = <List<RenderFoldMark>>[];
    var marks = const <RenderFoldMark>[];
    var at = 0;
    void walk(RenderObject o) {
      visit();
      if (o is RenderFoldMark && o.active) {
        if (!o.shows) return;
        final around = marks;
        marks = [...around, o];
        o.visitChildren(walk);
        marks = around;
        return;
      }
      if (o is RenderParagraph) {
        if (o.registrar == null || !o.attached || !o.hasSize) return;
        final all = o.text.toPlainText(includeSemanticsLabels: false);
        final text = all.substring(0, _shown(o, all));
        if (text.isEmpty) return;
        parts.add((paragraph: o, start: at, length: text.length));
        texts.add(text);
        folds.add(marks);
        at += text.length + 1;
        return;
      }
      if (o is RenderOffstage && o.offstage) return;
      o.visitChildren(walk);
    }

    walk(entry);
    return EntryText._(parts, FlatText(texts), folds);
  }

  final List<TextPart> parts;
  final FlatText flat;

  /// The fold marks around each part, outermost first (`fold_marks.dart`).
  final List<List<RenderFoldMark>> folds;

  /// The paragraph [offset] is in and the offset in its own text.
  (RenderParagraph, int) local(int offset) {
    final p = parts[flat.partOf(offset)];
    return (p.paragraph, min(offset - p.start, p.length));
  }

  /// The offset in [flat] of [local] in part [i]'s paragraph.
  int offsetIn(int i, int local) =>
      parts[i].start + local.clamp(0, parts[i].length);

  /// The character at [offset], in its paragraph's own coordinates: its
  /// glyph's box (a chip's whole box), or a caret's at a line's end.
  Rect localGlyph(int offset) {
    final (p, at) = local(offset);
    final text = flat.text;
    if (offset < text.length && !flat.isBreak(offset)) {
      final end = at + flat.graphemeAt(offset).length;
      // The line's full height, as the cursor is drawn and `j` steps.
      final boxes = p.getBoxesForSelection(
        TextSelection(baseOffset: at, extentOffset: end),
        boxHeightStyle: BoxHeightStyle.max,
      );
      if (boxes.isNotEmpty) return boxes.first.toRect();
    }
    final position = TextPosition(offset: at);
    final caret = p.getOffsetForCaret(position, Rect.zero);
    final height = p.getFullHeightForCaret(position);
    return Rect.fromLTWH(caret.dx, caret.dy, 0, height);
  }

  /// [localGlyph] in global coordinates.
  Rect glyph(int offset) {
    final (p, _) = local(offset);
    return MatrixUtils.transformRect(
      p.getTransformTo(null),
      localGlyph(offset),
    );
  }

  /// Part [i]'s shown box in global coordinates.
  Rect partBox(int i) {
    final p = parts[i].paragraph;
    return MatrixUtils.transformRect(
      p.getTransformTo(null),
      Offset.zero & p.size,
    );
  }

  /// The offset in [flat] nearest [global] in part [i]: the character
  /// whose box holds it, else the nearest on the line it's level with.
  /// A point past a wrapped line's end takes that line's last character,
  /// not the next line's first.
  int offsetAt(int i, Offset global) {
    final p = parts[i].paragraph;
    final pos = p.getPositionForOffset(p.globalToLocal(global));
    var at = pos.offset.clamp(0, parts[i].length);
    if (pos.affinity == TextAffinity.upstream && at > 0) at--;
    return offsetIn(i, at);
  }

  /// How much of [p]'s [text] shows: all of it, unless the paragraph is
  /// cut by its line limit, where the characters past the last one with a
  /// box are left out.
  static int _shown(RenderParagraph p, String text) {
    if (!p.didExceedMaxLines) return text.length;
    // The last line's start, then the first character on or after it
    // with no box: those after it on that line sit under the ellipsis,
    // and the lines after it aren't laid out.
    var lo = p.getPositionForOffset(Offset(0, p.size.height - 1)).offset;
    var hi = text.length;
    bool drawn(int o) => p
        .getBoxesForSelection(TextSelection(baseOffset: o, extentOffset: o + 1))
        .isNotEmpty;
    while (lo < hi) {
      final mid = (lo + hi) >> 1;
      if (drawn(mid)) {
        lo = mid + 1;
      } else {
        hi = mid;
      }
    }
    return lo < text.length
        ? CharacterRange.at(text, lo).stringBeforeLength
        : lo;
  }
}

/// The transcript's entries as laid out, by their order in its column:
/// each one's key and box. What a key press reads of the transcript; an
/// entry's text is walked only when asked for, once a press.
class TranscriptWalk implements Texts {
  new(this.keys, this.boxes)
    : assert(keys.length == boxes.length, 'a key for each box');

  /// The entries of [column] (the transcript's), after the first [skip]
  /// of its children (the Earlier messages header), named by [keys].
  factory column(RenderBox column, List<String> keys, {int skip = 0}) {
    final boxes = <RenderBox>[];
    var i = 0;
    column.visitChildren((child) {
      if (i++ >= skip && boxes.length < keys.length) {
        boxes.add(child as RenderBox);
      }
    });
    return TranscriptWalk(keys.sublist(0, boxes.length), boxes);
  }

  final List<String> keys;
  final List<RenderBox> boxes;

  /// Render objects looked at so far: a press's cost, which tests bound.
  int visited = 0;

  final _texts = <int, EntryText>{};

  @override
  int get length => keys.length;

  @override
  FlatText flat(int i) => text(i).flat;

  /// Where the entry [key] is, or -1.
  int indexOf(String key) => keys.indexOf(key);

  /// Entry [i]'s text, walked once.
  EntryText text(int i) =>
      _texts[i] ??= EntryText.read(boxes[i], () => visited++);

  /// Entry [i]'s box in global coordinates.
  Rect box(int i) => MatrixUtils.transformRect(
    boxes[i].getTransformTo(null),
    Offset.zero & boxes[i].size,
  );
}
