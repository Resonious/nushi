part of 'transcript_selection.dart';

/// The transcript's selection as the Vim keys' `y`, `r` and `s` act on
/// it (VimSelection): what is selected in either form, the Reply box
/// opened on it, the side chat asked about it.
class _VimSelection implements VimSelection {
  new(this._s);

  final _TranscriptSelectionState _s;

  @override
  String get text => _s._selectedText();

  @override
  String copyText(CopyForm form) => _s._text(form);

  @override
  bool get canReply => _s.widget.onReply != null;

  @override
  bool get canSide => _s.widget.onSide != null;

  @override
  bool holds(FocusNode node) {
    final at = node.context;
    return _s._replyTo != null &&
        at != null &&
        at.findAncestorWidgetOfExactType<ReplyBox>() != null &&
        at.findAncestorStateOfType<_TranscriptSelectionState>() == _s;
  }

  @override
  void reply(String quote) => _s._openReply(quote);

  @override
  void side(String text) => _s.widget.onSide?.call(text);
}

/// What the selection does for the Vim keys' mode: its pacing hold and
/// toolbar as the mode comes and goes, the Reply box's Esc and send, and
/// a pointer's up.
extension _Vim on _TranscriptSelectionState {
  bool get _vimOn => widget.vim?.on.value ?? false;

  /// The Vim keys' mode came or went. Entering clears a mouse's
  /// selection through the root delegate, which tells nobody: its text
  /// and toolbar go here.
  void _vimChanged() {
    if (_vimOn) {
      _selected = '';
      if (_at != null && _replyTo == null) _closeToolbar();
    }
    _holdAgain();
  }

  /// Esc in the Reply box the Vim keys' `r` opened: it closes, and the
  /// mode goes back to Normal with the transcript's focus.
  void _cancelReply() {
    widget.vim?.cancelReply();
    _closeToolbar();
  }

  /// A reply handed over from the Reply box: the box takes it (and the
  /// focus); the Vim keys' mode, if on, ends.
  void _replied(Reply r) {
    widget.onReply?.call(r);
    widget.vim?.leave();
  }

  /// A pointer up in the Vim keys' mode, off the scrollbar: once the
  /// selection has taken in the press (a double-click's word comes after
  /// the pointer's up), the mode moves its cursor there or ends
  /// (TranscriptVim.pointerUp).
  void _pointerUp(PointerUpEvent e) {
    final vim = widget.vim;
    if (vim == null) return;
    if (!vim.on.value || e.localPosition.dx >= widget.width - _scrollbarEdge) {
      vim.pressing = false;
      return;
    }
    final at = e.position;
    WidgetsBinding.instance
      ..addPostFrameCallback((_) {
        scheduleMicrotask(() {
          if (mounted) vim.pointerUp(at);
        });
      })
      ..scheduleFrame();
  }
}
