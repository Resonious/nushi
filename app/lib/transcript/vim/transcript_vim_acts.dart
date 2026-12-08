part of 'transcript_vim.dart';

/// What the transcript's selection does for the mode's `y`, `r` and `s`
/// (`TranscriptSelection`): what is selected, with its lines; the Reply
/// box opened on it; a side chat asked about it.
abstract interface class VimSelection {
  /// The selection's text with its lines (`selectionLines`): what `r`
  /// and `s` take.
  String get text;

  /// The selection's text in [form] (`selectionText`): what `y` copies.
  String copyText(CopyForm form);

  /// Whether the chat takes replies: not archived, its session there.
  bool get canReply;

  /// Whether the chat has a side chat to ask: it can fork, and takes
  /// replies.
  bool get canSide;

  /// Whether [node] is in the Reply box open on the selection: the mode
  /// keeps going while the focus is there, and only there.
  bool holds(FocusNode node);

  /// Opens the Reply box on the selection, quoting [quote], its field
  /// focused.
  void reply(String quote);

  /// Opens the chat's side chat with [text] quoted in its box.
  void side(String text);
}

/// What Visual mode's `y`, ⌘C, `r` and `s` do with the selection, and
/// Normal's `yy` with the cursor's line, each showing its effect: a
/// toast, the Reply box, the side chat.
extension _Acts on TranscriptVim {
  /// `y` and ⌘C: the selection to the clipboard in the setting's form
  /// ([copySelectionAs]), or with [other] (⇧⌘C) in the other, the
  /// "Copied" toast, then Normal with the cursor at the selection's
  /// start.
  void _yank({bool other = false}) {
    final form = copySelectionAs.value;
    final text = _selection?.copyText(other ? form.other : form) ?? '';
    if (text.isEmpty) return _flash(VimHint.nothing);
    _copy(text);
    final w = _walk();
    final a = w == null ? null : _anchor?.spotIn(w);
    final c = w == null ? null : _cursor?.spotIn(w);
    if (w != null && a != null && c != null) {
      _cursor = TranscriptCursor.at(w, spotBefore(a, c) ? a : c);
    }
    _x = null;
    _toNormal();
  }

  /// `yy` and `Y`: the cursor's logical line, and the [count] less one
  /// after it, copied as `V` `y` would, the "Copied"
  /// toast; the mode and the cursor stay. The lines are selected for the
  /// copy and let go at once, their first edge on screen.
  void _yankLines(int count) {
    final w = _walk();
    final at = w == null ? null : _spot(w);
    final root = _root();
    if (w == null || at == null || root == null) return;
    final (from, to) = lineEnds(w, at, linesDown(w, at, count - 1));
    selectSpots(root, w, anchor: from, cursor: to, anchorFirst: true);
    final text = _selection?.copyText(copySelectionAs.value) ?? '';
    clearSpots(root);
    if (text.isEmpty) return _flash(VimHint.nothing);
    _copy(text);
    _changed();
  }

  /// [text] to the clipboard, the "Copied" toast and the log's line.
  void _copy(String text) {
    unawaited(Clipboard.setData(ClipboardData(text: text)));
    _say('Copied');
    _acted('copy', text);
  }

  /// `r`: the Reply box on the selection, its field focused; the mode
  /// stays while it's open. A chat that takes no replies says so.
  void _reply() {
    final s = _selection;
    if (s == null || !s.canReply) return _say('No replies in this chat');
    final text = s.text;
    _acted('reply', text);
    s.reply(text);
  }

  /// `s`: a side chat asked about the selection, and the mode ends. A
  /// chat with none says so, and nothing else changes.
  void _side() {
    final s = _selection;
    if (s == null || !s.canSide) return _say('No side chat for this chat');
    final text = s.text;
    _acted('side', text);
    leave();
    s.side(text);
  }

  /// The app's log line for an act: what it was and how many characters
  /// it took, never the text (ADR 0038).
  void _acted(String act, String text) => _log.info(
    'transcript Vim keys acted',
    {'act': act, 'characters': '${text.length}'},
  );
}
