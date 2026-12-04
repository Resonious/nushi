import 'dart:typed_data';

import 'package:sumi/src/fold/fold_range.dart';
import 'package:sumi/src/fold/offers.dart';
import 'package:sumi/src/fold/profiles.dart';
import 'package:sumi/src/text/line_reader.dart';
import 'package:sumi/src/text/long_line.dart';

/// An indent column for a blank line.
const int indentBlank = 0xFFFF;

/// An indent column for a continuation line (inside a comment, string or
/// fence, after a `\`, or a YAML block scalar).
const int indentCont = 0xFFFE;

/// The largest real indent column kept.
const int _maxColumn = 0xFFFD;

const int _space = 0x20;
const int _tab = 0x09;
const int _cr = 0x0D;
const int _bom = 0xFEFF;
const int _backslash = 0x5C;
const int _apostrophe = 0x27;
const int _hash = 0x23;

/// Pass 1 of the fold scanner (A.8.3.1): lexes the lines forward, one per
/// `lexLine`, writing every line's indent column and offering the bracket,
/// block and fence ranges; `finish` offers the Markdown headings.
final class FoldLexer {
  /// A lexer over a reader, writing indent columns, offers and closer lines.
  new(
    this._reader,
    this._profile,
    int tabSize,
    this._indent,
    this._offers,
    this._closes,
  ) : _tabSize = tabSize < 1 ? 1 : tabSize,
      _starts = _startTable(_profile),
      _closers = _closersOf(_profile.openers);

  final LineReader _reader;
  final LanguageProfile _profile;
  final int _tabSize;
  final Uint16List _indent;
  final Offers _offers;

  /// For each line, the last line on which a bracket opened there closed
  /// (0 when none).
  final Int32List _closes;

  /// Which ASCII units can start a token.
  final Uint8List _starts;
  final String _closers;

  /// The next line to lex.
  int line = 0;

  int _depth = 0;
  int _commentLine = 0;
  int _commentCol = 0;
  int _string = -1;
  int _stringLine = 0;
  int _stringCol = 0;
  int _fence = 0;
  int _fenceLength = 0;
  int _fenceLine = 0;
  int _scalarIndent = -1;
  bool _contNext = false;
  bool _prevParagraph = false;

  /// Open brackets as `line * 4 + opener index`.
  final List<int> _stack = [];

  /// Markdown headings as `line * 8 + level`.
  final List<int> _headings = [];

  // The construct that last crossed a line end, for the one rescan.
  int _snapLine = -1;
  int _snapCol = 0;
  List<int> _snapStack = const [];
  int _snapHeadings = 0;
  bool _rescanned = false;

  /// The column to resume [line] at after a rescan rewound to it; -1 when
  /// the line is lexed from its start.
  int _resumeCol = -1;

  /// Whether every line is lexed and no rescan is due.
  bool get done =>
      line >= _reader.lineCount && (_rescanned || !_unclosed || _snapLine < 0);

  bool get _unclosed => _depth > 0 || _string >= 0;

  /// Lexes the next line, or rewinds for the one rescan when the end left
  /// a string or comment open (A.8.3.1); returns the units used.
  ///
  /// A line stored as chunks (over `longLineUnits`) is never joined: its
  /// indent column comes from its leading whitespace, read chunk by chunk,
  /// a Markdown line is judged by its first chunk, and its tokens are not
  /// lexed, so the state before it goes on after it (as VS Code leaves
  /// lines over its tokenization limit untokenized). Its work is its
  /// leading whitespace, not its length (A-D24).
  int lexLine() {
    if (line >= _reader.lineCount) {
      _rewind();
      return 1;
    }
    final l = line++;
    final entry = _reader.entryOf(l);
    final long = entry is LongLine;
    final text = long ? entry.chunks.first : entry as String;
    final resume = _resumeCol;
    _resumeCol = -1;
    if (resume >= 0) {
      // A rescan resumes on the line its construct opened on, which is
      // never a long one: long lines open nothing.
      _lexUnits(l, text, resume);
      _endLine(l, text, 0);
      return text.length + 32;
    }

    var col = 0;
    var i = 0;
    var blank = true;
    var chunk = text;
    for (var n = 1; ; n++) {
      var k = 0;
      while (k < chunk.length) {
        final c = chunk.codeUnitAt(k);
        if (c == _space || c == _cr || c == _bom) {
          col++;
        } else if (c == _tab) {
          col = (col ~/ _tabSize + 1) * _tabSize;
        } else {
          break;
        }
        k++;
      }
      i += k;
      if (k < chunk.length) {
        blank = false;
        break;
      }
      if (!long || n >= entry.chunks.length) break;
      chunk = entry.chunks[n];
    }
    final units = (long ? i : text.length) + 32;
    if (col > _maxColumn) col = _maxColumn;

    if (_scalarIndent >= 0) {
      if (blank || col > _scalarIndent) {
        _indent[l] = indentCont;
        return units;
      }
      _scalarIndent = -1;
    }
    final inside = _unclosed || _fence != 0 || _contNext;
    _contNext = false;
    _indent[l] = inside
        ? indentCont
        : blank
        ? indentBlank
        : _profile.offSide && _stack.isNotEmpty
        ? indentCont
        : _yamlDash(text, i, col);
    if (_profile.markdown && _depth == 0 && _markdownLine(l, text, i, col)) {
      return units;
    }
    if (long) return units;
    _lexUnits(l, text, i);
    _endLine(l, text, col);
    return units;
  }

