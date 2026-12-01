import 'package:find/find.dart';
import 'package:test/test.dart';

void main() {
  test('the words the bar shows', () {
    expect(countWords(typed: false, number: 0, total: 0), '');
    expect(countWords(typed: false, number: 3, total: 41), '');
    expect(countWords(typed: true, number: 0, total: 0), 'None');
    expect(countWords(typed: true, number: 3, total: 41), '3 of 41');
    expect(countWords(typed: true, number: 1, total: 12000), '1 of 12000');
    expect(
      countWords(typed: true, number: 3, total: 10000, more: true),
      '3 of 10,000+',
    );
    expect(
      countWords(typed: true, number: 10001, total: 20000, more: true),
      '10001 of 20,000+',
    );
    expect(
      countWords(typed: true, number: 7, total: 1234567, more: true),
      '7 of 1,234,567+',
    );
    expect(
      countWords(typed: true, number: 2, total: 9, tail: ', file 2 of 5'),
      '2 of 9, file 2 of 5',
    );
    expect(
      countWords(typed: true, number: 0, total: 0, tail: ', file 2 of 5'),
      'None, file 2 of 5',
    );
    expect(
      countWords(typed: false, number: 0, total: 0, tail: ', file 2 of 5'),
      '',
    );
  });
}
