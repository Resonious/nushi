import 'package:flutter/services.dart';
import 'package:sumi/src/state/model.dart';

// The controller's clipboard half (B.12.2): what copy takes and the
// clipboard calls. Lane (c) fills copy at S2; cut and paste are S4's.
// The signatures are frozen at S2.

/// The selected text: `document.slice` with breaks as `\n`, hidden fold
/// text included, never a chip.
String selectedTextOf(CodeModel model) {
  final r = model.selection.primary;
  return model.doc.slice(r.start, r.end);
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
