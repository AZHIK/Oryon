import 'package:flutter_test/flutter_test.dart';
import 'package:restaurant_pos/utils/pin_hasher.dart';

void main() {
  test('salts never repeat, even when made back to back', () {
    final salts = {for (var i = 0; i < 1000; i++) PinHasher.generateSalt()};
    expect(salts, hasLength(1000));
  });

  test('a PIN saved with an old clock-based salt still unlocks', () {
    const oldSalt = 'YmJiYmJiYmJiYmJiYmJiYg';
    final stored = PinHasher.hash('246813', oldSalt);
    expect(PinHasher.verify('246813', stored, oldSalt), isTrue);
    expect(PinHasher.verify('246814', stored, oldSalt), isFalse);
  });
}
