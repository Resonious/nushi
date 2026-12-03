import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:sumi/src/input/caret_moves.dart';
import 'package:sumi/src/input/code_text_keys.dart';
import 'package:sumi/src/input/key_tables.dart';
import 'package:sumi/src/render/render_code_text.dart';
import 'package:sumi/src/widget/controller.dart';

// The editor's key handler as the read-only view needs it (B.9.2, B.9.3):
// steps 0, 2, 3, 4 and 6 of the routing table with the read-only rows of
// the key tables, by key (macOS keyed by selector name). `CodeText`'s
// Focus calls handleCodeKey for every key event. The composing guard,
// selectors and editing keys join at S4.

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

final Set<LogicalKeyboardKey> _modifiers = {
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

bool _accepts(List<ShortcutActivator> keys, KeyEvent event) =>
    keys.any((k) => k.accepts(event, HardwareKeyboard.instance));

/// The activators of [key]: the host's override, or the default.
List<ShortcutActivator> _keysOf(CodeTextKeys keys, CodeKey key) =>
    keys.overrides.containsKey(key)
    ? keys.overrides[key] ?? const []
    : defaultKeys(key);

/// Handles [event] per B.9.2's routing: `handled` for the editor's own
/// keys, `ignored` for keys that pass to the ancestors (key-ups, the
/// host's `passThrough` keys, ⌃Tab, every app ⌘ or Ctrl key).
KeyEventResult handleCodeKey(KeyInputs inputs, KeyEvent event) {
  // Step 0: key-ups and modifier keys pass.
  if (event is KeyUpEvent || _modifiers.contains(event.logicalKey)) {
    return KeyEventResult.ignored;
  }
  // Step 2: the host's own keys.
  if (inputs.keys.passThrough?.call(event) ?? false) {
    return KeyEventResult.ignored;
  }
  // Step 3: the editor's own commands, the read-only ones.
  for (final command in _readOnlyCommands) {
    if (command == CodeKey.goToLine && inputs.onGoToLine == null) continue;
    if (!_accepts(_keysOf(inputs.keys, command), event)) continue;
    _runCommand(inputs, command);
    return KeyEventResult.handled;
  }
  // Tab and Shift+Tab move focus in read-only mode (B-TABLE-5).
  if (_accepts(defaultKeys(CodeKey.indent), event)) {
    FocusManager.instance.primaryFocus?.nextFocus();
    return KeyEventResult.handled;
  }
  if (_accepts(defaultKeys(CodeKey.outdent), event)) {
    FocusManager.instance.primaryFocus?.previousFocus();
    return KeyEventResult.handled;
  }
  // Steps 4 to 7: a row of the platform's table moves; anything else (app
  // keys, Escape, editing keys) passes to the ancestors.
  for (final (key, selectors) in platformKeys) {
    if (!key.accepts(event, HardwareKeyboard.instance)) continue;
    selectors.forEach(CaretMoves(modelOf(inputs.controller), inputs.box()).run);
    return KeyEventResult.handled;
  }
  return KeyEventResult.ignored;
}

void _runCommand(KeyInputs inputs, CodeKey command) {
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
