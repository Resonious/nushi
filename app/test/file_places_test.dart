import 'dart:async';
import 'dart:convert';

import 'package:fixnum/fixnum.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nushi/daemon.dart';
import 'package:nushi/file_places.dart';
import 'package:nushi/file_tabs.dart';
import 'package:nushi/flutter_ui.dart';
import 'package:nushi/gen/nushi/v1/nushi.pb.dart';
import 'package:nushi/main.dart';
import 'package:nushi/settings.dart';
import 'package:sumi/sumi.dart' show CodeSelection;

import 'fake_daemon.dart';
import 'file_edit_helpers.dart';
import 'harness.dart';
import 'shown_source.dart';

// Where each file stands in the Files pane, kept with its tab across
// launches (ADR 0027's amendment of 2026-12-02): Nushi restarts for each
// update, and a file opens at its top line and caret from its first frame.

const _editable = 'src/kettle.go';
const _readOnly = 'notes/brew.log';

/// [n] lines of invented text, every seventh long enough to wrap.
String _text(int n) => [
  for (var i = 0; i < n; i++)
    if (i % 7 == 3)
      'step $i: ${List.filled(40, 'pour the water slowly').join(' ')}'
    else
      'step $i: steep',
].join('\n');

/// The app on chat c with its Files pane, the files' text [lines] long:
/// [_editable] can be edited, [_readOnly] shows read-only. Pumped frame
/// by frame until the file showing is laid out, not settled, so a test
/// sees its first frame.
Future<Daemon> _launch(WidgetTester tester, {int lines = 300}) async {
  viewport(tester, const Size(1700, 900));
  final fake = FakeDaemon([chat('c', 'claude', 'Tune the kettle')]);
  final opened = <StreamController<Object?>>[];
  addTearDown(() {
    for (final s in opened) {
      unawaited(s.close());
    }
  });
  fake
    ..on(
      (input) => switch (input) {
        FindChatFilesRequest(:final paths) => FindChatFilesResponse(
          found: paths,
        ),
        _ => null,
      },
    )
    ..streams = (input) {
      if (input is! WatchChatFileRequest) return null;
      final text = _text(lines);
      final edits = input.path == _editable;
      final s = StreamController<WatchChatFileResponse>()
        ..add(
          WatchChatFileResponse(
            path: '/Users/me/nushi/${input.path}',
            data: utf8.encode(text),
            size: Int64(text.length),
            sha256: edits ? 'a1b2' : '',
            editable: edits,
          ),
        );
      opened.add(s);
      _watches[input.path] = s;
      return s.stream;
    };
  filesChats.value = {'c'};
  final d = await fake.connect(tester);
  d.select('c');
  await tester.pumpWidget(NushiApp(daemon: d));
  return d;
}

/// Each path's watch in the last launch, to send it a change.
final _watches = <String, StreamController<WatchChatFileResponse>>{};

/// Pumps until [view] is built: its first frame.
Future<void> _until(WidgetTester tester, Finder view) async {
  for (var i = 0; i < 100 && view.evaluate().isEmpty; i++) {
    await tester.pump();
  }
  expect(view, findsOneWidget);
}

/// The vertical scrolling inside [view].
ScrollPosition _down(WidgetTester tester, Finder view) => tester
    .stateList<ScrollableState>(
      find.descendant(of: view, matching: find.byType(Scrollable)),
    )
    .map((s) => s.position)
    .firstWhere((p) => p.axis == Axis.vertical);

/// Saves as the app going to the back does, quits, and reads the prefs
/// back as a new launch does.
Future<void> _quit(WidgetTester tester, Daemon d) async {
  keepFilePlaces(d);
  await closeView(tester, d);
  final saved = readSaved();
  fileTabsKept.readFrom(saved);
  filePlacesKept.readFrom(saved);
}

