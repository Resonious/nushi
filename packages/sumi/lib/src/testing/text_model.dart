import 'dart:math';

import 'package:characters/characters.dart';
import 'package:sumi/src/state/indent.dart';
import 'package:sumi/src/testing/ops.dart';

/// The oracle (A.15): the file as a plain `String` with UTF-16 selections,
/// undo and redo stacks of snapshots, and A.7.1's grouping rule written
/// again (a shared description, not shared code). No clock.
///
/// Offsets ([selection], [composing], an op's resolved positions) are
/// logical: each line break counts one unit whatever its ending, as
/// `CodeDocument`'s. [raw] is the file with each line's own terminator.
///
/// What each op does, so a driver can do the same to a `CodeModel`:
/// - Every inserted text (Insert, Replace, TypeGrapheme, Paste, compose)
///   follows A.5: each `\r\n`, lone `\r` and `\n` becomes one break with
///   the dominant ending of the text before the op; Return's breaks take
///   the split line's ending.
/// - Insert, Delete, Replace: one `api` transaction; the selection is mapped
///   (a caret at an insertion stays before it; a range's start maps after,
///   its end before, and it collapses to its mapped end when the change
///   removed it, as `SelectionRange.map` does).
/// - TypeGrapheme (`type`), Newline (T5, `newline`), Indent (T3, `type`
///   for one caret or `indent`), Outdent (T4, `outdent`), Paste (`paste`)
///   act on the selection as the commands of A.13.1 do, with [indent] and
///   [tabSize].
/// - MoveCaret and SetSelection: a `select` transaction; one that changes
///   the selection breaks the typing group.
/// - While composing, only ComposeUpdate, Commit and Cancel act; every
///   other op is ignored. Cancel restores the text and selection from
///   before ComposeStart and records nothing; Commit records the net change
///   since ComposeStart as one `compose` commit.
/// - External: the resolved edit's raw lines replace lines [from, to) in
///   the raw text. Old and new lines are paired from the edit's ends (A.5):
///   equal text with a break on both sides, or on neither, is no text
///   change, so the selection maps by A.3.3's external rules over the
///   unpaired middle only; both
///   stacks are emptied (the driver passes `ExternalHistory.clear`;
///   `keepMapped` is tested by `history_external_test`). Breaks the group.
/// - Fold, Unfold: no change here. Save: breaks the group.
final class TextModel {
  /// The oracle of [raw] with a caret at 0, indenting by [indent] with tab
  /// stops every [tabSize] cells.
  new(
    String raw, {
    this.indent = const IndentUnit.spaces(4),
    this.tabSize = 4,
  }) {
    _setRaw(raw);
  }

  /// The indent unit Tab, ⇧Tab and Return use.
  final IndentUnit indent;

  /// Tab stops, for ⇧Tab in a tab-indented file.
  final int tabSize;

  /// The logical text: breaks as `\n`.
  String text = '';

  /// One entry a break, in order: `'\n'` or `'\r\n'`.
  final List<String> _endings = [];

  /// The selection as (anchor, head).
  (int, int) selection = (0, 0);

  /// The marked text as (start, end); null when not composing.
  (int, int)? composing;

  /// Undo snapshots: the raw text and selection before each group.
  final List<(String, (int, int))> undo = [];

  /// Redo snapshots: the raw text and selection after each undone group.
  final List<(String, (int, int))> redo = [];

  bool _typing = false;
  int _lastCaret = -1;
  (String, (int, int))? _beforeCompose;

  /// The file's text, each line with its own terminator.
  String get raw {
    final b = StringBuffer();
    var i = 0;
    for (final line in text.split('\n')) {
      b.write(line);
      if (i < _endings.length) b.write(_endings[i]);
      i++;
    }
    return b.toString();
  }

  void _setRaw(String raw) {
    _endings.clear();
    final b = StringBuffer();
    for (var i = 0; i < raw.length; i++) {
      final c = raw.codeUnitAt(i);
      if (c == 0x0d && i + 1 < raw.length && raw.codeUnitAt(i + 1) == 0x0a) {
        _endings.add('\r\n');
        b.write('\n');
        i++;
      } else if (c == 0x0a) {
        _endings.add('\n');
        b.write('\n');
      } else {
        b.writeCharCode(c);
      }
    }
    text = b.toString();
  }

