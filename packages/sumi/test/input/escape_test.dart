import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sumi/sumi.dart';

import '../support/widget/deltas.dart';
import '../support/widget/editing.dart';
import '../support/widget/keys.dart';
import '../support/widget/surface.dart';

// Escape on macOS editable (B.9.4): the key goes to AppKit, which sends
// cancelOperation: back; that runs onEscape, or DismissIntent without
// one. While composing the input method has it, and nothing runs.

Future<CodeTextController> _view(
  WidgetTester t, {
  VoidCallback? onEscape,
  void Function()? onDismiss,
}) async {
  final c = testController('alpha\nbeta', readOnly: false);
  final focus = FocusNode();
  addTearDown(focus.dispose);
  await pumpOnSurface(
    t,
    Actions(
      actions: {
        DismissIntent: CallbackAction<DismissIntent>(
          onInvoke: (_) => onDismiss?.call(),
        ),
      },
      child: CodeText(
        controller: c,
        theme: testTheme(),
        focusNode: focus,
        onEscape: onEscape,
      ),
    ),
  );
  focus.requestFocus();
  await t.pump();
  await t.pump();
  return c;
}

void main() {
  group('B-ESC-1', () {
    // cancelOperation: runs onEscape once, from the key and from ⌘.;
    // while composing, nothing runs.
    testWidgets('cancel operation', (t) async {
      if (kIsWeb) return;
      var escapes = 0;
      final c = await _view(t, onEscape: () => escapes++);
      await press(t, LogicalKeyboardKey.escape);
      expect(escapes, 1);
      await selectors(t, ['cancelOperation:']);
      expect(escapes, 2);
      await press(t, LogicalKeyboardKey.period, meta: true);
      expect(escapes, 3);
      caretAt(c, 2);
      await t.pump();
      await compose(t, 'か');
      await press(t, LogicalKeyboardKey.escape);
      expect(escapes, 3);
      expect(c.isComposing, isTrue);
    }, variant: onMac);

    // With no onEscape the view invokes DismissIntent from its context.
    testWidgets('dismiss without a callback', (t) async {
      if (kIsWeb) return;
      var dismissed = 0;
      await _view(t, onDismiss: () => dismissed++);
      await press(t, LogicalKeyboardKey.escape);
      expect(dismissed, 1);
    }, variant: onMac);
  });
}
