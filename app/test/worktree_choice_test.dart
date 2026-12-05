import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:nushi/chats/chat.dart';
import 'package:nushi/daemon/daemon.dart';
import 'package:nushi/gen/nushi/v1/nushi.pb.dart';
import 'package:nushi/worktrees/worktree.dart';

import 'fake_daemon.dart';
import 'harness.dart';

const _repo = '/Users/me/nushi';

File get _appJson => File('$dataDir/app.json');

/// A chat without messages in [_repo].
ChatState _fresh(String id) =>
    ChatState(id, _repo)..load(GetChatResponse(status: ChatStatus()));

void main() {
  setUpAll(() async {
    await loadFonts();
    // An older app's app.json, which remembered the repositories
    // whose new chats got a worktree; read before anything else is (that
    // the key goes with the next save: settings_test.dart).
    _appJson.writeAsStringSync(
      jsonEncode({
        'details': false,
        'worktrees': [_repo],
      }),
    );
  });

  testWidgets('the New worktree chip moves this chat only: the next new chat '
      'in the repository starts in the folder itself', (tester) async {
    final fake = FakeDaemon([Chat(id: 'c', agent: 'claude', folder: _repo)])
      ..answer = (input) => switch (input) {
        GetFolderStatusRequest() => GetFolderStatusResponse(git: true),
        _ => null,
      };
    final d = await fake.connect(tester);

    // Even with the old key naming this repository.
    await d.startChat(_repo, 'claude');
    expect(fake.started.last.worktree, isFalse);

    final chat = _fresh('c');
    await tester.pumpWidget(themed(NewChatBar(chat: chat, daemon: d)));
    await tester.pumpAndSettle();
    await tester.tap(find.text('New worktree'));
    await tester.pumpAndSettle();
    final moved = fake.calls.whereType<MoveChatRequest>().single;
    expect([moved.chatId, moved.folder, moved.worktree], ['c', _repo, true]);

    await d.startChat(_repo, 'claude');
    expect(fake.started.last.worktree, isFalse);
    // A new chat moved into the repository by its folder button doesn't
    // follow the choice either.
    expect(await d.moveChat(_fresh('n'), _repo), isTrue);
    expect(fake.calls.whereType<MoveChatRequest>().last.worktree, isFalse);
    // An issue's chat still asks for one.
    await d.startChat(
      _repo,
      'claude',
      issue: IssueChat(site: 's', key: 'AB-1', summary: 'x', branch: 'AB-1'),
    );
    expect(fake.started.last.worktree, isTrue);
    await closeView(tester, d);
  });
}
