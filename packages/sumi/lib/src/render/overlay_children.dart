import 'package:flutter/rendering.dart';
import 'package:sumi/src/render/gutter_layout.dart';

/// The render box's only children: host gutter overlays (B.3.1), built
/// during layout for the rows in view by `CodeTextElement` through
/// `invokeLayoutCallback`, so a hover target exists in the same frame as
/// its paint (the pattern of `RenderSliverMultiBoxAdaptor`). Keyed by
/// each overlay's key; each child is laid out tight to its cell.
mixin OverlayChildren on RenderBox {
  final Map<Object, RenderBox> _children = {};

  /// Builds the overlays' elements; set by the element while mounted.
  void Function(List<GutterOverlay> overlays)? overlayBuilder;

  /// Builds [overlays] (in the layout callback) and lays each child out
  /// over its cell.
  void layOutOverlays(List<GutterOverlay> overlays) {
    final build = overlayBuilder;
    if (build == null) return;
    invokeLayoutCallback<BoxConstraints>((_) => build(overlays));
    for (final o in overlays) {
      final child = _children[o.key];
      if (child == null) continue;
      child.layout(BoxConstraints.tight(o.cell.size));
      (child.parentData! as BoxParentData).offset = o.cell.topLeft;
    }
  }

  /// Adds [child] for [key] (the element's slot).
  void insertOverlay(RenderBox child, Object key) {
    _children[key] = child;
    adoptChild(child);
  }

  /// Removes [child] of [key].
  void removeOverlay(RenderBox child, Object key) {
    if (identical(_children[key], child)) _children.remove(key);
    dropChild(child);
  }

  /// Paints the children over everything else.
  void paintOverlays(PaintingContext context, Offset offset) {
    for (final child in _children.values) {
      context.paintChild(
        child,
        offset + (child.parentData! as BoxParentData).offset,
      );
    }
  }

  @override
  void setupParentData(RenderObject child) {
    if (child.parentData is! BoxParentData) child.parentData = BoxParentData();
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    for (final child in _children.values) {
      child.attach(owner);
    }
  }

  @override
  void detach() {
    super.detach();
    for (final child in _children.values) {
      child.detach();
    }
  }

  @override
  void redepthChildren() {
    _children.values.forEach(redepthChild);
  }

  @override
  void visitChildren(RenderObjectVisitor visitor) {
    _children.values.forEach(visitor);
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) {
    for (final child in _children.values.toList().reversed) {
      final offset = (child.parentData! as BoxParentData).offset;
      final hit = result.addWithPaintOffset(
        offset: offset,
        position: position,
        hitTest: (result, transformed) =>
            child.hitTest(result, position: transformed),
      );
      if (hit) return true;
    }
    return false;
  }
}
