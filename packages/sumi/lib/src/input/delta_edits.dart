import 'package:flutter/services.dart';
import 'package:sumi/src/change/change_set.dart';
import 'package:sumi/src/state/commands.dart';
import 'package:sumi/src/state/ime_window.dart';
import 'package:sumi/src/state/indent.dart';
import 'package:sumi/src/state/model.dart';
import 'package:sumi/src/state/selection.dart';
import 'package:sumi/src/state/state.dart';
import 'package:sumi/src/text/document.dart';
import 'package:sumi/src/text/pos.dart';
import 'package:sumi/src/widget/controller.dart';

// What the input client does with an input method's deltas (B.9.1): each
// one, on the window the engine holds, becomes one transaction on the
// document at `window.start + o`; a line break in it runs the newline
// command; composing goes through `Transaction.composing` and stays out
// of history until it ends. Internal.

/// A line break an input method may insert: `\n`, a CRLF or a lone CR
/// (Windows), each one break, or U+2028 from ⌃⏎ (H6).
final RegExp _breaks = RegExp('\r\n|[\r\n\u2028]');

/// The document each model's open composition started on, to tell a
/// composition cancelled back to it (nothing recorded) from a commit.
final Expando<CodeDocument> _composeStart = Expando('composition start');

/// [w] as the engine holds it.
TextEditingValue valueOf(ImeWindow w) => TextEditingValue(
  text: w.text,
  selection: TextSelection(
    baseOffset: w.selectionStart,
    extentOffset: w.selectionEnd,
  ),
  composing: w.composingStart < 0
      ? TextRange.empty
      : TextRange(start: w.composingStart, end: w.composingEnd),
);

/// The delta that takes [w] to [value]: the units between their common
/// start and end replaced, or a selection-only update when the text is
/// the same. O(window).
TextEditingDelta deltaBetween(ImeWindow w, TextEditingValue value) {
  final old = w.text;
  final text = value.text;
  if (old == text) {
    return TextEditingDeltaNonTextUpdate(
      oldText: old,
      selection: value.selection,
      composing: value.composing,
    );
  }
  var head = 0;
  final shorter = old.length < text.length ? old.length : text.length;
  while (head < shorter && old.codeUnitAt(head) == text.codeUnitAt(head)) {
    head++;
  }
  var tail = 0;
  while (tail < shorter - head &&
      old.codeUnitAt(old.length - 1 - tail) ==
          text.codeUnitAt(text.length - 1 - tail)) {
    tail++;
  }
  return TextEditingDeltaReplacement(
    oldText: old,
    replacementText: text.substring(head, text.length - tail),
    replacedRange: TextRange(start: head, end: old.length - tail),
    selection: value.selection,
    composing: value.composing,
  );
}

/// The window range [d] replaces and the text it puts there; (0, 0, '')
/// for a selection-only update.
(int from, int to, String text) spanOf(TextEditingDelta d) => switch (d) {
  TextEditingDeltaInsertion() => (
    d.insertionOffset,
    d.insertionOffset,
    d.textInserted,
  ),
  TextEditingDeltaDeletion() => (d.deletedRange.start, d.deletedRange.end, ''),
  TextEditingDeltaReplacement() => (
    d.replacedRange.start,
    d.replacedRange.end,
    d.replacementText,
  ),
  _ => (0, 0, ''),
};

/// Applies [d], made on [w], to [controller]'s document as one
/// transaction: its range and selection at `w.start + o`, its composing
/// range as the model's (`EditEvent.compose`), a composition it ends
/// recorded as one typing step, or nothing when it was cancelled back to
/// where it started. A delta that replaces the whole of a selection the
/// window clips and opens no composition is typing over the real
/// selection, all of it. Returns the window the engine now holds, or null
/// when the document took something else (a line break ran the newline
/// command, or the selection went whole), so the window is sent again.
ImeWindow? applyDelta(
  CodeTextController controller,
  ImeWindow w,
  TextEditingDelta d, {
  bool more = false,
}) {
  final (from, to, text) = spanOf(d);
  final model = modelOf(controller);
  final state = model.state;
  final next = d.apply(valueOf(w));
  final c = next.composing;
  final composes = c.isValid && !c.isCollapsed;
  // Typing over a selection the window clips (select all in a big file,
  // then a key): the whole selection goes, as in any text field. Only a
  // reconversion, which opens a composition, keeps to the clipped part.
  final real = state.selection.primary;
  final (lo, hi) = w.selectionStart <= w.selectionEnd
      ? (w.selectionStart, w.selectionEnd)
      : (w.selectionEnd, w.selectionStart);
  final overClipped =
      from < to &&
      from == lo &&
      to == hi &&
      (w.start + from != real.start || w.start + to != real.end);
  if (overClipped && !composes && !state.isComposing) {
    typeAt(controller, real.start, real.end, text);
    return null;
  }
  if (text.contains(_breaks)) {
    // A delta after this one in the same batch is built on the engine's
    // text after the break, so the break then goes in as sent (no indent)
    // and the engine and the document stay one, unit for unit (a CR's
    // two units would not: that one is re-sent, the rest stale).
    final asSent = more && !text.contains('\r');
    typeAt(controller, w.start + from, w.start + to, text, indent: !asSent);
    return asSent ? _windowOf(w, next) : null;
  }
  final changes = from == to && text.isEmpty
      ? null
      : ChangeSet([
          Change(w.start + from, w.start + to, text),
        ], state.doc.length);
  final s = next.selection;
  final selection = s.isValid
      ? CodeSelection.single(
          SelectionRange(w.start + s.baseOffset, w.start + s.extentOffset),
        )
      : null;
  if (changes == null &&
      !composes &&
      !state.isComposing &&
      (selection == null || selection == state.selection)) {
    return _windowOf(w, next);
  }
  if (composes && !state.isComposing) _composeStart[model] = state.doc;
  final composing = composes
      ? CodeRange(w.start + c.start, w.start + c.end)
      : null;
  var tr = state.update(
    changes: changes,
    selection: selection,
    composing: composing,
    clearComposing: !composes,
    event: _eventOf(d, composes: composes, wasComposing: state.isComposing),
    scrollIntoView: changes != null,
  );
  if (state.isComposing && !composes) {
    final start = _composeStart[model];
    _composeStart[model] = null;
    if (start != null && tr.after.doc.sameText(start)) {
      // Cancelled back to where it started: history keeps nothing.
      tr = state.update(
        changes: changes,
        selection: selection,
        clearComposing: true,
        event: EditEvent.compose,
        addToHistory: false,
      );
    }
  }
  _dispatch(model, tr);
  return _windowOf(w, next);
}

