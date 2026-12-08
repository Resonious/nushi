import 'dart:async';
import 'dart:math';

import 'package:connectrpc/connect.dart' show ConnectException;
import 'package:find/find.dart' show Query;
import 'package:nushi/changes/changes_bar.dart';
import 'package:nushi/changes/changes_place.dart';
import 'package:nushi/changes/changes_span.dart';
import 'package:nushi/changes/chat_changes.dart';
import 'package:nushi/changes/commit_box.dart';
import 'package:nushi/changes/commits.dart';
import 'package:nushi/changes/diff_box.dart';
import 'package:nushi/changes/diff_find.dart';
import 'package:nushi/changes/diff_places.dart';
import 'package:nushi/changes/file_tree.dart';
import 'package:nushi/changes/hunk_stage.dart';
import 'package:nushi/changes/push_button.dart';
import 'package:nushi/changes/review.dart';
import 'package:nushi/changes/review_elsewhere.dart';
import 'package:nushi/chats/chat.dart';
import 'package:nushi/controls/menu.dart';
import 'package:nushi/controls/transcript_find.dart';
import 'package:nushi/controls/widgets.dart';
import 'package:nushi/daemon/daemon.dart';
import 'package:nushi/flutter_ui.dart';
import 'package:nushi/gen/nushi/v1/nushi.pb.dart';
import 'package:nushi/github/pulls/pull_tab.dart';
import 'package:nushi/motion/motion.dart';
import 'package:nushi/settings/settings.dart';
import 'package:nushi/text/plain_text.dart';
import 'package:nushi/theme/theme.dart';
import 'package:nushi/window/panes.dart';
import 'package:nushi/window/top_notices.dart';

/// The chat folder's changes in a [Scope]: a toolbar, the changed files
/// (under the branch's commits in Commits) and the picked one side by
/// side. It reloads when the agent finishes a turn. With related worktrees
/// (ADR 0081) the toolbar's menu shows one of them instead, read only on a
/// click: its review comments are its own and go to the chat's agent, and
/// nothing there stages or commits.
class ChangesView extends StatefulWidget {
  const new({required this.chat, required this.daemon, super.key});

  final ChatState chat;
  final Daemon daemon;

  @override
  State<ChangesView> createState() => _ChangesViewState();
}

class _ChangesViewState extends State<ChangesView> {
  ChatState get chat => widget.chat;
  Daemon get daemon => widget.daemon;

  /// The chat's folder as it stands, the span of which this view lists
  /// the files: shared with its details panel and its change marks.
  late final ChatChanges _changes = ChatChanges.of(daemon, chat);
  ChangeSpan? _span;
  List<FileChange> _files = [];
  List<Commit> _commits = [];
  String? _first;
  String? _last; // the commits picked (hashes), a click and a shift-click
  String? _error;
  String? _path; // the file shown
  String? _opening; // a file to show once the list is in (a terminal link)
  int _openingLine = 0; // and its line, from 1
  int _line = 0; // the line of the file shown to go to, from 1
  int _jumps = 0; // how many times a line was asked for: each goes to it
  // A file asked for that isn't among the changes (a review's finding):
  // its text as it is, shown until another file is picked.
  FileChange? _plain;
  // The last file asked for as it is: an older answer, or one asked for
  // before another file was picked, is dropped.
  int _plainAsked = 0;
  // The last reload's or pick's number: an older answer is dropped. The
  // last one answered: while they differ a read is under way.
  int _asked = 0;
  int _answered = 0;
  bool _reloading = false;
  bool _repick = false; // commits were picked during a reload
  // The related worktree the view last followed, and what it amounted to
  // when read; the one whose commits turned out to be gone. Each by its
  // record's key (RelatedWorktrees.keyOf).
  late String? _following = chat.related.shown;
  String? _readStamp;
  String? _goneOf;
  String? _wanted; // the related worktree whose stats this view follows
  // What's shown is of the scope or commits before the ones asked for, and
  // has been for a moment: it's dimmed under a spinner.
  late final _slow = SlowFlag(() => setState(() {}));
  bool get _stale => _slow.slow;

