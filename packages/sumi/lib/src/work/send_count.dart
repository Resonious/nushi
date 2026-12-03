// The core counts its work in CoreStats, which is marked for tests so
// that hosts never read it (A.14).
// ignore_for_file: invalid_use_of_visible_for_testing_member

import 'package:sumi/src/stats.dart';
import 'package:sumi/src/work/messages.dart';

/// Counts [message] as sent to a worker (A.14, EX4): one message, the text
/// it carries, and a whole text for a `DocInit`. Every executor's
/// `WorkerHandle.send` calls it on the sending side.
void countSent(Object message) {
  CoreStats.workerMessages++;
  switch (message) {
    case DocInit(:final raw):
      CoreStats.workerFullTexts++;
      CoreStats.workerUnitsSent += raw.length;
    case DocChange(:final changes):
      for (final change in changes.textChanges) {
        CoreStats.workerUnitsSent += change.insert.length;
      }
  }
}
