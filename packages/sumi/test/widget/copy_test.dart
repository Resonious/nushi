import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sumi/sumi.dart';

import '../support/widget/keys.dart';
import '../support/widget/surface.dart';

/// What the app put on the clipboard, in order.
List<String> _clipboard(WidgetTester t) {
  final copied = <String>[];
  t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
    SystemChannels.platform,
    (call) async {
      if (call.method == 'Clipboard.setData') {
        copied.add(
          (call.arguments as Map<Object?, Object?>)['text']! as String,
        );
      }
      return null;
    },
  );
  addTearDown(
    () => t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      null,
    ),
  );
  return copied;
}

void main() {
  group('copy', () {
    // C.2's copy, H19: the selection with each break as the file has it;
    // ⌘C in read-only mode; an empty selection copies nothing.
    testWidgets("copies the file's own line endings", (t) async {
      final copied = _clipboard(t);
      final c = testController('one\r\ntwo\r\nthree\n');
      await pumpFocused(t, c);
      c.selection = CodeSelection.single(
        SelectionRange(1, c.document.lineStart(2) + 3),
      );
      await t.pump();
      expect(c.selectedText, 'ne\r\ntwo\r\nthr');
      await press(t, LogicalKeyboardKey.keyC, meta: true);
      expect(copied, ['ne\r\ntwo\r\nthr']);
      caretAt(c, 2);
      await c.copy();
      expect(copied, hasLength(1));
    }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));

    // H19: LF stays LF, and a mixed file keeps each line's own ending,
    // a selection ending at a line's start included.
    testWidgets('copies LF and mixed endings as they are', (t) async {
      final copied = _clipboard(t);
      final lf = testController('alpha\nbeta\ngamma');
      await pumpFocused(t, lf);
      lf.selection = const CodeSelection.single(SelectionRange(2, 13));
      await lf.copy();
      final mixed = testController('red\r\ngreen\nblue\r\nwhite');
      await pumpFocused(t, mixed);
      final doc = mixed.document;
      mixed.selection = CodeSelection.single(
        SelectionRange(0, doc.lineStart(3)),
      );
      await mixed.copy();
      mixed.selection = CodeSelection.single(
        SelectionRange(doc.lineStart(1) + 2, doc.length),
      );
      await mixed.copy();
      expect(copied, [
        'pha\nbeta\nga',
        'red\r\ngreen\nblue\r\n',
        'een\nblue\r\nwhite',
      ]);
    }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));

    testWidgets('Ctrl+C and Ctrl+Insert copy on Linux', (t) async {
      final copied = _clipboard(t);
      final c = testController('alpha beta');
      await pumpFocused(t, c);
      c.selection = const CodeSelection.single(SelectionRange(0, 5));
      await t.pump();
      await press(t, LogicalKeyboardKey.keyC, control: true);
      await press(t, LogicalKeyboardKey.insert, control: true);
      expect(copied, ['alpha', 'alpha']);
    }, variant: TargetPlatformVariant.only(TargetPlatform.linux));
  });
}
