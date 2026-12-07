// The box counts its work in CodeTextStats, marked for tests so hosts
// never read it (B.15).
// ignore_for_file: invalid_use_of_visible_for_testing_member

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:sumi/src/display/wrap_metrics.dart';
import 'package:sumi/src/layout/code_metrics.dart';
import 'package:sumi/src/layout/line_layout.dart';
import 'package:sumi/src/log/code_log.dart';
import 'package:sumi/src/render/content_picture.dart';
import 'package:sumi/src/render/fold_geometry.dart';
import 'package:sumi/src/render/fold_hit.dart';
import 'package:sumi/src/render/frame.dart';
import 'package:sumi/src/render/gutter_layout.dart';
import 'package:sumi/src/render/hit.dart';
import 'package:sumi/src/render/overlay_children.dart';
import 'package:sumi/src/render/painters/selection_painter.dart';
import 'package:sumi/src/render/rows_layout.dart';
import 'package:sumi/src/render/semantics.dart';
import 'package:sumi/src/state/model.dart';
import 'package:sumi/src/widget/controller.dart';
import 'package:sumi/src/widget/host.dart';
import 'package:sumi/src/widget/stats.dart';
import 'package:sumi/src/widget/theme.dart';

/// The one render box of `CodeText` (B.3, decision 1): it lays out and
/// paints text and gutters for the rows in view only, scrolled by two
/// `ViewportOffset`s. A fixed pipeline written once at S2 (B-D22):
/// layout goes through `layOutGutter`, a `LineLayout` and the row walk
/// of `rows_layout.dart`; paint through one `RowPainter` per layer;
/// hits through `hit.dart` and semantics through `semantics.dart`. Lanes
/// fill those seams and never edit this file.
///
/// The content (every layer but the caret) is recorded into a kept
/// picture layer and re-recorded only after a layout or a content change:
/// a document, fold, span, selection, focus or theme change, or a
/// `MarkSource` or `GutterColumn` notification (B.3.1, B-D12). The caret
/// is drawn after it on every paint, so a blink records nothing else.
class RenderCodeText extends RenderBox with OverlayChildren {
  /// A box showing [controller]'s text.
  new({
    required this._controller,
    required this._theme,
    required this._vertical,
    required this._horizontal,
    required this._textScaler,
    required this._caretBlink,
    this._wrap = true,
    this._whitespace = false,
    this._indentGuides = false,
    this._scrollPastEnd = false,
    this._focused = false,
    this._padding = EdgeInsets.zero,
    this._marks = const [],
    this._gutters = const [],
    this._semanticsLabel,
  });

  final ContentPicture _content = ContentPicture();
  final PaintResources _resources = PaintResources();
  LineLayout? _measurer;
  CodeMetrics? _metrics;
  WrapMetrics? _wrapMetrics;
  FrameGeometry? _geometry;
  late GutterMetrics _gutterMetrics;
  late RowsInView _rows = RowsInView.empty;
  CodeUpdate? _lastUpdate;

  CodeModel get _model => modelOf(_controller);

  LineLayout get _lines =>
      _measurer ??= LineLayout(_model, highlightsOf(_controller));

  /// The rows the last layout laid out.
  RowsInView get rowsInView => _rows;

  /// Tests: paints every layer of the last layout, the caret last, onto
  /// [canvas], so a recording canvas sees what a frame draws (B-PAINT-4).
  @visibleForTesting
  void debugPaintAll(Canvas canvas) {
    final geometry = _geometry;
    if (geometry == null) return;
    ContentPicture.debugPaintAll(canvas, _rows, _paintContext(geometry));
  }

  /// Tests: the measurer, once a layout made it.
  @visibleForTesting
  LineLayout? get debugMeasurer => _measurer;

  /// The last layout's geometry; null before the first.
  FrameGeometry? get geometry => _geometry;

  /// The last layout's metrics; null before the first.
  CodeMetrics? get metrics => _metrics;

  /// The caret position nearest [local] (box coordinates).
  TextHit? hitTextAt(Offset local) {
    final g = _geometry;
    return g == null ? null : hitText(_rows, g, _model.doc, local);
  }

