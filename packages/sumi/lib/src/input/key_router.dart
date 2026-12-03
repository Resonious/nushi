import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:sumi/src/input/caret_moves.dart';
import 'package:sumi/src/input/code_text_keys.dart';
import 'package:sumi/src/input/edit_commands.dart';
import 'package:sumi/src/input/key_tables.dart';
import 'package:sumi/src/input/read_only_keys.dart';
import 'package:sumi/src/widget/controller.dart';

// The editor's key routing (B.9.2): `CodeText`'s Focus calls
// handleCodeKey for every key event, and the input client hands every
// macOS key-binding selector to performCodeSelector. One function per
// step of B.9.2's table, run in order; each returns a result to stop at
// that step, or null to go on. Each key costs a walk of the platform's
// table (a few dozen rows), whatever the file.
//
// "Skip" is `KeyEventResult.skipRemainingHandlers`: the ancestors are
// skipped and the engine hears "unhandled", so the key reaches the input
// method (macOS: AppKit, which sends selectors back). "Pass" is
// `KeyEventResult.ignored`: the ancestors (the app's shortcuts) get it.

/// Routes [event] through B.9.2's steps 0 to 7.
KeyEventResult handleCodeKey(KeyInputs inputs, KeyEvent event) {
  // An echo belongs to the key-down that took its key (B-TABLE-6): AppKit
  // sends it before that key's key-up, if at all.
  final echo = _echo[inputs.controller];
  if (event is KeyDownEvent ||
      (event is KeyUpEvent && echo?.key == event.logicalKey)) {
    _echo[inputs.controller] = null;
  }
  return keyUpOrModifier(event) ??
      composingGuard(inputs, event) ??
      hostKeys(inputs, event) ??
      ownCommands(inputs, event) ??
      appKeys(inputs, event) ??
      escapeKey(inputs, event) ??
      textKeys(inputs, event) ??
      KeyEventResult.ignored;
}

/// Step 0: key-ups and modifier-only keys pass.
KeyEventResult? keyUpOrModifier(KeyEvent event) =>
    event is KeyUpEvent || modifierKeys.contains(event.logicalKey)
    ? KeyEventResult.ignored
    : null;

/// Step 1, the composing guard: while the controller's composing range is
/// open (the input client's mapped one, so the last value agreed with the
/// engine) every key-down and repeat skips, the editor's own commands and
/// the app's keys included (B-D15), so Enter, Esc, Tab, Space, Backspace
/// and the arrows go to the input method only. Read-only views never
/// compose (no connection).
KeyEventResult? composingGuard(KeyInputs inputs, KeyEvent event) =>
    inputs.controller.isComposing ? KeyEventResult.skipRemainingHandlers : null;

/// Step 2: a key the host owns (`CodeTextKeys.passThrough`) passes, in
/// either mode.
KeyEventResult? hostKeys(KeyInputs inputs, KeyEvent event) =>
    inputs.keys.passThrough?.call(event) ?? false
    ? KeyEventResult.ignored
    : null;

/// Step 3: the editor's own commands (B.9.3's `CodeKey`s with the host's
/// overrides; in read-only mode the "RO" ones, and Tab moving focus);
/// editable on macOS also ⌥⇥, ⌥⏎, ⌃⏎, ⌃O, ⌃K, ⌃Y, ⌘⌦ and ⌥↑ ⌥↓ by key
/// (B-D21), so AppKit's own action of those never doubles them, and
/// Home, End, ⇧Home and ⇧End as line moves (`macEditableLineKeys`).
KeyEventResult? ownCommands(KeyInputs inputs, KeyEvent event) {
  if (inputs.readOnly) {
    return readOnlyCommand(inputs, event) ?? tabMovesFocus(event);
  }
  return _editableCommand(inputs, event) ??
      (isMacKeys
          ? _macOwnKey(inputs, event) ?? _macLineKey(inputs, event)
          : null);
}

/// Step 4: the app's keys pass: ⌃Tab, ⌃⇧Tab, and every ⌘ key (Ctrl on
/// Linux and Windows) that is neither the editor's command nor a row of
/// the platform's key table. On macOS editable ⌘ or ⇧⌘ with an arrow
/// (without ⌥), ⌘⌫ and ⌘. go on to step 6; on Linux and Windows every
/// Ctrl row of the table does.
KeyEventResult? appKeys(KeyInputs inputs, KeyEvent event) {
  final keyboard = HardwareKeyboard.instance;
  if (event.logicalKey == LogicalKeyboardKey.tab && keyboard.isControlPressed) {
    return KeyEventResult.ignored;
  }
  final command = isMacKeys
      ? keyboard.isMetaPressed
      : keyboard.isControlPressed;
  if (!command || _isTableRow(inputs, event)) return null;
  return KeyEventResult.ignored;
}