  /// The ending with more breaks; a tie takes line 0's; `\n` with none.
  String get dominantEnding {
    if (_endings.isEmpty) return '\n';
    final crlf = _endings.where((e) => e == '\r\n').length;
    final lf = _endings.length - crlf;
    if (crlf == lf) return _endings.first;
    return crlf > lf ? '\r\n' : '\n';
  }

  int _breaksBefore(int offset) {
    var n = 0;
    for (var i = 0; i < offset; i++) {
      if (text.codeUnitAt(i) == 0x0a) n++;
    }
    return n;
  }

  int _lineStart(int offset) =>
      offset == 0 ? 0 : text.lastIndexOf('\n', offset - 1) + 1;

  int _lineEnd(int offset) {
    final i = text.indexOf('\n', offset);
    return i < 0 ? text.length : i;
  }

  /// [s] with every `\r\n`, `\r` and `\n` as `\n`.
  static String _logical(String s) =>
      s.replaceAll('\r\n', '\n').replaceAll('\r', '\n');

  /// Replaces [from]..[to] with logical [insert], its breaks taking
  /// [ending].
  void _replace(int from, int to, String insert, String ending) {
    final k = _breaksBefore(from);
    final removed = _breaksBefore(to) - k;
    final added = '\n'.allMatches(insert).length;
    _endings
      ..removeRange(k, k + removed)
      ..insertAll(k, List.filled(added, ending));
    text = text.replaceRange(from, to, insert);
  }

  int _map(int pos, int from, int to, int len, {required bool after}) {
    if (pos < from) return pos;
    // At a replaced range's end the position follows the new text.
    if (pos > from && pos >= to) return pos - (to - from) + len;
    return after ? from + len : from;
  }

  void _mapSelection(int from, int to, int len) {
    _mapSelectionUnsnapped(from, to, len);
    _snapSelection();
  }

  /// Moves each selection end to a grapheme cluster boundary, as
  /// `CodeSelection.snapped` does: a caret to the nearer one (ties back),
  /// a range's start back and its end forward.
  void _snapSelection() {
    final (a, h) = selection;
    if (a == h) {
      final c = _snap(a, 0);
      selection = (c, c);
      return;
    }
    final s = _snap(a < h ? a : h, -1);
    final e = _snap(a < h ? h : a, 1);
    selection = a < h ? (s, e) : (e, s);
  }

  int _snap(int p, int toward) {
    if (p == 0 || p >= text.length) return p;
    final cluster = CharacterRange.at(text, p, p);
    final back = cluster.stringBeforeLength;
    if (back == p) return p;
    final forward = back + cluster.current.length;
    if (toward < 0) return back;
    if (toward > 0) return forward;
    return p - back <= forward - p ? back : forward;
  }

  void _mapSelectionUnsnapped(int from, int to, int len) {
    final (a, h) = selection;
    if (a == h) {
      final c = _map(a, from, to, len, after: false);
      selection = (c, c);
      return;
    }
    final s = a < h ? a : h;
    final e = a < h ? h : a;
    final ns = _map(s, from, to, len, after: true);
    final ne = _map(e, from, to, len, after: false);
    if (ne <= ns) {
      selection = (ne, ne);
    } else {
      selection = a < h ? (ns, ne) : (ne, ns);
    }
  }

  void _breakGroup() => _typing = false;

  void _record(String rawBefore, (int, int) selBefore, {int? typingAt}) {
    redo.clear();
    final joins = typingAt != null && _typing && typingAt == _lastCaret;
    if (!joins) undo.add((rawBefore, selBefore));
    _typing = typingAt != null;
    _lastCaret = selection.$2;
  }