  // Staging asked for and not yet done, in order; the clicks that asked,
  // and how many of them are in.
  Future<void> _staging = Future.value();
  int _clicks = 0;
  int _clicksIn = 0;
  // The index of what the view shows, for Commit; null while a click's
  // staging shows but no reload since has read its index (ADR 0079).
  String? _seenIndex;
  // The list's last answer to the find: its text, of which files, the files.
  (String, List<FileChange>, List<FileChange>) _shown = (
    '',
    const [],
    const [],
  );

  @override
  void initState() {
    _take();
    _restore();
    // What was shown last, in this run or the last (changes_place.dart).
    final (path, first, last) = openChanges(chat, (_path, _first, _last));
    _path = path;
    _first = first;
    _last = last;
    super.initState();
    _changes
      ..follow()
      ..moved.addListener(_moved);
    unawaited(reload(fresh: false));
    chat.addListener(_open);
    chat.related.addListener(_relatedChanged);
    _want();
    chat.changesFind
      ..roll = _roll
      ..addListener(_findChanged);
  }

  @override
  void dispose() {
    _changes
      ..unfollow()
      ..moved.removeListener(_moved);
    chat.removeListener(_open);
    chat.related.removeListener(_relatedChanged);
    _keep();
    if (_wanted case final path?) chat.related.unwant(path);
    chat.changesFind
      ..roll = null
      ..removeListener(_findChanged);
    _slow.dispose();
    super.dispose();
  }

  /// What each chat's view had read of the related worktree it showed when
  /// it went, by the chat's worktrees: the tab shown again shows it as it
  /// was, as only a click reads one (ADR 0081).
  static final _kept = Expando<_Read>('a related worktree as read');

  /// Keeps what was read of the related worktree shown, for the view that
  /// comes back to it. A read still under way has a click behind it that
  /// got no answer: that view reads it.
  void _keep() {
    final key = chat.related.shown;
    if (key == null) return _kept[chat.related] = null;
    if (_answered != _asked) chat.related.unanswered();
    final gone = _goneOf == key;
    _kept[chat.related] = gone || _span?.related == key
        ? _Read(
            key,
            gone ? null : _span,
            _commits,
            _first,
            _last,
            _files,
            _path,
            _readStamp,
          )
        : null;
  }

  /// Takes what the chat's last view had read of the related worktree
  /// shown, if it's still the one.
  void _restore() {
    final read = _kept[chat.related];
    _kept[chat.related] = null;
    if (read == null || read.key != chat.related.shown) return;
    _span = read.span;
    if (read.span == null) _goneOf = read.key;
    _commits = read.commits;
    _first = read.first;
    _last = read.last;
    _files = read.files;
    _path = read.path;
    _readStamp = read.stamp;
  }

  /// Takes the file the chat asks to show (see ChatState.showFile), or
  /// the commit to pick (ChatState.showCommit).
  bool _take() {
    if (chat.openCommit case final commit?) {
      chat.openCommit = null;
      chat.related.pick(null); // the chat's own commits
      _first = commit;
      _last = null;
      return true;
    }
    final path = chat.openPath;
    if (path == null) return false;
    chat.openPath = null;
    chat.related.pick(null); // a link means the chat's own file
    _opening = path;
    _openingLine = chat.openLine;
    return true;
  }

  void _open() {
    if (_take()) unawaited(reload());
  }

  /// The folder may have changed (a turn ended, a commit, the scope): the
  /// read the chat's changes start serves this view too.
  void _moved() => unawaited(reload(fresh: false));

  /// A worktree was picked or asked for: read it. Otherwise the list or the
  /// stats moved, which changes the menu and may say what's read is behind.
  void _relatedChanged() {
    final shown = chat.related.shown;
    _want();
    if (shown != _following || chat.related.asked) {
      _following = shown;
      unawaited(reload());
    } else {
      setState(() {});
    }
  }

  /// Follows the stats of the worktree shown, to say when it moved on.
  void _want() {
    final shown = chat.related.shown;
    if (shown == _wanted) return;
    if (_wanted case final path?) chat.related.unwant(path);
    if (shown != null) chat.related.want(shown);
    _wanted = shown;
  }

