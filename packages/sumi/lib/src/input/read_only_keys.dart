import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:sumi/src/input/caret_moves.dart';
import 'package:sumi/src/input/code_text_keys.dart';
import 'package:sumi/src/input/key_tables.dart';
import 'package:sumi/src/render/render_code_text.dart';
import 'package:sumi/src/widget/controller.dart';

// What the key routing (key_router.dart, B.9.2) hands every step, and
// the read-only half of B.9.3: the commands read-only mode keeps, Tab
// moving focus, and the rows of the platform's table by key (macOS keyed
// by selector name).

/// What a key event acts on.
final class KeyInputs {
  /// The inputs of one key event.
  const new({
    required this.context,
    required this.controller,
    required this.box,
    required this.keys,
    required this.readOnly,
    required this.onGoToLine,
    required this.onEscape,
  });

  /// The focused editor's context (for `DismissIntent`).
  final BuildContext context;

  /// The controller.
  final CodeTextController controller;

  /// The render box, when laid out: rows, geometry, hits.
  final RenderCodeText? Function() box;

  /// The host's bindings.
  final CodeTextKeys keys;

  /// Whether the view is read-only (always on the web).
  final bool readOnly;

  /// The host's go-to-line prompt; null leaves the key unbound.
  final VoidCallback? onGoToLine;

  /// The host's Escape; null invokes `DismissIntent`.
  final VoidCallback? onEscape;
}

/// The editor's own commands read-only mode runs (B.9.3's "RO" column).
const List<CodeKey> _readOnlyCommands = [
  CodeKey.selectAll,
  CodeKey.copy,
  CodeKey.goToLine,
  CodeKey.fold,
  CodeKey.unfold,
];

/// Keys that only modify another (step 0 of B.9.2 passes them).
final Set<LogicalKeyboardKey> modifierKeys = {
  LogicalKeyboardKey.shiftLeft,
  LogicalKeyboardKey.shiftRight,
  LogicalKeyboardKey.controlLeft,
  LogicalKeyboardKey.controlRight,
  LogicalKeyboardKey.altLeft,
  LogicalKeyboardKey.altRight,
  LogicalKeyboardKey.metaLeft,
  LogicalKeyboardKey.metaRight,
  LogicalKeyboardKey.capsLock,
  LogicalKeyboardKey.fn,
};

/// Whether one of [keys] accepts [event].
bool acceptsAny(List<ShortcutActivator> keys, KeyEvent event) =>
    keys.any((k) => k.accepts(event, HardwareKeyboard.instance));

/// The activators of [key]: the host's override, or the default.
List<ShortcutActivator> keysOf(CodeTextKeys keys, CodeKey key) =>
    keys.overrides.containsKey(key)
    ? keys.overrides[key] ?? const []
    : defaultKeys(key);

/// Runs the read-only command of [event], if one takes it: the editor's
/// own commands read-only mode keeps (B.9.3's "RO" column), go to line
/// only when the host asks for it.
KeyEventResult? readOnlyCommand(KeyInputs inputs, KeyEvent event) {
  for (final command in _readOnlyCommands) {
    if (command == CodeKey.goToLine && inputs.onGoToLine == null) continue;
    if (!acceptsAny(keysOf(inputs.keys, command), event)) continue;
    runViewCommand(inputs, command);
    return KeyEventResult.handled;
  }
  return null;
}

/// Tab and Shift+Tab move focus in read-only mode (B-TABLE-5).
KeyEventResult? tabMovesFocus(KeyEvent event) {
  if (acceptsAny(defaultKeys(CodeKey.indent), event)) {
    FocusManager.instance.primaryFocus?.nextFocus();
    return KeyEventResult.handled;
  }
  if (acceptsAny(defaultKeys(CodeKey.outdent), event)) {
    FocusManager.instance.primaryFocus?.previousFocus();
    return KeyEventResult.handled;
  }
  return null;
}

/// Runs the move of [event]'s row in the platform's table (B.9.3), by
/// selector name; null when no row takes it.
KeyEventResult? tableMove(KeyInputs inputs, KeyEvent event) {
  for (final (key, selectors) in platformKeys) {
    if (!key.accepts(event, HardwareKeyboard.instance)) continue;
    selectors.forEach(CaretMoves(modelOf(inputs.controller), inputs.box()).run);
    return KeyEventResult.handled;
  }
  return null;
}

/// Runs [command], one of the editor's commands that change no text:
/// select all, copy, go to line, fold and unfold (both modes).
void runViewCommand(KeyInputs inputs, CodeKey command) {
  final c = inputs.controller;
  if (command == CodeKey.selectAll) {
    c.selectAll();
  } else if (command == CodeKey.copy) {
    unawaited(c.copy());
  } else if (command == CodeKey.goToLine) {
    inputs.onGoToLine?.call();
  } else if (command == CodeKey.fold || command == CodeKey.unfold) {
    // B.8.3: at the caret's line, which is never hidden.
    final line = c.document.lineAt(c.selection.primary.head);
    command == CodeKey.fold ? c.fold(line) : c.unfold(line);
  }
}
