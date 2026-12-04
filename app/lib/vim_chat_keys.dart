import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:nushi/chat.dart';
import 'package:nushi/composer_parts.dart' show stopTurn;
import 'package:nushi/composing.dart';
import 'package:nushi/conventions.dart' show CommandKey;
import 'package:nushi/daemon.dart';
import 'package:nushi/keys.dart';
import 'package:nushi/transcript_vim.dart';

// A chat's Esc and stop keys as the Vim keys setting has them (ADR 0157).
// Off, Esc stops a turn and Esc Esc in the box opens Rewind, as before.
// On, Esc in the box moves into the transcript's Normal mode and never
// stops or rewinds, and ⌃C (Ctrl+C) stops the turn.

/// ⌃C, Ctrl+C on Linux and Windows: what stops a turn with the Vim keys
/// on.
const vimStopKey = SingleActivator(
  LogicalKeyboardKey.keyC,
  control: true,
  includeRepeats: false,
);

const _esc = SingleActivator(LogicalKeyboardKey.escape);

/// The key that stops a chat's turn now, as the Stop item, the palette
/// and Stop's tooltip write it.
String get stopKeyText => TranscriptVim.enabled ? keyLabel(vimStopKey) : 'Esc';

/// The keys that open Rewind from the box now; null with the Vim keys
/// on, where Esc Esc doesn't (Rewind stays in the chat's menu and the
/// palette).
String? get rewindKeyText => TranscriptVim.enabled ? null : 'Esc Esc';

/// Whether Control and C copies a selection: always with the Vim keys
/// off, and on only where Control is the command key; on the Mac it
/// stops the turn.
bool get controlCopies =>
    !TranscriptVim.enabled || commandKey == CommandKey.control;

/// Esc in [chat]'s box with the Vim keys on, once an open completions
/// list has had it: Normal mode in the transcript showing the chat, never
/// a stop or Rewind. An input method composing keeps its Esc, and one
/// held with a modifier or repeating goes on. Null with the setting off,
/// or for any other key: the box goes on as before.
KeyEventResult? vimBoxEsc(ChatState chat, KeyEvent e) {
  if (!TranscriptVim.enabled || e.logicalKey != LogicalKeyboardKey.escape) {
    return null;
  }
  if (composingKey(e) case final r?) return r;
  if (e is! KeyDownEvent || !_esc.accepts(e, HardwareKeyboard.instance)) {
    return KeyEventResult.ignored;
  }
  TranscriptVim.of(chat)?.enter();
  return KeyEventResult.handled;
}

/// [child], a chat's view, with its stop key: Esc stops [chat]'s turn.
/// With the Vim keys on, ⌃C (Ctrl+C) stops it instead, but where
/// Control is the command key and the focused field has text selected,
/// which it copies; and an Esc nothing under it took enters the
/// transcript's Normal mode.
class StopKeys extends StatelessWidget {
  const new({
    required this.chat,
    required this.daemon,
    required this.child,
    super.key,
  });

  final ChatState chat;
  final Daemon daemon;
  final Widget child;

  @override
  Widget build(BuildContext context) => Focus(
    canRequestFocus: false,
    skipTraversal: true,
    onKeyEvent: (_, e) => _key(context, e),
    child: child,
  );

  KeyEventResult _key(BuildContext context, KeyEvent e) {
    final keys = HardwareKeyboard.instance;
    final stops = TranscriptVim.enabled
        ? vimStopKey.accepts(e, keys) && !_fieldCopies()
        : _esc.accepts(e, keys);
    if (stops) {
      unawaited(stopTurn(context, chat, daemon));
      return KeyEventResult.handled;
    }
    if (TranscriptVim.enabled &&
        e is KeyDownEvent &&
        _esc.accepts(e, keys) &&
        (TranscriptVim.of(chat)?.enter() ?? false)) {
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  /// Whether Control and C copies text selected in the focused field:
  /// where Control is the command key.
  bool _fieldCopies() {
    if (commandKey != CommandKey.control) return false;
    final at = FocusManager.instance.primaryFocus?.context;
    final s = at
        ?.findAncestorStateOfType<EditableTextState>()
        ?.textEditingValue
        .selection;
    return s != null && s.isValid && !s.isCollapsed;
  }
}
