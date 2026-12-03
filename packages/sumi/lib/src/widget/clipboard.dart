import 'package:flutter/services.dart';
import 'package:sumi/src/state/model.dart';
import 'package:sumi/src/text/line_ending.dart';

// The controller's clipboard half (B.12.2): what copy takes and the
// clipboard calls. Lane (c) fills copy at S2; cut and paste are S4's.
// The signatures are frozen at S2.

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
/// before the clipboard write completes; nothing when read-only (S4).
Future<void> cutSelection(CodeModel model) async {}

/// Reads the clipboard, then inserts at the selection current at
/// completion as one `paste` transaction, unless the model is read-only,
/// composing or disposed by then (S4).
Future<void> pasteClipboard(CodeModel model) async {}
