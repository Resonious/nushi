import 'package:sumi/src/change/change_set.dart';
import 'package:sumi/src/fold/profiles.dart';
import 'package:sumi/src/fold/scan.dart';
import 'package:sumi/src/text/document.dart';
import 'package:sumi/src/work/doc_worker.dart';
import 'package:sumi/src/work/messages.dart';

/// The worker's fold-scan job (A.11.3): a full scan (A-D8) at init, on
/// `DocScanNow`, and when the tab size or language changes, run in
/// budgeted steps and posted as one `FoldScanResult`.
///
/// A scan holds the snapshot it started on: a change while it runs does
/// not stop it (the model maps its result), but a newer request does,
/// and the next scan takes the newest document. A request for a version
/// already scanned, or being scanned, is dropped.
final class FoldJob implements DocJob {
  /// A job waiting for its document.
  new();

  late CodeDocument _doc;
  int _version = 0;
  int _tabSize = 4;
  String? _language;
  bool _wanted = false;
  FoldScan? _scan;
  int _scanVersion = -1;
  int _postedVersion = -1;

  /// Whether a scan is wanted or running.
  bool get hasWork => _wanted || _scan != null;

  @override
  void init(CodeDocument doc, int version, DocSettings settings) {
    _doc = doc;
    _version = version;
    _tabSize = settings.tabSize;
    _language = settings.language;
    _postedVersion = -1;
    _restart();
  }

  @override
  void changed(ChangeSet changes, CodeDocument after, int version) {
    _doc = after;
    _version = version;
  }

  @override
  void settings(DocSettings settings) {
    if (settings.tabSize == _tabSize && settings.language == _language) {
      return;
    }
    _tabSize = settings.tabSize;
    _language = settings.language;
    _postedVersion = -1;
    _restart();
  }

  @override
  void hint(int firstLine, int lastLine) {}

  /// `DocScanNow`: a scan of the current document, unless one is running
  /// for it or has been posted.
  void request() {
    if (_scan != null ? _scanVersion == _version : _postedVersion == _version) {
      return;
    }
    _restart();
  }

  @override
  int step(int budget, void Function(Object result) post) {
    var scan = _scan;
    if (scan == null) {
      if (!_wanted) return 0;
      _wanted = false;
      _scanVersion = _version;
      scan = _scan = FoldScan(
        _doc,
        LanguageProfile.forLanguage(_language),
        tabSize: _tabSize,
      );
    }
    final used = scan.step(budget);
    if (scan.done) {
      post(
        FoldScanResult(
          _scanVersion,
          scan.headers,
          scan.lastHidden,
          scan.kinds,
          scan.indentColumns,
        ),
      );
      _postedVersion = _scanVersion;
      _scan = null;
    }
    return used;
  }

  void _restart() {
    _scan = null;
    _wanted = true;
  }
}
