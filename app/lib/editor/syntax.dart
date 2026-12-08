import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';

import 'package:diff_view/diff_view.dart';
import 'package:find/find.dart' show Query;
import 'package:flutter/widgets.dart';
import 'package:nushi/changes/diff_find.dart';
import 'package:nushi/editor/syntax_languages.dart';
import 'package:nushi/theme/contrast.dart';
import 'package:nushi/theme/theme.dart';
import 'package:re_highlight/re_highlight.dart';

/// highlight.js's scopes, as the common languages emit them, to the
/// captures they take; a dotted scope not listed takes its parent's
/// (`title.function` is `title`'s). null is plain: a string's
/// interpolation, operators. A scope not listed at all (`function` and
/// `class` around a declaration, an embedded `language:markdown`) takes
/// the capture of the scope it's in.
const Map<String, Capture?> _scopes = {
  'keyword': Capture.keyword,
  'built_in': Capture.keyword,
  'literal': Capture.keyword,
  'variable.language': Capture.keyword,
  'char.escape': Capture.keyword,
  'template-tag': Capture.keyword,
  'template-variable': Capture.keyword,
  'section': Capture.keyword,
  'bullet': Capture.keyword,
  'title': Capture.declaration,
  'title.function.invoke': null,
  'title.class.inherited': Capture.type,
  'link': Capture.declaration,
  'type': Capture.type,
  'string': Capture.string,
  'meta-string': Capture.string,
  'meta.string': Capture.string,
  'code': Capture.string,
  'subst': null,
  'number': Capture.number,
  'regexp': Capture.regexp,
  'variable.constant': Capture.constant,
  'variable': Capture.field,
  'property': Capture.field,
  'attr': Capture.field,
  'attribute': Capture.field,
  'symbol': Capture.symbol,
  'params': Capture.parameter,
  'meta': Capture.meta,
  'tag': Capture.tag,
  'name': Capture.tag,
  'selector-tag': Capture.tag,
  'selector-class': Capture.tag,
  'selector-id': Capture.tag,
  'selector-attr': Capture.tag,
  'selector-pseudo': Capture.tag,
  'comment': Capture.comment,
  'quote': Capture.comment,
  'doctag': Capture.docTag,
  'operator': null,
  'punctuation': null,
};

/// diff_view's capture names, by capture id ([Capture.index]).
final List<String> syntaxCaptures = [
  for (final c in Capture.values) c.name,
  _findCapture,
  _findNowCapture,
];

/// The captures of a find's hits in a diff, past the syntax's own.
const _findCapture = 'find';
const _findNowCapture = 'findNow';

/// Whether [scope] is listed (itself or a parent), and its capture.
(bool, Capture?) _lookup(String scope) {
  var s = scope;
  while (true) {
    if (_scopes.containsKey(s)) return (true, _scopes[s]);
    final dot = s.lastIndexOf('.');
    if (dot < 0) return (false, null);
    s = s.substring(0, dot);
  }
}

/// Highlights a code block in a language over its style, in [t]'s colors
/// (a diff's), or gives null for a language highlight.js doesn't know, or
/// a block over [maxBlock] characters. The same function for the same [t],
/// since code blocks are kept by it.
TextSpan? Function(String language, String code, TextStyle style)
codeHighlighter(Tokens t) =>
    _highlighters[t] ??= (language, code, style) =>
        _highlightCode(t, language, code, style);

final _highlighters = <Tokens, TextSpan? Function(String, String, TextStyle)>{};

TextSpan? _highlightCode(
  Tokens t,
  String language,
  String code,
  TextStyle style,
) {
  if (code.length > maxBlock || _highlight.getLanguage(language) == null) {
    return null;
  }
  final spans = _Spans();
  _highlight.highlight(code: code, language: language).render(spans);
  final s = spans.out;
  final children = <TextSpan>[];
  var at = 0;
  for (var i = 0; i < s.length; i += 3) {
    if (s[i] > at) children.add(TextSpan(text: code.substring(at, s[i])));
    final ink = t.ink(Capture.values[s[i + 2]]);
    children.add(
      TextSpan(
        text: code.substring(s[i], s[i] + s[i + 1]),
        style: TextStyle(
          color: ink.color,
          fontStyle: ink.italic ? FontStyle.italic : null,
          fontWeight: ink.bold ? FontWeight.w700 : null,
        ),
      ),
    );
    at = s[i] + s[i + 1];
  }
  if (at < code.length) children.add(TextSpan(text: code.substring(at)));
  return TextSpan(style: style, children: children);
}

/// Past this many characters a side isn't highlighted.
const _maxText = 200000;

