import 'dart:async';
import 'dart:math' show max;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:markdown_view/markdown_view.dart' show TextMark;
import 'package:nushi/app_log.dart';
import 'package:nushi/chats/chat.dart';
import 'package:nushi/controls/menu.dart' show openMenus;
import 'package:nushi/controls/toast.dart';
import 'package:nushi/gen/nushi/v1/nushi.pb.dart' show ItemKind;
import 'package:nushi/keys/vim_bindings.dart';
import 'package:nushi/keys/vim_key_names.dart' show vimKeysText;
import 'package:nushi/motion/bottom_follower.dart';
import 'package:nushi/settings/settings.dart'
    show copySelectionAs, vimBindings, vimKeys, vimKeysOn;
import 'package:nushi/transcript/copy_selection.dart' show CopyForm;
import 'package:nushi/transcript/vim/transcript_cursor.dart';
import 'package:nushi/transcript/vim/transcript_flat.dart';
import 'package:nushi/transcript/vim/transcript_folds.dart';
import 'package:nushi/transcript/vim/transcript_line_finds.dart';
import 'package:nushi/transcript/vim/transcript_motions.dart';
import 'package:nushi/transcript/vim/transcript_screen_motions.dart';
import 'package:nushi/transcript/vim/transcript_search_spots.dart';
import 'package:nushi/transcript/vim/transcript_text.dart';
import 'package:nushi/transcript/vim/transcript_text_objects.dart';
import 'package:nushi/transcript/vim/transcript_vim_actions.dart';
import 'package:nushi/transcript/vim/transcript_vim_edges.dart';
import 'package:nushi/transcript/vim/transcript_vim_keys.dart';
import 'package:nushi/transcript/vim/transcript_vim_places.dart';
import 'package:nushi/transcript/vim/transcript_vim_table.dart';

part 'transcript_vim_acts.dart';
part 'transcript_vim_check.dart';
part 'transcript_vim_folds.dart';
part 'transcript_vim_hints.dart';
part 'transcript_vim_moves.dart';
part 'transcript_vim_prefs.dart';
part 'transcript_vim_run.dart';
part 'transcript_vim_screen.dart';
part 'transcript_vim_search.dart';

/// The transcript's Vim keys' modes: [off] (the setting off, or on and
/// not entered), [normal] (a cursor, nothing selected), [visual] (the
/// characters from the anchor to the cursor) and [visualLine] (their
/// whole logical lines).
enum VimMode { off, normal, visual, visualLine }

/// The transcript as a press reads it: its column, the keys of the
/// entries laid out in it and how many of its children come before them
/// (the Earlier messages header).
typedef VimLayout = ({RenderBox column, List<String> keys, int skip});

/// Where the mode's lines go (ADR 0038): the app's log, or a test's own.
@visibleForTesting
AppLog? vimLogTo;

/// A chat's transcript cursor, kept for the session as its mode is left.
final _kept = Expando<TranscriptCursor>('transcript cursor');

/// The mode of the transcript showing each chat, for its box's Esc.
final _shown = Expando<TranscriptVim>('transcript Vim keys');

/// The transcript's Vim keys (the `vimKeys` setting): a cursor moved by
/// keys, and Visual mode selecting from an anchor to it through
/// Flutter's own selection. [enter] starts it in Normal; `i`, `a`, `A`
/// and `I` leave to the box; focus leaving the transcript ends it. Keys
/// reach it through the transcript's focus ([key]); a press walks the
/// cursor's entry and its neighbours only. While Visual is on, each
/// frame checks the selection still shows what the model holds (text
/// streaming into it, a layout shift above) and sends it again if not.
class TranscriptVim extends ChangeNotifier {
  new(this.chat, {required this.layout, required this.follower}) {
    _shown[chat] = this;
  }

  /// The mode of the transcript showing [chat], if one does.
  static TranscriptVim? of(ChatState chat) => _shown[chat];

  final ChatState chat;

