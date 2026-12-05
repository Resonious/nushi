import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nushi/chats/chat.dart';
import 'package:nushi/chats/status.dart';
import 'package:nushi/daemon/daemon.dart';
import 'package:nushi/flutter_ui.dart';
import 'package:nushi/gen/nushi/v1/nushi.pb.dart';
import 'package:nushi/keys/chat_keys.dart';
import 'package:nushi/settings/settings.dart';
import 'package:nushi/sidebar/sidebar_groups.dart';
import 'package:nushi/theme/theme.dart';

import 'fake_daemon.dart';
import 'harness.dart';
import 'sidebar_fixture.dart';

/// Four projects, newest chat first: parcel-poc (one chat waiting on you,
/// one idle), cubby (working), garden (a turn's end unseen), notes (idle).
List<Chat> _chats() => [
  chat(
    'a',
    'claude',
    'Wire the parcel',
    folder: '/Users/me/parcel-poc',
    status: ChatStatus(busy: true, waiting: true),
  ),
  chat(
    'c',
    'codex',
    'Fold the maps',
    folder: '/Users/me/cubby',
    age: 1,
    status: ChatStatus(busy: true),
  ),
  chat('d', 'claude', 'Plant the beds', folder: '/Users/me/garden', age: 2)
    ..done = true,
  chat('e', 'ante', 'Jot it down', folder: '/Users/me/notes', age: 3),
  chat('b', 'pig', 'Seed data', folder: '/Users/me/parcel-poc', age: 5),
];

Future<Daemon> _sidebar(
  WidgetTester tester, {
  List<Chat>? chats,
  Tokens tokens = Tokens.dark,
}) async {
  // Still, so the working chat's ring doesn't move.
  final (d, _) = await arrangedSidebar(
    tester,
    chats: chats ?? _chats(),
    tokens: tokens,
    size: const Size(400, 600),
    height: 560,
    settle: false,
  );
  return d;
}

const _projects = ['parcel-poc', 'cubby', 'garden', 'notes'];

/// The projects' headers, top to bottom.
List<String> _order(WidgetTester tester) => [
  for (final p in [..._projects, 'zeta'])
    if (find.text(p).evaluate().isNotEmpty) p,
]..sort((a, b) => _y(tester, a).compareTo(_y(tester, b)));

double _y(WidgetTester tester, String text) =>
    tester.getCenter(find.text(text)).dy;

/// The header of [project].
Finder _header(String project) => find.ancestor(
  of: find.text(project),
  matching: find.byWidgetPredicate((w) => w is Draggable),
);

/// The summary dot's phase in [project]'s header, if it shows one.
ChatPhase? _dot(WidgetTester tester, String project) {
  final dot = find.descendant(
    of: _header(project),
    matching: find.byType(PhaseDot),
  );
  return dot.evaluate().isEmpty ? null : tester.widget<PhaseDot>(dot).phase;
}

