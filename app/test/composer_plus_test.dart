// The composer's + menu, in the form of Claude's app (as it was on
// 2026-11-04): Add files or photos (⌘U), Mention a file, Slash
// commands, each with a drawn icon; no Connectors. Files of any kind become
// file cards and go to the agent as links (ADR 0091).

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:desktop_drop/desktop_drop.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nushi/chats/chat.dart';
import 'package:nushi/composer/attached_files.dart';
import 'package:nushi/composer/clipboard_files.dart';
import 'package:nushi/composer/composer.dart';
import 'package:nushi/composer/composer_plus.dart';
import 'package:nushi/composer/file_cards.dart';
import 'package:nushi/composer/pasted_files.dart';
import 'package:nushi/daemon/daemon.dart';
import 'package:nushi/daemon/errors.dart' show updateOnMac;
import 'package:nushi/flutter_ui.dart';
import 'package:nushi/gen/nushi/v1/nushi.pb.dart';
import 'package:nushi/images/images.dart' show Thumbnails, maxImageBytes;
import 'package:nushi/motion/motion.dart';
import 'package:nushi/native/native.dart';
import 'package:nushi/theme/theme.dart';

import 'fake_daemon.dart';
import 'harness.dart';

/// The last box's daemon, which [_end] lets go of.
Daemon? _daemon;

/// Ends a test on a box: its daemon's timers stop.
void _end() => _daemon?.dispose();

/// A box on a chat whose folder is a new temp folder, [images] whether its
/// agent takes images.
Future<(FakeDaemon, Daemon, ChatState)> _box(
  WidgetTester tester, {
  bool images = true,
  bool dark = true,
  Size size = const Size(640, 260),
}) async {
  viewport(tester, size);
  final folder = Directory.systemTemp.createTempSync('plus').path;
  addTearDown(() => Directory(folder).deleteSync(recursive: true));
  final fake = FakeDaemon([]);
  final d = await fake.connect(tester);
  final chat = ChatState('c', folder)
    ..agent = 'claude'
    ..loaded = true
    ..canImages = images
    ..commands = [Command(name: 'review', description: 'Review the diff')];
  d.chats['c'] = chat;
  final tokens = dark ? Tokens.dark : Tokens.light;
  await tester.pumpWidget(
    themed(
      Column(
        mainAxisAlignment: MainAxisAlignment.end,
        children: [
          ListenableBuilder(
            listenable: chat,
            builder: (context, _) => Composer(chat: chat, daemon: d),
          ),
        ],
      ),
      tokens: tokens,
      banner: false,
    ),
  );
  _daemon = d;
  await tester.pump();
  return (fake, d, chat);
}

/// Writes [name] in [dir] with [bytes] bytes, and returns its path.
String _file(String dir, String name, {int bytes = 12}) {
  return (File('$dir/$name')
        ..createSync(recursive: true)
        ..writeAsBytesSync(Uint8List(bytes)))
      .path;
}

/// A file on disk that counts its reads.
class _ReadCount extends XFile {
  new(super.path);

  int reads = 0;

  @override
  Future<Uint8List> readAsBytes() {
    reads++;
    return super.readAsBytes();
  }
}

/// [pickFiles] and [sendWhole] as they were, after the test.
void _restoreFakes() {
  final (pick, whole) = (pickFiles, sendWhole);
  addTearDown(() {
    pickFiles = pick;
    sendWhole = whole;
  });
}

/// A picture's few bytes: a PNG of one pixel.
final Uint8List _png = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk'
  'YAAAAAYAAjCB0C8AAAAASUVORK5CYII=',
);

/// The clipboard as a test has it: its files and picture.
class _Clipboard implements ClipboardFiles {
  new({required this.onFiles, this.onImage});

  final Future<List<String>> Function() onFiles;
  final Future<Uint8List?> Function()? onImage;

  @override
  Future<List<String>> files() => onFiles();

  @override
  Future<Uint8List?> image() async => await onImage?.call();
}