  /// Whether [local] lies in the selection as painted: its boxes, a
  /// selected break's stretch to the right edge included (B.9.5).
  bool selectionContains(Offset local) {
    final g = _geometry;
    final r = _model.selection.primary;
    if (g == null || r.isEmpty) return false;
    return selectionRects(
      _rows,
      _paintContext(g),
      r.start,
      r.end,
    ).any((rect) => rect.contains(local));
  }

  /// The selection's boxes in view as one rect, in box coordinates, cut
  /// to the box; null with nothing selected or none of it in view (a
  /// host places what it floats over the selection by it).
  Rect? selectionBounds() {
    final g = _geometry;
    final r = _model.selection.primary;
    if (g == null || r.isEmpty) return null;
    final view = Offset.zero & size;
    Rect? out;
    for (final rect in selectionRects(
      _rows,
      _paintContext(g),
      r.start,
      r.end,
    )) {
      if (!rect.overlaps(view)) continue;
      final cut = rect.intersect(view);
      out = out == null ? cut : out.expandToInclude(cut);
    }
    return out;
  }

  /// The gutter cell under [local], if any.
  GutterHit? hitGutterAt(Offset local) {
    final g = _geometry;
    return g == null ? null : hitGutter(_rows, g, local);
  }

  /// The header whose chevron box holds [local], if any (B.9.5: a press
  /// there toggles the fold).
  int? foldChevronAt(Offset local) {
    final g = _geometry;
    return g == null ? null : hitChevron(_rows, _paintContext(g), local);
  }

  /// The folded header whose chip holds [local], if any (B.9.5: a press
  /// there unfolds).
  int? foldChipAt(Offset local) {
    final g = _geometry;
    return g == null ? null : hitChip(_rows, _paintContext(g), local);
  }

  /// The hover the pointer at [local] gives (null: it left the box).
  FoldHover foldHoverAt(Offset? local) {
    final g = _geometry;
    return g == null ? FoldHover.none : hoverAt(_rows, _paintContext(g), local);
  }

  /// Where the pointer is for the fold view's look (B.8.2): open
  /// chevrons while over the gutter, the hover tint under a chevron. A
  /// change re-records the content and lays out nothing.
  FoldHover get foldHover => _foldHover;
  FoldHover _foldHover = FoldHover.none;
  set foldHover(FoldHover value) {
    if (value == _foldHover) return;
    _foldHover = value;
    _repaintContent();
  }

  /// Where the pointer rests over the box, kept by the gestures (null
  /// when it left): a layout that moves the rows under a still pointer (a
  /// scroll, a fold, new text, a resize) gives [foldHover] from it, so
  /// the tint and the chevron follow what is under the pointer (B.8.2).
  Offset? hoverPoint;

  /// Called after a layout while [hoverPoint] is set, for what the
  /// gestures show from it (the pointer's cursor).
  VoidCallback? onLaidOutUnderPointer;

  /// The controller shown.
  CodeTextController get controller => _controller;
  CodeTextController _controller;
  set controller(CodeTextController value) {
    if (identical(value, _controller)) return;
    if (attached) _unlistenController();
    _dropLayout();
    _controller = value;
    if (attached) _listenController();
    _relayout();
  }

  /// The theme; an equal one keeps every cache (B-THEME-1).
  CodeTextTheme get theme => _theme;
  CodeTextTheme _theme;
  set theme(CodeTextTheme value) {
    if (value == _theme) return;
    _theme = value;
    _metrics = null;
    _resources.clear();
    _relayout();
  }

  /// The text scaler (B.10).
  TextScaler get textScaler => _textScaler;
  TextScaler _textScaler;
  set textScaler(TextScaler value) {
    if (value == _textScaler) return;
    _textScaler = value;
    _metrics = null;
    _resources.clear();
    _relayout();
  }

  /// The vertical offset.
  ViewportOffset get vertical => _vertical;
  ViewportOffset _vertical;
  set vertical(ViewportOffset value) {
    if (identical(value, _vertical)) return;
    if (attached) _vertical.removeListener(markNeedsLayout);
    _vertical = value;
    if (attached) _vertical.addListener(markNeedsLayout);
    markNeedsLayout();
  }

