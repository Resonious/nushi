// The record counts its work in CodeTextStats, marked for tests so hosts
// never read it (B.15).
// ignore_for_file: invalid_use_of_visible_for_testing_member

import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:sumi/src/render/frame.dart';
import 'package:sumi/src/render/painters/background_painter.dart';
import 'package:sumi/src/render/painters/caret_painter.dart';
import 'package:sumi/src/render/painters/chip_painter.dart';
import 'package:sumi/src/render/painters/composing_painter.dart';
import 'package:sumi/src/render/painters/current_line_painter.dart';
import 'package:sumi/src/render/painters/fold_hover_painter.dart';
import 'package:sumi/src/render/painters/guide_painter.dart';
import 'package:sumi/src/render/painters/gutter_painter.dart';
import 'package:sumi/src/render/painters/ink_painter.dart';
import 'package:sumi/src/render/painters/mark_painter.dart';
import 'package:sumi/src/render/painters/plain_text_painter.dart';
import 'package:sumi/src/render/painters/selection_painter.dart';
import 'package:sumi/src/render/painters/whitespace_painter.dart';
import 'package:sumi/src/widget/stats.dart';

/// Where a paint layer is clipped (B.3.2).
enum _Area { box, text, gutter }

/// The render box's content (B.3.1, B-D12): layers 1 to 12 of B.3.2,
/// in order, each clipped to its area, recorded into a kept picture layer
/// and re-recorded only when [dirty]; the caret, layer 13, is drawn after
/// it on every paint, so a blink records nothing else (B-PAINT-3).
/// Horizontal scroll reaches layers 2 to 11 through `textLeft`. Part of
/// the box's fixed pipeline: lanes fill the painters, not this.
final class ContentPicture {
  static const _layers = <(RowPainter, _Area)>[
    (BackgroundPainter(), _Area.box),
    (CurrentLinePainter(), _Area.text),
    (FoldHoverPainter(), _Area.text),
    (MarkPainter(), _Area.text),
    (SelectionPainter(), _Area.text),
    (GuidePainter(), _Area.text),
    (PlainTextPainter(), _Area.text),
    (InkPainter(), _Area.text),
    (WhitespacePainter(), _Area.text),
    (ComposingPainter(), _Area.text),
    (ChipPainter(), _Area.text),
    (GutterPainter(), _Area.gutter),
  ];
  static const RowPainter _caret = CaretPainter();

  final LayerHandle<PictureLayer> _layer = LayerHandle();

  /// Whether the next paint re-records the content.
  bool dirty = true;

  static Rect _clip(_Area area, FrameGeometry g) => switch (area) {
    _Area.box => Offset.zero & g.size,
    _Area.text => g.textArea,
    _Area.gutter => g.gutterArea,
  };

  /// Adds the content to [context], recording it first when [dirty], then
  /// draws the caret over it.
  void paint(PaintingContext context, RowsInView rows, PaintContext paint) {
    final g = paint.geometry;
    if (dirty || _layer.layer == null) {
      paint.resources.newFrame();
      final recorder = ui.PictureRecorder();
      _record(Canvas(recorder, Offset.zero & g.size), rows, paint);
      _layer.layer = PictureLayer(Offset.zero & g.size)
        ..picture = recorder.endRecording();
      dirty = false;
      CodeTextStats.contentRecords++;
    }
    context.addLayer(_layer.layer!);
    _paintCaret(context.canvas, rows, paint);
  }

  static void _record(Canvas canvas, RowsInView rows, PaintContext paint) {
    for (final (painter, area) in _layers) {
      canvas
        ..save()
        ..clipRect(_clip(area, paint.geometry));
      painter.paint(canvas, rows, paint);
      canvas.restore();
    }
  }

  static void _paintCaret(Canvas canvas, RowsInView rows, PaintContext paint) {
    canvas
      ..save()
      ..clipRect(paint.geometry.textArea);
    _caret.paint(canvas, rows, paint);
    canvas.restore();
  }

  /// Tests: every layer, the caret last, onto [canvas] (a recording one),
  /// as a frame draws them; counts no record.
  @visibleForTesting
  static void debugPaintAll(
    Canvas canvas,
    RowsInView rows,
    PaintContext paint,
  ) {
    paint.resources.newFrame();
    _record(canvas, rows, paint);
    _paintCaret(canvas, rows, paint);
  }

  /// Drops the recorded picture (detach, dispose).
  void drop() {
    _layer.layer = null;
    dirty = true;
  }
}
