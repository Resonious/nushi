import 'dart:math' as math;
import 'dart:typed_data';

/// Where each chunk of a wrapped long line starts its first row (B.2.4):
/// its lead, the x its previous chunk's last row ends at, so the line's
/// rows fill the width across chunk edges as one paragraph's would.
/// Internal to `LongLineRows`.
///
/// A lead is unknown until the chunk, or the chunk before it, is laid
/// out at the current metrics. A chunk laid out first (reached by a jump)
/// keeps the lead it was laid out with; a later layout of the chunk
/// before it then gives it a new one, unless the chunk is pinned: shown
/// in the last layout, or joined to a pinned chunk below it. A pinned
/// chunk keeps its lead, so text on screen never moves; when the chunk
/// before it ends elsewhere, its first row is detached and gets a row of
/// its own instead of overlapping.
final class ChunkLeads {
  /// [n] chunks, every lead unknown but chunk 0's (0).
  factory(int n) => ChunkLeads._(_unknown(n), Uint8List(n));

  new _(this._lead, this._flags);

  /// How far a pinned lead may sit from where the chunk before it ends
  /// and still meet it: paragraph positions sum their advances in floats,
  /// so a computed lead and a measured end differ in the last places.
  static const double slack = 0.5;

  static const int _joinedBit = 1;
  static const int _detachedBit = 2;

  /// Each chunk's lead; NaN while unknown.
  final Float64List _lead;

  /// Per chunk: joined as last measured, detached.
  final Uint8List _flags;

  int _pinFrom = 0;
  int _pinTo = -1;

  /// The leads after an edit to a line of [n] chunks whose first [head]
  /// and last [tail] chunks are this line's: leads up to the first changed
  /// chunk hold, the chunk after the change starts elsewhere, and later
  /// chunks keep theirs until the chunk before them is laid out again.
  ChunkLeads edited(int n, int head, int tail) {
    final old = _lead.length;
    final kept = old - tail;
    final lead = _unknown(n)
      ..setRange(0, math.min(head + 1, math.min(n, old)), _lead);
    if (tail > 1) lead.setRange(n - tail + 1, n, _lead, kept + 1);
    final flags = Uint8List(n)
      ..setRange(0, head, _flags)
      ..setRange(n - tail, n, _flags, kept);
    if (tail > 0) flags[n - tail] &= ~_detachedBit;
    return ChunkLeads._(lead, flags);
  }

  /// [chunk]'s lead, or null while unknown.
  double? known(int chunk) {
    final lead = _lead[chunk];
    return lead.isNaN ? null : lead;
  }

  /// Every lead unknown and nothing joined: new metrics.
  void clear() {
    _lead.fillRange(1, _lead.length, double.nan);
    _flags.fillRange(0, _flags.length, 0);
    _pinTo = -1;
  }

  /// Whether [chunk] was measured joined to the chunk before it.
  bool joinedAsMeasured(int chunk) => _flags[chunk] & _joinedBit != 0;

  /// Records whether [chunk] was measured joined.
  void setJoined(int chunk, {required bool joined}) => _flags[chunk] = joined
      ? _flags[chunk] | _joinedBit
      : _flags[chunk] & ~_joinedBit;

  /// Whether [chunk]'s first row has a row of its own although it has a
  /// lead: the chunk before it no longer ends there.
  bool detached(int chunk) => _flags[chunk] & _detachedBit != 0;

  /// Whether [chunk], laid out at [lead], joins the chunk before it.
  bool joins(int chunk, double lead) =>
      chunk > 0 && lead > 0 && !detached(chunk);

  /// [chunk] was laid out at [lead]: a chunk laid out before the one
  /// before it keeps that lead.
  void fix(int chunk, double lead) {
    if (_lead[chunk].isNaN) _lead[chunk] = lead;
  }

  /// Pins chunks [from] to [to], the ones the last layout showed, and the
  /// chunks above them joined to them; to after from pins nothing.
  void pin(int from, int to) {
    _pinFrom = from;
    _pinTo = to;
  }

  bool _pinned(int chunk) {
    if (chunk > _pinTo) return false;
    if (chunk >= _pinFrom) return true;
    for (var j = chunk + 1; j <= _pinFrom; j++) {
      if (!joinedAsMeasured(j)) return false;
    }
    return true;
  }

  /// The chunk before [chunk] was laid out and ends at [end]. An unknown
  /// or unpinned lead becomes [end] (true when it changed: the chunk is
  /// laid out again); a pinned one stays, its first row detached when it
  /// no longer meets [end] within [slack].
  bool follow(int chunk, double end) {
    final lead = _lead[chunk];
    if (lead.isNaN || !_pinned(chunk)) {
      _flags[chunk] &= ~_detachedBit;
      if (lead == end) return false;
      _lead[chunk] = end;
      return true;
    }
    if (lead > 0 && (lead - end).abs() > slack) {
      _flags[chunk] |= _detachedBit;
    } else {
      _flags[chunk] &= ~_detachedBit;
    }
    return false;
  }

  static Float64List _unknown(int n) {
    final leads = Float64List(n)..fillRange(0, n, double.nan);
    if (n > 0) leads[0] = 0;
    return leads;
  }
}
