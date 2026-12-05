import 'dart:convert';
import 'dart:io';

import 'package:flutter/widgets.dart' show TextEditingValue, TextSelection;
import 'package:flutter_test/flutter_test.dart';
import 'package:nushi/chats/chat.dart';
import 'package:nushi/composer/drafts.dart';
import 'package:nushi/composer/drafts_mac.dart';
import 'package:nushi/motion/motion.dart';

// A chat's commit message and its side chat's box are kept with its draft
// in drafts.json (ADR 0027's amendment of 2026-12-02): an update quits
// the app, and they were lost.

Directory _dir() {
  final dir = Directory.systemTemp.createTempSync('drafts-boxes');
  addTearDown(() => dir.deleteSync(recursive: true));
  return dir;
}

Map<String, Object?> _file(Directory dir) =>
    jsonDecode(File('${dir.path}/drafts.json').readAsStringSync())
        as Map<String, Object?>;

/// A launch's drafts on [dir], with [c] attached once they're loaded.
Future<Drafts> _launch(Directory dir, ChatState c) async {
  final drafts = Drafts(DraftFiles(dir.path))..attach(c);
  await drafts.loaded;
  return drafts;
}

void main() {
  test('the commit message comes back with its cursor, and goes once '
      'committed', () async {
    final dir = _dir();
    final c = ChatState('c', '/garden');
    final drafts = await _launch(dir, c);
    c.commitMessage.value = const TextEditingValue(
      text: 'Water the ferns\n\nThey dried out.',
      selection: TextSelection.collapsed(offset: 15),
    );
    await drafts.flush();
    expect(_file(dir), {
      'c': {
        'commit': {
          'text': 'Water the ferns\n\nThey dried out.',
          'cursor': [15, 15],
        },
      },
    });

    final again = ChatState('c', '/garden');
    final relaunched = await _launch(dir, again);
    expect(again.commitMessage.text, 'Water the ferns\n\nThey dried out.');
    expect(again.commitMessage.selection.baseOffset, 15);
    expect(again.draft.isEmpty, isTrue);

    // Committed: the box clears, and the file goes at once.
    again.commitMessage.clear();
    await relaunched.flush();
    expect(File('${dir.path}/drafts.json').existsSync(), isFalse);
  });

  testWidgets('the commit message is saved after the draft’s pause, not '
      'at each key', (tester) async {
    final dir = _dir();
    final c = ChatState('c', '/garden');
    final drafts = Drafts(DraftFiles(dir.path))..attach(c);
    await tester.pump();
    c.commitMessage.text = 'Prune';
    await tester.pump(Waits.save - const Duration(milliseconds: 1));
    expect(File('${dir.path}/drafts.json').existsSync(), isFalse);
    await tester.pump(const Duration(milliseconds: 2));
    expect(_file(dir)['c'], {
      'commit': {'text': 'Prune'},
    });
    expect(drafts.ids, ['c']);
  });

  test('the side chat’s box is kept until a side chat of the chat takes '
      'it back, and goes once sent', () async {
    final dir = _dir();
    final c = ChatState('c', '/garden');
    final drafts = await _launch(dir, c);
    final side = ChatState('s1', '/garden');
    c.side.value = side;
    side.draft.text.text = 'Is the soil too wet?';
    c.draft.text.text = 'Plant the kale';
    await drafts.flush();
    expect((_file(dir)['c']! as Map)['side'], {'text': 'Is the soil too wet?'});

    // A relaunch: the side chat is gone, its box kept through a send of
    // the chat's own draft.
    final again = ChatState('c', '/garden');
    final relaunched = await _launch(dir, again);
    expect(again.draft.text.text, 'Plant the kale');
    again.draft.text.clear();
    await relaunched.flush();
    expect(_file(dir)['c'], {
      'side': {'text': 'Is the soil too wet?'},
    });

    // The chat's next side chat takes it back; sent, it goes.
    final next = ChatState('s2', '/garden');
    again.side.value = next;
    expect(next.draft.text.text, 'Is the soil too wet?');
    next.draft.text.clear();
    await relaunched.flush();
    expect(File('${dir.path}/drafts.json').existsSync(), isFalse);
  });
}