  /// The transcript as laid out now; null while the mode can't start (a
  /// kept place being put back, the list unseen).
  final VimLayout? Function() layout;
  final BottomFollower follower;

  /// A context directly under the transcript's `SelectionArea`, where
  /// the selection is sent ([rootDelegate]).
  BuildContext? area;

  FocusNode? _focus;
  VimSelection? _selection;

  /// Takes [focus], the transcript's, which the mode owns: focus moving
  /// anywhere else ends it, but to the Reply box opened on its selection;
  /// and [selection], which `y`, `r` and `s` act on.
  void attach({required FocusNode focus, required VimSelection selection}) {
    _focus = focus;
    _selection = selection;
  }

  /// Whether `r` can open a Reply box here.
  bool get canReply => _selection?.canReply ?? false;

  /// Whether `s` can ask a side chat here.
  bool get canSide => _selection?.canSide ?? false;

  final _on = ValueNotifier<bool>(false);

  /// Whether the mode is on (any but [VimMode.off]), as the scroll
  /// physics and the pacing hold read it.
  ValueListenable<bool> get on => _on;

  VimMode _mode = VimMode.off;
  VimMode get mode => _mode;

  TranscriptCursor? _cursor;
  TranscriptCursor? _anchor;

  /// Where the cursor stands; null while off.
  TranscriptCursor? get cursor => _cursor;

  /// Where Visual mode's selection started; null outside it.
  TranscriptCursor? get anchor => _anchor;

  VimHint? _hint;
  Timer? _hintTimer;

  /// What the pill flashes now, if anything.
  VimHint? get hint => _hint;

  /// A pointer is down on the transcript: the frame check waits for it.
  bool pressing = false;

  final _reader = VimReader(); // a count, a first key, `f`'s character
  LineFind? _lastFind; // what `;` and `,` repeat
  final _seek = _Search(); // `/`, `n`, `N` and `*`
  double? _x; // the column `j`, `k`, ⌃D and ⌃U keep
  SentSelection? _sent; // what was last sent to the selection
  bool _watching = false; // a frame check is due
  bool _gone = false;
  int _resent = 0; // selections sent again by the frame check, for the log
  bool _badRoot = false; // the root delegate's type was logged as wrong
  final _paint = ValueNotifier<int>(0);
  late final Listenable _paints = Listenable.merge([this, _paint]);

  /// When the cursor's painter draws again: the mode changing, and its
  /// character moving under it (a layout shift, a code block's sideways
  /// scroll) as the frame check or [scrolled] finds it.
  Listenable get paints => _paints;

  AppLog get _log => vimLogTo ?? appLog;

  bool get _visual => _mode == VimMode.visual || _mode == VimMode.visualLine;

  /// Starts Normal mode, with the transcript's focus: the cursor kept
  /// for this chat if it shows, else the newest entry's first character
  /// if it shows, else the first character of the topmost line wholly in
  /// view. Nothing to stand on (an empty transcript, a kept place being
  /// put back) shows a toast and leaves it off. Whether it started.
  bool enter() {
    if (!vimKeysOn || _gone) return false;
    if (_mode != VimMode.off) {
      _focus?.requestFocus();
      return true;
    }
    final w = _walk();
    final l = layout();
    final start = w == null || l == null
        ? null
        : startSpot(w, viewOf(l.column), kept: _kept[chat]?.spotIn(w));
    if (w == null || start == null) {
      _say('Nothing to select yet');
      return false;
    }
    if (_root() case final root?) clearSpots(root);
    follower.hold();
    _cursor = TranscriptCursor.at(w, start);
    _anchor = null;
    _x = null;
    _mode = VimMode.normal;
    _resent = 0;
    _on.value = true;
    _log.info('transcript Vim keys on');
    FocusManager.instance.addListener(_focusMoved);
    _follow(on: true);
    _focus?.requestFocus();
    notifyListeners();
    return true;
  }

  /// Ends the mode: the selection goes, the cursor is kept for the chat.
  /// With [toBox], the chat's box takes the focus.
  void leave({bool toBox = false}) => _end(toBox: toBox, clear: true);

