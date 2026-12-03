import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sumi/sumi.dart';
import 'package:sumi/testing.dart';

import '../support/widget/fakes.dart';
import '../support/widget/surface.dart';

/// Counts what [c] fires: listeners and `updates`.
({int Function() listeners, int Function() updates}) _count(
  CodeTextController c,
) {
  var listeners = 0;
  var updates = 0;
  c.addListener(() => listeners++);
  c.updates.addListener(() => updates++);
  return (listeners: () => listeners, updates: () => updates);
}

void main() {
  group('B-API-8', () {
    // A transaction: `updates` gets one CodeUpdate and listeners hear it
    // once; clean flips notify `clean`.
    testWidgets('a transaction', (t) async {
      final c = testController('alpha\nbeta');
      await pumpCode(t, c);
      final n = _count(c);
      var cleanFlips = 0;
      c.clean.addListener(() => cleanFlips++);
      c.selection = CodeSelection.caret(3);
      expect((n.listeners(), n.updates()), (1, 1));
      expect(c.updates.value!.selectionChanged, isTrue);
      c.replaceAll('alpha\nbeta\ngamma');
      expect((n.listeners(), n.updates()), (2, 2));
      expect(c.updates.value!.docChanged, isTrue);
      // A re-read changes the text from the saved one until the host
      // marks it saved (C4, D5): `clean` flips each time, and only it.
      expect(cleanFlips, 1);
      c.markSaved(c.document);
      expect(cleanFlips, 2);
      expect((n.listeners(), n.updates()), (2, 2));
    });

    // A setting: listeners only.
    // Editable is desktop only, so the web skips it.
    testWidgets('a setting', skip: kIsWeb, (t) async {
      final c = testController('alpha', readOnly: false);
      await pumpCode(t, c);
      final n = _count(c);
      c
        ..readOnly = true
        ..tabSize = 8
        ..indent = const IndentUnit.spaces(2)
        ..language = 'go'
        ..syntax = oneSpan
        ..foldSources = const [];
      expect(n.listeners(), 6);
      expect(n.updates(), 0);
    });

    // Highlight, cell and indent-column results notify nobody.
    testWidgets('highlight results', (t) async {
      final c = testController(codeLines(200), language: 'go', syntax: oneSpan);
      await pumpCode(t, c);
      final n = _count(c);
      await settleWork(t);
      expect(highlightsOf(c).spansAt(0, 0), isNotNull);
      expect((n.listeners(), n.updates()), (0, 0));
    });

    // B-API-12: syntax set later colours the text with no second full
    // text sent.
    testWidgets('syntax set later', (t) async {
      final c = testController(codeLines(200), language: 'go');
      await pumpCode(t, c);
      await settleWork(t);
      expect(highlightsOf(c).spansAt(0, 0), isNull);
      c.syntax = oneSpan;
      await settleWork(t);
      expect(highlightsOf(c).spansAt(0, 0), isNotNull);
      expect(CoreStats.workerFullTexts, 1);
    });
  });
}
