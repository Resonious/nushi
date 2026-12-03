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
    skip: 'lane (e)',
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
}
