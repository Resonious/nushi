import 'package:flutter/foundation.dart';
import 'package:nushi/chats/chat.dart';
import 'package:nushi/composer/held_marks.dart';
import 'package:nushi/controls/caret_in_view.dart';
import 'package:nushi/flutter_ui.dart';
import 'package:nushi/keys/composing.dart';
import 'package:nushi/spelling/spell_check.dart';
import 'package:nushi/spelling/spell_menu.dart';

/// The chat a view is in, for its boxes' spell check: the agent's latest
/// words count as known there ([SpellCheck.chat]). Set around a chat's
/// tabs (its transcript, Changes and pull request) and a side chat's
/// transcript; a dialog, on a route of its own, gets it from the box that
/// opened it (`SpellChat(SpellChat.of(context), …)`).
class SpellChat extends InheritedWidget {
  const new(this.chat, {required super.child, super.key});

  final ChatState? chat;

  /// The chat [context] is in, if any. Read once, as a box's spell check
  /// starts: a box doesn't change chats.
  static ChatState? of(BuildContext context) =>
      context.getInheritedWidgetOfExactType<SpellChat>()?.chat;

  @override
  bool updateShouldNotify(SpellChat old) => old.chat != chat;
}

/// The signature of [SpellField.builder]: the box's text field, on the
/// [focus] it's given, with `onTap: menu.tapped` and
/// `contextMenuBuilder: menu.toolbar`.
typedef SpellFieldBuilder = Widget Function(
  BuildContext context,
  FocusNode focus,
  SpellMenu menu,
);

/// A box's text field with spell check (ADR 0083), for any box where prose
/// is written: the composer, a comment, a reply. It runs a [SpellCheck] on
/// [text] for as long as it's there, puts the menu of a flagged word over
/// the field ([SpellArea]), takes the menu's keys before the box's own (so
/// ⏎ or ⌘⏎ in the open menu picks and never sends or posts, and Esc closes
/// it, not the box), keeps an input method's keys from both while it
/// composes ([ComposingKeys]: ⏎ commits there, it never sends), and builds
/// the field again as the marks change. The
/// box's own keys go in a `Focus` around this, never inside [builder].
/// The chat whose words are known is [chat], or else the [SpellChat] it's
/// in; none in a view of no chat.
class SpellField extends StatefulWidget {
  const new(
    this.text, {
    required this.builder,
    super.key,
    this.focus,
    this.chat,
    this.locked,
  });

  final ComposerText text;

  /// The field's focus node; null, this makes its own.
  final FocusNode? focus;
  final ChatState? chat;

  /// While true, nothing is fixed ([SpellCheck.locked]).
  final ValueListenable<bool>? locked;
  final SpellFieldBuilder builder;

  @override
  State<SpellField> createState() => _SpellFieldState();
}

class _SpellFieldState extends State<SpellField> {
  FocusNode? _own;
  SpellCheck? _spell;

  FocusNode get _focus => widget.focus ?? (_own ??= FocusNode());

  SpellCheck _start() => SpellCheck(
    widget.text,
    _focus,
    chat: widget.chat ?? SpellChat.of(context),
    locked: widget.locked,
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _spell ??= _start();
  }

  @override
  void didUpdateWidget(SpellField old) {
    super.didUpdateWidget(old);
    if (old.text != widget.text ||
        old.focus != widget.focus ||
        old.chat != widget.chat ||
        old.locked != widget.locked) {
      _spell!.dispose();
      _spell = _start();
    }
  }

  @override
  void dispose() {
    _spell!.dispose();
    _own?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final spell = _spell!;
    return SpellArea(
      spell.menu,
      child: Focus(
        skipTraversal: true,
        onKeyEvent: (_, e) => spell.menu.onKey(e)
            ? KeyEventResult.handled
            : KeyEventResult.ignored,
        // An input method's keys, while it composes, are its own: not the
        // menu's, the box's or anything's around it.
        child: ComposingKeys(
          child: CaretInView(
            controller: widget.text, // a line ⇧⏎ starts, a fix
            child: ListenableBuilder(
              listenable: spell, // marks that came without typing
              builder: (context, _) => HeldMarks(
                widget.text,
                child: widget.builder(context, _focus, spell.menu),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
