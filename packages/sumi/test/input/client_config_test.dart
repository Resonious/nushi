import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/widget/editing.dart';
import '../support/widget/surface.dart';

void main() {
  group('B-IME-1', () {
    // The configuration sent on attach is B.9.1's on every OS: multiline,
    // newline action, deltas, nothing that rewrites code; the order is
    // attach, geometry, the window, then show, as EditableText does.
    testWidgets(
      'config',
      (t) async {
        // The web is read-only (decision 4).
        if (kIsWeb) return;
        final log = t.testTextInput.log;
        final before = log.length;
        final c = await pumpEditable(t, 'alpha\nbeta');
        final calls = [for (final m in log.skip(before)) m.method];
        expect(calls.first, 'TextInput.setClient');
        final setClient = log.skip(before).first;
        final config =
            (setClient.arguments as List<Object?>)[1]! as Map<Object?, Object?>;
        expect(
          (config['inputType']! as Map)['name'],
          'TextInputType.multiline',
        );
        expect(config['inputAction'], 'TextInputAction.newline');
        expect(config['enableDeltaModel'], isTrue);
        expect(config['readOnly'], isFalse);
        expect(config['autocorrect'], isFalse);
        expect(config['enableSuggestions'], isFalse);
        expect(config['smartDashesType'], '0');
        expect(config['smartQuotesType'], '0');
        expect(config['textCapitalization'], 'TextCapitalization.none');
        expect(config['viewId'], t.view.viewId);
        final geometry = calls.indexOf('TextInput.setEditableSizeAndTransform');
        final state = calls.indexOf('TextInput.setEditingState');
        final show = calls.indexOf('TextInput.show');
        expect(geometry, greaterThan(0));
        expect(state, greaterThan(geometry));
        expect(show, greaterThan(state));
        expect(c.readOnly, isFalse);
      },
      variant: const TargetPlatformVariant({
        TargetPlatform.macOS,
        TargetPlatform.linux,
        TargetPlatform.windows,
      }),
    );
  });

  group('B.9.1', () {
    // Read-only opens no connection: no input method, no soft keyboard.
    testWidgets('no connection when read-only', (t) async {
      final c = testController('alpha');
      final before = t.testTextInput.log.length;
      final focus = FocusNode();
      addTearDown(focus.dispose);
      await pumpCode(t, c, focusNode: focus);
      focus.requestFocus();
      await t.pump();
      expect(
        inputCalls(t, from: before).map((m) => m.method),
        isNot(contains('TextInput.setClient')),
      );
      expect(t.testTextInput.hasAnyClients, isFalse);
    }, variant: macAndLinux);
  });

  group('B.9.1, mounted focused', () {
    // A view mounted on a node that already has focus is editable and
    // focused from its first frame: the connection opens then.
    testWidgets('a node focused before the view', (t) async {
      // The web is read-only (decision 4).
      if (kIsWeb) return;
      final node = FocusNode();
      addTearDown(node.dispose);
      await pumpOnSurface(t, Focus(focusNode: node, child: const SizedBox()));
      node.requestFocus();
      await t.pump();
      expect(node.hasFocus, isTrue);
      final c = testController('alpha', readOnly: false);
      await pumpCode(t, c, focusNode: node);
      expect(node.hasFocus, isTrue);
      expect(t.testTextInput.hasAnyClients, isTrue);
    });
  });
}
