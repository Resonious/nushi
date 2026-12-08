import 'package:flutter_test/flutter_test.dart';
import 'package:nushi/agents/agent_mark.dart';
import 'package:nushi/agents/agent_words.dart';
import 'package:nushi/agents/skills/skills.dart';
import 'package:nushi/controls/controls.dart' show Toggle;
import 'package:nushi/flutter_ui.dart';
import 'package:nushi/gen/nushi/v1/nushi.pb.dart';

import 'fake_daemon.dart';
import 'harness.dart';
import 'theme_sets.dart';

double _contrast(Color a, Color b) {
  final (x, y) = (a.computeLuminance(), b.computeLuminance());
  final (hi, lo) = x > y ? (x, y) : (y, x);
  return (hi + 0.05) / (lo + 0.05);
}

void main() {
  test('Freehand’s color is at least 3:1 on every sidebar and header surface '
      'in every theme', () {
    for (final (name, t) in everySet) {
      final c = agentColor('freehand', t);
      expect(c, isNotNull, reason: name);
      for (final (where, bg) in [
        ('base', t.base),
        ('raised', t.raised),
        ('selected', t.selected),
        ('window', t.window),
        ('hovered on window', Color.alphaBlend(t.hover, t.window)),
        ('the open chat', t.accentSoft),
      ]) {
        expect(
          _contrast(c!, bg),
          greaterThanOrEqualTo(3),
          reason: 'freehand on $where, $name',
        );
      }
    }
    expect(agentWords('freehand').command, 'freehand');
    expect(agentWords('freehand').mcpCommand, isNull); // none recorded
  });

  testWidgets('AgentMark draws Freehand’s bundled mark, not a monogram', (
    tester,
  ) async {
    await tester.pumpWidget(themed(const AgentMark('freehand', size: 16)));
    expect(
      find.descendant(
        of: find.byType(AgentMark),
        matching: find.byType(CustomPaint),
      ),
      findsOneWidget,
    );
    expect(find.text('F'), findsNothing);
  });

  testWidgets(
    'SkillsView shows Freehand’s folder notes and disables switches with '
    'noSwitch',
    (tester) async {
      final fake = FakeDaemon([])
        ..answer = (req) => switch (req) {
          ListSkillsRequest(agent: 'freehand') => ListSkillsResponse(
            readsShared: true,
            noSwitch: 'Freehand has no setting to turn a skill off.',
            skills: [
              Skill(
                name: 'release',
                description: 'Cut a release.',
                source: 'user',
                path: '/Users/me/.freehand/skills/release',
                state: 'on',
                tokens: 9,
              ),
              Skill(
                name: 'lint',
                description: 'Run the repo checks.',
                source: 'project',
                path: '/Users/me/site/.freehand/skills/lint',
                state: 'on',
                tokens: 10,
              ),
            ],
          ),
          _ => null,
        };
      final d = await fake.connect(tester);
      d.skillsAgent = 'freehand';
      viewport(tester, const Size(1000, 860));
      await tester.pumpWidget(
        themed(SkillsView(daemon: d, folder: '/Users/me/site'), banner: false),
      );
      await tester.pumpAndSettle();
      expect(
        find.text('In every folder: skills in your Freehand folder.'),
        findsOneWidget,
      );
      expect(
        find.text(
          'In this folder: .freehand/skills here and in the repository’s root, '
          'once Freehand trusts the folder.',
        ),
        findsOneWidget,
      );
      expect(find.text('release'), findsOneWidget);
      expect(find.text('lint'), findsOneWidget);
      final switches = find.byType(Toggle);
      expect(switches, findsNWidgets(2));
      expect(tester.widget<Toggle>(switches.at(0)).onChanged, isNull);
      expect(tester.widget<Toggle>(switches.at(1)).onChanged, isNull);
      d.dispose();
    },
  );
}