  /// The horizontal offset; fixed at 0 while wrapping.
  ViewportOffset get horizontal => _horizontal;
  ViewportOffset _horizontal;
  set horizontal(ViewportOffset value) {
    if (identical(value, _horizontal)) return;
    if (attached) _horizontal.removeListener(markNeedsLayout);
    _horizontal = value;
    if (attached) _horizontal.addListener(markNeedsLayout);
    markNeedsLayout();
  }

  /// The caret's blink: true in its shown half.
  ValueListenable<bool> get caretBlink => _caretBlink;
  ValueListenable<bool> _caretBlink;
  set caretBlink(ValueListenable<bool> value) {
    if (identical(value, _caretBlink)) return;
    if (attached) _caretBlink.removeListener(markNeedsPaint);
    _caretBlink = value;
    if (attached) _caretBlink.addListener(markNeedsPaint);
    markNeedsPaint();
  }

  /// Whether lines wrap.
  bool get wrap => _wrap;
  bool _wrap;
  set wrap(bool value) {
    if (value == _wrap) return;
    _wrap = value;
    _relayout();
  }

  /// Whether whitespace marks show.
  bool get whitespace => _whitespace;
  bool _whitespace;
  set whitespace(bool value) {
    if (value == _whitespace) return;
    _whitespace = value;
    _repaintContent();
  }

  /// Whether indent guides show.
  bool get indentGuides => _indentGuides;
  bool _indentGuides;
  set indentGuides(bool value) {
    if (value == _indentGuides) return;
    _indentGuides = value;
    _repaintContent();
  }

  /// Whether the extent reaches past the last line.
  bool get scrollPastEnd => _scrollPastEnd;
  bool _scrollPastEnd;
  set scrollPastEnd(bool value) {
    if (value == _scrollPastEnd) return;
    _scrollPastEnd = value;
    markNeedsLayout();
  }

  /// Whether the view has focus.
  bool get focused => _focused;
  bool _focused;
  set focused(bool value) {
    if (value == _focused) return;
    _focused = value;
    _relayout();
    markNeedsSemanticsUpdate();
  }

  /// The padding around the gutter and text.
  EdgeInsets get padding => _padding;
  EdgeInsets _padding;
  set padding(EdgeInsets value) {
    if (value == _padding) return;
    _padding = value;
    _relayout();
  }

  /// The host's range marks; an equal list (element-wise identity)
  /// changes nothing (B.12.1).
  List<MarkSource> get marks => _marks;
  List<MarkSource> _marks;
  set marks(List<MarkSource> value) {
    if (listEquals(value, _marks)) return;
    if (attached) _listenMarks(listen: false);
    _marks = value;
    if (attached) _listenMarks(listen: true);
    _relayout();
  }

  /// The host's gutter columns; an equal list changes nothing.
  List<GutterColumn> get gutters => _gutters;
  List<GutterColumn> _gutters;
  set gutters(List<GutterColumn> value) {
    if (listEquals(value, _gutters)) return;
    if (attached) _listenGutters(listen: false);
    _gutters = value;
    if (attached) _listenGutters(listen: true);
    _relayout();
  }

  /// The semantics node's label.
  String? get semanticsLabel => _semanticsLabel;
  String? _semanticsLabel;
  set semanticsLabel(String? value) {
    if (value == _semanticsLabel) return;
    _semanticsLabel = value;
    markNeedsSemanticsUpdate();
  }

  /// The spans of [lines] changed (the controller's highlight step).
  void spansChanged(List<int> lines) {
    _measurer?.spansChanged(lines);
    _relayout();
  }

  /// A fold scan's or the cells' result landed in the model (indent
  /// columns for the guides, fold ranges, rows' cells): laid out and
  /// recorded again.
  void workLanded() => _relayout();

  void _relayout() {
    _content.dirty = true;
    markNeedsLayout();
  }

  void _repaintContent() {
    _content.dirty = true;
    markNeedsPaint();
  }

  void _controllerChanged() {
    final update = _controller.updates.value;
    if (update != null && !identical(update, _lastUpdate)) {
      _lastUpdate = update;
      if (update.docChanged) _measurer?.update(update);
    }
    _relayout();
    markNeedsSemanticsUpdate();
  }

