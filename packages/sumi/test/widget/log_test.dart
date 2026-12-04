import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sumi/sumi.dart';
import 'package:sumi/testing.dart';

import '../support/widget/deltas.dart';
import '../support/widget/editing.dart';
import '../support/widget/surface.dart';

void main() {
  late List<CodeLogLine> lines;
  var now = 0;

  /// Lines to [lines], every clock read [CodeLog.every] after the last:
  /// all timed work is slow, and no line is held back.
  void listenSlow() {
    lines = [];
    CodeLog.sink = lines.add;
    CodeLog.debugClock = () => now += CodeLog.every;
  }

  CodeLogLine slow(String what) =>
      lines.firstWhere((l) => l.attrs['what'] == what);

  testWidgets('a slow layout and paint are logged with what they built', (
    t,
  ) async {
    listenSlow();
    final c = testController(codeLines(500), language: 'go');
    await pumpCode(t, c);
    final layout = slow('layout');
    expect(layout.level, CodeLogLevel.warn);
    expect(layout.message, 'editor slow');
    expect(int.parse(layout.attrs['shaped']!), greaterThan(0));
    expect(int.parse(layout.attrs['rows']!), greaterThan(0));
    expect(layout.attrs, containsPair('wrap', 'true'));
    expect(layout.attrs, containsPair('lines', '500'));
    expect(layout.attrs, containsPair('lang', 'go'));
    final paint = slow('paint');
    expect(paint.attrs, containsPair('lines', '500'));
    expect(paint.attrs.keys, containsAll(['ms', 'shaped', 'paragraphs']));
  });

  testWidgets('a view that is not slow logs nothing', (t) async {
    lines = [];
    CodeLog.sink = lines.add;
    CodeLog.debugClock = () => now;
    final c = testController(codeLines(500), language: 'go');
    await pumpCode(t, c);
    expect(lines, isEmpty);
  });

  testWidgets("an input method's window sent again is logged", (t) async {
    // The web is read-only (decision 4).
    if (kIsWeb) return;
    await pumpEditable(t, 'one\ntwo\nthree', caret: 5);
    lines = [];
    CodeLog.sink = lines.add;
    CodeLog.debugClock = () => now;
    await sendDeltas(t, [
      const TextEditingDeltaInsertion(
        oldText: 'stale window',
        textInserted: 'Z',
        insertionOffset: 0,
        selection: TextSelection.collapsed(offset: 1),
        composing: TextRange.empty,
      ),
    ]);
    final line = lines.singleWhere(
      (l) => l.message == 'editor sent its input window again',
    );
    expect(line.level, CodeLogLevel.warn);
    expect(line.attrs, {'deltas': '1', 'lines': '3', 'chars': '14'});
  });
}
