import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:nushi/editor/edit_buffer.dart';
import 'package:nushi/editor/indent_guides.dart' show indents;
import 'package:nushi/editor/re_edit_spans.dart';
import 'package:nushi/settings/settings.dart' show tabSize;
import 'package:re_editor/re_editor.dart';
import 'package:sumi/core.dart' show ExternalHistory, IndentUnit, LineEdit;

/// Today's editing engine behind the seam (spec C.1.6): re_editor's
/// [controller], with `\n` line ends (the file's one ending is
/// `FileCodec.crlf`'s), clean by comparing the whole text with the saved
/// one on each change, and every change from disk clearing undo, exactly
/// as `FileEdit` did before the seam. Goes at S6.
final class ReEditBuffer implements EditBuffer {
  /// The buffer of [controller], whose text the disk had ([saved],
  /// `\n`-ended), indenting by [indentBy].
  new(
    this.controller, {
    required String saved,
    required IndentUnit indentBy,
    this.spans,
  }) : _base = saved,
       _indent = indentBy,
       _lines = controller.codeLines {
    _clean.value = _now == _base;
    controller.addListener(_changed);
  }

  /// The buffer of [path]'s [text] (`\n`-ended), as `FileEdit` made its
  /// editor before the seam: coloured by its syntax ([spans]), indenting
  /// with tabs by [tabs], else by the step its lines indent by ([indents];
  /// Tab size where nothing tells).
  factory forFile(String path, String text, {required bool tabs}) {
    final spans = ReEditSpans(path);
    final controller = spans.controller = CodeLineEditingController(
      codeLines: CodeLines.fromText(text),
      options: CodeLineOptions(
        indentSize: indents(text.split(_lineBreak), tabSize.value).unit,
      ),
      spanBuilder: spans.span,
    );
    spans.highlight();
    return ReEditBuffer(
      controller,
      saved: text,
      indentBy: tabs
          ? const IndentUnit.tabs()
          : IndentUnit.spaces(controller.options.indentSize),
      spans: spans,
    );
  }

  /// Its syntax colours, highlighted again after each change; null: none.
  final ReEditSpans? spans;

  /// re_editor's controller: the text, the selection and the history.
  final CodeLineEditingController controller;

  String _base;
  IndentUnit _indent;
  CodeLines _lines;
  bool _readOnly = false;
  final ValueNotifier<bool> _clean = ValueNotifier(true);
  final ValueNotifier<bool> _composing = ValueNotifier(false);

  String get _now => controller.codeLines.asString(TextLineBreak.lf);

  void _changed() {
    if (!identical(controller.codeLines, _lines)) {
      _lines = controller.codeLines;
      _clean.value = _now == _base;
      spans?.changed();
    }
    _composing.value = controller.isComposing;
  }

  @override
  EditText get text => ReText(_now);

  @override
  bool get isClean => _clean.value;

  @override
  ValueListenable<bool> get clean => _clean;

  @override
  void markSaved(EditText written) {
    _base = (written as ReText).value;
    _clean.value = _now == _base;
  }

  /// Applies [edits] to the text and puts the result in as [replaceAll]
  /// does: the history goes, as with every change from disk today.
  @override
  void applyExternal(
    List<LineEdit> edits, {
    ExternalHistory history = ExternalHistory.keepMapped,
  }) {
    final lines = _now.split('\n');
    // From the last edit up, so earlier line numbers stay put.
    final sorted = [...edits]..sort((a, b) => b.fromLine - a.fromLine);
    for (final e in sorted) {
      final raw = e.rawLines.join();
      final added = raw.isEmpty
          ? const <String>[]
          : (raw.endsWith('\n') ? raw.substring(0, raw.length - 1) : raw).split(
              '\n',
            );
      lines.replaceRange(e.fromLine, e.toLine, added);
    }
    replaceAll(lines.join('\n'));
  }

  /// Puts [raw] (`\n` ends) in as a change from outside: the cursor on
  /// its line and column as near as there are, and no undo past it, so ⌘Z
  /// can't take the disk's change back unseen (today's `_take`).
  @override
  void replaceAll(
    String raw, {
    ExternalHistory history = ExternalHistory.keepMapped,
  }) {
    final at = controller.selection;
    final lines = CodeLines.fromText(raw);
    final line = min(at.extentIndex, lines.length - 1);
    final column = min(at.extentOffset, lines[line].length);
    controller
      ..value = CodeLineEditingValue(
        codeLines: lines,
        selection: CodeLineSelection.collapsed(index: line, offset: column),
      )
      ..clearHistory();
    _changed();
  }

  /// re_editor has no way to end a composition from outside: nothing.
  @override
  void commitComposing() {}

  @override
  bool get isComposing => controller.isComposing;

  @override
  ValueListenable<bool> get composingListenable => _composing;

  @override
  bool get readOnly => _readOnly;

  @override
  set readOnly(bool value) => _readOnly = value;

  @override
  IndentUnit get indent => _indent;

  @override
  set indent(IndentUnit value) => _indent = value;

  @override
  bool get canUndo => controller.canUndo;

  @override
  bool get perLineEndings => false;

  @override
  void dispose() {
    spans?.dispose();
    controller
      ..removeListener(_changed)
      ..dispose();
    _clean.dispose();
    _composing.dispose();
  }
}

/// A `\n`-ended text as re_editor's engine has it: what its buffer gives
/// and takes as a snapshot, or a version from disk as a base.
final class ReText implements EditText {
  /// [value] as a snapshot.
  const new(this.value);

  /// The text, `\n` line ends.
  final String value;

  @override
  Iterable<String> rawChunks() => [value];

  @override
  List<String> rawLines() {
    final lines = value.split('\n');
    final last = lines.removeLast();
    return [for (final l in lines) '$l\n', last];
  }

  @override
  bool sameRaw(String raw) => raw == value;
}

/// A line's end, LF or CRLF.
final _lineBreak = RegExp(r'\r?\n');
