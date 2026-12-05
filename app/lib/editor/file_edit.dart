import 'package:nushi/daemon/daemon.dart';
import 'package:nushi/daemon/errors.dart';
import 'package:nushi/editor/code_edit_buffer.dart';
import 'package:nushi/editor/edit_buffer.dart';
import 'package:nushi/editor/file_text.dart';
import 'package:nushi/editor/merge_lines.dart';
import 'package:nushi/editor/re_edit_buffer.dart';
import 'package:nushi/editor/tab_indent.dart';
import 'package:nushi/flutter_ui.dart';
import 'package:nushi/gen/nushi/v1/nushi.pb.dart';
import 'package:nushi/settings/settings.dart' show tabSize;
import 'package:re_editor/re_editor.dart';
import 'package:sumi/sumi.dart';

/// A file's text being edited in the preview (ADR 0096): the editor's
/// buffer, and the version on disk it was read from (its base), as the
/// daemon's watch and saves tell of it. It outlives the file's view (a
/// tab shown again, another chat picked), as its chat keeps it
/// (`ChatState.edits`), until its tab closes. Its engine is picked as it
/// is made and kept until then (spec C.1.6): re_editor's, or sumi's with
/// the new code editor on, which keeps each line's own ending (R6).
class FileEdit extends ChangeNotifier {
  /// [file], version [sha] on disk, in re_editor's engine, or in sumi's
  /// with [newEditor], there opening at [place] with [folds] (C.1.4).
  new(
    this.daemon,
    this.chatId,
    this.path,
    FileText file,
    String sha, {
    bool newEditor = false,
    CodePlace? place,
    List<KeptFold> folds = const [],
  }) : codec = file.codec,
       _baseSha = sha,
       tabs = !newEditor && indentsWithTabs(path, file.text) {
    buffer = newEditor
        ? CodeEditBuffer.forFile(
            path,
            file.text,
            tabs: indentsWithTabs(path, ''),
            place: place,
            folds: folds,
          )
        : ReEditBuffer.forFile(path, file.text, tabs: tabs);
    _base = buffer.text;
    buffer.clean.addListener(_cleanFlipped);
    buffer.composingListenable.addListener(_composingChanged);
  }

  final Daemon daemon;
  final String chatId;
  final String path; // as its tab names it

  /// The editing engine: the text, its history and its clean flag.
  late final EditBuffer buffer;

  /// re_editor's controller, on its engine (its editor's views read it).
  CodeLineEditingController get controller =>
      (buffer as ReEditBuffer).controller;

  /// sumi's controller, on the new engine; null on re_editor's.
  CodeTextController? get code => switch (buffer) {
    final CodeEditBuffer b => b.controller,
    _ => null,
  };

  /// How the disk's version is written: a save writes it so.
  FileCodec codec;

  late EditText _base;
  String _baseSha;

  /// The file indents with tabs (its base, as `indentsWithTabs` tells):
  /// re_editor's Tab, ⇧Tab and Return indent with them. sumi's engine
  /// takes its indent from the buffer's.
  bool tabs;

  /// The disk's version that overlaps the edits (a conflict), while it's
  /// unresolved.
  FileVersion? theirs;

  /// The file went from disk while there were unsaved edits.
  bool deleted = false;

  /// A change from disk was merged into the edits, until the note's
  /// dismissed or the file's saved.
  bool merged = false;

  String? _readOnly;

  /// Why the disk's version can't be edited now, while it can't ("it's
  /// over 1 MiB."): the edits are kept, but can't be saved, and the
  /// buffer refuses edits (R7).
  String? get readOnly => _readOnly;

  set readOnly(String? why) {
    _readOnly = why;
    buffer.readOnly = why != null;
  }

  /// Why the last save failed, until one works.
  String? error;

  /// The text differs from the disk's version it was read from.
  bool get unsaved => !buffer.isClean;

  /// The text as the editor has it, `\n` line ends.
  String get text => _plain(buffer.text);

  /// The base: the disk's text the edits started from, `\n` line ends.
  String get baseText => _plain(_base);

  /// Whether a save would write now.
  bool get canSave => unsaved && theirs == null && !deleted && readOnly == null;

  /// Whether each line keeps its own ending (the new engine's), passed to
  /// every decoding of the file's versions (C-D18).
  bool get _perLine => buffer.perLineEndings;

  /// The sum of the version a save before this one replaced: watch
  /// messages still carrying it are older than the save, until one with
  /// any other sum comes, or a watch starts. Only the watch's messages
  /// are checked against it: a save's Stale reply is the disk now.
  String? _ignore;

  /// How many watch messages came, and the last one's sum ('' gone).
  int _heard = 0;
  String _heardSum = '';

  /// A change from disk held while an input method composes (C8).
  (String, FileText)? _held;

