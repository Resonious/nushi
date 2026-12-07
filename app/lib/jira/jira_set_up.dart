import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:nushi/daemon/daemon.dart';
import 'package:nushi/gen/nushi/v1/nushi.pb.dart';

/// Whether Jira has a site set up (one with a problem counts: its page
/// says what's wrong): the sidebar's Jira row shows only then. Null until
/// the daemon said, so a row that would go never shows first.
///
/// Read once the daemon answers, and again each time it's reached anew (a
/// restart, another build); told each listing Settings › Jira makes, which
/// lists the sites again after it adds or removes one ([saw]). Never
/// polled. A read that fails keeps the last answer and says nothing:
/// Settings › Jira shows why.
final class JiraSetUp extends ValueNotifier<bool?> {
  new _(this.daemon) : super(null) {
    if (daemon.connected) unawaited(_read());
    _watch();
    daemon.whenDisposed(() => _cancel?.call());
  }

  /// [daemon]'s one [JiraSetUp], made the first time it's asked for.
  factory of(Daemon daemon) => _all[daemon] ??= JiraSetUp._(daemon);

  static final _all = Expando<JiraSetUp>('jira set up');

  final Daemon daemon;

  int _asks = 0; // which answer is the latest: an older read's is dropped
  VoidCallback? _cancel;

  /// Reads again each time the daemon is back.
  void _watch() {
    _cancel = daemon.whenBack(() {
      unawaited(_read());
      _watch();
    });
  }

  Future<void> _read() async {
    final n = ++_asks;
    try {
      final r = await daemon.client.listJiraSites(ListJiraSitesRequest());
      if (n == _asks) value = r.sites.isNotEmpty;
    } on Object {
      // The last answer stays; the next return of the daemon asks again.
    }
  }

  /// The sites as just listed elsewhere (Settings › Jira).
  void saw(List<JiraSite> sites) {
    _asks++;
    value = sites.isNotEmpty;
  }
}
