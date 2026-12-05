import 'package:nushi/keys/keys.dart' show keyLabel;
import 'package:nushi/keys/vim_bindings.dart';
import 'package:nushi/transcript/vim/transcript_vim_actions.dart';
import 'package:nushi/transcript/vim/transcript_vim_table.dart' show vimEsc;

// How the Vim keys' bindings are written and named where people read
// them (ADR 0157): keys as Vim writes them, a character as typed (`j`,
// `G`, `gg`), with Control as the platform writes it (⌃D, Ctrl+D).

/// [key] as written: Esc, Space, Control with a letter as the platform
/// writes it (⌃D, Ctrl+D), any other character as it is.
String vimKeyText(String key) => switch (key) {
  vimEsc => 'Esc',
  ' ' => 'Space',
  _ => switch (vimChord(key)) {
    final chord? => keyLabel(chord),
    null => key,
  },
};

/// [keys] pressed in turn as written: run together when each is one
/// character (`gg`), else apart (`g ⌃D`); '' for none.
String vimKeysText(List<String> keys) {
  final each = [for (final k in keys) vimKeyText(k)];
  return each.join(each.every((k) => k.length == 1) ? '' : ' ');
}

/// The key that starts Normal mode now, as written (Esc).
String get vimEnterText => vimKeysText([vimKeyTable.enter]);

/// What Settings › Keyboard shortcuts calls binding [id], a [VimAction]'s
/// or a [VimChatKey]'s name; [id] itself for one this app doesn't know.
String vimBindingName(String id) {
  if (VimChatKey.values.asNameMap()[id] case final c?) {
    return switch (c) {
      VimChatKey.enter => 'Start in Normal mode',
      VimChatKey.stop => 'Stop the turn',
    };
  }
  return switch (VimAction.values.asNameMap()[id]) {
    null => id,
    final a => _actionName(a),
  };
}

String _actionName(VimAction a) => switch (a) {
  VimAction.left => 'Left',
  VimAction.right => 'Right',
  VimAction.down => 'Down',
  VimAction.up => 'Up',
  VimAction.word => 'Word',
  VimAction.wordBack => 'Word back',
  VimAction.wordEnd => 'Word end',
  VimAction.bigWord => 'Big word',
  VimAction.bigWordBack => 'Big word back',
  VimAction.bigWordEnd => 'Big word end',
  VimAction.wordEndBack => 'End of the word before',
  VimAction.bigWordEndBack => 'End of the big word before',
  VimAction.lineStart => 'Line start',
  VimAction.firstNonBlank => 'First character on the line',
  VimAction.lineEnd => 'Line end',
  VimAction.blockStart => 'Block start',
  VimAction.blockEnd => 'Block end',
  VimAction.first => 'First character',
  VimAction.last => 'Last character',
  VimAction.halfDown => 'Half a view down',
  VimAction.halfUp => 'Half a view up',
  VimAction.pageDown => 'A view down',
  VimAction.pageUp => 'A view up',
  VimAction.viewTop => 'Top of the view',
  VimAction.viewMiddle => 'Middle of the view',
  VimAction.viewBottom => 'Bottom of the view',
  VimAction.scrollMiddle => 'The line to the middle',
  VimAction.scrollTop => 'The line to the top',
  VimAction.scrollBottom => 'The line to the bottom',
  VimAction.foldOpen => 'Open fold',
  VimAction.foldClose => 'Close fold',
  VimAction.foldToggle => 'Toggle fold',
  VimAction.search => 'Find',
  VimAction.searchNext => 'Find next',
  VimAction.searchBack => 'Find back',
  VimAction.searchWord => 'Find the word',
  VimAction.findForward => 'To a character',
  VimAction.findBack => 'Back to a character',
  VimAction.tillForward => 'Till a character',
  VimAction.tillBack => 'Back till a character',
  VimAction.findAgain => 'That find again',
  VimAction.findAgainBack => 'That find again, back',
  VimAction.visual => 'Visual',
  VimAction.visualLine => 'Visual line',
  VimAction.swap => 'Swap the ends',
  VimAction.inner => 'Select inside an object',
  VimAction.around => 'Select around an object',
  VimAction.insert => 'To the message box',
  VimAction.append => 'To the message box, as append',
  VimAction.appendAtEnd => 'To the message box, as append at the end',
  VimAction.insertAtStart => 'To the message box, as insert at the start',
  VimAction.yank => 'Copy',
  VimAction.yankLine => 'Copy the line',
  VimAction.yankLineShort => 'Copy the line, one key',
  VimAction.reply => 'Reply',
  VimAction.side => 'Side chat',
  VimAction.escape => 'Back to Normal',
};
