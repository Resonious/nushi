import 'package:flutter/foundation.dart';
import 'package:nushi/edit_buffer.dart';
import 'package:sumi/sumi.dart';

/// The new editing engine behind the seam (spec C.1.6): sumi's
/// [controller], each line keeping its own ending, clean by content
/// against the saved snapshot with no whole-text join (D1, D2), changes
/// from disk mapped through the text with older undo steps kept (C4, C9).
/// Frozen at S4 as signatures; S4's lane (d) puts `FileEdit` on it. Goes
/// at S6, where `FileEdit` holds the controller itself.
final class CodeEditBuffer implements EditBuffer {
  /// The buffer of [controller], editable from the start.
  new(this.controller);

  /// sumi's controller: text, selection, history, folds and place.
  final CodeTextController controller;

  @override
  EditText get text => DocText(controller.document);

  @override
  bool get isClean => controller.isClean;

  @override
  ValueListenable<bool> get clean => controller.clean;

  @override
  void markSaved(EditText written) =>
      controller.markSaved((written as DocText).document);

  @override
  void applyExternal(
    List<LineEdit> edits, {
    ExternalHistory history = ExternalHistory.keepMapped,
  }) => controller.applyExternal(edits, history: history);

  @override
  void replaceAll(
    String raw, {
    ExternalHistory history = ExternalHistory.keepMapped,
  }) => controller.replaceAll(raw, history: history);

  @override
  void commitComposing() => controller.commitComposing();

  @override
  bool get isComposing => controller.isComposing;

  @override
  ValueListenable<bool> get composingListenable =>
      controller.composingListenable;

  @override
  bool get readOnly => controller.readOnly;

  @override
  set readOnly(bool value) => controller.readOnly = value;

  @override
  IndentUnit get indent => controller.indent;

  @override
  set indent(IndentUnit value) => controller.indent = value;

  @override
  bool get canUndo => controller.canUndo;

  @override
  bool get perLineEndings => true;

  @override
  void dispose() => controller.dispose();
}

/// A sumi document as the seam's text: chunks and lines with their own
/// endings, compared without a join.
final class DocText implements EditText {
  /// [document]'s text.
  const new(this.document);

  /// The snapshot.
  final CodeDocument document;

  @override
  Iterable<String> rawChunks() => document.rawChunks();

  @override
  List<String> rawLines() => document.rawLines().toList();

  @override
  bool sameRaw(String raw) => document.sameString(raw);
}
