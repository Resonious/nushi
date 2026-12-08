import 'package:markdown_view/markdown_view.dart'
    show closesFence, openingFence;

/// What a stretch of the composer's text is, as Markdown reads it.
enum MarkKind {
  /// Inline code: a closed pair of single backticks on one line.
  code,

  /// A fenced block, from its opening fence's line to its closing one.
  fence,

  /// `**bold**` or `__bold__`.
  bold,

  /// `*italic*` or `_italic_`.
  italic,

  /// `***both***` or `___both___`.
  boldItalic,

  /// `~~struck~~`.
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
        _Line(text, at, end, out).read();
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

/// A stretch of a line no other construct reads into: code, or a link.
typedef _Region = ({int start, int end});

/// One line outside a fence, from [from] to [to], read into [out].
class _Line {
  new(this.t, this.from, this.to, this.out);

  final String t;
  final int from;
  final int to;
  final List<MarkSpan> out;

  void read() {
    final content = _prefixes();
    if (!_inline(content)) return;
    final code = _code(content);
    final links = _links(content, code);
    // A link's text is a scope of its own: emphasis doesn't cross into or
    // out of it.
    var k = 0;
    for (final l in links) {
      while (k < code.length && code[k].start < l.text) {
        k++;
      }
      final inside = <_Region>[];
      for (var j = k; j < code.length && code[j].start < l.textEnd; j++) {
        inside.add(code[j]);
      }
      _emphasis(l.text, l.textEnd, inside);
    }
    _emphasis(content, to, _merged(code, links));
  }

