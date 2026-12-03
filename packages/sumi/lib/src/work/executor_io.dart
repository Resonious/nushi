import 'package:sumi/src/work/executor.dart';
import 'package:sumi/src/work/isolate_executor.dart';

/// The VM's executor: the app's one isolate. [schedule] is the web's.
Executor defaultExecutor({void Function(void Function() task)? schedule}) =>
    IsolateExecutor.shared;
