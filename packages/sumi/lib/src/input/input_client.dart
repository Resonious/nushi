// The client counts what it sends in CodeTextStats, marked for tests so
// hosts never read it (B.15).
// ignore_for_file: invalid_use_of_visible_for_testing_member

import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:sumi/src/input/delta_edits.dart';
import 'package:sumi/src/input/input_geometry.dart';
import 'package:sumi/src/input/key_router.dart';
import 'package:sumi/src/log/code_log.dart';
import 'package:sumi/src/render/render_code_text.dart';
import 'package:sumi/src/state/ime_window.dart';
import 'package:sumi/src/state/model.dart';
import 'package:sumi/src/widget/controller.dart';
import 'package:sumi/src/widget/stats.dart';

// The editor's text input client (B.9.1, decision 8): `CodeText` makes
// one per view and calls `update` on every focus and mode change, the
// controller reaches it through `attachInput` for `commitComposing`. How
// a delta becomes a document change is `delta_edits.dart`'s; where the
// candidate window goes is `input_geometry.dart`'s.

/// The input configuration every OS gets (B.9.1): a multiline field with
/// deltas and nothing that rewrites code (no autocorrect, suggestions,
/// smart dashes or quotes, capitalisation or autofill).
TextInputConfiguration codeInputConfiguration({required int viewId}) =>
    TextInputConfiguration(
      viewId: viewId,
      inputType: TextInputType.multiline,
      inputAction: TextInputAction.newline,
      enableDeltaModel: true,
      autocorrect: false,
      enableSuggestions: false,
      smartDashesType: SmartDashesType.disabled,
      smartQuotesType: SmartQuotesType.disabled,
    );

/// One view's `DeltaTextInputClient` over the window around the caret's
/// line (B.9.1).
///
/// - **Connection**: open only while the view is editable (never on the
///   web) and focused; closed on blur, on `readOnly = true` and on
///   [dispose]. Opening goes attach, geometry, `setEditingState`, then
///   `show`, in that order, as `EditableText` does.
/// - **Window**: the core's `imeWindow` (A.4), the same function the
///   semantics value calls; [window] is the last one agreed with the
///   engine. Re-sent after any document or selection change the input
///   method did not make (keys, paste, undo, a merge, a click), when the
///   caret leaves the window or comes within 256 units of a slice edge
///   that is not a line edge; never while composing, except the one send
///   with composing (-1, -1) that ends a composition (a macOS press or
///   [endComposing]); never echoed after a delta. Each send's length
///   raises `CodeTextStats.platformTextSent`.
/// - **Deltas**: applied when `oldText` equals [window]'s text; window
///   offsets map to document offsets as `window.start + o`. A delta over a
///   selection the window clips acts on the clipped part only. On a
///   mismatch an insertion lands at the selection, anything else is
///   dropped, and the window is re-sent (`CodeTextStats.imeResyncs`).
///   Any `"\n"` inserted runs the newline command on the real selection,
///   after recording a composition the same delta ends.
/// - **Composing**: the composing range mapped to the document is the
///   model's (`Transaction.composing`, `EditEvent.compose`), so the
///   composing painter reads `model.state.composing` and nothing here;
///   the commit is one `EditEvent.type` transaction.
/// - **Geometry**: every frame while connected, the box's size and
///   transform, the caret rect at the selection start and the composing
///   rect (clamped to the viewport's edge when out of view).
/// - **Selectors** (macOS): each name goes to [onSelector], the routing's
///   selector table (B.9.3).
class CodeInputClient with TextInputClient, DeltaTextInputClient {
  /// The client of [controller]'s view; [box] gives its render box when
  /// laid out; [onSelector] runs a macOS key-binding selector.
  new({required this.controller, required this.box, required this.onSelector});

  /// Units from a slice's edge, not a line's, within which the caret has
  /// the window sent again around it (B.9.1).
  static const int edgeRoom = 256;

  /// The view's controller.
  final CodeTextController controller;

  /// The view's render box, when laid out (geometry, caret rects).
  final RenderCodeText? Function() box;

  /// Runs an AppKit selector the engine forwards (`insertNewline:`,
  /// `deleteBackward:`, `cancelOperation:` …).
  final void Function(String selector) onSelector;

  TextInputConnection? _connection;
  ImeWindow? _window;

  /// The window agreed before [_window]: a key's echo may come on it.
  ImeWindow? _previous;
  bool _applying = false;

  /// [ownDispatches] at the last update of the client's own seen.
  int _ownSeen = 0;

