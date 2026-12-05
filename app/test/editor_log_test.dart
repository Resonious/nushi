import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:nushi/app_log.dart';
import 'package:nushi/editor/editor_log.dart';
import 'package:sumi/sumi.dart';
import 'package:sumi/testing.dart';

void main() {
  late Directory dir;
  setUp(() {
    dir = Directory.systemTemp.createTempSync('editor_log');
    debugDefaultExecutor = SyncExecutor();
  });
  tearDown(() {
    CoreStats.reset();
    debugDefaultExecutor = null;
    dir.deleteSync(recursive: true);
  });

  test("the editor's lines reach the app's log, never a file's text", () {
    logEditor(AppLog('${dir.path}/app.log'));
    // Every read of the clock is later than the last by the log's pace:
    // all timed work is slow, and no line is held back.
    var now = 0;
    CodeLog.debugClock = () => now += CodeLog.every;
    final model = CodeModel(
      'func zebraQuartz() {}\n',
      options: const CodeModelOptions(language: 'go'),
    );
    addTearDown(model.dispose);
    final stale = insertText(model.state, 'x');
    model
      ..run((s) => insertText(s, 'zebraQuartz'))
      ..dispatch(stale);
    final log = File('${dir.path}/app.log').readAsStringSync();
    expect(
      log,
      contains(
        'level=WARN msg="editor slow" source=app chars=22 lang=go lines=2 '
        'ms=10000 what=open',
      ),
    );
    expect(log, contains('msg="editor refused a stale edit"'));
    expect(log, isNot(contains('zebraQuartz')));
  });
}
