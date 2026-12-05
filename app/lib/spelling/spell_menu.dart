import 'dart:async';
import 'dart:math';

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:nushi/composer/composer_parts.dart';
import 'package:nushi/controls/menu.dart';
import 'package:nushi/flutter_ui.dart';
import 'package:nushi/keys/keys.dart';
import 'package:nushi/spelling/spell_check.dart';
import 'package:nushi/spelling/spell_scan.dart';
import 'package:nushi/spelling/speller.dart';

/// How many suggestions a flagged word's menu offers.
const _mostFixes = 4;

/// The keys that take a suggestion, in order.
const List<LogicalKeyboardKey> _digits = [
  LogicalKeyboardKey.digit1,
  LogicalKeyboardKey.digit2,
  LogicalKeyboardKey.digit3,
  LogicalKeyboardKey.digit4,
];

/// The keys that do nothing alone, each by its one name for left and right.
final Set<LogicalKeyboardKey> _modifiers = {
  LogicalKeyboardKey.shift,
  LogicalKeyboardKey.meta,
  LogicalKeyboardKey.alt,
  LogicalKeyboardKey.control,
};

/// What a flagged word's menu does: it opens above the word, on a click, or
/// on ⌘;, which goes to the next flagged word, and the focus stays in the box
/// the whole time, so typing simply goes on. ↑ and ↓ move through its rows,
/// and ⏎ takes the one lit. The box's right-click offers the
/// same on a flagged word, beside Cut, Copy and Paste.
class SpellMenu extends ChangeNotifier {
  new(this.spell);

  final SpellCheck spell;
  final MenuController controller = MenuController();

  /// The word the menu is for, and where it is in the [SpellArea].
  SpellWord? word;
  Rect anchor = Rect.zero;
  List<String> fixes = const [];

  /// The row ⏎ takes, among those that do something ([_picks]): the first
  /// suggestion until ↑ or ↓ moves it; -1 for none, with no suggestions.
  int _at = -1;

  final GlobalKey _area = GlobalKey();
  final _guessed = <String, List<String>>{};
  Offset? _pressedAt;
  bool _enterHeld = false;
  bool _disposed = false;

  ComposerText get _text => spell.text;

  /// The field: its focus node is attached under it.
  EditableTextState? get _field =>
      spell.focus.context?.findAncestorStateOfType<EditableTextState>();

  /// [word]'s better spellings, in its shape, at most [_mostFixes]. None if
  /// the checker can't say.
  Future<List<String>> _fixesOf(String word) async {
    if (_guessed[word] case final known?) return known;
    try {
      final guesses = await speller!.guesses(word);
      return _guessed[word] = {for (final g in guesses) inShapeOf(word, g)}
          .take(_mostFixes)
          .toList();
    } on Object {
      return const [];
    }
  }

  /// The rows of [w]'s menu that do something, in order: each one's label
  /// and what it does.
  List<(String, VoidCallback)> _picks(SpellWord w) => [
    for (final fix in fixes) (fix, () => take(w, fix)),
    ('Ignore', () => allow(w, add: false)),
    ('Add to dictionary', () => allow(w, add: true)),
  ];

  /// The menu's rows: the one lit shows ⏎, a suggestion otherwise its
  /// number.
  List<MenuEntry> get entries {
    final w = word;
    if (w == null) return const [];
    return [
      for (final (i, (label, run)) in _picks(w).indexed) ...[
        if (i == fixes.length) ...[
          if (fixes.isEmpty) const MenuEntry('No suggestions'),
          MenuEntry.divider,
        ],
        MenuEntry(
          label,
          shortcut: i == _at
              ? enterLabel
              : i < fixes.length
              ? '${i + 1}'
              : '',
          lit: i == _at,
          onPick: run,
        ),
      ],
    ];
  }

  /// ↑ or ↓: lights the row [by] on, round past either end.
  void _move(SpellWord w, int by) {
    final n = _picks(w).length;
    _at = _at < 0 ? (by > 0 ? fixes.length : n - 1) : (_at + by) % n;
    notifyListeners();
  }

  /// Selects [w] and opens its menu over it, once it's laid out with the box
  /// scrolled to it.
  Future<void> open(SpellWord w) async {
    final found = await _fixesOf(w.word);
    if (_disposed || !_text.marks.contains(w)) return;
    spell.focus.requestFocus();
    _text.selection = TextSelection(baseOffset: w.start, extentOffset: w.end);
    word = w;
    fixes = found;
    _at = found.isEmpty ? -1 : 0;
    _field?.bringIntoView(TextPosition(offset: w.end));
    WidgetsBinding.instance
      ..addPostFrameCallback((_) => _placeAt(w))
      ..ensureVisualUpdate();
  }

