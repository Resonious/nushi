import 'package:nushi/keys.dart' show keyLabel;
import 'package:nushi/transcript_vim_table.dart' show vimEsc;
import 'package:nushi/vim_bindings.dart';

// How the Vim keys' bindings are written where people read them (ADR
// 0157): as Vim writes keys, a character as typed (`j`, `G`, `gg`), with
// Control as the platform writes it (⌃D, Ctrl+D).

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
