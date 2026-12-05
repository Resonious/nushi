import 'package:nushi/transcript/vim/transcript_flat.dart';

/// Entries of parts, as the transcript's motions and text objects read
/// them; [read] holds the entries they read.
class FlatTexts implements Texts {
  new(List<List<String>> entries)
    : _flat = [for (final e in entries) FlatText(e)];

  final List<FlatText> _flat;
  final read = <int>{};

  @override
  int get length => _flat.length;

  @override
  FlatText flat(int i) {
    read.add(i);
    return _flat[i];
  }
}

/// The place at [offset] of entry [entry].
Spot at(int entry, int offset) => (entry: entry, offset: offset);