  /// Whether the view shows, or is about to show, what can't be staged or
  /// committed: the span held too, for the moment after switching back to
  /// the chat's folder while a worktree's files still show.
  bool get _readOnly =>
      chat.related.shown != null || (_span?.readOnly ?? false);

  /// The worktree shown has moved on from what was read of it.
  bool get _behind {
    final key = chat.related.shown;
    return key != null &&
        _readStamp != null &&
        _span?.related == key &&
        chat.related.stamp(key) != _readStamp;
  }

  /// A click: reads what's shown again, a related worktree too.
  void _again() {
    if (chat.related.shown == null) {
      unawaited(reload());
    } else {
      chat.related.ask();
    }
    unawaited(chat.related.reload());
  }

  /// A related worktree's span, its commits' being gone null; the click
  /// that asked is behind this, so its stats are read as they stand. [key]
  /// is its record's, taken before any wait: the list can move meanwhile.
  Future<ChangeSpan?> _relatedSpan(RelatedWorktree w, String key) async {
    final stats = await chat.related.statsNow(key);
    _readStamp = chat.related.stamp(key);
    if (stats?.commitsGone ?? false) return null;
    return await ChangeSpan.ofRelated(daemon, chat, w, key, chat.related.scope);
  }

  /// The commits picked, as indices: newest, oldest.
  (int, int)? get _picked => pickedCommits(_commits, _first, _last);

  /// Reads the scope again, and its files; what's shown stays until both
  /// are in, so it's never another scope's files under this one's name. A
  /// related worktree is read only for a click, as this runs its filters
  /// (ADR 0081): a turn's end or the tab showing again changes nothing.
  /// Not [fresh], it takes the chat's read under way, if one is.
  Future<void> reload({bool fresh = true}) => _reloaded = _reload(fresh);

  /// The newest [reload], for a commit to wait for what it shows.
  Future<void> _reloaded = Future.value();

  /// Waits for the newest [reload], and for any started while it ran.
  Future<void> _reloadsDone() async {
    Future<void> r;
    do {
      r = _reloaded;
      await r;
    } while (!identical(r, _reloaded));
  }

  Future<void> _reload(bool fresh) async {
    final key = chat.related.shown;
    final worktree = chat.related.picked;
    if (worktree != null && !chat.related.takeAsked()) {
      if (mounted) setState(() {});
      return;
    }
    final asked = ++_asked;
    final clicksIn = _clicksIn;
    setState(() {
      _reloading = true;
      _goneOf = null;
    });
    _repick = false;
    _slow.start(); // what's shown dims if it takes a while
    try {
      final span = worktree == null
          ? await (fresh ? _changes.reload() : _changes.read())
          : await _relatedSpan(worktree, key!);
      if (!mounted || asked != _asked) return; // another load took over
      if (span == null) {
        setState(() {
          _goneOf = worktree == null ? null : key;
          _error = null;
        });
        return;
      }
      final status = span.status;
      if (!status.git) {
        setState(() {
          _error = status.gone ? 'The folder is gone.' : 'Not a git repository';
        });
        return;
      }
      final commits = span.commits;
      var (first, last) = (_first, _last);
      if (pickedCommits(commits, first, last) == null) {
        (first, last) = (commits.firstOrNull?.hash, null);
      }
      final files = await span.files(daemon, first, last);
      if (!mounted || asked != _asked) return;
      setState(() {
        _span = span;
        // Its index names what shows, unless a click's staging wasn't in
        // when it began.
        _seenIndex = clicksIn == _clicks ? span.index : null;
        _commits = commits;
        if (!_repick) {
          _first = first;
          _last = last;
        }
        _show(files);
        _error = null;
        _reloading = false; // before _diff takes over
      });
      if (_repick) unawaited(tryOrShow(context, _diff));
    } on Object catch (e) {
      if (mounted && asked == _asked) {
        setState(() => _error = errorText(e));
        _changes.failed(e);
      }
    } finally {
      if (mounted && asked == _asked) {
        setState(() {
          _answered = asked;
          _reloading = false;
          _slow.stop();
        });
      }
    }
  }

