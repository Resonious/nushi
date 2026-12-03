/// What the tests of the new editor in the Files pane share (spec S4): the
/// app with the Settings switch on, its focused `CodeText` and its
/// controller. Frozen with S4's freeze; lane (f) folds it into the driver
/// helper that runs a test under both engines.
library;

import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter_test/flutter_test.dart';
import 'package:nushi/daemon.dart';
import 'package:nushi/settings.dart';
import 'package:sumi/sumi.dart';

import 'fake_daemon.dart';
import 'file_edit_helpers.dart';

/// [openEditor] with the new editor switched on before the files open.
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

/// The one editable code view shown.
Finder get editableCode =>
    find.byWidgetPredicate((w) => w is CodeText && !w.controller.readOnly);

/// The controller of the one editable code view shown.
CodeTextController sumiController(WidgetTester tester) =>
    tester.widget<CodeText>(editableCode).controller;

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
