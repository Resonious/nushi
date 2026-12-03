/// Display cells of [text] by A.6's rule: a cluster whose base is East
/// Asian Wide or Fullwidth, or that holds U+FE0F, an emoji modifier, a ZWJ
/// sequence or a regional-indicator pair, counts 2; a cluster of only Mn,
/// Me or Cf counts 0; everything else, Ambiguous included, counts 1. A tab
/// counts 1 here (tab stops are `LineDisplay`'s).
int cellsOf(String text) => throw UnimplementedError();
