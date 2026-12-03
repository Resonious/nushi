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

/// Copies the selected text; nothing when the selection is empty.
Future<void> copySelection(CodeModel model) async {
  final text = selectedTextOf(model);
  if (text.isEmpty) return;
  await Clipboard.setData(ClipboardData(text: text));
}

/// Copies the selected text and deletes it in one `cut` transaction
/// before the clipboard write completes; nothing when the selection is
/// empty, the view reads only, or an input method is composing.
Future<void> cutSelection(CodeModel model) async {
  final r = model.selection.primary;
  if (r.isEmpty || !_editable(model)) return;
  final text = selectedTextOf(model);
  final s = model.state;
  final cut = model.dispatch(
    s.update(
      changes: ChangeSet([Change(r.start, r.end, '')], s.doc.length),
      selection: CodeSelection.caret(r.start),
      event: EditEvent.cut,
      scrollIntoView: true,
    ),
  );
  if (cut) await Clipboard.setData(ClipboardData(text: text));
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
