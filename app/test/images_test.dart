import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:nushi/flutter_ui.dart';
import 'package:nushi/gen/nushi/v1/nushi.connect.client.dart';
import 'package:nushi/gen/nushi/v1/nushi.pb.dart';
import 'package:nushi/images/chat_images.dart' show bytesOf;
import 'package:nushi/images/images.dart';
import 'package:nushi/jira/jira_issue_parts.dart';

import 'fake_daemon.dart';
import 'harness.dart';

void main() {
  test('a markdown image reads only a regular file of a few MB', () async {
    final dir = Directory.systemTemp.createTempSync('images');
    addTearDown(() => dir.deleteSync(recursive: true));
    final small = File('${dir.path}/a.png')..writeAsBytesSync([1, 2, 3]);
    final big = File('${dir.path}/b.png')
      ..writeAsBytesSync(List.filled(maxImageFile + 1, 0));
    Process.runSync('mkfifo', ['${dir.path}/fifo']);
    Future<bool> refused(String path) async => !await readableImage(path);
    expect(await refused(small.path), isFalse);
    expect(await refused(big.path), isTrue);
    expect(await refused('/dev/zero'), isTrue);
    expect(await refused('${dir.path}/fifo'), isTrue);
    expect(await refused('${dir.path}/missing.png'), isTrue);
    // A host or a query: not a local file, and no throw.
    for (final u in [
      'file://evil.com/a.png',
      '//host/a.png',
      '/assets/logo.png?raw=true',
      // Security fix review 2026-11-04: toFilePath throws on an encoded
      // slash, which broke the whole message's render.
      '/a%2Fb.png',
      'file:///a%2Fb.png',
    ]) {
      expect(markdownImage(Uri.parse(u), 'x'), isA<Text>(), reason: u);
    }
  });

  // Chat review 2026-11-04: a path in an agent's Markdown was checked on
  // the UI thread, so one on a network volume that doesn't answer froze
  // the window. The build never waits on the file.
  testWidgets("a local image's file is checked off the UI thread", (
    tester,
  ) async {
    final asked = <String>[];
    final answer = Completer<bool>();
    final readable = readableImage;
    readableImage = (path) {
      asked.add(path);
      return answer.future;
    };
    addTearDown(() => readableImage = readable);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: markdownImage(Uri.file('/Volumes/share/a.png'), 'x'),
        ),
      ),
    );
    expect(asked, ['/Volumes/share/a.png']);
    expect(find.byType(Image), findsNothing);
    answer.complete(false);
    await tester.pump();
    expect(find.text('[image: x (not an image file Nushi reads)]'), findsOne);
  });

  test(
    'an image still being prepared joins the images there are then',
    () async {
      final slow = Completer<ImageData>();
      final images = Attachments(prepare: (_) => slow.future)
        ..value = [ImageData(mimeType: 'image/png')];
      final adding = images.add(Uint8List(1));
      var ready = false;
      unawaited(images.ready().then((_) => ready = true));
      images.clear(); // sent meanwhile
      await Future<void>.delayed(Duration.zero);
      expect(ready, isFalse);
      slow.complete(ImageData(mimeType: 'image/jpeg'));
      await adding;
      await Future<void>.delayed(Duration.zero);
      expect([for (final i in images.value) i.mimeType], ['image/jpeg']);
      expect(ready, isTrue);
    },
  );

  // The review's proof (2026-11-04): Enter while a file was still being
  // read, or between two files of one drop, sent too few images. Each way
  // of attaching (attached_files.dart) reads inside track().
  test('ready() waits for a read inside track()', () async {
    final read = Completer<Uint8List>();
    final images = Attachments(
      prepare: (bytes) async => ImageData(mimeType: 'image/png', data: bytes),
    );
    final adding = images.track(
      () async => await images.add(await read.future),
    );
    var ready = false;
    unawaited(images.ready().then((_) => ready = true));
    await Future<void>.delayed(Duration.zero);
    expect(ready, isFalse, reason: 'the read is still going');
    read.complete(Uint8List(1));
    await adding;
    await Future<void>.delayed(Duration.zero);
    expect((ready, images.value.length), (true, 1));
  });

  test('ready() between two files of one drop', () async {
    final second = Completer<Uint8List>();
    final images = Attachments(
      prepare: (bytes) async => ImageData(mimeType: 'image/png', data: bytes),
    );
    final adding = images.track(() async {
      await images.add(Uint8List(1));
      await images.add(await second.future);
    });
    while (images.value.isEmpty) {
      await Future<void>.delayed(Duration.zero); // the first shows: Enter
    }
    var ready = false;
    unawaited(images.ready().then((_) => ready = true));
    await Future<void>.delayed(Duration.zero);
    expect(ready, isFalse);
    second.complete(Uint8List(2));
    await adding;
    await Future<void>.delayed(Duration.zero);
    expect((ready, images.value.length), (true, 2));
  });

  // An image's bytes come from protobuf as a Uint8List already: shown as
  // they are, they aren't held twice, and an image made again on a
  // rebuild is the same image (one entry in the image cache, one decode).
  test('bytesOf passes a Uint8List through and copies only a list', () {
    final bytes = Uint8List.fromList([1, 2, 3]);
    expect(bytesOf(bytes), same(bytes));
    expect(
      bytesOf([1, 2, 3]),
      isA<Uint8List>().having((b) => b, 'bytes', [1, 2, 3]),
    );
  });

  testWidgets('a message’s image shows the bytes it came with', (tester) async {
    final image = ImageData(mimeType: 'image/png', data: Uint8List(8));
    await tester.pumpWidget(themed(Thumbnails([image])));
    final shown = tester.widget<ClickableImage>(find.byType(ClickableImage));
    expect((shown.image as MemoryImage).bytes, same(image.data));
  });

  testWidgets('a Jira attachment is the same image on every build', (
    tester,
  ) async {
    final got = GetJiraAttachmentResponse(
      mimeType: 'image/png',
      data: Uint8List(8),
    );
    final fake = FakeDaemon([])
      ..answer = (input) => input is GetJiraAttachmentRequest ? got : null;
    final client = NushiServiceClient(fake);
    final shown = <ImageProvider>[];
    for (var i = 0; i < 2; i++) {
      await tester.pumpWidget(
        themed(AttachmentImage(client, 'bytes.example', '1', size: 320)),
      );
      await tester.pump();
      shown.add(
        tester.widget<ClickableImage>(find.byType(ClickableImage)).image,
      );
    }
    expect((shown.first as MemoryImage).bytes, same(got.data));
    expect(shown.last, shown.first);
  });
}
