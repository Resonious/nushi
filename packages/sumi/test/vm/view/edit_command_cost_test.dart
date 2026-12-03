import 'package:flutter_test/flutter_test.dart';
import 'package:sumi/src/input/edit_commands.dart';
import 'package:sumi/src/input/read_only_keys.dart';
import 'package:sumi/sumi.dart';
import 'package:sumi/testing.dart';

import '../../support/widget/editing.dart';
import '../../support/widget/keys.dart';
import '../../support/widget/surface.dart';

// The cost of one editing command (B.9.3) in a 300,000-line file with
// every range folded: the command reads the caret's lines and the tree's
// path to them, never the whole text, and the fold checks around it are
// O(log F). Counted, never timed.

/// The line-local commands, each run at the middle of the file.
const List<EditCommand> _commands = [
  EditCommand.deleteBackward,
  EditCommand.deleteForward,
  EditCommand.deleteDecomposing,
  EditCommand.deleteWordBackward,
  EditCommand.deleteWordForward,
  EditCommand.deleteToLineStart,
  EditCommand.deleteToLineEnd,
  EditCommand.kill,
  EditCommand.yank,
  EditCommand.transpose,
  EditCommand.openLine,
  EditCommand.newline,
  EditCommand.indent,
  EditCommand.outdent,
  EditCommand.literalTab,
  EditCommand.toggleComment,
  EditCommand.moveLinesUp,
  EditCommand.moveLinesDown,
  EditCommand.undo,
  EditCommand.redo,
];

/// Nodes a one-place edit copies: the leaves it touches (two at a leaf
/// edge, 128 entries each at most) and the path of branches above them
/// (32 children each, depth at most 6 for 300,000 lines, A.2.1).
const int _copyBound = 2 * 128 + 6 * 32;

void main() {
  testWidgets('a command reads only the lines it changes', (t) async {
    final c = await pumpEditable(t, codeLines(300000), language: 'go');
    await settleWork(t);
    c.foldAll();
    await t.pump();
    expect(c.folds.count, greaterThan(30000));
    final inputs = KeyInputs(
      context: t.element(find.byType(CodeText)),
      controller: c,
      box: () => codeBox(t),
      keys: const CodeTextKeys(),
      readOnly: false,
      onGoToLine: null,
      onEscape: null,
    );
    // A shown line in the middle of the file, the caret inside its text.
    var line = 150000;
    while (c.folds.isHidden(line)) {
      line++;
    }
    for (final command in _commands) {
      caretAt(c, c.document.lineStart(line) + 2);
      await t.pump();
      final joined = CoreStats.unitsJoined;
      final scanned = CoreStats.unitsScanned;
      final visits = CoreStats.leafVisits;
      final copied = CoreStats.nodesCopied;
      expect(runEdit(inputs, command), isTrue, reason: command.name);
      expect(CoreStats.unitsJoined - joined, 0, reason: command.name);
      expect(
        CoreStats.unitsScanned - scanned,
        lessThanOrEqualTo(2 * 2048),
        reason: command.name,
      );
      expect(
        CoreStats.leafVisits - visits,
        lessThanOrEqualTo(2),
        reason: command.name,
      );
      expect(
        CoreStats.nodesCopied - copied,
        lessThanOrEqualTo(_copyBound),
        reason: command.name,
      );
      await t.pump();
    }
  });
}
