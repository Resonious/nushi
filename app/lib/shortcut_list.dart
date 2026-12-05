import 'dart:math' show max;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import 'package:nushi/app_actions.dart' show secondKeys;
import 'package:nushi/controls.dart';
import 'package:nushi/conventions.dart' show CommandKey;
import 'package:nushi/key_choice.dart';
import 'package:nushi/key_rules.dart';
import 'package:nushi/keys.dart';
import 'package:nushi/settings.dart' show newEditorOn, vimKeysOn;
import 'package:nushi/shortcut_row.dart';
import 'package:nushi/sumi_keys.dart' show commentKey, goToLineKey;

// Settings › Keyboard shortcuts' list (ADR 0146): its groups and rows in
// the page's order, the keys a search finds each by, and the fixed keys'
// rows.

/// A row of the page: a binding's, which can change, or a fixed key's,
/// its keys as the page shows them, and the keys a search matches it by
/// (a binding's own and its second key).
typedef ShortcutEntry = ({
  String label,
  Cmd? binding,
  String keys,
  List<SingleActivator> match,
});

/// A group of the page's rows, as a `SettingsGroup` shows it.
typedef ShortcutGroup = ({
  String title,
  String? about,
  List<ShortcutEntry> rows,
});

/// Every group and its rows, in the page's order: the menus' groups, then
/// the fixed keys, then the Vim keys' while that setting is on.
List<ShortcutGroup> shortcutGroupsShown() => [
  for (final (name, keys) in shortcutGroups)
    (
      title: name,
      about: null,
      rows: [
        for (final k in keys)
          if (newEditorOn || !_newEditorKeys.contains(k))
            (
              label: bindingName(k),
              binding: k,
              keys: keyLabel(k),
              match: [?k.single, ?secondKeyOf(k)?.single],
            ),
      ],
    ),
  (
    title: 'Fixed',
    about: "These keys can't be changed",
    rows: [
      for (final f in fixedKeys())
        (label: f.label, binding: null, keys: f.shown, match: f.keys),
    ],
  ),
  if (vimKeysOn)
    (
      title: 'Vim keys',
      about: 'In the transcript, after Esc in the message box',
      rows: _vimRows(),
    ),
];

