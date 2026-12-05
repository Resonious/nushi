import 'dart:async';
import 'dart:convert';

import 'package:connectrpc/connect.dart';
import 'package:fixnum/fixnum.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nushi/daemon/daemon.dart';
import 'package:nushi/daemon/errors.dart' show updateOnMac;
import 'package:nushi/files/files_pane.dart';
import 'package:nushi/flutter_ui.dart';
import 'package:nushi/gen/nushi/v1/nushi.pb.dart';
import 'package:nushi/main.dart';
import 'package:nushi/phone/phone.dart';
import 'package:nushi/phone/platform.dart';
import 'package:nushi/phone/preview_screen.dart';
import 'package:nushi/preview/preview_path.dart';
import 'package:nushi/settings/settings.dart';
import 'package:nushi/transcript/tool_calls.dart';

import 'fake_daemon.dart';
import 'harness.dart';
import 'shown_source.dart';

const _report = '''
# CI and releases, week of Oct 26

_Steps 344–348 · written by Claude_

## What changed

- CI runs as parallel jobs: four on macOS, three on Linux.
- The app's tests run in two shards, three files at once.
- A release builds the app, relays and web app side by side.

## Timings

| Run          | Before | After |
|--------------|-------:|------:|
| CI on a push |  12:57 |  3:13 |
| Release      |  19:30 |  5:21 |

![the timings](img/timings.png)

![a remote one](https://example.com/logo.png)

## Still slow

Go isn't on the macOS runner image, so each job installs it (about 22 s).

```
make test-app SHARD=1/2
```
''';

const _plan = '# The plan\n\nShip it.\n';

Item _call(String id, String kind, String title, String path) => Item(
  id: id,
  kind: ItemKind.ITEM_KIND_TOOL_CALL,
  toolKind: kind,
  title: title,
  status: 'completed',
  paths: [path],
);

final _items = <Item>[
  Item(
    id: 'u',
    kind: ItemKind.ITEM_KIND_USER_MESSAGE,
    text:
        'Write up what changed in CI and releases this week as '
        'docs/history/release-report.md, with the before/after timings.',
  ),
  _call('r', 'read', 'Read', 'docs/history/notes.md'),
  Item(
    id: 'm',
    kind: ItemKind.ITEM_KIND_AGENT_MESSAGE,
    text: 'I read the step notes; writing the report.',
  ),
  _call('w', 'edit', 'Write', 'docs/history/release-report.md')
    ..diffs.add(
      FileChange(path: 'docs/history/release-report.md', newText: _report),
    ),
  Item(
    id: 'm1',
    kind: ItemKind.ITEM_KIND_AGENT_MESSAGE,
    text: 'The report is written. Now the plan, and the chart.',
  ),
  _call('g', 'edit', 'Edit', 'internal/api/api.go')
    ..diffs.add(
      FileChange(path: 'internal/api/api.go', oldText: 'a\n', newText: 'b\n'),
    ),
  _call('p', 'edit', 'Write', 'docs/plan.md'),
  _call('i', 'edit', 'Write', 'docs/history/img/timings.png'),
  Item(
    id: 'm2',
    kind: ItemKind.ITEM_KIND_AGENT_MESSAGE,
    text: 'The report is written.',
  ),
];

final Chat _chat = chat('c', 'claude', 'Write the release report');

/// A daemon at [api] with that chat; the files asked for go in [asked],
/// each answered once and left open (the daemon keeps watching).
FakeDaemon _fake({int api = apiVersion, List<String>? asked}) {
  final open = <StreamController<WatchChatFileResponse>>[];
  addTearDown(() {
    for (final s in open) {
      unawaited(s.close());
    }
  });
  return FakeDaemon([_chat])
    ..answer = ((input) => switch (input) {
      GetChatRequest() => GetChatResponse(chat: _chat, items: _items),
      PingRequest() => PingResponse(apiVersion: api),
      _ => null,
    })
    ..streams = (input) {
      if (input is! WatchChatFileRequest) return null;
      asked?.add(input.path);
      final path = input.path.startsWith('/')
          ? input.path
          : '/Users/me/nushi/${input.path}';
      final text = switch (input.path) {
        'docs/history/release-report.md' => _report,
        'docs/plan.md' => _plan,
        _ => null,
      };
      final s = StreamController<WatchChatFileResponse>();
      open.add(s);
      s.add(
        text == null
            ? WatchChatFileResponse(path: path, missing: true)
            : WatchChatFileResponse(
                path: path,
                data: utf8.encode(text),
                size: Int64(text.length),
              ),
      );
      return s.stream;
    };
}

