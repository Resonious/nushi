import 'package:nushi/controls/widgets.dart';
import 'package:nushi/flutter_ui.dart';
import 'package:nushi/keys/composing.dart';
import 'package:nushi/theme/theme.dart';
import 'package:sumi/sumi.dart' show CodeTextController;

// Go to line (spec C.1.3, C.1.5): ⌃G in a focused code view (Ctrl+Shift+G
// on Linux and Windows) asks for a line, or a line and a column, in a
// small dialog; Enter goes there, Esc closes it, and the view has the
// focus back either way. Keys an input method composes with stay its own
// (`composing.dart`), so Enter picking a candidate never goes and Esc
// cancelling one never closes.

/// Asks for a place in [controller]'s text and puts the caret there,
/// revealed and out of any fold (`CodeTextController.goTo`); nothing when
/// the dialog is closed.
Future<void> goToLine(
  BuildContext context,
  CodeTextController controller,
) async {
  final place = await showDialog<(int, int)>(
    context: context,
    builder: (_) => _GoToLine(lines: controller.document.lineCount),
  );
  if (place == null) return;
  final (line, column) = place;
  controller.goTo(line, column: column);
}

/// [typed] as a place, both from 0: `L` or `L:C` counted from 1 (the
/// line clamped to [lines], the column to its line by the controller), or
/// null when it is neither. Full-width digits and colon, as a Japanese
/// input method types them, count as theirs.
(int, int)? parsePlace(String typed, int lines) {
  final ascii = String.fromCharCodes([
    for (final c in typed.trim().runes)
      if (c >= 0xff10 && c <= 0xff19)
        c - 0xff10 + 0x30
      else if (c == 0xff1a)
        0x3a
      else
        c,
  ]);
  final m = RegExp(r'^(\d{1,9})(?::(\d{1,9}))?$').firstMatch(ascii);
  if (m == null) return null;
  final line = int.parse(m[1]!).clamp(1, lines);
  final column = int.parse(m[2] ?? '1').clamp(1, 1 << 30);
  return (line - 1, column - 1);
}

/// The dialog: one field, Cancel and Go.
class _GoToLine extends StatefulWidget {
  const new({required this.lines});

  /// The lines the text has.
  final int lines;

  @override
  State<_GoToLine> createState() => _GoToLineState();
}

class _GoToLineState extends State<_GoToLine> {
  final _typed = TextEditingController();
  bool _wrong = false;

  @override
  void dispose() {
    _typed.dispose();
    super.dispose();
  }

  void _go() {
    final place = parsePlace(_typed.text, widget.lines);
    if (place == null) {
      setState(() => _wrong = true);
      return;
    }
    Navigator.pop(context, place);
  }

  @override
  Widget build(BuildContext context) {
    final theme = NushiTheme.of(context);
    final t = theme.t;
    return nushiDialog(
      'Go to line',
      Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 8,
        children: [
          ComposingKeys(
            child: TextField(
              controller: _typed,
              autofocus: true,
              autocorrect: false,
              enableSuggestions: false,
              style: theme.code(t.text),
              decoration: const InputDecoration(hintText: 'Go to line'),
              onChanged: (_) {
                if (_wrong) setState(() => _wrong = false);
              },
              onSubmitted: (_) => _go(),
            ),
          ),
          if (_wrong)
            Text(
              'Type a line number, or a line and a column as 12:5',
              style: theme.ui(t.crashed, size: 12),
            )
          else
            Text(
              'A line from 1 to ${widget.lines}, or a line and a column '
              'as 12:5.',
              style: theme.ui(t.textMuted, size: 12),
            ),
        ],
      ),
      [
        Button(label: 'Cancel', onPressed: () => Navigator.pop(context)),
        Button(label: 'Go', kind: ButtonKind.primary, onPressed: _go),
      ],
      width: 320,
    );
  }
}
