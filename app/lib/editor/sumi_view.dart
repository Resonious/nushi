import 'dart:async';

import 'package:flutter/foundation.dart' show listEquals;
import 'package:nushi/chats/chat.dart';
import 'package:nushi/composer/replies.dart' show ReplyBox;
import 'package:nushi/controls/menu.dart' show Menu;
import 'package:nushi/controls/transcript_find.dart' show FindBar;
import 'package:nushi/editor/blame.dart';
import 'package:nushi/editor/blame_column.dart';
import 'package:nushi/editor/blame_gutter.dart';
import 'package:nushi/editor/change_mark_column.dart';
import 'package:nushi/editor/file_edit.dart';
import 'package:nushi/editor/go_to_line.dart';
import 'package:nushi/editor/line_changes.dart';
import 'package:nushi/editor/line_follow.dart';
import 'package:nushi/editor/source_menu.dart';
import 'package:nushi/editor/source_reply.dart';
import 'package:nushi/editor/source_spans.dart' show defaultTabSize;
import 'package:nushi/editor/sumi_find.dart';
import 'package:nushi/editor/sumi_keys.dart';
import 'package:nushi/editor/sumi_menu.dart';
import 'package:nushi/editor/sumi_theme.dart';
import 'package:nushi/editor/syntax.dart' show languageKey, sourceLanguage;
import 'package:nushi/editor/syntax_spans.dart';
import 'package:nushi/files/file_folds.dart';
import 'package:nushi/files/file_places.dart';
import 'package:nushi/files/files_pane.dart' show collapseFilesPane;
import 'package:nushi/flutter_ui.dart';
import 'package:nushi/motion/motion.dart' show Waits;
import 'package:nushi/preview/preview.dart' show baseName;
import 'package:nushi/preview/preview_find.dart' show FindInSlot, FindSlot;
import 'package:nushi/preview/preview_text.dart';
import 'package:nushi/settings/settings.dart' show newEditorOn, showWhitespace;
import 'package:nushi/theme/theme.dart';
import 'package:sumi/sumi.dart';

part 'sumi_view_save.dart';

/// A file's text in sumi's code view (ADR 0156): what the read-only
/// `SourceView` shows on the desktop, with a caret the keys move, laid
/// out only where it shows. Highlighted for its language, by [path]'s
/// name or a `#!` line ([sourceLanguage], [nushiSyntax]), in the
/// document's worker, plain until then. JSON shows pretty-printed.
/// With [wrap] off a long line runs on and scrolls sideways under the
/// line numbers; a switch keeps the top line. With a [base] the lines
/// that differ from it have change marks in the gutter (ADR 0131), with
/// [blame] a Blame column left of the numbers (issue #78);
/// pretty-printed JSON's lines aren't the file's, so it has neither.
/// With [menu] a right-click opens its menu, and text selected with the
/// pointer has Reply over it (`SourceReply`); under a [FindSlot] ⌘F finds
/// in every line. In the Files pane it opens at the file's kept place
/// (`file_places.dart`) with its folds (`file_folds.dart`; not for
/// pretty-printed JSON, whose lines aren't the file's).
///
/// [CodeTextView.editing] is the same view of a file being edited (ADR
/// 0096, spec C.1.3, the new editor's switch on): its text in the
/// edit's controller, its marks and Blame worked out again as typing
/// pauses. It saves when the focus leaves for somewhere that takes the
/// keys and when it goes, not for what only passes ([passing]); Esc on
/// the Mac collapses an expanded Files pane, as the pane's own Esc does
/// elsewhere, and ⌃G (Ctrl+Shift+G) asks for a line to go to.
class CodeTextView extends StatefulWidget {
  const new(
    this.text, {
    required this.path,
    super.key,
    this.padding,
    this.wrap = true,
    this.tabSize = defaultTabSize,
    this.guides = false,
    this.pastEnd = false,
    this.base,
    this.menu,
    this.blame,
  }) : edit = null,
       controller = null;

  /// [edit]'s file, its text in [controller], which the edit owns.
  const new editing({
    required FileEdit this.edit,
    required CodeTextController this.controller,
    required this.path,
    super.key,
    this.padding,
    this.wrap = true,
    this.tabSize = defaultTabSize,
    this.guides = false,
    this.pastEnd = false,
    this.base,
    this.menu,
    this.blame,
  }) : text = '';

  /// The file's text, its own line endings kept; empty while editing,
  /// where the [controller] holds it.
  final String text;

  /// The edit it shows, saved when the focus leaves it; null: read-only.
  final FileEdit? edit;

  /// The edit's controller; null: the view makes its own, read-only.
  final CodeTextController? controller;

  /// The file's path, as its tab names it.
  final String path;

  /// Space around the gutter and the text.
  final EdgeInsets? padding;

  /// Whether long lines wrap.
  final bool wrap;