/// The Mac app on that chat.
Future<Daemon> _app(
  WidgetTester tester, {
  double width = 1700,
  List<String>? asked,
}) async {
  showDetails.value = false;
  final d = await openApp(tester, _fake(asked: asked), size: Size(width, 900));
  return d;
}

/// The phone in that chat, its Mac's daemon at [api]; [watch] in place
/// of the fake's file watches when given.
Future<(Phone, PhonePlatform)> _phone(
  WidgetTester tester, {
  int api = apiVersion,
  Stream<Object>? Function(Object input)? watch,
}) async {
  viewport(tester, const Size(390, 844), ratio: 3);
  tester.platformDispatcher.accessibilityFeaturesTestValue =
      const FakeAccessibilityFeatures(disableAnimations: true);
  addTearDown(tester.platformDispatcher.clearAllTestValues);
  final platform = PhonePlatform()..saved = pairedRecord();
  final fake = _fake(api: api);
  if (watch != null) fake.streams = watch;
  final phone = await startPhone(tester, fake, platform: platform);
  await tester.tap(find.text('Write the release report'));
  await tester.pumpAndSettle();
  return (phone, platform);
}

Finder _previewOf(String id) => find.descendant(
  of: find.byWidgetPredicate((w) => w is ToolCallView && w.item.id == id),
  matching: find.byType(PreviewButton),
);

Finder get _groupPreview => find.descendant(
  of: find.byType(RunView),
  matching: find.byWidgetPredicate(
    (w) => w is PreviewButton && w.path == 'docs/history/img/timings.png',
  ),
);

Finder get _buttons => find.descendant(
  of: find.byType(PreviewButton),
  matching: find.text('Preview'),
);

