import 'package:markdown_view/markdown_view.dart'
    show closesFence, openingFence;
import 'package:nushi/composer/composer_inline.dart';

/// What a stretch of the composer's text is, as Markdown reads it.
enum MarkKind {
  /// Inline code: a run of backticks and the next run as long, on one
  /// line.
  code,

  /// A fenced block, from its opening fence to the closing one: both
  /// lines markers, all code.
  fence,

  /// A line of an indented code block, from its first character after the
  /// indent: all code, no markers.
  indented,

  /// `**bold**` or `__bold__`.
  bold,

  /// `*italic*` or `_italic_`.
  italic,

  /// `***both***` or `___both___`.
  boldItalic,

  /// `~~struck~~` or `~struck~`.
  strike,

  /// `[text](url)`: its open marker is the `[`, its close one `](url)`.
  link,

  /// A line starting with one to six `#` and a space: its prefix is the
  /// open marker, and the span runs to the line's end.
  heading,

  /// A line starting with `>`: its prefix (`> > ` too) is the open marker,
  /// and the span runs to the line's end.
  quote,

  /// A list item's marker (`-`, `*`, `+`, `1.`, `1)`) and the space after
  /// it: all marker, no text.
  list;

  /// Whether its markers hide while the caret is elsewhere (ADR 0160):
  /// inline constructs' do; a fence's lines and a line's prefix always
  /// show, muted, since a hidden prefix at a line's start would leave the
  /// caret's place there ambiguous.
  bool get hides => switch (this) {
    code || bold || italic || boldItalic || strike || link => true,
    fence || indented || heading || quote || list => false,
  };
}

/// One Markdown construct in a text: `start` to `end` in UTF-16 units, its
/// markers the first `open` and the last `close` of them.
typedef MarkSpan = ({MarkKind kind, int start, int end, int open, int close});

/// The Markdown constructs of [text] the composer draws, in order of start
/// (an outer one before those inside it). Only closed ones count, so typing
/// an opening marker doesn't restyle the rest of the box: inline code,
/// emphasis, strike and links each close on their line; a fence still open
/// isn't code yet, and what follows it isn't styled either, as Markdown
/// would read it as code. Code blocks are found as the transcript finds
/// them: fences in a quote or a list item too, and lines indented four
/// columns past their list item's text where no paragraph goes on. Nothing
/// in code is styled further, and a marker after a backslash is text. One
/// pass over the text, so a long paste costs little; a small reader of its
/// own because the transcript's parser (`package:markdown`) gives no
/// source offsets.
List<MarkSpan> markRuns(String text) {
  final out = <MarkSpan>[];
  final blocks = _Blocks(text, out);
  var at = 0;
  while (at <= text.length) {
    final nl = text.indexOf('\n', at);
    final end = nl < 0 ? text.length : nl;
    blocks.line(at, end);
    if (nl < 0) break;
    at = nl + 1;
  }
  blocks.done();
  out.sort((a, b) => a.start != b.start ? a.start - b.start : b.end - a.end);
  return out;
}

/// The block structure of [t] as far as the box draws it, read a line at
/// a time into [out]: quotes, list items, fences and indented code.
class _Blocks {
  new(this.t, this.out);

  final String t;
  final List<MarkSpan> out;

  String? _fence; // the open fence's run of backticks or tildes
  int _fenceStart = 0;
  int _fenceOpen = 0;
  int _fenceIndent = 0; // its list item's text column, after any quote
  int _fenceKept = 0; // what [out] held before the fence's lines
  int _item = 0; // the open list item's text column, after any quote; or 0
  bool _paragraph = false; // the line before goes on as a paragraph

