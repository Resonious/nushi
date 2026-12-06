import 'package:nushi/controls/widgets.dart';
import 'package:nushi/flutter_ui.dart';
import 'package:nushi/theme/theme.dart';

/// Asks a line of text in a dialog titled [title]; the text, trimmed, once
/// [action] is pressed (or Enter), null when cancelled.
///
/// The field starts with [initial], picked whole unless [pickInitial] is
/// off (the caret then at its end, as the phone's Rename has it), and
/// shows [hint] while empty; [note] is a muted line under it. [action]
/// waits for a text that is neither empty nor [initial], unless
/// [allowEmpty]. [code]: the text is a name for git and the like, in the
/// code font with no autocorrect; else [style], when given, is the field's
/// text style (the phone's). [check], when given, runs on the text before
/// the dialog closes: the error it returns stays in the dialog, under the
/// field, until the text changes; null closes it.
Future<String?> askText(
  BuildContext context, {
  required String title,
  required String action,
  String initial = '',
  String? hint,
  String? note,
  bool pickInitial = true,
  bool code = false,
  TextStyle? style,
  bool allowEmpty = false,
  Future<String?> Function(String text)? check,
}) => showDialog<String>(
  context: context,
  builder: (_) => _AskText(
    title: title,
    action: action,
    initial: initial,
    hint: hint,
    note: note,
    pickInitial: pickInitial,
    code: code,
    style: style,
    allowEmpty: allowEmpty,
    check: check,
  ),
);

class _AskText extends StatefulWidget {
  const new({
    required this.title,
    required this.action,
    required this.initial,
    required this.hint,
    required this.note,
    required this.pickInitial,
    required this.code,
    required this.style,
    required this.allowEmpty,
    required this.check,
  });

  final String title;
  final String action;
  final String initial;
  final String? hint;
  final String? note;
  final bool pickInitial;
  final bool code;
  final TextStyle? style;
  final bool allowEmpty;
  final Future<String?> Function(String text)? check;

  @override
  State<_AskText> createState() => _AskTextState();
}

class _AskTextState extends State<_AskText> {
  late final _field = TextEditingController(text: widget.initial)
    ..selection = widget.pickInitial
        ? TextSelection(baseOffset: 0, extentOffset: widget.initial.length)
        : const TextSelection.collapsed(offset: -1);
  String? _error;
  bool _checking = false;

  @override
  void dispose() {
    _field.dispose();
    super.dispose();
  }

  String get _text => _field.text.trim();

  bool get _can =>
      !_checking &&
      (widget.allowEmpty || _text.isNotEmpty && _text != widget.initial);

  /// The check's run, for the action's control to wait on; null when the
  /// dialog closed or stayed without one.
  Future<void>? _submit() {
    if (!_can) return null;
    final check = widget.check;
    if (check == null) {
      Navigator.pop(context, _text);
      return null;
    }
    return _checked(check);
  }

  Future<void> _checked(Future<String?> Function(String) check) async {
    final text = _text;
    setState(() => _checking = true);
    final error = await check(text);
    if (!mounted) return;
    if (error == null) {
      Navigator.pop(context, text);
      return;
    }
    setState(() {
      _checking = false;
      _error = error;
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = NushiTheme.of(context);
    final t = theme.t;
    return nushiDialog(
      widget.title,
      Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 8,
        children: [
          TextField(
            controller: _field,
            autofocus: true,
            autocorrect: !widget.code,
            enableSuggestions: !widget.code,
            style: widget.code ? theme.code(t.text) : widget.style,
            decoration: InputDecoration(hintText: widget.hint),
            onChanged: (_) => setState(() => _error = null),
            onSubmitted: (_) => _submit(),
          ),
          if (_error case final e?)
            Text(e, style: theme.ui(t.crashed, size: 12)),
          if (widget.note case final note?)
            Text(note, style: theme.ui(t.textMuted, size: 12)),
        ],
      ),
      [
        Button(label: 'Cancel', onPressed: () => Navigator.pop(context)),
        Button(
          label: widget.action,
          kind: ButtonKind.primary,
          onPressed: _can ? _submit : null,
        ),
      ],
    );
  }
}