/// Past this many characters a message's code block shows plain: it's
/// highlighted on the UI thread (20,000 took about 55 ms in a debug test,
/// ```console a little more, 200,000 1.5 s).
const maxBlock = 20000;

/// The grammars [_highlight] has, by their keys.
final Map<String, Mode> _languages = syntaxLanguages;

final Highlight _highlight = _highlighter();

Highlight _highlighter() {
  final h = Highlight()..registerLanguages(_languages);
  syntaxAliases.forEach((language, tags) => h.registerAliases(tags, language));
  return h;
}

/// Each grammar's key, by the grammar.
final Map<Mode, String> _keys = Map.identity()
  ..addEntries(_languages.entries.map((e) => MapEntry(e.value, e.key)));

/// [language]'s grammar's own key, its aliases resolved (`markdown` for
/// `md`, `python` for `py`): the id sumi's fold profiles know a language
/// by. [language] as given when there's no grammar for it.
String languageKey(String language) =>
    _keys[_highlight.getLanguage(language)] ?? language;

/// A code block's language by name ("Ruby" for `rb`), if there's a grammar
/// of its own; else the tag as written.
String languageName(String tag) => switch (tag) {
  'mermaid' => 'Mermaid',
  _ when syntaxAliases.values.any((a) => a.contains(tag.toLowerCase())) => tag,
  _ => _highlight.getLanguage(tag)?.name ?? tag,
};

/// The language of [path] by its extension (or name: `Makefile`), if
/// there's one for it.
String? languageOf(String path) {
  final name = path.split('/').last;
  final dot = name.lastIndexOf('.');
  for (final n in [if (dot >= 0) name.substring(dot + 1), name]) {
    if (_highlight.getLanguage(n) != null) return n.toLowerCase();
  }
  return null;
}

/// The language of a file at [path] holding [text]: by its extension when
/// it has one there's a grammar for, else by its first line's `#!`
/// ([shebangLanguage]: `scripts/deploy`, whose name could be anything),
/// else by its name when that's surely code ([codeNames]: `Dockerfile`) or
/// a dotfile's (`.envrc`), else plain text.
String? sourceLanguage(String path, String text) {
  final name = path.split('/').last;
  final dot = name.lastIndexOf('.');
  if (dot > 0) {
    if (languageOf(path) case final language?) return language;
  }
  if (shebangLanguage(text) case final language?) return language;
  return dot == 0 || codeNames.contains(name) ? languageOf(path) : null;
}

/// The syntax spans of each line of [old] and [neu] in [language], each side
/// highlighted as a whole, so multi-line strings and comments come out
/// right. Off the UI thread; null for a side too large to highlight.
Future<List<List<Uint32List?>?>> highlightSides(
  String language,
  String old,
  String neu,
) => Isolate.run(() {
  final h = _highlighter();
  return [
    for (final text in [old, neu]) _lines(h, language, text),
  ];
});

List<Uint32List?>? _lines(Highlight h, String language, String text) =>
    text.length > _maxText ? null : _lineSpans(h, language, text);

/// The syntax spans of each line of [text] (split at `\n`) in [language],
/// highlighted as a whole as [highlightSides] does each side, on this
/// isolate's highlighter and with no cap; all null for a language it has
/// no grammar for. For a highlighter that runs off the UI thread already.
List<Uint32List?> textLineSpans(String language, String text) =>
    _highlight.getLanguage(language) == null
    ? List.filled('\n'.allMatches(text).length + 1, null)
    : _lineSpans(_highlight, language, text);

List<Uint32List?> _lineSpans(Highlight h, String language, String text) {
  final spans = _Spans();
  h.highlight(code: text, language: language).render(spans);
  final s = spans.out;
  final out = <Uint32List?>[];
  var start = 0;
  var k = 0;
  for (final line in text.split('\n')) {
    final end = start + line.length;
    while (k < s.length && s[k] + s[k + 1] <= start) {
      k += 3;
    }
    final mine = <int>[];
    for (var j = k; j < s.length && s[j] < end; j += 3) {
      final a = max(s[j], start);
      final b = min(s[j] + s[j + 1], end);
      if (b > a) mine.addAll([a - start, b - a, s[j + 2]]);
    }
    out.add(mine.isEmpty ? null : Uint32List.fromList(mine));
    start = end + 1;
  }
  return out;
}

/// Collects `(start, length, capture)` triples over the whole text, in
/// order: a text run takes the capture of the innermost scope it's in that
/// is listed in [_scopes].
class _Spans implements HighlightRenderer {
  final out = <int>[];
  final _in = <Capture?>[];
  var _at = 0;