  /// Which view the review comments are made in: the scope, in Commits
  /// the commits picked, and the related worktree read ([whereIn]). Of the
  /// span, as the files shown are.
  String get _where {
    final p = _picked;
    return whereIn(
      _span?.scope != Scope.commits || p == null
          ? '${_span?.scope.name}'
          : 'commits:${_commits[p.$1].hash}:${_commits[p.$2].hash}',
      worktree: _span?.related,
    );
  }

  /// How many review comments each file has in this view.
  Map<String, int> _marks() {
    final marks = <String, int>{};
    for (final c in commentsOf(chat.id).where((c) => c.where == _where)) {
      marks.update(c.path, (n) => n + 1, ifAbsent: () => 1);
    }
    return marks;
  }

  /// Shows [files], keeping the file shown if it's among them; call in
  /// setState.
  void _show(List<FileChange> files) {
    filesRead(chat, _where, files, idle: !chat.busy);
    _files = files;
    if (_plain case final p? when files.any((f) => f.path == p.path)) {
      _path = p.path;
      _noPlain();
    }
    if (_opening case final open?) {
      _line = _openingLine;
      _jumps++;
      if (_files.any((f) => f.path == open)) {
        _path = open;
        _noPlain();
      } else {
        unawaited(_showPlain(open));
      }
    }
    _opening = null;
    if (!_files.any((f) => f.path == _path)) {
      _path = changeRows(
        _files,
        flat: changesFlat.value,
      ).where((r) => r.file != null).firstOrNull?.path;
    }
  }

  /// Shows no file as it is, nor one still coming; call in setState.
  void _noPlain() {
    _plain = null;
    _plainAsked++;
  }

  /// Shows [path], which isn't among the changes, as it is now.
  Future<void> _showPlain(String path) async {
    final asked = ++_plainAsked;
    FileChange file;
    try {
      file = (await daemon.client.getFile(
        GetFileRequest(folder: chat.folder, path: path),
      )).file;
    } on Object {
      file = FileChange(path: path, skipped: 'unreadable');
    }
    if (mounted && asked == _plainAsked) setState(() => _plain = file);
  }

  /// A changed file's right-click menu: Blame opens it in the Files pane
  /// with its Blame on (issue #78), for a file of the chat's own folder
  /// that's there.
  List<MenuEntry> _fileMenu(FileChange file) => [
    if (_span?.worktree == null && file.status != 'deleted')
      MenuEntry(
        'Blame',
        icon: Icons.history,
        onPick: () => chat.blameInFiles(file.path),
      ),
  ];

  /// Reads the files of the commits picked.
  Future<void> _diff() async {
    final asked = ++_asked;
    _slow.start(); // what's shown dims if it takes a while
    try {
      final files = await _span!.files(daemon, _first, _last);
      if (!mounted || asked != _asked) return; // a newer one is coming
      setState(() => _show(files));
    } finally {
      if (mounted && asked == _asked) {
        setState(() {
          _answered = asked;
          _slow.stop();
        });
      }
    }
  }

  void _pick(int i, {required bool extend}) {
    setState(() {
      if (extend && _first != null) {
        _last = _commits[i].hash;
      } else {
        _first = _commits[i].hash;
        _last = null;
      }
    });
    // A reload under way reads them again once its commits are in.
    if (_reloading) {
      _repick = true;
    } else {
      unawaited(tryOrShow(context, _diff));
    }
  }

