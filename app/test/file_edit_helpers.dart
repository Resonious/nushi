/// What the preview editor's tests share (ADR 0096): the Mac app on a
/// chat with files on its fake disk, and the driver of both editing
/// engines while the new code editor's switch lives (spec C.4.6): a
/// variant running a test on each, and ways to click, place the caret,
/// type and read the text that work on either.
library;

import 'dart:async';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nushi/chat.dart';
import 'package:nushi/daemon.dart';
import 'package:nushi/edit_bars.dart';
import 'package:nushi/file_edit.dart';
import 'package:nushi/gen/nushi/v1/nushi.pb.dart';
import 'package:nushi/settings.dart';
import 'package:nushi/source_editor.dart';
import 'package:nushi/sumi_view.dart';
import 'package:re_editor/re_editor.dart';
import 'package:sumi/sumi.dart';

import 'fake_daemon.dart';
import 'harness.dart';
import 'ime_helpers.dart';

/// The chat whose files are edited, and its transcript.
final Chat editChat = chat('c', 'claude', 'Fix the parser');

final editItems = [
  Item(id: 'u', kind: ItemKind.ITEM_KIND_USER_MESSAGE, text: 'Tidy main.go'),
  Item(
    id: 'm',
    kind: ItemKind.ITEM_KIND_AGENT_MESSAGE,
    text: 'I tidied the parser in main.go.',
  ),
];

/// A Go file, indented with tabs.
const goSource = 'package main\n\nfunc main() {\n\tprintln("hi")\n}\n';

/// A Go file as gofmt leaves it (tabs to indent), with tabs mid-line too.
const tabbed =
    'package main\n'
    '\n'
    'import "fmt"\n'
    '\n'
    '// point is where a label goes.\n'
    'type point struct {\n'
    '\tx, y\tint    // across\n'
    '\tlabel\tstring // the name\n'
    '}\n'
    '\n'
    'func main() {\n'
    '\tp := point{1, 2, "a"}\n'
    '\tif p.x > 0 {\n'
    '\t\tfmt.Println(p.label)\t// said once\n'
    '\t}\n'
    '}\n';

/// [b]'s sha256, as the daemon gives it.
String sumOf(List<int> b) => sha256.convert(b).toString();

/// The Mac app on that chat ([more] chats beside it), [files] on its
/// fake disk, [open] in the preview; the tree lists [folder] at the
/// chat's folder (empty without it); GetDiff answers [fileDiffs] for one
/// file (`FakeDaemon.fileDiffs`); the chat's transcript is [items];
/// [answer] goes first for anything else (`FakeDaemon.answer`); the
/// files in [readOnly] can't be written, so show read-only.
Future<(Daemon, FakeDaemon)> openEditor(
  WidgetTester tester,
  Map<String, List<int>?> files, {
  List<String> open = const ['main.go'],
  double width = 1700,
  Brightness brightness = Brightness.light,
  List<Chat> more = const [],
  List<FolderEntry> folder = const [],
  Map<String, Object> fileDiffs = const {},
  List<Item>? items,
  Object? Function(Object input)? answer,
  Set<String> readOnly = const {},
}) async {
  showDetails.value = false;
  final fake = FakeDaemon([editChat, ...more])
    ..answer = ((input) =>
        answer?.call(input) ??
        switch (input) {
          GetChatRequest(chatId: 'c') => GetChatResponse(
            chat: editChat,
            items: items ?? editItems,
          ),
          GetChatRequest(:final chatId) => GetChatResponse(
            chat: more.firstWhere((c) => c.id == chatId),
          ),
          _ => null,
        });
  if (folder.isNotEmpty) {
    fake.streams = (input) {
      if (input is! WatchChatFolderRequest) return null;
      final s = StreamController<WatchChatFolderResponse>();
      addTearDown(s.close);
      s.add(
        WatchChatFolderResponse(
          folders: [FolderListing(path: input.path, entries: folder)],
        ),
      );
      return s.stream;
    };
  }
  fake.files.addAll(files);
  fake.readOnlyFiles.addAll(readOnly);
  fake.fileDiffs.addAll(fileDiffs);
  final d = await openApp(
    tester,
    fake,
    size: Size(width, 900),
    brightness: brightness,
  );
  open.forEach(d.chats['c']!.openInFiles);
  await tester.pumpAndSettle();
  return (d, fake);
}

