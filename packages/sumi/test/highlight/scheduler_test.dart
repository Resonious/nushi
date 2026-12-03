import 'package:flutter_test/flutter_test.dart';
import 'package:sumi/src/highlight/highlight_scheduler.dart';
import 'package:sumi/sumi.dart';
import 'package:sumi/testing.dart';

import '../support/widget/surface.dart';
import 'engines.dart';

/// A model of [raw] in Go with the recording engine, its scheduler, and
/// how often the scheduler asked for a step.
({CodeModel model, HighlightScheduler spans, int Function() wakes}) _open(
  String raw,
) {
  final model = CodeModel(
    raw,
    options: const CodeModelOptions(language: 'go', syntax: recording),
  );
  var wakes = 0;
  final spans = HighlightScheduler(model, wake: () => wakes++);
  addTearDown(() {
    spans.dispose();
    model.dispose();
  });
  return (model: model, spans: spans, wakes: () => wakes);
}

/// Inserts [text] at offset [at] of [model]'s text.
void _insert(CodeModel model, int at, String text) => model.run(
  (s) => s.update(changes: ChangeSet([Change(at, at, text)], s.doc.length)),
);

/// The recording engine's spans of [model]'s line [line].
List<int> _one(CodeModel model, int line) => [
  0,
  model.doc.lineText(line).length,
  1,
];

void main() {
  setUp(engineCalls.clear);

  // B.7.2: debugSpansSettled is false while a window or a whole pass is
  // due, in flight or landed but not applied.
  test('settled waits for the worker and the step', () {
    final (:model, :spans, :wakes) = _open(codeLines(200));
    spans.hint(0, 80);
    expect(wakes(), 1);
    expect(spans.settled, isFalse, reason: 'nothing has run');
    testExecutor.flush();
    expect(wakes(), greaterThan(1), reason: 'results ask for a step');
    expect(spans.settled, isFalse, reason: 'landed, not applied');
    final changed = spans.step();
    expect(changed, [for (var l = 0; l < 200; l++) l]);
    expect(spans.settled, isTrue);
    expect(spans.spansAt(199, 0)!.toList(), _one(model, 199));

    spans.hint(100, 180);
    expect(spans.settled, isFalse, reason: 'a new hint waits for its step');
    expect(spans.step(), isEmpty);
    expect(spans.settled, isFalse, reason: 'the hint is in flight');
    testExecutor.flush();
    expect(spans.step(), isEmpty, reason: 'no line changed');
    expect(spans.settled, isTrue);
  });

  // B.7.2 "Versions": a result made before a change is mapped through it;
  // the lines that change replaced are not taken from it.
  test('a stale result moves with the text', () {
    final (:model, :spans, wakes: _) = _open(codeLines(400));
    spans.hint(0, 80);
    testExecutor.flush();
    spans.step();
    final before = spans.spanVersion(5);

    _insert(model, model.doc.lineStart(5), 'x');
    expect(spans.spansAt(5, 0)!.toList(), [
      1,
      model.doc.lineLength(5),
      1,
    ], reason: 'the edited line keeps its spans, mapped, until the answer');
    expect(testExecutor.runOne(), isTrue, reason: 'the change arrives');
    expect(testExecutor.runOne(), isTrue, reason: 'the window posts');
    _insert(model, 0, 'top\n');
    expect(spans.step(), [6], reason: 'line 5 is now line 6');
    expect(spans.spansAt(6, 0)!.toList(), _one(model, 6));
    expect(spans.spanVersion(6), isNot(before));
    expect(spans.spansAt(0, 0), isNull, reason: 'replaced since');
    expect(spans.settled, isFalse, reason: 'the second change is due');

    testExecutor.flush();
    expect(spans.step(), [0, 1]);
    expect(spans.settled, isTrue);
  });

  // B.2.7: a span version moves only when that line's spans change, and
  // never repeats another line's.
  test('span versions move with spans', () {
    final (:model, :spans, wakes: _) = _open(codeLines(50));
    spans.hint(0, 49);
    testExecutor.flush();
    spans.step();
    final versions = {for (var l = 0; l < 50; l++) spans.spanVersion(l)};
    expect(versions, hasLength(50));
    expect(versions, isNot(contains(0)));

    model.scanFolds();
    testExecutor.flush();
    expect(spans.step(), isEmpty, reason: 'a pause with no change');
    expect(spans.spanVersion(3), isIn(versions));

    _insert(model, model.doc.lineStart(3), 'y');
    final mapped = spans.spanVersion(3);
    expect(mapped, isNot(isIn([0, ...versions])), reason: 'mapped spans');
    testExecutor.flush();
    expect(spans.step(), [3]);
    expect(spans.spanVersion(3), isNot(isIn([mapped, ...versions])));
  });

  // The controller's dispose: results that come later are dropped.
  test('a disposed scheduler takes nothing', () {
    final (:model, :spans, :wakes) = _open(codeLines(50));
    spans
      ..hint(0, 49)
      ..dispose();
    testExecutor.flush();
    expect(wakes(), 1);
    expect(spans.step(), isEmpty);
    expect(spans.spansAt(0, 0), isNull);
    expect(spans.settled, isTrue);
    expect(model.syntax, same(recording));
  });
}
