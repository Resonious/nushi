import 'package:nushi/keys/keys.dart' show commandKey;
import 'package:nushi/native/conventions.dart' show CommandKey;

/// The modes a Vim keys action works in: [normal], [visual] (Visual and
/// Visual line) or [both].
enum VimIn { normal, visual, both }

/// What the transcript's Vim keys do, each by name, with the keys that do
/// it by default (`defaults`): one or two, each a character as typed
/// (`j`, `G`, `$`), Control with a letter (`Ctrl+D`) or `Esc`. A key
/// table (`VimKeyTable`) maps keys to these, so a key can be another than
/// its default. Arrows, PageDown, PageUp, Enter and ⌘C (Ctrl+C where
/// Control is the command key) are fixed beside them. An action that `takes` a
/// character reads the key after its own as one: the character `f`
/// finds, the object `i` selects.
enum VimAction {
  /// A grapheme left.
  left(['h'], 'Left', repeats: true),

  /// A grapheme right.
  right(['l'], 'Right', repeats: true),

  /// A screen line down.
  down(['j'], 'Down', repeats: true),

  /// A screen line up.
  up(['k'], 'Up', repeats: true),

  /// The next word's start.
  word(['w'], 'Word', repeats: true),

  /// The word's start, or the one before's.
  wordBack(['b'], 'Word back', repeats: true),

  /// The word's end, or the next one's.
  wordEnd(['e'], 'Word end', repeats: true),

  /// The next big word's start (anything but blanks).
  bigWord(['W'], 'Big word', repeats: true),

  /// The big word's start, or the one before's.
  bigWordBack(['B'], 'Big word back', repeats: true),

  /// The big word's end, or the next one's.
  bigWordEnd(['E'], 'Big word end', repeats: true),

  /// The end of the word before.
  wordEndBack(['g', 'e'], 'End of the word before'),

  /// The end of the big word before.
  bigWordEndBack(['g', 'E'], 'End of the big word before'),

  /// The logical line's start.
  lineStart(['0'], 'Line start'),

  /// The logical line's first character but blanks.
  firstNonBlank(['^'], 'First character on the line'),

  /// The logical line's last character.
  lineEnd([r'$'], 'Line end'),

  /// The block's start, or the one before's.
  blockStart(['{'], 'Block start', repeats: true),

  /// The block's end, or the next one's.
  blockEnd(['}'], 'Block end', repeats: true),

  /// The first character loaded.
  first(['g', 'g'], 'First character'),

  /// The last character.
  last(['G'], 'Last character'),

  /// Half a view down.
  halfDown(['Ctrl+D'], 'Half a view down', repeats: true),

  /// Half a view up.
  halfUp(['Ctrl+U'], 'Half a view up', repeats: true),

  /// A view down, the Mac's key ([macOnly]); PageDown too, fixed.
  pageDown(['Ctrl+F'], 'A view down', repeats: true, macOnly: true),

  /// A view up, the Mac's key ([macOnly]); PageUp too, fixed.
  pageUp(['Ctrl+B'], 'A view up', repeats: true, macOnly: true),

  /// The top line in view.
  viewTop(['H'], 'Top of the view'),

  /// The middle line in view.
  viewMiddle(['M'], 'Middle of the view'),

  /// The bottom line in view.
  viewBottom(['L'], 'Bottom of the view'),

  /// The cursor's line scrolled to the view's middle.
  scrollMiddle(['z', 'z'], 'The line to the middle'),

  /// The cursor's line scrolled to the view's top.
  scrollTop(['z', 't'], 'The line to the top'),

  /// The cursor's line scrolled to the view's bottom.
  scrollBottom(['z', 'b'], 'The line to the bottom'),

  /// The fold at the cursor opened.
  foldOpen(['z', 'o'], 'Open fold', mode: VimIn.normal),

  /// The open fold at the cursor or around it closed, the cursor on its
  /// header.
  foldClose(['z', 'c'], 'Close fold', mode: VimIn.normal),

  /// The fold at the cursor opened, or closed while open; Enter too,
  /// fixed.
  foldToggle(['z', 'a'], 'Toggle fold', mode: VimIn.normal),

  /// The find bar, to look for text.
  search(['/'], 'Find'),

  /// The find's next match down.
  searchNext(['n'], 'Find next', repeats: true),

  /// The find's match before, up.
  searchBack(['N'], 'Find back', repeats: true),

