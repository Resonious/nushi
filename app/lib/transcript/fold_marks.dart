import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

// Marks on the transcript's folds (a thought, a tool call, a run, a long
// text's "Show all", an answered question, a finding, a compaction's
// summary, a sent command's output), for Vim mode's fold keys (ADR 0157's
// amendment of 2026-12-05): the cursor's text is read with the marks
// around it, so a key finds the fold it stands in or on without a second
// state. A mark lays out and paints nothing of its own.

/// A fold's open state as its own view keeps it: what a click on its
/// header toggles, and what Vim mode's fold keys set.
abstract interface class FoldControl {
  /// Whether it is open.
  bool get open;

  /// Opens or closes it as a click on its header would: the same state,
  /// kept across a relaunch where a click's is.
  set open(bool value);
}

/// A fold's state that starts closed and lives in its view: [open] reads
/// it, and setting it rebuilds the view.
mixin OpenFold<W extends StatefulWidget> on State<W> implements FoldControl {
  bool _open = false;

  @override
  bool get open => _open;

  @override
  set open(bool value) => setState(() => _open = value);
}

/// What a [FoldMark] marks of its fold.
enum FoldPart {
  /// The whole fold: its header, and what it shows open or closed.
  fold,

  /// What shows only while it is open.
  body,

  /// What shows only while it is closed: a thought's newest sentence, an
  /// answered question's answers.
  shut,
}

/// Marks [child] as [part] of the fold [control] opens and closes. With
/// [cuts] (a fold's whole only), its header's own text is cut while it
/// is closed (a long text's first lines, a command's first line, a
/// finding's summary). Not
/// [active] (a tool call with nothing to open yet, a text short enough
/// to show whole), it marks nothing: a view that is a fold only at times
/// keeps the mark in its tree all the while, so what is under it isn't
/// built again (a call's title typing out) as it becomes one.
class FoldMark extends SingleChildRenderObjectWidget {
  const new(
    this.control, {
    required Widget super.child,
    super.key,
    this.part = FoldPart.fold,
    this.cuts = false,
    this.active = true,
  });

  final FoldControl control;
  final FoldPart part;
  final bool cuts;
  final bool active;

  @override
  RenderFoldMark createRenderObject(BuildContext context) =>
      RenderFoldMark(control, part, cuts: cuts, active: active);

  @override
  void updateRenderObject(BuildContext context, RenderFoldMark renderObject) =>
      renderObject
        ..control = control
        ..part = part
        ..cuts = cuts
        ..active = active;
}

/// [FoldMark]'s render object: its child as it is, and what it marks.
class RenderFoldMark extends RenderProxyBox {
  new(this.control, this.part, {required this.cuts, required this.active})
    : super(null);

  FoldControl control;
  FoldPart part;
  bool cuts;
  bool active;

  /// Whether what it marks shows by its fold's state now: a body only
  /// while open, a shut part only while closed. What folds away stays laid
  /// out while it shrinks; this says it is going.
  bool get shows => switch (part) {
    FoldPart.fold => true,
    FoldPart.body => control.open,
    FoldPart.shut => !control.open,
  };
}
