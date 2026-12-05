import 'dart:math';

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:nushi/chats/chat.dart';
import 'package:nushi/chats/chat_looks.dart' show lastOf;
import 'package:nushi/daemon/daemon.dart';
import 'package:nushi/editor/editor_floor.dart';
import 'package:nushi/editor/source_editor.dart';
import 'package:nushi/files/file_view.dart';
import 'package:nushi/settings/settings.dart';
import 'package:nushi/theme/theme.dart';
import 'package:re_editor/re_editor.dart';
import 'package:sumi/sumi.dart' show CodePlace, CodeTextController;

// Where each open file stands in the Files pane, kept across launches
// (ADR 0027's amendment of 2026-12-02): Nushi restarts for each update,
// and a file opens at its top line and cursor from its first frame. All of
// it lives here: each view's scrolling is made by [placedFloor] (the
// editor) or [placedScroll] (the read-only view), which find the file they
// show from the Files pane's [FileView] above them (none elsewhere: they
// then scroll as any list does). The code view (sumi's CodeText) opens at
// its place through its controller and tells it with one line each where
// it opens and goes: [placeOpening], [followPlace], [leavePlace].

/// A file's place in its view: the line at its top, a line number (not a
/// pixel offset, which the font and the wrapping change), and the cursor
/// (its line and column, from 0). A read-only view has no cursor: it
/// carries the one kept.
@immutable
final class FilePlace {
  const new({this.top = 0, this.line = 0, this.column = 0});

  /// The largest number kept: past it a saved value is nonsense.
  static const int most = 1 << 30;

  final int top;
  final int line;
  final int column;

  /// Whether it's where a file opens anyway, so isn't worth keeping.
  bool get isStart => top == 0 && line == 0 && column == 0;

  /// What's saved: `[top, line, column]`.
  List<int> get json => [top, line, column];

  /// [saved] read: null unless it's three whole numbers from 0 to [most].
  static FilePlace? read(Object? saved) {
    if (saved is! List || saved.length != 3) return null;
    final n = [
      for (final v in saved)
        if (v is int && v >= 0 && v <= most) v,
    ];
    if (n.length != 3) return null;
    return FilePlace(top: n[0], line: n[1], column: n[2]);
  }

  @override
  bool operator ==(Object other) =>
      other is FilePlace &&
      other.top == top &&
      other.line == line &&
      other.column == column;

  @override
  int get hashCode => Object.hash(top, line, column);

  @override
  String toString() => 'FilePlace($top, $line, $column)';
}

/// The most places kept for a chat.
const int mostPlaces = 200;

/// The most chats whose places are kept, the last changed.
const int mostPlaceChats = 50;

/// The most bytes of JSON the places take.
const int mostPlaceBytes = 64 << 10;

/// `filePlacesKept` (settings.dart) read from what's saved: each chat's
/// files' places, by chat id, then by the file's name in the chat's folder
/// (as `fileTabs` names its tabs); a part of the wrong type is left out.
/// Only places of a chat's kept or open tabs are saved, as the app goes to
/// the back or quits ([keepFilePlaces]); a tab closing drops its place.
Map<String, Map<String, FilePlace>> readFilePlaces(Object? saved) => {
  if (saved is Map)
    for (final MapEntry(:key, :value) in saved.entries)
      if (key is String && value is Map)
        if (_places(value) case final p when p.isNotEmpty) key: p,
};

/// What's saved of `filePlacesKept`.
Object? writeFilePlaces(Map<String, Map<String, FilePlace>> m) => {
  for (final MapEntry(key: id, value: places) in m.entries)
    id: {for (final MapEntry(:key, :value) in places.entries) key: value.json},
};

Map<String, FilePlace> _places(Map<Object?, Object?> saved) => {
  for (final MapEntry(:key, :value) in saved.entries.take(mostPlaces))
    if (key is String && key.isNotEmpty)
      if (FilePlace.read(value) case final p? when !p.isStart) key: p,
};

/// One chat's places as its views tell them: read from a view while it
/// shows, kept as it goes, dropped as its tab closes.
final class _Places {
  new(this.chat) {
    chat.files.tabs.addListener(_closed);
  }

  final ChatState chat;
  final kept = <String, FilePlace>{};
  final live = <String, FilePlace? Function()>{};

  String name(String path) => relativeIn(chat.folder, path);

