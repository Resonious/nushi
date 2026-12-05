import 'package:flutter_test/flutter_test.dart';
import 'package:nushi/controls/widgets.dart';
import 'package:nushi/flutter_ui.dart';
import 'package:nushi/gen/nushi/v1/nushi.pb.dart';
import 'package:nushi/main.dart';
import 'package:nushi/motion/motion.dart';
import 'package:nushi/settings/settings.dart';
import 'package:nushi/theme/theme.dart';

import 'fake_daemon.dart' show loadFonts;
import 'gallery/busy_sheet.dart';
import 'harness.dart';
import 'pull_fixture.dart';

// To look at (`make renders`, ADR 0153): every control at rest and busy
// side by side, wide and at the narrowest window, in both themes; and the
// pull request widget's Clean up… link and pill (wide, and as narrow as
// the details panel still shows), then the dialog a press opens at once.

final _wt = Worktree(
  repo: '/Users/me/greenhouse',
  path: '/Users/me/greenhouse/.worktrees/water-the-ferns',
  branch: 'water-the-ferns',
  base: 'main',
);

void main() {
  setUpAll(loadFonts);
  rendersOnly();

  for (final (width, cell) in const [(1700.0, 300.0), (720.0, 250.0)]) {
    for (final tokens in [Tokens.dark, Tokens.light]) {
      final b = tokens.brightness.name;
      renderTest('every control, ${width.toInt()}, $b', (tester) async {
        viewport(tester, Size(width, 1500));
        await tester.pumpWidget(
          themed(
            Builder(
              builder: (context) => ColoredBox(
                color: NushiTheme.of(context).t.base,
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: busyRows(cell: cell),
                  ),
                ),
              ),
            ),
            tokens: tokens,
            still: true,
            banner: false,
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        await render(
          tester,
          find.byType(MaterialApp),
          'controls-${width.toInt()}-$b',
        );
      }, variant: onMac);
    }
  }

  for (final (width, height) in const [(1700.0, 900.0), (1160.0, 760.0)]) {
    for (final brightness in Brightness.values) {
      final name = '${width.toInt()}-${brightness.name}';
      renderTest('the pull request widget, $name', (tester) async {
        final (d, _) = await openPullTab(
          tester,
          fixturePull()..item.state = 'merged',
          details: true,
          open: false,
          worktree: _wt,
          brightness: brightness,
          size: Size(width, height),
          more: (input) => switch (input) {
            GetCleanUpRequest() => GetCleanUpResponse(
              worktree: _wt,
              state: WorktreeState(commits: 1),
            ),
            _ => null,
          },
        );
        final app = find.byType(NushiApp);
        await render(tester, app, 'pull-widget-$name');
        // Folded: the summary's Clean up… link.
        collapsedWidgets.value = {'Pull request'};
        await tester.pumpAndSettle();
        await render(tester, app, 'pull-widget-folded-$name');
        collapsedWidgets.value = {};
        await tester.pumpAndSettle();
        // The pill pressed, its dialog's entry drawn: what shows then.
        await tester.tap(find.widgetWithText(PillButton, 'Clean up…'));
        await tester.pump();
        await tester.pump(Motion.enter);
        await render(tester, app, 'pull-widget-pressed-$name');
        await tester.pumpAndSettle();
        d.dispose();
      }, variant: onMac);
    }
  }
}
