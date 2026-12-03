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
    // C.2's copy: the selection with breaks as \n, whatever the file's
    // endings; ⌘C in read-only mode; an empty selection copies nothing.
    testWidgets(r'copies the selection with \n breaks', (t) async {
      final copied = _clipboard(t);
      final c = testController('one\r\ntwo\r\nthree\n');
      await pumpFocused(t, c);
      c.selection = CodeSelection.single(
        SelectionRange(1, c.document.lineStart(2) + 3),
      );
      await t.pump();
      expect(c.selectedText, 'ne\ntwo\nthr');
      await press(t, LogicalKeyboardKey.keyC, meta: true);
      expect(copied, ['ne\ntwo\nthr']);
      caretAt(c, 2);
      await c.copy();
      expect(copied, hasLength(1));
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
  }, skip: 'lane (c)');
}