  int _yamlDash(String text, int i, int col) =>
      _profile.yamlSequences && text.startsWith('- ', i) && col < _maxColumn
      ? col + 1
      : col;

  /// Fences and headings; true when the line is done (a fence line or a
  /// line inside a fence).
  bool _markdownLine(int l, String text, int i, int col) {
    if (_fence != 0) {
      if (col < 4 && _fenceEnds(text, i)) {
        _offers.offer(_fenceLine, l - 1, FoldKind.block);
        _fence = 0;
      }
      return true;
    }
    if (col < 4 && _fenceStarts(text, i)) {
      _fenceLine = l;
      _prevParagraph = false;
      return true;
    }
    final level = col < 4 ? _atxLevel(text, i) : 0;
    if (level > 0) {
      _headings.add(l * 8 + level);
      _prevParagraph = false;
    } else if (col < 4 && _prevParagraph && _setextLevel(text, i) > 0) {
      _headings.add((l - 1) * 8 + _setextLevel(text, i));
      _prevParagraph = false;
    } else {
      _prevParagraph = i < text.length;
    }
    return false;
  }

  bool _fenceStarts(String text, int i) {
    if (i >= text.length) return false;
    final c = text.codeUnitAt(i);
    if (c != 0x60 && c != 0x7E) return false;
    var n = 0;
    while (i + n < text.length && text.codeUnitAt(i + n) == c) {
      n++;
    }
    if (n < 3) return false;
    if (c == 0x60 && text.indexOf('`', i + n) >= 0) return false;
    _fence = c;
    _fenceLength = n;
    return true;
  }

  bool _fenceEnds(String text, int i) {
    var n = 0;
    while (i + n < text.length && text.codeUnitAt(i + n) == _fence) {
      n++;
    }
    return n >= _fenceLength && text.substring(i + n).trim().isEmpty;
  }

  static int _atxLevel(String text, int i) {
    var n = 0;
    while (i + n < text.length && text.codeUnitAt(i + n) == _hash) {
      n++;
    }
    if (n == 0 || n > 6) return 0;
    if (i + n == text.length) return n;
    final c = text.codeUnitAt(i + n);
    return c == _space || c == _tab ? n : 0;
  }

  static int _setextLevel(String text, int i) {
    final rest = text.substring(i).trimRight();
    if (rest.isEmpty) return 0;
    final c = rest.codeUnitAt(0);
    if (c != 0x3D && c != 0x2D) return 0;
    for (var k = 1; k < rest.length; k++) {
      if (rest.codeUnitAt(k) != c) return 0;
    }
    return c == 0x3D ? 1 : 2;
  }

  // Where the line's code stopped: a line comment's start, or -1 when the
  // line ended in code; -2 when it ended inside a one-line string.
  int _codeEnd = -1;