  /// [path]'s place now: its view's, else kept here or from the last
  /// launch.
  FilePlace? operator [](String path) {
    final n = name(path);
    return live[n]?.call() ?? kept[n] ?? filePlacesKept.value[chat.id]?[n];
  }

  /// [path]'s place as its view opens.
  FilePlace? opening(String path) {
    final n = name(path);
    return kept[n] ?? filePlacesKept.value[chat.id]?[n];
  }

  void follow(String path, FilePlace? Function() now) => live[name(path)] = now;

  /// [path]'s view, told by [now], goes, at [place].
  void leave(String path, FilePlace? Function() now, FilePlace? place) {
    final n = name(path);
    if (!identical(live[n], now)) return;
    live.remove(n);
    if (place != null) kept[n] = place;
  }

  /// A tab closed: its place goes, here and from what's saved.
  void _closed() {
    final open = {for (final f in chat.files.tabs.value) name(f.path)};
    kept.removeWhere((n, _) => !open.contains(n));
    live.removeWhere((n, _) => !open.contains(n));
    final saved = filePlacesKept.value[chat.id];
    final wasKept = fileTabsKept.value[chat.id]?.tabs ?? const <String>[];
    if (saved == null) return;
    final gone = [
      for (final n in saved.keys)
        if (!open.contains(n) && !wasKept.contains(n)) n,
    ];
    if (gone.isEmpty) return;
    final rest = {...saved}..removeWhere((n, _) => gone.contains(n));
    filePlacesKept.value = {...filePlacesKept.value, chat.id: rest}
      ..removeWhere((_, places) => places.isEmpty);
  }
}

final _byChat = Expando<_Places>('file places');

_Places _placesOf(ChatState chat) => _byChat[chat] ??= _Places(chat);

/// Where [chat]'s file [path] stands now, if anywhere but its start.
FilePlace? placeOf(ChatState chat, String path) => _placesOf(chat)[path];

/// Saves where every chat's files stand (the app going to the back or
/// quitting): the places of its open tabs, and of those kept but not yet
/// back; one save, and none when nothing changed.
void keepFilePlaces(Daemon d) {
  if (d.remote) return;
  final was = filePlacesKept.value;
  final changed = <String, Map<String, FilePlace>?>{};
  for (final chat in d.chats.values) {
    final places = _byChat[chat];
    if (places == null) continue;
    final names = {
      for (final f in chat.files.tabs.value) places.name(f.path),
      ...?fileTabsKept.value[chat.id]?.tabs,
    }.take(mostPlaces);
    final now = {
      for (final n in names)
        if (places[n] case final p? when !p.isStart) n: p,
    };
    if (!_same(now, was[chat.id] ?? const {})) {
      changed[chat.id] = now.isEmpty ? null : now;
    }
  }
  if (changed.isEmpty) return;
  filePlacesKept.value = lastOf(
    {
      for (final MapEntry(:key, :value) in was.entries)
        if (!changed.containsKey(key)) key: value,
      for (final MapEntry(:key, :value) in changed.entries) key: ?value,
    },
    most: mostPlaceChats,
    bytes: mostPlaceBytes,
    json: (m) => {for (final e in m.entries) e.key: e.value.json},
  );
}

bool _same(Map<String, FilePlace> a, Map<String, FilePlace> b) =>
    a.length == b.length && a.entries.every((e) => b[e.key] == e.value);

/// The Files pane's file shown above [context], if it's there.
ShownFile? _shownAt(BuildContext context) =>
    context.findAncestorWidgetOfExactType<FileView>()?.shown;

/// The chat of the Files pane's file shown above [context], if it's
/// there: whose places a code view there keeps.
ChatState? filesChatAt(BuildContext context) => _shownAt(context)?.chat;

/// Where [chat]'s file [path] opens in a code view: where its view still
/// showing it stands (a read-only file that turns editable swaps views
/// there, spec C.1.4), else its kept place, else the last launch's; null
/// at its start, or outside the Files pane (no [chat]). The controller
/// takes it, top line and caret, before its view's first layout.
CodePlace? placeOpening(ChatState? chat, String path) {
  if (chat == null) return null;
  final kept = _placesOf(chat)[path];
  if (kept == null) return null;
  return CodePlace(topLine: kept.top, line: kept.line, column: kept.column);
}

/// What tells each code view's place while it shows, by its controller.
final _telling = Expando<FilePlace? Function()>('code view place');