void main() {
  testWidgets('the editor opens at its top line and caret after a relaunch', (
    tester,
  ) async {
    var d = await _launch(tester);
    await tester.pumpAndSettle();
    d.chats['c']!.openInFiles(_editable);
    await tester.pumpAndSettle();
    _down(tester, editorView).jumpTo(900);
    placeCaret(d.chats['c']!.edits[_editable]!, 61, 4);
    await tester.pumpAndSettle();
    final was = placeOf(d.chats['c']!, _editable)!;
    expect(was.top, greaterThan(5));
    expect((was.line, was.column), (61, 4));
    await _quit(tester, d);
    expect((readSaved()['filePlaces']! as Map)['c'], {
      _editable: [was.top, 61, 4],
    });

    d = await _launch(tester);
    final editor = editorView;
    await _until(tester, editor);
    final c = d.chats['c']!;
    expect(placeOf(c, _editable), was, reason: 'from its first frame');
    expect(_down(tester, editor).pixels, greaterThan(0));
    await tester.pumpAndSettle();
    expect(placeOf(c, _editable), was);
    expect(selectionOf(c.edits[_editable]!), (anchor: (61, 4), head: (61, 4)));
    await closeView(tester, d);
  }, variant: onMacEngines);

  for (final wrap in [true, false]) {
    testWidgets('the read-only view opens at its top line after a relaunch, '
        '${wrap ? 'wrapped' : 'run on'}', (tester) async {
      wrapLines.value = wrap;
      var d = await _launch(tester);
      await tester.pumpAndSettle();
      d.chats['c']!.openInFiles(_readOnly);
      await tester.pumpAndSettle();
      final view = shownView;
      _down(tester, view).jumpTo(2400);
      await tester.pumpAndSettle();
      final was = placeOf(d.chats['c']!, _readOnly)!;
      expect(was.top, greaterThan(20));
      await _quit(tester, d);

      d = await _launch(tester);
      await _until(tester, view);
      expect(
        placeOf(d.chats['c']!, _readOnly)?.top,
        was.top,
        reason: 'from its first frame',
      );
      await tester.pumpAndSettle();
      expect(placeOf(d.chats['c']!, _readOnly)?.top, was.top);
      // Scrolled by hand after, it stays where it's put.
      final down = _down(tester, view)..jumpTo(0);
      await tester.pumpAndSettle();
      expect(down.pixels, 0);
      await closeView(tester, d);
    }, variant: macCodeViews);
  }

  // A read-only file that turns editable (its permissions let it be
  // written now) swaps to the new editor where the read-only view stood:
  // its top line and caret (spec C.1.4, O23).
  testWidgets('a file that turns editable keeps its place', (tester) async {
    newCodeEditor.value = true;
    final d = await _launch(tester);
    await tester.pumpAndSettle();
    final c = d.chats['c']!..openInFiles(_readOnly);
    await tester.pumpAndSettle();
    _down(tester, shownView).jumpTo(2400);
    await tester.pumpAndSettle();
    final shown = shownController(tester);
    shown.selection = CodeSelection.caret(shown.document.lineStart(250) + 3);
    await tester.pump();
    final was = placeOf(c, _readOnly)!;
    expect(was.top, greaterThan(20));
    expect(was.line, 250);
    final text = _text(300);
    _watches[_readOnly]!.add(
      WatchChatFileResponse(
        path: '/Users/me/nushi/$_readOnly',
        data: utf8.encode(text),
        size: Int64(text.length),
        sha256: 'c3d4',
        editable: true,
      ),
    );
    await tester.pumpAndSettle();
    expect(c.edits[_readOnly], isNotNull);
    expect(selectionOf(c.edits[_readOnly]!).head, (250, 3));
    expect(placeOf(c, _readOnly)?.top, was.top);
    await closeView(tester, d);
  }, variant: onMac);

  /// Two tabs kept, the editable file's shown, at places past the end of
  /// the 40 lines each has now.
  Future<Daemon> shorter(WidgetTester tester) {
    fileTabsKept.value = {
      'c': const KeptTabs([_editable, _readOnly], shown: _editable),
    };
    filePlacesKept.value = {
      'c': const {
        _editable: FilePlace(top: 250, line: 280, column: 90),
        _readOnly: FilePlace(top: 250),
      },
    };
    return _launch(tester, lines: 40);
  }

  testWidgets('an edited file shorter since opens at its end, its caret on '
      'its last line', (tester) async {
    final d = await shorter(tester);
    await _until(tester, editorView);
    await tester.pumpAndSettle();
    final c = d.chats['c']!;
    final down = _down(tester, editorView);
    expect(down.pixels, down.maxScrollExtent);
    expect(selectionOf(c.edits[_editable]!), (
      anchor: (39, 14),
      head: (39, 14),
    ));
    await closeView(tester, d);
  }, variant: onMacEngines);

  testWidgets('a read-only file shorter since opens at its end', (
    tester,
  ) async {
    final d = await shorter(tester);
    await _until(tester, editorView);
    await tester.pumpAndSettle();
    final c = d.chats['c']!;
    c.files.show(c.files.tabs.value.last);
    await _until(tester, shownView);
    await tester.pumpAndSettle();
    final view = _down(tester, shownView);
    expect(view.pixels, view.maxScrollExtent);
    await closeView(tester, d);
  }, variant: macCodeViews);

  testWidgets('a tab closing drops its place', (tester) async {
    final d = await _launch(tester);
    await tester.pumpAndSettle();
    final c = d.chats['c']!..openInFiles(_editable);
    await tester.pumpAndSettle();
    _down(tester, editorView).jumpTo(900);
    await tester.pumpAndSettle();
    c.openInFiles(_readOnly);
    await tester.pumpAndSettle();
    expect(placeOf(c, _editable), isNotNull);
    keepFilePlaces(d);
    expect(filePlacesKept.value['c']!.keys, [_editable]);

    c.files.close(c.files.tabs.value.first);
    await tester.pumpAndSettle();
    expect(placeOf(c, _editable), isNull);
    expect(filePlacesKept.value['c'], isNull, reason: 'dropped at once');
    keepFilePlaces(d);
    expect(readSaved()['filePlaces'], isEmpty);
    await closeView(tester, d);
  }, variant: onMacEngines);

  test('saved without places (an older app), the tabs still read', () {
    fileTabsKept.readFrom({
      'fileTabs': {
        'c': {
          'tabs': [_editable],
          'shown': _editable,
        },
      },
    });
    filePlacesKept.readFrom({});
    expect(fileTabsKept.value['c']!.tabs, [_editable]);
    expect(filePlacesKept.value, isEmpty);
  });

  test('places of the wrong type are left out without throwing', () {
    filePlacesKept.readFrom({
      'filePlaces': {
        'a': {
          'x.go': [3, 4, 5],
          'y.go': [1, 'two', 3],
          'z.go': [-1, 0, 0],
          'w.go': [0, 0, 0],
          'v.go': {'top': 2},
          '': [1, 1, 1],
          7: [1, 1, 1],
        },
        'b': 'nonsense',
        'c': [1, 2, 3],
        'd': <String, Object?>{},
      },
    });
    expect(filePlacesKept.value, {
      'a': {'x.go': const FilePlace(top: 3, line: 4, column: 5)},
    });
    expect(FilePlace.read([1, 2, 1 << 40]), isNull);
    expect(FilePlace.read(null), isNull);
    filePlacesKept.readFrom({'filePlaces': 'nonsense'});
    expect(filePlacesKept.value, isEmpty);
  });
}
