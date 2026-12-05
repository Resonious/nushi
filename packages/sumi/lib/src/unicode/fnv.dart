/// FNV-1a, 32 bits, over the UTF-16 code units of [text]: [fnv1a32Units]
/// over `text.codeUnits`, without walking them through an iterator. Kept
/// folds store these hashes across relaunches, so the values are frozen.
int fnv1a32(String text) {
  var h = _offset;
  for (var i = 0; i < text.length; i++) {
    h = _step(h, text.codeUnitAt(i));
  }
  return h;
}

/// FNV-1a, 32 bits, over [units]: a string's code units or its UTF-8,
/// whichever its caller always used. The app keeps these values too (a
/// project's and a person's color, a review comment's and a finding's
/// id), so they are frozen.
int fnv1a32Units(Iterable<int> units) {
  var h = _offset;
  for (final u in units) {
    h = _step(h, u);
  }
  return h;
}

const _offset = 0x811c9dc5;

/// One unit [u] folded into [h]. The multiply by the FNV prime
/// (0x01000193) is split into 16-bit halves, so every intermediate stays
/// below 2^53 and dart2js gives the same values as the VM (A-D13).
int _step(int h, int u) {
  final x = h ^ u;
  final lo = x & 0xffff;
  final hi = x >>> 16;
  return (lo * 0x193 + ((hi * 0x193 + lo * 0x100) & 0xffff) * 65536) %
      4294967296;
}
