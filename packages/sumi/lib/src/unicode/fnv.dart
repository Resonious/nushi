/// FNV-1a, 32 bits, over the UTF-16 code units of [text]: the values of the
/// app's `fnv1a` over a string's code units (`NU/app/lib/text/fnv.dart`).
///
/// The multiply by the FNV prime (0x01000193) is split into 16-bit halves,
/// so every intermediate stays below 2^53 and dart2js gives the same values
/// as the VM (A-D13). Kept folds store these hashes across relaunches, so
/// the values are frozen.
int fnv1a32(String text) {
  var h = 0x811c9dc5;
  for (var i = 0; i < text.length; i++) {
    h ^= text.codeUnitAt(i);
    final lo = h & 0xffff;
    final hi = h >>> 16;
    h =
        (lo * 0x193 + ((hi * 0x193 + lo * 0x100) & 0xffff) * 65536) %
        4294967296;
  }
  return h;
}
