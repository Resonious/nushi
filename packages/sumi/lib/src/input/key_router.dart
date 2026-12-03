import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:sumi/src/input/read_only_keys.dart';

// The editor's key routing (B.9.2): `CodeText`'s Focus calls
// handleCodeKey for every key event, and the input client hands every
// macOS key-binding selector to performCodeSelector. One function per
// step of B.9.2's table, run in order; each returns a result to stop at
// that step, or null to go on. Frozen at S4 with the read-only bodies of
// S2; S4's lane (b) fills the editable ones.
//
// "Skip" is `KeyEventResult.skipRemainingHandlers`: the ancestors are
// skipped and the engine hears "unhandled", so the key reaches the input
// method (macOS: AppKit, which sends selectors back). "Pass" is
// `KeyEventResult.ignored`: the ancestors (the app's shortcuts) get it.

/// Routes [event] through B.9.2's steps 0 to 7.
KeyEventResult handleCodeKey(KeyInputs inputs, KeyEvent event) =>
    keyUpOrModifier(event) ??
    composingGuard(inputs, event) ??
    hostKeys(inputs, event) ??
    ownCommands(inputs, event) ??
    appKeys(inputs, event) ??
    escapeKey(inputs, event) ??
    textKeys(inputs, event) ??
    KeyEventResult.ignored;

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
KeyEventResult? composingGuard(KeyInputs inputs, KeyEvent event) => null;

/// Step 2: a key the host owns (`CodeTextKeys.passThrough`) passes, in
/// either mode.
KeyEventResult? hostKeys(KeyInputs inputs, KeyEvent event) =>
    inputs.keys.passThrough?.call(event) ?? false
    ? KeyEventResult.ignored
    : null;

/// Step 3: the editor's own commands (B.9.3's `CodeKey`s with the host's
/// overrides; in read-only mode the "RO" ones, and Tab moving focus);
/// editable on macOS also ⌥⇥, ⌥⏎, ⌃⏎, ⌃O, ⌃K, ⌃Y, ⌘⌦ and ⌥↑ ⌥↓ by key
/// (B-D21), so AppKit's own action of those never doubles them.
KeyEventResult? ownCommands(KeyInputs inputs, KeyEvent event) =>
    readOnlyCommand(inputs, event) ?? tabMovesFocus(event);

/// Step 4: the app's keys pass: ⌃Tab, ⌃⇧Tab, and every ⌘ key (Ctrl on
/// Linux and Windows) that is neither the editor's command nor a row of
/// the platform's key table. On macOS editable ⌘ or ⇧⌘ with an arrow
/// (without ⌥), ⌘⌫ and ⌘. go on to step 6; on Linux and Windows every
/// Ctrl row of the table does.
KeyEventResult? appKeys(KeyInputs inputs, KeyEvent event) => null;

/// Step 5: Escape, not composing. macOS editable: skip, so it returns as
/// `cancelOperation:` and runs `onEscape` (B.9.4); elsewhere it passes to
/// the ancestors.
KeyEventResult? escapeKey(KeyInputs inputs, KeyEvent event) => null;

/// Step 6: text keys. macOS editable: skip, to AppKit (the Dict's keys,
/// printable keys and their repeats, Enter, Tab, Space, arrows with any
/// modifiers, Backspace, Delete, Home, End, Page keys, every ⌃ key step 3
/// did not take). Linux and Windows editable: the navigation and editing
/// rows of their table in Dart, Ctrl rows included; Enter, Space and
/// printable keys skip (text comes through the input method). Read-only
/// (any OS, the web): the table's moves, by key.
KeyEventResult? textKeys(KeyInputs inputs, KeyEvent event) =>
    tableMove(inputs, event);

/// Runs an AppKit selector the input client forwards (macOS editable,
/// B.9.3): a move through the caret moves, an edit through
/// `edit_commands.dart`, `cancelOperation:` through `onEscape` (B.9.4); a
/// name matches with or without its colon, and one the table ignores
/// does nothing. True when the table knew it.
bool performCodeSelector(KeyInputs inputs, String name) => false;
