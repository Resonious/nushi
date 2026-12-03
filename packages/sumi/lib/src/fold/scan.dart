import 'dart:typed_data';

import 'package:sumi/src/fold/fold_range.dart';
import 'package:sumi/src/fold/lex.dart';
import 'package:sumi/src/fold/offers.dart';
import 'package:sumi/src/fold/profiles.dart';
import 'package:sumi/src/stats.dart';
import 'package:sumi/src/text/document.dart';

export 'package:sumi/src/fold/lex.dart' show indentBlank, indentCont;

enum _Phase { lex, indent, collect, done }

/// The built-in fold scanner (A.8.3): two passes over a document's lines in
/// order through a `LineReader` (pass 1 lexing forward, pass 2 indentation
/// backward, the `offer` rule and the nesting pass), resumable per line and
/// budgeted in units (UTF-16 units read plus 32 a line,
/// CoreStats.foldScanUnits). Internal: the worker's fold-scan job runs it.
///
/// Its output, once [done]: one range per header in [headers],
/// [lastHidden] and [kinds] (`FoldKind.index`), headers ascending, nested
/// or disjoint; and every line's indent column in [indentColumns]
/// ([indentBlank], [indentCont]). Running in steps of any budget gives the
/// same arrays as one run (FS5).
final class FoldScan {
  /// A scan of [doc] by [profile] with tab stops every [tabSize] columns.
  new(CodeDocument doc, LanguageProfile profile, {required int tabSize})
    : _lineCount = doc.lineCount,
      _offSide = profile.offSide,
      _indent = Uint16List(doc.lineCount),
      _closes = Int32List(doc.lineCount),
      _offers = Offers(doc.lineCount) {
    _lexer = FoldLexer(
      doc.lineReader(),
      profile,
      tabSize,
      _indent,
      _offers,
      _closes,
    );
  }

  final int _lineCount;
  final bool _offSide;
  final Uint16List _indent;
  final Int32List _closes;
  final Offers _offers;
  late final FoldLexer _lexer;

  _Phase _phase = _Phase.lex;

  // Pass 2: the next line down from, the stack of (indent, endAbove) and
  // the nearest line below with a real indent.
  int _line = -1;
  final List<int> _stackIndent = [-1];
  final List<int> _stackEnd = [];
  int _nextReal = 0;

  // The nesting pass: the next line up to, the open ranges' ends and the
  // ranges kept.
  int _collected = 0;
  final List<int> _open = [];
  final List<int> _headers = [];
  final List<int> _lasts = [];
  final List<int> _kinds = [];

  late Int32List _outHeaders;
  late Int32List _outLasts;
  late Uint8List _outKinds;

  /// Whether the output is complete.
  bool get done => _phase == _Phase.done;

  /// Does at most [budget] units of work (finishing the line it is on);
  /// returns the units used, 0 when [done].
  int step(int budget) {
    var used = 0;
    while (_phase != _Phase.done && (used == 0 || used < budget)) {
      used += switch (_phase) {
        _Phase.lex => _lexStep(),
        _Phase.indent => _indentStep(),
        _Phase.collect => _collectStep(),
        _Phase.done => 0,
      };
    }
    // CoreStats is for tests only; counting is its one use here.
    // ignore: invalid_use_of_visible_for_testing_member
    CoreStats.foldScanUnits += used;
    return used;
  }

  /// Runs to the end; returns `this`.
  FoldScan run() {
    while (!done) {
      step(1 << 20);
    }
    // The frozen signature chains: `FoldScan(...).run().headers`.
    // ignore: avoid_returning_this
    return this;
  }

  /// Range headers, ascending. Valid once [done]; the arrays are handed
  /// over, never reused.
  Int32List get headers => _outHeaders;

  /// Each range's last hidden line.
  Int32List get lastHidden => _outLasts;

  /// Each range's `FoldKind.index`.
  Uint8List get kinds => _outKinds;

  /// Every line's indent column.
  Uint16List get indentColumns => _indent;

  int _lexStep() {
    if (!_lexer.done) return _lexer.lexLine();
    _phase = _Phase.indent;
    _line = _lineCount - 1;
    _stackEnd.add(_lineCount);
    _nextReal = _lineCount;
    return 1 + _lexer.finish();
  }

  /// One line of pass 2 (A.8.3.2), VS Code's `indentRangeProvider`
  /// adapted: blank lines go to the block below in offSide profiles, and a
  /// block of continuation lines only, or one whose last line holds the
  /// closer of a bracket opened on its header, makes no range.
  int _indentStep() {
    if (_line < 0) {
      _phase = _Phase.collect;
      return 1;
    }
    final l = _line--;
    final d = _indent[l];
    final top = _stackIndent.length - 1;
    if (d == indentBlank) {
      if (_offSide) _stackEnd[top] = l;
      return 1;
    }
    if (d == indentCont) return 1;
    var t = top;
    if (_stackIndent[t] > d) {
      while (_stackIndent[t] > d) {
        t--;
      }
      _stackIndent.length = t + 1;
      _stackEnd.length = t + 1;
      final e = _stackEnd[t] - 1;
      if (e >= l + 1 && _nextReal <= e && _closes[l] != e) {
        _offers.offer(l, e, FoldKind.indent);
      }
    }
    if (_stackIndent[t] == d) {
      _stackEnd[t] = l;
    } else {
      _stackIndent.add(d);
      _stackEnd.add(l);
    }
    _nextReal = l;
    return 1;
  }

  /// One line of the nesting pass (A.8.3.4): a range that crosses its
  /// parent is dropped.
  int _collectStep() {
    if (_collected >= _lineCount) {
      _outHeaders = Int32List.fromList(_headers);
      _outLasts = Int32List.fromList(_lasts);
      _outKinds = Uint8List.fromList(_kinds);
      _phase = _Phase.done;
      return 1;
    }
    final h = _collected++;
    final last = _offers.last[h];
    if (last < 0) return 1;
    while (_open.isNotEmpty && _open.last < h) {
      _open.removeLast();
    }
    if (_open.isNotEmpty && last > _open.last) return 1;
    _open.add(last);
    _headers.add(h);
    _lasts.add(last);
    _kinds.add(_offers.kind[h]);
    return 1;
  }
}
