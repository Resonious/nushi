import 'dart:async';

import 'package:sumi/core.dart';
import 'package:sumi/src/work/doc_worker.dart';
import 'package:sumi/src/work/isolate_executor.dart';
import 'package:sumi/src/work/messages.dart';
import 'package:sumi/testing.dart';
import 'package:test/test.dart';

void main() {
  setUp(CoreStats.reset);

  // EX1, the isolate half: real async, the one allowed timeout (C.4.4).
  test(
    'isolate agrees with sync',
    timeout: const Timeout(Duration(seconds: 30)),
    () async {
      final raw = codeLines(400);
      final messages = <Object>[
        DocInit(0, raw, const DocSettings(language: 'go')),
        const DocScanNow(0),
      ];
      final sync = SyncExecutor();
      final fromSync = <Object>[];
      final s = sync.start(DocWorker.create, fromSync.add);
      messages.forEach(s.send);
      sync.flush();
      final want = fromSync.whereType<FoldScanResult>().single;

      final isolate = IsolateExecutor();
      final results = StreamController<Object>();
      addTearDown(results.close);
      final h = isolate.start(DocWorker.create, results.add);
      addTearDown(h.stop);
      messages.forEach(h.send);
      await expectLater(
        results.stream.where((r) => r is FoldScanResult),
        emits(
          isA<FoldScanResult>()
              .having((r) => r.headers, 'headers', want.headers)
              .having((r) => r.lastHidden, 'lastHidden', want.lastHidden),
        ),
      );
    },
  );

  // A worker's isolate has no sink of its own: its slow steps come back
  // as results and are written on the UI's side.
  test(
    "a worker's slow step is logged from the isolate",
    timeout: const Timeout(Duration(seconds: 30)),
    () async {
      final lines = StreamController<CodeLogLine>();
      addTearDown(lines.close);
      // Before the stream closes: a late line has nowhere to go.
      addTearDown(CodeLog.debugReset);
      CodeLog.sink = lines.add;
      // Every step is slow, whatever the machine.
      CodeLog.workerLimit = 0;
      final model = CodeModel(
        codeLines(400),
        options: const CodeModelOptions(language: 'go'),
        executor: IsolateExecutor(),
      );
      addTearDown(model.dispose);
      await expectLater(
        lines.stream.where((l) => l.attrs['what'] == 'worker read'),
        emits(
          isA<CodeLogLine>()
              .having((l) => l.level, 'level', CodeLogLevel.info)
              .having((l) => l.attrs['lines'], 'lines', '400')
              .having((l) => l.attrs['lang'], 'lang', 'go'),
        ),
      );
    },
  );
}
