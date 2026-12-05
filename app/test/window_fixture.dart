import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// What the app asked of `nushi/window`, each method in order: a press on
/// a drag area arms the window ('arm'), and the Mac moves it if the press
/// moves. Nothing is answered, and the channel is let go after the test.
List<String> windowCalls() {
  final calls = <String>[];
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        ..setMockMethodCallHandler(const MethodChannel('nushi/window'), (
          c,
        ) async {
          calls.add(c.method);
          return null;
        });
  addTearDown(
    () => messenger.setMockMethodCallHandler(
      const MethodChannel('nushi/window'),
      null,
    ),
  );
  return calls;
}

/// Two clicks at [at], as close together as a double click, then settled.
Future<void> doubleClickAt(WidgetTester tester, Offset at) async {
  await tester.tapAt(at);
  await tester.pump(const Duration(milliseconds: 50));
  await tester.tapAt(at);
  await tester.pumpAndSettle();
}

/// A drag from [at], held long enough to be one, then settled.
Future<void> dragFrom(WidgetTester tester, Offset at) async {
  await tester.timedDragFrom(
    at,
    const Offset(60, 30),
    const Duration(milliseconds: 200),
  );
  await tester.pumpAndSettle();
}
