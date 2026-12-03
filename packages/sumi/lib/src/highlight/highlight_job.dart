// The core counts its work in CoreStats, which is marked for tests so
// that hosts never read it (A.14).
// ignore_for_file: invalid_use_of_visible_for_testing_member

import 'dart:math' as math;

import 'package:sumi/src/change/change_set.dart';
import 'package:sumi/src/highlight/span_post.dart';
import 'package:sumi/src/highlight/syntax_engine.dart';
import 'package:sumi/src/stats.dart';
import 'package:sumi/src/text/document.dart';
import 'package:sumi/src/work/doc_worker.dart';

/// Whether this build runs on the web, where no whole pass runs and a
/// window is smaller (B.7.2).
const bool _web = bool.fromEnvironment('dart.library.js_interop');

/// The worker half of highlight scheduling, built into every `DocWorker`
/// (B.7.2): its engine built from `DocSettings.syntax` and `language`,
/// view windows of at most 200,000 units a call on desktop (20,000 on the
/// web) before any whole pass, posting `SpansResult`s of the lines whose
/// spans changed. Counts the highlight counters of CoreStats. Internal.
///
/// Every engine is scheduled as a whole-text engine (O35). A window runs
/// after a new hint, an edit, a settings change and a typing pause; the
/// whole pass (desktop only, within the engine's `wholePassLimit`) after
/// the first text, a settings change and a typing pause, on the newest
/// document when it starts, so a superseded pass never starts. A window
/// asked for while the last whole pass is still the document's runs no
/// engine call: the whole pass's spans stand. The step
/// that leaves no window and no whole pass due posts a result marked
/// idle, empty if no line changed, so the UI knows the version is done.
final class HighlightJob implements DocJob {
  /// A job with no engine yet.
  new();

  /// Most UTF-16 units one window call gets.
  static const int windowUnits = _web ? 20000 : 200000;

  /// Lines a window reaches past the view on each side.
  static const int overscan = 200;

  late CodeDocument _doc;
  int _version = 0;
  DocSettings _settings = const DocSettings();
  SyntaxEngine? _engine;
  ({int first, int last})? _hint;
  bool _windowWanted = false;
  bool _wholeWanted = false;

  /// Whether the last whole pass is of the current document and engine:
  /// its spans read every line with the lines above it, so a window, which
  /// sees only its own lines, would misread a comment or string opened
  /// above it and is skipped.
  bool _wholeFresh = false;
  late SpanHashes _hashes;

  bool get _canHighlight =>
      _settings.syntax != null && _settings.language != null;

  /// Whether a view window is due.
  bool get hasWindow => _canHighlight && _windowWanted && _hint != null;

  /// Whether a whole pass is due.
  bool get hasWhole => _canHighlight && _wholeWanted && !_web;

  @override
  void init(CodeDocument doc, int version, DocSettings settings) {
    _doc = doc;
    _version = version;
    _engine = null;
    _settings = settings;
    _hashes = SpanHashes(doc.lineCount);
    _windowWanted = _wholeWanted = true;
    _wholeFresh = false;
  }

  @override
  void changed(ChangeSet changes, CodeDocument after, int version) {
    _hashes.splice(changes.splices(_doc));
    _doc = after;
    _version = version;
    _windowWanted = true;
    _wholeFresh = false;
  }

  @override
  void settings(DocSettings settings) {
    if (!identical(settings.syntax, _settings.syntax) ||
        settings.language != _settings.language) {
      _engine = null;
      _windowWanted = _wholeWanted = true;
      _wholeFresh = false;
    }
    _settings = settings;
  }

  @override
  void hint(int firstLine, int lastLine) {
    final hint = _hint;
    if (hint != null && hint.first == firstLine && hint.last == lastLine) {
      return;
    }
    _hint = (first: firstLine, last: lastLine);
    _windowWanted = true;
  }

  /// The typing pause: both steps run again.
  void pause() => _windowWanted = _wholeWanted = true;

  @override
  int step(int budget, void Function(Object result) post) {
    if (!_canHighlight) return 0;
    final engine = _engine ??= _build();
    if (hasWindow) {
      _windowWanted = false;
      if (_wholeFresh) {
        // Nothing to add, but the UI still learns the hint is answered.
        _post(SpanPost(_hashes), post, whole: false);
        return 0;
      }
      return _window(engine, post);
    }
    if (!hasWhole) return 0;
    _wholeWanted = false;
    final limit = engine.wholePassLimit;
    if (limit != null && _doc.length > limit) {
      // No pass, but the UI still learns this version is done.
      _post(SpanPost(_hashes), post, whole: true);
      return 0;
    }
    return _whole(engine, post);
  }

  SyntaxEngine _build() {
    CoreStats.engineBuilds++;
    return _settings.syntax!(_settings.language!);
  }

  /// Highlights the window around the hint; the units used.
  int _window(SyntaxEngine engine, void Function(Object result) post) {
    final hint = _hint!;
    final last = _doc.lineCount - 1;
    final first = hint.first.clamp(0, last);
    final pieces = WindowPieces(_doc, windowUnits)
      ..addView(first, hint.last.clamp(first, last));
    final top = math.max(0, first - overscan);
    final bottom = math.min(last, hint.last + overscan);
    var up = true;
    var down = true;
    while (up || down) {
      up = up && pieces.prepend(top);
      down = down && pieces.append(bottom);
    }
    final list = pieces.pieces;
    final spans = _call(engine, [for (final p in list) p.text]);
    final out = SpanPost(_hashes);
    for (var i = 0; i < list.length; i++) {
      final p = list[i];
      out.offer(p.line, p.chunk, p.chunks, _at(spans, i));
    }
    _post(out, post, whole: false);
    return pieces.units + 32 * list.length;
  }

  /// Highlights the whole document in one call, long lines whole, their
  /// spans then split onto their chunks; the units used.
  int _whole(SyntaxEngine engine, void Function(Object result) post) {
    CoreStats.wholePassesStarted++;
    final reader = _doc.lineReader();
    final texts = [
      for (var line = 0; line < reader.lineCount; line++) reader.textOf(line),
    ];
    final spans = _call(engine, texts);
    final out = SpanPost(_hashes);
    for (var line = 0; line < texts.length; line++) {
      final s = _at(spans, line);
      if (!_doc.isLongLine(line)) {
        out.offer(line, 0, 0, s);
        continue;
      }
      final chunks = _doc.lineChunks(line);
      var start = 0;
      for (var k = 0; k < chunks.length; k++) {
        final end = start + chunks[k].length;
        out.offer(
          line,
          k,
          chunks.length,
          s == null ? null : spansIn(s, start, end),
        );
        start = end;
      }
    }
    _wholeFresh = true;
    _post(out, post, whole: true);
    return _doc.length + 32 * texts.length;
  }

  List<LineSpans?> _call(SyntaxEngine engine, List<String> texts) {
    CoreStats.linesTokenized += texts.length;
    for (final t in texts) {
      CoreStats.highlightUnits += t.length;
    }
    return engine.highlightLines(texts);
  }

  static LineSpans? _at(List<LineSpans?> spans, int i) =>
      i < spans.length ? spans[i] : null;

  void _post(
    SpanPost out,
    void Function(Object result) post, {
    required bool whole,
  }) {
    final idle = !hasWindow && !hasWhole;
    if (out.isEmpty && !idle) return;
    CoreStats.spanLinesPosted += out.length;
    post(out.build(_version, whole: whole, idle: idle));
  }
}
