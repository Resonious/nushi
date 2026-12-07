import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:nushi/composer/replies.dart' show ReplyBox;
import 'package:nushi/editor/source_editor.dart' show passing;
import 'package:nushi/editor/source_menu.dart' show SourceActions;
import 'package:nushi/editor/source_reply.dart' show SourceReply;
import 'package:nushi/editor/sumi_theme.dart' show codeTextTheme;
import 'package:nushi/flutter_ui.dart';
import 'package:sumi/sumi.dart';

import 'fake_daemon.dart';
import 'file_edit_helpers.dart';
import 'harness.dart';
import 'ime_helpers.dart';

// The editable code view in the Files pane (spec C.1.3, S4): the focus
// checks learn `CodeText.readOnlyAt` (SV2), and a keystroke rebuilds
// nothing but the render box and, when clean flips, the tab's dot (K19).

void main() {
  setUpAll(loadFonts);

  group('editable code view', () {
    // SV2: focus moving into a read-only code view passes (no save); into
    // an editable one it does not.
    testWidgets('focus into a read-only code view passes', (tester) async {
      final readOnly = CodeTextController('read only', readOnly: true);
      final editable = CodeTextController('editable', readOnly: false);
      addTearDown(readOnly.dispose);
      addTearDown(editable.dispose);
      final a = FocusNode();
      final b = FocusNode();
      addTearDown(a.dispose);
      addTearDown(b.dispose);
      late BuildContext at;
      await tester.pumpWidget(
        themed(
          Builder(
            builder: (context) {
              at = context;
              return Column(
                children: [
                  Expanded(
                    child: CodeText(
                      controller: readOnly,
                      theme: codeTextTheme(context),
                      focusNode: a,
                    ),
                  ),
                  Expanded(
                    child: CodeText(
                      controller: editable,
                      theme: codeTextTheme(context),
                      focusNode: b,
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      );
      final route = ModalRoute.of(at);
      expect(passing(a, route), isTrue);
      expect(passing(b, route), isFalse);
    }, variant: onMac);

    // A file's reply box over its selection gives the focus back, so it
    // passes; the transcript's or a pull request's takes the keys.
    testWidgets("a file's reply box passes, another's does not", (
      tester,
    ) async {
      final c = CodeTextController('read only', readOnly: true);
      addTearDown(c.dispose);
      Widget box() =>
          ReplyBox(quote: 'a quote', onReply: (_) {}, onClose: () {});
      for (final inFile in [false, true]) {
        await tester.pumpWidget(
          themed(
            inFile
                ? SourceReply(
                    controller: c,
                    actions: SourceActions(
                      folder: '/work/sample',
                      path: '/work/sample/a.py',
                      onQuote: (_) => true,
                      onReveal: () {},
                      onOpen: () {},
                    ),
                    child: box(),
                  )
                : box(),
          ),
        );
        await tester.pumpAndSettle();
        final f = tester
            .state<EditableTextState>(find.byType(EditableText))
            .widget
            .focusNode;
        expect(passing(f, ModalRoute.of(f.context!)), inFile);
      }
    }, variant: onMac);
  });

  group('editable code view in the pane', () {
    // K19: a keystroke rebuilds at most one element outside the render
    // box, the tab's dot, and only when clean flips.
    testWidgets('a keystroke rebuilds nothing around the view', (tester) async {
      final (d, _) = await openSumiEditor(tester, {
        'main.go': utf8.encode(goSource),
      });
      await focusSumi(tester, offset: 0);
      // Rebuilt, not built for the first time (the dot's own widgets come
      // with it): an element that was there before the key.
      var before = <Element>{};
      final rebuilt = <Widget>[];
      debugOnRebuildDirtyWidget = (e, _) {
        if (before.contains(e)) rebuilt.add(e.widget);
      };
      addTearDown(() => debugOnRebuildDirtyWidget = null);
      before = tester.allElements.toSet();
      await typeDeltas(tester, 'a');
      expect(
        rebuilt.where((w) => w is! CodeText),
        hasLength(lessThanOrEqualTo(1)),
        reason: 'the dot appears: $rebuilt',
      );
      rebuilt.clear();
      before = tester.allElements.toSet();
      await typeDeltas(tester, 'b');
      expect(rebuilt.where((w) => w is! CodeText), isEmpty, reason: '$rebuilt');
      await endEditor(tester, d);
    }, variant: onMac);
  });
}
