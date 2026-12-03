import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

// Input only through the text input channel (C.4.2, research-testing
// 3.5): deltas to the editor's client as the engine sends them, and
// selectors as AppKit forwards them. Tests type only through these and key
// events. The editor's input client arrives at S4; these speak to
// whichever client last called TextInput.setClient.

/// The id of the client the engine last attached.
int _client(WidgetTester t) {
  final set = t.testTextInput.log.lastWhere(
    (c) => c.method == 'TextInput.setClient',
    orElse: () => throw StateError('no input client is attached'),
  );
  return (set.arguments as List<Object?>)[0]! as int;
}

/// The window the client last sent, as the engine holds it.
TextEditingValue _window(WidgetTester t) {
  final sent = t.testTextInput.log.lastWhere(
    (c) => c.method == 'TextInput.setEditingState',
    orElse: () => throw StateError('the client sent no editing state'),
  );
  return TextEditingValue.fromJSON(
    (sent.arguments as Map<Object?, Object?>).cast<String, Object?>(),
  );
}

/// The client's last `setEditingState` in the log, or null.
MethodCall? _lastSend(WidgetTester t) {
  for (final c in t.testTextInput.log.reversed) {
    if (c.method == 'TextInput.setEditingState') return c;
  }
  return null;
}

/// The value after the deltas this file sent, per tester, with the send
/// they were made on: the client does not echo a delta back, so it stands
/// until the client sends a window of its own (another send object, also
/// after the log was cleared between tests).
final Expando<(TextEditingValue, MethodCall?)> _agreed = Expando(
  'agreed window',
);

/// The value the engine holds now: what the deltas sent since the
/// client's last `setEditingState` made of it, as a real engine keeps its
/// own text between sends.
TextEditingValue agreedValue(WidgetTester t) {
  final agreed = _agreed[t];
  if (agreed == null) return _window(t);
  final (value, on) = agreed;
  return identical(_lastSend(t), on) ? value : _window(t);
}

Future<void> _call(WidgetTester t, String method, List<Object?> args) =>
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .handlePlatformMessage(
          SystemChannels.textInput.name,
          SystemChannels.textInput.codec.encodeMethodCall(
            MethodCall(method, args),
          ),
          (_) {},
        );

Map<String, Object?> _json(TextEditingDelta d) {
  final (text, start, end) = switch (d) {
    TextEditingDeltaInsertion() => (
      d.textInserted,
      d.insertionOffset,
      d.insertionOffset,
    ),
    TextEditingDeltaDeletion() => (
      '',
      d.deletedRange.start,
      d.deletedRange.end,
    ),
    TextEditingDeltaReplacement() => (
      d.replacementText,
      d.replacedRange.start,
      d.replacedRange.end,
    ),
    _ => ('', -1, -1),
  };
  return {
    'oldText': d.oldText,
    'deltaText': text,
    'deltaStart': start,
    'deltaEnd': end,
    'selectionBase': d.selection.baseOffset,
    'selectionExtent': d.selection.extentOffset,
    'selectionAffinity': d.selection.affinity.toString(),
    'selectionIsDirectional': d.selection.isDirectional,
    'composingBase': d.composing.start,
    'composingExtent': d.composing.end,
  };
}

/// Sends [d] through `TextInputClient.updateEditingStateWithDeltas`, as
/// the engine does, and pumps a frame.
Future<void> sendDeltas(WidgetTester t, List<TextEditingDelta> d) async {
  // The value before the call, and the log's length then: a window the
  // client sends while taking the deltas (a resync, a newline's indent)
  // replaces what they make.
  var value = agreedValue(t);
  final on = _lastSend(t);
  await _call(t, 'TextInputClient.updateEditingStateWithDeltas', [
    _client(t),
    {
      'deltas': [for (final delta in d) _json(delta)],
    },
  ]);
  if (d.isNotEmpty) {
    for (final delta in d) {
      value = delta.oldText == value.text ? delta.apply(value) : value;
    }
    _agreed[t] = (value, on);
  }
  await t.pump();
}

/// Marks [text] as composing at the selection, or in place of the text
/// composing now (one step of an input method).
Future<void> compose(WidgetTester t, String text) {
  final v = agreedValue(t);
  final range = v.composing.isValid ? v.composing : v.selection;
  final end = range.start + text.length;
  return sendDeltas(t, [
    TextEditingDeltaReplacement(
      oldText: v.text,
      replacementText: text,
      replacedRange: TextRange(start: range.start, end: range.end),
      selection: TextSelection.collapsed(offset: end),
      composing: TextRange(start: range.start, end: end),
    ),
  ]);
}

/// Commits [text] in place of the composing text and ends the
/// composition.
Future<void> commit(WidgetTester t, String text) {
  final v = agreedValue(t);
  final range = v.composing.isValid ? v.composing : v.selection;
  return sendDeltas(t, [
    TextEditingDeltaReplacement(
      oldText: v.text,
      replacementText: text,
      replacedRange: TextRange(start: range.start, end: range.end),
      selection: TextSelection.collapsed(offset: range.start + text.length),
      composing: TextRange.empty,
    ),
  ]);
}

/// Cancels the composition: its text goes and nothing is committed.
Future<void> cancelCompose(WidgetTester t) {
  final v = agreedValue(t);
  if (!v.composing.isValid) return t.pump();
  return sendDeltas(t, [
    TextEditingDeltaDeletion(
      oldText: v.text,
      deletedRange: v.composing,
      selection: TextSelection.collapsed(offset: v.composing.start),
      composing: TextRange.empty,
    ),
  ]);
}

/// Sends [names] through `TextInputClient.performSelectors`, as AppKit's
/// key bindings reach the client on macOS, and pumps a frame.
Future<void> selectors(WidgetTester t, List<String> names) async {
  await _call(t, 'TextInputClient.performSelectors', [_client(t), names]);
  await t.pump();
}
