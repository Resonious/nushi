import 'package:sumi/core.dart';
import 'package:sumi/testing.dart';
import 'package:test/test.dart';

const _lane = 'lane (f)';

/// [text] cut into the runs ScriptWords finds, walking wordAt from 0.
List<String> _runs(String text) {
  const words = ScriptWords();
  final out = <String>[];
  var at = 0;
  while (at < text.length) {
    final r = words.wordAt(text, at);
    expect(r.start, at, reason: 'runs tile the text');
    out.add(text.substring(r.start, r.end));
    at = r.end;
  }
  return out;
}

void main() {
  setUp(CoreStats.reset);

  // WB1. Cocoa's dictionary splits (research-unicode-cjk §2) are recorded
  // differences, not asserted.
  test('script runs', skip: _lane, () {
    expect(_runs('日本語の文章です。次の文'), ['日本語', 'の', '文章', 'です', '。', '次', 'の', '文']);
    expect(_runs('これはtestです'), ['これは', 'test', 'です']);
    expect(_runs('書き込み処理'), ['書', 'き', '込', 'み', '処理']);
    expect(_runs('コーヒーを飲む'), ['コーヒー', 'を', '飲', 'む']);
    expect(_runs('fooBar_baz日本語テストabc123'), [
      'fooBar_baz',
      '日本語',
      'テスト',
      'abc123',
    ]);
    expect(_runs('foo.bar(baz_qux)'), ['foo', '.', 'bar', '(', 'baz_qux', ')']);
  });

  // WB2.
  test('option-arrow stops', skip: _lane, () {
    const words = ScriptWords();
    const text = 'foo.bar(baz_qux)';
    final forward = <int>[];
    for (int? at = 0; at != null; at = words.nextStop(text, at)) {
      if (at > 0) forward.add(at);
    }
    expect(forward, [3, 7, 15, 16]);
    final back = <int>[];
    for (int? at = 16; at != null; at = words.previousStop(text, at)) {
      if (at < 16) back.add(at);
    }
    expect(back, [8, 4, 0]);
  });

  // WB3.
  test('runs of space and punctuation, clusters whole', skip: _lane, () {
    const words = ScriptWords();
    expect(words.wordAt('a   b', 2), const CodeRange(1, 4));
    expect(words.wordAt('あ　　い', 1), const CodeRange(1, 3));
    expect(words.wordAt('x+=-y', 2), const CodeRange(1, 4));
    for (final cluster in ['👩‍💻', 'é', 'ｶﾞ']) {
      final text = 'ab$cluster cd';
      for (var c = 0; c <= text.length; c++) {
        final r = words.wordAt(text, c);
        for (final edge in [r.start, r.end]) {
          expect(
            edge <= 2 || edge >= 2 + cluster.length,
            isTrue,
            reason: '$cluster at $c',
          );
        }
      }
    }
  });
}
