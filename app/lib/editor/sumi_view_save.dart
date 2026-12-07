part of 'package:nushi/editor/sumi_view.dart';

// A file being edited saves when the focus leaves its code view for
// somewhere that takes the keys (the prompt box, a terminal, another
// editor or pane), and when the view goes (another tab or chat); not for
// a menu, the palette, a dialog, find, a file's reply box over a selection
// (`SourceReply`'s, which gives the focus back; the transcript's and a
// pull request's take the keys), a read-only code view, or a selection
// in the transcript or a preview, which wait for where the focus goes
// next (ADR 0096, spec SV2).

/// The save on leaving of [CodeTextView.editing]: its editor's focus,
/// followed once it leaves until it lands somewhere that takes the keys.
mixin _SaveOnLeave on State<CodeTextView> {
  /// The editor's focus node, followed; null for a read-only view.
  late final FocusNode? editorFocus = widget.edit == null
      ? null
      : (FocusNode(debugLabel: 'code editor')..addListener(_focusChanged));
  ModalRoute<Object?>? _route;
  bool _following = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _route = ModalRoute.of(context);
  }

  @override
  void dispose() {
    _unfollow();
    editorFocus?.dispose();
    // Another tab, the pane closed, another chat: the focus went
    // elsewhere with the view.
    if (widget.edit case final edit? when edit.canSave) {
      unawaited(edit.save());
    }
    super.dispose();
  }

  void _focusChanged() {
    final edit = widget.edit;
    if (editorFocus!.hasFocus) {
      _unfollow();
    } else if (edit != null && edit.canSave && !_following) {
      _following = true;
      FocusManager.instance.addListener(_moved);
      WidgetsBinding.instance.addPostFrameCallback((_) => _moved());
    }
  }

  void _unfollow() {
    if (!_following) return;
    _following = false;
    FocusManager.instance.removeListener(_moved);
  }

  /// Where the focus went since it left: somewhere that takes the keys
  /// saves; somewhere that only passes waits.
  void _moved() {
    if (!_following || !mounted) return;
    if (editorFocus!.hasFocus) return _unfollow();
    if (passing(FocusManager.instance.primaryFocus, _route)) return;
    _unfollow();
    if (widget.edit case final edit?) unawaited(edit.save());
  }
}

/// Whether the focus at [focus] only passes on its way somewhere (an
/// editor whose page is [route] waits to see where): nothing, a scope
/// (after a click on what takes no focus), another page (a dialog, the
/// palette), a menu, find, a file's reply box over a selection, a
/// read-only code view, or a selection in a transcript or preview (spec
/// SV2). An editable code view, a field (the transcript's reply box
/// among them) or a terminal takes the keys.
bool passing(FocusNode? focus, ModalRoute<Object?>? route) {
  if (focus == null || focus is FocusScopeNode) return true;
  final at = focus.context;
  if (at == null) return true;
  if (ModalRoute.of(at) != route) return true;
  if (at.findAncestorWidgetOfExactType<Menu>() != null ||
      at.findAncestorWidgetOfExactType<MenuAnchor>() != null ||
      at.findAncestorWidgetOfExactType<FindBar>() != null ||
      (at.findAncestorWidgetOfExactType<ReplyBox>() != null &&
          at.findAncestorWidgetOfExactType<SourceReply>() != null)) {
    return true;
  }
  if (at.findAncestorStateOfType<EditableTextState>() != null) return false;
  return CodeText.readOnlyAt(at) ??
      at.findAncestorStateOfType<SelectableRegionState>() != null;
}
