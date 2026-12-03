import 'dart:async';
import 'dart:ui';

import 'package:flutter/semantics.dart';
import 'package:sumi/src/input/fold_moves.dart';
import 'package:sumi/src/state/commands.dart';
import 'package:sumi/src/state/ime_window.dart';
import 'package:sumi/src/state/model.dart';
import 'package:sumi/src/state/selection.dart';
import 'package:sumi/src/state/state.dart';
import 'package:sumi/src/widget/clipboard.dart';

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
/// `isReadOnly`, focus, `textDirection` ltr, the label, the input method's
/// window (the core's `imeWindow`, the input client's same string and
/// offsets) as the value with the selection clipped to it, and the
/// actions: set selection, move by character and word, copy, and while
/// editable cut and paste. There is no set-text action.
void describeCodeText(SemanticsConfiguration config, CodeSemantics s) {
  final model = s.model;
  final state = model.state;
  final window = imeWindow(state.doc, state.selection, state.composing);
  config
    ..isSemanticBoundary = true
    ..isTextField = true
    ..isMultiline = true
    ..isReadOnly = s.readOnly
    ..isFocused = s.focused
    ..textDirection = TextDirection.ltr
    ..inputType = SemanticsInputType.text
    ..value = window.text
    ..textSelection = TextSelection(
      baseOffset: window.selectionStart,
      extentOffset: window.selectionEnd,
    )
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
  if (!s.readOnly) {
    config
      ..onCut = (() => unawaited(cutSelection(model)))
      ..onPaste = (() => unawaited(pasteClipboard(model)));
  }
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