  void line(int at, int end) {
    final p = _quote(at, end);
    final (columns, first) = _indent(p, end);
    if (_fence case final fence?) {
      _quoted(at, p, p);
      final from = _past(p, end, _fenceIndent);
      if (_fenceLike(from, end) && closesFence(t.substring(from, end), fence)) {
        out.add((
          kind: MarkKind.fence,
          start: _fenceStart,
          end: end,
          open: _fenceOpen,
          close: end - first,
        ));
        _fence = null;
      }
      return;
    }
    if (first >= end) {
      _quoted(at, p, end);
      _paragraph = false; // a blank line: a list item goes on past it
      return;
    }
    if (columns < _item && !_paragraph) _item = 0; // out of the item
    final base = columns >= _item ? _item : 0;
    if (columns - base >= 4 && !_paragraph) {
      _quoted(at, p, p);
      out.add((
        kind: MarkKind.indented,
        start: first,
        end: end,
        open: 0,
        close: 0,
      ));
      return;
    }
    final from = _past(p, end, base);
    if (_opening(from, end) case final fence?) {
      _quoted(at, p, p);
      _open(fence, from, end);
      return;
    }
    _quoted(at, p, end);
    final continues = _paragraph;
    _paragraph = true;
    final text = _prefixes(from, end, base, continues);
    if (text >= 0) readInline(t, text, end, out);
  }

  /// Ends the text: a fence still open styles nothing it holds.
  void done() {
    if (_fence != null) out.length = _fenceKept;
  }

  /// The fence the line from [from] (up to three spaces in) opens, if any.
  String? _opening(int from, int end) =>
      _fenceLike(from, end) ? openingFence(t.substring(from, end)) : null;

  void _open(String fence, int from, int end) {
    final (_, first) = _indent(from, end);
    _fence = fence;
    _fenceStart = first;
    _fenceOpen = end + 1 - first;
    _fenceIndent = _item;
    _fenceKept = out.length;
    _paragraph = false;
  }

  /// Where what the quote's `>`s at the line's start hold starts.
  int _quote(int from, int to) {
    var i = from;
    while (true) {
      var j = i;
      while (j < to && j - i < 3 && t.codeUnitAt(j) == _space) {
        j++;
      }
      if (j >= to || t.codeUnitAt(j) != _gt) return i;
      j++;
      if (j < to && _isBlank(t.codeUnitAt(j))) j++;
      i = j;
    }
  }

  /// A quote from [from], its `>`s up to [text], its line to [end]: just
  /// the prefix on a line of code.
  void _quoted(int from, int text, int end) {
    if (text == from) return;
    out.add((
      kind: MarkKind.quote,
      start: from,
      end: end,
      open: text - from,
      close: 0,
    ));
  }

  /// Reads a heading's `#`s or a list's marker from [i] ([base] columns
  /// into what the quote holds) into [out], and gives where the line's
  /// text starts; -1 if there's none to read: a rule, or a fence opened
  /// after a list item's marker. A numbered item other than 1 doesn't
  /// start a list where a paragraph [continues], as Markdown reads it.
  int _prefixes(int i, int to, int base, bool continues) {
    if (_rule(i, to)) {
      _paragraph = false;
      return -1;
    }
    final heading = _heading(i, to);
    if (heading >= 0) return heading;
    // A list item's marker, after any indent.
    final (columns, first) = _indent(i, to);
    var m = first;
    if (m >= to) return i;
    final c = t.codeUnitAt(m);
    if (c == _dash || c == _star || c == _plus) {
      m++;
    } else {
      while (m < to && m - first < 9 && _isDigit(t.codeUnitAt(m))) {
        m++;
      }
      if (m == first || m >= to || !_endsNumber(t.codeUnitAt(m))) return i;
      if (continues && _item == 0 && t.substring(first, m) != '1') return i;
      m++;
    }
    if (m >= to || !_isBlank(t.codeUnitAt(m))) return i;
    out.add((
      kind: MarkKind.list,
      start: first,
      end: m + 1,
      open: m + 1 - first,
      close: 0,
    ));
    // Its text's column: past the marker and one to four spaces after it
    // (one when there are more, or nothing after it).
    final (after, text) = _indent(m, to);
    final spaced = text < to && after <= 4;
    _item = base + columns + (m - first) + (spaced ? after : 1);
    if (!spaced) return m + 1;
    if (_opening(text, to) case final fence?) {
      _open(fence, text, to);
      return -1;
    }
    final inner = _heading(text, to);
    return inner >= 0 ? inner : m + 1;
  }

