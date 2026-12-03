import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/semantics.dart';
import 'package:sumi/src/state/model.dart';

// The render box's semantics (B.10): one multiline text-field node whose
// value is the input method's window. The box calls describeCodeText from
// describeSemanticsConfiguration and adds nothing of its own.
// Lane (c) fills the actions; the signatures are frozen at S2.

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
/// selection, move by character and word, copy).
void describeCodeText(SemanticsConfiguration config, CodeSemantics s) {
  final window = _window(s.model);
  config
    ..isSemanticBoundary = true
    ..isTextField = true
    ..isMultiline = true
    ..isReadOnly = s.readOnly
    ..isFocused = s.focused
    ..textDirection = TextDirection.ltr
    ..inputType = SemanticsInputType.text
    ..value = window.text
    ..textSelection = window.selection;
  if (s.label != null) config.label = s.label!;
}

/// The semantics value: the caret line's text, at most 4,096 units, with
/// the selection clipped to it.
// TODO(imeWindow): take the core's imeWindow (A.4, B.10) once lane (j)
// builds it, so the value and the input client's window agree; until
// then a selection across lines shows only the caret line.
({String text, TextSelection selection}) _window(CodeModel model) {
  const maxUnits = 4096;
  final doc = model.doc;
  final range = model.selection.primary;
  final line = doc.lineAt(range.head);
  final start = doc.lineStart(line);
  final full = doc.lineLength(line);
  final from = full <= maxUnits
      ? 0
      : math.max(
          0,
          math.min(range.head - start - maxUnits ~/ 2, full - maxUnits),
        );
  final text = doc.slice(start + from, start + math.min(full, from + maxUnits));
  int clip(int offset) => (offset - start - from).clamp(0, text.length);
  return (
    text: text,
    selection: TextSelection(
      baseOffset: clip(range.anchor),
      extentOffset: clip(range.head),
    ),
  );
}
