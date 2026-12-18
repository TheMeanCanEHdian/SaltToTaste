// Matcher v154, records: the right words that found the wrong USDA record
// (engine.dart `_knownCore`, `nutrientSiblings`; matcher.dart `coreItemOf`'s
// qualifier words); each rule is written at its function.
//   R2. A name core the matcher already maps is read even when the line's
//       own words clear the gate, when it ranks above them. 'full-fat' names
//       the food's default record and is cut from the core.
//   R5. Foundation 2758975 "Rhubarb, stalk, raw" (no energy) counts the
//       nutrients of SR 167758 "Rhubarb, raw".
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

/// [raw] computed alone: its database and its one row.
Future<(SaltDatabase, IngredientMatchRow)> _computed(String raw) async {
  final dir = Directory.systemTemp.createTempSync('salt-v154r');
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
  db.upsertRecipe(recipe, sourceSlug: 'src', contentHash: 'hr');
  await matchAndCompute(db, _fx, recipe);
  return (db, db.ingredientMatchesFor('r').single);
}

void main() {
  test('R2 neighbour: "extra-crunchy peanut butter" (ATK 0823, Peanut Butter '
      "Cookies) keeps its own record: its core's tied top records (2262072, "
      '2758989, no energy in its hit) do not agree on energy', () async {
    final (_, row) = await _computed(
      '1 cup extra-crunchy peanut butter, at room temperature',
    );
    expect(row.fdcId, 2707537);
  });

  test("R2 'full-fat': the canned coconut milk (What's for Dessert, Pineapple "
      'and Coconut Rum Sundaes) reads the ruled SR 170173, not the FNDDS '
      'drink 2705413', () async {
    final (_, row) = await _computed(
      '2 (13.5 oz / 400ml) cans unsweetened full-fat coconut milk (not light coconut milk)',
    );
    expect(row.fdcId, 170173);
  });

  test("R2 'full-fat' neighbour: full-fat cream cheese (Dessert Person, Cherry "
      'Cream Cheese Danishes) stays on Foundation 2346385 "Cream cheese, full fat, block": '
      "its core 'cream cheese' is no mapped food", () async {
    final (_, row) = await _computed(
      '6 ounces (170 g) full-fat cream cheese, preferably Philadelphia, at room temperature',
    );
    expect(row.fdcId, 2346385);
  });

  test("R2 neighbour (What's for Dessert, Melon Parfaits, a line of the "
      "Saffitz regression set; the guard's one reach): a core that ranks "
      'below the own words (0.93 < 0.96) is not read', () async {
    final (_, row) = await _computed('2 cups full-fat cottage cheese, chilled');
    expect(row.fdcId, 2346384);
  });

  test(
    'R5: rhubarb stalks (Dessert Person, Rhubarb Cake) count SR 167758 '
    '"Rhubarb, raw": 453.59 g × 21 kcal per 100 g = 95.25 kcal, no hold',
    () async {
      final (db, row) = await _computed('1 pound (454g) rhubarb stalks');
      expect(row.fdcId, 2758975);
      expect(row.hold, isNull);
      expect(
        db.nutritionFor('r')!.caloriesPerServing!.toStringAsFixed(2),
        '95.25',
      );
    },
  );

  test(
    'R5 neighbour: a Foundation record with no energy and no sibling '
    '(ChefSteps, Cherry Cola: 2727589 tart cherry juice) stays held',
    () async {
      final (_, row) = await _computed('130 gram Dark cherry concentrate');
      expect(row.hold, 'no_nutrients');
    },
  );
}
