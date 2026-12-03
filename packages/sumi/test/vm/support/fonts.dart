import 'dart:io';

import 'package:flutter/painting.dart';
import 'package:flutter/services.dart';

import '../../support/widget/surface.dart';

/// The bundled test fonts' families (C.4.2).
final class CjkFonts {
  /// The families loaded.
  const new({required this.code, required this.cjk});

  /// The code font: JetBrains Mono, as [testFamily].
  final String code;

  /// The CJK subset's family, for a style's `fontFamilyFallback`.
  final String cjk;

  /// The fallback chain a test's code style takes.
  List<String> get fallback => [cjk];
}

/// The folder of the bundled fonts, from the package's root (where
/// `flutter test` runs).
const fontsDir = 'test/fonts';

/// The CJK subset's family.
const cjkFamily = 'SumiTestCJK';

/// The CJK subset's file (C.4.2).
const cjkFile = '$fontsDir/NotoSansMonoCJKjp-subset.otf';

Future<CjkFonts>? _loaded;

/// Loads JetBrains Mono as [testFamily] and the CJK subset as
/// [cjkFamily], once a process, then checks the guard: the CJK font is
/// loaded and wide, `width('あ') > 1.5 × width('a')`, and `あ` is as wide
/// as `漢` (the measured wide advance), not "exactly 2 cells" (C-D10).
/// Fails while the subset is not bundled (see `test/fonts/SOURCES`).
Future<CjkFonts> loadTestFonts() => _loaded ??= _load();

Future<CjkFonts> _load() async {
  await _font(testFamily, '$fontsDir/JetBrainsMono-Regular.ttf');
  if (!File(cjkFile).existsSync()) {
    throw StateError(
      '$cjkFile is not bundled yet; test/fonts/SOURCES says how to cut it',
    );
  }
  await _font(cjkFamily, cjkFile);
  const fonts = CjkFonts(code: testFamily, cjk: cjkFamily);
  final narrow = _width('a', fonts);
  final kana = _width('あ', fonts);
  final kanji = _width('漢', fonts);
  if (kana <= 1.5 * narrow || kana != kanji) {
    throw StateError(
      'CJK test font not wide: a $narrow, あ $kana, 漢 $kanji (C.4.2)',
    );
  }
  return fonts;
}

Future<void> _font(String family, String path) async {
  final bytes = File(path).readAsBytesSync();
  final loader = FontLoader(family)
    ..addFont(Future.value(ByteData.sublistView(Uint8List.fromList(bytes))));
  await loader.load();
}

double _width(String text, CjkFonts fonts) {
  final painter = TextPainter(
    text: TextSpan(
      text: text,
      style: TextStyle(
        fontFamily: fonts.code,
        fontFamilyFallback: fonts.fallback,
        fontSize: 12,
      ),
    ),
    textDirection: TextDirection.ltr,
  )..layout();
  final width = painter.width;
  painter.dispose();
  return width;
}
