import 'package:nushi/composer/composer_marks.dart';

/// Reads the inline constructs of [t]'s line from [from] to [to] into
/// [out]: code, links, emphasis and strike, as [markRuns] gives them.
void readInline(String t, int from, int to, List<MarkSpan> out) =>
    _Line(t, to, out).read(from);

/// A stretch of a line no other construct reads into: code, or a link.
typedef _Region = ({int start, int end});

/// One line's text up to [to], read into [out].
class _Line {
  new(this.t, this.to, this.out);

  final String t;
  final int to;
  final List<MarkSpan> out;

  void read(int content) {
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

  /// Inline code from [at], as CommonMark reads it on one line: a run of
  /// backticks opens, the next run just as long closes, and one space
  /// inside each end, when both have one and there's more than spaces,
  /// goes with the markers. A backslash before a run makes it text, as the
  /// transcript's parser reads it; in code a backslash is text, so it
  /// can't keep a closing run open. Each length's runs are looked through
  /// once, so a line of runs that never close stays linear.
  List<_Region> _code(int at) {
    final starts = <int>[];
    final lengths = <int>[];
    final escaped = <bool>[];
    var i = at;
    while (i < to) {
      final c = t.codeUnitAt(i);
      final escapes =
          c == _backslash && i + 1 < to && _isPunct(t.codeUnitAt(i + 1));
      if (escapes && t.codeUnitAt(i + 1) != _tick) {
        i += 2;
        continue;
      }
      final from = escapes ? i + 1 : i;
      if (t.codeUnitAt(from) != _tick) {
        i++;
        continue;
      }
      final run = _runEnd(from, _tick);
      starts.add(from);
      lengths.add(run - from);
      escaped.add(escapes);
      i = run;
    }
    final found = <_Region>[];
    if (starts.length < 2) return found;
    final ofLength = <int, List<int>>{};
    for (var r = 0; r < starts.length; r++) {
      (ofLength[lengths[r]] ??= []).add(r);
    }
    final looked = <int, int>{}; // each length's next run to look at
    var r = 0;
    while (r < starts.length) {
      final n = lengths[r];
      final same = ofLength[n]!;
      var k = looked[n] ?? 0;
      while (k < same.length && same[k] <= r) {
        k++;
      }
      looked[n] = k;
      if (escaped[r] || k >= same.length) {
        r++;
        continue;
      }
      final close = same[k];
      final (start, end) = (starts[r], starts[close] + n);
      final pad = _padded(start + n, end - n) ? 1 : 0;
      out.add((
        kind: MarkKind.code,
        start: start,
        end: end,
        open: n + pad,
        close: n + pad,
      ));
      found.add((start: start, end: end));
      r = close + 1;
    }
    return found;
  }

  /// Whether code's text from [from] to [to] has a space at each end and
  /// something other than spaces: CommonMark strips one space each side.
  bool _padded(int from, int to) {
    if (to - from < 2 ||
        t.codeUnitAt(from) != _space ||
        t.codeUnitAt(to - 1) != _space) {
      return false;
    }
    for (var i = from; i < to; i++) {
      if (t.codeUnitAt(i) != _space) return true;
    }
    return false;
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
const _openParen = 0x28;
const _closeParen = 0x29;
const _star = 0x2A;
const _openBracket = 0x5B;
const _backslash = 0x5C;
const _closeBracket = 0x5D;
const _under = 0x5F;
const _tick = 0x60;
const _tilde = 0x7E;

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
