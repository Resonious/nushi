import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:nushi/daemon/daemon.dart';
import 'package:nushi/gen/nushi/v1/nushi.pb.dart';
import 'package:nushi/native/file_mode.dart';
import 'package:nushi/run_state.dart';
import 'package:nushi/text/clock.dart';

/// The pull requests last read whole, so a chat's Pull request tab and
/// its PR widget show them at once (and after the app restarts), asked
/// again behind them: in memory, and each in `pulls/` in the data folder
/// (the protobuf as the daemon sent it, 0600 in a 0700 folder; its file's
/// time is when it was read). The [_keep] most recent.
const _keep = 50;

/// `pulls/`; none on the phone ([appFiles]), which keeps them in memory.
Directory? get _dir => switch (appFiles) {
  final dir? => Directory('$dir/pulls'),
  null => null,
};

final Map<String, (DateTime, GitHubPull)> _known = runMap();

/// A file name for [ref]: its host, repository and number, from
/// GitHub's characters only (else not kept).
String? _name(GitHubRef ref) {
  final key = '${ref.host}_${ref.repo.replaceAll('/', '_')}_${ref.number}';
  return RegExp(r'^[A-Za-z0-9._-]+$').hasMatch(key) &&
          !key.startsWith('.') &&
          ref.number > 0
      ? '$key.pb'
      : null;
}

/// [ref]'s pull request as last read, and when; null when never (or not
/// readable).
(DateTime, GitHubPull)? cachedPull(GitHubRef ref) {
  final name = _name(ref);
  if (name == null) return null;
  if (_known[name] case final k?) return k;
  final dir = _dir;
  if (dir == null) return null;
  try {
    final f = File('${dir.path}/$name');
    if (!f.existsSync()) return null;
    final k = (
      f.lastModifiedSync(),
      GitHubPull.fromBuffer(f.readAsBytesSync()),
    );
    return _known[name] = k;
  } on Object {
    return null;
  }
}

/// Keeps [p] as [ref]'s pull request, read now.
void keepPull(GitHubRef ref, GitHubPull p) {
  final name = _name(ref);
  if (name == null) return;
  final was = _known[name]?.$2;
  _known[name] = (clock(), p);
  final dir = _dir;
  if (dir == null) return; // the phone's live in memory only
  if (was == p) return _touch(dir, name); // the same: only when
  try {
    privateDir(dir);
    writeWhole(File('${dir.path}/$name'), p.writeToBuffer());
    _touch(dir, name);
    _prune(dir);
  } on Object {
    // Not kept on disk; memory still has it until the app quits.
  }
}

void _touch(Directory dir, String name) {
  try {
    File('${dir.path}/$name').setLastModifiedSync(clock());
  } on Object {
    // Its time stays older: it says so, nothing more.
  }
}

/// Drops all but the [_keep] most recent.
void _prune(Directory dir) {
  final files = dir.listSync().whereType<File>().toList();
  if (files.length <= _keep) return;
  files.sort((a, b) => b.lastModifiedSync().compareTo(a.lastModifiedSync()));
  for (final f in files.skip(_keep)) {
    _known.remove(f.uri.pathSegments.last);
    f.deleteSync();
  }
}

/// Forgets every kept pull request, in memory and, unless [disk] is
/// false (an app's restart), on disk (tests).
@visibleForTesting
void forgetPulls({bool disk = true}) {
  _known.clear();
  final dir = _dir;
  if (disk && dir != null && dir.existsSync()) dir.deleteSync(recursive: true);
}
