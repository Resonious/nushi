import 'package:sumi/src/change/splices.dart';
import 'package:sumi/src/highlight/span_lookup.dart';
import 'package:sumi/src/highlight/span_table.dart';
import 'package:sumi/src/highlight/syntax_engine.dart';
import 'package:sumi/src/state/model.dart';
import 'package:sumi/src/state/splice_log.dart';
import 'package:sumi/src/work/messages.dart';

/// The UI half of highlight scheduling (B.7.2), pure Dart: it keeps the
/// latest spans per line (per chunk of a long line) in a span table it
/// registers with the model, so every dispatch shifts them; it takes the
/// worker's `SpansResult`s through `CodeModel.onSpans`, mapping one made
/// on an older version through the changes since or dropping it; and it
/// sends the newest view hint. It never notifies synchronously: `wake`
/// asks its owner (the controller) for a `step` in a frame callback.
/// Internal.
///
/// The first hint goes to the worker at once, so the view's window comes
/// before the whole pass the first text starts; later ones wait for the
/// next [step], which sends only the newest.
final class HighlightScheduler implements SpanLookup {
  /// The scheduler of `model`; `wake` is called when a step has work.
  new(this._model, {required this._wake}) {
    _model
      ..registerTable(_spans.table)
      ..onSpans = _arrive
      ..addListener(_changed);
  }

  final CodeModel _model;
  final void Function() _wake;
  late final SpanTable _spans = SpanTable(_model.doc.lineCount);
  final SpliceLog _splices = SpliceLog();
  final List<SpansResult> _landed = [];
  ({int first, int last})? _hint;
  ({int first, int last})? _sent;
  bool _disposed = false;

  /// Hints sent so far.
  int _hints = 0;

  /// What was current when the last idle result arrived: its version,
  /// the hints sent by then and the settings it was made with.
  ({int version, int hints, SyntaxFactory? syntax, String? language})? _idle;

  /// The lines in view plus overscan, from each layout; only the newest is
  /// sent, at the next [step] (the first at once). True when the lines
  /// differ from the last hint, so the view counts them as requested.
  bool hint(int firstLine, int lastLine) {
    final next = (first: firstLine, last: lastLine);
    if (next == _hint || _disposed) return false;
    _hint = next;
    if (_sent == null) _send(next);
    _wake();
    return true;
  }

  /// Sends the newest hint if it changed and applies the results that
  /// have landed; returns the lines whose spans changed, ascending.
  List<int> step() {
    if (_disposed) return const [];
    final hint = _hint;
    if (hint != null && hint != _sent) _send(hint);
    if (_landed.isEmpty) return const [];
    final changed = <int>{};
    for (final result in _landed) {
      final hops = _hopsFrom(result.version);
      if (hops != null) _spans.apply(result, hops, _model.doc, changed);
    }
    _landed.clear();
    return changed.toList()..sort();
  }

  /// Whether no window or whole pass is pending or in flight for the
  /// current version (`debugSpansSettled`). A typing pause the worker has
  /// not yet been told of is not counted.
  bool get settled {
    if (_disposed || _model.syntax == null || _model.language == null) {
      return true;
    }
    final idle = _idle;
    return _landed.isEmpty &&
        _hint == _sent &&
        idle != null &&
        idle.version == _model.version &&
        idle.hints == _hints &&
        identical(idle.syntax, _model.syntax) &&
        idle.language == _model.language;
  }

  @override
  LineSpans? spansAt(int line, int chunk) => _spans.spansAt(line, chunk);

  @override
  int spanVersion(int line) => _spans.spanVersion(line);

  /// Stops taking results.
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _landed.clear();
    _model
      ..onSpans = null
      ..removeListener(_changed);
  }

  void _send(({int first, int last}) hint) {
    _sent = hint;
    _hints++;
    _model.hint(hint.first, hint.last);
  }

  void _arrive(SpansResult result) {
    if (_disposed) return;
    _landed.add(result);
    if (result.idle) {
      _idle = (
        version: result.version,
        hints: _hints,
        syntax: _model.syntax,
        language: _model.language,
      );
    }
    _wake();
  }

  /// Keeps each text change's line splices, to map results made before
  /// it, and maps the spans of lines edited in place.
  void _changed(CodeUpdate update) {
    if (!update.docChanged) return;
    _splices.add(update.after.version, update.splices);
    _spans.remap(update);
  }

  /// The splices from [version] to the current one; null when it is older
  /// than kept, or newer.
  List<LineSplices>? _hopsFrom(int version) {
    if (version == _model.version) return const [];
    if (version > _model.version) return null;
    return _splices.since(version);
  }
}
