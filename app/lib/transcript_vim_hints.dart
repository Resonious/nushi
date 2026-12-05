part of 'transcript_vim.dart';

/// What the mode's pill flashes for a press that did nothing.
enum VimHint {
  /// A count started while a question card waits for its answer: its
  /// keys are not the transcript's.
  question('Click the question to answer'),

  /// Anything else: a key with no meaning, Esc in Normal, a motion that
  /// couldn't move. The pill turns amber without words, as Vim's bell:
  /// people who turn the setting on know its keys.
  nothing(null);

  new(this.text);

  /// The words shown beside the mode's name, if any.
  final String? text;
}

/// How long a hint flashes.
// design: how long a state shows, not motion
const _hintFor = Duration(milliseconds: 1200);

/// What the mode says: a hint flashing in its pill, and a toast.
extension _Hints on TranscriptVim {
  /// A toast over the transcript saying [text], in place of one it shows.
  void _say(String text) {
    if (area case final at? when at.mounted) {
      showToast(Toasts.maybeOf(at), text, replace: true);
    }
  }

  /// [h] in the pill for a moment, in place of one flashing.
  void _flash(VimHint h) {
    _hint = h;
    _hintTimer?.cancel();
    _hintTimer = Timer(_hintFor, () {
      _hint = null;
      _changed();
    });
    _changed();
  }

  /// Whether a question card waits for its answer: the newest prompt
  /// still waiting is a question. Looked for from the newest item back,
  /// only while the chat waits on the user, so the look stops near the
  /// end, at that prompt.
  bool get _questionWaits {
    if (!chat.waiting) return false;
    final newest = chat.items.reversed.followedBy(chat.asksBefore.reversed);
    for (final it in newest) {
      if (it.status != 'pending') continue;
      if (it.kind == ItemKind.ITEM_KIND_QUESTION) return true;
      if (it.kind == ItemKind.ITEM_KIND_PERMISSION) return false;
    }
    return false;
  }
}
