part of 'file_view.dart';

/// A shown file's Blame (issue #78): whether it has it, its gutter's
/// answer for a view, and the toggle its bar's button and its source's
/// right-click menu both run.
extension ShownBlame on ShownFile {
  /// Whether it has Blame, in its bar and its source's menu: text.
  bool get blames =>
      kind != PreviewKind.image && kind != PreviewKind.pdf && !watch.notText;

  /// Its source menu's Blame row, where it has Blame.
  MenuEntry? blameEntry() =>
      blames ? MenuEntry(blame.toggleLabel, onPick: toggleBlame) : null;

  /// Turns Blame on or off for every file the Files pane shows; on, a
  /// rendered file shows its Source, where the lines are.
  void toggleBlame() {
    final on = !blame.on;
    if (on && !showsSource && switches) showSource(on: true);
    filesBlame.value = on;
  }

  /// [blame]'s answer for a view, its press opening a line's commit;
  /// null while Blame is off, and for a source shown [reformatted], whose
  /// lines aren't git's (the path row says so, and no gutter is kept).
  BlameShown? blameShown(BuildContext context) => switch (blame.value) {
    _ when reformatted => null,
    final blamed? => BlameShown(
      blamed,
      onOpen: (commit) => openBlamedCommit(context, daemon, chat, commit),
    ),
    null => null,
  };
}
