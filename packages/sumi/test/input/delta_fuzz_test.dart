import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sumi/sumi.dart';
import 'package:sumi/testing.dart';

import '../support/widget/deltas.dart';
import '../support/widget/editing.dart';

// TL2 through the input channel (C.4.3, S4): the core's seeded ops,
// those an input method and the caret make, typed into a focused editable
// view only through `sendDeltas` and its helpers, and the view's text,
// selection and composing range compared with the `TextModel` oracle after
// every op. A failure names its seed and the ops up to it.

/// Seeds 1 to 20, 60 ops each.
const _seeds = 20;
const _count = 60;

const _start = 'let a = 1;\nかなの文 text\n\tindented line\n';

/// Whether [op] is one the input channel or the caret makes, and the
/// oracle and the view agree on its meaning: typed graphemes and
/// composition text (not a line break, which the client turns into
/// Return and the oracle into a plain break), Return, caret and selection
/// moves, undo, redo and the composition ops.
bool _typed(Op op) => switch (op) {
  TypeGrapheme(grapheme: final text) ||
  ComposeUpdate(:final text) ||
  Commit(:final text) => !text.contains('\n') && !text.contains('\r'),
  Newline() ||
  MoveCaret() ||
  SetSelection() ||
  Undo() ||
  Redo() ||
  ComposeStart() ||
  Cancel() => true,
  _ => false,
};

Future<void> _drive(
  WidgetTester t,
  CodeTextController c,
  TextModel model,
  Op op,
) async {
  final composing = model.composing != null;
  switch (op) {
    case TypeGrapheme(:final grapheme) when !composing:
      await typeText(t, grapheme);
    case Newline() when !composing:
      await enter(t);
    case MoveCaret(:final at) when !composing:
      c.selection = CodeSelection.caret(resolveOffset(model.text, at));
      await t.pump();
    case SetSelection(:final anchor, :final head) when !composing:
      c.selection = CodeSelection.single(
        SelectionRange(
          resolveOffset(model.text, anchor),
          resolveOffset(model.text, head),
        ),
      );
      await t.pump();
    case Undo() when !composing:
      c.undo();
      await t.pump();
    case Redo() when !composing:
      c.redo();
      await t.pump();
    case ComposeUpdate(:final text) when composing:
      await compose(t, text);
    case Commit(:final text) when composing:
      await commit(t, text);
    case Cancel() when composing:
      await cancelCompose(t);
    default:
      // ComposeStart marks nothing until the first update; ops the oracle
      // ignores while composing are not typed either.
      break;
  }
}

void main() {
  group('S4', () {
    testWidgets('input ops match the model', (t) async {
      // The web is read-only (decision 4).
      if (kIsWeb) return;
      for (var seed = 1; seed <= _seeds; seed++) {
        final list = ops(seed, _count * 4).where(_typed).take(_count).toList();
        final c = await pumpEditable(t, _start);
        final model = TextModel(_start, indent: const IndentUnit.tabs());
        for (var i = 0; i < list.length; i++) {
          final op = list[i];
          // A composition over a selection replaces it in the engine's
          // first delta; the oracle's Cancel would bring it back, which no
          // delta says, so neither side starts one there.
          final (anchor, head) = model.selection;
          if (op is ComposeStart && anchor != head) continue;
          await _drive(t, c, model, op);
          model.apply(op);
          final why =
              'seed $seed, op $i: ${opsLiteral(list.sublist(0, i + 1))}';
          expect(c.document.text, model.text, reason: why);
          final s = c.selection.primary;
          expect((s.anchor, s.head), model.selection, reason: why);
          final m = model.composing;
          expect(
            c.composing == null ? null : (c.composing!.start, c.composing!.end),
            m == null || m.$1 == m.$2 ? null : m,
            reason: why,
          );
        }
      }
    }, variant: macAndLinux);
  });
}