  /// The columns between tab stops.
  final int tabSize;

  /// Whether its indent guides are drawn.
  final bool guides;

  /// Whether it scrolls on past its last line, to the top.
  final bool pastEnd;

  /// The last commit's text, its lines marked against; null marks none.
  final String? base;

  /// What its right-click menu does; null: it has none.
  final SourceActions? menu;

  /// Its Blame, while on; null: no column.
  final BlameShown? blame;

  @override
  State<CodeTextView> createState() => _CodeTextViewState();
}

class _CodeTextViewState extends State<CodeTextView>
    with FindInSlot<CodeTextView>, CodeFind<CodeTextView>, _SaveOnLeave {
  /// The Files pane's chat it shows a file of, whose places it keeps.
  late final ChatState? _chat = filesChatAt(context);
  late CodeTextController _controller;
  late String _shown; // the text shown: the file's, or JSON pretty-printed
  late bool _own; // whether _shown's lines are the file's own
  late final ChangeMarkColumn _marks = ChangeMarkColumn(
    controller: _controller,
    tokens: NushiTheme.of(context).t,
  )..follow = LineFollow();
  late final BlameColumn _blameColumn =
      BlameColumn(theme: NushiTheme.of(context), onOpen: (_) {})
        ..controller = _controller
        ..follow = LineFollow();
  List<GutterColumn> _gutters = const [];
  bool _read = false; // its marks and Blame worked out once
  int _markings = 0; // marks land only for the latest base and text
  int _blamings = 0; // blame lands only for the latest answer and text
  Timer? _typing; // marks and Blame again once typing pauses

  bool get _editing => widget.edit != null;

  @override
  CodeTextController get findIn => _controller;

  @override
  void initState() {
    super.initState();
    _show(widget);
    _controller = _open();
  }

  /// Takes [w]'s text: the text shown, and whether its lines are the
  /// file's own (not reformatted JSON), worked out once a text, not on
  /// every read of the marks and columns. An edit's are its own.
  void _show(CodeTextView w) {
    if (w.edit != null) {
      _shown = '';
      _own = true;
      return;
    }
    _shown = w.path.toLowerCase().endsWith('.json')
        ? prettyJson(w.text)
        : w.text;
    _own =
        identical(_shown, w.text) || _shown.trimRight() == w.text.trimRight();
  }

  CodeTextController _open() {
    if (widget.controller case final c?) {
      c
        ..tabSize = widget.tabSize
        ..updates.addListener(_updated);
      followPlace(_chat, widget.path, c);
      followFolds(_chat, widget.path, c);
      return c;
    }
    final c = CodeTextController(
      _shown,
      readOnly: true,
      place: placeOpening(_chat, widget.path),
      folds: _own ? foldsOpening(_chat, widget.path) : const [],
      tabSize: widget.tabSize,
      language: switch (sourceLanguage(widget.path, _shown)) {
        final language? => languageKey(language),
        null => null,
      },
      syntax: nushiSyntax,
    );
    c.updates.addListener(_updated);
    followPlace(_chat, widget.path, c);
    if (_own) followFolds(_chat, widget.path, c);
    return c;
  }

  /// Lets go of [c], the view of [path]: disposed when the view made it,
  /// an edit's left to its edit.
  void _close(CodeTextController c, String path, {required bool own}) {
    leavePlace(_chat, path, c);
    c.updates.removeListener(_updated);
    if (own) c.dispose();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _marks.tokens = NushiTheme.of(context).t;
    _blameColumn.theme = NushiTheme.of(context);
    if (_read) return;
    _read = true;
    _mark();
    _blame();
  }

  @override
  void didUpdateWidget(CodeTextView old) {
    super.didUpdateWidget(old);
    if (old.path != widget.path ||
        !identical(old.controller, widget.controller)) {
      // Another file: a view of its own, at its own place.
      _close(_controller, old.path, own: old.controller == null);
      _show(widget);
      _controller = _open();
      _marks.controller = _controller;
      _blameColumn.controller = _controller;
      findTextChanged(null);
    } else if (!_editing && old.text != widget.text) {
      // The file changed: read again, the place and selection mapped.
      _show(widget);
      _controller.replaceAll(_shown);
    }
    _controller.tabSize = widget.tabSize;
    if (old.text != widget.text ||
        old.path != widget.path ||
        old.base != widget.base) {
      _mark();
    }
    if (old.text != widget.text ||
        old.path != widget.path ||
        !identical(old.blame?.blamed, widget.blame?.blamed)) {
      _blame();
    }
  }

  @override
  void dispose() {
    _typing?.cancel();
    _close(_controller, widget.path, own: widget.controller == null);
    _marks.dispose();
    _blameColumn.dispose();
    super.dispose();
  }

  void _updated() {
    final u = _controller.updates.value;
    if (u == null || !u.docChanged) return;
    findTextChanged(u.firstLine);
    if (!_editing) return;
    // Until the pause works them out again, the cells follow the edit.
    _marks
      ..follow?.follow(u.changes)
      ..followed();
    _blameColumn
      ..follow?.follow(u.changes)
      ..followed();
    _typing?.cancel();
    _typing = Timer(Waits.typing, () {
      if (!mounted) return;
      _mark();
      _blame();
    });
  }

  /// The text the marks and Blame read: the shown text, or the edit's now.
  String get _marked => _editing ? _controller.document.text : _shown;

  /// The gutter's columns: Blame while on, the change marks with a base;
  /// a new list only when which ones changes, so a rebuild relays out
  /// nothing. Called where a build follows.
  void _columns() {
    final now = <GutterColumn>[
      if (widget.blame != null && _own) _blameColumn,
      if (widget.base != null && _own) _marks,
    ];
    if (!listEquals(now, _gutters)) _gutters = now;
  }

  /// Its lines' change marks against [CodeTextView.base]: none without
  /// one, or when the lines shown aren't the file's own; a long file's
  /// once worked out, the last ones showing meanwhile.
  void _mark() {
    final marked = ++_markings;
    final base = widget.base;
    if (base == null || !_own) {
      _marks.cells = const [];
      _columns();
      return;
    }
    // The lines the marks count, as `textLines` does: a last break ends
    // the last line, so a removal at the end marks its foot, not the
    // empty row the document has after it.
    final text = _marked;
    final (doc, version) = (_controller.document, _controller.version);
    final lines = textLines(text).length;
    void take(List<LineMark> marks) {
      if (!mounted || marked != _markings) return;
      _marks.follow?.start(_controller, doc, version);
      _marks.cells = marks.isEmpty ? const [] : markCells(marks, lines);
      _marks.followed();
    }

    switch (lineMarksSoon(base, text)) {
      case final List<LineMark> marks:
        take(marks);
      case final Future<List<LineMark>> later:
        later.then(take).ignore();
    }
    _columns();
  }

  /// Its lines' Blame while on: none when the lines aren't the file's own.
  void _blame() {
    final blamings = ++_blamings;
    final shown = widget.blame;
    _columns();
    if (shown == null || !_own) {
      _blameColumn.cells = const [];
      return;
    }
    final column = _blameColumn..onOpen = shown.onOpen;
    final (doc, version) = (_controller.document, _controller.version);
    void take(List<BlameCell> cells) {
      if (!mounted || blamings != _blamings) return;
      column.follow?.start(_controller, doc, version);
      column
        ..cells = cells
        ..followed();
    }

    switch (blameCells(shown.blamed, _marked)) {
      case final List<BlameCell> cells:
        take(cells);
      case final Future<List<BlameCell>> later:
        later.then(take).ignore();
    }
  }

  Widget _code(
    BuildContext context, {
    void Function(CodeTap tap)? onSecondaryTap,
  }) => ListenableBuilder(
    listenable: Listenable.merge([showWhitespace, roomAbove]),
    builder: (context, _) {
      final pad = widget.padding ?? EdgeInsets.zero;
      return CodeText(
        controller: _controller,
        theme: codeTextTheme(context),
        wrap: widget.wrap,
        whitespace: showWhitespace.value,
        indentGuides: widget.guides,
        scrollPastEnd: widget.pastEnd,
        padding: roomAbove.value
            ? pad.copyWith(top: pad.top + FindBar.height)
            : pad,
        marks: findMarks,
        gutters: _gutters,
        focusNode: editorFocus,
        keys: codeTextKeys(),
        onEscape: _editing ? () => _escape(context) : null,
        onGoToLine: _editing || newEditorOn ? _goToLine : null,
        onSecondaryTap: onSecondaryTap,
        scrollbarBuilder: _scrollbar,
        semanticsLabel: baseName(widget.path),
      );
    },
  );

  void _goToLine() => unawaited(goToLine(context, _controller));

  /// Esc in the editor: closes its right-click menu when open, as Esc does
  /// in a read-only view, else collapses the Files pane (spec C-D14).
  void _escape(BuildContext context) {
    if (!CodeTextMenu.closeAbove(context)) collapseFilesPane(context);
  }

  static Widget _scrollbar(
    BuildContext context,
    ScrollController controller,
    Axis axis,
    Widget child,
  ) => MacScrollbar(
    controller: controller,
    notificationPredicate: (n) => n.metrics.axis == axis,
    child: child,
  );

  @override
  Widget build(BuildContext context) {
    final menu = widget.menu;
    return findFrame(
      menu == null
          ? _code(context)
          : SourceReply(
              controller: _controller,
              actions: menu,
              child: CodeTextMenu(
                controller: _controller,
                actions: menu,
                onFind: find?.open,
                builder: (context, tap) => _code(context, onSecondaryTap: tap),
              ),
            ),
    );
  }
}
