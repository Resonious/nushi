import 'package:flutter_test/flutter_test.dart';
import 'package:nushi/chats/rewind.dart';
import 'package:nushi/flutter_ui.dart';

import 'harness.dart';

void main() {
  testWidgets('a message that can be rewound keeps its row width', (
    tester,
  ) async {
    await tester.pumpWidget(
      themed(
        ListView(
          children: [
            RewindTarget(
              onRewind: () {},
              child: const ColoredBox(
                key: ValueKey('band'),
                color: Colors.blue,
                child: Text('short'),
              ),
            ),
          ],
        ),
      ),
    );
    // The band spans the transcript, not just its text.
    expect(tester.getSize(find.byKey(const ValueKey('band'))).width, 800);
  });
}