void main() {
  setUpAll(loadFonts);

  testWidgets('Preview on rows that wrote Markdown or an image', (
    tester,
  ) async {
    final d = await _app(tester);
    // The report's row, and the folded run of three (its last: the image).
    expect(_buttons, findsNWidgets(2));
    expect(
      find.descendant(of: _previewOf('w'), matching: find.text('Preview')),
      findsOneWidget,
    );
    expect(_groupPreview, findsOneWidget);
    // Opened, the run's rows: the plan and the image; not the Go file.
    await tester.tap(find.text('Edited 3 files'));
    await tester.pumpAndSettle();
    expect(_buttons, findsNWidgets(4));
    expect(_previewOf('p'), findsOneWidget);
    expect(_previewOf('i'), findsOneWidget);
    expect(_previewOf('g'), findsNothing);
    d.dispose();
  }, variant: onMac);

  testWidgets('the phone: the preview full screen, Back to the chat', (
    tester,
  ) async {
    final (phone, platform) = await _phone(tester);
    final rows = platform.entries.length;
    await tester.tap(
      find.descendant(of: _previewOf('w'), matching: find.text('Preview')),
    );
    await tester.pumpAndSettle();
    final screen = find.byType(PreviewScreen);
    expect(screen, findsOneWidget);
    expect(platform.entries.length, rows + 1); // its own history entry
    Finder inScreen(Finder f) => find.descendant(of: screen, matching: f);
    expect(inScreen(find.text('release-report.md')), findsOneWidget);
    expect(inScreen(find.text('Live')), findsOneWidget);
    expect(
      inScreen(
        find.textContaining(
          'CI and releases, week of Oct 26',
          findRichText: true,
        ),
      ),
      findsOneWidget,
    );
    await tester.tap(inScreen(find.byType(SourceButton)));
    await tester.pumpAndSettle();
    expect(inScreen(find.textContaining('| CI on a push |')), findsOneWidget);
    expect(inScreen(find.text('Show in Finder')), findsNothing);
    await tester.tap(find.bySemanticsLabel('Back'));
    await tester.pumpAndSettle();
    expect(screen, findsNothing);
    expect(find.text('Write the release report'), findsOneWidget);
    await endPhone(tester, phone);
  }, variant: onPhone);

  // The phone is never blocked (ADR 0004): a daemon below the floor may
  // lack the watch, and its preview then says how to update it.
  testWidgets('on a daemon below the floor that lacks the watch, the '
      "phone's preview says to update it on the Mac", (tester) async {
    final (phone, _) = await _phone(
      tester,
      api: apiFloor - 1,
      // The call fails as it starts, as Connect's does for a procedure
      // the daemon doesn't serve.
      watch: (input) => input is WatchChatFileRequest
          ? throw ConnectException(Code.unimplemented, 'no such call')
          : null,
    );
    await tester.tap(
      find.descendant(of: _previewOf('w'), matching: find.text('Preview')),
    );
    await tester.pumpAndSettle();
    expect(find.byType(PreviewScreen), findsOneWidget);
    expect(find.text(updateOnMac), findsWidgets);
    expect(find.textContaining('no such call'), findsNothing);
    await endPhone(tester, phone);
  }, variant: onPhone);

  testWidgets('the pane: rendered, its source, another file, closed', (
    tester,
  ) async {
    final asked = <String>[];
    final d = await _app(tester, asked: asked);
    final pane = find.byType(FilesPane);
    expect(pane, findsNothing);

    await tester.tap(
      find.descendant(of: _previewOf('w'), matching: find.text('Preview')),
    );
    await tester.pumpAndSettle();
    expect(pane, findsOneWidget);
    Finder inPane(Finder f) => find.descendant(of: pane, matching: f);
    expect(inPane(find.text('release-report.md')), findsOneWidget);
    expect(inPane(find.text('Live')), findsOneWidget);
    // Rendered: the heading's text without its #, the table's cells.
    expect(
      inPane(
        find.textContaining(
          'CI and releases, week of Oct 26',
          findRichText: true,
        ),
      ),
      findsOneWidget,
    );
    expect(
      inPane(find.textContaining('# CI and releases', findRichText: true)),
      findsNothing,
    );
    // The relative image through the daemon, beside the file (missing
    // here: its alt text); the remote one as text.
    expect(asked, [
      'docs/history/release-report.md',
      '/Users/me/nushi/docs/history/img/timings.png',
    ]);
    expect(inPane(find.text('[image: the timings]')), findsOneWidget);
    expect(
      inPane(find.textContaining('[image: a remote one]', findRichText: true)),
      findsOneWidget,
    );

    // Source: the text as written.
    await tester.tap(inPane(find.byType(SourceButton)));
    await tester.pumpAndSettle();
    expect(
      inPane(sourceText('# CI and releases, week of Oct 26')),
      findsOneWidget,
    );
    expect(inPane(sourceText('| CI on a push |')), findsOneWidget);

    // Another row's Preview switches the pane to its file.
    await tester.tap(find.text('Edited 3 files'));
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(of: _previewOf('p'), matching: find.text('Preview')),
    );
    await tester.pumpAndSettle();
    expect(pane, findsOneWidget);
    expect(inPane(find.text('plan.md')), findsOneWidget);
    expect(inPane(find.text('Ship it.', findRichText: true)), findsOneWidget);
    expect(asked.last, 'docs/plan.md');

    await tester.tap(inPane(find.byTooltip('Close')));
    await tester.pumpAndSettle();
    expect(pane, findsNothing);
    d.dispose();
  }, variant: macCodeViews);

  testWidgets('the pane with a Markdown file, dark, wide', (tester) async {
    final d = await _app(tester);
    tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
    addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
    await tester.tap(
      find.descendant(of: _previewOf('w'), matching: find.text('Preview')),
    );
    await tester.pumpAndSettle();
    // Its header's buttons at its right edge.
    expect(tester.getTopRight(find.byTooltip('Close')).dx, greaterThan(1660));
    await render(tester, find.byType(NushiApp), 'preview_markdown_dark');
    d.dispose();
  }, variant: onMac);
}
