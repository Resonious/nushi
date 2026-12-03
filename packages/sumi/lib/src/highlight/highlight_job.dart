import 'package:sumi/src/change/change_set.dart';
import 'package:sumi/src/text/document.dart';
import 'package:sumi/src/work/doc_worker.dart';

/// The worker half of highlight scheduling, built into every `DocWorker`
/// (B.7.2): its engine built from `DocSettings.syntax` and `language`,
/// view windows of at most 200,000 units a call on desktop (20,000 on the
/// web) before any whole pass, posting `SpansResult`s of the lines whose
/// spans changed. Counts the highlight counters of CoreStats. Internal.
final class HighlightJob implements DocJob {
  /// A job with no engine yet.
  new();

  @override
  void init(CodeDocument doc, int version, DocSettings settings) =>
      throw UnimplementedError();

  @override
  void changed(ChangeSet changes, CodeDocument after, int version) =>
      throw UnimplementedError();

  @override
  void settings(DocSettings settings) => throw UnimplementedError();

  @override
  void hint(int firstLine, int lastLine) => throw UnimplementedError();

  @override
  int step(int budget, void Function(Object result) post) =>
      throw UnimplementedError();
}
