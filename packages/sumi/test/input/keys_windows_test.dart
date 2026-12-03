import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sumi/sumi.dart';

import '../support/widget/editing.dart';
import '../support/widget/keys.dart';
import '../support/widget/surface.dart';

final TargetPlatformVariant _windows = TargetPlatformVariant.only(
  TargetPlatform.windows,
);

/// The caret's line.
int _line(CodeTextController c) => c.document.lineAt(c.selection.primary.head);

/// The move rows of B.9.3's Linux and Windows table (read-only, S2).
List<KeyRow> _moves() => [
  row(
    '←',
    LogicalKeyboardKey.arrowLeft,
    expect: move(Unit.grapheme, forward: false),
  ),
  row(
    '→',
    LogicalKeyboardKey.arrowRight,
    expect: move(Unit.grapheme, forward: true),
  ),
  row(
    'Shift+←',
    LogicalKeyboardKey.arrowLeft,
    shift: true,
    expect: move(Unit.grapheme, forward: false, extend: true),
  ),
  row(
    'Shift+→',
    LogicalKeyboardKey.arrowRight,
    shift: true,
    expect: move(Unit.grapheme, forward: true, extend: true),
  ),
  row(
    '↑',
    LogicalKeyboardKey.arrowUp,
    start: 40,
    check: (t, c, _) => expect(_line(c), 0),
  ),
  row(
    '↓',
    LogicalKeyboardKey.arrowDown,
    check: (t, c, _) => expect(_line(c), 1),
  ),
  row(
    'Ctrl+←',
    LogicalKeyboardKey.arrowLeft,
    control: true,
    start: 9,
    expect: move(Unit.word, forward: false),
  ),
  row(
    'Ctrl+→',
    LogicalKeyboardKey.arrowRight,
    control: true,
    expect: move(Unit.word, forward: true),
  ),
  row(
    'Ctrl+Shift+→',
    LogicalKeyboardKey.arrowRight,
    control: true,
    shift: true,
    expect: move(Unit.word, forward: true, extend: true),
  ),
  row('Home', LogicalKeyboardKey.home, expect: toOffset((d) => 0)),
  row('End', LogicalKeyboardKey.end, expect: toOffset((d) => d.lineEnd(0))),
  row(
    'Shift+End',
    LogicalKeyboardKey.end,
    shift: true,
    expect: toOffset((d) => d.lineEnd(0), extend: true),
  ),
  row(
    'Ctrl+Home',
    LogicalKeyboardKey.home,
    control: true,
    start: 60,
    expect: toOffset((d) => 0),
  ),
  row(
    'Ctrl+End',
    LogicalKeyboardKey.end,
    control: true,
    expect: toOffset((d) => d.length),
  ),
  row(
    'Ctrl+Shift+End',
    LogicalKeyboardKey.end,
    control: true,
    shift: true,
    expect: toOffset((d) => d.length, extend: true),
  ),
  row(
    'Page Down',
    LogicalKeyboardKey.pageDown,
    check: (t, c, _) {
      expect(c.selection.primary.isEmpty, isTrue);
      expect(_line(c), greaterThanOrEqualTo(surfaceRows - 1));
    },
  ),
  row(
    'Shift+Page Down',
    LogicalKeyboardKey.pageDown,
    shift: true,
    check: (t, c, _) {
      expect(c.selection.primary.anchor, 5);
      expect(_line(c), greaterThanOrEqualTo(surfaceRows - 1));
    },
  ),
  row(
    'Ctrl+A',
    LogicalKeyboardKey.keyA,
    control: true,
    expect: (s) => SelectionRange(0, s.doc.length),
  ),
];

void main() {
  group('B-TABLE-2', () {
    for (final r in [..._moves(), ...pcMoreMoves()]) {
      testWidgets(r.name, (t) => runRow(t, r), variant: _windows);
    }
    // Alt+← and Alt+→ are Linux's only: on Windows they move nothing.
    testWidgets('no alt arrows', (t) async {
      await runRow(
        t,
        row(
          'Alt+←',
          LogicalKeyboardKey.arrowLeft,
          alt: true,
          expect: toOffset((d) => 5),
        ),
      );
    }, variant: _windows);
  });

  group('B-TABLE-2 (editable moves)', () {
    // The move rows on an editable view: handled in Dart, by key (the
    // engine's own Home, End and arrows act on the input window only).
    // The web is read-only (decision 4).
    for (final r in [..._moves(), ...pcMoreMoves()]) {
      testWidgets(r.name, (t) async {
        if (kIsWeb) return;
        await runEditableRow(t, r);
      }, variant: _windows);
    }
  });
}
