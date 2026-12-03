import 'package:flutter/widgets.dart';
import 'package:sumi/src/input/code_text_keys.dart';
import 'package:sumi/src/render/render_code_text.dart';
import 'package:sumi/src/widget/controller.dart';

// The editor's key handler as the read-only view needs it (B.9.2, B.9.3):
// steps 0, 2, 3, 4 and 6 of the routing table with the read-only rows of
// the key tables, by key (macOS keyed by selector name). `CodeText`'s
// Focus calls handleCodeKey for every key event. The composing guard,
// selectors and editing keys join at S4.
// Lane (c) fills the body; the signatures are frozen at S2.

/// What a key event acts on.
final class KeyInputs {
  /// The inputs of one key event.
  const new({
    required this.context,
    required this.controller,
    required this.box,
    required this.keys,
    required this.readOnly,
    required this.onGoToLine,
    required this.onEscape,
  });

  /// The focused editor's context (for `DismissIntent`).
  final BuildContext context;

  /// The controller.
  final CodeTextController controller;

  /// The render box, when laid out: rows, geometry, hits.
  final RenderCodeText? Function() box;

  /// The host's bindings.
  final CodeTextKeys keys;

  /// Whether the view is read-only (always on the web).
  final bool readOnly;

  /// The host's go-to-line prompt; null leaves the key unbound.
  final VoidCallback? onGoToLine;

  /// The host's Escape; null invokes `DismissIntent`.
  final VoidCallback? onEscape;
}

/// Handles [event] per B.9.2's routing: `handled` for the editor's own
/// keys, `ignored` for keys that pass to the ancestors (key-ups, the
/// host's `passThrough` keys, ⌃Tab, every app ⌘ or Ctrl key).
KeyEventResult handleCodeKey(KeyInputs inputs, KeyEvent event) =>
    KeyEventResult.ignored;