EditEvent _eventOf(
  TextEditingDelta d, {
  required bool composes,
  required bool wasComposing,
}) {
  if (composes || wasComposing) return EditEvent.compose;
  return switch (d) {
    TextEditingDeltaDeletion() => EditEvent.deleteBack,
    TextEditingDeltaNonTextUpdate() => EditEvent.select,
    _ => EditEvent.type,
  };
}

ImeWindow _windowOf(ImeWindow w, TextEditingValue v) => ImeWindow(
  start: w.start,
  text: v.text,
  selectionStart: v.selection.baseOffset,
  selectionEnd: v.selection.extentOffset,
  composingStart: v.composing.isValid && !v.composing.isCollapsed
      ? v.composing.start
      : -1,
  composingEnd: v.composing.isValid && !v.composing.isCollapsed
      ? v.composing.end
      : -1,
);

/// [text] typed at the selection: a stale delta's insertion (B.9.1).
void insertAtSelection(CodeTextController controller, String text) {
  final r = modelOf(controller).selection.primary;
  typeAt(controller, r.start, r.end, text);
}

/// [text] in place of [from]..[to] as typed: a composition open is ended
/// first (one typing step), then the text before each line break is
/// inserted and each break runs the newline command with indent on the
/// real selection (part A's `insertNewlineAndIndent`, the split line's
/// own ending; the model opens a fold the break lands under, B-D9).
/// Without [indent] each break goes in alone, with the split line's own
/// ending, as the input method sent it.
void typeAt(
  CodeTextController controller,
  int from,
  int to,
  String text, {
  bool indent = true,
}) {
  final model = modelOf(controller);
  final parts = text.split(_breaks);
  final state = model.state;
  final first = parts.first;
  final changes = from == to && first.isEmpty
      ? null
      : ChangeSet([Change(from, to, first)], state.doc.length);
  final caret = CodeSelection.caret(from + first.length);
  if (changes != null || state.isComposing || state.selection != caret) {
    _composeStart[model] = null;
    _dispatch(
      model,
      state.update(
        changes: changes,
        selection: caret,
        clearComposing: true,
        event: state.isComposing
            ? EditEvent.compose
            : (changes == null ? EditEvent.select : EditEvent.type),
        scrollIntoView: true,
      ),
    );
  }
  for (final part in parts.skip(1)) {
    indent ? _newline(controller) : _run(model, _plainBreak);
    if (part.isNotEmpty) _run(model, (s) => insertText(s, part));
  }
}

/// One break at the selection with the split line's own ending, the
/// caret after it (a `newline` step, so the model opens a fold it lands
/// under, B-D9).
Transaction? _plainBreak(CodeState s) {
  final doc = s.doc;
  final r = s.selection.primary;
  final ending = splitEnding(doc, doc.posAt(r.end).line);
  return s.update(
    changes: ChangeSet([
      Change(r.start, r.end, '\n', endings: [ending]),
    ], doc.length),
    selection: CodeSelection.caret(r.start + 1),
    event: EditEvent.newline,
    scrollIntoView: true,
  );
}

void _newline(CodeTextController controller) {
  final model = modelOf(controller);
  _run(model, (s) => insertNewlineAndIndent(s, indent: model.indent));
}

/// Ends [model]'s open composition where it stands: its text kept as
/// typed, one typing step (or nothing, when nothing is marked).
void endCompositionHere(CodeModel model) {
  _composeStart[model] = null;
  if (!model.isComposing) return;
  _dispatch(
    model,
    model.state.update(clearComposing: true, event: EditEvent.compose),
  );
}

/// How many transactions the input client's own paths dispatched on each
/// model, so the client tells its own update from one a listener made in
/// the middle of it (a host's re-read when a composition ends).
final Expando<int> _own = Expando('own dispatches');

/// The input client's own dispatches on [model] so far.
int ownDispatches(CodeModel model) => _own[model] ?? 0;

bool _dispatch(CodeModel model, Transaction tr) {
  _own[model] = ownDispatches(model) + 1;
  return model.dispatch(tr);
}

bool _run(CodeModel model, Command command) {
  final tr = command(model.state);
  return tr != null && _dispatch(model, tr);
}