/// Step 5: Escape, not composing. macOS editable: skip, so it returns as
/// `cancelOperation:` and runs `onEscape` (B.9.4); elsewhere it passes to
/// the ancestors. ⌘., AppKit's other `cancelOperation:` key, runs
/// `onEscape` here, since AppKit hands a ⌘ key that types nothing to the
/// menu bar instead.
KeyEventResult? escapeKey(KeyInputs inputs, KeyEvent event) {
  final macEditable = isMacKeys && !inputs.readOnly;
  if (macEditable && _commandPeriod.accepts(event, HardwareKeyboard.instance)) {
    runEscape(inputs);
    return KeyEventResult.handled;
  }
  if (event.logicalKey != LogicalKeyboardKey.escape) return null;
  return macEditable
      ? KeyEventResult.skipRemainingHandlers
      : KeyEventResult.ignored;
}

/// Step 6: text keys. macOS editable: skip, to AppKit (the Dict's keys,
/// printable keys and their repeats, Enter, Tab, Space, arrows with any
/// modifiers, Backspace, Delete, Home and End with ⌥ or ⌃, Page keys,
/// every ⌃ key step 3 did not take). Linux and Windows editable: the
/// navigation and editing rows of their table in Dart, Ctrl rows
/// included; Enter, Space and printable keys skip (text comes through
/// the input method). Read-only (any OS, the web): the table's moves, by
/// key.
KeyEventResult? textKeys(KeyInputs inputs, KeyEvent event) {
  if (inputs.readOnly) return tableMove(inputs, event);
  if (isMacKeys) {
    return _isMacTextKey(event) ? KeyEventResult.skipRemainingHandlers : null;
  }
  return tableMove(inputs, event) ??
      _pcEdit(inputs, event) ??
      (_isTypedKey(event) ? KeyEventResult.skipRemainingHandlers : null);
}

/// Runs an AppKit selector the input client forwards (macOS editable,
/// B.9.3): a move through the caret moves, an edit through
/// `edit_commands.dart`, `cancelOperation:` through `onEscape` (B.9.4); a
/// name matches with or without its colon, and one the table ignores
/// does nothing. True when the table knew it. While composing the input
/// method owns every key, so a selector then does nothing (false).
bool performCodeSelector(KeyInputs inputs, String name) {
  final selector = name.endsWith(':')
      ? name.substring(0, name.length - 1)
      : name;
  final c = inputs.controller;
  if (c.isComposing) return false;
  if (_echo[c]?.selectors.contains(selector) ?? false) {
    _echo[c] = null;
    return true;
  }
  // ⌃O's Dict pair, `insertNewlineIgnoringFieldEditor:` then
  // `moveBackward:`, opens a line (B.9.3); one selector batch arrives
  // synchronously, so the newline waits for the end of the batch.
  if (selector == 'moveBackward' && _pendingNewline[c] != null) {
    _pendingNewline[c] = null;
    runEdit(inputs, EditCommand.openLine);
    return true;
  }
  _flushNewline(c);
  if (isIgnoredSelector(selector)) return true;
  if (selector == 'cancelOperation') {
    runEscape(inputs);
    return true;
  }
  if (selector == 'insertNewlineIgnoringFieldEditor' && !inputs.readOnly) {
    _pendingNewline[c] = inputs;
    scheduleMicrotask(() => _flushNewline(c));
    return true;
  }
  if (macEditSelectors[selector] case final edit?) {
    if (!inputs.readOnly) runEdit(inputs, edit);
    return true;
  }
  return CaretMoves(modelOf(c), inputs.box()).run(selector);
}

/// Whether a delta inserting [text] at document offset [at] (null for a
/// delta that inserts nothing or cannot be placed) is AppKit's own text
/// for the key the editor took by key in this key-down (⌥⇥, ⌥⏎, ⌃⏎, ⌃O,
/// ⌃Y; B-D21, B-TABLE-6): exactly that command's text, at the caret
/// before or after the command. Any delta ends the wait, so a later one
/// with no key of its own (the emoji picker, dictation) is never taken
/// for it. The input client drops an echo and re-sends its window, so
/// the key inserts once.
bool takeKeyEcho(CodeTextController controller, {int? at, String text = ''}) {
  final echo = _echo[controller];
  if (echo == null) return false;
  _echo[controller] = null;
  return at != null && echo.texts.contains(text) && echo.at.contains(at);
}

/// B.9.4: the host's `onEscape`, or `DismissIntent` from the view's
/// context when it has none.
void runEscape(KeyInputs inputs) {
  if (inputs.onEscape case final onEscape?) {
    onEscape();
  } else if (inputs.context.mounted) {
    Actions.maybeInvoke(inputs.context, const DismissIntent());
  }
}

/// What AppKit's echo of a key the editor took by key would insert, and
/// where, or the Dict's selectors for it (Home and End): set from that
/// key-down until its key-up, the next delta or that selector.
typedef _Echo = ({
  LogicalKeyboardKey key,
  Set<String> texts,
  Set<int> at,
  Set<String> selectors,
});

final Expando<_Echo> _echo = Expando('key echo');

/// A newline selector waiting to see whether `moveBackward:` follows.
final Expando<KeyInputs> _pendingNewline = Expando('pending newline');

void _flushNewline(CodeTextController c) {
  final inputs = _pendingNewline[c];
  if (inputs == null) return;
  _pendingNewline[c] = null;
  if (inputs.context.mounted) runEdit(inputs, EditCommand.newline);
}

