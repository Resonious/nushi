import 'package:flutter_test/flutter_test.dart';
import 'package:nushi/chats/chat.dart';
import 'package:nushi/flutter_ui.dart';
import 'package:nushi/gen/nushi/v1/nushi.pb.dart';
import 'package:nushi/preview/preview.dart';
import 'package:nushi/transcript/items.dart';
import 'package:nushi/transcript/selection_lines.dart';
import 'package:nushi/transcript/vim/transcript_text.dart';
import 'package:nushi/transcript/vim/transcript_vim_edges.dart';

import 'fake_daemon.dart';
import 'harness.dart';

const _column = ValueKey<String>('column');

/// A tree shaped as the transcript's: one `SelectionArea`, a context
/// directly under it ([root]), a scroll view with [TranscriptScrollPhysics]
/// and a column of keyed entries.
class VimTree {
  new _(this.tester, this.keys, this.byKeys, this.scroll);

  final WidgetTester tester;
  final List<String> keys;

  /// Whether the keys move the selection: the physics reads it.
  final ValueNotifier<bool> byKeys;
  final ScrollController scroll;
  late BuildContext root;

  /// The entries as laid out now, a fresh walk.
  TranscriptWalk walk() =>
      TranscriptWalk.column(tester.renderObject(find.byKey(_column)), keys);

  /// The entry [key]'s index.
  int at(String key) => keys.indexOf(key);

  /// What is selected, with its lines, as a copy takes it.
  String selected() =>
      selectionLines(tester.renderObject(find.byType(SelectableRegion)));
}

/// [entries] (each a key and its view) in a [VimTree] of [size].
Future<VimTree> vimTree(
  WidgetTester tester,
  List<(String, Widget)> entries, {
  Size size = const Size(800, 600),
}) async {
  viewport(tester, size);
  final byKeys = ValueNotifier(true);
  final scroll = ScrollController();
  addTearDown(byKeys.dispose);
  addTearDown(scroll.dispose);
  final tree = VimTree._(
    tester,
    [for (final (k, _) in entries) k],
    byKeys,
    scroll,
  );
  await tester.pumpWidget(
    themed(
      SelectionArea(
        child: Builder(
          builder: (context) {
            tree.root = context;
            return SingleChildScrollView(
              controller: scroll,
              physics: TranscriptScrollPhysics(byKeys),
              child: Column(
                key: _column,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final (key, child) in entries)
                    Padding(
                      key: ValueKey(key),
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                      child: child,
                    ),
                ],
              ),
            );
          },
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return tree;
}

/// [items] as a chat's transcript shows them, each keyed by its id; a
/// file named in [files] is there, so its name is a link.
Future<List<(String, Widget)>> itemEntries(
  WidgetTester tester,
  List<Item> items, {
  List<String> files = const [],
}) async {
  final fake = FakeDaemon([])
    ..answer = (input) => switch (input) {
      FindChatFilesRequest() => FindChatFilesResponse(found: files),
      _ => null,
    };
  final d = await fake.connect(tester);
  addTearDown(d.dispose);
  final chat = ChatState('c', '/x')
    ..agent = 'claude'
    ..loaded = true
    ..items.addAll(items);
  return [
    for (final item in items)
      (
        item.id,
        // A file's name is a link only where a preview can open it.
        Previews(
          open: (_) {},
          child: ItemView(item, chat, d, live: false, still: false),
        ),
      ),
  ];
}
