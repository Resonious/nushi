/// Text into the new code editor only through the text input channel, as
/// the engine sends it (spec C.4.2: the app's small copy of the package's
/// `deltas.dart`): typed text, a composition and its commit. Never keys
/// sent to a running app.
library;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// The id of the client the engine last attached.
int _client(WidgetTester t) {
  final set = t.testTextInput.log.lastWhere(
    (c) => c.method == 'TextInput.setClient',
    orElse: () => throw StateError('no input client is attached'),
  );
  return (set.arguments as List<Object?>)[0]! as int;
}

/// The value after the deltas this file sent, per tester, with the log's
/// length then: the client does not echo a delta back, so it stands until
/// the client sends a window of its own.
final Expando<(TextEditingValue, int)> _agreed = Expando('agreed window');

/// The window the client and the engine agree on now.
TextEditingValue agreedWindow(WidgetTester t) {
  final log = t.testTextInput.log;
  final agreed = _agreed[t];
  if (agreed != null) {
    final (value, at) = agreed;
    if (!log.skip(at).any((c) => c.method == 'TextInput.setEditingState')) {
      return value;
    }
  }
  final sent = log.lastWhere(
    (c) => c.method == 'TextInput.setEditingState',
    orElse: () => throw StateError('the client sent no editing state'),
  );
  return TextEditingValue.fromJSON(
    (sent.arguments as Map<Object?, Object?>).cast<String, Object?>(),
  );
}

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

/// Sends [d] through `TextInputClient.updateEditingStateWithDeltas` and
/// pumps a frame.
Future<void> sendDeltas(WidgetTester t, List<TextEditingDelta> d) async {
  await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .handlePlatformMessage(
        SystemChannels.textInput.name,
        SystemChannels.textInput.codec.encodeMethodCall(
          MethodCall('TextInputClient.updateEditingStateWithDeltas', [
            _client(t),
            {
              'deltas': [for (final delta in d) _json(delta)],
            },
          ]),
        ),
        (_) {},
      );
  if (d.isNotEmpty) {
    var value = agreedWindow(t);
    for (final delta in d) {
      value = delta.apply(value);
    }
    _agreed[t] = (value, t.testTextInput.log.length);
  }
  await t.pump();
}

/// Types [text] at the window's selection, as an input method commits a
/// key's text.
Future<void> typeDeltas(WidgetTester t, String text) {
  final v = agreedWindow(t);
  final s = v.selection;
  return sendDeltas(t, [
    TextEditingDeltaReplacement(
      oldText: v.text,
      replacementText: text,
      replacedRange: TextRange(start: s.start, end: s.end),
      selection: TextSelection.collapsed(offset: s.start + text.length),
      composing: TextRange.empty,
    ),
  ]);
}

/// Marks [text] as composing at the selection, or in place of the text
/// composing now.
Future<void> compose(WidgetTester t, String text) {
  final v = agreedWindow(t);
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

/// Commits [text] in place of the composing text, ending the composition.
Future<void> commit(WidgetTester t, String text) {
  final v = agreedWindow(t);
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
