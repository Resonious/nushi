import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:nushi/chats/chat.dart';
import 'package:nushi/composer/composer_parts.dart' show stopTurn;
import 'package:nushi/daemon/daemon.dart';
import 'package:nushi/keys/keys.dart';
import 'package:nushi/keys/vim_bindings.dart';
import 'package:nushi/native/conventions.dart' show CommandKey;
import 'package:nushi/settings/settings.dart' show vimKeysOn;
import 'package:nushi/transcript/vim/transcript_vim.dart';

// A chat's Esc and stop keys as the Vim keys setting has them (ADR 0157).
// Off, Esc stops a turn and Esc Esc in the box opens Rewind, as before.
// On, the enter key (Esc unless another is chosen) in the box moves into
// the transcript's Normal mode, Esc never stops or rewinds, and the stop
// key (⌃C, Ctrl+C, unless another is chosen) stops the turn.

const _esc = SingleActivator(LogicalKeyboardKey.escape);

/// The key that stops a chat's turn now, as the Stop item, the palette
/// and Stop's tooltip write it.
String get stopKeyText => vimKeysOn ? keyLabel(vimStopKey) : 'Esc';

/// The keys that open Rewind from the box now; null with the Vim keys
/// on, where Esc Esc doesn't (Rewind stays in the chat's menu and the
/// palette).
String? get rewindKeyText => vimKeysOn ? null : 'Esc Esc';

/// Whether Control and C copies a selection: always with the Vim keys
/// off, and on where Control is the command key or C isn't the stop key;
/// on the Mac it stops the turn.
bool get controlCopies =>
    !vimKeysOn ||
    commandKey == CommandKey.control ||
    vimStopKey.trigger != LogicalKeyboardKey.keyC;

/// Esc or the enter key in [chat]'s box with the Vim keys on, once an
/// open completions list has had it: the enter key starts Normal mode in
/// the transcript showing the chat; Esc, when it isn't the enter key,
/// does nothing; neither stops a turn or opens Rewind. An Esc held with a
/// modifier or repeating goes on; an input method composing never gets
/// here (the box's ComposingKeys keeps its Esc). Null with the setting
/// off, or for any other key: the box goes on as before.
KeyEventResult? vimBoxEsc(ChatState chat, KeyEvent e) {
  if (!vimKeysOn) return null;
  final enter = vimEnterKey;
  final esc = e.logicalKey == LogicalKeyboardKey.escape;
  if (!esc && e.logicalKey != enter.trigger) return null;
  final keys = HardwareKeyboard.instance;
  if (e is KeyDownEvent && enter.accepts(e, keys)) {
    TranscriptVim.of(chat)?.enter();
    return KeyEventResult.handled;
  }
  if (!esc) return null;
  return e is KeyDownEvent && _esc.accepts(e, keys)
      ? KeyEventResult.handled
      : KeyEventResult.ignored;
}

/// [child], a chat's view, with its stop key: Esc stops [chat]'s turn.
/// With the Vim keys on, the stop key (⌃C, Ctrl+C) stops it instead, but
/// Ctrl+C where Control is the command key and the focused field has
/// text selected, which it copies; and an enter key (Esc) nothing under
/// it took enters the transcript's Normal mode.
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
    final stops = vimKeysOn
        ? vimStopKey.accepts(e, keys) && !_fieldCopies()
        : _esc.accepts(e, keys);
    if (stops) {
      unawaited(stopTurn(context, chat, daemon));
      return KeyEventResult.handled;
    }
    if (vimKeysOn &&
        e is KeyDownEvent &&
        vimEnterKey.accepts(e, keys) &&
        (TranscriptVim.of(chat)?.enter() ?? false)) {
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  /// Whether Control and C copies text selected in the focused field:
  /// where Control is the command key, C being the stop key.
  bool _fieldCopies() {
    if (commandKey != CommandKey.control ||
        vimStopKey.trigger != LogicalKeyboardKey.keyC) {
      return false;
    }
    final at = FocusManager.instance.primaryFocus?.context;
    final s = at
        ?.findAncestorStateOfType<EditableTextState>()
        ?.textEditingValue
        .selection;
    return s != null && s.isValid && !s.isCollapsed;
  }
}
