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
String vimBindingName(String id) =>
    VimChatKey.values.asNameMap()[id]?.label ??
    VimAction.values.asNameMap()[id]?.label ??
    id;
