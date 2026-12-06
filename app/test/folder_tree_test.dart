// A chat's folder as the Files pane lists it (FolderTree): kept for the
// chat while the app runs, and let go with it; and git's list of its files
// for the pane's filter (GitFiles).

import 'dart:async';

import 'package:connectrpc/connect.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nushi/chats/chat.dart';
import 'package:nushi/files/file_filter.dart';
import 'package:nushi/files/folder_tree.dart';
import 'package:nushi/files/tree_rows.dart';
import 'package:nushi/gen/nushi/v1/nushi.pb.dart';
import 'package:nushi/settings/settings.dart';
import 'package:nushi/text/clock.dart';

import 'fake_daemon.dart';
import 'harness.dart';

void main() {
  // The tree hangs on its chat alone (an Expando), so it goes with the
  // chat once nothing else holds it: what could is the daemon's stream of
  // the listing and the pref a shown tree follows.
  testWidgets('a chat whose Files pane was opened is freed with its tree: '
      'closed, neither the listing nor the pref holds it', (tester) async {
    final watches = <StreamController<WatchChatFolderResponse>>[];
    final fake = FakeDaemon([])
      ..streams = (input) {
        if (input is! WatchChatFolderRequest) return null;
        watches.add(StreamController<WatchChatFolderResponse>());
        return watches.last.stream;
      };
    final d = await fake.connect(tester);
    final chat = ChatState('c', '/tmp/c');
    final tree = folderTreeOf(chat)..attach(d);
    await tester.pump();
    expect(watches.single.hasListener, isTrue); // the pane listed it
    expect(folderTreeOf(chat), same(tree));
    final told = tree.revision;
    filesIgnored.value = !filesIgnored.value;
    await tester.pump();
    expect(tree.revision, greaterThan(told), reason: 'shown, it follows');
    expect(watches, hasLength(2), reason: 'and lists again');

    tree.detach();
    await tester.pump();
    expect(watches.every((w) => !w.hasListener), isTrue);
    final closed = tree.revision;
    filesIgnored.value = !filesIgnored.value;
    await tester.pump();
    expect(tree.revision, closed);
    expect(watches, hasLength(2));
    await closeView(tester, d);
  });

  testWidgets("git's list is one per folder: a moved chat's is asked at "
      "once, and the old folder's late answer stays the old folder's", (
    tester,
  ) async {
    final old = Completer<ListFilesResponse>();
    final asked = <String>[];
    final fake = FakeDaemon([])
      ..answer = (input) {
        if (input is! ListFilesRequest) return null;
        asked.add(input.folder);
        return input.folder == '/old'
            ? old.future
            : ListFilesResponse(paths: ['new.dart']);
      };
    final d = await fake.connect(tester);
    expect(gitFilesOf(d, '/old'), same(gitFilesOf(d, '/old')));
    gitFilesOf(d, '/old').ask();
    // Moved a moment later: asked at once, not after the 5 seconds.
    gitFilesOf(d, '/new').ask();
    await tester.pump();
    expect(asked, ['/old', '/new']);
    expect(gitFilesOf(d, '/new').paths, ['new.dart']);
    old.complete(ListFilesResponse(paths: ['old.dart']));
    await tester.pump();
    expect(gitFilesOf(d, '/new').paths, ['new.dart']);
    expect(gitFilesOf(d, '/old').paths, ['old.dart']);
    // Asked again within a few seconds: what it has, no listing.
    gitFilesOf(d, '/new').ask();
    await tester.pump();
    expect(asked, ['/old', '/new']);
    await closeView(tester, d);
  });

  testWidgets("git's list is its daemon's: the phone paired with another "
      'Mac starts empty for a folder at the same path', (tester) async {
    final fake = FakeDaemon([])
      ..answer = (input) => input is ListFilesRequest
          ? ListFilesResponse(paths: ['first.dart'])
          : null;
    final d = await fake.connect(tester);
    gitFilesOf(d, '/repo').ask();
    await tester.pump();
    expect(gitFilesOf(d, '/repo').paths, ['first.dart']);
    await closeView(tester, d);

    final other = FakeDaemon([])
      ..answer = (input) =>
          input is ListFilesRequest ? throw Exception('not yet') : null;
    final e = await other.connect(tester);
    final git = gitFilesOf(e, '/repo');
    expect((git.paths, git.listed), (const <String>[], false));
    git.ask();
    await tester.pump();
    expect(git.paths, isEmpty, reason: "never the first Mac's");
    expect(git.error, contains('not yet'));
    await closeView(tester, e);
  });

  testWidgets("a listing that fails keeps git's last list and says why; the "
      'next that answers clears it', (tester) async {
    var fail = false;
    final fake = FakeDaemon([])
      ..answer = (input) => switch (input) {
        ListFilesRequest() when fail => throw Exception('folder gone'),
        ListFilesRequest() => ListFilesResponse(paths: ['a.dart']),
        _ => null,
      };
    final d = await fake.connect(tester);
    final git = gitFilesOf(d, '/x');
    expect(git.listed, isFalse);
    git.ask();
    await tester.pump();
    expect(git.paths, ['a.dart']);
    expect((git.error, git.listed), ('', true));
    fail = true;
    clock = () => fixtureNow.add(const Duration(seconds: 6));
    git.ask();
    await tester.pump();
    expect(git.paths, ['a.dart']);
    expect(git.error, contains('folder gone'));
    fail = false;
    clock = () => fixtureNow.add(const Duration(seconds: 12));
    git.ask();
    await tester.pump();
    expect(git.error, isEmpty);
    await closeView(tester, d);
  });

  testWidgets('revealing a file in a folder git ignores, while they’re '
      'hidden, watches no folder that has no row', (tester) async {
    final live = <String>{};
    final fake = FakeDaemon([])
      ..streams = (input) {
        if (input is! WatchChatFolderRequest) return null;
        final s = StreamController<WatchChatFolderResponse>();
        addTearDown(s.close);
        live.add(input.path);
        s
          ..onCancel = (() => live.remove(input.path))
          // What git ignores is left out: the chat's folder shows src/ only.
          ..add(
            WatchChatFolderResponse(
              folders: [
                FolderListing(
                  path: input.path,
                  entries: [
                    if (input.path.isEmpty)
                      FolderEntry(name: 'src', kind: 'folder'),
                  ],
                ),
              ],
            ),
          );
        return s.stream;
      };
    final d = await fake.connect(tester);
    final tree = folderTreeOf(ChatState('c', '/tmp/c'))..attach(d);
    await tester.pump();
    tree.reveal('node_modules/pkg/dist/index.js');
    await tester.pump();
    expect(tree.settleReveal(tree.rows()), '');
    await tester.pump();
    expect(live, {''});
    // Opened before the folder above lists, it's let go once that comes.
    tree.reveal('build/out/a.js');
    expect(tree.rows().map((r) => r.path), ['src']);
    await tester.pump();
    expect(live, {''});
    tree.detach();
    await tester.pump();
    await closeView(tester, d);
  });

  testWidgets('the filter looks only in folders that show, and drops what '
      'git ignores as they hide', (tester) async {
    var asked = 0;
    final fake = FakeDaemon([])
      ..streams = (input) {
        if (input is! WatchChatFolderRequest) return null;
        final s = StreamController<WatchChatFolderResponse>();
        addTearDown(s.close);
        // Asked again with the ignored hidden, it hasn't answered yet.
        if (asked++ > 1) return s.stream;
        final all = switch (input.path) {
          '' => [
            FolderEntry(name: 'build', kind: 'folder', ignored: true),
            FolderEntry(name: 'debug.log', kind: 'file', ignored: true),
            FolderEntry(name: 'main.dart', kind: 'file'),
          ],
          'build' => [FolderEntry(name: 'out.js', kind: 'file', ignored: true)],
          _ => <FolderEntry>[],
        };
        s.add(
          WatchChatFolderResponse(
            folders: [FolderListing(path: input.path, entries: all)],
          ),
        );
        return s.stream;
      };
    final d = await fake.connect(tester);
    filesIgnored.value = true;
    final tree = folderTreeOf(ChatState('c', '/tmp/c'))..attach(d);
    await tester.pump();
    tree.setOpen('build', open: true);
    await tester.pump();
    expect(tree.listedFiles, containsAll(['build/out.js', 'debug.log']));
    tree.setOpen('build', open: false);
    await tester.pump();
    expect(tree.listedFiles, isNot(contains('build/out.js')));
    filesIgnored.value = false;
    await tester.pump();
    expect(tree.listedFiles, ['main.dart']);
    expect(tree.rows().map((r) => r.path), ['main.dart']);
    tree.detach();
    await tester.pump();
    await closeView(tester, d);
  });

  testWidgets('an open folder git ignores is watched again as soon as the '
      'listing above has it, with no rows asked (a filter typed)', (
    tester,
  ) async {
    final live = <String>{};
    final fake = FakeDaemon([])
      ..streams = (input) {
        if (input is! WatchChatFolderRequest) return null;
        final s = StreamController<WatchChatFolderResponse>();
        addTearDown(s.close);
        live.add(input.path);
        final entries = switch (input.path) {
          '' => [
            if (input.ignored)
              FolderEntry(name: 'build', kind: 'folder', ignored: true),
            FolderEntry(name: 'main.dart', kind: 'file'),
          ],
          'build' => [FolderEntry(name: 'out.js', kind: 'file', ignored: true)],
          _ => <FolderEntry>[],
        };
        s
          ..onCancel = (() => live.remove(input.path))
          ..add(
            WatchChatFolderResponse(
              folders: [FolderListing(path: input.path, entries: entries)],
            ),
          );
        return s.stream;
      };
    final d = await fake.connect(tester);
    filesIgnored.value = true;
    final tree = folderTreeOf(ChatState('c', '/tmp/c'))..attach(d);
    await tester.pump();
    tree.setOpen('build', open: true);
    await tester.pump();
    expect(live, {'', 'build'});
    filesIgnored.value = false;
    await tester.pump();
    filesIgnored.value = true;
    await tester.pump();
    await tester.pump();
    expect(live, {'', 'build'});
    expect(tree.listedFiles, contains('build/out.js'));
    tree.detach();
    await tester.pump();
    await closeView(tester, d);
  });

  // The daemon refuses a folder it won't list (a link out of the chat's
  // folder, one it can't read): the folder's row says why, and it isn't
  // asked again until it's opened again. A lost daemon isn't a refusal.
  testWidgets("a folder the daemon refuses says why and isn't asked again "
      'until reopened; one the daemon dropped is listed again', (tester) async {
    const why = 'refused: the link leads out of the folder';
    final asked = <String>[];
    var dropped = false;
    final fake = FakeDaemon([])
      ..streams = (input) {
        if (input is! WatchChatFolderRequest) return null;
        asked.add(input.path);
        if (input.path == 'linked') {
          return Stream<WatchChatFolderResponse>.error(
            ConnectException(Code.permissionDenied, why),
          );
        }
        if (input.path == 'cache' && !dropped) {
          dropped = true;
          return Stream<WatchChatFolderResponse>.error(
            ConnectException(Code.unavailable, 'the daemon went away'),
          );
        }
        final s = StreamController<WatchChatFolderResponse>();
        addTearDown(s.close);
        s.add(
          WatchChatFolderResponse(
            folders: [
              FolderListing(
                path: input.path,
                entries: [
                  if (input.path.isEmpty) ...[
                    FolderEntry(name: 'cache', kind: 'folder'),
                    FolderEntry(name: 'linked', kind: 'folder'),
                  ],
                  if (input.path == 'cache')
                    FolderEntry(name: 'a.bin', kind: 'file'),
                ],
              ),
            ],
          ),
        );
        return s.stream;
      };
    final d = await fake.connect(tester);
    final tree = folderTreeOf(ChatState('c', '/tmp/c'))..attach(d);
    await tester.pump();
    tree.setOpen('linked', open: true);
    // A refused stream reaches a listener that cancels on error only on
    // the real clock.
    await untilReal(tester, () => tree.rows().any((r) => r.note == why));
    final note = tree.rows().singleWhere((r) => r.note == why);
    expect((note.path, note.kind), ('linked', TreeRowKind.note));
    expect(asked, ['', 'linked']);
    // Asked for its rows again, a while on, it isn't listed again.
    await tester.pump(const Duration(seconds: 3));
    tree.rows();
    await tester.pump();
    expect(asked, ['', 'linked']);
    // Closed and opened again, it's asked again.
    tree
      ..setOpen('linked', open: false)
      ..setOpen('linked', open: true);
    await tester.pump();
    expect(asked, ['', 'linked', 'linked']);

    // Lost, not refused: listed again a moment later.
    tree.setOpen('cache', open: true);
    for (var i = 0; asked.where((p) => p == 'cache').length < 2; i++) {
      if (i > 500) fail('cache was not listed again');
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump(const Duration(seconds: 1));
    }
    await tester.pump();
    expect(tree.rows().map((r) => r.path), contains('cache/a.bin'));
    tree.detach();
    await tester.pump();
    await closeView(tester, d);
  });
}
