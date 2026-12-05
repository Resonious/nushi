import 'package:flutter_test/flutter_test.dart';
import 'package:nushi/transcript/vim/transcript_line_finds.dart';

import 'flat_texts.dart';

LineFind _f(String c) => (char: c, forward: true, till: false);
LineFind _t(String c) => (char: c, forward: true, till: true);
LineFind _bigF(String c) => (char: c, forward: false, till: false);
LineFind _bigT(String c) => (char: c, forward: false, till: true);

void main() {
  final t = FlatTexts([
    ['call(a, b) and (c, d)'],
  ]);

  test('f goes to the character, the count-th with a count, and nowhere '
      'when the count runs past the line', () {
    expect(findOnLine(t, at(0, 0), _f(',')), at(0, 6));
    expect(findOnLine(t, at(0, 0), _f(','), count: 2), at(0, 17));
    expect(findOnLine(t, at(0, 0), _f(','), count: 3), isNull);
    expect(findOnLine(t, at(0, 0), _f('z')), isNull);
  });

  test('t stops just short; next to it, it stays, and a repeat goes on to '
      'the next', () {
    expect(findOnLine(t, at(0, 0), _t(',')), at(0, 5));
    expect(findOnLine(t, at(0, 5), _t(',')), at(0, 5));
    expect(findOnLine(t, at(0, 5), _t(','), again: true), at(0, 16));
  });

  test('a repeat of t with a count counts the character next to it, as '
      'Vim skips it only for a count of 1', () {
    final commas = FlatTexts([
      ['ax,b,c,d'],
    ]);
    expect(findOnLine(commas, at(0, 1), _t(','), again: true), at(0, 3));
    expect(
      findOnLine(commas, at(0, 1), _t(','), count: 2, again: true),
      at(0, 3),
    );
    expect(
      findOnLine(commas, at(0, 7), _bigT(','), count: 2, again: true),
      at(0, 5),
    );
  });

  test('F and T look back, T just after; a repeat of T goes on too', () {
    expect(findOnLine(t, at(0, 20), _bigF('(')), at(0, 15));
    expect(findOnLine(t, at(0, 20), _bigF('('), count: 2), at(0, 4));
    expect(findOnLine(t, at(0, 20), _bigT('(')), at(0, 16));
    expect(findOnLine(t, at(0, 16), _bigT('('), again: true), at(0, 5));
    expect(findOnLine(t, at(0, 0), _bigF('c')), isNull);
  });

  test(', is the same find the other way', () {
    expect(reversed(_t('(')), _bigT('('));
    expect(reversed(_bigF(')')), _f(')'));
  });

  test('a find stays on its logical line: not past a break, nor from an '
      'empty line', () {
    final lines = FlatTexts([
      ['a,b', 'c,d\n\ne,f'],
    ]);
    expect(findOnLine(lines, at(0, 0), _f(',')), at(0, 1));
    expect(findOnLine(lines, at(0, 2), _f(',')), isNull);
    expect(findOnLine(lines, at(0, 4), _bigF(',')), isNull);
    expect(findOnLine(lines, at(0, 8), _f('e')), isNull);
  });

  test('graphemes are found whole, and a chip is passed over as one', () {
    const thumb = '👍🏽';
    final marks = FlatTexts([
      ['x${thumb}y$thumb see \u{FFFC} here.'],
    ]);
    expect(findOnLine(marks, at(0, 0), _f(thumb)), at(0, 1));
    expect(findOnLine(marks, at(0, 0), _f(thumb), count: 2), at(0, 6));
    expect(findOnLine(marks, at(0, 0), _t('y')), at(0, 1));
    expect(findOnLine(marks, at(0, 0), _f('.')), at(0, 21));
  });

  test('a find reads its entry alone', () {
    final many = FlatTexts([
      for (var i = 0; i < 5; i++) ['Entry $i, with a comma.'],
    ]);
    findOnLine(many, at(2, 0), _f('.'));
    findOnLine(many, at(2, 20), _bigF(','));
    expect(many.read, {2});
  });
}