void main() {
  setUpAll(loadFonts);

  testWidgets('a project is dragged by its header into another place, '
      'the others moving apart where it goes; remembered, a new project '
      'first', (tester) async {
    var d = await _sidebar(tester);
    expect(_order(tester), _projects);
    // With the mouse, as on the Mac (a touch drag scrolls the list); up,
    // into the top half of parcel-poc's group.
    final top = _y(tester, 'parcel-poc');
    var at = tester.getCenter(find.text('notes'));
    final drag = await tester.startGesture(at, kind: PointerDeviceKind.mouse);
    while (at.dy > top - 4) {
      at -= const Offset(0, 12);
      await drag.moveTo(at);
      await tester.pump();
    }
    // Reduce Motion: there at once, notes's place open above it.
    expect(_y(tester, 'parcel-poc'), greaterThan(top));
    await drag.up();
    await tester.pump();
    final order = ['notes', 'parcel-poc', 'cubby', 'garden'];
    expect(_order(tester), order);
    final paths = [for (final p in order) '/Users/me/$p'];
    expect(sidebarOrder.value, paths);
    expect(readSaved()['sidebarOrder'], paths);
    // ⌘1–⌘9 go through them as they show.
    expect(chatOrder(d).map((c) => c.id), ['e', 'a', 'b', 'c', 'd']);
    d.dispose();

    // Again, as after a restart, with a new project's chat: it goes first.
    d = await _sidebar(
      tester,
      chats: [
        ..._chats(),
        chat('z', 'claude', 'Start zeta', folder: '/Users/me/zeta', age: 9),
      ],
    );
    expect(_order(tester), ['zeta', ...order]);
    d.dispose();
  });

  testWidgets('the chevron collapses a project: its rows hidden, the most '
      'urgent state as one dot, remembered', (tester) async {
    final d = await _sidebar(tester);
    expect(_dot(tester, 'parcel-poc'), isNull); // open: no summary
    await tester.tap(
      find.descendant(
        of: _header('parcel-poc'),
        matching: find.byTooltip('Collapse'),
      ),
    );
    await tester.pump();
    expect(find.text('Wire the parcel'), findsNothing);
    expect(find.text('Seed data'), findsNothing);
    expect(_dot(tester, 'parcel-poc'), ChatPhase.waiting); // over idle
    expect(readSaved()['sidebarCollapsed'], ['/Users/me/parcel-poc']);

    // The chevron is a button the keyboard presses.
    Focus.of(
      tester.element(
        find.descendant(
          of: _header('cubby'),
          matching: find.byIcon(Icons.expand_more),
        ),
      ),
    ).requestFocus();
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(find.text('Fold the maps'), findsNothing);
    expect(_dot(tester, 'cubby'), ChatPhase.working);

    sidebarCollapsed.value = {
      ...sidebarCollapsed.value,
      '/Users/me/garden',
      '/Users/me/notes',
    };
    await tester.pump();
    expect(_dot(tester, 'garden'), ChatPhase.done);
    expect(_dot(tester, 'notes'), isNull); // all idle: nothing
    // A turn's end in notes goes unseen: its dot shows.
    d.chats['e']!.done = true;
    await tester.pump();
    expect(_dot(tester, 'notes'), ChatPhase.done);
    expect(chatOrder(d), isEmpty); // nothing shows for the keys

    await tester.tap(
      find.descendant(
        of: _header('parcel-poc'),
        matching: find.byTooltip('Expand'),
      ),
    );
    await tester.pump();
    expect(find.text('Wire the parcel'), findsOneWidget);
    expect(_dot(tester, 'parcel-poc'), isNull);
    expect(sidebarCollapsed.value, {
      '/Users/me/cubby',
      '/Users/me/garden',
      '/Users/me/notes',
    });
    d.dispose();
  });

  testWidgets('the selected chat of a collapsed project still shows its row, '
      'until another is selected', (tester) async {
    sidebarCollapsed.value = {'/Users/me/cubby'};
    final d = await _sidebar(tester);
    expect(find.text('Fold the maps'), findsNothing);
    expect(chatOrder(d).map((c) => c.id), ['a', 'b', 'd', 'e']);
    d.select('c'); // as ⌘1–9, a notification or New chat do
    await tester.pump();
    expect(find.text('Fold the maps'), findsOneWidget);
    expect(_y(tester, 'Fold the maps'), greaterThan(_y(tester, 'cubby')));
    expect(_y(tester, 'Fold the maps'), lessThan(_y(tester, 'garden')));
    expect(chatOrder(d).map((c) => c.id), ['a', 'b', 'c', 'd', 'e']);
    expect(sidebarCollapsed.value, {'/Users/me/cubby'}); // still collapsed
    d.select('a');
    await tester.pump();
    expect(find.text('Fold the maps'), findsNothing);
    d.dispose();
  });

  testWidgets('a header is one line, its path in the tooltip; the + shows '
      'under the pointer or with keyboard focus', (tester) async {
    final d = await _sidebar(tester);
    final header = tester.getRect(_header('cubby'));
    expect(header.height, lessThan(40)); // no second line
    expect(find.byTooltip('/Users/me/cubby'), findsOneWidget);
    double plus() => tester
        .widget<Opacity>(
          find
              .ancestor(
                of: find.descendant(
                  of: _header('cubby'),
                  matching: find.byTooltip('New chat here'),
                ),
                matching: find.byType(Opacity),
              )
              .first,
        )
        .opacity;
    expect(plus(), 0);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(mouse.removePointer);
    await mouse.addPointer(location: tester.getCenter(find.text('cubby')));
    await tester.pump();
    expect(plus(), 1);
    await mouse.moveTo(tester.getCenter(find.text('Jot it down')));
    await tester.pump();
    expect(plus(), 0);
    // Tabbed to, it shows.
    Focus.of(
      tester.element(
        find.descendant(of: _header('cubby'), matching: find.byIcon(Icons.add)),
      ),
    ).requestFocus();
    await tester.pump();
    await tester.pump();
    expect(plus(), 1);
    d.dispose();
  });

  testWidgets('two projects of the same name show their parents; a chat '
      'that needs you says so in its dot’s tooltip, not its row', (
    tester,
  ) async {
    final d = await _sidebar(
      tester,
      chats: [
        ..._chats(),
        chat('w', 'claude', 'Ship it', folder: '/Users/me/work/cubby', age: 7),
      ],
    );
    // The parent before the name, two texts side by side (PathName).
    expect(find.text('me/'), findsOneWidget);
    expect(find.text('work/'), findsOneWidget);
    expect(find.text('cubby'), findsNWidgets(2));
    await render(tester, find.byType(MaterialApp).first, 'sidebar_twins_dark');
    expect(find.text('parcel-poc'), findsOneWidget); // no twin: the name
    expect(find.text('needs you'), findsNothing);
    expect(
      find.ancestor(
        of: find.byType(ChatDot).first,
        matching: find.byTooltip('needs you'),
      ),
      findsOneWidget,
    );
    // Parents of one name: the shortest run of trailing folders no other
    // twin's parent ends in (issue 119).
    expect(twinParents(['/a/x/app', '/b/x/app', '/c/web']), {
      '/a/x/app': 'a/x',
      '/b/x/app': 'b/x',
    });
    // One parent the end of another's: the whole path tells it apart.
    expect(twinParents(['/x/app', '/a/x/app']), {
      '/x/app': '/x',
      '/a/x/app': 'a/x',
    });
    // A project in the home folder: its parent "~" has no parent of its
    // own (this threw in the sidebar's build).
    final home = Platform.environment['HOME']!;
    expect(twinParents(['$home/app', '$home/x/app']), {
      '$home/app': '~',
      '$home/x/app': 'x',
    });
    // And one under the root.
    expect(twinParents(['/app', '/x/app']), {'/app': '/', '/x/app': 'x'});
    d.dispose();
  });

  testWidgets('golden: parcel-poc collapsed, its dot amber (dark)', (
    tester,
  ) async {
    sidebarCollapsed.value = {'/Users/me/parcel-poc'};
    final d = await _sidebar(tester);
    await expectLater(
      find.byKey(const Key('shot')),
      matchesGoldenFile('goldens/sidebar_collapsed_dark.png'),
    );
    d.dispose();
  });
}