  void _listenController() {
    _controller.addListener(_controllerChanged);
    attachBox(_controller, this);
    _lastUpdate = _controller.updates.value;
  }

  void _unlistenController() {
    _controller.removeListener(_controllerChanged);
    detachBox(_controller, this);
  }

  void _listenMarks({required bool listen}) {
    for (final m in _marks) {
      listen
          ? m.addListener(_repaintContent)
          : m.removeListener(_repaintContent);
    }
  }

  void _listenGutters({required bool listen}) {
    for (final g in _gutters) {
      listen ? g.addListener(_relayout) : g.removeListener(_relayout);
    }
  }

  /// Drops the measurer and its cache (every paragraph disposed).
  void _dropLayout() {
    _measurer?.dispose();
    _measurer = null;
    _wrapMetrics = null;
    _resources.clear();
    _rows = RowsInView.empty;
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _listenController();
    _vertical.addListener(markNeedsLayout);
    _horizontal.addListener(markNeedsLayout);
    _caretBlink.addListener(markNeedsPaint);
    _listenMarks(listen: true);
    _listenGutters(listen: true);
  }

  @override
  void detach() {
    _unlistenController();
    _vertical.removeListener(markNeedsLayout);
    _horizontal.removeListener(markNeedsLayout);
    _caretBlink.removeListener(markNeedsPaint);
    _listenMarks(listen: false);
    _listenGutters(listen: false);
    _dropLayout();
    _content.drop();
    super.detach();
  }

  @override
  void dispose() {
    _content.drop();
    super.dispose();
  }

  @override
  bool get isRepaintBoundary => true;

  @override
  bool get sizedByParent => true;

  @override
  Size computeDryLayout(BoxConstraints constraints) => constraints.biggest;

  @override
  bool hitTestSelf(Offset position) => true;

  FrameGeometry _geometryAt(GutterLayout gutter, CodeMetrics metrics) =>
      FrameGeometry(
        size: size,
        padding: _padding,
        lineHeight: metrics.lineHeight.toDouble(),
        gutter: gutter,
        scrollX: _wrap ? 0 : _horizontal.pixels,
        scrollY: _vertical.pixels,
        caretWidth: CodeTextTheme.caretWidth,
      );