/// Ends the test: its edits' highlighting timers run out, the app goes.
Future<void> endEditor(WidgetTester tester, Daemon d) async {
  await tester.pump(const Duration(seconds: 1));
  await closeView(tester, d);
}

/// The chat 'c'.
ChatState chatC(Daemon d) => d.chats['c']!;

/// Chat 'c''s edit of [path].
FileEdit editOf(Daemon d, [String path = 'main.go']) => chatC(d).edits[path]!;

/// A tab's unsaved dot.
Finder get unsavedDot => find.byType(UnsavedDot);

/// A test on each of [platforms], once on re_editor's engine and once on
/// sumi's: the new code editor's switch off, then on, before any file
/// opens (an edit keeps the engine it was made with, spec C.1.6); with
/// [reEditorOnly], on re_editor's alone, for what goes with it at S6.
final class Engines extends TestVariant<(TargetPlatform, bool)> {
  const new(this.platforms, {this.reEditorOnly = false});

  final Set<TargetPlatform> platforms;

  /// Whether the test runs on re_editor's engine only.
  final bool reEditorOnly;

  @override
  Iterable<(TargetPlatform, bool)> get values => [
    for (final p in platforms) ...[(p, false), if (!reEditorOnly) (p, true)],
  ];

  @override
  String describeValue((TargetPlatform, bool) value) =>
      '${value.$1.name}, ${value.$2 ? 'new editor' : 're_editor'}';

  @override
  Future<TargetPlatform?> setUp((TargetPlatform, bool) value) async {
    final was = debugDefaultTargetPlatformOverride;
    debugDefaultTargetPlatformOverride = value.$1;
    newCodeEditor.value = value.$2;
    return was;
  }

  @override
  Future<void> tearDown(
    (TargetPlatform, bool) value,
    covariant TargetPlatform? memento,
  ) async => debugDefaultTargetPlatformOverride = memento;
}

/// Both engines on the Mac.
const onMacEngines = Engines({TargetPlatform.macOS});

/// Both engines on Linux.
const onLinuxEngines = Engines({TargetPlatform.linux});

/// re_editor's engine alone on the Mac, the switch off: a test of what
/// goes with re_editor at S6 (spec C.4.6).
const onMacReEditor = Engines({TargetPlatform.macOS}, reEditorOnly: true);

/// Whether files open in sumi's engine in this test (the switch on).
bool get onNewEngine => newEditorOn;

/// [openEditor] with the new editor switched on before the files open:
/// for a test of the new engine alone.
Future<(Daemon, FakeDaemon)> openSumiEditor(
  WidgetTester tester,
  Map<String, List<int>?> files, {
  List<String> open = const ['main.go'],
  double width = 1700,
  Set<String> readOnly = const {},
}) {
  newCodeEditor.value = true;
  return openEditor(
    tester,
    files,
    open: open,
    width: width,
    readOnly: readOnly,
  );
}

/// The view of the file being edited: re_editor's [SourceEditor], or the
/// code view of an edit.
Finder get editorView => onNewEngine
    ? find.byWidgetPredicate(
        (w) => w is CodeTextView && w.edit != null,
        description: 'editable code view',
      )
    : find.byType(SourceEditor);

/// What takes the editor's clicks: re_editor's [CodeEditor], or the
/// editable [CodeText].
Finder get editorText => onNewEngine ? editableCode : find.byType(CodeEditor);

/// The one editable code view shown.
Finder get editableCode =>
    find.byWidgetPredicate((w) => w is CodeText && !w.controller.readOnly);

/// The controller of the one editable code view shown.
CodeTextController sumiController(WidgetTester tester) =>
    tester.widget<CodeText>(editableCode).controller;

/// The debug label of the editor's focus node.
String get editorLabel => onNewEngine ? 'code editor' : 'editor';

/// Whether the editor has the keyboard focus.
bool get editorFocused =>
    FocusManager.instance.primaryFocus?.debugLabel == editorLabel;

/// Clicks into the editor, as a mouse on the desktop: the focus there and
/// the caret where it lands.
Future<void> tapEditor(WidgetTester tester) async {
  if (onNewEngine) {
    await tester.tap(editorText, kind: PointerDeviceKind.mouse);
  } else {
    await tester.tap(editorText);
  }
  await tester.pump();
}

