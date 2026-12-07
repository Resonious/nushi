import 'dart:async';

import 'package:connectrpc/connect.dart';
import 'package:diff_view/diff_view.dart' show TextDiff;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nushi/changes/changes_span.dart';
import 'package:nushi/changes/changes_view.dart';
import 'package:nushi/changes/hunk_stage.dart';
import 'package:nushi/chats/chat.dart';
import 'package:nushi/daemon/daemon.dart';
import 'package:nushi/flutter_ui.dart';
import 'package:nushi/gen/nushi/v1/nushi.pb.dart';
import 'package:nushi/theme/theme.dart';

import 'fake_daemon.dart';
import 'harness.dart';

const _old = 'let a = 1\nb\nc\nd\ne\nf\ng\nlet h = 8\n';
const _new = 'let a = 2\nb\nc\nd\ne\nf\ng\nlet h = 9\n';

/// The file as the daemon reads it: [staged] its index's share, [token]
/// what it names (`hunks`), '' for a file that stages only whole.
FileChange _file({String staged = '', String token = 'tok-1'}) => FileChange(
  path: 'src/wait.ts',
  status: 'modified',
  oldText: _old,
  newText: _new,
  added: 2,
  removed: 2,
  staged: staged,
  hunks: token,
);

/// A Changes view on Uncommitted whose daemon answers with [files] (read
/// again at each GetDiff) and [more]; the requests made.
Future<(Daemon, List<Object?>)> _view(
  WidgetTester tester,
  FileChange Function() files, {
  Object? Function(Object? input)? more,
  Size size = const Size(1100, 600),
  Brightness brightness = Brightness.dark,
}) async {
  viewport(tester, size, brightness: brightness);
  final asked = <Object?>[];
  final fake = FakeDaemon([])
    ..answer = (input) {
      asked.add(input);
      if (more?.call(input) case final got?) return got;
      return switch (input) {
        GetFolderStatusRequest() => GetFolderStatusResponse(
          git: true,
          branch: 'wait-fix',
          defaultBase: 'main',
        ),
        GetDiffRequest() => GetDiffResponse(files: [files()], index: 'i'),
        _ => null,
      };
    };
  final d = await fake.connect(tester);
  final state = ChatState('c', '/x')..scope = Scope.uncommitted.name;
  addTearDown(() => state.scope = null);
  await tester.pumpWidget(
    themed(
      ChangesView(chat: state, daemon: d),
      tokens: brightness == Brightness.dark ? Tokens.dark : Tokens.light,
    ),
  );
  await tester.pumpAndSettle();
  return (d, asked);
}

Finder _control(int block) => find.byKey(ValueKey('block-stage-$block'));

/// Whether block [block]'s control can be seen.
bool _shown(WidgetTester tester, int block) =>
    tester
        .widget<Opacity>(
          find
              .ancestor(of: _control(block), matching: find.byType(Opacity))
              .first,
        )
        .opacity ==
    1;

