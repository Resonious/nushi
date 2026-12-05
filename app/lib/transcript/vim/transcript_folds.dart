import 'package:nushi/transcript/fold_marks.dart';
import 'package:nushi/transcript/vim/transcript_flat.dart';
import 'package:nushi/transcript/vim/transcript_text.dart';

/// What a fold key of Vim mode asks: open (`zo`), close (`zc`) or toggle
/// (`za`, Enter).
enum FoldKey { open, close, toggle }

/// A fold key's effect: `control` set `open`, the cursor going `to`. One
/// whose `open` is the fold's state already does nothing (`zo` on an
/// open fold, as Vim's, without its bell).
typedef FoldTurn = ({FoldControl control, bool open, Spot to});

/// What [key] does at [s] in [w], read from the fold marks around the
/// cursor's part (`EntryText.folds`), so only the cursor's entry is
/// walked; null where no fold is at or around it. As Vim's: `zo` opens
/// the innermost fold at the cursor; `za` opens it while closed and
/// closes it while open (inside its content too); `zc` closes the
/// innermost open one, so on a closed fold's header it closes the fold
/// around that. The cursor stays where it is on opening, as what opens
/// comes after the header, but where it stands on what folds away (a
/// thought's newest sentence) or the header's own text is cut while
/// closed (a command's first line, a long text's first lines) it goes to
/// the header's start; closing, it goes to the header's start, but where
/// it is on the header's own text and that text isn't cut while closed.
FoldTurn? foldTurn(TranscriptWalk w, Spot s, FoldKey key) {
  final text = w.text(s.entry);
  if (text.parts.isEmpty) return null;
  final part = text.flat.partOf(s.offset);
  final around = _around(text.folds[part]);
  if (around.isEmpty) return null;
  final inner = around.first;
  final target = switch (key) {
    FoldKey.open || FoldKey.toggle => inner,
    FoldKey.close => around.where((f) => f.mark.control.open).firstOrNull,
  };
  if (target == null) return null;
  final control = target.mark.control;
  final open = switch (key) {
    FoldKey.open => true,
    FoldKey.close => false,
    FoldKey.toggle => !control.open,
  };
  if (open == control.open) return (control: control, open: open, to: s);
  final title = _title(text, part, target.mark);
  // A header cut while closed grows as it opens, so an offset into it, or
  // past it, would land on other text: the cursor goes to its start.
  final cuts = target.mark.cuts;
  final stays = open ? !target.inShut && !cuts : part == title && !cuts;
  return (
    control: control,
    open: open,
    to: stays ? s : (entry: s.entry, offset: text.flat.starts[title]),
  );
}

/// A fold around a part: its whole's mark, and whether the part is in
/// what shows only while it is closed.
typedef _Around = ({RenderFoldMark mark, bool inShut});

/// The folds [marks] (a part's, outermost first) say the part is in,
/// innermost first.
List<_Around> _around(List<RenderFoldMark> marks) => [
  for (var i = marks.length - 1; i >= 0; i--)
    if (marks[i] case final m when m.part == FoldPart.fold)
      (
        mark: m,
        inShut: marks
            .skip(i + 1)
            .any(
              (n) => n.part == FoldPart.shut && identical(n.control, m.control),
            ),
      ),
];

/// The first part of the fold [mark] that [part] is in: its header's
/// text, as what a fold holds comes after its header.
int _title(EntryText text, int part, RenderFoldMark mark) {
  var i = part;
  while (i > 0 && text.folds[i - 1].contains(mark)) {
    i--;
  }
  return i;
}