  void _lexUnits(int l, String text, int from) {
    final p = _profile;
    final block = p.blockComment;
    final lineComment = p.lineComment;
    final len = text.length;
    _codeEnd = -1;
    var i = from;
    while (i < len) {
      final c = text.codeUnitAt(i);
      if (_depth > 0) {
        if (block!.nests && _token(text, i, block.open)) {
          _depth++;
          i += block.open.length;
        } else if (_token(text, i, block.close)) {
          i += block.close.length;
          if (--_depth == 0 && _commentLine < l) {
            _offers.offer(_commentLine, l - 1, FoldKind.block);
          }
        } else {
          i++;
        }
        continue;
      }
      if (_string >= 0) {
        final s = p.multiLineStrings[_string];
        if (!s.raw && c == _backslash) {
          i += 2;
        } else if (text.startsWith(s.close, i)) {
          i += s.close.length;
          _string = -1;
          if (_stringLine < l) {
            _offers.offer(_stringLine, l - 1, FoldKind.block);
          }
        } else {
          i++;
        }
        continue;
      }
      if (c < 128 && _starts[c] == 0) {
        i++;
        continue;
      }
      if (lineComment != null &&
          text.startsWith(lineComment, i) &&
          (!p.hashComment || i == 0 || _isSpace(text.codeUnitAt(i - 1)))) {
        _codeEnd = i;
        return;
      }
      if (block != null && _token(text, i, block.open)) {
        _depth = 1;
        _commentLine = l;
        _commentCol = i;
        i += block.open.length;
        continue;
      }
      final s = _stringAt(text, i);
      if (s >= 0) {
        _string = s;
        _stringLine = l;
        _stringCol = i;
        i += p.multiLineStrings[s].open.length;
        continue;
      }
      if (p.quotes.contains(String.fromCharCode(c))) {
        i = _skipQuote(text, i + 1, c);
        continue;
      }
      if (c == _apostrophe) {
        i = _skipChar(text, i);
        continue;
      }
      final open = p.openers.indexOf(String.fromCharCode(c));
      if (open >= 0) {
        _stack.add(l * 4 + open);
      } else {
        final close = _closers.indexOf(String.fromCharCode(c));
        if (close >= 0) _close(l, close);
      }
      i++;
    }
  }

  /// Whether a block comment token is at [i]; one starting with `=` counts
  /// only at column 0 (Ruby's `=begin` and `=end`).
  bool _token(String text, int i, String token) =>
      text.startsWith(token, i) && (i == 0 || !token.startsWith('='));

  /// The multi-line string opening at [i], or -1; one whose opener starts
  /// with a letter (a raw prefix) needs a word start.
  int _stringAt(String text, int i) {
    final list = _profile.multiLineStrings;
    for (var k = 0; k < list.length; k++) {
      final open = list[k].open;
      if (!text.startsWith(open, i)) continue;
      if (_isWord(open.codeUnitAt(0)) &&
          i > 0 &&
          _isWord(text.codeUnitAt(i - 1))) {
        continue;
      }
      return k;
    }
    return -1;
  }

  int _skipQuote(String text, int from, int quote) {
    var i = from;
    while (i < text.length) {
      final c = text.codeUnitAt(i);
      if (c == _backslash) {
        i += 2;
      } else if (c == quote) {
        return i + 1;
      } else {
        i++;
      }
    }
    _codeEnd = -2;
    return text.length;
  }

  /// A `'` outside the profile's quotes is a char literal only as `'x'` or
  /// `'\…'` (Rust's lifetimes): returns where lexing goes on.
  static int _skipChar(String text, int i) {
    final len = text.length;
    if (i + 1 < len && text.codeUnitAt(i + 1) == _backslash) {
      final end = text.indexOf("'", i + 3);
      return end >= 0 && end <= i + 12 ? end + 1 : i + 1;
    }
    if (i + 2 < len &&
        text.codeUnitAt(i + 2) == _apostrophe &&
        text.codeUnitAt(i + 1) != _apostrophe) {
      return i + 3;
    }
    if (i + 3 < len &&
        (text.codeUnitAt(i + 1) & 0xFC00) == 0xD800 &&
        text.codeUnitAt(i + 3) == _apostrophe) {
      return i + 4;
    }
    return i + 1;
  }

  void _close(int l, int kind) {
    final stop = _stack.length > 8 ? _stack.length - 8 : 0;
    for (var k = _stack.length - 1; k >= stop; k--) {
      final entry = _stack[k];
      if (entry % 4 != kind) continue;
      final open = entry ~/ 4;
      _stack.removeRange(k, _stack.length);
      if (l > open && _closes[open] < l) _closes[open] = l;
      _offers.offer(open, l - 1, FoldKind.bracket);
      return;
    }
  }

