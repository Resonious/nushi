import 'package:nushi/composer/composer_chars.dart';

export 'package:nushi/composer/composer_chars.dart';

/// Where URLs end in one line of [t], up to [to], as the transcript's
/// parser (`package:markdown`) finds them: those GFM links by themselves,
/// and a link's destination.
class Urls {
  const new(this.t, this.to);

  final String t;
  final int to;

  /// Whether a bare URL may start at [i]: after what GFM allows before
  /// one, with a scheme or `www.` there.
  bool canStart(int at, int i) {
    final c = t.codeUnitAt(i) | 0x20;
    if (c != 0x68 && c != 0x66 && c != 0x77) return false; // h, f, w
    if (i > at) {
      final p = t.codeUnitAt(i - 1);
      if (p != _space &&
          p != 0x09 &&
          p != _star &&
          p != _under &&
          p != _tilde &&
          p != _openParen &&
          p != _gt) {
        return false;
      }
    }
    return true;
  }

  /// A bare URL from [i]: where it ends, or -1.
  int bare(int i) {
    var d = -1;
    for (final scheme in const ['http://', 'https://', 'ftp://', 'www.']) {
      if (_startsWith(i, scheme)) {
        d = i + scheme.length;
        break;
      }
    }
    if (d < 0) return -1;
    // A domain: segments of letters, digits, - and _ between dots, two of
    // them in a row without _. No longer than a domain can be, so a run
    // of near misses costs little.
    var e = d;
    var clean = false; // the segment before was, and wasn't empty
    var found = false;
    while (e - d < 256) {
      final from = e;
      var under = false;
      while (e < to && _isDomain(t.codeUnitAt(e))) {
        under = under || t.codeUnitAt(e) == _under;
        e++;
      }
      if (e == from) break;
      if (clean && !under) {
        found = true;
        break;
      }
      clean = !under;
      if (e >= to || t.codeUnitAt(e) != _dot) break;
      e++;
    }
    if (!found) return -1;
    final domain = e;
    while (e < to && !isMarkSpace(t.codeUnitAt(e)) && t.codeUnitAt(e) != _lt) {
      e++;
    }
    while (e > d && _trails(t.codeUnitAt(e - 1))) {
      e--;
    }
    if (e > d && t.codeUnitAt(e - 1) == _closeParen) {
      var depth = 0;
      var opens = false;
      for (var j = i; j < e; j++) {
        final c = t.codeUnitAt(j);
        if (c == _openParen) {
          depth++;
          opens = true;
        } else if (c == _closeParen) {
          depth--;
        }
      }
      if (!opens) {
        while (e > d && t.codeUnitAt(e - 1) == _closeParen) {
          e--;
        }
      } else if (depth < 0) {
        e += depth;
      }
    }
    return e >= domain ? e : -1;
  }

  /// An autolink in angle brackets from [i]: `<`, a scheme of two or more
  /// letters (and `+`, `-`, `.`), `:`, no space, `>`. Gives where it
  /// ends, or, failed, `-1 - ` where it stopped looking.
  int angled(int i) {
    var j = i + 1;
    while (j < to && _isScheme(t.codeUnitAt(j), j == i + 1)) {
      j++;
    }
    if (j - i - 1 < 2 || j >= to || t.codeUnitAt(j) != _colon) {
      return -1 - (i + 1);
    }
    for (j++; j < to; j++) {
      final c = t.codeUnitAt(j);
      if (c == _gt) return j + 1;
      if (isMarkSpace(c)) break;
    }
    return -1 - j;
  }

  bool _startsWith(int i, String s) {
    if (i + s.length > to) return false;
    for (var j = 0; j < s.length; j++) {
      if (t.codeUnitAt(i + j) | 0x20 != s.codeUnitAt(j) | 0x20) return false;
    }
    return true;
  }

  /// A link's destination and title from [p], just after its `(`: a URL
  /// in `<>`, or one with no space and balanced parentheses; then, after a
  /// space, a title in quotes or parentheses; then `)`. Gives where the
  /// `)` ends, or, failed, `-1 - ` where it stopped looking.
  int destination(int p) {
    var i = _blanks(p);
    if (i < to && t.codeUnitAt(i) == _lt) {
      for (i++; i < to; i++) {
        final c = t.codeUnitAt(i);
        if (c == _gt) break;
        if (c == _lt) return -1 - i;
        if (c == _backslash && i + 1 < to) i++;
      }
      if (i >= to) return -1 - i;
      i++;
    } else {
      var depth = 0;
      for (; i < to; i++) {
        final c = t.codeUnitAt(i);
        if (c <= _space) break;
        if (c == _openParen) {
          depth++;
        } else if (c == _closeParen) {
          if (depth == 0) break;
          depth--;
        } else if (c == _backslash && i + 1 < to) {
          i++;
        }
      }
      if (depth > 0) return -1 - i;
    }
    final spaced = i;
    i = _blanks(i);
    if (i > spaced && i < to) {
      final q = t.codeUnitAt(i);
      final close = q == _openParen ? _closeParen : q;
      if (q == 0x22 || q == 0x27 || q == _openParen) {
        for (i++; i < to; i++) {
          final c = t.codeUnitAt(i);
          if (c == close) break;
          if (q == _openParen && c == _openParen) return -1 - i;
          if (c == _backslash && i + 1 < to) i++;
        }
        if (i >= to) return -1 - i;
        i = _blanks(i + 1);
      }
    }
    return i < to && t.codeUnitAt(i) == _closeParen ? i + 1 : -1 - i;
  }

  int _blanks(int from) {
    var i = from;
    while (i < to && (t.codeUnitAt(i) == _space || t.codeUnitAt(i) == 0x09)) {
      i++;
    }
    return i;
  }
}

const _space = 0x20;
const _openParen = 0x28;
const _closeParen = 0x29;
const _star = 0x2A;
const _dot = 0x2E;
const _colon = 0x3A;
const _lt = 0x3C;
const _gt = 0x3E;
const _backslash = 0x5C;
const _under = 0x5F;
const _tilde = 0x7E;

/// A letter, a digit, `-` or `_`: what a URL's domain is made of.
bool _isDomain(int c) =>
    (c | 0x20) >= 0x61 && (c | 0x20) <= 0x7A ||
    c >= 0x30 && c <= 0x39 ||
    c == 0x2D ||
    c == _under;

/// What a scheme is made of: a letter first, then letters, `+`, `-`, `.`.
bool _isScheme(int c, bool first) =>
    (c | 0x20) >= 0x61 && (c | 0x20) <= 0x7A ||
    !first && (c == 0x2B || c == 0x2D || c == _dot);

/// What a bare URL doesn't end with.
bool _trails(int c) =>
    c == 0x3F ||
    c == 0x21 ||
    c == _dot ||
    c == 0x2C ||
    c == _colon ||
    c == _star ||
    c == _under ||
    c == _tilde;
