import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sumi/sumi.dart';

import '../support/widget/surface.dart';

void main() {
  // B-API-3: true inside a read-only CodeText, false inside an editable
  // one, null outside any.
  testWidgets('read only at', (t) async {
    final c = testController('text', readOnly: false);
    final outside = GlobalKey();
    await pumpOnSurface(
      t,
      Column(
        key: outside,
        children: [
          Expanded(
            child: CodeText(controller: c, theme: testTheme()),
          ),
        ],
      ),
    );
    BuildContext inside() => t.element(find.byType(Scrollable).first);
    expect(CodeText.readOnlyAt(outside.currentContext!), isNull);
    expect(CodeText.readOnlyAt(inside()), isFalse);
    expect(CodeText.maybeOf(inside())!.controller, same(c));
    c.readOnly = true;
    await t.pump();
    expect(CodeText.readOnlyAt(inside()), isTrue);
    expect(CodeText.maybeOf(inside())!.isComposing, isFalse);
  });
}
