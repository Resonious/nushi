import 'dart:math' as math;
import 'dart:ui';

import 'package:sumi/src/render/frame.dart';
import 'package:sumi/src/render/paint/pieces.dart';
import 'package:sumi/src/widget/host.dart';
import 'package:sumi/src/widget/theme.dart';

// The fills under the code of one frame (B.3.2 layers 4 and 5, B.3.3):
// the host's range marks, collected once a frame for the rows in view, and
// the selection's boxes. The mark painter fills them; the ink painter
// draws code's ink on them.

/// One host mark on one piece: its role and colours, and its fill boxes
/// in box coordinates, inflated by `markInflate`.
typedef PieceMark = ({CodeMark mark, List<RRect> boxes});

/// One fill colour on one piece and the area it covers: `fill` is opaque
/// (blended over the background, and a mark under the selection under
/// it), so `InkOnFill.inkOn` can read it.
typedef PieceFill = ({Color fill, Path area});

final class _Sink implements MarkSink {
  final List<CodeMark> marks = [];

  @override
  void add(CodeMark mark) => marks.add(mark);
}

/// A key of this file's per-frame value.
final class _MarksKey {
  const new();
}

/// The marks of each piece of [rows] (parallel to `rows.pieces`), asked of
/// every `MarkSource` once a frame, only for the pieces laid out and, on an
/// unwrapped long line, only for the columns in sight (B-API-6).
List<List<PieceMark>> marksInView(RowsInView rows, PaintContext context) {
  if (context.marks.isEmpty) return const [];
  return context.resources.frame(
    const _MarksKey(),
    () => _collect(rows, context),
  );
}

List<List<PieceMark>> _collect(RowsInView rows, PaintContext context) {
  final g = context.geometry;
  final doc = context.model.doc;
  const inflate = CodeTextTheme.markInflate;
  const radius = Radius.circular(CodeTextTheme.markRadius);
  return [
    for (final piece in rows.pieces)
      switch (columnsInSight(piece, g, doc, wrap: context.wrap)) {
        null => const <PieceMark>[],
        final sight => [
          for (final mark in _ask(context.marks, piece.line, sight))
            if (_clip(piece, mark.start, mark.end) case (final a, final b))
              (
                mark: mark,
                boxes: [
                  for (final r in boxesIn(piece, g, a, b))
                    RRect.fromRectAndRadius(r.inflate(inflate), radius),
                ],
              ),
        ],
      },
  ];
}

List<CodeMark> _ask(
  List<MarkSource> sources,
  int line,
  ({int from, int to}) sight,
) {
  final sink = _Sink();
  for (final s in sources) {
    s.collect(line, sight.from, sight.to, sink);
  }
  return sink.marks;
}

/// [start] to [end] cut to [piece]'s columns; null when nothing is left.
(int, int)? _clip(RowInView piece, int start, int end) {
  final a = math.max(start, piece.layout.start);
  final b = math.min(end, piece.layout.start + piece.layout.length);
  return a < b ? (a, b) : null;
}

/// The order mark fills are painted in, bottom to top (B.3.2 layer 4).
const List<MarkRole> markOrder = [
  MarkRole.custom,
  MarkRole.hit,
  MarkRole.current,
];

/// The colour a mark fills with: `hit`, `current`, or a custom mark's own
/// (null: a custom mark without a fill).
Color? markFill(CodeMark mark, CodeTextTheme theme) => switch (mark.role) {
  MarkRole.hit => theme.hit,
  MarkRole.current => theme.current,
  MarkRole.custom => mark.fill,
};

/// The selection's fill colour, by focus (B-SEL-4).
Color selectionFill(PaintContext context) => context.focused
    ? context.theme.selection
    : context.theme.selectionUnfocused;

/// The selection's box rects on [piece]; empty when it covers none of the
/// piece's text.
List<Rect> selectionBoxes(RowInView piece, PaintContext context) {
  final range = context.model.selection.primary;
  if (range.start == range.end) return const [];
  final doc = context.model.doc;
  final lineStart = doc.lineStart(piece.line);
  final clipped = _clip(piece, range.start - lineStart, range.end - lineStart);
  if (clipped == null) return const [];
  return boxesIn(piece, context.geometry, clipped.$1, clipped.$2);
}

/// The fills on [piece] under its code, in paint order: each mark colour
/// (custom, hit, current), then the selection, then each mark under the
/// selection (B.3.3). Colours are opaque, keyed by value, so a colour met
/// twice on a piece is one fill.
List<PieceFill> fillsOn(
  RowInView piece,
  List<PieceMark> marks,
  PaintContext context,
) {
  final theme = context.theme;
  final base = _opaque(theme.background);
  final marked = <Color, Path>{};
  for (final role in markOrder) {
    for (final m in marks) {
      if (m.mark.role != role) continue;
      final colour = markFill(m.mark, theme);
      if (colour == null) continue;
      final path = marked.putIfAbsent(Color.alphaBlend(colour, base), Path.new);
      m.boxes.forEach(path.addRRect);
    }
  }
  final selected = selectionBoxes(piece, context);
  if (selected.isEmpty) {
    return [for (final e in marked.entries) (fill: e.key, area: e.value)];
  }
  final selection = selectionFill(context);
  final under = <Color, Path>{};
  for (final m in marks) {
    final colour = markFill(m.mark, theme);
    if (colour == null) continue;
    final fill = Color.alphaBlend(selection, Color.alphaBlend(colour, base));
    for (final box in m.boxes) {
      for (final s in selected) {
        final both = box.outerRect.intersect(s);
        if (both.width > 0 && both.height > 0) {
          under.putIfAbsent(fill, Path.new).addRect(both);
        }
      }
    }
  }
  final area = Path();
  selected.forEach(area.addRect);
  return [
    for (final e in marked.entries) (fill: e.key, area: e.value),
    (fill: Color.alphaBlend(selection, base), area: area),
    for (final e in under.entries) (fill: e.key, area: e.value),
  ];
}

/// [c] with full alpha, so a blend over it is opaque.
Color _opaque(Color c) => c.withAlpha(255);