  void _placeAt(SpellWord w) {
    if (_disposed || word != w) return;
    final at = _rectOf(w);
    if (at == null) return;
    anchor = at;
    notifyListeners(); // the menu's anchor moves there in this frame
    WidgetsBinding.instance
      ..addPostFrameCallback((_) {
        if (!_disposed && word == w) controller.open();
      })
      ..ensureVisualUpdate();
  }

  /// [w]'s first line in the [SpellArea], within the box when the box is
  /// scrolled.
  Rect? _rectOf(SpellWord w) {
    final box = _field?.renderEditable;
    final area = _area.currentContext?.findRenderObject() as RenderBox?;
    if (box == null || area == null) return null;
    final boxes = box.getBoxesForSelection(
      TextSelection(baseOffset: w.start, extentOffset: w.end),
    );
    if (boxes.isEmpty) return null;
    final rect = boxes.first.toRect();
    final at = area.globalToLocal(box.localToGlobal(rect.topLeft));
    return Offset(at.dx, max(0, at.dy)) & rect.size;
  }

  void close() {
    word = null;
    controller.close();
  }

  /// Where the caret was when ⌘; went looking for a word, while its menu is
  /// up: the fix, Ignore, Add or Esc puts it back there, so a word fixed
  /// from the keyboard doesn't take the writer's place with it. A click on
  /// a word leaves none: the caret is then where the writer put it.
  TextSelection? _back;

  /// The caret back where ⌘; found it ([_back]), [delta] further on when
  /// the text before it grew by that much from [from]; else at [otherwise].
  void _return(int otherwise, {int from = 0, int delta = 0}) {
    final back = _back;
    _back = null;
    var at = otherwise;
    if (back != null && back.isValid) {
      at = back.end > from ? back.end + delta : back.end;
    }
    _text.selection = TextSelection.collapsed(
      offset: at.clamp(0, _text.text.length),
    );
  }

  /// Replaces [w] with [fix], unless the text moved on; ⌘Z undoes it.
  void take(SpellWord w, String fix) {
    close();
    if (!spell.fixable) return;
    final text = _text.text;
    if (w.end <= text.length && text.substring(w.start, w.end) == w.word) {
      _text.value = TextEditingValue(
        text: text.replaceRange(w.start, w.end, fix),
        selection: TextSelection.collapsed(offset: w.start + fix.length),
      );
      // A caret inside or after the word moves with the text after it.
      _return(
        w.start + fix.length,
        from: w.start,
        delta: fix.length - w.word.length,
      );
      spell.settle();
    } else {
      _back = null;
    }
    spell.focus.requestFocus();
  }

  /// Ignores [w], or with [add] adds it to the dictionary, with the caret
  /// after it, or back where ⌘; found it.
  void allow(SpellWord w, {required bool add}) {
    close();
    spell.allow(w.word, add: add);
    if (w.end <= _text.text.length) {
      _return(w.end);
    } else {
      _back = null;
    }
    spell.focus.requestFocus();
  }

  /// A key in the box while the menu is open: ↑ and ↓ light the row before
  /// or after, ⏎ takes the one lit (the first suggestion at first) and
  /// doesn't send, 1 to 4 take that suggestion, Esc closes, and anything
  /// else closes it and goes on to the box. The ⏎ that was used stays used
  /// while it's held, or its repeats would send. Whether it's used up.
  bool onKey(KeyEvent e) {
    if (_enterHeld && _isEnter(e)) {
      return _enterHeld = e is! KeyUpEvent;
    }
    final w = word;
    if (w == null || !controller.isOpen || e is KeyUpEvent) return false;
    final key = LogicalKeyboardKey.collapseSynonyms({e.logicalKey}).first;
    if (_modifiers.contains(key)) return false;
    if (key == LogicalKeyboardKey.escape) {
      close();
      if (_back != null) _return(_text.selection.end);
      return true;
    }
    // Plain Enter picks whether or not Enter starts a line in the box
    // (`isPickKey`): it neither sends nor starts one.
    if (isPickKey(e)) {
      _enterHeld = true;
      _at < 0 ? close() : _picks(w)[_at].$2();
      return true;
    }
    final n = _digits.indexOf(key);
    final plain = !cmdPressed();
    final held = HardwareKeyboard.instance;
    final bare = plain && !held.isShiftPressed && !held.isAltPressed;
    if (bare && key == LogicalKeyboardKey.arrowDown) {
      _move(w, 1);
      return true;
    }
    if (bare && key == LogicalKeyboardKey.arrowUp) {
      _move(w, -1);
      return true;
    }
    if (n >= 0 && n < fixes.length && plain) {
      take(w, fixes[n]);
      return true;
    }
    _back = null; // typed over, or ⌘; again, which keeps its own
    close();
    return false;
  }