  /// The word at the cursor looked for, the next match after it.
  searchWord(['*'], 'Find the word'),

  /// To a character on the line.
  findForward(['f'], 'To a character', takes: true),

  /// Back to a character on the line.
  findBack(['F'], 'Back to a character', takes: true),

  /// Till a character on the line.
  tillForward(['t'], 'Till a character', takes: true),

  /// Back till a character on the line.
  tillBack(['T'], 'Back till a character', takes: true),

  /// The last find again.
  findAgain([';'], 'That find again', repeats: true),

  /// The last find again, the other way.
  findAgainBack([','], 'That find again, back', repeats: true),

  /// Into Visual, or out of it.
  visual(['v'], 'Visual'),

  /// Into Visual line, or out of it.
  visualLine(['V'], 'Visual line'),

  /// The selection's ends swapped.
  swap(['o'], 'Swap the ends', mode: VimIn.visual),

  /// A text object, inside (`iw`, `i(`).
  inner(['i'], 'Select inside an object', mode: VimIn.visual, takes: true),

  /// A text object, around (`aw`, `a(`).
  around(['a'], 'Select around an object', mode: VimIn.visual, takes: true),

  /// Back to the message box.
  insert(['i'], 'To the message box', mode: VimIn.normal),

  /// Back to the message box, as Vim's append.
  append(['a'], 'To the message box, as append', mode: VimIn.normal),

  /// Back to the message box, as Vim's append at the line's end.
  appendAtEnd(
    ['A'],
    'To the message box, as append at the end',
    mode: VimIn.normal,
  ),

  /// Back to the message box, as Vim's insert at the line's start.
  insertAtStart(
    ['I'],
    'To the message box, as insert at the start',
    mode: VimIn.normal,
  ),

  /// The selection copied.
  yank(['y'], 'Copy', mode: VimIn.visual),

  /// The cursor's logical line copied.
  yankLine(['y', 'y'], 'Copy the line', mode: VimIn.normal),

  /// The cursor's logical line copied, in one key.
  yankLineShort(['Y'], 'Copy the line, one key', mode: VimIn.normal),

  /// The Reply box on the selection.
  reply(['r'], 'Reply', mode: VimIn.visual),

  /// A side chat asked about the selection.
  side(['s'], 'Side chat', mode: VimIn.visual),

  /// Back to Normal from Visual; a pending key let go.
  escape(['Esc'], 'Back to Normal');

  new(
    this.keys,
    this.label, {
    this.mode = VimIn.both,
    this.repeats = false,
    this.takes = false,
    this.macOnly = false,
  });

  /// The keys that do it by default on the Mac, pressed in turn.
  final List<String> keys;

  /// What Settings › Keyboard shortcuts calls it.
  final String label;

  /// Whether its keys are the Mac's alone: Control with a letter that is
  /// an app shortcut where Control is the command key (Ctrl+F finds,
  /// Ctrl+B its own), where it has no default key.
  final bool macOnly;

  /// The keys that do it by default here ([defaultsWith] the command key
  /// now).
  List<String> get defaults => defaultsWith(commandKey);

  /// The keys that do it by default where [command] is the command key:
  /// [keys], or none for a [macOnly] action where it is Control.
  List<String> defaultsWith(CommandKey command) =>
      macOnly && command == CommandKey.control ? const [] : keys;

  /// The modes it works in.
  final VimIn mode;

  /// Whether a held key does it again.
  final bool repeats;

  /// Whether it reads the key after its own as a character.
  final bool takes;

  /// Whether it works in Visual ([visual]) or Normal.
  bool worksIn({required bool visual}) =>
      mode == VimIn.both || (mode == VimIn.visual) == visual;

  /// Whether it works in a mode [other] works in too, so the two can't
  /// share keys.
  bool meets(VimAction other) =>
      mode == VimIn.both || other.mode == VimIn.both || mode == other.mode;
}

/// The chat's keys that come with the Vim keys, outside the transcript's
/// mode, each by name with the key that is it by default: one key each,
/// and never a character, since both are pressed in the message box.
enum VimChatKey {
  /// Normal mode, from the message box or the transcript.
  enter('Esc', 'Start in Normal mode'),

  /// The chat's turn stopped (in the mode too, which passes it on).
  stop('Ctrl+C', 'Stop the turn');

  new(this.key, this.label);

  /// Its key by default.
  final String key;

  /// What Settings › Keyboard shortcuts calls it.
  final String label;
}