  Future<bool>? _saving;

  /// While a change from disk lands, the clean flag may flip on its way
  /// (the buffer's new text against the old base): listeners hear only
  /// where it ends.
  bool _landing = false;

  void _cleanFlipped() {
    if (!_landing) notifyListeners();
  }

  void _composingChanged() {
    if (_held case (final sha, final file) when !buffer.isComposing) {
      _held = null;
      _fromDisk(sha, file);
    }
  }

  /// [land] with listeners told of the clean flag only after it.
  void _land(void Function() land) {
    _landing = true;
    try {
      land();
    } finally {
      _landing = false;
    }
  }

  /// The watch's latest message for the file; [first] the first of a
  /// watch, which can't be older than a save already answered.
  void receive(WatchChatFileResponse f, {bool first = false}) {
    _heard++;
    _heardSum = f.missing ? '' : f.sha256;
    if (first && _saving == null) _ignore = null;
    if (_ignore != null) {
      if (!f.missing && f.sha256 == _ignore) return;
      _ignore = null;
    }
    if (f.missing) {
      if (unsaved && !deleted) {
        deleted = true;
        notifyListeners();
      }
      return;
    }
    final why = notEditable(f, perLineEndings: _perLine);
    if (why != null) {
      if (readOnly != why) {
        readOnly = why;
        notifyListeners();
      }
      return;
    }
    final (file, _) = decodeFile(f.data, perLineEndings: _perLine);
    readOnly = null;
    _fromDisk(f.sha256, file!);
  }

  void _fromDisk(String sha, FileText file) {
    if (buffer.isComposing) {
      _held = (sha, file);
      return;
    }
    final wasDeleted = deleted;
    deleted = false;
    if (sha == _baseSha) {
      codec = file.codec;
      theirs = null;
      notifyListeners();
      return;
    }
    if (theirs?.sha == sha && !wasDeleted) return;
    final mine = buffer.text;
    // The disk has the editor's text already (a save's own version, seen
    // before its reply): nothing changed here.
    if (mine.sameRaw(file.text)) {
      _setBase(mine, sha, file.codec);
      notifyListeners();
      return;
    }
    if (buffer.isClean) {
      // No line diff on the clean path (C4, K22): the disk's text in
      // place, the caret kept on its line.
      _land(() => buffer.replaceAll(file.text));
      _setBase(_taken(file.text), sha, file.codec);
    } else if (_merge(mine, file) case final base?) {
      merged = true;
      _setBase(base, sha, file.codec);
    } else {
      theirs = (text: file.text, sha: sha, codec: file.codec);
    }
    notifyListeners();
  }

  /// The disk's [file] merged into the edits [mine], by lines (C5): the
  /// new base, or null for a conflict. re_editor's engine takes the
  /// merged text whole, its history going; sumi's takes theirs' hunks
  /// mine lacks, older undo steps kept (C9, C13).
  EditText? _merge(EditText mine, FileText file) {
    if (_base case final ReText base) {
      final merged = mergeLines(base.value, (mine as ReText).value, file.text);
      if (merged == null) return null;
      _land(() => buffer.replaceAll(merged));
      return ReText(file.text);
    }
    final base = _base as DocText;
    final merge = mergeLineEdits(
      base.rawLines(),
      mine.rawLines(),
      rawLinesOf(file.text),
    );
    if (merge == null) return null;
    _land(() => buffer.applyExternal(merge.intoMine));
    return base.withEdits(merge.intoBase);
  }

  /// [raw], the disk's text the buffer was just given, as a base: sumi's
  /// own snapshot, sharing its leaves (K28), or re_editor's text.
  EditText _taken(String raw) =>
      buffer is CodeEditBuffer ? buffer.text : ReText(raw);

  /// The disk now holds [base] as version [sha]: the buffer's saved text
  /// (D4, D5), and what indents it on re_editor's engine (T1, T2).
  void _setBase(EditText base, String sha, FileCodec codec) {
    _base = base;
    _baseSha = sha;
    this.codec = codec;
    theirs = null;
    _land(() => buffer.markSaved(base));
    switch (base) {
      case ReText(:final value):
        tabs = indentsWithTabs(path, value);
      case DocText(:final document) when !indentsWithTabs(path, ''):
        buffer.indent = IndentUnit.detect(document, tabSize: tabSize.value);
      default:
    }
  }

  /// Saves the edits over the base (⌘S, the focus leaving): true once the
  /// disk has them. Never in a conflict, deleted or read-only; a stale
  /// save merges the disk's change in, or turns into a conflict.
  Future<bool> save() async {
    if (_saving case final running?) await running;
    if (!unsaved) return theirs == null && !deleted;
    if (!canSave) return false;
    return await _write(_baseSha, codec);
  }

