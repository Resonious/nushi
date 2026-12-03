/// A built-in job's throw, posted by its `DocWorker` in place of a
/// result: the executor reports it on `onError` and keeps feeding the
/// worker, whose other jobs go on (A.11.2). Internal.
final class JobFailure {
  /// [error] thrown at [stack].
  const new(this.error, this.stack);

  /// What the job threw.
  final Object error;

  /// Where.
  final StackTrace stack;
}
