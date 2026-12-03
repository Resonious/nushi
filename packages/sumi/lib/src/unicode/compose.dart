import 'package:sumi/src/unicode/tables.dart';

/// Canonical decomposition and composition (UAX #15's NFD and NFC steps)
/// for one grapheme cluster: what ⌃⌫ needs (A.13.1). The tables come from
/// UnicodeData.txt and CompositionExclusions.txt (`tables.dart`); Hangul
/// syllables are worked out by arithmetic.

const _sBase = 0xac00;
const _lBase = 0x1100;
const _vBase = 0x1161;
const _tBase = 0x11a7;
const _lCount = 19;
const _vCount = 21;
const _tCount = 28;
const int _nCount = _vCount * _tCount;
const int _sCount = _lCount * _nCount;

/// [cluster] less its last component, recomposed: the cluster canonically
/// decomposed, its last code point dropped and the rest composed again.
/// Null when the cluster has nothing to decompose, so it goes whole: one
/// code point after decomposing, or a last code point that is not a
/// component (an emoji of a ZWJ sequence, a regional indicator, a
/// variation selector).
///
/// A component is a combining mark (a combining class above 0, or general
/// category Mn, Mc or Me), a Hangul vowel or final jamo, or a half-width
/// voiced sound mark (U+FF9E, U+FF9F), so `ｶﾞ` loses its mark as `が`
/// does.
String? withoutLastComponent(String cluster) {
  final points = decomposed(cluster);
  if (points.length < 2 || !_isComponent(points.last)) return null;
  return composed(points.sublist(0, points.length - 1));
}

/// The code points of [text] fully decomposed by canonical mappings and
/// put in canonical order (NFD).
List<int> decomposed(String text) {
  final out = <int>[];
  for (final rune in text.runes) {
    _decompose(rune, out);
  }
  // Canonical ordering: each run of non-starters sorted, stably, by
  // combining class.
  for (var i = 1; i < out.length; i++) {
    final cp = out[i];
    final cc = combiningClassOf(cp);
    if (cc == 0) continue;
    var j = i;
    while (j > 0) {
      final before = combiningClassOf(out[j - 1]);
      if (before == 0 || before <= cc) break;
      out[j] = out[j - 1];
      j--;
    }
    out[j] = cp;
  }
  return out;
}

/// [points] (in canonical order) canonically composed (NFC's composition
/// step), as a string.
String composed(List<int> points) {
  if (points.isEmpty) return '';
  final out = [points.first];
  var starter = 0;
  var lastClass = combiningClassOf(points.first) == 0 ? 0 : 256;
  for (var i = 1; i < points.length; i++) {
    final cp = points[i];
    final cc = combiningClassOf(cp);
    final pair = _composePair(out[starter], cp);
    if (pair != null && (lastClass < cc || lastClass == 0)) {
      out[starter] = pair;
      continue;
    }
    if (cc == 0) starter = out.length;
    lastClass = cc;
    out.add(cp);
  }
  return String.fromCharCodes(out);
}

void _decompose(int cp, List<int> out) {
  final s = cp - _sBase;
  if (s >= 0 && s < _sCount) {
    out
      ..add(_lBase + s ~/ _nCount)
      ..add(_vBase + (s % _nCount) ~/ _tCount);
    if (s % _tCount != 0) out.add(_tBase + s % _tCount);
    return;
  }
  final parts = canonicalDecomposition(cp);
  if (parts == null) {
    out.add(cp);
    return;
  }
  for (final p in parts) {
    _decompose(p, out);
  }
}

int? _composePair(int first, int second) {
  final l = first - _lBase;
  final v = second - _vBase;
  if (l >= 0 && l < _lCount && v >= 0 && v < _vCount) {
    return _sBase + (l * _vCount + v) * _tCount;
  }
  final s = first - _sBase;
  final t = second - _tBase;
  if (s >= 0 && s < _sCount && s % _tCount == 0 && t > 0 && t < _tCount) {
    return first + t;
  }
  return composePair(first, second);
}

bool _isComponent(int cp) {
  if (cp >= 0xfe00 && cp <= 0xfe0f) return false;
  if (cp >= 0xe0100 && cp <= 0xe01ef) return false;
  if (cp == 0xff9e || cp == 0xff9f) return true;
  if (cp >= 0x1160 && cp <= 0x11ff) return true;
  if (cp >= 0xd7b0 && cp <= 0xd7ff) return true;
  if (combiningClassOf(cp) != 0) return true;
  final gc = generalCategoryOf(cp);
  return gc == gcMn || gc == gcMc || gc == gcMe;
}