  /// Set when a change the input method did not make landed while a
  /// batch was applied (a host's re-read on a commit): the window goes
  /// again once nothing composes (B.9.1).
  bool _foreign = false;
  bool _framesWatched = false;
  bool _disposed = false;

  CodeModel get _model => modelOf(controller);

  /// Whether a connection is open.
  bool get attached => _connection != null;

  /// The window last agreed with the engine; null while not attached.
  ImeWindow? get window => _window;

  /// Opens or closes the connection for a view in [context] that is
  /// [focused] and [readOnly] (B.9.1's first rule); nothing when already
  /// so. Never opens on the web, which is read-only (decision 4).
  void update(
    BuildContext context, {
    required bool focused,
    required bool readOnly,
  }) {
    final wanted = focused && !readOnly && !kIsWeb && !_disposed;
    if (wanted == attached) return;
    wanted ? _open(View.of(context).viewId) : _close();
  }

  /// Ends a composition in the engine after the controller committed it
  /// (`commitComposing`, C8): one `setEditingState` with composing
  /// (-1, -1) and the current window; nothing when not attached.
  void endComposing() {
    if (attached && !_model.isComposing) _sendWindow();
  }

  /// Closes the connection, if open, and lets go of the controller.
  void dispose() {
    _close();
    _disposed = true;
  }

  /// Attach, geometry, the window, then `show`, as `EditableText` does.
  void _open(int viewId) {
    _connection = TextInput.attach(
      this,
      codeInputConfiguration(viewId: viewId),
    );
    controller.updates.addListener(_changed);
    _window = null;
    _sendGeometry();
    _sendWindow();
    _connection!.show();
    _watchFrames();
  }

  /// Closes the connection. Marked text is kept as typed, as the macOS
  /// engine commits it on `clearClient` and Linux leaves it (B.9.1).
  void _close() {
    final connection = _connection;
    if (connection == null) return;
    controller.updates.removeListener(_changed);
    _connection = null;
    _window = null;
    _previous = null;
    endCompositionHere(_model);
    connection.close();
  }

  /// A document, selection or composing change the input method did not
  /// make (keys, paste, undo, a merge, a click, a host's commit): the
  /// window goes again, never while composing.
  void _changed() {
    final u = controller.updates.value;
    if (_applying) {
      // The first update of each own dispatch is the client's; another
      // before the next own dispatch came from a listener of it.
      final own = ownDispatches(_model);
      own == _ownSeen ? _foreign = true : _ownSeen = own;
      return;
    }
    if (!attached || u == null || _model.isComposing) return;
    if (!u.docChanged &&
        !u.selectionChanged &&
        u.before.composing == u.after.composing) {
      return;
    }
    _sendWindow();
  }

  /// Sends the window around the selection now, unless the engine holds
  /// it already ([force]: it may not, after a stale delta).
  void _sendWindow({bool force = false}) {
    final connection = _connection;
    if (connection == null) return;
    final state = _model.state;
    final next = imeWindow(state.doc, state.selection, state.composing);
    if (!force && next == _window) return;
    _foreign = false;
    _previous = _window;
    _window = next;
    CodeTextStats.platformTextSent = math.max(
      CodeTextStats.platformTextSent,
      next.text.length,
    );
    connection.setEditingState(valueOf(next));
  }

  /// The box's size and transform, the caret's rect at the selection's
  /// start and the composing rect, each sent by the connection only when
  /// it changed: at most once a frame (K14).
  void _sendGeometry() {
    final connection = _connection;
    final b = box();
    final geometry = b?.geometry;
    if (connection == null || b == null || !b.attached || geometry == null) {
      return;
    }
    final state = _model.state;
    final doc = state.doc;
    final rows = b.rowsInView;
    final r = state.selection.primary;
    final caret = imeCaretRect(rows, geometry, doc, r.start, r.bias);
    final composing = state.composing;
    connection
      ..setEditableSizeAndTransform(b.size, b.getTransformTo(null))
      ..setCaretRect(caret)
      ..setComposingRect(
        composing == null || composing.isEmpty
            ? caret
            : imeComposingRect(rows, geometry, doc, composing),
      );
  }

  /// Sends the geometry after every frame while connected; a callback
  /// asks for no frame, so an idle view costs nothing.
  void _watchFrames() {
    if (_framesWatched) return;
    _framesWatched = true;
    SchedulerBinding.instance.addPostFrameCallback((_) {
      _framesWatched = false;
      if (!attached) return;
      _sendGeometry();
      _watchFrames();
    }, debugLabel: 'CodeInputClient.geometry');
  }

  @override
  TextEditingValue? get currentTextEditingValue {
    final w = _window;
    return w == null ? null : valueOf(w);
  }

