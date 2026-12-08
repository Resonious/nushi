import 'package:markdown_view/markdown_view.dart'
    show closesFence, openingFence;
import 'package:nushi/composer/composer_inline.dart';

/// What a stretch of the composer's text is, as Markdown reads it.
enum MarkKind {
  /// Inline code: a run of backticks and the next run as long, on one
  /// line.
  code,

  /// A fenced block, from its opening fence's line to its closing one.
  fence,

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
    fence || heading || quote || list => false,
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
/// would read it as code. Nothing in code is styled further, and a marker
/// after a backslash is text. One pass over the text, so a long paste
/// costs little; a small reader of its own because the transcript's parser
/// (`package:markdown`) gives no source offsets.
List<MarkSpan> markRuns(String text) {
  final out = <MarkSpan>[];
  String? fence;
  var fenceStart = 0;
  var fenceOpen = 0;
  var at = 0;
  while (at <= text.length) {
    final nl = text.indexOf('\n', at);
    final end = nl < 0 ? text.length : nl;
    if (fence != null) {
      if (_fenceLike(text, at, end) &&
          closesFence(text.substring(at, end), fence)) {
        out.add((
          kind: MarkKind.fence,
          start: fenceStart,
          end: end,
          open: fenceOpen,
          close: end - at,
        ));
        fence = null;
      }
    } else {
      fence = _fenceLike(text, at, end)
          ? openingFence(text.substring(at, end))
          : null;
      if (fence != null) {
        (fenceStart, fenceOpen) = (at, end + 1 - at);
      } else {
        readInline(text, _prefixes(text, at, end, out), end, out);
      }
    }
    if (nl < 0) break;
    at = nl + 1;
  }
  out.sort((a, b) => a.start != b.start ? a.start - b.start : b.end - a.end);
  return out;
}

/// Whether the line from [at] to [end] could be a fence: a backtick or a
/// tilde after up to three spaces. Saves cutting out every line.
bool _fenceLike(String t, int at, int end) {
  var i = at;
  while (i < end && i - at < 3 && t.codeUnitAt(i) == _space) {
    i++;
  }
  if (i >= end) return false;
  final c = t.codeUnitAt(i);
  return c == _tick || c == _tilde;
}

/// Reads the line of [t] from [from] to [to]'s prefixes into [out]: a
/// quote's `>`s, then a heading's `#`s or a list's marker. Gives where
/// the line's text starts.
int _prefixes(String t, int from, int to, List<MarkSpan> out) {
  var i = from;
  var quoted = from;
  while (true) {
    var j = i;
    while (j < to && j - i < 3 && t.codeUnitAt(j) == _space) {
      j++;
    }
    if (j >= to || t.codeUnitAt(j) != _gt) break;
    j++;
    if (j < to && _isBlank(t.codeUnitAt(j))) j++;
    i = quoted = j;
  }
  if (quoted > from) {
    out.add((
      kind: MarkKind.quote,
      start: from,
      end: to,
      open: quoted - from,
      close: 0,
    ));
  }
  // A heading: up to three spaces, one to six #, a space.
  var j = i;
  while (j < to && j - i < 3 && t.codeUnitAt(j) == _space) {
    j++;
  }
  var hashes = 0;
  while (j + hashes < to && t.codeUnitAt(j + hashes) == _hash) {
    hashes++;
  }
  if (hashes >= 1 &&
      hashes <= 6 &&
      j + hashes < to &&
      _isBlank(t.codeUnitAt(j + hashes))) {
    final text = j + hashes + 1;
    out.add((
      kind: MarkKind.heading,
      start: i,
      end: to,
      open: text - i,
      close: 0,
    ));
    return text;
  }
  // A list item's marker, after any indent.
  j = i;
  while (j < to && _isBlank(t.codeUnitAt(j))) {
    j++;
  }
  var m = j;
  if (m < to) {
    final c = t.codeUnitAt(m);
    if (c == _dash || c == _star || c == _plus) {
      m++;
    } else {
      while (m < to && m - j < 9 && _isDigit(t.codeUnitAt(m))) {
        m++;
      }
      if (m == j || m >= to || !_endsNumber(t.codeUnitAt(m))) return i;
      m++;
    }
    if (m < to && _isBlank(t.codeUnitAt(m))) {
      out.add((
        kind: MarkKind.list,
        start: j,
        end: m + 1,
        open: m + 1 - j,
        close: 0,
      ));
      return m + 1;
    }
  }
  return i;
}

const _space = 0x20;
const _hash = 0x23;
const _closeParen = 0x29;
const _star = 0x2A;
const _plus = 0x2B;
const _dash = 0x2D;
const _gt = 0x3E;
const _tick = 0x60;
const _tilde = 0x7E;

bool _isBlank(int c) => c == _space || c == 0x09;

bool _isDigit(int c) => c >= 0x30 && c <= 0x39;

bool _endsNumber(int c) => c == 0x2E || c == _closeParen;