/// [chat]'s file [path] shows in a code view of [controller]: its place
/// is the view's while it shows (what [keepFilePlaces] saves).
void followPlace(ChatState? chat, String path, CodeTextController controller) {
  if (chat == null) return;
  FilePlace? now() {
    final p = controller.place;
    return FilePlace(top: p.topLine, line: p.line, column: p.column);
  }

  _placesOf(chat).follow(path, _telling[controller] = now);
}

/// [controller]'s view of [chat]'s file [path] goes: its place is kept
/// for the file's next view, until its tab closes. Before the controller
/// is disposed.
void leavePlace(ChatState? chat, String path, CodeTextController controller) {
  final now = _telling[controller];
  if (chat == null || now == null) return;
  _telling[controller] = null;
  _placesOf(chat).leave(path, now, now());
}

/// The line at [edge] down a view whose laid-out lines are [lines]
/// (index, top and height on the screen): the one across it, or the next
/// when less than half of it shows below.
int topLineOf(Iterable<(int, double, double)> lines, double edge) {
  (int, double, double)? last;
  for (final l in lines) {
    final (index, top, height) = l;
    final bottom = top + height;
    if (bottom > edge) return bottom - edge < height / 2 ? index + 1 : index;
    last = l;
  }
  return last?.$1 ?? 0;
}

/// Puts [place]'s cursor in [c], on its last line or before when the file
/// has fewer now, at its column or the line's end.
void putCursor(CodeLineEditingController c, FilePlace? place) {
  if (place == null || (place.line == 0 && place.column == 0)) return;
  final lines = c.codeLines;
  if (lines.length == 0) return;
  final line = min(place.line, lines.length - 1);
  final column = min(place.column, lines[line].length);
  c.selection = CodeLineSelection.collapsed(index: line, offset: column);
}

/// The editors whose file's cursor was put back: each edit once, as it's
/// made (a tab shown again keeps its own).
final _cursorBack = Expando<bool>('cursor put back');

/// The file editor's scrolling down ([SourceEditor]'s), [lines] its lines
/// as re_editor laid them out: in the Files pane, it opens at its file's
/// kept top line from the first frame, its cursor where it was, and tells
/// its place while it shows.
FlooredScroll placedFloor(CodeIndicatorValue? Function() lines) =>
    _PlacedFloor(lines);

class _PlacedFloor extends FlooredScroll {
  new(this.lines);

  final CodeIndicatorValue? Function() lines;
  (ShownFile, FilePlace? Function())? _following;

  @override
  ScrollPosition createScrollPosition(
    ScrollPhysics physics,
    ScrollContext context,
    ScrollPosition? oldPosition,
  ) {
    final p = super.createScrollPosition(physics, context, oldPosition);
    final at = context.storageContext;
    final shown = _shownAt(at);
    final editor = at.findAncestorWidgetOfExactType<SourceEditor>();
    if (shown == null || editor == null || _following != null) return p;
    final places = _placesOf(shown.chat);
    final kept = places.opening(shown.path);
    final c = editor.edit.controller;
    if (!(_cursorBack[editor.edit] ?? false)) {
      _cursorBack[editor.edit] = true;
      // Once this build is done: re_editor's own widgets hear of it.
      WidgetsBinding.instance.addPostFrameCallback((_) => putCursor(c, kept));
    }
    final top = min(kept?.top ?? 0, c.codeLines.length - 1);
    if (oldPosition == null && top > 0) {
      // re_editor first lays out from the line it guesses at the offset,
      // a line's height for each line above (not yet measured): just
      // short of the kept line's guess, that line opens at the top,
      // wrapped or not.
      p.correctPixels(editor.padding.top + top * _lineHeight(at) - 0.01);
    }
    FilePlace? now() {
      final laid = lines()?.paragraphs;
      if (laid == null || laid.isEmpty) return null;
      final s = c.selection;
      return FilePlace(
        top: topLineOf([for (final l in laid) (l.index, l.top, l.height)], 0),
        line: s.extentIndex,
        column: s.extentOffset,
      );
    }

    places.follow(shown.path, now);
    _following = (shown, now);
    return p;
  }

  @override
  void detach(ScrollPosition position) {
    if (_following case (final shown, final now)) {
      _placesOf(shown.chat).leave(shown.path, now, now());
      _following = null;
    }
    super.detach(position);
  }
}

