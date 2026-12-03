import 'dart:math';

import 'package:characters/characters.dart';
import 'package:sumi/src/state/model.dart';
import 'package:sumi/src/testing/fixtures.dart';

/// One step of a seeded run (A.15), applied alike to the `TextModel`
/// oracle and to a `CodeModel` by the fuzz driver. Positions are seeds,
/// resolved against the text at the time the op runs ([resolveOffset],
/// [resolveLine]), so a list of ops replays on any text.
sealed class Op {
  const new();
}

/// Inserts [text] at a resolved offset (an `api` transaction).
final class Insert extends Op {
  /// [text] at [at].
  const new(this.at, this.text);

  /// The offset seed.
  final int at;

  /// The text.
  final String text;

  @override
  String toString() => 'Insert($at, ${_lit(text)})';
}

/// Deletes between two resolved offsets (an `api` transaction).
final class Delete extends Op {
  /// From [from] to [to], either order.
  const new(this.from, this.to);

  /// An offset seed.
  final int from;

  /// An offset seed.
  final int to;

  @override
  String toString() => 'Delete($from, $to)';
}

/// Replaces between two resolved offsets with [text] (`api`).
final class Replace extends Op {
  /// [from] to [to] becomes [text].
  const new(this.from, this.to, this.text);

  /// An offset seed.
  final int from;

  /// An offset seed.
  final int to;

  /// The text.
  final String text;

  @override
  String toString() => 'Replace($from, $to, ${_lit(text)})';
}

/// Types one grapheme over the selection (`type`).
final class TypeGrapheme extends Op {
  /// Types [grapheme].
  const new(this.grapheme);

  /// The grapheme.
  final String grapheme;

  @override
  String toString() => 'TypeGrapheme(${_lit(grapheme)})';
}

/// Return: `insertNewlineAndIndent`.
final class Newline extends Op {
  /// Return.
  const new();

  @override
  String toString() => 'Newline()';
}

/// Tab: `indentLines`.
final class Indent extends Op {
  /// Tab.
  const new();

  @override
  String toString() => 'Indent()';
}

/// ⇧Tab: `outdentLines`.
final class Outdent extends Op {
  /// ⇧Tab.
  const new();

  @override
  String toString() => 'Outdent()';
}

/// Pastes [text] over the selection (`paste`; breaks per A.5).
final class Paste extends Op {
  /// Pastes [text].
  const new(this.text);

  /// The text, its breaks of any kind.
  final String text;

  @override
  String toString() => 'Paste(${_lit(text)})';
}

/// Puts a caret at a resolved offset (`select`).
final class MoveCaret extends Op {
  /// A caret at [at].
  const new(this.at);

  /// The offset seed.
  final int at;

  @override
  String toString() => 'MoveCaret($at)';
}

/// Selects from one resolved offset to another (`select`).
final class SetSelection extends Op {
  /// From [anchor] to [head].
  const new(this.anchor, this.head);

  /// The anchor seed.
  final int anchor;

  /// The head seed.
  final int head;

  @override
  String toString() => 'SetSelection($anchor, $head)';
}

/// ⌘Z.
final class Undo extends Op {
  /// ⌘Z.
  const new();

  @override
  String toString() => 'Undo()';
}

/// ⇧⌘Z.
final class Redo extends Op {
  /// ⇧⌘Z.
  const new();

  @override
  String toString() => 'Redo()';
}

/// Starts composing at the selection (nothing marked yet). Ignored while
/// composing.
final class ComposeStart extends Op {
  /// Starts composing.
  const new();

  @override
  String toString() => 'ComposeStart()';
}

/// Replaces the marked text (or, with none, the selection) with [text],
/// marked, the caret at its end (`compose`, not recorded). Ignored when
/// not composing.
final class ComposeUpdate extends Op {
  /// Marks [text].
  const new(this.text);

  /// The marked text.
  final String text;

  @override
  String toString() => 'ComposeUpdate(${_lit(text)})';
}

/// Commits the composition as [text]: the net change since composing
/// started joins the typing group. Ignored when not composing.
final class Commit extends Op {
  /// Commits [text].
  const new(this.text);

  /// The committed text.
  final String text;

  @override
  String toString() => 'Commit(${_lit(text)})';
}

/// Cancels the composition: the marked text goes, nothing is recorded.
/// Ignored when not composing.
final class Cancel extends Op {
  /// Cancels.
  const new();

  @override
  String toString() => 'Cancel()';
}

/// A change from disk (`applyExternal`); ignored while composing (the
/// model throws then, CM3). Lines resolve with [resolveLine].
final class External extends Op {
  /// [edits], their lines seeds.
  const new(this.edits);

  /// The edits; `fromLine` and `toLine` are seeds, `rawLines` exact.
  final List<LineEdit> edits;

  /// The one edit applied: the first, its lines resolved against
  /// [lineCount] (from in `0..lineCount - 1`, to in `from..lineCount`); a
  /// last raw line without a terminator gains `\n` unless it lands at the
  /// document's end.
  LineEdit resolve(int lineCount) {
    final e = edits.first;
    final from = resolveLine(e.fromLine, lineCount);
    final to = from + e.toLine.abs() % (lineCount - from + 1);
    final raw = [...e.rawLines];
    if (raw.isNotEmpty && to < lineCount && !raw.last.endsWith('\n')) {
      raw[raw.length - 1] = '${raw.last}\n';
    }
    return (fromLine: from, toLine: to, rawLines: raw);
  }

  @override
  String toString() {
    final items = [
      for (final e in edits) _edit(e.fromLine, e.toLine, e.rawLines),
    ];
    return 'External([${items.join(', ')}])';
  }
}