  bool _isEnter(KeyEvent e) =>
      e.logicalKey == LogicalKeyboardKey.enter ||
      e.logicalKey == LogicalKeyboardKey.numpadEnter;

  /// ⌘;: the first flagged word after the caret, or the first of all, with
  /// the word being typed judged too.
  Future<void> next() async {
    if (!spell.fixable) return;
    // From word to word the caret to go back to stays the first's.
    final back = word != null && controller.isOpen ? _back : null;
    close();
    final sel = _text.selection;
    await spell.judgeAll();
    final all = _text.marks;
    if (_disposed || all.isEmpty) return;
    final from = sel.isValid ? sel.end : 0;
    _back = back ?? (sel.isValid ? sel : null);
    await open(all.firstWhere((w) => w.start >= from, orElse: () => all.first));
  }

  /// A press in the box. The suggestions of a right-click are fetched now, so
  /// its menu has them when it shows.
  void pressed(PointerDownEvent e) {
    _pressedAt = e.position;
    _back = null; // the caret goes where the pointer puts it
    if (e.buttons != kSecondaryButton) return;
    if (_flaggedAt(e.position) case final w?) unawaited(_fixesOf(w.word));
  }

  /// A click in the box, after it put the caret there.
  void tapped() {
    final at = _pressedAt;
    if (!spell.fixable || at == null || !_text.selection.isCollapsed) return;
    if (_flaggedAt(at) case final w?) unawaited(open(w));
  }

  /// The flagged word drawn at [global], not just the nearest place to it as
  /// the caret goes: a click past a line's end isn't on its last word.
  SpellWord? _flaggedAt(Offset global) {
    final box = _field?.renderEditable;
    if (box == null) return null;
    final at = box.globalToLocal(global);
    for (final w in _text.marks) {
      final boxes = box.getBoxesForSelection(
        TextSelection(baseOffset: w.start, extentOffset: w.end),
      );
      if (boxes.any((b) => b.toRect().inflate(2).contains(at))) return w;
    }
    return null;
  }

  /// The box's right-click menu: as ever, but with [EditableTextState]
  /// [field]'s selection on a flagged word (a right-click selects the word
  /// under it), which gets its suggestions on top.
  Widget toolbar(BuildContext context, EditableTextState field) {
    final sel = field.textEditingValue.selection;
    final w = _text.marks
        .where((m) => m.start <= sel.start && sel.end <= m.end)
        .firstOrNull;
    if (w == null || !spell.fixable) {
      return AdaptiveTextSelectionToolbar.editableText(
        editableTextState: field,
      );
    }
    ContextMenuButtonItem item(String label, VoidCallback run) =>
        ContextMenuButtonItem(
          label: label,
          onPressed: () {
            field.hideToolbar();
            run();
          },
        );
    return FutureBuilder(
      future: _fixesOf(w.word),
      initialData: _guessed[w.word] ?? const <String>[],
      builder: (context, found) => AdaptiveTextSelectionToolbar.buttonItems(
        anchors: field.contextMenuAnchors,
        buttonItems: [
          for (final fix in found.data ?? const <String>[])
            item(fix, () => take(w, fix)),
          item('Ignore', () => allow(w, add: false)),
          item('Add to dictionary', () => allow(w, add: true)),
          ...field.contextMenuButtonItems,
        ],
      ),
    );
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}

/// The prompt's field, [child], with what spell check's menu needs around
/// it: the presses it listens for, and the menu over the word. Only where
/// there's a speller: on the phone it's [child] alone.
class SpellArea extends StatelessWidget {
  const new(this.menu, {required this.child, super.key});

  final SpellMenu menu;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (speller == null) return child;
    return Stack(
      key: menu._area,
      clipBehavior: Clip.none,
      fit: StackFit.passthrough,
      children: [
        Listener(onPointerDown: menu.pressed, child: child),
        ListenableBuilder(
          listenable: menu,
          builder: (context, _) => Positioned.fromRect(
            rect: menu.anchor,
            child: Menu(
              controller: menu.controller,
              entries: menu.entries,
              above: true,
              filter: false,
              keepFocus: true,
              builder: (context, _) => const SizedBox.expand(),
            ),
          ),
        ),
      ],
    );
  }
}