  @override
  void addText(String text) {
    if (_in.lastOrNull case final c?) {
      final n = out.length;
      // The same capture just before (a scope's text split by a plain
      // child's): one span.
      if (n > 0 && out[n - 1] == c.index && out[n - 3] + out[n - 2] == _at) {
        out[n - 2] += text.length;
      } else {
        out.addAll([_at, text.length, c.index]);
      }
    }
    _at += text.length;
  }

  @override
  void openNode(DataNode node) {
    final (listed, c) = switch (node.scope) {
      final s? => _lookup(s),
      null => (false, null),
    };
    _in.add(listed ? c : _in.lastOrNull);
  }

  @override
  void closeNode(DataNode node) => _in.removeLast();
}

/// `lines` with syntax spans once they're in (`highlight`), for
/// a diff view that is shown before they are.
class SyntaxLines implements DiffLineSource {
  new(MemoryLineSource lines, int oldCount, int newCount)
    : _sides = [
        for (final (side, n) in [
          (PaneSide.old, oldCount),
          (PaneSide.neu, newCount),
        ])
          [for (var i = 0; i < n; i++) lines.lineAt(side, i)!],
      ];

  final List<List<DiffLine>> _sides;
  final _listeners = <void Function()>[];
  Query? _query;
  DiffHit? _now;
  // The lines with a find's hits on them, as drawn, made as the view asks
  // for them: each line in sight finds its own with the query, so a large
  // diff's tens of thousands of matches are neither listed nor drawn.
  final _marked = <(PaneSide, int), DiffLine>{};

  /// Marks a find's hits of [query], [now] the current one (none clears
  /// them). The same query again, a step: only the lines the current one
  /// left and came to are drawn again.
  void mark(Query? query, DiffHit? now) {
    final q = query == null || query.isEmpty ? null : query;
    if (q == _query) {
      for (final h in [_now, now]) {
        if (h != null) _marked.remove((h.side, h.line));
      }
    } else {
      _query = q;
      _marked.clear();
    }
    _now = now;
    _tell();
  }

  /// Line [line] of [side] drawn with its hits of [query], if it has any,
  /// counted ([linesMarked]).
  DiffLine _markHits(DiffLine plain, PaneSide side, int line, Query query) {
    final hits = [
      for (final (start, end) in query.hitsIn(plain.text))
        (side: side, line: line, start: start, length: end - start),
    ];
    if (hits.isEmpty) return plain;
    linesMarked++;
    return markHits(
      plain,
      hits,
      _now,
      mark: Capture.values.length,
      markNow: Capture.values.length + 1,
    );
  }

  /// The lines drawn with a find's hits since a test last set it to 0.
  @visibleForTesting
  static int linesMarked = 0;

  void _tell() {
    for (final l in List.of(_listeners)) {
      l();
    }
  }

  /// Gives the lines their spans, by side (null leaves a side plain).
  void highlight(List<List<Uint32List?>?> spans) {
    for (final side in PaneSide.values) {
      final s = spans[side.index];
      if (s == null) continue;
      _sides[side.index] = [
        for (final l in _sides[side.index])
          if (l.line < s.length && s[l.line] != null)
            DiffLine(
              line: l.line,
              text: l.text,
              kind: l.kind,
              block: l.block,
              ending: l.ending,
              inner: l.inner,
              syntax: s[l.line],
            )
          else
            l,
      ];
    }
    _marked.clear();
    _tell();
  }

  /// Line [line] of [side] as it is, without a find's marks.
  DiffLine? plainAt(PaneSide side, int line) =>
      _sides[side.index].elementAtOrNull(line);

  @override
  DiffLine? lineAt(PaneSide side, int line) {
    final plain = plainAt(side, line);
    final query = _query;
    if (plain == null || query == null) return plain;
    return _marked[(side, line)] ??= _markHits(plain, side, line, query);
  }

  @override
  void prefetch(PaneSide side, ModelSpan span) {}

  @override
  Future<List<DiffLine>> load(PaneSide side, ModelSpan span) => Future.value([
    for (var i = span.start; i < span.end; i++) lineAt(side, i)!,
  ]);

  @override
  void addListener(void Function() listener) => _listeners.add(listener);

  @override
  void removeListener(void Function() listener) => _listeners.remove(listener);
}