  void _endLine(int l, String text, int col) {
    if (_unclosed) {
      final crossing = _depth > 0 ? _commentLine == l : _stringLine == l;
      if (crossing && !_rescanned) {
        _snapLine = l;
        if (_depth > 0) {
          _snapCol = _commentCol + _profile.blockComment!.open.length;
        } else {
          _snapCol =
              _stringCol + _profile.multiLineStrings[_string].open.length;
        }
        _snapStack = List.of(_stack);
        _snapHeadings = _headings.length;
      }
      return;
    }
    if (_codeEnd == -2 || _profile.markdown) return;
    final end = _codeEnd >= 0 ? _codeEnd : text.length;
    if (_codeEnd < 0 && end > 0 && text.codeUnitAt(end - 1) == _backslash) {
      _contNext = true;
    }
    if (_profile.yamlSequences && _blockScalar(text, end)) _scalarIndent = col;
  }

  /// Whether the code before [end] ends in a block scalar header: `|` or
  /// `>` with up to two indicators, after a space.
  static bool _blockScalar(String text, int end) {
    var j = end - 1;
    while (j >= 0 && _isSpace(text.codeUnitAt(j))) {
      j--;
    }
    for (var n = 0; n < 2 && j >= 0; n++) {
      final c = text.codeUnitAt(j);
      if (c != 0x2D && c != 0x2B && (c < 0x31 || c > 0x39)) break;
      j--;
    }
    if (j < 0) return false;
    final c = text.codeUnitAt(j);
    if (c != 0x7C && c != 0x3E) return false;
    return j == 0 || _isSpace(text.codeUnitAt(j - 1));
  }

  /// The one rescan: back to the unclosed construct's line, its opener
  /// taken as plain text.
  void _rewind() {
    _rescanned = true;
    _depth = 0;
    _string = -1;
    _fence = 0;
    _scalarIndent = -1;
    _contNext = false;
    _prevParagraph = false;
    _stack
      ..clear()
      ..addAll(_snapStack);
    _snapStack = const [];
    _headings.length = _snapHeadings;
    line = _snapLine;
    _resumeCol = _snapCol;
  }

  /// Offers each Markdown heading's section: up to the next heading of the
  /// same or a higher level, trailing blank lines left out. Returns the
  /// units used.
  int finish() {
    var units = _headings.length;
    final open = <int>[];
    void end(int heading, int next) {
      final header = heading ~/ 8;
      var last = next - 1;
      while (last > header && _indent[last] == indentBlank) {
        last--;
        units++;
      }
      _offers.offer(header, last, FoldKind.heading);
    }

    for (final h in _headings) {
      while (open.isNotEmpty && open.last % 8 >= h % 8) {
        end(open.removeLast(), h ~/ 8);
      }
      open.add(h);
    }
    while (open.isNotEmpty) {
      end(open.removeLast(), _reader.lineCount);
    }
    return units;
  }

  static bool _isSpace(int c) => c == _space || c == _tab;

  static bool _isWord(int c) =>
      (c >= 0x30 && c <= 0x39) ||
      (c >= 0x41 && c <= 0x5A) ||
      (c >= 0x61 && c <= 0x7A) ||
      c == 0x5F;

  static Uint8List _startTable(LanguageProfile p) {
    final t = Uint8List(128);
    void mark(String s) {
      if (s.isNotEmpty && s.codeUnitAt(0) < 128) t[s.codeUnitAt(0)] = 1;
    }

    mark(p.lineComment ?? '');
    mark(p.blockComment?.open ?? '');
    for (final s in p.multiLineStrings) {
      mark(s.open);
    }
    for (var k = 0; k < p.quotes.length; k++) {
      mark(p.quotes[k]);
    }
    mark("'");
    for (var k = 0; k < p.openers.length; k++) {
      mark(p.openers[k]);
    }
    final closers = _closersOf(p.openers);
    for (var k = 0; k < closers.length; k++) {
      mark(closers[k]);
    }
    return t;
  }

  static String _closersOf(String openers) => String.fromCharCodes([
    for (final c in openers.codeUnits)
      switch (c) {
        0x7B => 0x7D,
        0x5B => 0x5D,
        0x28 => 0x29,
        _ => 0,
      },
  ]);
}
