import 'dart:async';

import 'package:connectrpc/connect.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nushi/changes/changes_bar.dart';
import 'package:nushi/changes/changes_span.dart';
import 'package:nushi/changes/changes_view.dart';
import 'package:nushi/changes/push_button.dart';
import 'package:nushi/changes/review.dart';
import 'package:nushi/chats/chat.dart';
import 'package:nushi/controls/controls.dart';
import 'package:nushi/daemon/daemon.dart';
import 'package:nushi/flutter_ui.dart';
import 'package:nushi/gen/nushi/v1/nushi.pb.dart';
import 'package:nushi/theme/theme.dart';

import 'fake_daemon.dart';
import 'harness.dart';

GetFolderStatusResponse _status({
  int unpushed = 0,
  bool unpublished = false,
  bool toDefault = false,
  String branch = 'quiet-retries',
  String refused = '',
}) => GetFolderStatusResponse(
  git: true,
  branch: branch,
  defaultBase: 'origin/main',
  unpushed: unpushed,
  unpublished: unpublished,
  pushDefault: toDefault,
  pushRefused: refused,
);

/// A Changes view whose folder's status is [status] (read again at each
/// look) and whose PushBranch answers [push], with review comments to
/// send when [send]; the requests made.
Future<(Daemon, List<Object?>)> _view(
  WidgetTester tester,
  GetFolderStatusResponse Function() status, {
  Object? Function(PushBranchRequest)? push,
  Size size = const Size(1100, 500),
  Brightness brightness = Brightness.dark,
  bool send = false,
}) async {
  viewport(tester, size, brightness: brightness);
  final asked = <Object?>[];
  final fake = FakeDaemon([])
    ..answer = (input) {
      asked.add(input);
      return switch (input) {
        GetFolderStatusRequest() => status(),
        GetDiffRequest() => GetDiffResponse(
          index: 'i',
          files: [
            FileChange(
              path: 'src/retry.ts',
              status: 'modified',
              oldText: 'const tries = 3;\nretry();\nretry();\n',
              newText: 'const tries = 5;\nretry();\nretry();\n',
              added: 1,
              removed: 1,
            ),
          ],
        ),
        PushBranchRequest() =>
          push?.call(input) ??
              PushBranchResponse(branch: status().branch, remote: 'origin'),
        _ => null,
      };
    };
  final d = await fake.connect(tester);
  if (send) _sendable(); // connecting forgets comments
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

Finder get _push => find.byKey(const ValueKey('push'));

String _label(WidgetTester tester) => tester.widget<Button>(_push).label;

/// Review comments waiting, so the bar has Send to agent.
void _sendable() {
  addTearDown(() => setComments('c', []));
  setComments('c', [
    for (final i in [1, 2])
      ReviewComment(
        id: '$i',
        where: 'uncommitted',
        path: 'src/retry.ts',
        old: false,
        start: i + 1,
        end: i + 1,
        quote: 'retry();',
        text: 'Wait longer here.',
      ),
  ]);
}

void main() {
  setUpAll(loadFonts);

  test('what Push says of each state', () {
    expect(pushLook(_status()).label, 'Push');
    expect(pushLook(_status()).sends, isFalse);
    expect(pushLook(_status(unpushed: 3)).label, 'Push (3)');
    expect(pushLook(_status(unpushed: 1)).tip, contains('the commit'));
    expect(pushLook(_status(unpublished: true)).label, 'Publish');
    expect(
      pushLook(_status(unpushed: 2, toDefault: true)).tip,
      contains("remote's default branch"),
    );
    final refused = pushLook(
      _status(
        refused: 'the branch tracks origin/main, a branch of another name',
      ),
    );
    expect(refused.sends, isFalse);
    expect(
      refused.tip,
      "Can't push from here. The branch tracks origin/main, a branch of "
      'another name.',
    );
  });

  testWidgets('nothing to push: Push is there and off', (tester) async {
    final (d, asked) = await _view(tester, _status);
    expect(_label(tester), 'Push');
    expect(tester.widget<Button>(_push).onPressed, isNull);
    await tester.tap(_push);
    await tester.pumpAndSettle();
    expect(asked.whereType<PushBranchRequest>(), isEmpty);
    d.dispose();
  });

  testWidgets('Push (n) pushes the chat branch and reads it again', (
    tester,
  ) async {
    var status = _status(unpushed: 2);
    final (d, asked) = await _view(
      tester,
      () => status,
      push: (_) {
        status = _status();
        return PushBranchResponse(branch: 'quiet-retries', remote: 'origin');
      },
    );
    expect(_label(tester), 'Push (2)');
    final at = tester.getRect(_push);
    await tester.tap(_push);
    await tester.pumpAndSettle();
    final push = asked.whereType<PushBranchRequest>().single;
    expect(push.folder, '/x');
    expect(push.chatId, 'c');
    expect(push.toDefault, isFalse);
    expect(push.branch, 'quiet-retries', reason: 'the branch shown');
    expect(find.text('Pushed quiet-retries to origin'), findsOne);
    expect(_label(tester), 'Push');
    expect(tester.getRect(_push), at, reason: 'it stays put');
    d.dispose();
  });

  testWidgets('a branch the remote lacks reads Publish', (tester) async {
    final (d, asked) = await _view(tester, () => _status(unpublished: true));
    expect(_label(tester), 'Publish');
    await tester.tap(_push);
    await tester.pumpAndSettle();
    expect(asked.whereType<PushBranchRequest>(), hasLength(1));
    d.dispose();
  });

  testWidgets("the remote's default branch is asked about first", (
    tester,
  ) async {
    final (d, asked) = await _view(
      tester,
      () => _status(unpushed: 1, toDefault: true, branch: 'main'),
    );
    await tester.tap(_push);
    await tester.pumpAndSettle();
    expect(find.text('Push to main?'), findsOne);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(asked.whereType<PushBranchRequest>(), isEmpty);

    await tester.tap(_push);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Push to main'));
    await tester.pumpAndSettle();
    expect(asked.whereType<PushBranchRequest>().single.toDefault, isTrue);
    d.dispose();
  });

  testWidgets('a refusal for the default branch asks, then pushes', (
    tester,
  ) async {
    final (d, asked) = await _view(
      tester,
      () => _status(unpushed: 1, branch: 'trunk'),
      push: (input) => input.toDefault
          ? null
          : throw ConnectException(
              Code.failedPrecondition,
              "this is the remote's default branch: confirm to push it",
              metadata: Headers()..add('nushi-reason', 'default_branch'),
            ),
    );
    await tester.tap(_push);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Push to trunk'));
    await tester.pumpAndSettle();
    expect(
      [for (final p in asked.whereType<PushBranchRequest>()) p.toDefault],
      [false, true],
    );
    expect(_label(tester), 'Push (1)');
    d.dispose();
  });

  testWidgets("a failed push says so in git's words until pressed again", (
    tester,
  ) async {
    const said =
        'git push: ! [rejected] quiet-retries -> quiet-retries '
        '(fetch first)';
    var fail = true;
    final (d, asked) = await _view(
      tester,
      () => _status(unpushed: 1),
      push: (_) =>
          fail ? throw ConnectException(Code.failedPrecondition, said) : null,
    );
    await tester.tap(_push);
    await tester.pumpAndSettle();
    expect(_label(tester), 'Push failed');
    expect(tester.widget<Button>(_push).tooltip, contains(said));
    expect(find.text(said), findsOne, reason: 'the failure toast');
    fail = false;
    await tester.tap(_push);
    await tester.pumpAndSettle();
    expect(_label(tester), 'Push (1)');
    expect(asked.whereType<PushBranchRequest>(), hasLength(2));
    d.dispose();
  });

  testWidgets('a push that fails reads the folder again', (tester) async {
    var status = _status(unpushed: 1);
    final (d, asked) = await _view(
      tester,
      () => status,
      push: (_) {
        status = _status(unpushed: 1, branch: 'other');
        throw ConnectException(
          Code.failedPrecondition,
          'the folder has other checked out now, not quiet-retries: look again',
        );
      },
    );
    final looks = asked.whereType<GetFolderStatusRequest>().length;
    await tester.tap(_push);
    await tester.pumpAndSettle();
    expect(
      asked.whereType<GetFolderStatusRequest>().length,
      greaterThan(looks),
    );
    // The branch moved: what failed is past, and Push names the new one.
    expect(_label(tester), 'Push (1)');
    d.dispose();
  });

  testWidgets('a refused push is off, and says why', (tester) async {
    final (d, asked) = await _view(
      tester,
      () => _status(refused: 'HEAD is detached: there is no branch to push'),
    );
    expect(_label(tester), 'Push');
    expect(tester.widget<Button>(_push).onPressed, isNull);
    expect(tester.widget<Button>(_push).tooltip, contains('HEAD is detached'));
    await tester.tap(_push);
    await tester.pumpAndSettle();
    expect(asked.whereType<PushBranchRequest>(), isEmpty);
    d.dispose();
  });

  testWidgets('in a short bar, nothing moves as a push fails or lands', (
    tester,
  ) async {
    var fail = true;
    var status = _status(unpushed: 3);
    final (d, _) = await _view(
      tester,
      () => status,
      size: const Size(620, 500),
      send: true,
      push: (_) {
        if (fail) {
          throw ConnectException(Code.failedPrecondition, 'git push: no');
        }
        status = _status();
        return null;
      },
    );
    expect(tester.widget<PushButton>(find.byType(PushButton)).short, isTrue);
    // Every control in the bar, Send to agent's among them.
    List<Rect> controls() => [
      for (final type in [Button, IconTap])
        for (final e
            in find
                .descendant(
                  of: find.byType(ChangesBar),
                  matching: find.byType(type),
                )
                .evaluate())
          tester.getRect(find.byWidget(e.widget)),
    ];
    final at = tester.getRect(_push);
    final before = controls();
    expect(find.textContaining('Send'), findsWidgets);
    await tester.tap(_push);
    await tester.pumpAndSettle();
    expect(_label(tester), 'Failed');
    expect(tester.getRect(_push), at, reason: 'failed');
    fail = false;
    await tester.tap(_push);
    await tester.pumpAndSettle();
    expect(_label(tester), 'Push');
    expect(tester.getRect(_push), at, reason: 'pushed');
    expect(controls(), before);
    d.dispose();
  });

  testWidgets('Push fits the bar beside Send to agent at every width', (
    tester,
  ) async {
    final (d, _) = await _view(tester, () => _status(unpushed: 12), send: true);
    expect(find.textContaining('Send'), findsWidgets);
    for (var w = 1100.0; w >= 560; w -= 4) {
      viewport(tester, Size(w, 500));
      await tester.pump();
      final bar = tester.getRect(_push);
      expect(bar.right, lessThanOrEqualTo(w), reason: 'at $w');
    }
    d.dispose();
  });

  for (final b in renderThemes) {
    renderTest('Push in the bar, ${b.name}', (tester) async {
      // Short below about 660: Send (2) and Failed.
      for (final (w, name) in [
        (1700.0, 'wide'),
        (720.0, 'narrow'),
        (620.0, 'short'),
      ]) {
        Future<void> shot(String what) => render(
          tester,
          find.byType(ChangesView),
          'push-$what-$name-${b.name}',
        );
        // A fresh view each time: no failure carried over.
        Future<Daemon> view(
          GetFolderStatusResponse status, {
          Object? Function(PushBranchRequest)? push,
        }) async {
          await tester.pumpWidget(const SizedBox.shrink());
          final (d, _) = await _view(
            tester,
            () => status,
            size: Size(w, 300),
            brightness: b,
            push: push,
            send: true,
          );
          return d;
        }

        var d = await view(_status(unpushed: 3));
        await shot('ahead');
        d.dispose();
        d = await view(_status(unpublished: true));
        await shot('publish');
        d.dispose();
        d = await view(_status());
        await shot('nothing');
        d.dispose();

        final hold = Completer<void>();
        d = await view(
          _status(unpushed: 3),
          push: (_) => hold.future.then((_) => PushBranchResponse()),
        );
        await tester.tap(_push);
        await tester.pump(const Duration(seconds: 1));
        await shot('pushing');
        hold.complete();
        await tester.pumpAndSettle();
        d.dispose();

        d = await view(
          _status(unpushed: 3),
          push: (_) => throw ConnectException(
            Code.failedPrecondition,
            'git push: pre-push hook declined',
          ),
        );
        await tester.tap(_push);
        await tester.pumpAndSettle();
        await shot('failed');
        d.dispose();

        d = await view(_status(unpushed: 1, toDefault: true, branch: 'main'));
        await tester.tap(_push);
        await tester.pumpAndSettle();
        await render(
          tester,
          find.byType(Overlay).first,
          'push-confirm-$name-${b.name}',
        );
        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();
        d.dispose();
      }
    });
  }
}