Future<void> _openMenu(WidgetTester tester) async {
  await tester.tap(find.byTooltip(plusTooltip));
  await tester.pump();
}

SendPromptRequest _sent(FakeDaemon fake) =>
    fake.calls.whereType<SendPromptRequest>().single;

void main() {
  setUpAll(loadFonts);
  setUp(_restoreFakes);

  for (final dark in [true, false]) {
    testWidgets(
      'the menu: its rows, icons and key (${dark ? 'dark' : 'light'})',
      (tester) async {
        await _box(tester, dark: dark);
        await _openMenu(tester);
        for (final row in [
          'Add files or photos',
          'Mention a file',
          'Slash commands',
        ]) {
          expect(find.text(row), findsOne);
        }
        expect(find.text('Connectors'), findsNothing);
        // Above the box, as Claude's, each row with its drawn icon.
        final box = tester.getRect(find.byType(TextField));
        expect(
          tester.getRect(find.text('Slash commands')).bottom,
          lessThan(box.top),
        );
        // Clear of the box's border, as Claude's floats over its box.
        final border = tester.getRect(composerBox);
        // The panel: the nearest Material around every row.
        final top = tester.getRect(find.text('Add files or photos'));
        final panel = find
            .ancestor(
              of: find.text('Slash commands'),
              matching: find.byType(Material),
            )
            .evaluate()
            .map((e) => tester.getRect(find.byWidget(e.widget)))
            .firstWhere((r) => r.contains(top.center));
        expect(border.top - panel.bottom, inInclusiveRange(4, 8));
        expect(
          find.descendant(
            of: find.byType(MenuItemButton),
            matching: find.byType(CustomPaint),
          ),
          findsAtLeast(3),
        );
        await expectLater(
          find.byType(MaterialApp),
          matchesGoldenFile(
            'goldens/composer_plus_${dark ? 'dark' : 'light'}.png',
          ),
        );
        _end();
      },
      variant: onMac,
    );
  }

  testWidgets(
    'Slash commands offers the chat’s commands; Mention a file the files',
    (tester) async {
      final (_, _, chat) = await _box(tester);
      await tester.enterText(find.byType(TextField), 'the login page');
      await _openMenu(tester);
      await tester.tap(find.text('Slash commands'));
      await tester.pump();
      expect(chat.draft.text.text, '/the login page');
      await tester.pump(Motion.standard); // the list grows in
      final review = find.textContaining('/review', findRichText: true);
      expect(review, findsOne);
      await tester.sendKeyEvent(LogicalKeyboardKey.tab); // picks it
      await tester.pump();
      expect(chat.draft.text.text, matches(r'^/\w+ the login page$'));

      await _openMenu(tester);
      await tester.tap(find.text('Mention a file'));
      await tester.pump();
      expect(chat.draft.text.text, contains(' @')); // at the cursor
      _end();
    },
    variant: onMac,
  );

  testWidgets(
    '⌘U picks files: a text file and a PDF are cards and go as links',
    (tester) async {
      final (fake, _, chat) = await _box(tester);
      final elsewhere = Directory.systemTemp.createTempSync('plus').path;
      addTearDown(() => Directory(elsewhere).deleteSync(recursive: true));
      final notes = _file(chat.folder, 'docs/notes.txt');
      final spec = _file(elsewhere, 'spec sheet.pdf', bytes: 3 << 20);
      var opened = 0;
      pickFiles = () async {
        opened++;
        return [XFile(notes), XFile(spec)];
      };
      await tester.tap(find.byType(TextField));
      await press(tester, LogicalKeyboardKey.keyU, cmd: true, settle: false);
      await tester.pump();
      expect(opened, 1);
      expect(find.byType(FileCard), findsNWidgets(2));
      expect(find.text('notes.txt'), findsOne);
      expect(find.text('PDF, 3.0 MB'), findsOne);
      await tester.pumpAndSettle(); // the cards' line grows in
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/composer_file_cards_dark.png'),
      );

      await tester.enterText(find.byType(TextField), 'Check these');
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      final sent = _sent(fake);
      expect(sent.files, ['docs/notes.txt', spec]);
      expect(sent.uploads, isEmpty);
      expect(chat.draft.files.value, isEmpty);
      _end();
    },
    variant: onMac,
  );

  testWidgets('the file cards in the light theme', (tester) async {
    final (_, _, chat) = await _box(tester, dark: false);
    final elsewhere = Directory.systemTemp.createTempSync('plus').path;
    addTearDown(() => Directory(elsewhere).deleteSync(recursive: true));
    final notes = _file(chat.folder, 'docs/notes.txt');
    final spec = _file(elsewhere, 'spec sheet.pdf', bytes: 3 << 20);
    pickFiles = () async => [XFile(notes), XFile(spec)];
    await tester.tap(find.byType(TextField));
    await press(tester, LogicalKeyboardKey.keyU, cmd: true, settle: false);
    await tester.pumpAndSettle();
    expect(find.byType(FileCard), findsNWidgets(2));
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/composer_file_cards_light.png'),
    );
    _end();
  }, variant: onMac);

  testWidgets('⌘U held, or pressed again, opens one panel', (tester) async {
    await _box(tester);
    final panel = Completer<List<XFile>>();
    var opened = 0;
    pickFiles = () {
      opened++;
      return panel.future;
    };
    await tester.tap(find.byType(TextField));
    await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.keyU);
    await tester.sendKeyRepeatEvent(LogicalKeyboardKey.keyU);
    await tester.sendKeyRepeatEvent(LogicalKeyboardKey.keyU);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.keyU);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyU);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
    await tester.pump();
    expect(opened, 1);
    panel.complete(const []);
    await tester.pump();
    await press(tester, LogicalKeyboardKey.keyU, cmd: true, settle: false);
    expect(opened, 2);
    _end();
  }, variant: onMac);

  testWidgets('cards wrapped to a second row start where the first does', (
    tester,
  ) async {
    final (_, _, chat) = await _box(tester, size: const Size(420, 300));
    chat.draft.files.value = [
      for (final n in ['a long name for a file.pdf', 'another long one.txt'])
        AttachedFile(name: n, size: 10, path: '/tmp/$n'),
    ];
    await tester.pumpAndSettle();
    final cards = find.byType(FileCard);
    final first = tester.getRect(cards.at(0));
    final second = tester.getRect(cards.at(1));
    expect(second.top, greaterThan(first.bottom)); // wrapped
    expect(second.left, first.left);
    _end();
  }, variant: onMac);

  testWidgets('an image to an agent without images is a file card', (
    tester,
  ) async {
    final (fake, _, chat) = await _box(tester, images: false);
    final shot = _file(chat.folder, 'shot.png');
    pickFiles = () async => [XFile(shot)];
    await _openMenu(tester);
    await tester.tap(find.text('Add files or photos'));
    await tester.pump();
    await tester.pump();
    expect(find.byType(FileCard), findsOne);
    expect(chat.draft.images.value, isEmpty);
    await tester.tap(find.byType(TextField));
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(_sent(fake).files, ['shot.png']);
    _end();
  }, variant: onMac);

  testWidgets('⌘V of Finder’s files attaches them; Enter waits for the read', (
    tester,
  ) async {
    final (fake, _, chat) = await _box(tester);
    final notes = _file(chat.folder, 'notes.md');
    final clipboard = Completer<List<String>>();
    native.clipboard = _Clipboard(onFiles: () => clipboard.future);
    await tester.enterText(find.byType(TextField), 'This one');
    await press(tester, LogicalKeyboardKey.keyV, cmd: true, settle: false);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter); // before the read
    await tester.pump();
    expect(fake.calls.whereType<SendPromptRequest>(), isEmpty);
    clipboard.complete([notes]);
    await tester.pump();
    await tester.pump();
    expect(_sent(fake).files, ['notes.md']);
    expect(find.byType(FileCard), findsNothing); // sent with it, not left
    _end();
  }, variant: onMac);

  testWidgets('caps: ten files a message, no folders, nothing too large', (
    tester,
  ) async {
    final (_, _, chat) = await _box(tester);
    final eleven = [
      for (var i = 0; i < 11; i++) XFile(_file(chat.folder, 'f$i.txt')),
    ];
    Directory('${chat.folder}/src').createSync();
    expect(
      await attachFiles(chat, [XFile('${chat.folder}/src')], api: apiVersion),
      contains('src is a folder'),
    );
    final refused = await attachFiles(chat, eleven, api: apiVersion);
    expect(refused, contains('10 files at most'));
    expect(chat.draft.files.value, hasLength(maxAttachedFiles));

    chat.draft.files.value = const [];
    sendWhole = true; // the phone's: sent whole, 8 MB each at most
    final big = XFile.fromData(
      Uint8List(maxUploadBytes + 1),
      name: 'big.mov',
      path: 'big.mov',
    );
    final small = XFile.fromData(
      Uint8List(5),
      name: 'notes.txt',
      path: 'notes.txt',
    );
    expect(
      await attachFiles(chat, [big, small], api: apiVersion),
      'big.mov is over 8 MB',
    );
    expect([for (final f in chat.draft.files.value) f.name], ['notes.txt']);
    // A device's files came at API 106 (ADR 0091): a daemon below the
    // floor but past it takes them; one older would drop them unsaid.
    expect(await attachFiles(chat, [small], api: 105), updateOnMac);
    chat.draft.files.value = [];
    expect(await attachFiles(chat, [small], api: apiFloor - 1), '');
    expect([for (final f in chat.draft.files.value) f.name], ['notes.txt']);
    final seven = [
      for (final n in ['a', 'b', 'c'])
        XFile.fromData(Uint8List(7 << 20), name: '$n.mov', path: '$n.mov'),
    ];
    expect(
      await attachFiles(chat, seven, api: apiVersion),
      'c.mov: a message sends 20 MB at most',
    );
    _end();
  }, variant: onMac);

  testWidgets('an image too large to read is a file card; photos count', (
    tester,
  ) async {
    final (_, _, chat) = await _box(tester);
    final big = _ReadCount(
      _file(chat.folder, 'huge.png', bytes: maxImageFileBytes + 1),
    );
    // Its length is real IO, outside the test's fake time.
    expect(
      await tester.runAsync(() => attachFiles(chat, [big], api: apiVersion)),
      '',
    );
    expect(big.reads, 0);
    expect([for (final f in chat.draft.files.value) f.name], ['huge.png']);
    expect(chat.draft.images.value, isEmpty);

    // The phone's photos count toward what a message sends.
    chat.draft.files.value = const [];
    sendWhole = true;
    chat.draft.images.value = [
      for (var i = 0; i < 5; i++)
        ImageData(mimeType: 'image/jpeg', data: Uint8List(maxImageBytes)),
    ];
    final notes = XFile.fromData(
      Uint8List(3 << 20),
      name: 'notes.pdf',
      path: 'notes.pdf',
    );
    expect(
      await attachFiles(chat, [notes], api: apiVersion),
      'notes.pdf: a message sends 20 MB at most',
    );
    final photo = _ReadCount('${chat.folder}/one more.jpg');
    File(photo.path).writeAsBytesSync(Uint8List(10));
    expect(
      await tester.runAsync(() => attachFiles(chat, [photo], api: apiVersion)),
      'one more.jpg: a message sends 20 MB at most',
    );
    expect(photo.reads, 0);
    _end();
  }, variant: onMac);

  testWidgets('the Mac caps what images a message sends too', (tester) async {
    // The images go as bytes from the Mac as well: past about 22 MB the
    // agent refuses the message, with no word of what to take out.
    final (_, _, chat) = await _box(tester);
    chat.draft.images.value = [
      for (var i = 0; i < 5; i++)
        ImageData(mimeType: 'image/jpeg', data: Uint8List(maxImageBytes)),
    ];
    final photo = _ReadCount(_file(chat.folder, 'one more.jpg', bytes: 10));
    expect(
      await tester.runAsync(() => attachFiles(chat, [photo], api: apiVersion)),
      'one more.jpg: a message sends 20 MB at most',
    );
    expect(photo.reads, 0);
    native.clipboard = _Clipboard(
      onFiles: () async => const [],
      onImage: () async => Uint8List(10),
    );
    expect(
      await pasteFiles(chat, api: apiVersion),
      'the picture pasted: a message sends 20 MB at most',
    );
    expect(chat.draft.images.value, hasLength(5));
    _end();
  }, variant: onMac);

  testWidgets('⌘V of a picture into an asleep chat takes it, as the daemon '
      'says its agent does', (tester) async {
    // After a daemon restart an asleep chat has no session; the daemon says
    // what its agent took when it last ran.
    final (_, _, chat) = await _box(tester, images: false);
    chat.listed(ChatStatus(asleep: true, images: true));
    native.clipboard = _Clipboard(
      onFiles: () async => const [],
      onImage: () async => _png,
    );
    await tester.tap(find.byType(TextField));
    await press(tester, LogicalKeyboardKey.keyV, cmd: true, settle: false);
    await tester.pump();
    await tester.runAsync(chat.draft.images.ready);
    await tester.pump();
    expect(chat.draft.images.value.single.data, _png);
    expect(find.byType(Thumbnails), findsOne);
    expect(find.textContaining('Not attached'), findsNothing);
    _end();
  }, variant: onMac);

  testWidgets('⌘V of a picture the agent doesn’t take says so', (tester) async {
    final (_, _, chat) = await _box(tester);
    chat.listed(ChatStatus(asleep: true));
    native.clipboard = _Clipboard(
      onFiles: () async => const [],
      onImage: () async => _png,
    );
    await tester.tap(find.byType(TextField));
    await press(tester, LogicalKeyboardKey.keyV, cmd: true, settle: false);
    await tester.pump();
    await tester.pump();
    expect(chat.draft.images.value, isEmpty);
    expect(
      find.text("Not attached: the picture pasted: Claude doesn't take images"),
      findsOne,
    );
    // Nothing on the clipboard but text: nothing to say.
    native.clipboard = _Clipboard(onFiles: () async => const []);
    expect(await pasteFiles(chat, api: apiVersion), '');
    _end();
  }, variant: onMac);

  testWidgets('the phone’s files go whole, as uploads', (tester) async {
    final (fake, _, chat) = await _box(tester);
    sendWhole = true;
    pickFiles = () async => [
      XFile.fromData(
        Uint8List.fromList([1, 2, 3]),
        name: 'receipt.pdf',
        path: 'receipt.pdf',
      ),
    ];
    await _openMenu(tester);
    await tester.tap(find.text('Add files or photos'));
    await tester.pump();
    await tester.pump();
    expect(find.byType(FileCard), findsOne);
    await tester.tap(find.byType(TextField));
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    final sent = _sent(fake);
    expect(sent.files, isEmpty);
    expect(sent.uploads.single.name, 'receipt.pdf');
    expect(sent.uploads.single.data, [1, 2, 3]);
    _end();
  }, variant: onMac);

  testWidgets('the phone’s picker opens in the tap itself, once', (
    tester,
  ) async {
    // Safari opens a file picker only from inside the tap; Flutter's menu
    // runs a row's pick a frame later.
    await _box(tester);
    sendWhole = true;
    var opened = 0;
    pickFiles = () async {
      opened++;
      return [];
    };
    await _openMenu(tester);
    await tester.tap(find.text('Add files or photos'));
    expect(opened, 1, reason: 'before the next frame');
    await tester.pump();
    await tester.pump();
    expect(opened, 1);
    expect(find.text('Mention a file'), findsNothing, reason: 'menu closed');
    _end();
  }, variant: onMac);

  testWidgets('files pasted into the phone’s page go to the focused box', (
    tester,
  ) async {
    await _box(tester);
    sendWhole = true;
    XFile receipt() => XFile.fromData(
      Uint8List.fromList([1, 2, 3]),
      name: 'receipt.pdf',
      path: 'receipt.pdf',
    );
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pump();
    pastedFiles.add([receipt()]);
    await tester.pump();
    await tester.pump();
    expect(find.byType(FileCard), findsNothing, reason: 'not typing in it');
    await tester.tap(find.byType(TextField));
    await tester.pump();
    pastedFiles.add([receipt()]);
    await tester.pump();
    await tester.pump();
    expect(find.byType(FileCard), findsOne);
    _end();
  }, variant: onMac);

  testWidgets('a file’s name shows its bidi controls marked, never applied', (
    tester,
  ) async {
    final (_, _, chat) = await _box(tester);
    sendWhole = true;
    const spoof = 'report\u202efdp.sh'; // reads "reportsh.pdf" if applied
    expect(
      await attachFiles(chat, [
        XFile.fromData(Uint8List(3), name: spoof, path: spoof),
        XFile.fromData(
          Uint8List(maxUploadBytes + 1),
          name: 'x\u2066.mov',
          path: 'x\u2066.mov',
        ),
      ], api: apiVersion),
      'x\ufffd.mov is over 8 MB',
    );
    await tester.pump();
    expect(find.text('report\ufffdfdp.sh'), findsOne);
    expect(find.textContaining('\u202e'), findsNothing);
    _end();
  }, variant: onMac);

  testWidgets('a message taken back keeps its attached files as cards', (
    tester,
  ) async {
    final (_, d, chat) = await _box(tester);
    _file(chat.folder, 'a.go');
    chat.takeBack.value = QueuedMessage(
      text: 'look at @a.go and these',
      files: ['a.go', 'b.txt', '/Users/me/Downloads/spec.pdf'],
    );
    await tester.pump();
    expect(
      [for (final f in chat.draft.files.value) f.path],
      ['${chat.folder}/b.txt', '/Users/me/Downloads/spec.pdf'],
    );
    expect(chat.draft.mentions, {'a.go'});
    expect(d.chats['c'], chat);
    _end();
  }, variant: onMac);

  testWidgets('Up brings the last message back with its files, uploads too', (
    tester,
  ) async {
    final (_, _, chat) = await _box(tester);
    const saved =
        '/Users/me/Library/Application Support/Nushi/uploads/c/r/a.pdf';
    chat.items.add(
      Item(
        kind: ItemKind.ITEM_KIND_USER_MESSAGE,
        text: 'see @lib/a.dart',
        files: ['lib/a.dart', saved],
      ),
    );
    await tester.tap(find.byType(TextField));
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.pump();
    expect(find.byType(TextField), findsOne);
    expect(chat.draft.mentions, {'lib/a.dart'});
    expect([for (final f in chat.draft.files.value) f.path], [saved]);
    _end();
  }, variant: onMac);

  testWidgets('@ and a longer path doesn’t mention an attached file', (
    tester,
  ) async {
    final (fake, _, chat) = await _box(tester);
    final notes = _file(chat.folder, 'notes.md');
    pickFiles = () async => [XFile(notes)];
    await _openMenu(tester);
    await tester.tap(find.text('Add files or photos'));
    await tester.pump();
    await tester.pump();
    await tester.enterText(find.byType(TextField), 'diff @notes.md.orig');
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    final sent = _sent(fake);
    expect(sent.files, ['notes.md']);

    // Its chip shows, and Up brings it back as a card.
    final item = Item(
      kind: ItemKind.ITEM_KIND_USER_MESSAGE,
      text: sent.text,
      files: sent.files,
    );
    late Widget? chips;
    await tester.pumpWidget(
      themed(
        Builder(
          builder: (context) {
            chips = messageFiles(context, item, chat);
            return const SizedBox();
          },
        ),
      ),
    );
    expect(chips, isNotNull);
    _end();
    final (_, _, again) = await _box(tester);
    again.items.add(item);
    await tester.tap(find.byType(TextField));
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.pump();
    expect(again.draft.mentions, isEmpty);
    expect([for (final f in again.draft.files.value) f.name], ['notes.md']);
    _end();
  }, variant: onMac);

  test('mentionsPath: the whole path after @', () {
    expect(mentionsPath('see @a.md', 'a.md'), isTrue);
    expect(mentionsPath('see @a.md, then', 'a.md'), isTrue);
    expect(mentionsPath('see @a.md. Then', 'a.md'), isTrue);
    expect(mentionsPath('(@a.md)', 'a.md'), isTrue);
    expect(mentionsPath('@a.md.orig and @a.md', 'a.md'), isTrue);
    expect(mentionsPath('see @a.md.orig', 'a.md'), isFalse);
    expect(mentionsPath('see @a.mdx', 'a.md'), isFalse);
    expect(mentionsPath('see @lib/a.md/b', 'lib/a.md'), isFalse);
    expect(mentionsPath('see a.md', 'a.md'), isFalse);
    // Only what could go on a path ends the mention there: anything else
    // after it (CJK, Markdown, a dash, an ellipsis) keeps a picked file.
    for (final text in [
      '@a.mdを見て',
      '`@a.md`',
      '**@a.md**',
      '@a.md—ok',
      '@a.md>',
      '@a.md...',
      '@a.md.',
    ]) {
      expect(mentionsPath(text, 'a.md'), isTrue, reason: text);
    }
    for (final text in ['@a.md_b', '@a.md-b', '@a.md2', '@a.md.b']) {
      expect(mentionsPath(text, 'a.md'), isFalse, reason: text);
    }
  });

  testWidgets('a sent message’s attached files are chips, its mentions not', (
    tester,
  ) async {
    viewport(tester, const Size(640, 200));
    final chat = ChatState('c', '/Users/me/nushi');
    await tester.pumpWidget(
      themed(
        Builder(
          builder: (context) =>
              messageFiles(
                context,
                Item(
                  kind: ItemKind.ITEM_KIND_USER_MESSAGE,
                  text: 'see @lib/a.dart',
                  files: [
                    'lib/a.dart',
                    'docs/b.md',
                    '/tmp/c.pdf',
                    '/tmp/d\u202efdp.sh',
                  ],
                ),
                chat,
              ) ??
              const SizedBox(),
        ),
      ),
    );
    expect(find.byType(FileChip), findsNWidgets(3));
    expect(find.text('d\ufffdfdp.sh'), findsOne);
    expect(find.text('b.md'), findsOne);
    expect(find.text('c.pdf'), findsOne);
    expect(find.text('a.dart'), findsNothing);
    expect(find.byTooltip('/Users/me/nushi/docs/b.md'), findsOne);
  }, variant: onMac);

  testWidgets('files dropped on the chat take the same way', (tester) async {
    final folder = Directory.systemTemp.createTempSync('plus').path;
    addTearDown(() => Directory(folder).deleteSync(recursive: true));
    final c = chat('c', 'claude', 'Drop here', folder: folder);
    final fake = FakeDaemon([c]);
    final d = await openApp(tester, fake, size: const Size(1200, 700));
    final drop = tester.widget<DropTarget>(find.byType(DropTarget).first);
    drop.onDragDone!(
      DropDoneDetails(
        files: [
          DropItemFile(_file(folder, 'a.txt')),
          DropItemFile(_file(folder, 'shot.png')), // no images: a card
          DropItemFile(folder), // a folder: refused, said
        ],
        localPosition: Offset.zero,
        globalPosition: Offset.zero,
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(FileCard), findsNWidgets(2));
    expect(find.textContaining('is a folder'), findsOne);
    await closeView(tester, d);
  }, variant: onMac);
}