  @override
  void performLayout() {
    final started = CodeLog.start();
    final shaped = CodeTextStats.linesShaped;
    final built = CodeTextStats.paragraphsBuilt;
    final model = _model;
    final metrics = _metrics ??= CodeMetrics.measure(_theme, _textScaler);
    final gutterMetrics = _gutterMetrics = GutterMetrics(
      lineHeight: metrics.lineHeight.toDouble(),
      column: metrics.digitWidth,
      textScaler: _textScaler,
      viewportWidth: size.width,
      lineCount: model.doc.lineCount,
    );
    final gutter = layOutGutter(
      gutters: _gutters,
      metrics: gutterMetrics,
      theme: _theme,
      padding: _padding,
      height: size.height,
    );
    final textWidth = math.max(0, size.width - _padding.right - gutter.right);
    // Unwrapped, the width changes no line's rows or width, so it is left
    // out and a resize re-estimates nothing (B.2.4).
    final wrapMetrics = metrics.wrapMetrics(
      wrap: _wrap,
      width: _wrap
          ? math.max(0, textWidth - CodeTextTheme.caretWidth).toDouble()
          : 0,
    );
    if (wrapMetrics != _wrapMetrics) {
      _wrapMetrics = wrapMetrics;
      model.setWrapMetrics(wrapMetrics);
    }
    _lines.configure(theme: _theme, metrics: metrics, tabSize: model.tabSize);
    _vertical.applyViewportDimension(size.height);
    _horizontal.applyViewportDimension(textWidth.toDouble());

    // The anchor holds through at most two cycles (B.5.1); a third is a
    // bug, asserted in debug and stopped in release.
    late LayoutInputs inputs;
    var rows = RowsInView.empty;
    LayoutInputs inputsNow() => LayoutInputs(
      model: model,
      measurer: _lines,
      metrics: metrics,
      geometry: _geometryAt(gutter, metrics),
      vertical: _vertical,
      horizontal: _horizontal,
      place: viewPlaceOf(_controller),
      wrap: _wrap,
      focused: _focused,
      scrollPastEnd: _scrollPastEnd,
    );
    for (var cycle = 1; ; cycle++) {
      CodeTextStats.layoutCycles++;
      inputs = inputsNow();
      // An offset past the extent (a shorter text, a narrower view) is
      // brought inside it before the anchor is taken (B.5.1).
      if (cycle == 1 && clampOffsets(inputs)) inputs = inputsNow();
      final anchor = takeAnchor(inputs);
      rows = layOutRows(inputs, anchor);
      final fix = anchorCorrection(inputs, anchor, rows);
      final extents = scrollExtents(inputs);
      final settledY = _vertical.applyContentDimensions(0, extents.maxY);
      final settledX = _horizontal.applyContentDimensions(0, extents.maxX);
      final held = fix.vertical == 0 && fix.horizontal == 0;
      if (held && settledY && settledX) break;
      if (cycle == 2) {
        if (!held) {
          CodeLog.odd(
            'editor needed a third layout cycle',
            () => {'wrap': '$_wrap', ...model.logShape},
          );
        }
        assert(held, 'RenderCodeText needed a third layout cycle (B.5.1)');
        break;
      }
      if (fix.vertical != 0) _vertical.correctBy(fix.vertical);
      if (fix.horizontal != 0) _horizontal.correctBy(fix.horizontal);
    }
    _rows = rows;
    final geometry = _geometry = inputs.geometry;
    viewPlaceOf(_controller).laidOut(rows, geometry);
    if (!rows.isEmpty &&
        highlightsOf(_controller).hint(rows.firstLine, rows.lastLine)) {
      CodeTextStats.spanLinesRequested += rows.lastLine - rows.firstLine + 1;
    }
    final overlays = gutterOverlays(rows, _paintContext(geometry));
    layOutOverlays(overlays);
    final point = hoverPoint;
    if (point != null) {
      // O(pieces in view + log Rf), as a hover is.
      _foldHover = foldHoverAt(point);
      onLaidOutUnderPointer?.call();
    }
    _content.dirty = true;
    CodeLog.slow(
      'layout',
      started,
      () => {
        'shaped': '${CodeTextStats.linesShaped - shaped}',
        'paragraphs': '${CodeTextStats.paragraphsBuilt - built}',
        'rows': '${rows.isEmpty ? 0 : rows.lastLine - rows.firstLine + 1}',
        'wrap': '$_wrap',
        ...model.logShape,
      },
    );
  }

  PaintContext _paintContext(FrameGeometry geometry) => PaintContext(
    model: _model,
    theme: _theme,
    metrics: _metrics!,
    geometry: geometry,
    gutterMetrics: _gutterMetrics,
    marks: _marks,
    gutters: _gutters,
    resources: _resources,
    focused: _focused,
    readOnly: readOnlyIn(_controller),
    whitespace: _whitespace,
    indentGuides: _indentGuides,
    wrap: _wrap,
    caretVisible: _focused && _caretBlink.value,
    foldHover: _foldHover,
  );

  @override
  void paint(PaintingContext context, Offset offset) {
    final geometry = _geometry;
    if (geometry == null) return;
    assert(offset == Offset.zero, 'a repaint boundary paints at zero');
    final started = CodeLog.start();
    final shaped = CodeTextStats.linesShaped;
    final built = CodeTextStats.paragraphsBuilt;
    _content.paint(context, _rows, _paintContext(geometry));
    paintOverlays(context, offset);
    CodeLog.slow(
      'paint',
      started,
      () => {
        'shaped': '${CodeTextStats.linesShaped - shaped}',
        'paragraphs': '${CodeTextStats.paragraphsBuilt - built}',
        'wrap': '$_wrap',
        ..._model.logShape,
      },
    );
  }

  @override
  void describeSemanticsConfiguration(SemanticsConfiguration config) {
    super.describeSemanticsConfiguration(config);
    describeCodeText(
      config,
      CodeSemantics(
        model: _model,
        label: _semanticsLabel,
        focused: _focused,
        readOnly: readOnlyIn(_controller),
        copy: () => unawaited(_controller.copy()),
      ),
    );
  }
}