/// A line's height as the editor draws it (its code at 12, no scaling).
double _lineHeight(BuildContext context) {
  final theme = NushiTheme.of(context);
  final line = TextPainter(
    text: TextSpan(text: '0', style: theme.code(theme.t.text, size: 12)),
    textDirection: TextDirection.ltr,
  )..layout();
  final height = line.height;
  line.dispose();
  return height;
}

/// A read-only view's scrolling down (`SourceView`'s), [sliver] its lines
/// as laid out, [top] the room above them and [topLine] the line at its
/// top: in the Files pane it opens at its file's kept top line, inside
/// its first layout (lines of different heights, wrapped, are guessed
/// from those laid out, then found; past the end it stops at the end),
/// and tells its place while it shows.
ScrollController placedScroll(
  RenderSliverMultiBoxAdaptor? Function() sliver,
  double Function() top,
  int Function() topLine,
) => _PlacedScroll(sliver, top, topLine);

class _PlacedScroll extends ScrollController {
  new(this.sliver, this.top, this.topLine);

  final RenderSliverMultiBoxAdaptor? Function() sliver;
  final double Function() top;
  final int Function() topLine;
  (ShownFile, FilePlace? Function())? _following;

  /// Its place as last laid out: as it goes, its lines can't be read.
  FilePlace? _last;
  bool _reading = false;

  /// It scrolled: its place is read once the lines are laid out there.
  void _scrolled() {
    if (_reading) return;
    _reading = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _reading = false;
      if (_following case (_, final now)) _last = now() ?? _last;
    });
  }

  @override
  ScrollPosition createScrollPosition(
    ScrollPhysics physics,
    ScrollContext context,
    ScrollPosition? oldPosition,
  ) {
    final shown = _shownAt(context.storageContext);
    var line = 0;
    if (shown != null && _following == null) {
      final places = _placesOf(shown.chat);
      final kept = places.opening(shown.path);
      if (oldPosition == null) line = kept?.top ?? 0;
      FilePlace? now() {
        if (sliver()?.firstChild == null) return null;
        final was = places.opening(shown.path);
        return FilePlace(
          top: topLine(),
          line: was?.line ?? 0,
          column: was?.column ?? 0,
        );
      }

      places.follow(shown.path, now);
      _following = (shown, now);
      _last = kept;
    }
    return _Placing(
      this,
      line,
      physics: physics,
      context: context,
      oldPosition: oldPosition,
      debugLabel: debugLabel,
    )..addListener(_scrolled);
  }

  @override
  void detach(ScrollPosition position) {
    position.removeListener(_scrolled);
    if (_following case (final shown, final now)) {
      _placesOf(shown.chat).leave(shown.path, now, _last);
      _following = null;
    }
    super.detach(position);
  }
}

class _Placing extends ScrollPositionWithSingleContext {
  new(
    this._to,
    this._line, {
    required super.physics,
    required super.context,
    super.oldPosition,
    super.debugLabel,
  });

  final _PlacedScroll _to;
  final int _line;

  /// Layouts left to find the line: a viewport lays out 10 at most.
  int _tries = 5;

  @override
  bool applyContentDimensions(double minScrollExtent, double maxScrollExtent) {
    if (_tries > 0 && _line > 0) {
      _tries--;
      final at = _target()?.clamp(minScrollExtent, maxScrollExtent);
      if (at != null && (at - pixels).abs() >= 0.5) {
        correctPixels(at);
        return false; // laid out again, there
      }
      _tries = 0; // there, or as near as it goes: scrolled by hand after
    }
    return super.applyContentDimensions(minScrollExtent, maxScrollExtent);
  }

  /// Where the line's top is, or as near as the lines laid out tell
  /// (only their offsets: a child's size is its sliver's to read now).
  double? _target() {
    final s = _to.sliver();
    final first = s?.firstChild;
    if (s == null || first == null) return null;
    final top = _to.top();
    var last = first;
    for (RenderBox? c = first; c != null; c = s.childAfter(c)) {
      if (s.indexOf(c) == _line) return top + s.childScrollOffset(c)!;
      last = c;
    }
    final from = s.childScrollOffset(first)!;
    final to = s.childScrollOffset(last)!;
    final (a, b) = (s.indexOf(first), s.indexOf(last));
    if (b == a) return null;
    final each = max((to - from) / (b - a), 1);
    return max(0, top + to + (_line - b) * each);
  }
}
