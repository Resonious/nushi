import 'dart:async';

import 'package:nushi/app_log.dart';
import 'package:sumi/sumi.dart';

/// The code editor's own lines in the app's log (ADR 0156, 0038): work
/// that was slow (`editor slow`, with what it was, how long it took and
/// the file in numbers: its lines, its characters, its language) and the
/// odd things it names. The package writes no text of a file and no file
/// name, and paces itself, so a slow frame cannot use up the log's burst.
/// Called once at the start, before any file opens.
void logEditor([AppLog? log]) {
  final to = log ?? appLog;
  CodeLog.sink = (line) =>
      unawaited(to.write(line.level.name, line.message, attrs: line.attrs));
}
