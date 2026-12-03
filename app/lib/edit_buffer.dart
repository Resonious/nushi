import 'package:flutter/foundation.dart';
import 'package:sumi/core.dart' show ExternalHistory, IndentUnit, LineEdit;

// Where the two editing engines meet while the switch lives (spec C.1.6,
// S4 to S6): `FileEdit` keeps its save session (base, conflicts, bars,
// triggers, daemon calls) and reaches the text only through an
// EditBuffer, re_editor's (`re_edit_buffer.dart`) or sumi's
// (`code_edit_buffer.dart`), picked when the edit is made. All three
// files go at S6, where `FileEdit` holds a `CodeTextController` directly.

/// One version of a buffer's text: what a save writes and a merge reads.
/// An O(1) snapshot; it never changes.
abstract interface class EditText {
  /// The text in pieces whose concatenation is the file's text, each line
  /// with its own ending on the new engine (W1: a save encodes them
  /// without joining the whole text, K12), `\n` ends on re_editor's.
  Iterable<String> rawChunks();

  /// The lines, each with its terminator (only the last may lack one), as
  /// a dirty merge reads them (C13). O(lines).
  List<String> rawLines();

  /// Whether the text is [raw] exactly, without building a string of the
  /// whole (D5: the disk has the editor's text). O(length).
  bool sameRaw(String raw);
}

/// The members `FileEdit` uses of its editing engine (spec C.1.6), with
/// the save contract each keeps (C.1.2, probe-save-contract). Nothing here
/// reads or writes a file: `FileEdit` does, through the daemon.
abstract interface class EditBuffer {
  /// The text now, as a snapshot (a save takes it before its write, D4).
  EditText get text;

  /// Whether the text equals the saved snapshot (D1): typing then
  /// deleting the same text is clean again. Never a whole-text join per
  /// keystroke on the new engine (D2, K6).
  bool get isClean;

  /// [isClean], notifying only when it flips: the tab's dot (D6).
  ValueListenable<bool> get clean;

  /// The disk now holds [written], a snapshot [text] gave (D4, D5): the
  /// base for [isClean]. A later edit leaves the buffer unclean.
  void markSaved(EditText written);

  /// A dirty merge from disk (C5): [edits] in the current text's lines,
  /// raw lines with their terminators, as one change from outside that
  /// keeps the caret's line and column (C4). The new engine keeps older
  /// undo steps it does not touch (C9); re_editor's clears its history,
  /// as today. The new engine throws `StateError` while composing (C8):
  /// `FileEdit` holds a change from disk until [composingListenable] says
  /// the composition ended, and a user action calls [commitComposing]
  /// first.
  void applyExternal(
    List<LineEdit> edits, {
    ExternalHistory history = ExternalHistory.keepMapped,
  });

  /// A clean change from disk (C4), or Use theirs with
  /// `ExternalHistory.clear` (C7): [raw] in place of the text, the caret
  /// kept on its line and column, no undo back past it on re_editor's
  /// engine. The new engine throws `StateError` while composing (C8).
  void replaceAll(
    String raw, {
    ExternalHistory history = ExternalHistory.keepMapped,
  });

  /// Commits an open composition (one typing step) and ends it in the
  /// input method; nothing when none is open (C8, C-D19).
  void commitComposing();

  /// Whether an input method is composing in the text now.
  bool get isComposing;

  /// [isComposing], notifying when a composition starts and ends.
  ValueListenable<bool> get composingListenable;

  /// Whether editing is refused (R2 to R7): turning read-only keeps the
  /// unsaved text and still copies; Cut, Paste, Tab, ⇧Tab and Return do
  /// nothing.
  bool get readOnly;
  set readOnly(bool value);

  /// How Tab, ⇧Tab and Return indent (T1, T2): tabs for a Makefile,
  /// `*.mk` or Go file, else the file's detected unit, worked out again on
  /// each new base.
  IndentUnit get indent;
  set indent(IndentUnit value);

  /// Whether there is a step to undo (tests of C9 and C7 read it).
  bool get canUndo;

  /// Whether each line keeps its own ending (the new engine: mixed
  /// endings are editable, R6, R10), or the text has `\n` ends and the
  /// file one ending kept in `FileCodec.crlf` (re_editor's). Fixed when
  /// the buffer is made; every `decodeFile` and `notEditable` call of its
  /// `FileEdit` passes it (C-D18).
  bool get perLineEndings;

  /// Lets go of the engine's controller and its listeners.
  void dispose();
}
