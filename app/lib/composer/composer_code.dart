import 'package:flutter/painting.dart';
import 'package:nushi/composer/composer_marks.dart';
import 'package:nushi/theme/theme.dart';

export 'package:nushi/composer/composer_marks.dart';

/// The code in [text] ([markRuns]' inline code and fenced blocks), in
/// order. An open backtick or fence isn't code yet, so typing one doesn't
/// turn the rest of the box into code.
List<MarkSpan> codeRuns(String text) => codeOf(markRuns(text));

/// The code among [marks].
List<MarkSpan> codeOf(List<MarkSpan> marks) => [
  for (final m in marks)
    if (m.kind == MarkKind.code ||
        m.kind == MarkKind.fence ||
        m.kind == MarkKind.indented)
      m,
];

/// One style over part of a text, merged over what's under it.
typedef SpanPaint = (int start, int end, TextStyle style);

/// Whether [m]'s markers show for [selection] and what an input method is
/// [composing]: the caret, either end of a selection, or either end of
/// what's being composed, in the construct or right next to it. Elsewhere
/// an inline construct's are hidden, as Obsidian's live preview hides
/// them, so a caret beside a marker always sees it, and one Backspace or
/// Delete never takes a character that isn't drawn (ADR 0160).
bool showsMarks(
  MarkSpan m,
  TextSelection selection, [
  TextRange composing = TextRange.empty,
]) {
  bool at(int offset) => m.start <= offset && offset <= m.end;
  return selection.isValid &&
          (at(selection.baseOffset) || at(selection.extentOffset)) ||
      composing.isValid && (at(composing.start) || at(composing.end));
}

/// [marks] painted in [base]'s place, as one layer for [paintedSpan]:
///
/// - inline code in the code font a size down, as the transcript's inline
///   code is, in its ink on its chip; a fenced block's lines in the code
///   font without the chip, its fence lines muted;
/// - bold, italic and strike as the transcript draws them, a link's text
///   in the link color, a heading's line in the heading weight, a quote's
///   in the quote's muted ink;
/// - an inline construct's markers muted while [selection] or
///   [composing] is in it or next to it ([showsMarks]) and hidden
///   otherwise; a line's prefix (a heading's
///   `#`s, a quote's `>`, a list's marker) and a fence's lines always
///   shown, muted.
///
/// Only the font's family, weight, slant and colors change: the box's line
/// height is fixed by its strut (a `TextField`'s default), so a line is as
/// tall as one of prose and the caret, the selection and the box's height
/// are where they'd be.
///
/// A hidden marker is still in the text, drawn at no size: it takes no
/// width and paints nothing, while what's sent, copied, undone and spell
/// checked is the text as typed, and the caret still steps over it.
List<SpanPaint> markPaints(
  List<MarkSpan> marks,
  TextStyle base,
  NushiTheme theme, {
  TextSelection selection = const TextSelection.collapsed(offset: -1),
  TextRange composing = TextRange.empty,
}) {
  if (marks.isEmpty) return const [];
  final t = theme.t;
  final mono = TextStyle(
    fontFamily: theme.codeFamily,
    fontFamilyFallback: theme.codeFallback,
    fontSize: (base.fontSize ?? 13) * 0.92,
    fontFeatures: const [
      FontFeature.disable('liga'),
      FontFeature.disable('calt'),
    ],
  );
  final inline = mono.copyWith(
    color: t.inlineCodeText,
    backgroundColor: t.inlineCode,
  );
  final tick = inline.copyWith(color: t.textMuted);
  final muted = TextStyle(color: t.textMuted);
  // No size and no spacing: the box's text inherits the theme's letter
  // spacing, which a glyph of no size would still take.
  // design: a marker kept in the text but not drawn.
  const gone = TextStyle(fontSize: 0, letterSpacing: 0);
  // A fence's lines at the box's size: a code font's backticks, a size
  // down, read as faint specks.
  final fence = mono.copyWith(fontSize: base.fontSize, color: t.textMuted);
  // Bolder than the box's text, also when it's semibold, as the
  // transcript's strong is.
  final heavy = (base.fontWeight ?? FontWeight.normal).value >= 600
      ? FontWeight.w800
      : FontWeight.w600;
  final paints = <SpanPaint>[];
  for (final m in marks) {
    final (from, to) = (m.start + m.open, m.end - m.close);
    final body = switch (m.kind) {
      MarkKind.code => inline,
      MarkKind.fence || MarkKind.indented => mono,
      MarkKind.bold => TextStyle(fontWeight: heavy),
      MarkKind.italic => const TextStyle(fontStyle: FontStyle.italic),
      MarkKind.boldItalic => TextStyle(
        fontWeight: heavy,
        fontStyle: FontStyle.italic,
      ),
      MarkKind.strike => const TextStyle(
        decoration: TextDecoration.lineThrough,
      ),
      MarkKind.link => TextStyle(color: t.link),
      MarkKind.heading => const TextStyle(fontWeight: FontWeight.w600),
      MarkKind.quote => muted,
      MarkKind.list => null,
    };
    final shown = switch (m.kind) {
      MarkKind.code => tick,
      MarkKind.fence => fence,
      _ => muted,
    };
    final marker = !m.kind.hides || showsMarks(m, selection, composing)
        ? shown
        : m.kind == MarkKind.code
        ? tick.merge(gone)
        : gone;
    if (m.open > 0) paints.add((m.start, from, marker));
    if (body != null && from < to) paints.add((from, to, body));
    if (m.close > 0) paints.add((to, m.end, marker));
  }
  return _flat(paints);
}

