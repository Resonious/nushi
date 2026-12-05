import 'package:nushi/transcript/vim/transcript_flat.dart';

/// What Vim's `f`, `t`, `F` and `T` look for on the cursor's logical
/// line: a character (`char`, one grapheme as typed), looking `forward`
/// or back, and with `till` stopping one short of it (`t` and `T`).
/// `;` repeats the last one, `,` the last one the other way.
typedef LineFind = ({String char, bool forward, bool till});

/// [find] the other way, as `,` repeats it.
LineFind reversed(LineFind find) =>
    (char: find.char, forward: !find.forward, till: find.till);

/// Where [find] goes from [s]: the [count]th of its character on [s]'s
/// logical line in its direction (or the grapheme just short of it with
/// `till`); null with fewer than [count] there, as Vim then
/// doesn't move. [again] (`;` and `,`) with a [count] of 1 starts one
/// grapheme further for `t` and `T`, so a repeat standing just short of
/// the character finds the next one rather than staying; with a larger
/// count the character next to it counts, as in Vim. Reads [s]'s entry
/// only.
Spot? findOnLine(
  Texts t,
  Spot s,
  LineFind find, {
  int count = 1,
  bool again = false,
}) {
  final f = t.flat(s.entry);
  final start = f.lineStart(s.offset);
  final end = f.lineEnd(s.offset);
  int step(int o) => find.forward ? f.after(o) : f.before(o);
  bool inLine(int o) => o >= start && o < end;
  var o = step(s.offset);
  if (again && find.till && count == 1 && inLine(o)) o = step(o);
  var seen = 0;
  for (; inLine(o); o = step(o)) {
    if (f.graphemeAt(o) != find.char || ++seen < count) continue;
    if (!find.till) return (entry: s.entry, offset: o);
    return (entry: s.entry, offset: find.forward ? f.before(o) : f.after(o));
  }
  return null;
}