  /// Applies [op] as the class comment states.
  void apply(Op op) {
    if (composing != null &&
        op is! ComposeUpdate &&
        op is! Commit &&
        op is! Cancel) {
      return;
    }
    final rawBefore = raw;
    final selBefore = selection;
    final (a, h) = selection;
    final s = a < h ? a : h;
    final e = a < h ? h : a;
    switch (op) {
      case Insert(:final at, text: final t):
        final p = resolveOffset(text, at);
        final ins = _logical(t);
        if (ins.isEmpty) return;
        _replace(p, p, ins, dominantEnding);
        _mapSelection(p, p, ins.length);
        _record(rawBefore, selBefore);
      case Delete(:final from, :final to):
        final x = resolveOffset(text, from);
        final y = resolveOffset(text, to);
        final f = x < y ? x : y;
        final t = x < y ? y : x;
        if (f == t) return;
        _replace(f, t, '', dominantEnding);
        _mapSelection(f, t, 0);
        _record(rawBefore, selBefore);
      case Replace(:final from, :final to, text: final t):
        final x = resolveOffset(text, from);
        final y = resolveOffset(text, to);
        final f = x < y ? x : y;
        final l = x < y ? y : x;
        final ins = _logical(t);
        if (f == l && ins.isEmpty) return;
        _replace(f, l, ins, dominantEnding);
        _mapSelection(f, l, ins.length);
        _record(rawBefore, selBefore);
      case TypeGrapheme(:final grapheme):
        _type(s, e, _logical(grapheme), rawBefore, selBefore);
      case Newline():
        _newline(s, e, rawBefore, selBefore);
      case Indent():
        _indent(s, e, rawBefore, selBefore);
      case Outdent():
        _outdent(s, e, rawBefore, selBefore);
      case Paste(text: final t):
        final ins = _logical(t);
        if (ins.isEmpty && s == e) return;
        _replace(s, e, ins, dominantEnding);
        selection = (s + ins.length, s + ins.length);
        _record(rawBefore, selBefore);
      case MoveCaret(:final at):
        final p = resolveOffset(text, at);
        _select((p, p));
      case SetSelection(:final anchor, :final head):
        _select((resolveOffset(text, anchor), resolveOffset(text, head)));
      case Undo():
        if (undo.isEmpty) return;
        redo.add((rawBefore, selBefore));
        final (r, sel) = undo.removeLast();
        _setRaw(r);
        selection = sel;
        _breakGroup();
      case Redo():
        if (redo.isEmpty) return;
        undo.add((rawBefore, selBefore));
        final (r, sel) = redo.removeLast();
        _setRaw(r);
        selection = sel;
        _breakGroup();
      case ComposeStart():
        _beforeCompose = (rawBefore, selBefore);
        composing = (s, s);
      case ComposeUpdate(text: final t):
        if (composing == null) return;
        final (cs, ce) = composing!;
        final f = cs == ce ? s : cs;
        final l = cs == ce ? e : ce;
        final ins = _logical(t);
        _replace(f, l, ins, dominantEnding);
        composing = (f, f + ins.length);
        selection = (f + ins.length, f + ins.length);
      case Commit(text: final t):
        if (composing == null) return;
        final (cs, ce) = composing!;
        final f = cs == ce ? s : cs;
        final l = cs == ce ? e : ce;
        final ins = _logical(t);
        _replace(f, l, ins, dominantEnding);
        composing = null;
        selection = (f + ins.length, f + ins.length);
        final (r0, sel0) = _beforeCompose!;
        _beforeCompose = null;
        if (raw == r0) {
          return;
        }
        final start = sel0.$1 < sel0.$2 ? sel0.$1 : sel0.$2;
        _record(r0, sel0, typingAt: start);
      case Cancel():
        if (composing == null) return;
        final (r0, sel0) = _beforeCompose!;
        _setRaw(r0);
        selection = sel0;
        composing = null;
        _beforeCompose = null;
      case External():
        _external(op);
      case Fold() || Unfold():
        return;
      case Save():
        _breakGroup();
    }
  }

  void _select((int, int) to) {
    if (to == selection) return;
    selection = to;
    _breakGroup();
  }

  void _type(int s, int e, String ins, String rawBefore, (int, int) sel) {
    _replace(s, e, ins, dominantEnding);
    selection = (s + ins.length, s + ins.length);
    _record(rawBefore, sel, typingAt: s);
  }

