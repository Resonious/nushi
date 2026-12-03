import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sumi/sumi.dart';

import 'deltas.dart';
import 'keys.dart';
import 'surface.dart';

// What S4's editing tests share (C.4.2): an editable, focused view, text
// typed through the input channel only (deltas.dart), and readers of what
// the client sent the engine. Frozen with S4's freeze; a lane adds its own
// helpers in a file of its own.

/// macOS and Linux, the platforms every key and gesture test runs under
/// (B.15).
const TargetPlatformVariant macAndLinux = TargetPlatformVariant({
  TargetPlatform.macOS,
  TargetPlatform.linux,
});

/// macOS only.
final TargetPlatformVariant onMac = TargetPlatformVariant.only(
  TargetPlatform.macOS,
);

/// Linux only.
final TargetPlatformVariant onLinux = TargetPlatformVariant.only(
  TargetPlatform.linux,
);

/// Windows only.
final TargetPlatformVariant onWindows = TargetPlatformVariant.only(
  TargetPlatform.windows,
);

/// An editable controller of [raw], shown focused on the test surface;
/// the caret at [caret] when given.
Future<CodeTextController> pumpEditable(
  WidgetTester t,
  String raw, {
  int? caret,
  bool wrap = true,
  String? language,
  SyntaxFactory? syntax,
  Size size = testSurface,
}) async {
  final c = testController(
    raw,
    readOnly: false,
    language: language,
    syntax: syntax,
  );
  await pumpFocused(t, c, wrap: wrap, size: size);
  if (caret != null) {
    caretAt(c, caret);
    await t.pump();
  }
  return c;
}

/// The engine's text input calls the client made, from index [from] of
/// the log on.
List<MethodCall> inputCalls(WidgetTester t, {int from = 0}) =>
    t.testTextInput.log.skip(from).toList();

/// Every `TextInput.setEditingState` the client sent from [from] on, as
/// the values it carried.
List<TextEditingValue> sentStates(WidgetTester t, {int from = 0}) => [
  for (final c in inputCalls(t, from: from))
    if (c.method == 'TextInput.setEditingState')
      TextEditingValue.fromJSON(
        (c.arguments as Map<Object?, Object?>).cast<String, Object?>(),
      ),
];

/// The last value the client sent the engine.
TextEditingValue lastSent(WidgetTester t) => sentStates(t).last;

/// Types [text] at the engine's selection as one insertion (or a
/// replacement of a selection), as an input method commits a key's text:
/// on the value the engine holds, which the client does not echo after a
/// delta.
Future<void> typeText(WidgetTester t, String text) {
  final v = agreedValue(t);
  final s = v.selection;
  final delta = s.isCollapsed
      ? TextEditingDeltaInsertion(
          oldText: v.text,
          textInserted: text,
          insertionOffset: s.start,
          selection: TextSelection.collapsed(offset: s.start + text.length),
          composing: TextRange.empty,
        )
      : TextEditingDeltaReplacement(
          oldText: v.text,
          replacementText: text,
          replacedRange: TextRange(start: s.start, end: s.end),
          selection: TextSelection.collapsed(offset: s.start + text.length),
          composing: TextRange.empty,
        );
  return sendDeltas(t, [delta]);
}

/// Types each character of [text] as its own delta.
Future<void> typeEach(WidgetTester t, String text) async {
  for (final ch in text.characters) {
    await typeText(t, ch);
  }
}

/// Enter as an input method delivers it on every OS: a `"\n"` delta
/// (B.9.1).
Future<void> enter(WidgetTester t) => typeText(t, '\n');

/// The caret's offset.
int caretOf(CodeTextController c) => c.selection.primary.head;

/// The text of line [line].
String lineText(CodeTextController c, int line) => c.document.lineText(line);

/// Marks [range] of the document as composing through the model, as the
/// input client maps an input method's marked text (B.9.1); for tests of
/// what reads the composing state (the key guard, the worker) apart from
/// the client.
void markComposing(CodeTextController c, CodeRange range) {
  final m = modelOf(c);
  m.dispatch(m.state.update(composing: range, event: EditEvent.compose));
}

/// Presses [key] with its modifiers.
Future<void> pressActivator(WidgetTester t, SingleActivator key) => press(
  t,
  key.trigger,
  meta: key.meta,
  control: key.control,
  alt: key.alt,
  shift: key.shift,
);

/// Runs [row] (keys.dart's) on a focused editable view of
/// [mixedFixture]: the key goes through the editable routing (on macOS
/// to AppKit and back as selectors), and the selection is the row's.
Future<void> runEditableRow(
  WidgetTester t,
  KeyRow row, {
  bool wrap = false,
}) async {
  final c = await pumpEditable(t, mixedFixture, caret: row.start, wrap: wrap);
  if (row.scrollTo case final to?) {
    verticalOf(t).jumpTo(to);
    await t.pump();
  }
  final before = modelOf(c).state;
  final pixels = verticalOf(t).pixels;
  final expected = row.expect?.call(before);
  await press(
    t,
    row.key,
    meta: row.meta,
    control: row.control,
    alt: row.alt,
    shift: row.shift,
  );
  if (expected != null) {
    final got = c.selection.primary;
    expect((got.anchor, got.head), (expected.anchor, expected.head));
  }
  row.check?.call(t, c, pixels);
}

/// The platform clipboard as the test holds it: what `Clipboard.getData`
/// answers ([text]), every `Clipboard.setData` in order ([writes]), and,
/// while [hold] is set, answers that wait on it (B-API-10's async order).
final class FakeClipboard {
  /// What a read gives.
  String? text;

  /// Each write's text, in order.
  final List<String> writes = [];

  /// When set, reads and writes answer only once it completes.
  Completer<void>? hold;
}

/// Puts a [FakeClipboard] in place of the platform's for this test.
FakeClipboard fakeClipboard(WidgetTester t) {
  final board = FakeClipboard();
  final messenger = t.binding.defaultBinaryMessenger
    ..setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (board.hold case final hold?) await hold.future;
      switch (call.method) {
        case 'Clipboard.setData':
          final text =
              (call.arguments as Map<Object?, Object?>)['text']! as String;
          board
            ..writes.add(text)
            ..text = text;
          return null;
        case 'Clipboard.getData':
          return board.text == null ? null : {'text': board.text};
        case 'Clipboard.hasStrings':
          return {'value': board.text != null};
      }
      return null;
    });
  addTearDown(
    () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
  );
  return board;
}
