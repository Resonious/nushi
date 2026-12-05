part of 'transcript_vim.dart';

/// What a key read through the bindings does ([VimReader]): waiting for
/// more, nothing, or an action, by the mode.
extension _Run on TranscriptVim {
  /// [t] pressed, read with [table]. A count started while a question
  /// card waits for its answer says to click the question: its keys
  /// aren't the transcript's.
  void _read(VimKeyTable table, VimToken t) {
    final started = _reader.idle;
    switch (_reader.read(table, t, visual: _visual)) {
      case VimWaits():
        if (started && _reader.counting && _questionWaits) {
          return _flash(VimHint.question);
        }
        _changed();
      case VimUnknown():
        _flash(VimHint.nothing);
      case VimDropped():
        _changed();
      case final VimRun r:
        _run(r);
        // The pill lets go of what was pending, whatever the action did.
        if (!started) _changed();
    }
  }

  /// [r]'s action, [VimRun.count] times where Vim counts it: motions but
  /// `0`, `^`, `gg`, `G`, `M`, the half views, the scrolls and the folds;
  /// `$` and `yy` as lines, `H` and `L` as lines in, and the views and `n`
  /// `N` as many. A landing on a find's match still due is let go.
  void _run(VimRun r) {
    final n = r.count ?? 1;
    _seek.drop();
    switch (r.action) {
      case VimAction.left:
        _go(left, count: n);
      case VimAction.right:
        _go(right, count: n);
      case VimAction.down:
        _line(down: true, count: n);
      case VimAction.up:
        _line(down: false, count: n);
      case VimAction.word:
        _go(wordForward, count: n);
      case VimAction.wordBack:
        _go(wordBack, count: n);
      case VimAction.wordEnd:
        _go(wordEnd, count: n);
      case VimAction.bigWord:
        _go(bigWordForward, count: n);
      case VimAction.bigWordBack:
        _go(bigWordBack, count: n);
      case VimAction.bigWordEnd:
        _go(bigWordEnd, count: n);
      case VimAction.wordEndBack:
        _go(wordEndBack, count: n);
      case VimAction.bigWordEndBack:
        _go(bigWordEndBack, count: n);
      case VimAction.lineStart:
        _go(lineStart, bell: false);
      case VimAction.firstNonBlank:
        _go(firstNonBlank, bell: false);
      case VimAction.lineEnd:
        _go((t, s) => lineEnd(t, linesDown(t, s, n - 1)), bell: false);
      case VimAction.blockStart:
        _go(blockStart, count: n);
      case VimAction.blockEnd:
        _go(blockEnd, count: n);
      case VimAction.first:
        _go(first, bell: false);
      case VimAction.last:
        _go(last, bottom: true, bell: false);
      case VimAction.halfDown || VimAction.halfUp:
        _page(down: r.action == VimAction.halfDown);
      case VimAction.pageDown || VimAction.pageUp:
        _page(down: r.action == VimAction.pageDown, whole: true, count: n);
      case VimAction.viewTop:
        _viewLine(ViewLine.top, count: n);
      case VimAction.viewMiddle:
        _viewLine(ViewLine.middle);
      case VimAction.viewBottom:
        _viewLine(ViewLine.bottom, count: n);
      case VimAction.scrollMiddle:
        _scrollTo(ViewLine.middle);
      case VimAction.scrollTop:
        _scrollTo(ViewLine.top);
      case VimAction.scrollBottom:
        _scrollTo(ViewLine.bottom);
      case VimAction.foldOpen:
        _fold(FoldKey.open);
      case VimAction.foldClose:
        _fold(FoldKey.close);
      case VimAction.foldToggle:
        _fold(FoldKey.toggle);
      case VimAction.search:
        _openSearch();
      case VimAction.searchNext || VimAction.searchBack:
        _searchStep(r.action == VimAction.searchNext ? 1 : -1, count: n);
      case VimAction.searchWord:
        _searchWord();
      case VimAction.findForward ||
          VimAction.findBack ||
          VimAction.tillForward ||
          VimAction.tillBack:
        final a = r.action;
        _find((
          char: r.char ?? '',
          forward: a == VimAction.findForward || a == VimAction.tillForward,
          till: a == VimAction.tillForward || a == VimAction.tillBack,
        ), count: n);
      case VimAction.findAgain || VimAction.findAgainBack:
        final last = _lastFind;
        if (last == null) return _flash(VimHint.nothing);
        _find(
          r.action == VimAction.findAgain ? last : reversed(last),
          count: n,
          again: true,
        );
      case VimAction.visual:
        _toVisual(VimMode.visual);
      case VimAction.visualLine:
        _toVisual(VimMode.visualLine);
      case VimAction.swap:
        _swap();
      case VimAction.inner || VimAction.around:
        _object(r.char ?? '', inner: r.action == VimAction.inner);
      case VimAction.insert ||
          VimAction.append ||
          VimAction.appendAtEnd ||
          VimAction.insertAtStart:
        leave(toBox: true);
      case VimAction.escape:
        _visual ? _toNormal() : _flash(VimHint.nothing);
      case VimAction.yank:
        _yank();
      case VimAction.yankLine || VimAction.yankLineShort:
        _yankLines(n);
      case VimAction.reply:
        _reply();
      case VimAction.side:
        _side();
    }
  }
}
