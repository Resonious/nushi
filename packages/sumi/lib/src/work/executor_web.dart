import 'dart:async';

import 'package:sumi/src/work/executor.dart';
import 'package:sumi/src/work/sliced_executor.dart';

/// The web's executor: slices on this isolate, ticks through [schedule]
/// (default `Timer.run`).
Executor defaultExecutor({void Function(void Function() task)? schedule}) =>
    SlicedExecutor(schedule: schedule ?? Timer.run);