void main() {
  setUpAll(loadFonts);

  testWidgets('a block shows Stage under the pointer and stages alone', (
    tester,
  ) async {
    var file = _file();
    final (d, asked) = await _view(
      tester,
      () => file,
      more: (input) => switch (input) {
        StageHunksRequest() => () {
          file = _file(staged: 'part', token: 'tok-2');
          return StageHunksResponse(staged: [true, false]);
        }(),
        GetHunksRequest(hunks: 'tok-2') => GetHunksResponse(
          staged: [true, false],
        ),
        _ => null,
      },
    );
    expect(_control(0), findsOne);
    expect(_control(1), findsOne);
    expect(_shown(tester, 0), isFalse, reason: 'unseen at rest');
    expect(find.byKey(const ValueKey('block-staged')), findsNothing);

    final mouse = await addMouse(tester);
    final at = tester.getCenter(_control(0));
    await mouse.moveTo(at);
    await tester.pump();
    expect(_shown(tester, 0), isTrue);
    expect(_shown(tester, 1), isFalse, reason: 'only the block hovered');
    expect(
      find.descendant(of: _control(0), matching: find.text('Stage')),
      findsOne,
    );

    await tester.tapAt(at);
    await tester.pumpAndSettle();
    expect(tester.getCenter(_control(0)), at, reason: "a press doesn't move");
    final stage = asked.whereType<StageHunksRequest>().single;
    expect(stage.folder, '/x');
    expect(stage.path, 'src/wait.ts');
    expect(stage.hunks, 'tok-1');
    expect(stage.pressed, [0]);
    expect(stage.staged, isTrue);
    expect(
      [
        for (final b in stage.blocks)
          (b.oldStart, b.oldEnd, b.newStart, b.newEnd),
      ],
      [(0, 1, 0, 1), (7, 8, 7, 8)],
    );
    // Its state shows: Unstage under the pointer, the chip once it goes.
    expect(
      find.descendant(of: _control(0), matching: find.text('Unstage')),
      findsOne,
    );
    await mouse.moveTo(Offset.zero);
    await tester.pump();
    expect(find.byKey(const ValueKey('block-staged')), findsOne);
    // The list reads the file again: staged in part, its checkbox a dash.
    expect(asked.whereType<GetDiffRequest>().length, greaterThan(1));
    final box = tester.widget<Checkbox>(find.byType(Checkbox).last);
    expect(box.value, isNull);
    d.dispose();
  });

  testWidgets('a staged block reads Staged at rest and unstages', (
    tester,
  ) async {
    final (d, asked) = await _view(
      tester,
      () => _file(staged: 'part'),
      more: (input) => switch (input) {
        GetHunksRequest() => GetHunksResponse(staged: [false, true]),
        StageHunksRequest() => StageHunksResponse(staged: [false, false]),
        _ => null,
      },
    );
    final hunks = asked.whereType<GetHunksRequest>().single;
    expect(hunks.hunks, 'tok-1');
    expect(hunks.blocks, hasLength(2));
    expect(find.byKey(const ValueKey('block-staged')), findsOne);
    final chip = tester.getRect(find.byKey(const ValueKey('block-staged')));
    expect(chip.center.dy, closeTo(tester.getCenter(_control(1)).dy, 1));

    final mouse = await addMouse(tester);
    await mouse.moveTo(tester.getCenter(_control(1)));
    await tester.pump();
    expect(find.byKey(const ValueKey('block-staged')), findsNothing);
    await tester.tap(_control(1));
    await tester.pumpAndSettle();
    final press = asked.whereType<StageHunksRequest>().single;
    expect(press.pressed, [1]);
    expect(press.staged, isFalse);
    await mouse.moveTo(Offset.zero);
    await tester.pump();
    expect(find.byKey(const ValueKey('block-staged')), findsNothing);
    d.dispose();
  });

  testWidgets('a press under way stays in sight once the pointer leaves', (
    tester,
  ) async {
    final hold = Completer<StageHunksResponse>();
    final (d, _) = await _view(
      tester,
      () => _file(staged: 'part'),
      more: (input) => switch (input) {
        GetHunksRequest() => GetHunksResponse(staged: [false, true]),
        StageHunksRequest() => hold.future,
        _ => null,
      },
    );
    // The chip is solid: the done ink as its fill.
    final chip = tester.widget<Container>(
      find.byKey(const ValueKey('block-staged')),
    );
    expect((chip.decoration! as BoxDecoration).color, Tokens.dark.done);

    final mouse = await addMouse(tester);
    await mouse.moveTo(tester.getCenter(_control(1)));
    await tester.pump();
    await tester.tap(_control(1));
    await tester.pump(const Duration(seconds: 1));
    await mouse.moveTo(Offset.zero);
    await tester.pump();
    expect(_shown(tester, 1), isTrue, reason: 'its spinner still shows');
    expect(find.byKey(const ValueKey('block-staged')), findsNothing);
    hold.complete(StageHunksResponse(staged: [false, false]));
    await tester.pumpAndSettle();
    expect(_shown(tester, 1), isFalse);
    d.dispose();
  });

  testWidgets('the keyboard reaches a block control, and it shows', (
    tester,
  ) async {
    final (d, _) = await _view(tester, _file);
    expect(_shown(tester, 0), isFalse);
    for (var i = 0; i < 40 && !_shown(tester, 0); i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
    }
    expect(_shown(tester, 0), isTrue);
    d.dispose();
  });

  testWidgets('an index moved since is read again and pressed once more; texts '
      'that moved are refused', (tester) async {
    var file = _file();
    var refusals = 0;
    final (d, asked) = await _view(
      tester,
      () => file,
      more: (input) => switch (input) {
        StageHunksRequest(hunks: 'tok-1') => () {
          refusals++;
          // An agent's git add since the view read it.
          file = _file(staged: 'part', token: 'tok-2');
          throw ConnectException(
            Code.failedPrecondition,
            'the file changed since it was shown; look again',
            metadata: Headers()..add('nushi-reason', 'file_moved'),
          );
        }(),
        StageHunksRequest() => StageHunksResponse(staged: [true, true]),
        GetHunksRequest() => GetHunksResponse(staged: [false, true]),
        _ => null,
      },
    );
    final mouse = await addMouse(tester);
    await mouse.moveTo(tester.getCenter(_control(0)));
    await tester.pump();
    await tester.tap(_control(0));
    await tester.pumpAndSettle();
    expect(refusals, 1);
    expect(
      [for (final s in asked.whereType<StageHunksRequest>()) s.hunks],
      ['tok-1', 'tok-2'],
    );
    expect(
      find.text('the file changed since it was shown; look again'),
      findsNothing,
    );
    d.dispose();
  });

  testWidgets("a work tree that moved since is refused in git's words", (
    tester,
  ) async {
    var file = _file();
    final (d, asked) = await _view(
      tester,
      () => file,
      more: (input) => switch (input) {
        StageHunksRequest() => () {
          // The agent wrote the file since: its blocks aren't the shown.
          file = FileChange(
            path: 'src/wait.ts',
            status: 'modified',
            oldText: _old,
            newText: _new.replaceFirst('d\n', 'let d = 4\n'),
            hunks: 'tok-3',
          );
          throw ConnectException(
            Code.failedPrecondition,
            'the file changed since it was shown; look again',
            metadata: Headers()..add('nushi-reason', 'file_moved'),
          );
        }(),
        _ => null,
      },
    );
    final mouse = await addMouse(tester);
    await mouse.moveTo(tester.getCenter(_control(0)));
    await tester.pump();
    await tester.tap(_control(0));
    await tester.pumpAndSettle();
    expect(asked.whereType<StageHunksRequest>(), hasLength(1));
    expect(
      find.text('the file changed since it was shown; look again'),
      findsOne,
    );
    // The view read the file again: three blocks now.
    expect(_control(2), findsOne);
    d.dispose();
  });

  testWidgets('a file that stages only whole has no block controls', (
    tester,
  ) async {
    final (d, asked) = await _view(tester, () => _file(token: ''));
    expect(_control(0), findsNothing);
    expect(asked.whereType<GetHunksRequest>(), isEmpty);
    d.dispose();
  });

  testWidgets('blocks are the diff document as the daemon reads them', (
    tester,
  ) async {
    expect(
      [
        for (final b in changeBlocks(
          TextDiff.compute('a\nb\nc\n', 'a\nB\nc\nd\n').document,
        ))
          (b.oldStart, b.oldEnd, b.newStart, b.newEnd),
      ],
      [(1, 2, 1, 2), (3, 3, 3, 4)],
    );
  });

  for (final b in renderThemes) {
    renderTest('block staging, ${b.name}', (tester) async {
      final mouse = await addMouse(tester);
      for (final (w, name) in [(1700.0, 'wide'), (720.0, 'narrow')]) {
        final (d, _) = await _view(
          tester,
          () => _file(staged: 'part'),
          size: Size(w, 600),
          brightness: b,
          more: (input) => switch (input) {
            GetHunksRequest() => GetHunksResponse(staged: [true, false]),
            _ => null,
          },
        );
        await mouse.moveTo(tester.getCenter(_control(1)));
        await tester.pump();
        await render(
          tester,
          find.byType(ChangesView),
          'block-stage-$name-${b.name}',
        );
        d.dispose();
      }
    });
  }
}
