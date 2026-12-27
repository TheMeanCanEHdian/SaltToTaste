import 'package:salt_shared/salt_shared.dart';
import 'package:test/test.dart';

void main() {
  test('the five parts print as the choices on screen, and count exactly', () {
    expect(eatenParts.map(shareText), ['⅞', '¾', '½', '¼', '⅛']);
    // 244 g: "1 cup buttermilk" (Saag Paneer, 0563).
    expect(
      [for (final part in eatenParts) eatenGrams(244, part)],
      [213.5, 183, 122, 61, 30.5],
    );
  });

  test('an eighth of the lightest line (0.04 g) is not the whole of it', () {
    expect(sameGrams(0.04, eatenGrams(0.04, 7 / 8)), isFalse);
    expect(sameGrams(244, 244.0005), isTrue);
    expect(sameGrams(244, 244.002), isFalse);
  });
}
