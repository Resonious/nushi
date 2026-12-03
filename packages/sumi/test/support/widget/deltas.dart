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

/// The value after the deltas this file sent, per tester, with the log's
/// length then: the client does not echo a delta back, so it stands until
/// the client sends a window of its own.
final Expando<(TextEditingValue, int)> _agreed = Expando('agreed window');

TextEditingValue _current(WidgetTester t) {
  final agreed = _agreed[t];
  if (agreed == null) return _window(t);
  final (value, at) = agreed;
  final log = t.testTextInput.log;
  final resent = log
      .skip(at)
      .any((c) => c.method == 'TextInput.setEditingState');
  return resent ? _window(t) : value;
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
  await _call(t, 'TextInputClient.updateEditingStateWithDeltas', [
    _client(t),
    {
      'deltas': [for (final delta in d) _json(delta)],
    },
  ]);
  if (d.isNotEmpty) {
    var value = _current(t);
    for (final delta in d) {
      value = delta.apply(value);
    }
    _agreed[t] = (value, t.testTextInput.log.length);
  }
  await t.pump();
}

/// Marks [text] as composing at the selection, or in place of the text
/// composing now (one step of an input method).
Future<void> compose(WidgetTester t, String text) {
  final v = _current(t);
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
  final v = _current(t);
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
  final v = _current(t);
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
