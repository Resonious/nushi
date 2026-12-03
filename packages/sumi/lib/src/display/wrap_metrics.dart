import 'package:meta/meta.dart';

/// What the row estimate needs from layout (A.9): the two advances,
/// measured once per (font family, fallback chain, size, text scaler) by
/// Part B (B.2.3), the text width, and whether lines wrap.
@immutable
final class WrapMetrics {
  /// The metrics; [slack] is a tuned constant (O8).
  const new({
    required this.wrap,
    required this.width,
    required this.narrowAdvance,
    required this.wideAdvance,
    this.slack = 4,
  });

  /// What `CodeModel` builds its `RowIndex` with before any view has
  /// measured: wrap off (one row per line), every cell one advance
  /// (narrowAdvance 1, wideAdvance 2, width 0).
  static const WrapMetrics unmeasured = WrapMetrics(
    wrap: false,
    width: 0,
    narrowAdvance: 1,
    wideAdvance: 2,
  );

  /// Whether lines wrap.
  final bool wrap;

  /// Text area width: viewport minus gutter minus padding; ignored when
  /// not [wrap].
  final double width;

  /// Advance of '0'.
  final double narrowAdvance;

  /// Advance of '漢' through the fallback chain.
  final double wideAdvance;

  /// Columns taken off the width for a line with no wide cluster.
  final int slack;

  /// Estimated rows for a line of [narrow] cells and [wide] clusters:
  /// `px = narrow × narrowAdvance + wide × wideAdvance`; 1 when not
  /// wrapping or `px ≤ width`, else `ceil(px / (width − (wide == 0 ?
  /// slack × narrowAdvance : 0)))`.
  int estimate(int narrow, int wide) {
    final px = narrow * narrowAdvance + wide * wideAdvance;
    if (!wrap || px <= width) return 1;
    final room = width - (wide == 0 ? slack * narrowAdvance : 0);
    return room <= 0 ? narrow + wide : (px / room).ceil();
  }

  @override
  bool operator ==(Object other) =>
      other is WrapMetrics &&
      other.wrap == wrap &&
      other.width == width &&
      other.narrowAdvance == narrowAdvance &&
      other.wideAdvance == wideAdvance &&
      other.slack == slack;

  @override
  int get hashCode =>
      Object.hash(wrap, width, narrowAdvance, wideAdvance, slack);
}