  /// Overwrite with mine: saves the edits over the disk's version shown
  /// in the conflict, and only that one.
  Future<bool> overwrite() async {
    final t = theirs;
    if (t == null) return await save();
    if (_saving case final running?) await running;
    return await _write(t.sha, t.codec);
  }

  /// Save, for a file deleted with unsaved edits: writes it again, if it's
  /// still not there.
  Future<bool> restore() async {
    if (!deleted) return await save();
    if (_saving case final running?) await running;
    return await _write('', codec, gone: true);
  }

  /// Use theirs: the disk's version in place of the edits, with no undo
  /// back (C7). An open composition is committed first (C8, C-D19), which
  /// may land a change from disk held for it; the base moves only once
  /// the buffer took the text.
  void useTheirs() {
    if (theirs == null) return;
    buffer.commitComposing();
    final t = theirs;
    if (t != null) {
      _land(() => buffer.replaceAll(t.text, history: ExternalHistory.clear));
      _setBase(_taken(t.text), t.sha, t.codec);
      merged = false;
    }
    notifyListeners();
  }

  /// Its tab closed, or its edits were discarded: it never writes again.
  bool closed = false;

  Future<bool> _write(String base, FileCodec codec, {bool gone = false}) {
    if (closed) return Future.value(false);
    final done = _writeNow(base, codec, gone);
    _saving = done;
    return done.whenComplete(() {
      if (identical(_saving, done)) _saving = null;
    });
  }

  Future<bool> _writeNow(String base, FileCodec codec, bool gone) async {
    final mine = buffer.text;
    final heard = _heard;
    final (baseBefore, theirsBefore) = (_baseSha, theirs);
    final WriteChatFileResponse r;
    try {
      r = await daemon.client.writeChatFile(
        WriteChatFileRequest(
          chatId: chatId,
          path: path,
          data: switch (mine) {
            ReText(:final value) => codec.encode(value),
            _ => codec.encodeChunks(mine.rawChunks()),
          },
          baseSha256: base,
          mustNotExist: gone,
        ),
      );
    } on Object catch (e) {
      error = errorText(e);
      notifyListeners();
      return false;
    }
    error = null;
    if (r.hasSaved()) {
      // Messages with the old sum are older than the save, unless the
      // watch has told of a newer version already (the save's own).
      final told = _heard != heard && _heardSum != base;
      if (!gone && !told) _ignore = base;
      // The watch told of a newer version while the save was on its way
      // (an agent writing just after it) and made it the base, a merge or
      // a conflict: that is the disk now, and it stands. A conflict with
      // the save's own version (typing went on meanwhile) is none.
      final saved = r.saved.sha256;
      final moved =
          _baseSha != saved &&
          (_baseSha != baseBefore ||
              (!identical(theirs, theirsBefore) && theirs?.sha != saved));
      if (moved) return false;
      deleted = false;
      merged = false;
      _setBase(mine, saved, codec);
      notifyListeners();
      return !unsaved;
    }
    final stale = r.stale;
    _ignore = null;
    if (stale.missing) {
      deleted = true;
      notifyListeners();
      return false;
    }
    final (file, why) = decodeFile(stale.data, perLineEndings: _perLine);
    if (file == null) {
      readOnly = why;
      notifyListeners();
      return false;
    }
    _fromDisk(stale.sha256, file);
    return false;
  }

  /// Dismisses the note of a merge.
  void dismissMerged() {
    merged = false;
    notifyListeners();
  }

  /// Whether the syntax's spans came, on re_editor's engine (tests wait
  /// for them).
  @visibleForTesting
  bool get highlighted =>
      buffer is ReEditBuffer &&
      ((buffer as ReEditBuffer).spans?.highlighted ?? false);

  @override
  void dispose() {
    buffer.clean.removeListener(_cleanFlipped);
    buffer.composingListenable.removeListener(_composingChanged);
    buffer.dispose();
    super.dispose();
  }
}

/// [t] with `\n` line ends: re_editor's text as it is, sumi's document's
/// lines joined (once, for a compare or the marks, never per keystroke).
String _plain(EditText t) => switch (t) {
  ReText(:final value) => value,
  DocText(:final document) => document.text,
  _ => throw ArgumentError.value(t, 't', "not an engine's text"),
};

/// A version of the file on disk: its text, sum and codec.
typedef FileVersion = ({String text, String sha, FileCodec codec});

/// Saves every edit that can be saved, in every chat (the window going to
/// the back, quitting); gives those left unsaved.
Future<List<FileEdit>> saveEdits(Daemon d) async {
  final all = [
    for (final c in d.chats.values) ...c.edits.values.where((e) => e.unsaved),
  ];
  await Future.wait([for (final e in all) e.save()]);
  return [
    for (final e in all)
      if (e.unsaved) e,
  ];
}
