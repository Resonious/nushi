import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nushi/agents/agent_mark.dart';
import 'package:nushi/agents/agent_tabs.dart';
import 'package:nushi/agents/agents.dart';
import 'package:nushi/controls/widgets.dart';
import 'package:nushi/flutter_ui.dart';
import 'package:nushi/gen/nushi/v1/nushi.pb.dart';

import 'fake_daemon.dart';
import 'harness.dart';
import 'scope_bar_fixture.dart';

const _seven = ['claude', 'codex', 'ante', 'omp', 'opencode', 'pi', 'pig'];
const List<String> _twelve = [..._seven, ...extraAgents];

/// The tabs of [agents] alone, [width] wide, [value] picked; what's
/// picked is kept and shown, as the Skills page does.
Future<List<String>> _tabs(
  WidgetTester tester,
  List<String> agents, {
  double width = 740,
  String? value,
}) async {
  final picks = <String>[];
  // Tall enough for More's menu under it.
  viewport(tester, Size(width, 600));
  var picked = value ?? agents.first;
  await tester.pumpWidget(
    themed(
      StatefulBuilder(
        builder: (context, set) => Align(
          alignment: Alignment.topLeft,
          child: AgentTabs(
            agents: agents,
            value: picked,
            onPick: (a) => set(() {
              picks.add(a);
              picked = a;
            }),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  expect(tester.takeException(), isNull);
  return picks;
}

/// The titles of the tabs shown, in order, More last where it shows.
List<String> _shown(WidgetTester tester) {
  final texts = find.descendant(
    of: find.byType(AgentTabs),
    matching: find.byType(Text),
  );
  final seen = <String>[];
  for (final e in texts.evaluate()) {
    // An invented agent's mark is its initial.
    if (e.findAncestorWidgetOfExactType<AgentMark>() != null) continue;
    if ((e.widget as Text).data case final text?) seen.add(text);
  }
  return seen;
}

Rect _tab(WidgetTester tester, String title) => tester.getRect(
  find
      .ancestor(of: find.text(title).last, matching: find.byType(Pressable))
      .first,
);

void main() {
  setUpAll(loadFonts);

  group('foldTabs', () {
    List<int> fold(double room, {int? keep}) =>
        foldTabs([50, 50, 50, 50, 50], room, more: 40, gap: 2, keep: keep);

    test('all where all fit, More not counted', () {
      expect(fold(258), [0, 1, 2, 3, 4]);
    });
    test('as many as fit from the first, with More', () {
      expect(fold(257), [0, 1, 2, 3]);
      expect(fold(200), [0, 1, 2]);
      expect(fold(94), [0]);
    });
    test('a kept tab takes the last place', () {
      expect(fold(200, keep: 4), [0, 1, 4]);
      expect(fold(200, keep: 1), [0, 1, 2]);
    });
    test('short of room for one tab and More, the kept one alone', () {
      expect(fold(60, keep: 3), [3]);
      expect(fold(60), isEmpty);
    });
  });

  testWidgets('installed agents only, in the daemon’s order, the picked one '
      'kept though it isn’t', (tester) async {
    final fake = FakeDaemon([])
      ..agents = [
        Agent(name: 'claude', title: 'Claude', path: '/bin/claude'),
        Agent(name: 'codex', title: 'Codex'),
        Agent(name: 'pi', title: 'Pi', path: '/bin/pi'),
      ];
    final d = await fake.connect(tester);
    expect(installedAgents('claude'), ['claude', 'pi']);
    expect(installedAgents('codex'), ['claude', 'codex', 'pi']);
    expect(installedAgents('gone'), ['claude', 'pi', 'gone']);
    d.dispose();
  });

  for (final (count, agents) in [
    (1, ['claude']),
    (3, ['claude', 'codex', 'pi']),
    (7, _seven),
  ]) {
    testWidgets('$count agents in a wide page: every tab, no More', (
      tester,
    ) async {
      await _tabs(tester, agents);
      expect(_shown(tester), [for (final a in agents) agentTitle(a)]);
      expect(find.byType(AgentMark), findsNWidgets(count));
      expect(find.text(AgentTabs.moreLabel), findsNothing);
    });
  }

  testWidgets('12 agents in a wide page: the ones that fit, then More with '
      'the rest, its menu each one’s mark and name', (tester) async {
    await _tabs(tester, _twelve);
    final shown = _shown(tester);
    expect(shown.last, AgentTabs.moreLabel);
    final tabs = shown.sublist(0, shown.length - 1);
    expect(tabs, [for (final a in _twelve.take(tabs.length)) agentTitle(a)]);
    expect(tabs.length, inInclusiveRange(7, 11));
    await tester.tap(find.text(AgentTabs.moreLabel));
    await tester.pumpAndSettle();
    final menu = find.byType(MenuItemButton);
    expect(menu, findsNWidgets(12 - tabs.length));
    for (final a in _twelve.skip(tabs.length)) {
      expect(
        find.descendant(of: menu, matching: find.text(agentTitle(a))),
        findsOneWidget,
      );
    }
    expect(
      find.descendant(of: menu, matching: find.byType(AgentMark)),
      findsNWidgets(12 - tabs.length),
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
  });

  for (final width in [740.0, 600.0, 480.0, 374.0, 300.0, 240.0]) {
    for (final value in ['claude', 'pig', 'bramble']) {
      testWidgets('12 agents, ${width.toInt()} wide, $value picked: a prefix '
          'and the picked one, More, inside the width', (tester) async {
        await _tabs(tester, _twelve, width: width, value: value);
        final shown = _shown(tester);
        expect(shown.last, AgentTabs.moreLabel);
        final tabs = shown.sublist(0, shown.length - 1);
        expect(tabs, contains(agentTitle(value)));
        final index = _twelve.indexOf(value);
        final prefix = tabs.length - (index < tabs.length ? 0 : 1);
        expect(tabs.sublist(0, prefix), [
          for (final a in _twelve.take(prefix)) agentTitle(a),
        ]);
        expect(
          tester.getRect(find.byType(AgentTabs)).right,
          lessThanOrEqualTo(width),
        );
        // No tab cut: each as wide as it measures itself.
        for (final a in _twelve.where((a) => tabs.contains(agentTitle(a)))) {
          expect(
            _tab(tester, agentTitle(a)).width,
            moreOrLessEquals(
              AgentTabs.tabWidth(tester.element(find.byType(AgentTabs)), a),
              epsilon: 0.5,
            ),
          );
        }
      });
    }
  }

  testWidgets('narrower than one tab and More: the picked tab, cut, and '
      'More, nothing overflowing', (tester) async {
    await _tabs(tester, _twelve, width: 150, value: 'larkspur');
    expect(_shown(tester), ['Larkspur', AgentTabs.moreLabel]);
    expect(
      tester.getRect(find.byType(AgentTabs)).right,
      lessThanOrEqualTo(150),
    );
  });

  testWidgets('picked from More, an agent takes the last place and keeps it '
      'while a shown tab is picked: only the fill changes', (tester) async {
    final picks = await _tabs(tester, _twelve, width: 480);
    final before = _shown(tester);
    final hidden = _twelve.firstWhere((a) => !before.contains(agentTitle(a)));
    await tester.tap(find.text(AgentTabs.moreLabel));
    await tester.pumpAndSettle();
    await tester.tap(find.text(agentTitle(hidden)));
    await tester.pumpAndSettle();
    expect(picks, [hidden]);
    final after = _shown(tester);
    expect(after[after.length - 2], agentTitle(hidden));
    final rects = {for (final t in after) t: _tab(tester, t)};
    await tester.tap(find.text('Codex'));
    await tester.pumpAndSettle();
    expect(picks, [hidden, 'codex']);
    expect(_shown(tester), after);
    for (final t in after) {
      expect(_tab(tester, t), rects[t], reason: t);
    }
  });

  testWidgets('no tab moves or changes size as it’s picked', (tester) async {
    await _tabs(tester, _seven);
    Map<String, Rect> rects() => {
      for (final a in _seven) a: _tab(tester, agentTitle(a)),
    };
    final first = rects();
    for (final a in _seven.reversed) {
      await tester.tap(find.text(agentTitle(a)));
      await tester.pumpAndSettle();
      expect(rects(), first, reason: a);
    }
  });

  testWidgets('keys: Tab reaches each tab and More, Space and Enter pick, '
      'Enter opens More’s menu', (tester) async {
    final picks = await _tabs(tester, _twelve, width: 480);
    final tabs = _shown(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pumpAndSettle();
    expect(picks, [_twelve[1]]);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(picks, [_twelve[1], _twelve[2]]);
    for (var i = 3; i < tabs.length; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    }
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(find.byType(MenuItemButton), findsWidgets);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);

    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    // An agent from the menu, now in More's place's last tab.
    final hidden = _twelve.skip(tabs.length - 1);
    expect(hidden, contains(picks.last));
    final shown = _shown(tester);
    expect(shown[shown.length - 2], agentTitle(picks.last));
  });
}
