import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:nushi/app_log.dart';
import 'package:nushi/bottom_follower.dart';
import 'package:nushi/chat.dart';
import 'package:nushi/gen/nushi/v1/nushi.pb.dart' show ItemKind;
import 'package:nushi/menu.dart' show openMenus;
import 'package:nushi/settings.dart' show vimKeys;
import 'package:nushi/toast.dart';
import 'package:nushi/transcript_cursor.dart';
import 'package:nushi/transcript_flat.dart';
import 'package:nushi/transcript_motions.dart';
import 'package:nushi/transcript_screen_motions.dart';
import 'package:nushi/transcript_text.dart';
import 'package:nushi/transcript_vim_edges.dart';
import 'package:nushi/transcript_vim_keys.dart';
import 'package:nushi/transcript_vim_places.dart';

part 'transcript_vim_acts.dart';
part 'transcript_vim_check.dart';
part 'transcript_vim_moves.dart';

/// The transcript's Vim keys' modes: [off] (the setting off, or on and
/// not entered), [normal] (a cursor, nothing selected), [visual] (the
/// characters from the anchor to the cursor) and [visualLine] (their
/// whole logical lines).
enum VimMode { off, normal, visual, visualLine }

/// What the mode's pill flashes for a press that did nothing.
enum VimHint {
  /// A key with no meaning, or Esc in Normal.
  write('i to write'),

  /// A digit.
  noCounts('No counts'),

  /// A digit while a question card waits for its answer: its keys are
  /// not the transcript's.
  question('Click the question to answer'),

  /// A motion that couldn't move: the pill's key hints flash.
  edge(null);

  new(this.text);

  /// The words shown, or null to flash the key hints.
  final String? text;
}

/// The transcript as a press reads it: its column, the keys of the
/// entries laid out in it and how many of its children come before them
/// (the Earlier messages header).
typedef VimLayout = ({RenderBox column, List<String> keys, int skip});

/// Where the mode's lines go (ADR 0038): the app's log, or a test's own.
@visibleForTesting
AppLog? vimLogTo;

/// How long a hint flashes.
// design: how long a state shows, not motion
const _hintFor = Duration(milliseconds: 1200);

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

  /// Whether the setting is on here (desktop only).
  static bool get enabled => !kIsWeb && vimKeys.value;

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

  VimKey? _pending; // `g`, or `i` and `a` in Visual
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
    if (!enabled || _gone) return false;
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
    vimKeys.addListener(_settingChanged);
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
    _pending = null;
    _on.value = false;
    _log.info('transcript Vim keys off', {'resent': '$_resent'});
    FocusManager.instance.removeListener(_focusMoved);
    vimKeys.removeListener(_settingChanged);
    if (toBox) chat.draft.focusBox?.call();
    notifyListeners();
  }

  /// A key the transcript's focus got. Off, Esc with the setting on
  /// enters; on, every key is the mode's but those [vimKeyOf] passes on,
  /// and all pass while a menu is open.
  KeyEventResult key(KeyEvent e) {
    if (_mode == VimMode.off) {
      if (!enabled ||
          e is! KeyDownEvent ||
          e.logicalKey != LogicalKeyboardKey.escape ||
          HardwareKeyboard.instance.logicalKeysPressed.length > 1) {
        return KeyEventResult.ignored;
      }
      enter();
      return KeyEventResult.handled;
    }
    if (openMenus.value > 0) return KeyEventResult.ignored;
    final k = vimKeyOf(e);
    // ⌘C copies only a selection; else it passes on.
    if (k == null || k == VimKey.copy && !_visual) {
      return KeyEventResult.ignored;
    }
    if (e is KeyDownEvent || e is KeyRepeatEvent && _repeats(k)) _press(k);
    return KeyEventResult.handled;
  }

  /// A pointer went up on the transcript at [global]. A selection made
  /// by it (a drag, a double-click, a Shift+click) ends the mode, the
  /// selection kept as the mouse made it; a click without one puts the
  /// cursor on the character there, in Normal.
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
  /// changed; for its moves, which are an extension.
  void _changed() => notifyListeners();

  /// A toast over the transcript saying [text], in place of one it shows.
  void _say(String text) {
    if (area case final at? when at.mounted) {
      showToast(Toasts.maybeOf(at), text, replace: true);
    }
  }

  void _flash(VimHint h) {
    _hint = h;
    _hintTimer?.cancel();
    _hintTimer = Timer(_hintFor, () {
      _hint = null;
      notifyListeners();
    });
    notifyListeners();
  }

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
  /// opened: the mode ends. Not while the app isn't in front, which
  /// takes the focus away and gives it back.
  void _focusMoved() {
    final state = WidgetsBinding.instance.lifecycleState;
    if (state != null && state != AppLifecycleState.resumed) return;
    final now = FocusManager.instance.primaryFocus;
    final mine = _focus;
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
    if (!enabled) leave();
  }

  @override
  void dispose() {
    _gone = true;
    if (_mode != VimMode.off) _kept[chat] = _cursor;
    FocusManager.instance.removeListener(_focusMoved);
    vimKeys.removeListener(_settingChanged);
    _hintTimer?.cancel();
    if (identical(_shown[chat], this)) _shown[chat] = null;
    _on.dispose();
    _paint.dispose();
    super.dispose();
  }
}