  /// Reads a quote's `>`s, then a heading's `#`s or a list's marker, and
  /// gives where the line's text starts.
  int _prefixes() {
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

  /// Inline code from [at]: a single backtick, its text, a single backtick,
  /// as `codeRuns` always read it. A backslash makes an opening one text;
  /// in code a backslash is text, so it can't keep a closing one open.
  List<_Region> _code(int at) {
    final found = <_Region>[];
    var i = at;
    while (i < to) {
      final c = t.codeUnitAt(i);
      if (c == _backslash) {
        i += i + 1 < to && _isPunct(t.codeUnitAt(i + 1)) ? 2 : 1;
        continue;
      }
      if (c != _tick) {
        i++;
        continue;
      }
      final run = _runEnd(i, _tick);
      if (run - i != 1) {
        i = run;
        continue;
      }
      var k = run;
      while (k < to && t.codeUnitAt(k) != _tick) {
        k++;
      }
      if (k >= to) break; // no backtick left on the line
      final closing = _runEnd(k, _tick);
      if (closing - k == 1) {
        out.add((kind: MarkKind.code, start: i, end: k + 1, open: 1, close: 1));
        found.add((start: i, end: k + 1));
      }
      i = closing;
    }
    return found;
  }

  /// `[text](url)` links from [at], outside [code]: no bracket inside the
  /// text, the URL up to the first `)`, and no code starting in the URL.
  List<_Link> _links(int at, List<_Region> code) {
    final found = <_Link>[];
    var k = 0;
    var open = -1;
    var paren = -2; // the next `)` at or after where it was last looked for
    var i = at;
    while (i < to) {
      if (k < code.length && i >= code[k].start) {
        i = code[k].end;
        k++;
        continue;
      }
      final c = t.codeUnitAt(i);
      if (c == _backslash) {
        i += i + 1 < to && _isPunct(t.codeUnitAt(i + 1)) ? 2 : 1;
        continue;
      }
      if (c == _openBracket) {
        open = i;
      } else if (c == _closeBracket && open >= 0) {
        if (i + 1 < to && t.codeUnitAt(i + 1) == _openParen) {
          if (paren != -1 && paren < i + 2) {
            paren = i + 2;
            while (paren < to && t.codeUnitAt(paren) != _closeParen) {
              paren++;
            }
            if (paren >= to) paren = -1;
          }
          if (paren > i + 2 && (k >= code.length || code[k].start > paren)) {
            final l = (start: open, text: open + 1, textEnd: i, end: paren + 1);
            found.add(l);
            out.add((
              kind: MarkKind.link,
              start: l.start,
              end: l.end,
              open: 1,
              close: l.end - i,
            ));
            i = l.end;
            open = -1;
            continue;
          }
        }
        open = -1;
      }
      i++;
    }
    return found;
  }

  /// Emphasis and strike from [at] to [end], stepping over [skip] (in
  /// order): CommonMark's delimiter runs, flanking rules and nesting, an
  /// opener matching only a closer of its own character and length.
  void _emphasis(int at, int end, List<_Region> skip) {
    final pos = <int>[];
    final keys = <int>[];
    final count = List.filled(12, 0);
    var k = 0;
    var i = at;
    while (i < end) {
      if (k < skip.length && i >= skip[k].start) {
        i = skip[k].end;
        k++;
        continue;
      }
      final c = t.codeUnitAt(i);
      if (c == _backslash) {
        i += i + 1 < end && _isPunct(t.codeUnitAt(i + 1)) ? 2 : 1;
        continue;
      }
      final which = c == _star ? 0 : (c == _under ? 1 : (c == _tilde ? 2 : -1));
      if (which < 0) {
        i++;
        continue;
      }
      var j = i;
      while (j < end && t.codeUnitAt(j) == c) {
        j++;
      }
      final n = j - i;
      if (which == 2 ? n == 2 : n <= 3) {
        final prev = i > 0 ? t.codeUnitAt(i - 1) : _newline;
        final next = j < t.length ? t.codeUnitAt(j) : _newline;
        final left =
            !_isSpace(next) &&
            (!_isPunct(next) || _isSpace(prev) || _isPunct(prev));
        final right =
            !_isSpace(prev) &&
            (!_isPunct(prev) || _isSpace(next) || _isPunct(next));
        final opens = which == 1 ? left && (!right || _isPunct(prev)) : left;
        final closes = which == 1 ? right && (!left || _isPunct(next)) : right;
        final key = which * 4 + n;
        if (closes && count[key] > 0) {
          while (keys.last != key) {
            count[keys.removeLast()]--;
            pos.removeLast();
          }
          keys.removeLast();
          count[key]--;
          out.add((
            kind: switch ((which, n)) {
              (2, _) => MarkKind.strike,
              (_, 1) => MarkKind.italic,
              (_, 2) => MarkKind.bold,
              _ => MarkKind.boldItalic,
            },
            start: pos.removeLast(),
            end: j,
            open: n,
            close: n,
          ));
        } else if (opens) {
          pos.add(i);
          keys.add(key);
          count[key]++;
        }
      }
      i = j;
    }
  }

  /// Whether the line from [at] has a character an inline construct
  /// starts with or is escaped by: most prose has none, and skips the
  /// passes below.
  bool _inline(int at) {
    for (var i = at; i < to; i++) {
      switch (t.codeUnitAt(i)) {
        case _star || _under || _tilde || _tick || _openBracket || _backslash:
          return true;
      }
    }
    return false;
  }

  int _runEnd(int i, int c) {
    var j = i;
    while (j < to && t.codeUnitAt(j) == c) {
      j++;
    }
    return j;
  }
}

/// A link's place: all of it, and its text between the brackets.
typedef _Link = ({int start, int text, int textEnd, int end});

/// [code] and [links] as one ordered list of regions; a link holds no code
/// that starts outside it, and no code holds a link.
List<_Region> _merged(List<_Region> code, List<_Link> links) {
  final all = <_Region>[];
  var c = 0;
  for (final l in links) {
    while (c < code.length && code[c].start < l.start) {
      all.add(code[c++]);
    }
    while (c < code.length && code[c].start < l.end) {
      c++;
    }
    all.add((start: l.start, end: l.end));
  }
  while (c < code.length) {
    all.add(code[c++]);
  }
  return all;
}

const _newline = 0x0A;
const _space = 0x20;
const _hash = 0x23;
const _openParen = 0x28;
const _closeParen = 0x29;
const _star = 0x2A;
const _plus = 0x2B;
const _dash = 0x2D;
const _gt = 0x3E;
const _openBracket = 0x5B;
const _backslash = 0x5C;
const _closeBracket = 0x5D;
const _under = 0x5F;
const _tick = 0x60;
const _tilde = 0x7E;

bool _isBlank(int c) => c == _space || c == 0x09;

bool _isDigit(int c) => c >= 0x30 && c <= 0x39;

bool _endsNumber(int c) => c == 0x2E || c == _closeParen;

/// Unicode whitespace as CommonMark's flanking rules read it, a line's
/// edge included.
bool _isSpace(int c) =>
    c <= _space ||
    c == 0xA0 ||
    c == 0x1680 ||
    (c >= 0x2000 && c <= 0x200A) ||
    c == 0x2028 ||
    c == 0x2029 ||
    c == 0x202F ||
    c == 0x205F ||
    c == 0x3000;

/// ASCII punctuation, and the general and CJK punctuation blocks and
/// full-width forms: what CommonMark's flanking rules call punctuation,
/// close enough without a Unicode table.
bool _isPunct(int c) =>
    (c >= 0x21 && c <= 0x2F) ||
    (c >= 0x3A && c <= 0x40) ||
    (c >= 0x5B && c <= 0x60) ||
    (c >= 0x7B && c <= 0x7E) ||
    (c >= 0x2010 && c <= 0x2027) ||
    (c >= 0x2030 && c <= 0x205E) ||
    (c >= 0x3001 && c <= 0x3003) ||
    (c >= 0x3008 && c <= 0x3011) ||
    (c >= 0x3014 && c <= 0x301F) ||
    (c >= 0xFF01 && c <= 0xFF0F) ||
    (c >= 0xFF1A && c <= 0xFF20) ||
    (c >= 0xFF3B && c <= 0xFF40) ||
    (c >= 0xFF5B && c <= 0xFF65);
