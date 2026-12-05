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
  left(['h'], repeats: true),

  /// A grapheme right.
  right(['l'], repeats: true),

  /// A screen line down.
  down(['j'], repeats: true),

  /// A screen line up.
  up(['k'], repeats: true),

  /// The next word's start.
  word(['w'], repeats: true),

  /// The word's start, or the one before's.
  wordBack(['b'], repeats: true),

  /// The word's end, or the next one's.
  wordEnd(['e'], repeats: true),

  /// The next big word's start (anything but blanks).
  bigWord(['W'], repeats: true),

  /// The big word's start, or the one before's.
  bigWordBack(['B'], repeats: true),

  /// The big word's end, or the next one's.
  bigWordEnd(['E'], repeats: true),

  /// The end of the word before.
  wordEndBack(['g', 'e']),

  /// The end of the big word before.
  bigWordEndBack(['g', 'E']),

  /// The logical line's start.
  lineStart(['0']),

  /// The logical line's first character but blanks.
  firstNonBlank(['^']),

  /// The logical line's last character.
  lineEnd([r'$']),

  /// The block's start, or the one before's.
  blockStart(['{'], repeats: true),

  /// The block's end, or the next one's.
  blockEnd(['}'], repeats: true),

  /// The first character loaded.
  first(['g', 'g']),

  /// The last character.
  last(['G']),

  /// Half a view down.
  halfDown(['Ctrl+D'], repeats: true),

  /// Half a view up.
  halfUp(['Ctrl+U'], repeats: true),

  /// A view down, the Mac's key ([macOnly]); PageDown too, fixed.
  pageDown(['Ctrl+F'], repeats: true, macOnly: true),

  /// A view up, the Mac's key ([macOnly]); PageUp too, fixed.
  pageUp(['Ctrl+B'], repeats: true, macOnly: true),

  /// The top line in view.
  viewTop(['H']),

  /// The middle line in view.
  viewMiddle(['M']),

  /// The bottom line in view.
  viewBottom(['L']),

  /// The cursor's line scrolled to the view's middle.
  scrollMiddle(['z', 'z']),

  /// The cursor's line scrolled to the view's top.
  scrollTop(['z', 't']),

  /// The cursor's line scrolled to the view's bottom.
  scrollBottom(['z', 'b']),

  /// The fold at the cursor opened.
  foldOpen(['z', 'o'], mode: VimIn.normal),

  /// The open fold at the cursor or around it closed, the cursor on its
  /// header.
  foldClose(['z', 'c'], mode: VimIn.normal),

  /// The fold at the cursor opened, or closed while open; Enter too,
  /// fixed.
  foldToggle(['z', 'a'], mode: VimIn.normal),

  /// The find bar, to look for text.
  search(['/']),

  /// The find's next match down.
  searchNext(['n'], repeats: true),

  /// The find's match before, up.
  searchBack(['N'], repeats: true),

  /// The word at the cursor looked for, the next match after it.
  searchWord(['*']),

  /// To a character on the line.
  findForward(['f'], takes: true),

  /// Back to a character on the line.
  findBack(['F'], takes: true),

  /// Till a character on the line.
  tillForward(['t'], takes: true),

  /// Back till a character on the line.
  tillBack(['T'], takes: true),

  /// The last find again.
  findAgain([';'], repeats: true),

  /// The last find again, the other way.
  findAgainBack([','], repeats: true),

  /// Into Visual, or out of it.
  visual(['v']),

  /// Into Visual line, or out of it.
  visualLine(['V']),

  /// The selection's ends swapped.
  swap(['o'], mode: VimIn.visual),

  /// A text object, inside (`iw`, `i(`).
  inner(['i'], mode: VimIn.visual, takes: true),

  /// A text object, around (`aw`, `a(`).
  around(['a'], mode: VimIn.visual, takes: true),

  /// Back to the message box.
  insert(['i'], mode: VimIn.normal),

  /// Back to the message box, as Vim's append.
  append(['a'], mode: VimIn.normal),

  /// Back to the message box, as Vim's append at the line's end.
  appendAtEnd(['A'], mode: VimIn.normal),

  /// Back to the message box, as Vim's insert at the line's start.
  insertAtStart(['I'], mode: VimIn.normal),

  /// The selection copied.
  yank(['y'], mode: VimIn.visual),

  /// The cursor's logical line copied.
  yankLine(['y', 'y'], mode: VimIn.normal),

  /// The cursor's logical line copied, in one key.
  yankLineShort(['Y'], mode: VimIn.normal),

  /// The Reply box on the selection.
  reply(['r'], mode: VimIn.visual),

  /// A side chat asked about the selection.
  side(['s'], mode: VimIn.visual),

  /// Back to Normal from Visual; a pending key let go.
  escape(['Esc']);

  new(
    this.keys, {
    this.mode = VimIn.both,
    this.repeats = false,
    this.takes = false,
    this.macOnly = false,
  });

  /// The keys that do it by default on the Mac, pressed in turn.
  final List<String> keys;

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
  enter('Esc'),

  /// The chat's turn stopped (in the mode too, which passes it on).
  stop('Ctrl+C');

  new(this.key);

  /// Its key by default.
  final String key;
}
