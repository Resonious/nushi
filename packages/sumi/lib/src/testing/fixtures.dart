import 'dart:math';

/// The kanji of [japaneseAlphabet]: 300 common ones (school grades one and
/// two, then grade three's first).
const String _kanji =
    '一右雨円王音下火花貝学気九休玉金空月犬見五口校左三山子四糸字'
    '耳七車手十出女小上森人水正生青夕石赤千川先早草足村大男竹中虫'
    '町天田土二日入年白八百文木本名目立力林六引羽雲園遠何科夏家歌'
    '画回会海絵外角楽活間丸岩顔汽記帰弓牛魚京強教近兄形計元言原戸'
    '古午後語工公広交光考行高黄合谷国黒今才細作算止市矢姉思紙寺自'
    '時室社弱首秋週春書少場色食心新親図数西声星晴切雪船線前組走多'
    '太体台地池知茶昼長鳥朝直通弟店点電刀冬当東答頭同道読内南肉馬'
    '売買麦半番父風分聞米歩母方北毎妹万明鳴毛門夜野友用曜来里理話'
    '悪安暗医委意育員院飲運泳駅央横屋温化荷界開階寒感漢館岸起期客'
    '究急級宮球去橋業曲局銀区苦具君係軽血決研県庫湖向幸港号根祭皿';

/// Every hiragana letter.
const String _hiragana =
    'ぁあぃいぅうぇえぉおかがきぎくぐけげこごさざしじすずせぜそぞただちぢっつづてでとどなに'
    'ぬねのはばぱひびぴふぶぷへべぺほぼぽまみむめもゃやゅゆょよらりるれろゎわゐゑをんゔゕゖ';

/// Every katakana letter (full width).
const String _katakana =
    'ァアィイゥウェエォオカガキギクグケゲコゴサザシジスズセゼソゾタダチヂッツヅテデトドナニヌネ'
    'ノハバパヒビピフブプヘベペホボポマミムメモャヤュユョヨラリルレロヮワヰヱヲンヴヵヶヷヸヹヺ';

/// The punctuation Japanese fixtures use.
const String _punctuation = '、。「」ー';

/// The closed alphabet of [japanese] (A.15): 300 common kanji, all kana and
/// `、。「」ー`. Every character is in the test fonts' CJK subset
/// (`test/fonts/chars.txt`, C.4.2).
const String japaneseAlphabet = _kanji + _hiragana + _katakana + _punctuation;

/// [n] lines of generated Go-like code, nested in braces (so the fold
/// scanner finds ranges), about 17 units a line: `codeLines(300000)` is
/// about 5.1 M units. Lines end in `\n`; the last has none. Generated,
/// never read from disk; the same text on every compiler.
String codeLines(int n) {
  const names = ['alpha', 'beta', 'gamma', 'delta', 'item', 'count', 'node'];
  final b = StringBuffer();
  var depth = 0;
  for (var i = 0; i < n; i++) {
    if (i > 0) b.write('\n');
    final pad = '\t' * depth;
    final name = names[i % names.length];
    final left = n - i;
    if (depth < 3 && i % 9 == 0 && left > depth + 2) {
      b.write('${pad}func $name$i() {');
      depth++;
    } else if (depth > 0 && (i % 9 == 7 || left <= depth)) {
      depth--;
      b.write('${'\t' * depth}}');
    } else {
      b.write('$pad$name := $i + 1');
    }
  }
  return b.toString();
}

/// Japanese text of at least [utf8Bytes] UTF-8 bytes (A.15, probe-row-model
/// §1.1's recipe): 35% kanji, 50% hiragana, 15% katakana, with `、` and `。`
/// in sentences, lines of 20 to 80 characters, drawn only from
/// [japaneseAlphabet] by `Random(7)`.
String japanese(int utf8Bytes) {
  final r = Random(7);
  final b = StringBuffer();
  var bytes = 0;
  var lineLength = 20 + r.nextInt(61);
  var column = 0;
  while (bytes < utf8Bytes) {
    final roll = r.nextInt(100);
    final String c;
    if (column > 0 && column % 17 == 16) {
      c = r.nextBool() ? '、' : '。';
    } else if (roll < 35) {
      c = _kanji[r.nextInt(_kanji.length)];
    } else if (roll < 85) {
      c = _hiragana[r.nextInt(_hiragana.length)];
    } else {
      c = _katakana[r.nextInt(_katakana.length)];
    }
    b.write(c);
    bytes += 3;
    column++;
    if (column == lineLength && bytes < utf8Bytes) {
      b.write('\n');
      bytes++;
      column = 0;
      lineLength = 20 + r.nextInt(61);
    }
  }
  return b.toString();
}

/// One line of exactly [units] UTF-16 units in a minified script's shape
/// (statements without breaks, spaces and `; , ) { }` where chunks may
/// cut).
String oneLine(int units) {
  final b = StringBuffer();
  var i = 0;
  while (b.length < units) {
    b.write('var v$i=f(a,$i);if(v$i){g(v$i)} ');
    i++;
  }
  return b.toString().substring(0, units);
}

/// [n] short code lines whose breaks mix `\n` and `\r\n` by
/// `Random(seed)`; the last line has none.
String mixedEndings(int n, {int seed = 1}) {
  final r = Random(seed);
  final b = StringBuffer();
  for (var i = 0; i < n; i++) {
    b.write('line $i = value');
    if (i < n - 1) b.write(r.nextInt(3) == 0 ? '\r\n' : '\n');
  }
  return b.toString();
}