const SingleActivator _commandPeriod = SingleActivator(
  LogicalKeyboardKey.period,
  meta: true,
);

/// The editable half of step 3: the editor's `CodeKey`s, go to line only
/// when the host asks for it.
KeyEventResult? _editableCommand(KeyInputs inputs, KeyEvent event) {
  for (final key in CodeKey.values) {
    if (key == CodeKey.goToLine && inputs.onGoToLine == null) continue;
    if (!acceptsAny(keysOf(inputs.keys, key), event)) continue;
    final edit = editOf(key);
    edit == null ? runViewCommand(inputs, key) : runEdit(inputs, edit);
    return KeyEventResult.handled;
  }
  return null;
}

/// macOS editable keys the editor takes by key (B-D21).
KeyEventResult? _macOwnKey(KeyInputs inputs, KeyEvent event) {
  for (final (key, command) in macOwnKeys) {
    if (!key.accepts(event, HardwareKeyboard.instance)) continue;
    final c = inputs.controller;
    final before = c.selection.primary.start;
    runEdit(inputs, command);
    if (echoTexts(command) case final texts?) {
      final after = c.selection.primary.start;
      _echo[c] = (
        key: event.logicalKey,
        texts: texts,
        at: {before, after},
        selectors: const {},
      );
    }
    return KeyEventResult.handled;
  }
  return null;
}

/// macOS editable Home and End, ⇧ extending: the row's line move by key.
/// Should AppKit still send the Dict's selectors for the same key-down
/// (its scroll, its document extend), they are dropped (B-D21).
KeyEventResult? _macLineKey(KeyInputs inputs, KeyEvent event) {
  final keyboard = HardwareKeyboard.instance;
  for (final (key, moves) in macEditableLineKeys) {
    if (!key.accepts(event, keyboard)) continue;
    final c = inputs.controller;
    moves.forEach(CaretMoves(modelOf(c), inputs.box()).run);
    _echo[c] = (
      key: event.logicalKey,
      texts: const {},
      at: const {},
      selectors: {
        for (final (k, dict) in macKeys)
          if (k.accepts(event, keyboard)) ...dict,
      },
    );
    return KeyEventResult.handled;
  }
  return null;
}

/// Linux and Windows editable: the editing rows that are not `CodeKey`s.
KeyEventResult? _pcEdit(KeyInputs inputs, KeyEvent event) {
  for (final (key, command) in pcEditKeys) {
    if (!key.accepts(event, HardwareKeyboard.instance)) continue;
    runEdit(inputs, command);
    return KeyEventResult.handled;
  }
  return null;
}

/// Whether [event] is a row of the platform's table in the view's mode
/// (step 4): the moves, and editable also ⌘. (macOS) or the editing
/// rows (Linux, Windows).
bool _isTableRow(KeyInputs inputs, KeyEvent event) {
  final keyboard = HardwareKeyboard.instance;
  if (platformKeys.any((r) => r.$1.accepts(event, keyboard))) return true;
  if (inputs.readOnly) return false;
  return isMacKeys
      ? _commandPeriod.accepts(event, keyboard)
      : pcEditKeys.any((r) => r.$1.accepts(event, keyboard));
}

/// The keys AppKit's key bindings or the input method act on.
final Set<LogicalKeyboardKey> _macTextKeys = {
  LogicalKeyboardKey.enter,
  LogicalKeyboardKey.numpadEnter,
  LogicalKeyboardKey.tab,
  LogicalKeyboardKey.space,
  LogicalKeyboardKey.arrowUp,
  LogicalKeyboardKey.arrowDown,
  LogicalKeyboardKey.arrowLeft,
  LogicalKeyboardKey.arrowRight,
  LogicalKeyboardKey.backspace,
  LogicalKeyboardKey.delete,
  LogicalKeyboardKey.home,
  LogicalKeyboardKey.end,
  LogicalKeyboardKey.pageUp,
  LogicalKeyboardKey.pageDown,
  LogicalKeyboardKey.f5,
};

/// macOS editable step 6: a key that goes to AppKit.
bool _isMacTextKey(KeyEvent event) =>
    _macTextKeys.contains(event.logicalKey) ||
    HardwareKeyboard.instance.isControlPressed ||
    _types(event);

/// Linux and Windows editable step 6: a key whose text the input method
/// sends (Enter, Space, a printable key without Ctrl).
bool _isTypedKey(KeyEvent event) =>
    event.logicalKey == LogicalKeyboardKey.enter ||
    event.logicalKey == LogicalKeyboardKey.numpadEnter ||
    event.logicalKey == LogicalKeyboardKey.space ||
    (_types(event) && !HardwareKeyboard.instance.isControlPressed);

/// Whether [event] carries a printable character: not a control
/// character, and not one of AppKit's function-key code points
/// (U+F700 to U+F8FF).
bool _types(KeyEvent event) {
  final ch = event.character;
  if (ch == null || ch.isEmpty) return false;
  final unit = ch.codeUnitAt(0);
  return unit >= 0x20 && unit != 0x7f && (unit < 0xf700 || unit > 0xf8ff);
}
