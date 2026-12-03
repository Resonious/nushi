import 'package:meta/meta.dart';

import 'package:sumi/src/work/executor.dart';
import 'package:sumi/src/work/executor_io.dart'
    if (dart.library.js_interop) 'executor_web.dart';

/// The platform's executor: `IsolateExecutor.shared` on VM builds, a new
/// `SlicedExecutor` on the web. [schedule] is used on the web only; the
/// controller passes one through
/// `SchedulerBinding.instance.scheduleTask(…, Priority.idle)` (B.13);
/// default `Timer.run`. Returns [debugDefaultExecutor] when it is set.
Executor platformExecutor({void Function(void Function() task)? schedule}) =>
    debugDefaultExecutor ?? defaultExecutor(schedule: schedule);

/// Tests only: when set, every controller or model built without an
/// executor uses it. Neither `CoreStats.reset()` nor
/// `CodeTextStats.reset()` touches it: each test's `setUp` sets a fresh
/// `debugDefaultExecutor = SyncExecutor()`.
@visibleForTesting
Executor? debugDefaultExecutor;