/// Clicks into the editable code view so it has focus and an input
/// connection, the caret at [offset] when given.
Future<CodeTextController> focusSumi(WidgetTester tester, {int? offset}) async {
  await tester.tap(editableCode, kind: PointerDeviceKind.mouse);
  await tester.pump();
  final c = sumiController(tester);
  if (offset != null) {
    c.selection = CodeSelection.caret(offset);
    await tester.pump();
  }
  return c;
}

/// The text the new editor shows, with its own line endings.
String sumiText(WidgetTester tester) =>
    sumiController(tester).document.toRawString();

/// [e]'s caret at [column] of [line] (both from 0), or a selection from
/// there to [toColumn] of [toLine].
void placeCaret(
  FileEdit e,
  int line,
  int column, {
  int? toLine,
  int? toColumn,
}) {
  final (endLine, endColumn) = (toLine ?? line, toColumn ?? column);
  switch (e.code) {
    case final c?:
      final d = c.document;
      c.selection = CodeSelection.single(
        SelectionRange(
          d.lineStart(line) + column,
          d.lineStart(endLine) + endColumn,
        ),
      );
    case null:
      e.controller.selection = CodeLineSelection(
        baseIndex: line,
        baseOffset: column,
        extentIndex: endLine,
        extentOffset: endColumn,
      );
  }
}

/// [e]'s selection as line and column (both from 0) of its anchor and of
/// its head, the end that moves.
({(int, int) anchor, (int, int) head}) selectionOf(FileEdit e) {
  final c = e.code;
  if (c == null) {
    final s = e.controller.selection;
    return (
      anchor: (s.baseIndex, s.baseOffset),
      head: (s.extentIndex, s.extentOffset),
    );
  }
  final d = c.document;
  (int, int) at(int offset) {
    final line = d.lineAt(offset);
    return (line, offset - d.lineStart(line));
  }

  final r = c.selection.primary;
  return (anchor: at(r.anchor), head: at(r.head));
}

/// The line and column of [e]'s caret (its selection's head).
(int, int) caretOf(FileEdit e) => selectionOf(e).head;

/// How many lines [e]'s text has (a last empty one counted).
int lineCountOf(FileEdit e) =>
    e.code?.document.lineCount ?? e.controller.codeLines.length;

/// Types [text] where [e]'s caret is: on re_editor's engine in place of
/// its selection; on sumi's through the text input channel as an input
/// method commits it (`ime_helpers.dart`), the editor focused first when
/// it isn't (its caret kept), a line break in it running Return.
Future<void> typeIn(WidgetTester tester, FileEdit e, String text) async {
  if (e.code == null) {
    e.controller.replaceSelection(text);
    await tester.pump();
    return;
  }
  await _connect(tester);
  await typeDeltas(tester, text);
}

/// Focuses the editable code view, its caret kept, when it isn't: what
/// attaches its input client.
Future<void> _connect(WidgetTester tester) async {
  final node = tester.widget<CodeText>(editableCode).focusNode!;
  if (node.hasFocus) return;
  node.requestFocus();
  await tester.pump();
  await tester.pump();
}

/// Marks [text] as an input method's composition at [e]'s caret, not yet
/// committed: through the input channel on sumi's engine, on re_editor's
/// as the text put in with its composing range set.
Future<void> composeIn(WidgetTester tester, FileEdit e, String text) async {
  if (e.code == null) {
    final start = e.controller.selection.extentOffset;
    e.controller
      ..replaceSelection(text)
      ..composing = TextRange(start: start, end: start + text.length);
    await tester.pump();
    return;
  }
  await _connect(tester);
  await compose(tester, text);
}

/// Commits [e]'s open composition as [text], ending it.
Future<void> commitIn(WidgetTester tester, FileEdit e, String text) async {
  if (e.code == null) {
    e.controller.composing = TextRange.empty;
    await tester.pump();
    return;
  }
  await commit(tester, text);
}

/// Waits until [e]'s text is highlighted, before a golden or a render:
/// re_editor's spans come from an isolate, on the real clock; sumi's from
/// the test's `SyncExecutor`, run frame by frame (spec C.4.4), failing
/// after 50 frames.
Future<void> highlightedIn(WidgetTester tester, FileEdit e) async {
  final c = e.code;
  if (c == null) return await untilReal(tester, () => e.highlighted);
  final executor = debugDefaultExecutor! as SyncExecutor;
  for (var i = 0; i < 50; i++) {
    executor.flush();
    await tester.pump();
    if (c.debugSpansSettled) return;
  }
  fail("the editor's highlighting never settled");
}