  void _newline(int s, int e, String rawBefore, (int, int) sel) {
    final lineStart = _lineStart(s);
    var lead = 0;
    while (lineStart + lead < s &&
        (text[lineStart + lead] == ' ' || text[lineStart + lead] == '\t')) {
      lead++;
    }
    final indentText = text.substring(lineStart, lineStart + lead);
    final k = _breaksBefore(e);
    final ending = k < _endings.length ? _endings[k] : dominantEnding;
    const pairs = {'{': '}', '(': ')', '[': ']'};
    final before = s > 0 ? text[s - 1] : '';
    final after = e < text.length ? text[e] : '';
    final split = pairs[before] == after && after.isNotEmpty;
    final middle = '\n$indentText${indent.text}';
    final ins = split ? '$middle\n$indentText' : '\n$indentText';
    _replace(s, e, ins, ending);
    final caret = s + (split ? middle.length : ins.length);
    selection = (caret, caret);
    _record(rawBefore, sel, typingAt: s);
  }

  /// The first offsets of the lines [s]..[e] covers, a last line reached
  /// only at column 0 left out.
  List<int> _coveredLines(int s, int e) {
    final starts = <int>[_lineStart(s)];
    var i = text.indexOf('\n', s);
    while (i >= 0 && i < e) {
      if (i + 1 < e || s == e) starts.add(i + 1);
      i = text.indexOf('\n', i + 1);
    }
    return starts;
  }

  void _indent(int s, int e, String rawBefore, (int, int) sel) {
    final ls = _lineStart(s);
    final oneLine = e <= _lineEnd(s);
    final whole = s == ls && e == _lineEnd(s) && s != e;
    if (s == e || (oneLine && !whole)) {
      _type(s, e, indent.text, rawBefore, sel);
      return;
    }
    final unit = indent.text;
    final starts = _coveredLines(s, e);
    for (final start in starts.reversed) {
      _replace(start, start, unit, dominantEnding);
    }
    int shift(int p) => p + unit.length * starts.where((st) => st <= p).length;
    final (a, h) = sel;
    selection = (shift(a), shift(h));
    _record(rawBefore, sel);
  }

  void _outdent(int s, int e, String rawBefore, (int, int) sel) {
    final starts = _coveredLines(s, e);
    final cut = <(int, int)>[];
    for (final start in starts) {
      var n = 0;
      if (start < text.length && text[start] == '\t') {
        n = 1;
      } else {
        final most = indent.tabs ? tabSize : indent.width;
        while (n < most && start + n < text.length && text[start + n] == ' ') {
          n++;
        }
      }
      if (n > 0) cut.add((start, n));
    }
    if (cut.isEmpty) return;
    for (final (start, n) in cut.reversed) {
      _replace(start, start + n, '', dominantEnding);
    }
    int shift(int p) {
      var q = p;
      for (final (start, n) in cut) {
        if (p >= start + n) {
          q -= n;
        } else if (p > start) {
          q -= p - start;
        }
      }
      return q;
    }

    final (a, h) = sel;
    selection = (shift(a), shift(h));
    _record(rawBefore, sel);
  }

