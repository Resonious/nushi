import 'package:fixnum/fixnum.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nushi/composer/drafts.dart';
import 'package:nushi/daemon/daemon.dart';
import 'package:nushi/flutter_ui.dart';
import 'package:nushi/gen/nushi/v1/nushi.pb.dart';
import 'package:nushi/main.dart';
import 'package:nushi/motion/motion.dart';
import 'package:nushi/settings/settings.dart';

import 'fake_daemon.dart';
import 'harness.dart';

// The window after a daemon restart with a side chat open beside its
// chat, as the new daemon brings it back (daemon_side_back.dart): pictures
// to look at.

/// Drafts kept in memory, as drafts.json keeps them.
final class _Store implements DraftStore {
  Map<String, Map<String, Object?>> kept = {};

  @override
  Future<Map<String, Map<String, Object?>>> load() async => kept;

  @override
  Future<void> save(Map<String, Map<String, Object?>> drafts) async =>
      kept = drafts;

  @override
  bool get textOnly => true;

  @override
  String? keepImage(ImageData image) => null;

  @override
  ImageData? image(String name) => null;
}

void main() {
  setUpAll(loadFonts);
  rendersOnly();

  renderTest('side_restart', (tester) async {
    viewport(tester, const Size(1700, 900), brightness: Brightness.dark);
    showDetails.value = false;
    final fake = FakeDaemon([chat('c', 'claude', 'Bakery till totals')]);
    fake.chatItems['c'] = [
      userSays('u1', 'Add a total for the loaves sold today.'),
      agentSays('a1', 'Done: `Total` sums the loaves at four each.'),
    ];
    fake.chatItems['side'] = [
      userSays('u2', 'Why four each and not the price list?'),
      agentSays('a2', 'The price list has no rye yet, so four stands in.'),
    ];
    final d = await fake.connect(tester, drafts: Drafts(_Store()));
    d.select('c');
    await tester.pumpWidget(NushiApp(daemon: d));
    await tester.pumpAndSettle();
    fake.emit(
      EventsResponse(
        chatId: 'c',
        seq: Int64(1),
        status: ChatStatus(canFork: true, sideChat: 'side'),
      ),
    );
    await d.openSide(d.chats['c']!);
    await tester.pumpAndSettle();
    d.chats['c']!.side.value!.draft.text.text = 'And the croissants?';
    await tester.pumpAndSettle();
    await render(tester, find.byType(NushiApp), 'after-side-open');
    await tester.pump(Waits.save);

    fake.sides.clear(); // the restart: the new daemon hasn't loaded it yet
    await fake.restart(tester);
    await render(tester, find.byType(NushiApp), 'after-restart-reopening');

    fake.sides['side'] = 'c'; // the chat reopened, and its side chat
    fake.emit(
      EventsResponse(
        chatId: 'c',
        seq: Int64(2),
        status: ChatStatus(canFork: true, sideChat: 'side'),
      ),
    );
    await tester.pumpAndSettle();
    await render(tester, find.byType(NushiApp), 'after-side-back');
    await tester.pump(Waits.save);
    await closeView(tester, d);
  }, variant: onMac);
}
