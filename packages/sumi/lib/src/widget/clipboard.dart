import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:sumi/src/change/change_set.dart';
import 'package:sumi/src/state/commands.dart';
import 'package:sumi/src/state/model.dart';
import 'package:sumi/src/state/selection.dart';
import 'package:sumi/src/state/state.dart';
import 'package:sumi/src/text/line_ending.dart';

// The controller's clipboard half (B.12.2, B-API-10): what copy takes and
// the clipboard calls, in their async order. The web is read-only
// (decision 4), so cut and paste do nothing there.

/// The selected text with each break as the file has it (`\n` or
/// `\r\n`, H19), hidden fold text included, never a chip.
String selectedTextOf(CodeModel model) {
  final r = model.selection.primary;
  final doc = model.doc;
  final first = doc.lineAt(r.start);
  final last = doc.lineAt(r.end);
  if (first == last) return doc.slice(r.start, r.end);
  final out = StringBuffer();
  for (var line = first; line <= last; line++) {
    final start = doc.lineStart(line);
    final from = line == first ? r.start : start;
    final to = line == last ? r.end : start + doc.lineLength(line);
    out.write(doc.slice(from, to));
    if (line < last) {
      out.write(doc.lineEnding(line) == LineEnding.crlf ? '\r\n' : '\n');
    }
  }
  return out.toString();
}

/// Copies the selected text; with nothing selected in an editable view,
/// the caret's logical line with its own ending (the dominant one on the
/// last line), as today's editor and every code editor do (C.2.2 2.6d).
/// A read-only view with nothing selected copies nothing, as before.
Future<void> copySelection(CodeModel model) async {
  final r = model.selection.primary;
  final line = r.isEmpty && !model.readOnly;
  final text = line ? _lineOf(model).text : selectedTextOf(model);
  if (text.isEmpty) return;
  await Clipboard.setData(ClipboardData(text: text));
}

/// Copies the selected text and deletes it in one `cut` transaction
/// before the clipboard write completes; with nothing selected, the
/// caret's line as [copySelection] takes it, deleted with a break (the
/// one before it on the last line), a fold it heads opened first.
/// Nothing when the view reads only or an input method is composing.
Future<void> cutSelection(CodeModel model) async {
  if (!_editable(model)) return;
  final r = model.selection.primary;
  if (r.isEmpty) {
    final line = model.doc.lineAt(r.head);
    if (model.folds.at(line) != null) model.unfold(line);
  }
  final (:text, :from, :to) = r.isEmpty
      ? _lineOf(model)
      : (text: selectedTextOf(model), from: r.start, to: r.end);
  if (from == to) return;
  final s = model.state;
  final cut = model.dispatch(
    s.update(
      changes: ChangeSet([Change(from, to, '')], s.doc.length),
      selection: CodeSelection.caret(from),
      event: EditEvent.cut,
      scrollIntoView: true,
    ),
  );
  if (cut) await Clipboard.setData(ClipboardData(text: text));
}

/// The caret's logical line with its ending, and the range a cut of it
/// deletes: the line and its break, or on the last line the break before
/// it.
({String text, int from, int to}) _lineOf(CodeModel model) {
  final doc = model.doc;
  final line = doc.lineAt(model.selection.primary.head);
  final start = doc.lineStart(line);
  final end = doc.lineEnd(line);
  final ending = switch (doc.lineEnding(line)) {
    LineEnding.none => doc.dominantEnding,
    final e => e,
  };
  final text =
      doc.slice(start, end) + (ending == LineEnding.crlf ? '\r\n' : '\n');
  final last = line + 1 == doc.lineCount;
  return (
    text: text,
    from: last && line > 0 ? start - 1 : start,
    to: last ? end : doc.lineStart(line + 1),
  );
}

/// Reads the clipboard, then inserts at the selection current at
/// completion as one `paste` transaction (its breaks take the dominant
/// ending, A.5), unless the model reads only, is composing or was
/// disposed by then.
Future<void> pasteClipboard(CodeModel model) async {
  if (!_editable(model)) return;
  final data = await Clipboard.getData(Clipboard.kTextPlain);
  final text = data?.text;
  if (text == null || text.isEmpty || !_editable(model)) return;
  // A disposed model refuses the dispatch.
  model.dispatch(insertText(model.state, text, event: EditEvent.paste));
}

/// Whether an edit may land now: not on the web, not read-only, not
/// composing.
bool _editable(CodeModel model) =>
    !kIsWeb && !model.readOnly && !model.isComposing;
