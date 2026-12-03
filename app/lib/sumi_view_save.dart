part of 'package:nushi/sumi_view.dart';

// The focus check of an editor's save on leaving (ADR 0096, spec SV2):
// here, with the code view, since `source_editor.dart` goes at S6.

/// Whether the focus at [focus] only passes on its way somewhere (an
/// editor whose page is [route] waits to see where): nothing, a scope
/// (after a click on what takes no focus), another page (a dialog, the
/// palette), a menu, find, a read-only code view, or a selection in a
/// transcript or preview (spec SV2). An editable code view, a field or a
/// terminal takes the keys.
bool passing(FocusNode? focus, ModalRoute<Object?>? route) {
  if (focus == null || focus is FocusScopeNode) return true;
  final at = focus.context;
  if (at == null) return true;
  if (ModalRoute.of(at) != route) return true;
  if (at.findAncestorWidgetOfExactType<Menu>() != null ||
      at.findAncestorWidgetOfExactType<MenuAnchor>() != null ||
      at.findAncestorWidgetOfExactType<FindBar>() != null) {
    return true;
  }
  if (at.findAncestorStateOfType<EditableTextState>() != null) return false;
  return CodeText.readOnlyAt(at) ??
      at.findAncestorStateOfType<SelectableRegionState>() != null;
}