/// The floor of the contrast code keeps on a diff's changed line or
/// changed word, in every theme (ADR 0086's amendment). A theme's syntax
/// colours are published for its plain background; on a change's tint the
/// dimmest of them can all but vanish (Tokyo Night's comment on its
/// changed-word teal read about 1.1:1). On a tint a run keeps the contrast
/// it has on the plain background, up to this floor, by its lightness
/// alone (`diff_view`'s `minTextContrast`): a comment there reads as the
/// theme's comments read everywhere, and a colour keeps its hue. 3:1 is
/// WCAG's floor for large text and for what must be seen; 4.5 would
/// recolour most of a light set's code even where it reads.
const double codeOnTintContrast = 3;

/// Code's colour on a find's mark in a code block (`TextMarks.ink`): the
/// same rule as on a diff's tint, for the fills Nushi paints itself
/// (issue 117).
Color codeOnMark(Color color, Color fill, Color background) =>
    codeOn(color, fill, background: background, floor: codeOnTintContrast);

/// The diff theme for [t]: its diff colors, with the transcript's code
/// colors. A removed line in one column is red, the way an inserted one is
/// green: side by side its grey sits across from its replacement, but one
/// above the other it reads like a hover band. Given [surface], that is its
/// background, gutter and divider: the fill it sits on, and each line's and
/// ribbon's fill is as far off it as the theme's is off the theme's own
/// background, so a change shows as well on code's surface as on a pane
/// (a light set's grey for a deleted line is about its `codeBlock`).
///
/// Its code is set in [family], a picked code font (ADR 0114), the bundled
/// one after it; in the bundled one without.
DiffThemeData diffTheme(Tokens t, {Color? surface, String? family}) {
  final d = t.diff;
  final dark = t.brightness == Brightness.dark;
  final background = surface ?? d.background;
  Color removed(double a) =>
      Color.alphaBlend(t.crashed.withValues(alpha: a), background);
  Color on(Color c) => surface == null
      ? c
      : Color.from(
          alpha: 1,
          red: (c.r + surface.r - d.background.r).clamp(0, 1),
          green: (c.g + surface.g - d.background.g).clamp(0, 1),
          blue: (c.b + surface.b - d.background.b).clamp(0, 1),
        );
  return DiffThemeData(
    fontFamily: family ?? NushiTheme.codeFont,
    fontFamilyFallback: [
      if (family != null) NushiTheme.codeFont,
      'Menlo',
      'monospace',
    ],
    brightness: t.brightness,
    background: background,
    text: d.text,
    gutterBackground: surface ?? d.gutterBackground,
    gutterText: d.gutterText,
    gutterTextChanged: d.gutterTextChanged,
    insertedLine: on(d.insertedLine),
    insertedWord: on(d.insertedWord),
    deletedLine: on(d.deletedLine),
    deletedWord: on(d.deletedWord),
    unifiedDeletedLine: removed(dark ? 0.16 : 0.12),
    unifiedDeletedWord: removed(dark ? 0.32 : 0.26),
    modifiedLine: on(d.modifiedLine),
    modifiedWord: on(d.modifiedWord),
    ribbonInserted: on(d.ribbonInserted),
    ribbonDeleted: on(d.ribbonDeleted),
    ribbonModified: on(d.ribbonModified),
    dividerBackground: surface ?? d.dividerBackground,
    selection: d.selection,
    selectionOverCap: d.selectionOverCap,
    // Selected code in the theme's own selection colour where it
    // publishes one (Tokyo Night's bg_visual: the accent's tint made Day's
    // blue code unreadable, and a selected changed line looked like a
    // changed word). Else the app's, a step stronger than prose's, as the
    // line tints under it (a changed line's is the accent's own hue in
    // several themes) left it faint at the transcript's 0.3; on a light
    // set a little less, as at 0.45 Latte's text fell under 3:1 over it.
    // Both a tint, so a changed word's colour shows through
    // (`diff_selection_look_test`).
    textSelection:
        d.textSelection ?? t.textSelection.withValues(alpha: dark ? 0.45 : 0.4),
    foldPlaceholderBackground: on(d.foldPlaceholderBackground),
    foldPlaceholderText: d.foldPlaceholderText,
    loadingBar: on(d.loadingBar),
    // Nushi draws its own + on the line under the pointer
    // (DiffCommentButton); the package's, over the numbers only, would
    // show beside it.
    hoverAffordance: d.hoverAffordance.withValues(alpha: 0),
    minTextContrast: codeOnTintContrast,
    syntax: {
      for (final MapEntry(key: c, value: ink) in t.syntax.entries)
        c.name: SyntaxStyle(ink.color, italic: ink.italic, bold: ink.bold),
      _findCapture: SyntaxStyle(t.needs, bold: true),
      _findNowCapture: SyntaxStyle(t.accentInk, bold: true),
    },
  );
}