/// The transcript's Vim keys (ADR 0157), fixed: listed only while the
/// setting is on. A row of keys that are each one press is written from
/// them, as the platform writes keys (`H J K L`: any of them); two
/// presses in turn are written together (`GG`), and a symbol typed with
/// Shift as itself.
List<ShortcutEntry> _vimRows() {
  ShortcutEntry row(String label, List<SingleActivator> keys, [String? as]) => (
    label: label,
    binding: null,
    keys: as ?? [for (final k in keys) keyLabel(k)].join(' '),
    match: keys,
  );
  SingleActivator k(LogicalKeyboardKey key, {bool shift = false}) =>
      SingleActivator(key, shift: shift);
  const esc = SingleActivator(LogicalKeyboardKey.escape);
  final i = k(LogicalKeyboardKey.keyI);
  final a = k(LogicalKeyboardKey.keyA);
  return [
    row('Start in Normal mode', [esc], 'Esc'),
    row('Left, down, up, right', [
      k(LogicalKeyboardKey.keyH),
      k(LogicalKeyboardKey.keyJ),
      k(LogicalKeyboardKey.keyK),
      k(LogicalKeyboardKey.keyL),
    ]),
    row('Word, back, word end', [
      k(LogicalKeyboardKey.keyW),
      k(LogicalKeyboardKey.keyB),
      k(LogicalKeyboardKey.keyE),
    ]),
    row('Words of anything but blanks', [
      k(LogicalKeyboardKey.keyW, shift: true),
      k(LogicalKeyboardKey.keyB, shift: true),
      k(LogicalKeyboardKey.keyE, shift: true),
    ]),
    row('End of the word before', [
      k(LogicalKeyboardKey.keyG),
      k(LogicalKeyboardKey.keyE, shift: true),
    ], 'GE G${keyLabel(k(LogicalKeyboardKey.keyE, shift: true))}'),
    row('Line start, first character, end', const [], r'0 ^ $'),
    row('To or till a character, back', [
      k(LogicalKeyboardKey.keyF),
      k(LogicalKeyboardKey.keyT),
      k(LogicalKeyboardKey.keyF, shift: true),
      k(LogicalKeyboardKey.keyT, shift: true),
    ]),
    row('That find again, back', const [], '; ,'),
    row('Count a motion', const [], '1–9'),
    row('Block start, end', const [], '{ }'),
    row('First character', [k(LogicalKeyboardKey.keyG)], 'GG'),
    row('Last character', [k(LogicalKeyboardKey.keyG, shift: true)]),
    row('Half a view down, up', const [
      SingleActivator(LogicalKeyboardKey.keyD, control: true),
      SingleActivator(LogicalKeyboardKey.keyU, control: true),
    ]),
    row('A view down, up', [
      // Ctrl+F and Ctrl+B are Find and the app's own where Control is the
      // command key.
      if (commandKey == CommandKey.meta) ...const [
        SingleActivator(LogicalKeyboardKey.keyF, control: true),
        SingleActivator(LogicalKeyboardKey.keyB, control: true),
      ],
      k(LogicalKeyboardKey.pageDown),
      k(LogicalKeyboardKey.pageUp),
    ]),
    row('Top, middle, bottom of the view', [
      k(LogicalKeyboardKey.keyH, shift: true),
      k(LogicalKeyboardKey.keyM, shift: true),
      k(LogicalKeyboardKey.keyL, shift: true),
    ]),
    row('The line to the middle, top, bottom', const [], 'ZZ ZT ZB'),
    row('Find, next, back', [
      k(LogicalKeyboardKey.slash),
      k(LogicalKeyboardKey.keyN),
      k(LogicalKeyboardKey.keyN, shift: true),
    ]),
    row('Find the word', const [], '*'),
    row('Visual', [k(LogicalKeyboardKey.keyV)]),
    row('Visual line', [k(LogicalKeyboardKey.keyV, shift: true)]),
    row('Select inside, around an object', [i, a]),
    row('Object: word, big word, block', [
      k(LogicalKeyboardKey.keyW),
      k(LogicalKeyboardKey.keyW, shift: true),
      k(LogicalKeyboardKey.keyP),
    ]),
    row('Object: quoted text', const [], '" \' `'),
    row('Object: bracketed text', const [], '( ) [ ] { } < >'),
    row('Swap the ends', [k(LogicalKeyboardKey.keyO)]),
    row('Copy', [k(LogicalKeyboardKey.keyY)]),
    row('Copy the line', [
      k(LogicalKeyboardKey.keyY, shift: true),
    ], 'YY ${keyLabel(k(LogicalKeyboardKey.keyY, shift: true))}'),
    row('Reply', [k(LogicalKeyboardKey.keyR)]),
    row('Side chat', [k(LogicalKeyboardKey.keyS)]),
    row('Back to Normal', [esc], 'Esc'),
    row('Back to the message box', [
      i,
      a,
      k(LogicalKeyboardKey.keyA, shift: true),
      k(LogicalKeyboardKey.keyI, shift: true),
    ]),
  ];
}

/// The new code editor's own keys, which do nothing with its switch off
/// (re_editor binds neither), so listed only while it is on (spec C.1.6).
const List<Cmd> _newEditorKeys = [commentKey, goToLineKey];

/// The key bound beside [key]'s own (Chrome's tab keys, ⇧⌘P for the
/// palette), shown in its row. It can't be changed: it goes when the
/// action gets a chosen key or another binding takes it (ADR 0146), and
/// then reads '' and isn't shown. ⇧⌘} and ⇧⌘{ are the same keys as a
/// keyboard may report them, so not shown apart.
Cmd? secondKeyOf(Cmd key) =>
    secondKeys.where((a) => a.aliasOf == key.id).firstOrNull;

/// A key the page lists but doesn't let change: its [label] and [keys]
/// on a quiet cap where a binding's would be, with no hover, hand or
/// focus.
class FixedShortcutRow extends StatelessWidget {
  const new({
    required this.label,
    required this.keys,
    super.key,
    this.lane = 0,
  });

  final String label;
  final String keys;

  /// The group's caps' room ([ShortcutRow.lane]).
  final double lane;

  @override
  Widget build(BuildContext context) => ShortcutRow(
    key: ValueKey('shortcut-fixed-$label'),
    label: label,
    slots: false,
    lane: lane,
    cap: KeyCapButton(keys),
  );
}

/// The room [g]'s caps take, its widest's ([ShortcutRow.lane]), measured
/// in [context], whatever a search shows of it.
double shortcutLane(BuildContext context, ShortcutGroup g) => [
  for (final e in g.rows)
    KeyCapButton.widthOf(context, switch (e.binding) {
      final b? => keyLabel(b),
      null => e.keys,
    }),
].fold(KeyCapButton.minWidth, max);
