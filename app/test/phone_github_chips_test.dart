import 'package:flutter_test/flutter_test.dart';
import 'package:nushi/flutter_ui.dart';
import 'package:nushi/gen/nushi/v1/nushi.pb.dart';
import 'package:nushi/github/github_items.dart';
import 'package:nushi/github/github_link_chip.dart';
import 'package:nushi/markdown/markdown.dart' show openWebOutside;
import 'package:nushi/phone/phone_app.dart';

import 'fake_daemon.dart';
import 'fake_web_views.dart';
import 'github_fixture.dart' show item;
import 'harness.dart';

const _repo = 'quill-dev/quill';

/// A chat on pull request 1 whose agent's message links pull request 2.
Chat _chat() => chat('a', 'claude', 'Add Sub')
  ..pull = GitHubLink(
    host: 'github.com',
    repo: _repo,
    number: 1,
    id: 'PR_1',
    pull: true,
  );

Object? _answer(Object input) => switch (input) {
  GetChatRequest() => GetChatResponse(
    chat: _chat(),
    items: [
      Item(
        id: 'm',
        kind: ItemKind.ITEM_KIND_AGENT_MESSAGE,
        text: 'I opened https://github.com/$_repo/pull/2 for the docs.',
      ),
    ],
  ),
  GetGitHubItemsRequest(:final refs) => GetGitHubItemsResponse(
    items: [
      for (final r in refs)
        item(r.number, 'Docs for Sub', repo: _repo, checks: 'pending'),
    ],
  ),
  _ => null,
};

void main() {
  setUpAll(loadFonts);

  testWidgets('a link chip on the phone opens its address; the chat’s own '
      'pull request is not asked for', (tester) async {
    final fake = FakeDaemon([_chat()])..answer = _answer;
    final phone = await startPhone(tester, fake);
    // The phone's web app passes a link to the browser past the Mac's
    // embedded check (kIsWeb); the VM reaches the same call with the
    // embedded web views in place of the phone's none.
    fakeWebViews();
    final opened = <Uri>[];
    final was = openWebOutside;
    openWebOutside = (url) async => opened.add(url);
    addTearDown(() => openWebOutside = was);
    await tester.tap(find.text('Add Sub'));
    await tester.pumpAndSettle();
    await tester.pump(GitHubItems.gather);
    await tester.pumpAndSettle();
    final chip = find.byType(GitHubLinkChip);
    expect(chip, findsOne);
    expect(find.text('Docs for Sub'), findsOne);
    await render(tester, find.byType(PhoneApp), 'phone_github_chip');
    await tester.tap(chip);
    await tester.pumpAndSettle();
    expect(opened, [Uri.parse('https://github.com/$_repo/pull/2')]);
    expect(find.byType(BottomSheet), findsNothing);
    final asked = [
      for (final c in fake.calls.whereType<GetGitHubItemsRequest>())
        ...c.refs.map((r) => r.number),
    ];
    expect(asked, [2]);
    expect(fake.calls.whereType<GetGitHubStatesRequest>(), isEmpty);
    await endPhone(tester, phone);
  });
}