/// [markPaints] of one box, kept while nothing they depend on changes: the
/// constructs, the style, the theme and whose markers show. A caret moving
/// through prose, or within one construct, paints nothing again, so a long
/// paste costs a pass over its constructs a move, not a repaint of each.
class KeptPaints {
  List<MarkSpan>? _marks;
  TextStyle? _base;
  NushiTheme? _theme;
  List<int> _shown = const [];
  List<SpanPaint> _paints = const [];

  /// [markPaints] of [marks] for [selection] and [composing], painted
  /// again only when they'd differ.
  List<SpanPaint> of(
    List<MarkSpan> marks,
    TextStyle base,
    NushiTheme theme,
    TextSelection selection, [
    TextRange composing = TextRange.empty,
  ]) {
    final shown = [
      for (var i = 0; i < marks.length; i++)
        if (marks[i].kind.hides && showsMarks(marks[i], selection, composing))
          i,
    ];
    if (identical(marks, _marks) &&
        base == _base &&
        theme == _theme &&
        _same(shown, _shown)) {
      return _paints;
    }
    _marks = marks;
    _base = base;
    _theme = theme;
    _shown = shown;
    return _paints = markPaints(
      marks,
      base,
      theme,
      selection: selection,
      composing: composing,
    );
  }

  static bool _same(List<int> a, List<int> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}

/// [paints] (each over those before it, overlapping where constructs nest)
/// as one ordered layer that doesn't overlap: each stretch between two
/// edges in the styles over it merged in order. What's open at once is
/// only as many as constructs nest, so this costs about a sort.
List<SpanPaint> _flat(List<SpanPaint> paints) {
  final order = List.generate(paints.length, (i) => i)
    ..sort((a, b) => paints[a].$1 - paints[b].$1);
  final cuts = <int>{
    for (final (start, end, _) in paints) ...[start, end],
  }.toList()..sort();
  final open = <int>[];
  final flat = <SpanPaint>[];
  var next = 0;
  for (var c = 0; c + 1 < cuts.length; c++) {
    final (from, to) = (cuts[c], cuts[c + 1]);
    open.removeWhere((i) => paints[i].$2 <= from);
    while (next < order.length && paints[order[next]].$1 <= from) {
      final i = order[next++];
      if (paints[i].$2 <= from) continue;
      var at = open.length;
      while (at > 0 && open[at - 1] > i) {
        at--;
      }
      open.insert(at, i);
    }
    if (open.isEmpty) continue;
    var style = paints[open.first].$3;
    for (final i in open.skip(1)) {
      style = _over(style, paints[i].$3);
    }
    flat.add((from, to, style));
  }
  return flat;
}

/// [text] as spans under [style], each of [layers]' paints merged over the
/// layers before it. A layer's paints are in order and don't overlap.
TextSpan paintedSpan(
  String text,
  TextStyle? style,
  List<List<SpanPaint>> layers,
) {
  final cuts = <int>{0, text.length};
  for (final layer in layers) {
    for (final (start, end, _) in layer) {
      cuts
        ..add(start)
        ..add(end);
    }
  }
  final at = cuts.toList()..sort();
  final next = List.filled(layers.length, 0);
  final spans = <TextSpan>[];
  for (var i = 0; i + 1 < at.length; i++) {
    final (from, to) = (at[i], at[i + 1]);
    if (from == to) continue;
    TextStyle? painted;
    for (var l = 0; l < layers.length; l++) {
      final layer = layers[l];
      while (next[l] < layer.length && layer[next[l]].$2 <= from) {
        next[l]++;
      }
      if (next[l] < layer.length && layer[next[l]].$1 <= from) {
        final over = layer[next[l]].$3;
        painted = painted == null ? over : _over(painted, over);
      }
    }
    spans.add(TextSpan(text: text.substring(from, to), style: painted));
  }
  return TextSpan(style: style, children: spans);
}

/// [above] merged over [below], their lines kept both: a flagged word's or
/// a composed one's underline doesn't take a strike's line through away,
/// as a plain merge would.
TextStyle _over(TextStyle below, TextStyle above) {
  final merged = below.merge(above);
  final (a, b) = (below.decoration, above.decoration);
  if (a == null || b == null || a == b) return merged;
  return merged.copyWith(decoration: TextDecoration.combine([a, b]));
}
