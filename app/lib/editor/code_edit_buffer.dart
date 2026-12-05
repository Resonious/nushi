import 'package:flutter/foundation.dart';
import 'package:nushi/editor/edit_buffer.dart';
import 'package:nushi/editor/syntax.dart' show languageKey, sourceLanguage;
import 'package:nushi/editor/syntax_spans.dart';
import 'package:nushi/settings/settings.dart' show tabSize;
import 'package:sumi/sumi.dart';

/// The new editing engine behind the seam (spec C.1.6): sumi's
/// [controller], each line keeping its own ending, clean by content
/// against the saved snapshot with no whole-text join (D1, D2), changes
/// from disk mapped through the text with older undo steps kept (C4, C9).
/// A `FileEdit` made with the new code editor on holds one. Goes at S6,
/// where `FileEdit` holds the controller itself.
final class CodeEditBuffer implements EditBuffer {
  /// The buffer of [controller], editable from the start.
  new(this.controller);

  /// The buffer of [path]'s [raw] text, its own line endings kept,
  /// opening at [place] with [folds] (C.1.4): highlighted in its language
  /// by the package ([nushiSyntax], L3), indenting with tabs when [tabs]
  /// (the file's name, T1), else by the unit the core detects (T2).
  factory forFile(
    String path,
    String raw, {
    required bool tabs,
    CodePlace? place,
    List<KeptFold> folds = const [],
  }) => CodeEditBuffer(
    CodeTextController(
      raw,
      readOnly: false,
      place: place,
      folds: folds,
      tabSize: tabSize.value,
      indent: tabs ? const IndentUnit.tabs() : null,
      language: switch (sourceLanguage(path, raw)) {
        final language? => languageKey(language),
        null => null,
      },
      syntax: nushiSyntax,
    ),
  );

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

  /// This text with [edits] (in its lines, raw lines with their
  /// terminators, sorted and apart) applied: a dirty merge's new base,
  /// sharing every leaf the edits leave alone with this one and with the
  /// editor's text, so the clean check after it stays cheap (C5, K28).
  DocText withEdits(List<LineEdit> edits) {
    final doc = document;
    int startOf(int line) =>
        line < doc.lineCount ? doc.lineStart(line) : doc.length;
    final changes = <Change>[];
    for (final e in edits) {
      final raw = e.rawLines.join();
      final endings = <LineEnding>[];
      final text = StringBuffer();
      var at = 0;
      for (var i = raw.indexOf('\n'); i >= 0; i = raw.indexOf('\n', at)) {
        final crlf = i > at && raw.codeUnitAt(i - 1) == 0x0D;
        text
          ..write(raw.substring(at, crlf ? i - 1 : i))
          ..write('\n');
        endings.add(crlf ? LineEnding.crlf : LineEnding.lf);
        at = i + 1;
      }
      text.write(raw.substring(at));
      changes.add(
        Change(
          startOf(e.fromLine),
          startOf(e.toLine),
          text.toString(),
          endings: endings,
        ),
      );
    }
    return DocText(ChangeSet(changes, doc.length).apply(doc));
  }
}
