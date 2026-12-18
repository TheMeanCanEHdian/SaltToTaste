// Matcher v154, foods: food names FDC's search answers with another food
// (matcher.dart: F1 in `_queryRewrites`, F2 in `_rankAs`, where each rule is
// written).
//   F1. Unsweetened coconut flakes are SR 170170 "Nuts, coconut meat, dried
//       (desiccated), not sweetened", not dried egg-white flakes.
//   F2. Yogurt with no other word is plain dairy yogurt, not SR 167722
//       "Tofu yogurt".
//   E.  "European-style" is a stop word (`_stopWords`): the butter is
//       butter in any word order, not chunky peanut butter.
// Each case is one real line of a test recipe or of the ATK corpus, quoted
// with its source, computed alone on the recorded fixtures; each rule has a
// neighbour that must not move. No corpus read: the file runs without
// SALT_CORPUS_DIR.
// ignore_for_file: lines_longer_than_80_chars
import 'dart:io';

import 'package:salt_server/src/db/salt_database.dart';
import 'package:salt_server/src/nutrition/engine.dart';
import 'package:salt_shared/salt_shared.dart';
import 'package:test/test.dart';

import 'support/fdc_fixtures.dart';

final _fx = FixtureProvider();

/// [raw] computed alone: its one row.
Future<IngredientMatchRow> _computed(String raw) async {
  final dir = Directory.systemTemp.createTempSync('salt-v154f');
  addTearDown(() => dir.deleteSync(recursive: true));
  final db = SaltDatabase.open('${dir.path}/salt.db');
  addTearDown(db.dispose);
  db.upsertSource(slug: 'src', name: 'Test', type: 'book');
  final parsed = parseIngredientLine(raw);
  final recipe = Recipe(
    id: 'r',
    title: 'r',
    slug: 'r',
    source: const RecipeSource(name: 'Test', type: 'book'),
    ingredients: [
      IngredientGroup(
        items: [
          IngredientLine(
            raw: raw,
            amounts: parsed.amounts,
            item: parsed.item,
            prep: parsed.prep,
          ),
        ],
      ),
    ],
  );
  db.upsertRecipe(recipe, sourceSlug: 'src', contentHash: 'hf');
  await matchAndCompute(db, _fx, recipe);
  return db.ingredientMatchesFor('r').single;
}

void main() {
  test("F1: dried unsweetened coconut flakes (What's for Dessert, Coconut "
      'Macaroon Bars) count SR 170170, not "Egg, white, dried, flakes" in '
      'doubt', () async {
    final row = await _computed(
      '7 ounces (200g) dried unsweetened coconut flakes (about 4 cups)',
    );
    expect(row.fdcId, 170170);
    expect(row.confidence, greaterThanOrEqualTo(confidenceGateFloor));
  });

  test('F1, the other key: unsweetened coconut flakes (Dessert Person, '
      'All-Coconut Cake, a line of the Saffitz regression set) count SR '
      '170170, not "Cereal, wheat flakes" in doubt', () async {
    final row = await _computed(
      '5 ounces (142g) unsweetened large coconut flakes (about 2½ cups)',
    );
    expect(row.fdcId, 170170);
    expect(row.confidence, greaterThanOrEqualTo(confidenceGateFloor));
  });

  test('F1 neighbour: sweetened shredded coconut (ATK 0862, Oatmeal Cake '
      'with Broiled Icing) keeps SR 168586, the sweetened record', () async {
    final row = await _computed('¾ cup sweetened shredded coconut');
    expect(row.fdcId, 168586);
  });

  test('E: "European-style unsalted butter" (ATK 0758, Croissants) counts '
      'SR 173430 "Butter, without salt"; under its own words FDC\'s '
      'recorded answer tops with chunky peanut butter', () async {
    final row = await _computed(
      '24 tablespoons European-style unsalted butter, very cold, plus 3 '
      'tablespoons unsalted butter at room temperature',
    );
    expect(row.fdcId, 173430);
    expect(row.confidence, 1);
  });

  test('E: the other order — "salted European-style butter" (Dessert '
      'Person, Kouign-amann) counts SR 173410 "Butter, salted"', () async {
    final salted = await _computed(
      '12 ounces (340g) salted European-style butter, cut into tablespoons, chilled',
    );
    expect(salted.fdcId, 173410);
    expect(salted.confidence, 1);
  });

  test('F2: "Yogurt, plain, whole milk" stored as the item "Yogurt" '
      '(ChefSteps, Ultimate Corn Muffins) counts Foundation 2259793 '
      '"Yogurt, plain, whole milk", not tofu yogurt', () async {
    final row = await _computed('250 gram Yogurt, plain, whole milk');
    expect(row.fdcId, 2259793);
    expect(row.confidence, greaterThanOrEqualTo(confidenceGateFloor));
  });

  test(
    'F2 neighbour: a yogurt that names its milk (ATK 0672, Buffalo '
    'Cauliflower Bites) keeps FNDDS 2707569 "Yogurt, coconut milk"',
    () async {
      final row = await _computed(
        '2 tablespoons unsweetened plain coconut milk yogurt',
      );
      expect(row.fdcId, 2707569);
    },
  );
}
