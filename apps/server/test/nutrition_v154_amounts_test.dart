// Matcher v154, lane amounts: a piece weight for one food the piece table
// read as another (grams.dart `_pieceWeights`, `_smallVarieties`), and the
// serving count after "for" (salt_shared `parseYieldCount`). Each case
// quotes ONE real line or servings value of a test recipe, stored as its
// importer stored it, with its neighbour that must not move. No corpus
// read: the file runs without SALT_CORPUS_DIR.
import 'dart:io';

import 'package:salt_server/src/db/salt_database.dart';
import 'package:salt_server/src/nutrition/engine.dart';
import 'package:salt_shared/salt_shared.dart';
import 'package:test/test.dart';

import 'support/fdc_fixtures.dart';

SaltDatabase _db() {
  final dir = Directory.systemTemp.createTempSync('salt-v154a');
  addTearDown(() => dir.deleteSync(recursive: true));
  final db = SaltDatabase.open('${dir.path}/salt.db');
  addTearDown(db.dispose);
  return db;
}

/// A ChefSteps line as its importer stored it: a bare count, the item and
/// the prep after the comma.
IngredientLine _count(String raw, int n, String item, String prep) =>
    IngredientLine(
      raw: raw,
      amounts: [
        Amount(measure: Measure.count, quantity: '$n', primary: true),
      ],
      item: item,
      prep: prep,
    );

Recipe _servings(String servings) => Recipe(
  id: 'r',
  title: 'r',
  slug: 'r',
  source: const RecipeSource(name: 'Test', type: 'book'),
  servings: servings,
);

void main() {
  test("A3: a sweet potato counted by the piece weighs SR 168482's "
      '"sweetpotato, 5" long" 130 g, not a white potato\'s 213 g (study, '
      'ChefSteps "Fresh, Vibrant Sweet Potatoes"); the garlic beside it '
      'keeps its 3 g', () {
    // The piece table reads no record: the line alone decides.
    final db = _db();
    final sweet = lineGrams(
      db,
      _count(
        '4 each Sweet potatoe(s), medium',
        4,
        'Sweet potatoe(s)',
        'medium',
      ),
      null,
    )!;
    expect((sweet.grams, sweet.basis), (520.0, '4 × 130 g each'));
    final garlic = lineGrams(
      db,
      const IngredientLine(
        raw: '3 each Garlic clove(s)',
        amounts: [
          Amount(measure: Measure.count, quantity: '3', primary: true),
        ],
        item: 'Garlic clove(s)',
      ),
      null,
    )!;
    expect((garlic.grams, garlic.basis), (9.0, '3 × 3 g each'));
  });

  test('G1: a count of fingerling potatoes on the red potato record gets no '
      'grams — no figure is one fingerling (exam, ChefSteps "Fingerling '
      'Potatoes with Roasted Garlic and Rosemary", was 12 × 213 g); its '
      'garlic keeps 4 × 3 g', () async {
    final db = _db();
    final red = (await FixtureProvider().food(2346402))!;
    expect(red.description, 'Potatoes, red, without skin, raw');
    final line = _count(
      '12 each Fingerling potatoes, washed',
      12,
      'Fingerling potatoes',
      'washed',
    );
    expect(lineGrams(db, line, red), isNull);
    final garlic = lineGrams(
      db,
      _count(
        '4 each Garlic clove(s), peeled (optional)',
        4,
        'Garlic clove(s)',
        'peeled (optional)',
      ),
      null,
    )!;
    expect((garlic.grams, garlic.basis), (12.0, '4 × 3 g each'));
  });

  test('S1: the basis of a servings text whose count follows "for" (exam, '
      'ChefSteps "Carbonated Celery Gimlet") is that count, per serving; a '
      'size after "for" (Dessert Person\'s rough puff pastry) stays the '
      'batch', () {
    final gimlet = _servings('Party for 2');
    expect(defaultServingBasisOf(gimlet), 2);
    expect(basisKindOf(2, servings: gimlet.servings), 'per_serving');
    final pastry = _servings('Makes enough pastry for two 10-inch crusts');
    expect(defaultServingBasisOf(pastry), 1);
    expect(basisKindOf(1, servings: pastry.servings), 'per_batch');
  });
}
