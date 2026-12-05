import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:nushi/flutter_ui.dart';
import 'package:nushi/keys/composing.dart';
import 'package:nushi/theme/theme.dart';

/// Tells a second click soon after the first, without holding the first
/// back as a double-tap recognizer would.
class DoubleClick {
  DateTime _last = DateTime(0);

  /// Notes a click; true when it is the second of two.
  bool call() {
    final now = DateTime.now();
    final second = now.difference(_last) < kDoubleTapTimeout;
    _last = now;
    return second;
  }
}

/// Edits [text] in place, all of it selected: Enter or leaving the box
/// gives [onDone] the text, trimmed; Escape gives it null.
///
/// The text stays where the name it edits sat: the field is the text
/// alone, as high as its line, and its box (`tag` corners, the focus
/// ring's colour) is drawn [outset] past it, so a row neither grows nor
/// shifts its name as editing starts. A field as low as a line takes
/// small corners: a regular field's would make it a pill (docs/design.md's
/// Corners).
class InlineEdit extends StatefulWidget {
  const new({
    required this.text,
    required this.onDone,
    super.key,
    this.style,
    this.hint,
  });

  final String text;
  final ValueChanged<String?> onDone;
  final TextStyle? style;

  /// What the field says while it's empty.
  final String? hint;

  /// How far the box is drawn past the text, on each side.
  static const outset = EdgeInsets.symmetric(horizontal: 4, vertical: 3);

  @override
  State<InlineEdit> createState() => _InlineEditState();
}

class _InlineEditState extends State<InlineEdit> {
  late final _text = TextEditingController(
    text: widget.text,
  )..selection = TextSelection(baseOffset: 0, extentOffset: widget.text.length);
  final _focus = FocusNode();
  bool _done = false;

  @override
  void initState() {
    super.initState();
    _focus.addListener(() {
      if (!_focus.hasFocus) _finish(save: true);
    });
    // Not autofocus: that does nothing where something else in the scope
    // has the focus (the New chat dialog's keys).
    _focus.requestFocus();
  }

  @override
  void dispose() {
    _text.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _finish({required bool save}) {
    if (_done) return;
    _done = true;
    widget.onDone(save ? _text.text.trim() : null);
  }

  @override
  Widget build(BuildContext context) {
    final theme = NushiTheme.of(context);
    final style = widget.style ?? theme.ui(theme.t.text);
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.escape): () =>
            _finish(save: false),
      },
      // A menu around it (a sidebar row's) takes the arrow keys for itself:
      // these come first, so the caret moves.
      child: DefaultTextEditingShortcuts(
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            Positioned(
              left: -InlineEdit.outset.left,
              top: -InlineEdit.outset.top,
              right: -InlineEdit.outset.right,
              bottom: -InlineEdit.outset.bottom,
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    border: Border.all(color: theme.t.focus, width: 1.5),
                    borderRadius: BorderRadius.circular(NushiTheme.tag),
                  ),
                ),
              ),
            ),
            ComposingKeys(
              child: TextField(
                controller: _text,
                focusNode: _focus,
                style: style,
                onSubmitted: (_) => _finish(save: true),
                onTapOutside: (_) => _finish(save: true),
                // No border or padding of the theme's: the box above is
                // its edge, and the text keeps the name's place. The hint
                // is the text's size, so it adds no height.
                decoration: InputDecoration.collapsed(
                  hintText: widget.hint,
                  hintStyle: style.copyWith(color: theme.t.hint),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