  /// A heading from [i]: up to three spaces, one to six `#`, then a space
  /// or the line's end. Its closing `#`s (after a space, before only
  /// spaces) are a marker too. Gives where its text starts, or -1.
  int _heading(int i, int to) {
    var j = i;
    while (j < to && j - i < 3 && t.codeUnitAt(j) == _space) {
      j++;
    }
    var hashes = 0;
    while (j + hashes < to && t.codeUnitAt(j + hashes) == _hash) {
      hashes++;
    }
    final after = j + hashes;
    if (hashes < 1 ||
        hashes > 6 ||
        after < to && !_isBlank(t.codeUnitAt(after)) && !_isCr(t, after)) {
      return -1;
    }
    final text = after < to && _isBlank(t.codeUnitAt(after))
        ? after + 1
        : after;
    var end = to;
    while (end > text && _isBlank(t.codeUnitAt(end - 1))) {
      end--;
    }
    var run = end;
    while (run > text && t.codeUnitAt(run - 1) == _hash) {
      run--;
    }
    var close = 0;
    if (run < end) {
      if (run == text) {
        close = to - text;
      } else if (_isBlank(t.codeUnitAt(run - 1))) {
        close = to - run + 1;
      }
    }
    out.add((
      kind: MarkKind.heading,
      start: i,
      end: to,
      open: text - i,
      close: close,
    ));
    _paragraph = false;
    return text;
  }

  /// Whether the line from [i] is a thematic break: up to three spaces,
  /// then three or more of one of `*`, `-`, `_`, with only blanks
  /// between. Not a list item, and nothing in it is read.
  bool _rule(int i, int to) {
    var j = i;
    while (j < to && j - i < 3 && t.codeUnitAt(j) == _space) {
      j++;
    }
    if (j >= to) return false;
    final c = t.codeUnitAt(j);
    if (c != _star && c != _dash && c != _under) return false;
    var count = 0;
    for (; j < to; j++) {
      final d = t.codeUnitAt(j);
      if (d == c) {
        count++;
      } else if (!_isBlank(d) && !_isCr(t, j)) {
        return false;
      }
    }
    return count >= 3;
  }

  /// The columns of blanks from [from], a tab to the next multiple of
  /// four, and where the first other character is.
  (int, int) _indent(int from, int to) {
    var columns = 0;
    var i = from;
    while (i < to) {
      final c = t.codeUnitAt(i);
      if (c == _space) {
        columns++;
      } else if (c == 0x09) {
        columns += 4 - columns % 4;
      } else {
        break;
      }
      i++;
    }
    return (columns, i);
  }

  /// Where [columns] columns of blanks from [from] end, or the first
  /// other character if it comes sooner.
  int _past(int from, int to, int columns) {
    var used = 0;
    var i = from;
    while (i < to && used < columns) {
      final c = t.codeUnitAt(i);
      if (c == _space) {
        used++;
      } else if (c == 0x09) {
        used += 4 - used % 4;
      } else {
        break;
      }
      i++;
    }
    return i;
  }

  /// Whether the line from [at] to [end] could be a fence: a backtick or
  /// a tilde after up to three spaces. Saves cutting out every line.
  bool _fenceLike(int at, int end) {
    var i = at;
    while (i < end && i - at < 3 && t.codeUnitAt(i) == _space) {
      i++;
    }
    if (i >= end) return false;
    final c = t.codeUnitAt(i);
    return c == _tick || c == _tilde;
  }
}

const _space = 0x20;
const _hash = 0x23;
const _closeParen = 0x29;
const _star = 0x2A;
const _plus = 0x2B;
const _dash = 0x2D;
const _gt = 0x3E;
const _under = 0x5F;
const _tick = 0x60;
const _tilde = 0x7E;

bool _isBlank(int c) => c == _space || c == 0x09;

bool _isDigit(int c) => c >= 0x30 && c <= 0x39;

bool _endsNumber(int c) => c == 0x2E || c == _closeParen;

/// A carriage return ending a line, as a line of a pasted CRLF text ends.
bool _isCr(String t, int i) =>
    t.codeUnitAt(i) == 0x0D &&
    (i + 1 == t.length || t.codeUnitAt(i + 1) == 0x0A);
