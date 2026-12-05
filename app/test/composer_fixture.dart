import 'package:flutter_test/flutter_test.dart';
import 'package:nushi/composer/composer.dart';
import 'package:nushi/flutter_ui.dart';
import 'package:nushi/settings/settings.dart' show showDetails;

import 'fake_daemon.dart';
import 'harness.dart';

/// The composer's box, the card around its text and its row of controls:
/// the nearest box around [Composer]'s text field with corners and a
/// border. One finder, so every test means the same box.
Finder get composerBox => find
    .ancestor(
      of: find.descendant(
        of: find.byType(Composer),
        matching: find.byType(TextField),
      ),
      matching: find.byWidgetPredicate(
        (w) =>
            w is Container &&
            w.decoration is BoxDecoration &&
            (w.decoration! as BoxDecoration).borderRadius != null &&
            (w.decoration! as BoxDecoration).border != null,
      ),
    )
    .first;

/// The app on a chat of its own, 1200 by 700 with the details hidden, its
/// composer's field tapped: the field's controller, and what closes the
/// app.
Future<(TextEditingController, Future<void> Function())> typingInComposer(
  WidgetTester tester,
) async {
  showDetails.value = false;
  final fake = FakeDaemon([chat('c', 'claude', 'Lists')]);
  final d = await openApp(tester, fake, size: const Size(1200, 700));
  final field = find.descendant(
    of: find.byType(Composer),
    matching: find.byType(TextField),
  );
  await tester.tap(field);
  await tester.pump();
  return (
    tester.widget<TextField>(field).controller!,
    () => closeView(tester, d),
  );
}
