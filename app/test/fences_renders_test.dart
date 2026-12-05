import 'package:flutter_test/flutter_test.dart';
import 'package:nushi/flutter_ui.dart';
import 'package:nushi/main.dart';
import 'package:nushi/settings/settings.dart';

import 'fake_daemon.dart';
import 'fences_samples.dart';
import 'harness.dart';

// Pictures of a reply pasted into a code block of one's own and sent, and
// of an agent's reply that nests a block the same way: an inner block with
// a language (a), and one without (c). Drawn before and after a change
// (`--dart-define=STAGE=before`), to look at.

const String _stage = String.fromEnvironment('STAGE', defaultValue: 'after');

void main() {
  setUpAll(loadFonts);
  rendersOnly();

  for (final (name, text) in [('a', nestedWithLanguage), ('c', nestedBare)]) {
    for (final b in Brightness.values) {
      renderTest('case $name, ${b.name}', (tester) async {
        showDetails.value = false;
        final fake = FakeDaemon([chat('c', 'claude', 'Bakery')])
          ..chatItems['c'] = [
            userSays('u', 'Why does the timer stop?\n$text'),
            agentSays('m', 'Here is what it does:\n\n$text\n\nThat is all.'),
          ];
        final d = await openApp(
          tester,
          fake,
          size: const Size(1100, 900),
          brightness: b,
        );
        await render(tester, find.byType(NushiApp), '$_stage-$name-${b.name}');
        await closeView(tester, d);
      }, variant: onMac);
    }
  }
}