  void _external(External op) {
    final lines = raw.split('\n');
    final lineCount = text.split('\n').length;
    final edit = op.resolve(lineCount);
    // Raw lines with their terminators, rebuilt line by line.
    final rawLines = <String>[];
    final r = raw;
    var start = 0;
    for (var i = 0; i < lines.length; i++) {
      final end = i < lines.length - 1 ? start + lines[i].length + 1 : r.length;
      rawLines.add(r.substring(start, end));
      start = end;
    }
    final joined = edit.rawLines.join();
    final starts = <int>[];
    final newTexts = <String>[];
    var from = 0;
    for (var i = joined.indexOf('\n'); i >= 0; i = joined.indexOf('\n', from)) {
      final cr = i > from && joined.codeUnitAt(i - 1) == 0x0D;
      starts.add(from);
      newTexts.add(joined.substring(from, cr ? i - 1 : i));
      from = i + 1;
    }
    final ended = newTexts.length;
    if (from < joined.length) {
      starts.add(from);
      newTexts.add(joined.substring(from));
    }
    final oldTexts = text.split('\n');
    bool same(int oldLine, int newLine) =>
        oldTexts[oldLine] == newTexts[newLine] &&
        (oldLine < lineCount - 1) == (newLine < ended);
    final n = newTexts.length;
    final most = min(edit.toLine - edit.fromLine, n);
    var p = 0;
    while (p < most && same(edit.fromLine + p, p)) {
      p++;
    }
    var q = 0;
    while (q < most - p && same(edit.toLine - 1 - q, n - 1 - q)) {
      q++;
    }
    final oldFrom = edit.fromLine + p;
    final oldTo = edit.toLine - q;
    final middle = joined.substring(
      p < n ? starts[p] : joined.length,
      n - q < n ? starts[n - q] : joined.length,
    );
    final (a, h) = selection;
    (int, int) lineCol(int p) {
      final line = _breaksBefore(p);
      return (line, p - _lineStart(p));
    }

    final changeStart = oldFrom < lineCount
        ? _offsetOfLine(oldFrom)
        : text.length;
    final changeEnd = oldTo < lineCount ? _offsetOfLine(oldTo) : text.length;
    final aLc = lineCol(a);
    final hLc = lineCol(h);
    final newRaw = [
      ...rawLines.sublist(0, edit.fromLine),
      ...edit.rawLines,
      ...rawLines.sublist(edit.toLine),
    ].join();
    final oldLength = text.length;
    _setRaw(newRaw);
    final newCount = text.split('\n').length - (lineCount - (oldTo - oldFrom));
    final delta = text.length - oldLength;
    // An edit running over an empty last line, its new text ending in a
    // break (or empty), leaves that line as it was: the text is the same
    // as the edit stopping above it, which is all the model's offsets
    // show. Replacing only that line inserts at the caret, which the
    // arriving text then lands before (A-D14).
    final keepsLast =
        oldTo == lineCount &&
        lines.last.isEmpty &&
        (middle.isEmpty || middle.endsWith('\n'));
    final to = keepsLast ? oldTo - 1 : oldTo;
    bool inside((int, int) lc) => lc.$1 >= oldFrom && lc.$1 < to;
    // The splice's new lines: the edit's, and the line after it, whose
    // start the change ends at (`ChangeSet.splices`).
    final spliced = newCount - (keepsLast ? 1 : 0) + (to < lineCount ? 1 : 0);
    int keep((int, int) lc) {
      final lines = text.split('\n');
      var line = lc.$1 < oldFrom + spliced ? lc.$1 : oldFrom + spliced - 1;
      if (line < oldFrom) line = oldFrom;
      if (line >= lines.length) line = lines.length - 1;
      final col = lc.$2 < lines[line].length ? lc.$2 : lines[line].length;
      return _offsetOfLine(line) + col;
    }

    int ordinary(int p, {required bool after}) {
      if (p < changeStart) return p;
      if (p > changeEnd) return p + delta;
      if (p == changeStart && p == changeEnd) {
        return after ? p + delta : p;
      }
      return p + delta;
    }

    final aIn = inside(aLc);
    final hIn = inside(hLc);
    if (a == h) {
      final c = aIn ? keep(aLc) : ordinary(a, after: true);
      selection = (c, c);
    } else if (aIn && hIn) {
      selection = (keep(aLc), keep(hLc));
    } else if (aIn || hIn) {
      final c = hIn ? keep(hLc) : ordinary(h, after: false);
      selection = (c, c);
    } else {
      final first = a < h;
      final ns = ordinary(first ? a : h, after: true);
      final ne = ordinary(first ? h : a, after: false);
      selection = first ? (ns, ne) : (ne, ns);
    }
    _snapSelection();
    undo.clear();
    redo.clear();
    _breakGroup();
  }

  int _offsetOfLine(int line) {
    var at = 0;
    for (var i = 0; i < line; i++) {
      at = text.indexOf('\n', at) + 1;
    }
    return at;
  }
}