  /// Ends the mode; with [clear], Visual mode's selection goes with it.
  void _end({required bool toBox, required bool clear}) {
    if (_mode == VimMode.off) return;
    if (_visual && clear) _clear();
    _kept[chat] = _cursor;
    _mode = VimMode.off;
    _cursor = _anchor = null;
    _reader.clear();
    _stopSearch();
    _on.value = false;
    _log.info('transcript Vim keys off', {'resent': '$_resent'});
    FocusManager.instance.removeListener(_focusMoved);
    _follow(on: false);
    if (toBox) chat.draft.focusBox?.call();
    notifyListeners();
  }

  /// A key the transcript's focus got. Off, the enter key (Esc) with the
  /// setting on enters; on, every key is the mode's but those
  /// [vimTokenOf] passes on, read through the bindings ([vimKeyTable]);
  /// all pass while a menu is open.
  KeyEventResult key(KeyEvent e) {
    if (_mode == VimMode.off) {
      if (!vimKeysOn ||
          e is! KeyDownEvent ||
          !vimEnterKey.accepts(e, HardwareKeyboard.instance)) {
        return KeyEventResult.ignored;
      }
      enter();
      return KeyEventResult.handled;
    }
    if (openMenus.value > 0) return KeyEventResult.ignored;
    final table = vimKeyTable;
    final t = vimTokenOf(e, table);
    // ⌘C and ⇧⌘C copy only a selection; else they pass on.
    if (t == null || (t.key == vimCopy || t.key == vimCopyOther) && !_visual) {
      return KeyEventResult.ignored;
    }
    // ⇧⌘C copies in the form the setting doesn't: fixed, as ⌘C is.
    if (t.key == vimCopyOther) {
      if (e is KeyDownEvent) _yank(other: true);
      return KeyEventResult.handled;
    }
    if (e is KeyDownEvent) {
      _read(table, t);
    } else if (e is KeyRepeatEvent) {
      if (_reader.held(table, t.key, visual: _visual) case final a?) {
        _run(VimRun(a));
      }
    }
    return KeyEventResult.handled;
  }

  /// What is pending towards an action (`3g`, `f`, `2⌃Z`), or Find's key
  /// (`/`) while its find bar has the focus, written as Settings writes
  /// keys: the pill shows it.
  String get pending {
    if (_seek.open) return vimKeysText(vimShownKeys(VimAction.search.name));
    final (:count, :keys) = _reader.pending;
    return '$count${vimKeysText(keys)}';
  }

  /// The transcript brought the chat's find's current match, [mark], into
  /// view; [marks] are all of the find's as laid out. After ⏎ in `/`'s
  /// bar, `n`, `N` or `*` the cursor goes to the match's first character.
  /// Nothing otherwise, or while off.
  void hitShown(TextMark mark, List<TextMark> marks) {
    if (_mode != VimMode.off && _seek.landing) _landOn(mark, marks);
  }

  /// A pointer went up on the transcript at [global]. A selection made
  /// by it (a drag, a double-click, a Shift+click) ends the mode, the
  /// selection kept as the mouse made it; a click without one puts the
  /// cursor on the character there, in Normal, letting go of what was
  /// pending (a count, a first key, a search's landing), as Vim's click.
  void pointerUp(Offset global) {
    pressing = false;
    if (_mode == VimMode.off) return;
    final root = _root();
    if (root == null) return;
    if (root.value.status == SelectionStatus.uncollapsed) {
      return _end(toBox: false, clear: false);
    }
    final w = _walk();
    final at = w == null ? null : spotAt(w, global);
    if (w == null || at == null) return;
    _cursor = TranscriptCursor.at(w, at);
    _anchor = null;
    _sent = null;
    _x = null;
    _mode = VimMode.normal;
    _reader.clear();
    _seek.drop();
    notifyListeners();
  }

