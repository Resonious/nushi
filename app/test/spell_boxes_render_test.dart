import 'package:diff_view/diff_view.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nushi/changes/diff_box.dart';
import 'package:nushi/changes/review.dart';
import 'package:nushi/changes/review_cards.dart';
import 'package:nushi/composer/replies.dart';
import 'package:nushi/flutter_ui.dart';
import 'package:nushi/gen/nushi/v1/nushi.pb.dart';
import 'package:nushi/github/comment_box.dart';
import 'package:nushi/native/native.dart';
import 'package:nushi/settings/settings.dart';
import 'package:nushi/theme/theme.dart';

import 'fake_daemon.dart' show loadFonts;
import 'harness.dart';
import 'spell_harness.dart';

/// Pictures of spell check in a review comment, a reply and a thread's
/// reply: a misspelt word, its menu open, at a wide and a narrow window.

const _written = 'Please chekc the retry path before this ships. ';

FakeSpeller _speller() => FakeSpeller(
  {'chekc'},
  fixes: const {
    'chekc': ['check', 'cheek', 'chick'],
  },
);

final _change = FileChange(
  path: 'queue/retry.go',
  status: 'modified',
  oldText: 'package queue\n\nfunc retry(n int) int {\n\treturn n\n}\n',
  newText:
      'package queue\n\nfunc retry(n int) int {\n'
      '\tif n > 5 {\n\t\treturn 5\n\t}\n\treturn n + 1\n}\n',
  added: 4,
  removed: 1,
);

/// The window: the app's base, [child] under it.
Widget _window(Widget child) => RepaintBoundary(
  key: const Key('window'),
  child: themed(
    Builder(
      builder: (context) =>
          ColoredBox(color: NushiTheme.of(context).t.base, child: child),
    ),
    banner: false,
  ),
);

/// A box at the window's foot, as a reply or a thread's reply sits.
Widget _atFoot(Widget box, {double? width}) => Column(
  crossAxisAlignment: CrossAxisAlignment.start,
  children: [
    const Spacer(),
    Padding(
      padding: const EdgeInsets.all(24),
      child: width == null ? box : SizedBox(width: width, child: box),
    ),
  ],
);

/// Writes [_written] in the box's [field] and clicks its misspelt word.
Future<void> _writeAndClick(WidgetTester tester, Finder field) async {
  await tester.enterText(field, _written);
  await tester.pump();
  await checked(tester);
  final editable = tester
      .state<EditableTextState>(
        find.descendant(of: field, matching: find.byType(EditableText)),
      )
      .renderEditable;
  final start = _written.indexOf('chekc');
  final rect = editable
      .getBoxesForSelection(
        TextSelection(baseOffset: start, extentOffset: start + 5),
      )
      .first
      .toRect();
  await tester.tapAt(
    editable.localToGlobal(rect.center),
    kind: PointerDeviceKind.mouse,
  );
  await tester.pumpAndSettle();
}

/// Opens a review comment on the diff's first changed line.
Future<void> _openComment(WidgetTester tester) async {
  final c = tester.widget<UnifiedDiff>(find.byType(UnifiedDiff)).controller;
  final row = c.unifiedRows.rowOf(PaneSide.neu, 4);
  final r = c.resources;
  final y =
      c.unifiedGeometry.topOfRow(row) -
      c.unifiedScroll.position.pixels +
      r.lineHeight / 2;
  final at =
      tester.getTopLeft(find.byType(UnifiedDiff)) +
      Offset(r.unifiedGutter.numberRight - 4, y);
  await tester.tapAt(at, kind: PointerDeviceKind.mouse);
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(loadFonts);
  rendersOnly();

  for (final width in [1700.0, 720.0]) {
    final w = width.round();

    renderTest('a review comment in Changes, $w', (tester) async {
      native.speller = _speller();
      diffUnified.value = true;
      addTearDown(() => setComments('c', []));
      viewport(tester, Size(width, 520));
      await tester.pumpWidget(
        _window(
          DiffBox(
            _change,
            fit: false,
            review: (chat: 'c', where: 'uncommitted', agent: 'Claude'),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await _openComment(tester);
      await _writeAndClick(
        tester,
        find.descendant(
          of: find.byType(ReviewCommentBox),
          matching: find.byType(TextField),
        ),
      );
      await render(tester, find.byKey(const Key('window')), 'spell_review_$w');
    }, variant: onMac);

    renderTest('a reply to the transcript, $w', (tester) async {
      native.speller = _speller();
      viewport(tester, Size(width, 360));
      await tester.pumpWidget(
        _window(
          _atFoot(
            ReplyBox(
              quote: 'The retry path gives up after five tries.',
              onReply: (_) {},
              onClose: () {},
            ),
          ),
        ),
      );
      await tester.pump();
      await _writeAndClick(tester, find.byType(TextField));
      await render(tester, find.byKey(const Key('window')), 'spell_reply_$w');
    }, variant: onMac);

    renderTest("a thread's reply, $w", (tester) async {
      native.speller = _speller();
      viewport(tester, Size(width, 360));
      await tester.pumpWidget(
        _window(
          _atFoot(
            CommentBox(
              hint: 'Reply (Markdown)',
              label: 'Reply',
              autofocus: true,
              onCancel: () {},
              onPost: (_) async {},
            ),
          ),
        ),
      );
      await tester.pump();
      await _writeAndClick(tester, find.byType(TextField));
      await render(tester, find.byKey(const Key('window')), 'spell_thread_$w');
    }, variant: onMac);
  }
}
