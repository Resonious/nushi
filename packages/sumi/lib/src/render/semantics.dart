import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/semantics.dart';
import 'package:sumi/src/input/fold_moves.dart';
import 'package:sumi/src/state/commands.dart';
import 'package:sumi/src/state/model.dart';
import 'package:sumi/src/state/selection.dart';
import 'package:sumi/src/state/state.dart';
import 'package:sumi/src/unicode/clusters.dart';

// The render box's semantics (B.10): one multiline text-field node whose
// value is the input method's window. The box calls describeCodeText from
// describeSemanticsConfiguration and adds nothing of its own.

/// What the node is built from.
final class CodeSemantics {
  /// The inputs of one semantics update.
  const new({
    required this.model,
    required this.label,
    required this.focused,
    required this.readOnly,
    required this.copy,
  });

  /// The model: document and selection.
  final CodeModel model;

  /// The host's label (the app passes the path).
  final String? label;

  /// Whether the view has focus.
  final bool focused;

  /// Whether it is read-only.
  final bool readOnly;

  /// Copies the selection (the node's copy action).
  final VoidCallback copy;
}

/// Describes the node into [config]: `isTextField`, `isMultiline`,
/// `isReadOnly`, focus, `textDirection` ltr, the label, the window as the
/// value with the selection clipped to it, and the S2 actions (set
/// selection, move by character and word, copy). Cut and paste join with
/// editing (S4); there is no set-text action.
void describeCodeText(SemanticsConfiguration config, CodeSemantics s) {
  final model = s.model;
  final window = _window(model);
  config
    ..isSemanticBoundary = true
    ..isTextField = true
    ..isMultiline = true
    ..isReadOnly = s.readOnly
    ..isFocused = s.focused
    ..textDirection = TextDirection.ltr
    ..inputType = SemanticsInputType.text
    ..value = window.text
    ..textSelection = window.selection
    ..onSetSelection = (selection) {
      int toDoc(int o) => window.start + o.clamp(0, window.text.length);
      _select(
        model,
        SelectionRange(
          toDoc(selection.baseOffset),
          toDoc(selection.extentOffset),
        ),
      );
    }
    ..onMoveCursorForwardByCharacter = ((extend) =>
        _move(model, Unit.grapheme, forward: true, extend: extend))
    ..onMoveCursorBackwardByCharacter = ((extend) =>
        _move(model, Unit.grapheme, forward: false, extend: extend))
    ..onMoveCursorForwardByWord = ((extend) =>
        _move(model, Unit.word, forward: true, extend: extend))
    ..onMoveCursorBackwardByWord = ((extend) =>
        _move(model, Unit.word, forward: false, extend: extend))
    ..onCopy = s.copy;
  if (s.label != null) config.label = s.label!;
}

void _move(
  CodeModel model,
  Unit unit, {
  required bool forward,
  required bool extend,
}) => moveOverFolds(model, unit, forward: forward, extend: extend);

void _select(CodeModel model, SelectionRange range) {
  final snapped = CodeSelection.single(range).snapped(model.doc);
  model.dispatch(
    model.state.update(selection: snapped, event: EditEvent.select),
  );
}

/// The semantics value: the caret line's text, at most 4,096 units (a
/// longer line's slice around the caret, cut on cluster edges), its
/// document offset, and the selection clipped to it.
// TODO(imeWindow): take the core's imeWindow (A.4, B.10) once lane (j)
// of S1 builds it, so the value and the input client's window agree;
// until then a selection across lines shows only the caret line.
({int start, String text, TextSelection selection}) _window(CodeModel model) {
  const maxUnits = 4096;
  final doc = model.doc;
  final range = model.selection.primary;
  final line = doc.lineAt(range.head);
  final lineStart = doc.lineStart(line);
  final full = doc.lineLength(line);
  var from = 0;
  var to = full;
  if (full > maxUnits) {
    final caret = range.head - lineStart;
    final rawFrom = math.max(
      0,
      math.min(caret - maxUnits ~/ 2, full - maxUnits),
    );
    final rawTo = rawFrom + maxUnits;
    // Cluster edges, found in the slice with a margin either side.
    final readFrom = math.max(0, rawFrom - 64);
    final around = doc.slice(
      lineStart + readFrom,
      lineStart + math.min(full, rawTo + 64),
    );
    from = readFrom + nextClusterBoundary(around, rawFrom - readFrom);
    to = readFrom + previousClusterBoundary(around, rawTo - readFrom);
  }
  final start = lineStart + from;
  final text = doc.slice(start, lineStart + to);
  int clip(int offset) => (offset - start).clamp(0, text.length);
  return (
    start: start,
    text: text,
    selection: TextSelection(
      baseOffset: clip(range.anchor),
      extentOffset: clip(range.head),
    ),
  );
}