  @override
  AutofillScope? get currentAutofillScope => null;

  /// A whole value from an engine that sends no deltas: the part that
  /// differs from the agreed window, as one delta.
  @override
  void updateEditingValue(TextEditingValue value) {
    final w = _window;
    if (w != null) updateEditingValueWithDeltas([deltaBetween(w, value)]);
  }

  @override
  void updateEditingValueWithDeltas(List<TextEditingDelta> textEditingDeltas) {
    if (!attached || _window == null) return;
    var stale = false;
    var exact = true;
    var echoed = false;
    _applying = true;
    _ownSeen = ownDispatches(_model);
    try {
      for (final (i, d) in textEditingDeltas.indexed) {
        final w = _window!;
        // AppKit's own text for a key the editor took by key (B-TABLE-6):
        // dropped, and the engine gets the window back.
        if (!_model.isComposing && _isEcho(d)) {
          echoed = true;
          continue;
        }
        // After a change from elsewhere the engine's text is not the
        // document's at the window's place either.
        stale = stale || _foreign || d.oldText != w.text;
        if (stale) {
          // Not the window the engine was sent: an insertion lands at the
          // selection, anything else is dropped (B.9.1).
          if (d is TextEditingDeltaInsertion) {
            insertAtSelection(controller, d.textInserted);
          }
          continue;
        }
        final more = i + 1 < textEditingDeltas.length;
        final next = applyDelta(controller, w, d, more: more);
        if (next == null) {
          exact = false;
        } else {
          _window = next;
        }
      }
    } finally {
      _applying = false;
    }
    if (stale) {
      CodeTextStats.imeResyncs++;
      CodeLog.odd(
        'editor sent its input window again',
        () => {'deltas': '${textEditingDeltas.length}', ..._model.logShape},
      );
      _sendWindow(force: true);
    } else if (echoed || (_foreign && !_model.isComposing)) {
      _sendWindow(force: true);
    } else if (!_model.isComposing && (!exact || _nearEdge())) {
      _sendWindow();
    }
  }

  /// Whether [d] is the echo of the key just taken: its text at the
  /// caret, on the window agreed now or the one before the key's send.
  bool _isEcho(TextEditingDelta d) {
    final (from, _, text) = spanOf(d);
    final on = [
      _window,
      _previous,
    ].firstWhere((w) => w != null && w.text == d.oldText, orElse: () => null);
    final placed = on != null && d is! TextEditingDeltaNonTextUpdate;
    return takeKeyEcho(
      controller,
      at: placed ? on.start + from : null,
      text: text,
    );
  }

  /// Whether the caret left the agreed window, or came within [edgeRoom]
  /// of an edge of it that is not a line's edge (a long line's slice).
  bool _nearEdge() {
    final w = _window;
    if (w == null) return true;
    final doc = _model.doc;
    final caret = _model.selection.primary.head;
    final end = w.start + w.text.length;
    if (caret < w.start || caret > end) return true;
    final cutBefore = w.start != doc.lineStart(doc.lineAt(w.start));
    final cutAfter = end != doc.lineEnd(doc.lineAt(end));
    return (cutBefore && caret - w.start < edgeRoom) ||
        (cutAfter && end - caret < edgeRoom);
  }

  /// Does nothing but drop a local composing range still held: a newline
  /// arrives as a `"\n"` delta or `insertNewline:` (B.9.1).
  @override
  void performAction(TextInputAction action) {
    if (action != TextInputAction.newline || !_model.isComposing) return;
    _applying = true;
    _ownSeen = ownDispatches(_model);
    try {
      endCompositionHere(_model);
    } finally {
      _applying = false;
    }
    if (_foreign) _sendWindow(force: true);
  }

  /// A macOS key-binding selector, to the routing's table; none while an
  /// input method composes, whose keys (Enter, Esc, Tab, the arrows,
  /// Backspace) act on the marked text only, never on the document or
  /// the app (the composing guard, B.9.2).
  @override
  void performSelector(String selectorName) {
    if (!_model.isComposing) onSelector(selectorName);
  }

  @override
  void performPrivateCommand(String action, Map<String, dynamic> data) {}

  @override
  void updateFloatingCursor(RawFloatingCursorPoint point) {}

  @override
  void showAutocorrectionPromptRect(int start, int end) {}

  /// The engine let go of this client (another took the input): marked
  /// text is kept as typed and nothing more is sent.
  @override
  void connectionClosed() {
    if (!attached) return;
    controller.updates.removeListener(_changed);
    _connection = null;
    _window = null;
    endCompositionHere(_model);
  }
}
