import 'package:sumi/src/highlight/span_lookup.dart';
import 'package:sumi/src/highlight/syntax_engine.dart';
import 'package:sumi/src/state/model.dart';

/// The UI half of highlight scheduling (B.7.2), pure Dart: it keeps the
/// latest spans per line (per chunk of a long line) in a span table it
/// registers with the model, so every dispatch shifts them; it takes the
/// worker's `SpansResult`s through `CodeModel.onSpans`, mapping one made
/// on an older version through the changes since or dropping it; and it
/// sends the newest view hint. It never notifies synchronously: `wake`
/// asks its owner (the controller) for a `step` in a frame callback.
/// Internal.
// Lane (e) fills the bodies; the signatures are frozen at S2. The stub
// sends hints (the worker's cells follow them too) and holds no spans.
final class HighlightScheduler implements SpanLookup {
  /// The scheduler of `model`; `wake` is called when a step has work.
  new(this._model, {required this._wake});

  final CodeModel _model;
  final void Function() _wake;
  ({int first, int last})? _hint;
  ({int first, int last})? _sent;

  /// The lines in view plus overscan, from each layout; only the newest is
  /// sent, at the next [step].
  void hint(int firstLine, int lastLine) {
    final next = (first: firstLine, last: lastLine);
    if (next == _hint) return;
    _hint = next;
    _wake();
  }

  /// Sends the newest hint if it changed and applies the results that
  /// have landed; returns the lines whose spans changed, ascending.
  List<int> step() {
    final hint = _hint;
    if (hint != null && hint != _sent) {
      _sent = hint;
      _model.hint(hint.first, hint.last);
    }
    return const [];
  }

  /// Whether no window or whole pass is pending or in flight for the
  /// current version (`debugSpansSettled`).
  bool get settled => true;

  @override
  LineSpans? spansAt(int line, int chunk) => null;

  @override
  int spanVersion(int line) => 0;

  /// Stops taking results.
  void dispose() {}
}