  @override
  Widget build(BuildContext context) {
    noteChanges(chat, _path, _commits, _first, _last, read: _span?.related);
    final theme = NushiTheme.of(context);
    final t = theme.t;
    if (_error != null) {
      // The toolbar stays, so a scope that fails can be left.
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _toolbar(),
          Expanded(
            child: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                spacing: 8,
                children: [
                  Text(
                    _error!,
                    textAlign: TextAlign.center,
                    style: theme.ui(t.text),
                  ),
                  Button(label: 'Try again', onPressed: _again),
                ],
              ),
            ),
          ),
        ],
      );
    }
    if (_unread() case final note?) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _toolbar(),
          Expanded(child: Center(child: note)),
        ],
      );
    }
    final file = _plain ?? _files.where((f) => f.path == _path).firstOrNull;
    final notShown = file == null
        ? ''
        : 'Not shown: ${plainName(file.path)} is ${file.skipped}';
    final commits = _span?.scope == Scope.commits;
    final staging = _span?.scope == Scope.uncommitted && !_readOnly;
    final empty = _reloading
        ? ''
        : commits && _commits.isEmpty
        ? 'No commits of its own yet'
        : _files.isEmpty
        ? 'No changes'
        : '';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _toolbar(),
        _cardsWaiting(),
        Expanded(
          child: Dimmed(
            on: _stale,
            child: LayoutBuilder(
              builder: (context, box) => Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Resizable(
                    name: 'files',
                    initial: 240,
                    min: changesFilesLeast,
                    max: min(560, box.maxWidth - 360),
                    // On the pane's own fill, beside the diff's block: its
                    // edge shows only under the pointer (ADR 0111).
                    line: false,
                    child: Padding(
                      padding: const EdgeInsets.only(bottom: _blockGap),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (commits && _commits.isNotEmpty)
                            Container(
                              height: min(
                                _commits.length * CommitList.rowHeight + 8,
                                box.maxHeight * 0.45,
                              ),
                              padding: const EdgeInsets.only(top: 4),
                              decoration: BoxDecoration(
                                border: Border(
                                  bottom: BorderSide(color: t.line),
                                ),
                              ),
                              child: CommitList(
                                commits: _commits,
                                picked: _picked,
                                onPick: _pick,
                              ),
                            ),
                          if (_span != null)
                            CommentsElsewhere(
                              chat: chat.id,
                              where: _where,
                              paths: {for (final f in _files) f.path},
                              maxHeight: box.maxHeight * 0.4,
                              related: chat.related.list,
                            ),
                          if (empty.isNotEmpty)
                            Padding(
                              padding: const EdgeInsets.all(14),
                              child: Text(empty, style: theme.ui(t.textMuted)),
                            ),
                          Expanded(
                            child: Padding(
                              padding: const EdgeInsets.only(top: 4),
                              child: ListenableBuilder(
                                listenable: Listenable.merge([
                                  reviews,
                                  chat.changesFind,
                                ]),
                                builder: (context, _) => FileList(
                                  files: _shownFiles(),
                                  selected: _plain == null ? _path : null,
                                  onSelect: (p) => setState(() {
                                    _path = p;
                                    _noPlain();
                                  }),
                                  marks: _marks(),
                                  onStage: staging ? _stage : null,
                                  menu: _fileMenu,
                                ),
                              ),
                            ),
                          ),
                          if (staging && _files.isNotEmpty)
                            // The update card stands above it where it
                            // would cover it, in a narrow window (ADR 0128).
                            UnderCard(
                              child: CommitBox(
                                chat: chat,
                                files: _files,
                                onStage: _stage,
                                onCommit: _commit,
                                onWrite: _writeMessage,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                  Expanded(
                    child: Stack(
                      children: [
                        Positioned.fill(
                          child: _block(file, _shownFile(file, notShown)),
                        ),
                        // ⌘F, as over the transcript.
                        ListenableBuilder(
                          listenable: chat.changesFind,
                          builder: (context, _) =>
                              chat.changesFind.query == null
                              ? const SizedBox.shrink()
                              : Positioned(
                                  top: 8,
                                  right: NushiTheme.gutter,
                                  child: FindBar(
                                    chat.changesFind,
                                    hint: 'Find in the changes',
                                  ),
                                ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  /// The room between the diff's block and the pane's edges, and under
  /// the file list.
  static const _blockGap = 8.0;

  /// [child], the file shown, as a block of code's surface set in from the
  /// pane's edges, its corners a control's (ADR 0111): a sunk block on the
  /// pane, where the list beside it is on the pane itself. With no [file]
  /// to show there's no block, only what [child] says.
  Widget _block(FileChange? file, Widget child) {
    if (file == null || file.skipped.isNotEmpty) return child;
    return Padding(
      padding: const EdgeInsets.only(right: _blockGap, bottom: _blockGap),
      child: Container(
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          color: NushiTheme.of(context).t.codeBlock,
          borderRadius: BorderRadius.circular(NushiTheme.control),
        ),
        child: RoundedScroll(corner: NushiTheme.control, child: child),
      ),
    );
  }

  /// What stands in for a related worktree's files, if anything does: that
  /// its commits are gone, or (the view having come back to it with no
  /// click and nothing kept of it) the way to read it.
  Widget? _unread() {
    final theme = NushiTheme.of(context);
    final key = chat.related.shown;
    if (key == null) return null;
    if (_goneOf == key) {
      return Text(
        "This worktree's commits are gone: git no longer has them.",
        textAlign: TextAlign.center,
        style: theme.ui(theme.t.text),
      );
    }
    if (_span?.related == key) return null;
    return _reloading
        ? const SizedBox.shrink()
        : Button(label: 'Show its changes', onPressed: _again);
  }

  /// The file picked, or why it isn't shown.
  Widget _shownFile(FileChange? file, String notShown) {
    final theme = NushiTheme.of(context);
    final t = theme.t;
    final find = chat.changesFind;
    if (file?.skipped.isEmpty != true &&
        (find.hits.isNotEmpty || find.looking)) {
      // No diff to find in, so none says the last file's hits are gone,
      // and a search the last file's diff left unfinished is over.
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => find.took(const [], 0, more: false),
      );
    }
    return file != null && file.skipped.isEmpty
        ? Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (_plain != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 6, 12, 6),
                  child: Text(
                    '${plainName(file.path)} has no changes here',
                    style: theme.ui(t.textMuted, size: 12),
                  ),
                ),
              Expanded(
                child: DiffPlaceScope(
                  owner: chat,
                  path: file.path,
                  child: DiffBox(
                    file,
                    key: ValueKey((file.path, _jumps)),
                    fit: false,
                    sunk: true,
                    line: _line,
                    find: chat.changesFind,
                    // Its blocks stage one at a time where the file's
                    // checkbox stages it (ADR 0079).
                    staging:
                        _plain == null &&
                            _span?.scope == Scope.uncommitted &&
                            !_readOnly
                        ? _blocks
                        : null,
                    // Comments go with changes, not with a
                    // file shown as it is. A related worktree's go
                    // to the chat's agent too (ADR 0081).
                    review: _plain == null
                        ? (chat: chat.id, where: _where, agent: chat.agentName)
                        : null,
                  ),
                ),
              ),
            ],
          )
        : Center(child: Text(notShown, style: theme.ui(t.textMuted)));
  }

  /// The files the list shows: those with the find's text, else all.
  List<FileChange> _shownFiles() {
    final query = chat.changesFind.query ?? '';
    if (query.isEmpty) return _files;
    final (q, of, shown) = _shown;
    if (q == query && identical(of, _files)) return shown;
    final find = Query(query);
    final files = [
      for (final f in _files)
        if (fileHas(f, find)) f,
    ];
    _shown = (query, _files, files);
    return files;
  }

  /// The find changed: the file shown is among those listed, and the bar
  /// says which.
  void _findChanged() {
    final find = chat.changesFind;
    final paths = _inOrder();
    if (paths.isEmpty || find.query == null) {
      find.files = (0, 0);
      return;
    }
    find.files = (paths.indexOf(_path ?? '') + 1, paths.length);
    if (paths.contains(_path) || _plain != null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      setState(() => _path = paths.first);
      find.files = (1, paths.length);
    });
  }

  /// The paths the list shows, in its order.
  List<String> _inOrder() => [
    for (final r in changeRows(_shownFiles(), flat: changesFlat.value))
      ?r.file?.path,
  ];

  /// ⏎ went past the file's first or last hit: the next file listed.
  void _roll(int by) {
    final paths = _inOrder();
    if (paths.isEmpty) return;
    final i = paths.indexOf(_path ?? '');
    final next = paths[(i + by) % paths.length];
    chat.changesFind.arrive(by);
    setState(() {
      _path = next;
      _noPlain();
      _line = 0;
      _jumps++; // a new box, even for the file it was (one file listed)
    });
    _findChanged();
  }

  /// Stages [files] or takes them out, at once on screen, in order with
  /// any others asked for, reading the folder again after the last.
  void _stage(List<FileChange> files, {required bool on}) {
    final ask = StageFilesRequest(
      folder: chat.folder,
      staged: on,
      paths: [
        for (final f in files.where(stageable)) ...[
          f.path,
          if (f.oldPath.isNotEmpty) f.oldPath,
        ],
      ],
    );
    setState(() {
      for (final f in files.where(stageable)) {
        f.staged = on ? 'all' : '';
      }
      _clicks++;
      _seenIndex = null;
    });
    final client = daemon.client;
    _staging = _staging.then((_) async {
      if (mounted) {
        await tryOrShow(context, () => client.stageFiles(ask));
      } else {
        // The view gone (another tab) while this waited its turn: the
        // click still counts, with nowhere to say it failed.
        await client.stageFiles(ask).then<void>((_) {}, onError: (Object _) {});
      }
      if (++_clicksIn == _clicks && mounted) await reload();
    });
  }

  /// Staging a block at a time, for the diff (ADR 0079's block amendment).
  late final _blocks = BlockStaging(states: _blockStates, press: _pressBlock);

  /// Which of [f]'s [blocks] are staged; null when only the whole file
  /// stages, or the file moved since the list was read (the next reload
  /// brings it).
  Future<List<bool>?> _blockStates(
    FileChange f,
    List<ChangeBlock> blocks,
  ) async {
    final got = await daemon.client.getHunks(
      GetHunksRequest(
        folder: chat.folder,
        path: f.path,
        hunks: f.hunks,
        blocks: blocks,
      ),
    );
    return got.wholeOnly ? null : got.staged;
  }

  /// The file listed now that is [shown] with the same texts: its token
  /// may be newer (a reload since), its blocks the same.
  FileChange? _sameAs(FileChange shown) => _files
      .where(
        (f) =>
            f.path == shown.path &&
            f.oldText == shown.oldText &&
            f.newText == shown.newText &&
            f.hunks.isNotEmpty,
      )
      .firstOrNull;

  /// Stages block [block] of [shown], or takes it out, in order with any
  /// other staging asked for, and gives every block's state after. A
  /// refusal because the index moved since (an earlier press, a file's
  /// checkbox, the agent's own git add) is read again and sent once more
  /// while the file's texts, so its blocks, are the ones shown; otherwise
  /// git's words show and the view reads the file again.
  Future<List<bool>> _pressBlock(
    FileChange shown,
    List<ChangeBlock> blocks,
    int block, {
    required bool on,
  }) {
    setState(() {
      _clicks++;
      _seenIndex = null;
    });
    final client = daemon.client;
    Future<List<bool>> send(FileChange f) async => (await client.stageHunks(
      StageHunksRequest(
        folder: chat.folder,
        path: f.path,
        hunks: f.hunks,
        blocks: blocks,
        pressed: [block],
        staged: on,
      ),
    )).staged;
    final done = _staging.then((_) async {
      try {
        try {
          return await send(_sameAs(shown) ?? shown);
        } on ConnectException catch (e) {
          if (!refusedFor(e, 'file_moved') || !mounted) rethrow;
          await reload();
          final now = _sameAs(shown);
          if (now == null || now.hunks == shown.hunks) rethrow;
          return await send(now);
        }
      } finally {
        if (++_clicksIn == _clicks && mounted) await reload();
      }
    });
    _staging = done.then((_) {}, onError: (Object _) {});
    return done;
  }

  /// Pushes the chat's branch (ADR 0079's push amendment), asking first
  /// when it's the remote's default branch, then reads the folder again,
  /// failed or not. The branch shown goes with it: the daemon refuses
  /// when another is checked out now, so the ask never names the wrong
  /// one.
  Future<void> _push() async {
    final status = _span?.status;
    if (status == null) return;
    final toasts = Toasts.maybeOf(context);
    final branch = status.branch;
    Future<bool> ask() => confirm(
      context,
      'Push to $branch?',
      "$branch is the remote's default branch: others build on it, and "
          'its host may protect it. Your commits go straight to it.',
      'Push to $branch',
    );
    Future<PushBranchResponse> send({required bool toDefault}) =>
        daemon.client.pushBranch(
          PushBranchRequest(
            folder: chat.folder,
            chatId: chat.id,
            toDefault: toDefault,
            branch: branch,
          ),
        );
    final toDefault = status.pushDefault;
    if (toDefault && !await ask()) return;
    try {
      PushBranchResponse done;
      try {
        done = await send(toDefault: toDefault);
      } on ConnectException catch (e) {
        // Its status was older than the remote's HEAD as now fetched.
        if (toDefault || !defaultBranchRefused(e)) rethrow;
        if (!mounted || !await ask()) return;
        done = await send(toDefault: true);
      }
      showToast(toasts, 'Pushed ${done.branch} to ${done.remote}');
    } finally {
      if (mounted) await reload();
    }
  }

  /// The chat's agent's message for what's staged, once staging under way
  /// is in.
  Future<String> _writeMessage() async {
    await _staging;
    final got = await daemon.client.writeCommitMessage(
      WriteCommitMessageRequest(chatId: chat.id),
    );
    return got.message;
  }

  /// Commits what was staged at the click, once any staging under way is in
  /// and read (ADR 0079). A reload after the click that staged other files
  /// (a turn's, or staging's own) refuses it here. Otherwise it sends the
  /// index the view showed; with the user's staging since, which only a
  /// later reload names, that reload's, as its files are the ones shown.
  Future<void> _commit(String message) async {
    final toasts = Toasts.maybeOf(context);
    final seen = stagedPaths(_files);
    final seenIndex = _seenIndex;
    await _staging;
    await _reloadsDone();
    final now = stagedPaths(_files);
    final moved = seen.union(now).difference(seen.intersection(now));
    if (moved.isNotEmpty) throw StagedMoved(moved);
    try {
      final done = await daemon.client.commitStaged(
        CommitStagedRequest(
          folder: chat.folder,
          message: message,
          index: seenIndex ?? _span?.index,
        ),
      );
      showToast(toasts, 'Committed ${done.short}');
    } finally {
      chat.committed();
    }
  }

  /// The reply cards waiting in the chat's box (the review's, sent from
  /// here), with the way to the chat.
  Widget _cardsWaiting() => ValueListenableBuilder(
    valueListenable: widget.chat.draft.replies,
    builder: (context, replies, _) => replies.isEmpty
        ? const SizedBox.shrink()
        : RepliesWaiting(
            replies.length,
            onChat: () => widget.chat.tab.value = ChatTab.chat,
          ),
  );

  Widget _toolbar() {
    final related = chat.related;
    final worktree = related.shown;
    // A related worktree not read yet has none of its own to show.
    final unread = worktree != null && _span?.related != worktree;
    final span = unread ? null : _span;
    // Before anything loaded (it failed), every scope, to leave the one
    // that fails.
    final scopes = unread || _goneOf == worktree && worktree != null
        ? const <Scope>[]
        : span?.scopes ?? Scope.values;
    final name = worktree == null ? chat.scope : related.scope;
    final asked = Scope.values.where((s) => s.name == name).firstOrNull;
    // The scope shown, until another's load has taken a moment.
    final scope =
        (_stale && scopes.contains(asked) ? asked : span?.scope) ??
        asked ??
        Scope.uncommitted;
    final files = _error == null && !_stale && !unread
        ? _files
        : const <FileChange>[];
    // The chat's own branch: never a related worktree's (ADR 0081).
    final status = span?.status;
    return ChangesBar(
      chat: chat,
      scopes: scopes,
      scope: scope,
      files: files,
      stale: _stale,
      behind: _behind,
      reloading: _reloading,
      onAgain: _again,
      push: status != null && status.git && !_readOnly
          ? ({required short, required bare}) => PushButton(
              status: status,
              onPush: _push,
              short: short,
              bare: bare,
            )
          : null,
    );
  }
}

/// A related worktree as a view read it: its record's key, the span (null
/// for commits that are gone), the commits and the ones picked, the files,
/// the one shown, and what the worktree amounted to then.
class _Read {
  const new(
    this.key,
    this.span,
    this.commits,
    this.first,
    this.last,
    this.files,
    this.path,
    this.stamp,
  );

  final String key;
  final ChangeSpan? span;
  final List<Commit> commits;
  final String? first;
  final String? last;
  final List<FileChange> files;
  final String? path;
  final String? stamp;
}