/// Folds the innermost range holding a resolved line (`CodeModel.fold`).
/// Changes neither text, selection nor history in the oracle.
final class Fold extends Op {
  /// Folds at [line].
  const new(this.line);

  /// The line seed.
  final int line;

  @override
  String toString() => 'Fold($line)';
}

/// Unfolds at a resolved line (`CodeModel.unfold`); text and selection
/// unchanged.
final class Unfold extends Op {
  /// Unfolds at [line].
  const new(this.line);

  /// The line seed.
  final int line;

  @override
  String toString() => 'Unfold($line)';
}

/// Saves: `markSaved` with the current document; breaks the typing group.
final class Save extends Op {
  /// Saves.
  const new();

  @override
  String toString() => 'Save()';
}

/// Which ops a run draws.
enum OpMix {
  /// Every op, weighted.
  all,

  /// Only text and selection ops: no compose, external, fold or save.
  text,
}

/// [seed] resolved to an offset in [text] (`0..text.length`), moved back
/// to the cluster boundary at or before it, so no op splits a cluster or a
/// surrogate pair. [text] is the logical text.
int resolveOffset(String text, int seed) {
  final at = seed.abs() % (text.length + 1);
  if (at == 0 || at == text.length) return at;
  return CharacterRange.at(text, at).stringBeforeLength;
}

/// [seed] resolved to a line in `0..lineCount - 1`.
int resolveLine(int seed, int lineCount) => seed.abs() % lineCount;

/// The text pool ops draw inserted text from (A.15): ASCII, breaks of
/// every kind, tabs, kana, kanji, full-width and half-width forms,
/// combining sequences, emoji with ZWJ, flags and VS16, zero-width and
/// control characters, right-to-left and complex scripts. The 100,000-unit
/// line is [longLine], which [ops] inserts or pastes about once in 200 ops
/// (kept out of this list so the common picks stay cheap).
const List<String> textPool = [
  'let x = 1;',
  'fn(a, b) {',
  '}',
  '  return y;',
  '\n',
  '\r\n',
  '\r',
  '\t',
  'かなの文',
  '日本語',
  'ＡＢ１',
  'ｶﾞ',
  'é',
  'é',
  '👩‍💻',
  '🇯🇵🇫🇷',
  '❤️',
  '​',
  '﻿',
  '\u0000',
  'مرحبا',
  'שלום',
  'नमस्ते',
  'สวัสดี',
  'a\nb\r\nc',
  '{\n}',
];

/// The pool's 100,000-unit line (A.15): `oneLine(100000)`, over 4,096
/// units, so the document keeps it in chunks.
final String longLine = oneLine(longLineUnits);

/// The length of [longLine].
const int longLineUnits = 100000;

/// [count] ops from `Random(seed)`, weighted by [mix]. Seeded only: the same
/// arguments give the same list on every compiler. One op in 200 inserts
/// or pastes [longLine].
List<Op> ops(int seed, int count, {OpMix mix = OpMix.all}) {
  final r = Random(seed);
  String pick() => textPool[r.nextInt(textPool.length)];
  String grapheme() {
    final g = pick().characters;
    return g.elementAt(r.nextInt(g.length));
  }

  int at() => r.nextInt(1 << 30);
  final out = <Op>[];
  while (out.length < count) {
    final draw = r.nextInt(200);
    if (draw == 199) {
      out.add(r.nextBool() ? Insert(at(), longLine) : Paste(longLine));
      continue;
    }
    final roll = draw ~/ 2;
    final op = switch (roll) {
      < 12 => Insert(at(), pick()),
      < 20 => Delete(at(), at()),
      < 25 => Replace(at(), at(), pick()),
      < 42 => TypeGrapheme(grapheme()),
      < 48 => const Newline(),
      < 51 => const Indent(),
      < 54 => const Outdent(),
      < 58 => Paste('${pick()}${pick()}'),
      < 64 => MoveCaret(at()),
      < 68 => SetSelection(at(), at()),
      < 73 => const Undo(),
      < 76 => const Redo(),
      < 79 => const ComposeStart(),
      < 82 => ComposeUpdate(grapheme()),
      < 84 => Commit(grapheme()),
      < 85 => const Cancel(),
      < 90 => External([
        (
          fromLine: at(),
          toLine: r.nextInt(3),
          rawLines: [for (var i = r.nextInt(3); i > 0; i--) '${pick()}\n'],
        ),
      ]),
      < 94 => Fold(at()),
      < 97 => Unfold(at()),
      _ => const Save(),
    };
    if (mix == OpMix.text &&
        (op is ComposeStart ||
            op is ComposeUpdate ||
            op is Commit ||
            op is Cancel ||
            op is External ||
            op is Fold ||
            op is Unfold ||
            op is Save)) {
      continue;
    }
    out.add(op);
  }
  return out;
}

String _edit(int from, int to, List<String> raw) {
  final lines = raw.map(_lit).join(', ');
  return '(fromLine: $from, toLine: $to, rawLines: [$lines])';
}

/// [s] as a Dart string literal, every unit outside printable ASCII
/// escaped, so a printed op list pastes back as source.
String _lit(String s) {
  if (identical(s, longLine) || (s.length == longLineUnits && s == longLine)) {
    return 'longLine';
  }
  final b = StringBuffer("'");
  for (final u in s.codeUnits) {
    if (u >= 0x20 && u < 0x7f && u != 0x27 && u != 0x5c && u != 0x24) {
      b.writeCharCode(u);
    } else {
      b.write('\\u{${u.toRadixString(16)}}');
    }
  }
  b.write("'");
  return b.toString();
}