  /// Sends Visual mode's selection: the cursor's edge first when it
  /// shows, else the anchor's.
  void _select(TranscriptWalk w) {
    final root = _root();
    final l = layout();
    final ends = _ends(w);
    if (root == null || l == null || ends == null) return;
    final (anchor, cursor) = ends;
    final view = viewOf(l.column);
    selectSpots(
      root,
      w,
      anchor: anchor,
      cursor: cursor,
      anchorFirst: !shows(w, cursor, view) && shows(w, anchor, view),
    );
    _sent = SentSelection.of(w, anchor, cursor);
    _watch();
  }

  /// The anchor's and the cursor's places in [w] as the selection's
  /// ends ([lineEnds] in Visual line).
  (Spot, Spot)? _ends(TranscriptWalk w) {
    final a = _anchor?.spotIn(w);
    final c = _cursor?.spotIn(w);
    if (a == null || c == null) return null;
    return _mode == VimMode.visualLine ? lineEnds(w, a, c) : (a, c);
  }

  /// Where the cursor is drawn, in the transcript column's coordinates;
  /// null while off or with nothing laid out. Walks the cursor's entry.
  CursorBox? cursorAt() {
    if (_mode == VimMode.off) return null;
    final l = layout();
    final w = _walk();
    final at = w == null ? null : _cursor?.spotIn(w);
    if (l == null || w == null || at == null) return null;
    return cursorBox(w, at, l.column);
  }

  /// A code block scrolled sideways: the cursor's painter draws again,
  /// its character having moved under it. Nothing while off.
  void scrolled() {
    if (_mode != VimMode.off) _paint.value++;
  }

  /// Esc in the Reply box `r` opened: back to Normal, the cursor where
  /// it was, with the transcript's focus.
  void cancelReply() {
    if (_mode == VimMode.off) return;
    _focus?.requestFocus();
    if (_visual) _toNormal();
  }

  void _clear() {
    if (_root() case final root?) clearSpots(root);
    _anchor = null;
    _sent = null;
  }

  /// Tells the mode's listeners (the cursor's painter, the pill) it
  /// changed; for its moves, acts and hints, which are extensions.
  void _changed() => notifyListeners();

  TranscriptWalk? _walk() {
    final l = layout();
    if (l == null || !l.column.attached || !l.column.hasSize) return null;
    return TranscriptWalk.column(l.column, l.keys, skip: l.skip);
  }

  /// The transcript's root selection delegate; null, and logged once,
  /// where Flutter's has another type than the mode selects through.
  SelectionContainerDelegate? _root() {
    final at = area;
    if (at == null || !at.mounted) return null;
    final root = rootDelegate(at);
    if (root == null && !_badRoot) {
      _badRoot = true;
      _log.warn(
        "the transcript's selection delegate is not one the Vim keys "
        'select through',
      );
    }
    return root;
  }

  /// Focus left the transcript for anything but the Reply box `r`
  /// opened or the find bar `/` opened: the mode ends. Not while the app isn't in front, which
  /// takes the focus away and gives it back.
  void _focusMoved() {
    final state = WidgetsBinding.instance.lifecycleState;
    if (state != null && state != AppLifecycleState.resumed) return;
    final now = FocusManager.instance.primaryFocus;
    final mine = _focus;
    if (now != null && _searchHolds(now)) return;
    if (mine != null &&
        now != null &&
        (now == mine ||
            now.ancestors.contains(mine) ||
            (_selection?.holds(now) ?? false))) {
      return;
    }
    leave();
  }

  void _settingChanged() {
    if (!vimKeysOn) leave();
  }

  @override
  void dispose() {
    _gone = true;
    if (_mode != VimMode.off) _kept[chat] = _cursor;
    // The chat's find outlives the transcript: `/`'s hold on it goes.
    _stopSearch();
    FocusManager.instance.removeListener(_focusMoved);
    _follow(on: false);
    _hintTimer?.cancel();
    if (identical(_shown[chat], this)) _shown[chat] = null;
    _on.dispose();
    _paint.dispose();
    super.dispose();
  }
}
