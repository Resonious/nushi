import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sumi/sumi.dart';

import '../support/widget/surface.dart';

void main() {
  // B-API-3: true inside a read-only CodeText, false inside an editable
  // one, null outside any. The web is read-only only (decision 4), so its
  // run checks the read-only and outside halves.
  testWidgets('read only at', (t) async {
    final c = testController('text');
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
    expect(CodeText.readOnlyAt(inside()), isTrue);
    expect(CodeText.maybeOf(inside())!.controller, same(c));
    expect(CodeText.maybeOf(inside())!.isComposing, isFalse);
    if (kIsWeb) return;
    c.readOnly = false;
    await t.pump();
    expect(CodeText.readOnlyAt(inside()), isFalse);
  });

  // R7: a widget inside the view that builds from maybeOf depends on the
  // scope, so it builds again when readOnly flips, though its parent
  // hands it back unchanged.
  testWidgets('a widget built from the scope follows it', (t) async {
    if (kIsWeb) return;
    final c = testController('text');
    final seen = <bool?>[];
    final probe = Builder(
      builder: (context) {
        seen.add(CodeText.maybeOf(context)?.readOnly);
        return const SizedBox();
      },
    );
    await pumpOnSurface(
      t,
      CodeText(
        controller: c,
        theme: testTheme(),
        scrollbarBuilder: (context, controller, axis, child) =>
            axis == Axis.vertical ? Stack(children: [child, probe]) : child,
      ),
    );
    expect(seen.last, isTrue);
    c.readOnly = false;
    await t.pump();
    expect(seen.last, isFalse);
  });
}
