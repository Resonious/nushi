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
    final urls = <_Region>[];
    final code = _urls(content, _code(content), urls);
    for (final c in code) {
      out.add((
        kind: MarkKind.code,
        start: c.start,
        end: c.end,
        open: c.open,
        close: c.open,
      ));
    }
    final skip = _merged([
      for (final c in code) (start: c.start, end: c.end),
    ], urls);
    final links = <_Link>[];
    final images = _links(content, skip, code, links);
    // What emphasis steps over: code, URLs and images (outermost), and in
    // a line's text links too. A link's text is a scope of its own:
    // emphasis doesn't cross into or out of it.
    final inner = _merged(skip, images);
    var k = 0;
    for (final l in links) {
      while (k < inner.length && inner[k].start < l.text) {
        k++;
      }
      final inside = <_Region>[];
      for (var j = k; j < inner.length && inner[j].start < l.textEnd; j++) {
        inside.add(inner[j]);
      }
      _emphasis(l.text, l.textEnd, inside);
    }
    _emphasis(
      content,
      to,
      _merged(
        skip,
        _outermost([
          ...images,
          for (final l in links) (start: l.start, end: l.end),
        ]),
      ),
    );
  }

  /// Inline code from [at], as CommonMark reads it on one line: a run of
  /// backticks opens, the next run just as long closes, and one space
  /// inside each end, when both have one and there's more than spaces,
  /// goes with the markers. A backslash before a run makes it text, as the
  /// transcript's parser reads it; in code a backslash is text, so it
  /// can't keep a closing run open. Each length's runs are looked through
  /// once, so a line of runs that never close stays linear.
  List<_Code> _code(int at) {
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
    final found = <_Code>[];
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
      found.add((start: start, end: end, open: n + pad));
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

  /// The URLs GFM links by themselves on the line from [at], into [found],
  /// as the transcript's parser finds them: `<scheme:…>`, and `http://`,
  /// `https://`, `ftp://` or `www.` with a domain, after a space, `*`,
  /// `_`, `~`, `(` or `>`, up to a space or `<`, its last character not
  /// one of `?!.,:*_~`, and a `)` it doesn't open left out. Nothing
  /// inside one is read: no emphasis in a path's `_`s. Whichever of code
  /// and a URL starts first wins, so [code] comes back without what a URL
  /// took. Each try looks no further than its scheme and domain, or than
  /// where a failed one looked, so the line is read once.
  List<_Code> _urls(int at, List<_Code> code, List<_Region> found) {
    var k = 0;
    var angleFailed = at; // a `<…` try that reached here never closed
    var i = at;
    final kept = <_Code>[];
    while (i < to) {
      if (k < code.length && i >= code[k].start) {
        kept.add(code[k]);
        i = code[k++].end;
        continue;
      }
      final c = t.codeUnitAt(i);
      final end = c == _lt
          ? (i >= angleFailed ? _angled(i) : -1)
          : (_urlCanStart(at, i) ? _bare(i) : -1);
      if (end < 0) {
        if (c == _lt && i >= angleFailed) angleFailed = -end - 1;
        i++;
        continue;
      }
      found.add((start: i, end: end));
      while (k < code.length && code[k].start < end) {
        k++; // in the URL: its backticks are text
      }
      i = end;
    }
    while (k < code.length) {
      kept.add(code[k++]);
    }
    return kept;
  }

  /// Whether a bare URL may start at [i]: after what GFM allows before
  /// one, with a scheme or `www.` there.
  bool _urlCanStart(int at, int i) {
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
  int _bare(int i) {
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
    while (e < to && !_isSpace(t.codeUnitAt(e)) && t.codeUnitAt(e) != _lt) {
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
  int _angled(int i) {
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
      if (_isSpace(c)) break;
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

  /// `[text](url)` links from [at], into [found], as CommonMark reads
  /// them on one line: brackets outside [skip] (code and URLs), balanced
  /// ones in the text, no link in a link, and a destination and title
  /// ([_destination]) in which no [code] starts. Gives the images
  /// (`![alt](src)`) it found, outermost, in order: none is drawn, and
  /// nothing in one is read.
  List<_Region> _links(
    int at,
    List<_Region> skip,
    List<_Code> code,
    List<_Link> found,
  ) {
    final images = <_Region>[];
    final openers = <int>[]; // a `[`'s place; `![`'s is -1 - it
    var linkable = 0; // openers below this can't make a link any more
    var looked = at; // a destination that failed looked up to here
    var k = 0;
    var kc = 0; // the next code at or after where the scan is
    var i = at;
    while (i < to) {
      if (k < skip.length && i >= skip[k].start) {
        i = skip[k++].end;
        continue;
      }
      final c = t.codeUnitAt(i);
      if (c == _backslash) {
        i += i + 1 < to && _isPunct(t.codeUnitAt(i + 1)) ? 2 : 1;
        continue;
      }
      if (c == _openBracket) {
        openers.add(i > at && t.codeUnitAt(i - 1) == _bang ? -1 - i : i);
      } else if (c == _closeBracket && openers.isNotEmpty) {
        final o = openers.removeLast();
        final image = o < 0;
        final usable = image || openers.length >= linkable;
        if (openers.length < linkable) linkable = openers.length;
        var end = -1;
        if (usable &&
            i + 1 < to &&
            t.codeUnitAt(i + 1) == _openParen &&
            i + 2 >= looked) {
          end = _destination(i + 2);
          if (end < 0) looked = -end - 1;
          while (kc < code.length && code[kc].start < i) {
            kc++;
          }
          if (end >= 0 && kc < code.length && code[kc].start < end) end = -1;
        }
        if (end >= 0) {
          if (image) {
            images.add((start: -o - 2, end: end));
          } else {
            found.add((start: o, text: o + 1, textEnd: i, end: end));
            out.add((
              kind: MarkKind.link,
              start: o,
              end: end,
              open: 1,
              close: end - i,
            ));
            linkable = openers.length; // none open now makes a link
          }
          i = end;
          while (k < skip.length && skip[k].start < i) {
            k++; // a URL in its destination is its destination
          }
          continue;
        }
      }
      i++;
    }
    return _outermost(images);
  }

  /// A link's destination and title from [p], just after its `(`: a URL
  /// in `<>`, or one with no space and balanced parentheses; then, after a
  /// space, a title in quotes or parentheses; then `)`. Gives where the
  /// `)` ends, or, failed, `-1 - ` where it stopped looking.
  int _destination(int p) {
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

  /// Emphasis and strike from [at] to [end], stepping over [skip] (in
  /// order): CommonMark's delimiter runs, flanking rules and nesting, an
  /// opener matching only a closer of its own character and length. A
  /// strike is one tilde each side or two, as GFM's in the transcript.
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
      if (which == 2 ? n <= 2 : n <= 3) {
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

/// [regions] (in order of start) without those inside another.
List<_Region> _outermost(List<_Region> regions) {
  regions.sort((a, b) => a.start - b.start);
  final out = <_Region>[];
  for (final r in regions) {
    if (out.isEmpty || r.start >= out.last.end) out.add(r);
  }
  return out;
}

/// Inline code from `start` to `end`, its markers `open` long each side.
typedef _Code = ({int start, int end, int open});

/// [code] and [links] (each in order) as one ordered list of regions; a
/// link holds no region that starts outside it, and no region holds a
/// link.
List<_Region> _merged(List<_Region> code, List<_Region> links) {
  final all = <_Region>[];
  var c = 0;
  for (final l in links) {
    while (c < code.length && code[c].start < l.start) {
      all.add(code[c++]);
    }
    while (c < code.length && code[c].start < l.end) {
      c++;
    }
    all.add(l);
  }
  while (c < code.length) {
    all.add(code[c++]);
  }
  return all;
}

const _newline = 0x0A;
const _space = 0x20;
const _bang = 0x21;
const _openParen = 0x28;
const _closeParen = 0x29;
const _star = 0x2A;
const _dot = 0x2E;
const _colon = 0x3A;
const _lt = 0x3C;
const _gt = 0x3E;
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
