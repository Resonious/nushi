import 'package:sumi/core.dart';
import 'package:test/test.dart';

void main() {
  // FD5: the values of the app's fnv1a over code units
  // (NU/app/lib/text/fnv.dart, whose own test pins the first two), the same
  // under dart2js.
  test('hash matches the app on every compiler', () {
    expect(fnv1a32(''), 0x811c9dc5);
    expect(fnv1a32('a'), 0xe40c292c);
    expect(fnv1a32('func main() {'), 0x50679bfe);
    expect(fnv1a32('日本語のテキスト'), 0xa12d849c);
    expect(fnv1a32('👩‍💻 emoji'), 0x27df4728);
  });
}
