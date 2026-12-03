import 'package:flutter/services.dart';
import 'package:nushi/flutter_ui.dart';

/// Whether an input method (Japanese, Chinese, Korean; a dead key's
/// accent) is composing in [text]: its marked text is there, not yet
/// committed.
bool composingNow(TextEditingController text) {
  final c = text.value.composing;
  return c.isValid && !c.isCollapsed;
}

/// What a key handler returns for [e] while an input method composes in
/// the focused text field: [KeyEventResult.skipRemainingHandlers], so no
/// handler around the field acts on it and the key goes on, unhandled, to
/// the platform's text input and the input method, which commits (Enter),
/// cancels (Esc) or picks a candidate (the arrows, Tab, Space). Null for
/// any other key, or with nothing composing: the handler goes on.
///
/// A key reaches Flutter's handlers before the input method on macOS and
/// Linux; only one they leave unhandled goes on to it. A plain field does
/// the same on the Mac (`DefaultTextEditingShortcuts`' do-nothing keys);
/// a handler around it, closer to the field, would act first.
KeyEventResult? composingKey(KeyEvent e) {
  if (!_inputMethodKeys.contains(e.logicalKey)) return null;
  final focused = FocusManager.instance.primaryFocus?.context;
  final field = focused?.findAncestorStateOfType<EditableTextState>();
  if (field == null || !composingNow(field.widget.controller)) return null;
  return KeyEventResult.skipRemainingHandlers;
}

/// The keys an input method uses while it composes, with any modifier.
final Set<LogicalKeyboardKey> _inputMethodKeys = {
  LogicalKeyboardKey.enter,
  LogicalKeyboardKey.numpadEnter,
  LogicalKeyboardKey.escape,
  LogicalKeyboardKey.tab,
  LogicalKeyboardKey.space,
  LogicalKeyboardKey.backspace,
  LogicalKeyboardKey.delete,
  LogicalKeyboardKey.arrowUp,
  LogicalKeyboardKey.arrowDown,
  LogicalKeyboardKey.arrowLeft,
  LogicalKeyboardKey.arrowRight,
  LogicalKeyboardKey.home,
  LogicalKeyboardKey.end,
  LogicalKeyboardKey.pageUp,
  LogicalKeyboardKey.pageDown,
};

/// A `Focus`'s `onKeyEvent` that keeps the keys an input method composing
/// in a field under it uses ([composingKey]) from every handler around it,
/// and leaves the rest alone: for a `Focus` that's already right inside a
/// handler taking one of them (a pane's Esc).
KeyEventResult leaveComposingKeys(FocusNode _, KeyEvent e) =>
    composingKey(e) ?? KeyEventResult.ignored;

/// [child], with the keys an input method composing in a field in it uses
/// ([composingKey]) kept from every handler around this: put right inside
/// a handler that takes one of them (a `CallbackShortcuts` for Esc or ⏎,
/// a pane's Esc), or around a field.
class ComposingKeys extends StatelessWidget {
  const new({required this.child, super.key});

  final Widget child;

  @override
  Widget build(BuildContext context) => Focus(
    canRequestFocus: false,
    skipTraversal: true,
    onKeyEvent: leaveComposingKeys,
    child: child,
  );
}
