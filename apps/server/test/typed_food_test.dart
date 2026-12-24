// Typed-in nutrition, step II: a food typed from its package read by the
// engine, a line weighed by its serving, and the label's `typed_figures`.
//
// The package names, servings and figures are EXAMPLE INPUT, as a person
// types it; not a real package's. The recipes are real: from the corpus, or
// (0601) the committed copy in fixtures/contract-recipes/v44.json, so those
// tests run without it. USDA's answers are the recorded ones
// (FixtureProvider), and every pick goes through the PUT's own function
// (`applyMatchOverride`). SYNTHESIZED, each marked where it stands: a line
// of "marrow bones" with a count, a USDA salt put on crumbs, a search
// answered as no hits or under other words, mussels bought with a second
// food, a count of peanut butter cups, one kiwi, milk by the liter,
// deciliter, centiliter and milliliter, an amount in the unit "L" or
// "Crêpe", 0091 cut to its brisket.

import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:salt_server/src/db/salt_database.dart';
import 'package:salt_server/src/handlers/nutrition_handlers.dart';
import 'package:salt_server/src/nutrition/bulk_job.dart';
import 'package:salt_server/src/nutrition/engine.dart';
import 'package:salt_server/src/nutrition/fdc_provider.dart';
import 'package:salt_server/src/nutrition/grams.dart';
import 'package:salt_server/src/nutrition/nutrients.dart';
import 'package:salt_server/src/nutrition/provider.dart';
import 'package:salt_server/src/nutrition/typed_food.dart';
import 'package:salt_shared/salt_shared.dart';
import 'package:test/test.dart';

import 'support/corpus.dart';
import 'support/fdc_fixtures.dart';

const _source = 'atk-tv-2023';
const _crab = '0288-maryland-crab-cakes';
const _pork = '$_source-0601-grilled-glazed-pork-tenderloin-roast';
const _satay = '$_pork#Satay Glaze';
const _hoisin = '$_pork#Sweet and Spicy Hoisin Glaze';

/// Every figure of the form typed 0 but [sodium].
Map<String, double> _onlySodium(double sodium) => {
  for (final def in nutrientDefs) def.key: 0,
  'sodium': sodium,
};

/// 0601 as committed (its three glazes in it).
Recipe _porkRecipe() {
  final docs =
      (jsonDecode(
                File(
                  'test/fixtures/contract-recipes/v44.json',
                ).readAsStringSync(),
              )
              as List<dynamic>)
          .cast<Map<String, dynamic>>();
  return RecipeMapper.fromMap({
    ...docs.singleWhere(
          (d) => '$_source-${d['corpus_file']}' == '$_pork.yaml',
        )['recipe']
        as Map<String, dynamic>,
    'id': _pork,
    'slug': 'grilled-glazed-pork-tenderloin-roast',
    'source': {'name': 'ATK', 'type': 'epub'},
  });
}

void main() {
  late Directory dir;
  late SaltDatabase db;
  late FixtureProvider provider;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('salt-typed-food-');
    db = SaltDatabase.open('${dir.path}/salt.db')
      ..upsertSource(slug: _source, name: 'ATK', type: 'epub');
    provider = FixtureProvider();
  });

  tearDown(() {
    db.dispose();
    dir.deleteSync(recursive: true);
  });

  Recipe stored(String id) => nutritionRecipeOf(db, id)!.recipe;

  Future<void> compute(String id) =>
      computeUntilFresh(db, provider, stored(id));

  /// [recipe] saved and computed, its sections first; returns its id.
  Future<String> cook(Recipe recipe) async {
    db.upsertRecipe(
      recipe,
      sourceSlug: _source,
      contentHash: contentHashOf(recipe),
    );
    for (final id in bulkScopeIds(db, BulkScope.all)) {
      if (id == recipe.id || id.startsWith('${recipe.id}#')) {
        await compute(id);
      }
    }
    return recipe.id;
  }

  Future<String> cookFile(String file) => cook(loadCorpusRecipe('$file.yaml'));

  IngredientMatchRow rowAt(String id, int position) =>
      db.ingredientMatchesFor(id).singleWhere((r) => r.position == position);

  Future<IngredientMatchRow> put(
    String id,
    int position,
    Map<String, Object?> body,
  ) async {
    final recipe = stored(id);
    await applyMatchOverride(db, provider, recipe, position, {
      'raw': nutritionLines(recipe)[position].raw,
      ...body,
    });
    return rowAt(id, position);
  }

  /// Line [position] of [id] put on [food] as the PUT puts it.
  Future<IngredientMatchRow> pick(
    String id,
    int position,
    int food, {
    double? grams,
  }) => put(id, position, {'fdc_id': food, 'grams': ?grams});

  /// A line's PUT with no food in it: a Confirm, a skip, an un-skip.
  Future<IngredientMatchRow> confirm(String id, int position) =>
      put(id, position, const {'confirmed': true});

  Future<void> skip(String id, int position, {required bool skipped}) =>
      put(id, position, {'skipped': skipped});

  /// The line's item of the review sheet.
  Future<Map<String, Object?>> itemAt(String id, int position) async =>
      ((await matchesBody(db, provider, stored(id)))['items']! as List)
          .cast<Map<String, Object?>>()
          .singleWhere((item) => item['position'] == position);

  Future<Object?> basisOf(String id, int position) async =>
      ((await itemAt(id, position))['match']! as Map)['gram_basis'];

  Map<String, Object?> labelOf(String id) =>
      nutritionBody(db, stored(id), forAdmin: true);

  Map<String, Object?> lineOf(String id, String key) =>
      (labelOf(id)['per_serving']! as Map)[key]! as Map<String, Object?>;

  /// The food [name] of [serving] put on line [position] of [id] (all its
  /// figures 0 but [sodium]), then the row's food, grams, source, basis.
  Future<void> weighs(
    String id,
    int position,
    String raw,
    String name,
    String serving,
    double grams,
    String basis, {
    String source = 'package',
  }) async {
    final food = db.insertTypedFood(name, serving, _onlySodium(100));
    final row = await pick(id, position, food);
    expect(row.raw, startsWith(raw));
    expect(
      (row.fdcId, row.status, row.gramSource, row.hold),
      (food, 'overridden', source, null),
    );
    // The package's own grams are stored rounded, as printed.
    expect(row.grams, source == 'package' ? grams : closeTo(grams, 1e-6));
    expect(await basisOf(id, position), basis);
    expect(labelOf(id)['typed_figures'], isTrue);
  }

  group('a line is weighed by the package (corpus)', skip: skipIfNoCorpus, () {
    test('1½ teaspoons on a ¼ tsp serving: 6 servings, 210 mg of sodium a '
        "serving of the recipe's four, and the label turns complete", () async {
      final id = await cookFile(_crab);
      expect(labelOf(id)['status'], 'partial');
      expect(labelOf(id).containsKey('typed_figures'), isFalse);
      final sodium = lineOf(id, 'sodium')['amount']! as double;

      final food = db.insertTypedFood(
        'Old Bay seasoning',
        '¼ tsp (0.6 g)',
        _onlySodium(140),
      );
      final row = await pick(id, 3, food);
      expect(
        (row.grams, row.gramSource, row.description, row.dataType, row.hold),
        (3.6, 'package', 'Old Bay seasoning', typedFoodDataType, null),
      );
      expect(
        await basisOf(id, 3),
        '1 1/2 teaspoon = 6 servings of ¼ tsp (0.6 g)',
      );
      expect(labelOf(id)['status'], 'complete');
      expect(labelOf(id)['typed_figures'], isTrue);
      expect(lineOf(id, 'sodium')['amount'], closeTo(sodium + 210, 0.011));

      // The next compute keeps the pick and its numbers.
      final label = jsonEncode(labelOf(id)['per_serving']);
      await compute(id);
      expect(rowAt(id, 3).grams, 3.6);
      expect(jsonEncode(labelOf(id)['per_serving']), label);
      expect(provider.foodCalls, lessThan(20));
    });

    test('a serving of milliliters alone: they count as grams, and the note '
        'says so', () async {
      final id = await cookFile('1193-crispy-tempeh-with-sambal-sauce');
      await weighs(
        id,
        8,
        '2 tablespoons kecap manis',
        'Kecap manis',
        '1 Tbsp (15 mL)',
        30,
        '2 tablespoon = 2 servings of 1 Tbsp (15 mL); mL read as grams',
      );
    });

    test('a range counts at its midpoint', () async {
      final id = await cookFile('0551-panang-beef-curry');
      await weighs(
        id,
        2,
        '2–4 tablespoons Thai red curry paste',
        'Thai red curry paste',
        '1 Tbsp (15 g)',
        45,
        '2–4 tablespoon (the midpoint) = 3 servings of 1 Tbsp (15 g)',
      );
    });

    test('a printed weight wins, and counts as printed', () async {
      final id = await cookFile('0179-classic-green-bean-casserole');
      const line = '3 cups canned fried onions (about 6 ounces)';
      for (final (serving, basis) in [
        ('¼ cup (7 g)', 'from 6 ounce'),
        ('1 Tbsp (15 mL)', 'from 6 ounce; mL read as grams'),
      ]) {
        await weighs(
          id,
          4,
          line,
          'Fried onions, $serving',
          serving,
          170.097,
          basis,
          source: 'weight',
        );
      }
    });

    test('a counted unit pairs with the same unit', () async {
      final id = await cookFile('0000-italian-style-turkey-meatballs');
      await weighs(
        id,
        2,
        '2 slices hearty white sandwich bread',
        'Sandwich bread',
        '1 slice (43 g)',
        86,
        '2 slice = 2 servings of 1 slice (43 g)',
      );
    });

    test("a bare count pairs with the item's last word", () async {
      final id = await cookFile('1163-struffoli-neapolitan-honey-balls');
      await weighs(
        id,
        12,
        '8 candied cherries',
        'Candied cherries',
        '1 cherry (5 g)',
        40,
        '8 = 8 servings of 1 cherry (5 g)',
      );
    });

    test('a "plus" part is weighed with its line', () async {
      final id = await cookFile(
        '0553-thai-style-stir-fried-noodles-with-chicken-and-broccolini',
      );
      await weighs(
        id,
        7,
        '1 tablespoon plus 2 teaspoons soy sauce',
        'Soy sauce',
        '1 Tbsp (18 g)',
        30,
        '1 tablespoon + 2 teaspoons = 1⅔ servings of 1 Tbsp (18 g)',
      );
    });

    test('a serving no amount of the line pairs with: no grams, the line '
        'waits in `no_grams`; grams typed by hand count', () async {
      final id = await cookFile(_crab);
      final food = db.insertTypedFood(
        'Old Bay seasoning',
        '100 g',
        _onlySodium(23333),
      );
      final row = await pick(id, 3, food);
      expect((row.fdcId, row.grams, row.hold), (food, null, null));
      expect(db.nutritionReviewCounts()['no_grams'], 1);
      expect(await basisOf(id, 3), isNull);
      expect(labelOf(id)['status'], 'partial');
      expect(labelOf(id).containsKey('typed_figures'), isFalse);

      final typed = await pick(id, 3, food, grams: 4);
      expect((typed.grams, typed.gramSource), (4, 'override'));
      expect(labelOf(id)['status'], 'complete');
      expect(labelOf(id)['typed_figures'], isTrue);
    });
  });

  group(
    'what the engine reads of a recipe, on a typed food (corpus)',
    skip: skipIfNoCorpus,
    () {
      test('an amount only a step prints is weighed by the package too, its '
          'milliliters named', () async {
        final id = await cookFile('0398-ultimate-grilled-pizza');
        await weighs(
          id,
          4,
          'Vegetable oil',
          'Avocado oil',
          '1 Tbsp (15 mL)',
          15,
          'from step 2: 1 tablespoon (no amount on the line); mL read as grams',
        );
      });

      test(
        "a count that is also a recipe's: a serving that cannot weigh it "
        'leaves the line on its own USDA match, and the edit back finds it',
        () async {
          final id = await cookFile('1192-gado-gado');
          final line = db
              .ingredientMatchesFor(id)
              .singleWhere(
                (r) => r.raw.startsWith('4 Easy-Peel Hard-Cooked Eggs'),
              );
          final food = db.insertTypedFood(
            'Hard-cooked eggs',
            '1 egg (44 g)',
            _onlySodium(62),
          );
          db.putDecision(
            itemKey: line.itemKey!,
            item: line.itemKey!,
            fdcId: food,
            description: 'Hard-cooked eggs',
            dataType: typedFoodDataType,
            decidedBy: null,
          );
          Future<void> edit(String serving) async {
            db.updateTypedFood(
              food,
              'Hard-cooked eggs',
              serving,
              _onlySodium(62),
            );
            expect(db.recipesToRecomputeFor(food), contains(id));
            await compute(id);
          }

          await compute(id);
          expect(rowAt(id, line.position).grams, 176);
          await edit('44 g');
          expect(
            (rowAt(id, line.position).fdcId, rowAt(id, line.position).grams),
            (line.fdcId, line.grams),
          );
          expect(line.grams, 200);
          await edit('1 egg (44 g)');
          expect(rowAt(id, line.position).grams, 176);
        },
      );

      // docs/API.md, the PUT's `typed_food`, W1: what the package cannot read
      // waits, whatever the recipe does with the line.
      for (final (why, file, position, raw, serving) in const [
        (
          'a line of which the recipe keeps a part',
          '0755-blueberry-scones',
          0,
          '16 tablespoons (2 sticks) unsalted butter, frozen whole',
          '100 g',
        ),
        (
          'the part eaten beside the sprigs the steps discard',
          '0005-avgolemono-greek-chicken-and-rice-soup-with-egg-and-lemon',
          3,
          '2 sprigs fresh dill, plus 2 teaspoons chopped',
          '100 g',
        ),
        (
          'the share left when the steps discard some of it',
          '0137-classic-roast-lemon-chicken',
          2,
          '2 lemons',
          '100 g',
        ),
        (
          'a frying oil',
          '0316-classic-french-fries',
          1,
          '2 quarts peanut oil',
          '100 g',
        ),
        (
          'an amount only the steps print',
          '0398-ultimate-grilled-pizza',
          4,
          'Vegetable oil',
          '100 g',
        ),
        (
          'the "plus" part of a printed weight',
          '0032-spanish-chilled-almond-and-garlic-soup',
          2,
          '2½ cups (8¾ ounces) plus ⅓ cup sliced blanched almonds',
          '1 oz (28 g)',
        ),
        (
          'two foods, the first of which it reads',
          '0005-avgolemono-greek-chicken-and-rice-soup-with-egg-and-lemon',
          9,
          '2 large eggs plus 2 large yolks',
          '1 egg (50 g)',
        ),
      ]) {
        test('no grams, under a partial label, a Confirm of it too: $why — '
            '$raw on "$serving"', () async {
          final id = await cookFile(file);
          expect(rowAt(id, position).grams, greaterThan(0));
          final food = db.insertTypedFood('A package', serving, _onlySodium(1));
          final row = await pick(id, position, food);
          expect(row.raw, raw);
          for (final verb in ['pick', 'confirm']) {
            if (verb == 'confirm') await confirm(id, position);
            final row = rowAt(id, position);
            expect(
              (row.fdcId, row.grams, row.gramSource, row.hold),
              (food, null, null, null),
              reason: verb,
            );
            expect(labelOf(id)['status'], 'partial', reason: verb);
          }
          await pick(id, position, food, grams: 5);
          expect(rowAt(id, position).grams, 5);
        });
      }

      // A held line keeps its hold (a coat's, which the coat's plan reads).
      for (final (hold, file, position, raw) in const [
        (
          'coating',
          '0114-breaded-chicken-cutlets',
          3,
          '¾ cup unbleached all-purpose flour',
        ),
        ('coating', '0257-pan-seared-salmon-steaks', 2, '¼ cup cornstarch'),
        // What is mixed into a coat held for want of a budget.
        (
          'coating',
          '0235-maple-glazed-pork-tenderloin',
          7,
          '2 tablespoons sugar',
        ),
        // A part of it is used outside the coat.
        (
          'coating',
          '0279-crispy-salt-and-pepper-shrimp',
          8,
          '5 tablespoons cornstarch',
        ),
        (
          'ambiguous_medium',
          '0674-corn-fritters',
          8,
          '¼ cup vegetable oil, plus more as needed',
        ),
        (
          'partial_pour_away',
          '0129-mahogany-chicken-thighs',
          1,
          '1 cup soy sauce',
        ),
        // The two of which the recipe counts a part on a USDA food.
        (
          'partial_pour_away',
          '0488-enchiladas-verdes',
          0,
          '4 teaspoons vegetable oil',
        ),
        (
          'ambiguous_medium',
          '0675-southern-corn-fritters',
          1,
          '1 teaspoon plus ½ cup vegetable oil',
        ),
      ]) {
        test('a held line ($hold) it cannot read waits, picked and then '
            'confirmed, never 0 g: $raw', () async {
          final id = await cookFile(file);
          final food = db.insertTypedFood('A package', '100 g', {
            ..._onlySodium(1),
            'energy': 350,
            'carbs': 76,
          });
          expect((await pick(id, position, food)).raw, raw);
          Future<void> waits(String verb) async {
            final row = rowAt(id, position);
            expect(
              (row.fdcId, row.status, row.grams, row.hold),
              (food, verb, null, hold),
            );
            expect(labelOf(id)['status'], 'partial');
          }

          await waits('overridden');
          await confirm(id, position);
          await waits('confirmed');
          // Another line's write reads the plan again; so does a compute.
          await confirm(id, 0);
          await waits('confirmed');
          await compute(id);
          await waits('confirmed');
          expect(db.nutritionReviewCounts()['no_grams'], 1);
        });
      }

      test('a skip carried by an amount edit keeps no hold, on a held line the '
          'package cannot read', () async {
        for (final (file, position, raw, edited, hold) in const [
          (
            '0114-breaded-chicken-cutlets',
            3,
            '¾ cup unbleached all-purpose flour',
            '1 cup unbleached all-purpose flour',
            'coating',
          ),
          (
            '0129-mahogany-chicken-thighs',
            1,
            '1 cup soy sauce',
            '2 cups soy sauce',
            'partial_pour_away',
          ),
        ]) {
          final id = await cookFile(file);
          final food = db.insertTypedFood('A $file', '100 g', _onlySodium(1));
          expect((await pick(id, position, food)).hold, hold);
          await skip(id, position, skipped: true);
          expect(rowAt(id, position).hold, isNull);

          // SYNTHESIZED: the line under another amount, as an edit types it.
          final read = parseIngredientLine(edited);
          final recipe = stored(id);
          await cook(
            recipe.copyWith(
              ingredients: [
                for (final group in recipe.ingredients)
                  group.copyWith(
                    items: [
                      for (final line in group.items)
                        if (line.raw == raw)
                          line.copyWith(raw: edited, amounts: read.amounts)
                        else
                          line,
                    ],
                  ),
              ],
            ),
          );
          final row = rowAt(id, position);
          expect(
            (row.raw, row.fdcId, row.status, row.hold),
            (edited, food, 'skipped', null),
          );
        }
      });

      test('…and one it can read is the 0 g the person confirmed, also after '
          "another line's write", () async {
        final id = await cookFile('0235-maple-glazed-pork-tenderloin');
        final food = db.insertTypedFood('Sugar', '1 Tbsp (12 g)', {
          'energy': 390,
          'carbs': 100,
        });
        await pick(id, 7, food);
        await confirm(id, 7);
        await confirm(id, 0);
        final row = rowAt(id, 7);
        expect(
          (row.fdcId, row.status, row.grams, row.hold),
          (food, 'confirmed', 0, null),
        );
      });

      test('a held line of which the steps use a part: the part, where the '
          'package reads the line', () async {
        final id = await cookFile('0129-indoor-pulled-chicken');
        final food = db.insertTypedFood(
          'Liquid smoke',
          '1 Tbsp (14 g)',
          _onlySodium(1),
        );
        // The "remaining 1 teaspoon".
        final row = await pick(id, 3, food);
        expect(row.raw, '1 tablespoon liquid smoke, divided');
        for (final verb in ['pick', 'confirm']) {
          if (verb == 'confirm') await confirm(id, 3);
          final row = rowAt(id, 3);
          expect(
            (row.fdcId, row.grams, row.gramSource, row.hold),
            (food, 4.67, 'discarded', null),
            reason: verb,
          );
        }
      });

      test('what a recipe throws away whole is 0 g on a typed food too: salt '
          'for the pasta water, picked or confirmed, and the beer left in the '
          'can', () async {
        final salt = db.insertTypedFood(
          'Sea salt',
          '¼ tsp (1.2 g)',
          _onlySodium(390),
        );
        final fries = await cookFile('0318-thick-cut-sweet-potato-fries');
        expect(rowAt(fries, 1).raw, 'Kosher salt');
        var row = await pick(fries, 1, salt);
        expect((row.fdcId, row.grams, row.gramSource), (salt, 0, 'discarded'));

        final salad = await cookFile('0058-cool-and-creamy-macaroni-salad');
        expect(rowAt(salad, 0).raw, 'Table salt');
        await pick(salad, 0, salt);
        row = await confirm(salad, 0);
        expect((row.fdcId, row.grams), (salt, 0));

        final chicken = await cookFile('0640-grill-roasted-beer-can-chicken');
        expect(rowAt(chicken, 0).raw, '1 (12-ounce) can beer');
        final beer = db.insertTypedFood('A beer', '100 g', _onlySodium(1));
        row = await pick(chicken, 0, beer);
        expect((row.fdcId, row.grams, row.gramSource), (beer, 0, 'discarded'));
      });

      test('a "(recipe follows)" count it cannot read waits on the typed food, '
          'never the 0 g sub-recipe; a skip and an un-skip give back the '
          "line's own match", () async {
        final id = await cookFile('1192-gado-gado');
        final own = db
            .ingredientMatchesFor(id)
            .singleWhere(
              (r) => r.raw.startsWith('4 Easy-Peel Hard-Cooked Eggs'),
            );
        final at = own.position;
        final label = jsonEncode(labelOf(id)['per_serving']);
        final food = db.insertTypedFood('Peeled eggs', '100 g', _onlySodium(1));
        final row = await pick(id, at, food);
        expect(
          (row.fdcId, row.description, row.grams, row.hold),
          (food, 'Peeled eggs', null, null),
        );
        expect(labelOf(id)['status'], 'partial');

        await skip(id, at, skipped: true);
        await skip(id, at, skipped: false);
        expect((rowAt(id, at).fdcId, rowAt(id, at).grams), (own.fdcId, 200));
        expect(jsonEncode(labelOf(id)['per_serving']), label);
      });
    },
  );

  group(
    'a rule that reads a food by its name or id (corpus)',
    skip: skipIfNoCorpus,
    () {
      test('a typed name that reads as a dried herb: no USDA suffix on a fresh '
          "herb's line", () async {
        final id = await cookFile('0103-cuban-style-black-beans-and-rice');
        expect(await basisOf(id, 12), contains('dried herb record'));
        await weighs(
          id,
          12,
          '1 tablespoon minced fresh oregano leaves',
          'Spices, oregano, dried',
          '1 Tbsp (2 g)',
          2,
          '1 tablespoon = 1 serving of 1 Tbsp (2 g)',
        );
      });

      test("a typed name that reads as bone marrow: the bones' line counts its "
          'printed weight', () async {
        final id = await cookFile('0092-simple-pot-au-feu');
        expect(rowAt(id, 2).grams, isNull, reason: "on USDA's marrow record");
        await weighs(
          id,
          2,
          '1½ pounds marrow bones',
          'Beef, bone marrow, raw',
          '1 Tbsp (14 g)',
          680.388,
          'from 1 1/2 pound',
          source: 'weight',
        );
      });

      test(
        'and a line it cannot weigh prints no words about the marrow',
        () async {
          final recipe = loadCorpusRecipe('0092-simple-pot-au-feu.yaml');
          // SYNTHESIZED: the library prints marrow bones by weight alone.
          const line = IngredientLine(
            raw: '2 marrow bones',
            item: 'marrow bones',
            amounts: [Amount(quantity: '2', measure: Measure.count)],
          );
          final id = await cook(
            recipe.copyWith(
              ingredients: const [
                IngredientGroup(items: [line]),
              ],
            ),
          );
          expect(await basisOf(id, 0), contains('not the marrow eaten'));
          final food = db.insertTypedFood(
            'Beef, bone marrow, raw',
            '1 Tbsp (14 g)',
            _onlySodium(1),
          );
          expect((await pick(id, 0, food)).grams, isNull);
          expect(await basisOf(id, 0), isNull);
        },
      );

      test(
        'a typed name that reads as a lean-only cut: the line a decision '
        "reaches stays on the person's food, whenever it got that name",
        () async {
          final id = await cookFile('0249-roast-fresh-ham');
          final before = rowAt(id, 0);
          expect(before.fdcId, 168226, reason: "USDA's lean-and-fat sibling");
          final food = db.insertTypedFood('Fresh ham', '4 oz (112 g)', const {
            'energy': 240,
          });
          db.putDecision(
            itemKey: before.itemKey!,
            item: before.itemKey!,
            fdcId: food,
            description: 'Fresh ham',
            dataType: typedFoodDataType,
            decidedBy: null,
          );
          await compute(id);
          expect((rowAt(id, 0).fdcId, rowAt(id, 0).status), (food, 'auto'));
          expect(rowAt(id, 0).gramSource, 'weight');

          db.updateTypedFood(
            food,
            'Pork, fresh, leg (ham), shank half, separable lean only, raw',
            '4 oz (112 g)',
            const {'energy': 240},
          );
          await compute(id);
          expect(rowAt(id, 0).fdcId, food);
          expect(await basisOf(id, 0), isNot(contains('refuse')));
        },
      );
    },
  );

  group(
    'what a typed food is, read off its line or its plain name (corpus)',
    skip: skipIfNoCorpus,
    () {
      test(
        'a salt with no USDA name is weighed by the amounts the steps '
        'print, on the line it is typed on and where the decision goes',
        () async {
          final id = await cookFile('0279-crispy-salt-and-pepper-shrimp');
          expect(rowAt(id, 2).raw, 'Kosher salt');
          final food = db.insertTypedFood(
            'Diamond Crystal kosher salt',
            '¼ tsp (0.7 g)',
            _onlySodium(280),
          );
          // 1½ teaspoons in the steps.
          expect((await pick(id, 2, food)).grams, closeTo(4.2, 1e-9));
          expect(await basisOf(id, 2), startsWith('from step'));
          // A line of salt alone says what the steps measure, whatever a
          // person calls the food (docs/API.md, the PUT's `typed_food`, W2).
          final unnamed = db.insertTypedFood(
            'Ground pepper',
            '¼ tsp (0.6 g)',
            _onlySodium(0),
          );
          expect((await pick(id, 2, unnamed)).grams, closeTo(3.6, 1e-9));
          await pick(id, 2, food);

          final other = await cookFile(
            '0117-nut-crusted-chicken-breasts-with-lemon-and-thyme',
          );
          final row = rowAt(other, 1);
          expect(
            (row.raw, row.fdcId, row.status),
            ('Kosher salt', food, 'auto'),
          );
          expect(row.grams, greaterThan(0));
          expect(labelOf(other)['typed_figures'], isTrue);
        },
      );

      test('a salt whose name lacks the word takes the amounts of a line of '
          'salt alone; on "Salt and pepper" they are the salt\'s', () async {
        final stew = await cookFile('0007-tuscan-style-beef-stew');
        expect(rowAt(stew, 1).raw, 'Salt');
        final coarse = db.insertTypedFood(
          'Morton Coarse',
          '¼ tsp (1.2 g)',
          _onlySodium(480),
        );
        expect((await pick(stew, 1, coarse)).grams, closeTo(7.2, 1e-9));
        expect(labelOf(stew)['status'], 'complete');

        final balls = await cookFile('0000-italian-style-turkey-meatballs');
        expect(rowAt(balls, 6).raw, 'Salt and pepper');
        final pepper = db.insertTypedFood(
          'Black pepper blend',
          '¼ tsp (0.6 g)',
          _onlySodium(0),
        );
        expect((await pick(balls, 6, pepper)).grams, isNull);
        expect((await pick(balls, 6, coarse)).grams, isNull);
        expect(labelOf(balls)['status'], 'partial');

        // The "and" of what the salt is for names no second food.
        final pasta = await cookFile(
          '1132-orecchiette-with-broccoli-rabe-and-sausage',
        );
        expect(
          rowAt(pasta, 5).raw,
          'Table salt for cooking broccoli rabe and pasta',
        );
        expect((await pick(pasta, 5, coarse)).grams, greaterThan(0));
        expect(labelOf(pasta)['status'], 'complete');
      });

      test(
        "a coat's crumbs are crumbs, whatever a person calls them; with no "
        "carbohydrate typed they share by the line's own USDA match",
        () async {
          final id = await cookFile('0416-lighter-chicken-parmesan');
          expect(rowAt(id, 0).raw, startsWith('1½ cups panko'));
          final flour = db
              .ingredientMatchesFor(id)
              .singleWhere((r) => r.raw.contains('flour'));
          expect(flour.grams, 30.93);
          final figures = {..._onlySodium(50), 'energy': 110.0, 'carbs': 24.0};
          for (final name in ['Gluten-free panko', 'Bread, crumbs, panko']) {
            final food = db.insertTypedFood(name, '½ cup (30 g)', figures);
            expect((await pick(id, 0, food)).grams, 53.24, reason: name);
            expect(rowAt(id, flour.position).grams, 30.93, reason: name);
          }
          final unknown = db.insertTypedFood(
            'Gluten-free panko, plain',
            '½ cup (30 g)',
            {...figures}..remove('carbs'),
          );
          final row = await pick(id, 0, unknown);
          expect((row.grams, row.hold), (57.75, null));
          // SYNTHESIZED: a USDA record that lists no carbohydrate, put on the
          // crumbs, is a part of 0 as ever.
          final usda = await pick(id, 0, 746775);
          expect(usda.description, 'Salt, table, iodized');
          expect((usda.grams, usda.hold), (34.09, null));
        },
      );

      test('…also where the line has no USDA match of its own; there, with no '
          'carbohydrate typed, they stay held', () async {
        final id = await cookFile('0416-lighter-chicken-parmesan');
        final figures = {..._onlySodium(50), 'energy': 110.0, 'carbs': 24.0};
        // SYNTHESIZED: the crumbs' recorded answer kept as no hits.
        db.fdcSearchCachePut('bread crumbs', '[]');
        expect(
          rankedCachedForTest(db, nutritionLines(stored(id)).first),
          isEmpty,
        );
        for (final name in ['Gluten-free panko', 'Bread, crumbs, panko']) {
          final food = db.insertTypedFood(name, '½ cup (30 g)', figures);
          final row = await pick(id, 0, food);
          expect((row.grams, row.hold), (53.24, null), reason: name);
        }
        final unknown = db.insertTypedFood(
          'Gluten-free panko, plain',
          '½ cup (30 g)',
          {...figures}..remove('carbs'),
        );
        final row = await pick(id, 0, unknown);
        expect((row.grams, row.hold), (null, 'coating'));
        expect(labelOf(id)['status'], 'partial');
      });

      for (final (file, position, raw, serving) in const [
        (
          '0117-nut-crusted-chicken-breasts-with-lemon-and-thyme',
          5,
          '1 cup panko bread crumbs',
          '½ cup (30 g)',
        ),
        (
          '0118-stuffed-chicken-cutlets-with-ham-and-cheddar',
          13,
          '4 slices high-quality white sandwich bread',
          '1 slice (43 g)',
        ),
      ]) {
        test('$raw in a coat: the coat shares alike whatever a person calls '
            'them', () async {
          final id = await cookFile(file);
          final figures = {..._onlySodium(50), 'energy': 110.0, 'carbs': 24.0};
          final read = [
            for (final name in ['Gluten-free loaf', 'Bread, gluten-free'])
              [
                (await pick(
                  id,
                  position,
                  db.insertTypedFood(name, serving, figures),
                )).raw,
                for (final row in db.ingredientMatchesFor(id))
                  '${row.position} ${row.grams} ${row.hold}',
              ],
          ];
          expect(read.first.first, startsWith(raw));
          expect(rowAt(id, position).grams, isNotNull);
          expect(read.first, read.last);
        });
      }

      test("grams typed on the coat's cheese are the cheese's alone, whatever "
          'a person calls it', () async {
        final id = await cookFile('0416-lighter-chicken-parmesan');
        expect(rowAt(id, 2).raw, startsWith('1 ounce Parmesan cheese, grated'));
        final crumbs = rowAt(id, 0).grams;
        final food = db.insertTypedFood('Parmigiano-Reggiano', '¼ cup (25 g)', {
          ..._onlySodium(300),
          'carbs': 1,
        });
        expect((await pick(id, 2, food, grams: 1)).grams, 1);
        expect(rowAt(id, 0).grams, crumbs);
      });

      test('nuts in the coat are nuts, whatever a person calls them', () async {
        final id = await cookFile(
          '0117-nut-crusted-chicken-breasts-with-lemon-and-thyme',
        );
        expect(rowAt(id, 2).raw, '1 cup almonds, chopped coarse');
        final figures = {..._onlySodium(0), 'energy': 160.0, 'carbs': 6.0};
        final read = [
          for (final name in ['Blue almonds', 'Nuts, almonds, blue'])
            (
              (await pick(
                id,
                2,
                db.insertTypedFood(name, '¼ cup (28 g)', figures),
              )).grams,
              await basisOf(id, 2),
            ),
        ];
        expect(read.first, read.last);
        expect(read.first.$2, contains('the coat on the food'));
      });

      test('a crust of cheese counts whole, whatever a person calls it, its '
          'carbohydrate known or not', () async {
        final id = await cookFile('0419-parmesan-crusted-chicken-cutlets');
        expect(rowAt(id, 3).raw, startsWith('¼ cup grated Parmesan cheese'));
        final food = db.insertTypedFood('Parmigiano-Reggiano', '¼ cup (25 g)', {
          'energy': 100,
        });
        // ¼ cup and the 6 ounces.
        expect((await pick(id, 3, food)).grams, closeTo(195.1, 0.05));
        expect(await basisOf(id, 3), contains('cheese'));
      });

      test('a line counted at its kept share says so', () async {
        final id = await cookFile('0616-barbecued-baby-back-ribs');
        expect(rowAt(id, 3).raw, '1 tablespoon plus ½ teaspoon paprika');
        final food = db.insertTypedFood(
          'Smoked paprika',
          '¼ tsp (0.6 g)',
          _onlySodium(1),
        );
        expect((await pick(id, 3, food)).grams, closeTo(4.2, 1e-6));
        final said = await basisOf(id, 3);
        expect(
          said,
          allOf(
            contains('= 14 servings of ¼ tsp (0.6 g)'),
            contains('approximate (counted at 6 of 12 teaspoons'),
          ),
        );
      });
    },
  );

  // docs/API.md, the PUT's `typed_food`: "It is cooked as the line's own USDA
  // match is". A package with that match's own figures must leave the label
  // where it was, under whatever name a person gives it.
  group(
    "cooked as the line's own USDA match is (corpus)",
    skip: skipIfNoCorpus,
    () {
      double kcal(String id) => lineOf(id, 'energy')['amount']! as double;

      /// Every other line's grams and hold.
      List<String> others(String id, int position) => [
        for (final row in db.ingredientMatchesFor(id))
          if (row.position != position)
            '${row.position} ${row.grams} ${row.hold}',
      ];

      /// A package of the figures line [position] counts on USDA's record.
      int package(String id, int position, String name, String serving) {
        final usda = knownFood(
          db,
          rowAt(id, position).fdcId!,
        )!.nutrientsPer100g;
        final share = servingGrams(parsePackageServing(serving)!) / 100;
        return db.insertTypedFood(name, serving, {
          for (final def in nutrientDefs)
            if (def.key == 'energy' || labelLineKeys.contains(def.key))
              if (def.fdcNumbers.map((n) => usda[n]).nonNulls.firstOrNull
                  case final value?)
                def.key: max(value, 0) * share,
        });
      }

      Future<Object?> flagOf(String id, int position) async =>
          ((await itemAt(id, position))['match']! as Map)['flag'];

      for (final (what, file, position, raw, name, serving) in const [
        (
          'the meat a coat, its dip and the browning oil are sized on',
          '0118-stuffed-chicken-cutlets-with-ham-and-cheddar',
          8,
          '4 (5- to 6-ounce) boneless, skinless chicken breasts',
          'Boneless skinless chicken breasts',
          '4 oz (112 g)',
        ),
        (
          'the meat a frying oil is sized on',
          '0536-crispy-orange-beef',
          0,
          '1½ pounds beef flap meat',
          'Flap meat',
          '4 oz (112 g)',
        ),
        (
          'the food tossed with its own coat',
          '0279-crispy-salt-and-pepper-shrimp',
          0,
          '1½ pounds shell-on shrimp',
          'Wild Gulf shrimp',
          '4 oz (112 g)',
        ),
        (
          'a wine that is simmered',
          '0426-beef-braised-in-barolo',
          10,
          '1 (750-milliliter) bottle Barolo wine',
          'Dry red wine',
          '5 fl oz (147 g)',
        ),
        (
          'a cut whose fat the steps skim',
          '0091-home-corned-beef-with-vegetables',
          0,
          '1 (4½- to 5-pound) beef brisket, flat cut',
          'Brisket',
          '4 oz (112 g)',
        ),
        (
          'a cut whose record leaves less than 9 Calories a gram of fat',
          '0223-onion-braised-beef-brisket',
          0,
          '1 (4- to 5-pound) beef brisket, preferably flat cut',
          'Brisket',
          '4 oz (112 g)',
        ),
      ]) {
        test('$what: the label and every other line stay — $raw', () async {
          final id = await cookFile(file);
          final before = (
            kcal(id),
            others(id, position),
            labelOf(id)['status'],
          );
          final row = await pick(
            id,
            position,
            package(id, position, name, serving),
          );
          expect(row.raw, startsWith(raw));
          void same(String when) {
            // The wine's grams are its package's: 750 ml on "5 fl oz (147 g)".
            expect(kcal(id), closeTo(before.$1, 0.2), reason: when);
            expect(others(id, position), before.$2, reason: when);
            expect(labelOf(id)['status'], before.$3, reason: when);
            expect(rowAt(id, position).hold, isNull, reason: when);
          }

          same('picked');
          await confirm(id, position);
          same('confirmed');
          await compute(id);
          same('computed');
        });
      }

      for (final (what, file, position, raw) in const [
        (
          'coat',
          '0114-breaded-chicken-cutlets',
          3,
          '¾ cup unbleached all-purpose flour',
        ),
        (
          'coat',
          '0122-chicken-kiev',
          7,
          '4 slices high-quality white sandwich bread, torn into quarters',
        ),
        (
          'dip',
          '0115-chicken-katsu-crispy-pan-fried-chicken-cutlets',
          1,
          '2 large eggs',
        ),
        (
          'frying fat',
          '0317-easier-french-fries',
          2,
          '¼ cup bacon fat, strained (optional)',
        ),
      ]) {
        test("a $what's line a package cannot read keeps its place: waiting, "
            'weighed by hand or skipped, the other lines are what they are '
            "beside USDA's food — $raw", () async {
          final id = await cookFile(file);
          final usda = rowAt(id, position);
          expect(usda.raw, raw);
          final beside = others(id, position);
          await put(id, position, {'grams': 40});
          final weighed = others(id, position);
          await pick(id, position, usda.fdcId!);
          await skip(id, position, skipped: true);
          final skipped = others(id, position);
          await pick(id, position, usda.fdcId!);
          expect(others(id, position), beside);

          final food = package(id, position, 'A package', '100 g');
          await pick(id, position, food);
          for (final again in [
            () => confirm(id, position),
            () => compute(id),
          ]) {
            expect(rowAt(id, position).grams, isNull);
            expect(labelOf(id)['status'], 'partial');
            expect(others(id, position), beside);
            await again();
          }
          await put(id, position, {'grams': 40});
          expect(others(id, position), weighed);
          await compute(id);
          expect(others(id, position), weighed);
          expect(labelOf(id)['status'], 'complete');
          await pick(id, position, food);
          await skip(id, position, skipped: true);
          expect(others(id, position), skipped);
          await compute(id);
          expect(others(id, position), skipped);
        });
      }

      test('a frying fat skipped while it waited, its serving corrected '
          "since: the other lines are what they are beside USDA's food "
          'skipped', () async {
        final id = await cookFile('0317-easier-french-fries');
        final usda = rowAt(id, 2);
        expect(usda.raw, '¼ cup bacon fat, strained (optional)');
        await skip(id, 2, skipped: true);
        final skipped = others(id, 2);
        await pick(id, 2, usda.fdcId!);

        final food = package(id, 2, 'A package', '100 g');
        expect((await pick(id, 2, food)).grams, isNull);
        await skip(id, 2, skipped: true);
        final row = db.typedFoods().singleWhere((f) => f.id == food);
        db.updateTypedFood(food, row.name, '¼ cup (51.6 g)', row.figures);
        await compute(id);
        expect(rowAt(id, 2).status, 'skipped');
        expect(others(id, 2), skipped);
      });

      test('the note names the food the coat is sized on as USDA does, and a '
          "Confirm of the coat's flour, or a skip of the meat, keeps its "
          'share', () async {
        final id = await cookFile(
          '0118-stuffed-chicken-cutlets-with-ham-and-cheddar',
        );
        final flour = db
            .ingredientMatchesFor(id)
            .singleWhere((r) => r.raw.contains('flour'));
        final said = await basisOf(id, flour.position);
        await pick(id, 8, package(id, 8, 'Cutlets', '4 oz (112 g)'));
        expect(await basisOf(id, flour.position), said);
        await confirm(id, flour.position);
        expect(rowAt(id, flour.position).grams, flour.grams);
        await skip(id, 8, skipped: true);
        expect(rowAt(id, flour.position).grams, flour.grams);
      });

      test(
        "the coat plan's key reads the meat's grams on a typed food too",
        () async {
          final id = await cookFile('0114-breaded-chicken-cutlets');
          final meat = db
              .ingredientMatchesFor(id)
              .singleWhere((r) => r.description!.startsWith('Chicken,'));
          final at = meat.position;
          await pick(id, at, package(id, at, 'Cutlets', '4 oz (112 g)'));
          final rows = db.ingredientMatchesFor(id);
          expect(
            m52KeyOf(stored(id), rows, db: db),
            isNot(
              m52KeyOf(stored(id), db: db, [
                for (final r in rows)
                  r.copyWith(grams: r.position == at ? r.grams! / 2 : null),
              ]),
            ),
          );
        },
      );

      test(
        'a wine typed with Calories alone loses its alcohol, and its row says '
        "so in USDA's words",
        () async {
          final id = await cookFile('0426-beef-braised-in-barolo');
          final before = kcal(id);
          final said = await flagOf(id, 10);
          expect(said, contains('USDA retention: alcohol cooked'));
          final wine = db.insertTypedFood('Dry red wine', '5 fl oz (147 g)', {
            'energy': 125,
          });
          await pick(id, 10, wine);
          expect(kcal(id), closeTo(before, 0.2));
          expect(await flagOf(id, 10), said);
        },
      );

      test(
        'a line with no USDA match of its own, or a doubtful one, is cooked by '
        'no rule; the answer in the cache is read at once',
        () async {
          // SYNTHESIZED: the recorded answer for the Barolo served as no hits.
          provider.noHits = {'chianti'};
          final id = await cookFile('0426-beef-braised-in-barolo');
          expect(rowAt(id, 10).fdcId, isNull);
          final wine = db.insertTypedFood('Dry red wine', '5 fl oz (147 g)', {
            'energy': 125,
          });
          await pick(id, 10, wine);
          final recipe = stored(id);
          final line = nutritionLines(recipe)[10];
          String? flag() => compositeFlagOf(
            db,
            recipe,
            line,
            rowAt(id, 10),
            ResolverMemo(db),
          );
          expect(flag(), isNull);
          final whole = kcal(id);

          provider.noHits = {};
          await candidatesForLine(
            db,
            provider,
            line,
            recipe: recipe,
            fresh: true,
          );
          // The same recipe object: nothing read before the answer is kept.
          expect(flag(), contains('USDA retention: alcohol cooked'));
          await compute(id);
          expect(kcal(id), lessThan(whole - 50));

          // SYNTHESIZED: the wine's record under words that leave it in doubt.
          final hits = jsonDecode(db.fdcSearchCacheGet('chianti')!) as List;
          db.fdcSearchCachePut(
            'chianti',
            jsonEncode([
              for (final hit in hits.cast<Map<String, dynamic>>())
                if (hit['fdc_id'] == 2710688)
                  {...hit, 'description': 'Grape drink, fermented, red'},
            ]),
          );
          expect(rankedCachedForTest(db, line), hasLength(1));
          expect(flag(), isNull);
        },
      );

      test("a braised cut typed with Calories alone loses the skimmed fat's "
          'Calories, and no fat is written for it, not even 0', () async {
        // SYNTHESIZED: 0091 cut to its brisket, so no other line gives fat.
        final recipe = loadCorpusRecipe(
          '0091-home-corned-beef-with-vegetables.yaml',
        );
        final id = await cook(
          recipe.copyWith(
            ingredients: [
              IngredientGroup(items: [recipe.ingredients.first.items.first]),
            ],
          ),
        );
        expect(rowAt(id, 0).raw, startsWith('1 (4½- to 5-pound) beef brisket'));
        final before = kcal(id);
        expect(batchTotalsOf(db.nutritionFor(id)!).keys, contains('fat'));
        final usda = knownFood(db, rowAt(id, 0).fdcId!)!;
        final food = db.insertTypedFood('Brisket', '4 oz (112 g)', {
          'energy': kcalPer100g(usda) * 1.12,
        });
        await pick(id, 0, food);
        expect(kcal(id), closeTo(before, 0.02));
        expect(batchTotalsOf(db.nutritionFor(id)!).keys, ['energy']);
        // A lean cut loses its own fat's Calories: never less than its protein
        // and the fat left hold.
        final lean = db.insertTypedFood('Lean brisket', '4 oz (112 g)', {
          'energy': 170,
          'fat': 8,
          'protein': 24,
        });
        await pick(id, 0, lean);
        final batch = batchTotalsOf(db.nutritionFor(id)!);
        final held = 4 * batch['protein']! + 9 * batch['fat']!;
        expect(batch['energy'], closeTo(held, held * 0.02));
        expect(batch['energy'], greaterThan(held));
        // Calories its protein alone would fill leave no fat to lose.
        final poor = db.insertTypedFood('Brisket cap', '4 oz (112 g)', {
          'energy': 67,
        });
        final grams = (await pick(id, 0, poor)).grams!;
        expect(
          batchTotalsOf(db.nutritionFor(id)!)['energy'],
          closeTo(67 / 112 * grams, 0.02),
        );
      });

      for (final (file, position, raw, kept) in const [
        ('0421-chicken-saltimbocca', 5, '4 tablespoons olive oil', 23.14),
        // USDA's record of this oil prints its fat as number 298 alone.
        (
          '1208-albondigas-en-chipotle',
          2,
          '2 tablespoons extra-virgin olive oil',
          5.52,
        ),
      ]) {
        test(
          'an oil whose Total Fat box is empty is not an oil of no fat: the '
          'pan keeps what it keeps of the match; a typed 0 is zero — $file',
          () async {
            // SYNTHESIZED: 1208's "oregano or dried", another line, answered
            // as no hits (no fixture records it).
            provider.pending = {'oregano or dried'};
            final id = await cookFile(file);
            final before = kcal(id);
            final blank = db.insertTypedFood('Olive oil', '1 Tbsp (14 g)', {
              'energy': 120,
            });
            final row = await pick(id, position, blank);
            expect((row.raw, row.grams), (raw, kept));
            expect(kcal(id), closeTo(before, before * 0.01));
            final none = db.insertTypedFood('No fat', '1 Tbsp (14 g)', {
              'energy': 120,
              'fat': 0,
            });
            final whole = (await pick(id, position, none)).grams!;
            expect(whole, greaterThan(27));
          },
        );
      }

      test("a coat's flour with no carbohydrate typed takes the match's, where "
          'its decision reaches: grams, not held', () async {
        final id = await cookFile('0114-breaded-chicken-cutlets');
        final own = rowAt(id, 3);
        expect(own.raw, '¾ cup unbleached all-purpose flour');
        final flour = db.insertTypedFood('Flour', '¼ cup (31 g)', {
          'energy': 110,
        });
        db.putDecision(
          itemKey: own.itemKey!,
          item: own.itemKey!,
          fdcId: flour,
          description: 'Flour',
          dataType: typedFoodDataType,
          decidedBy: null,
        );
        await compute(id);
        final row = rowAt(id, 3);
        expect((row.fdcId, row.status, row.hold), (flour, 'auto', null));
        expect(row.grams, 24.56);
      });

      test(
        'a potato kept by a printed cooked weight counts that weight when no '
        'carbohydrate is typed, never the whole raw line',
        () async {
          final id = await cookFile('0790-potato-burger-buns');
          expect(rowAt(id, 0).raw, startsWith('1 pound russet potatoes'));
          final blank = db.insertTypedFood('Potatoes', '1 potato (148 g)', {
            'energy': 110,
          });
          final row = await pick(id, 0, blank);
          expect(row.grams, closeTo(226.796, 0.01));
          // Typed, it converts as USDA's does; a typed 0 converts nothing.
          final known = db.insertTypedFood('Russets', '1 potato (148 g)', {
            'energy': 110,
            'carbs': 26,
          });
          expect((await pick(id, 0, known)).grams, closeTo(260.6, 5));
          final zero = db.insertTypedFood('None', '1 potato (148 g)', {
            'energy': 110,
            'carbs': 0,
          });
          expect((await pick(id, 0, zero)).grams, closeTo(453.592, 0.01));
        },
      );
    },
  );

  group('shellfish bought in the shell (corpus)', skip: skipIfNoCorpus, () {
    const mussels = '0294-oven-steamed-mussels';

    /// A typed food there: no grams, no hold (whose words are USDA's), no
    /// note, nothing of it in the label.
    Future<void> waits(String id, int position, int food) async {
      final row = rowAt(id, position);
      expect(
        (row.fdcId, row.grams, row.gramSource, row.hold),
        (food, null, null, null),
      );
      expect(await basisOf(id, position), isNull);
      expect(labelOf(id)['status'], 'partial');
      expect(labelOf(id).containsKey('typed_figures'), isFalse);
    }

    test("a person's own pick waits for the edible grams, and counts them "
        'when typed', () async {
      provider.pending = pendingSearches;
      final id = await cookFile(mussels);
      expect(rowAt(id, 6).raw, '4 pounds mussels, scrubbed and debearded');
      final food = db.insertTypedFood(
        'Mussels',
        '4 oz (112 g)',
        _onlySodium(320),
      );
      await pick(id, 6, food);
      await waits(id, 6, food);
      await compute(id);
      await waits(id, 6, food);
      await pick(id, 6, food, grams: 500);
      expect(rowAt(id, 6).grams, 500);
      expect(labelOf(id)['typed_figures'], isTrue);
    });

    test('a line the decision reaches waits too, when it has no match of its '
        'own that weighs it', () async {
      // SYNTHESIZED: USDA's recorded answer for mussels served as no hits.
      provider.noHits = {'mussels'};
      final id = await cookFile(mussels);
      final own = rowAt(id, 6);
      expect(own.grams, isNull);
      final food = db.insertTypedFood(
        'Mussels',
        '4 oz (112 g)',
        _onlySodium(320),
      );
      db.putDecision(
        itemKey: own.itemKey!,
        item: own.itemKey!,
        fdcId: food,
        description: 'Mussels',
        dataType: typedFoodDataType,
        decidedBy: null,
      );
      await compute(id);
      expect(rowAt(id, 6).status, 'auto');
      await waits(id, 6, food);
    });

    test('one that has keeps its USDA match, and "apply to the others" does '
        'not take it', () async {
      provider.pending = pendingSearches;
      final other = await cookFile('0108-cioppino');
      final own = rowAt(other, 11);
      expect(
        (own.raw, own.fdcId, own.grams),
        ('1 pound littleneck clams, scrubbed', 174214, 68),
      );
      final id = await cookFile('0106-paella-on-the-grill');
      final food = db.insertTypedFood(
        'Littleneck clams',
        '4 oz (112 g)',
        _onlySodium(320),
      );
      final recipe = stored(id);
      await applyMatchOverride(db, provider, recipe, 14, {
        'raw': nutritionLines(recipe)[14].raw,
        'fdc_id': food,
        'apply_to_all': true,
      });
      await waits(id, 14, food);
      expect((rowAt(other, 11).fdcId, rowAt(other, 11).grams), (174214, 68));
      await compute(other);
      expect((rowAt(other, 11).fdcId, rowAt(other, 11).grams), (174214, 68));
    });

    test('a dish eaten shell and all counts its shrimp', () async {
      final id = await cookFile('0279-crispy-salt-and-pepper-shrimp');
      await weighs(
        id,
        0,
        '1½ pounds shell-on shrimp',
        'Wild Gulf shrimp',
        '4 oz (112 g)',
        680.388,
        'from 1 1/2 pound',
        source: 'weight',
      );
    });

    test('a line that names a second food keeps that hold', () {
      // SYNTHESIZED: no library line buys shellfish with a second food.
      const raw = '1 pound mussels, scrubbed, plus 1 cup white wine';
      final read = parseIngredientLine(raw);
      final line = IngredientLine(
        raw: raw,
        item: read.item,
        prep: read.prep,
        amounts: read.amounts,
      );
      final food = draftFood(
        typedFoodIdBase,
        'Mussels',
        parsePackageServing('4 oz (112 g)')!,
        const {'energy': 90},
      );
      final outcome = engineOutcome(
        loadCorpusRecipe('$mussels.yaml'),
        line,
        food,
        lineGrams(db, line, food),
      );
      expect((outcome.grams, outcome.hold), (null, 'second_food'));
    });
  });

  // 0601, whose three glazes are its own sections; no corpus needed.
  group('the label of a recipe and of its sections', () {
    /// Line 3 ("1 recipe glaze (recipes follow)") made with [section].
    Future<void> glazedWith(String section) async {
      final recipe = stored(_pork);
      await applyMatchOverride(db, provider, recipe, 3, {
        'raw': nutritionLines(recipe)[3].raw,
        'child': recipe.slug,
        'section': section,
      });
    }

    test(
      "a food typed on a glaze's line: 15 g, and both labels say so",
      () async {
        await cook(_porkRecipe());
        await glazedWith('Satay Glaze');
        expect(labelOf(_satay).containsKey('typed_figures'), isFalse);
        expect(labelOf(_pork).containsKey('typed_figures'), isFalse);
        final sodium = lineOf(_pork, 'sodium')['amount']! as double;

        final food = db.insertTypedFood(
          'Red curry paste',
          '1 Tbsp (15 g)',
          _onlySodium(600),
        );
        final row = await pick(_satay, 1, food);
        expect(row.raw, '1 tablespoon red curry paste');
        expect((row.grams, row.gramSource), (15, 'package'));
        expect(
          await basisOf(_satay, 1),
          '1 tablespoon = 1 serving of 1 Tbsp (15 g)',
        );
        expect(labelOf(_satay)['typed_figures'], isTrue);
        expect(labelOf(_satay)['status'], 'complete');
        // The parent was read again in the same request.
        expect(labelOf(_pork)['typed_figures'], isTrue);
        expect(lineOf(_pork, 'sodium')['amount'], greaterThan(sodium));

        // Made with the glaze that holds no typed food, it no longer says so.
        await glazedWith('Miso Glaze');
        expect(labelOf(_pork).containsKey('typed_figures'), isFalse);
      },
    );

    test(
      '½ cup of a sauce goes by its package, not by the density of its '
      'name; an empty box is a number not read, a typed 0 is one read',
      () async {
        await cook(_porkRecipe());
        expect(rowAt(_hoisin, 4).raw, '½ cup hoisin sauce');
        final figures = _onlySodium(0)..['energy'] = 70;
        final blank = db.insertTypedFood(
          'Hoisin sauce',
          '2 Tbsp (32 g)',
          {...figures}..remove('sodium'),
        );
        final row = await pick(_hoisin, 4, blank);
        expect((row.grams, row.gramSource), (128, 'package'));
        expect(
          await basisOf(_hoisin, 4),
          '1/2 cup = 4 servings of 2 Tbsp (32 g)',
        );
        expect(lineOf(_hoisin, 'sodium')['unread_share'], greaterThan(0.25));

        final zero = db.insertTypedFood(
          'Hoisin sauce, no salt',
          '2 Tbsp (32 g)',
          figures,
        );
        await pick(_hoisin, 4, zero);
        expect(lineOf(_hoisin, 'sodium')['unread_share'] ?? 0, lessThan(0.01));
      },
    );

    test('a food typed or edited after a compute is seen by the next one, in '
        'the same process', () async {
      await cook(_porkRecipe());
      final food = db.insertTypedFood(
        'Red curry paste',
        '1 Tbsp (15 g)',
        _onlySodium(600),
      );
      await pick(_satay, 1, food);
      await compute(_satay);
      expect(rowAt(_satay, 1).grams, 15);
      db.updateTypedFood(
        food,
        'Red curry paste',
        '1 Tbsp (18 g)',
        _onlySodium(600),
      );
      await compute(_satay);
      expect(rowAt(_satay, 1).grams, 18);
      expect(
        await basisOf(_satay, 1),
        '1 tablespoon = 1 serving of 1 Tbsp (18 g)',
      );
    });

    test("an edit leaves a follower's stored grams without a note until the "
        'next compute: never the old grams beside the new serving', () async {
      await cook(_porkRecipe());
      final key = rowAt(_satay, 1).itemKey!;
      final food = db.insertTypedFood(
        'Red curry paste',
        '1 Tbsp (15 g)',
        _onlySodium(600),
      );
      db.putDecision(
        itemKey: key,
        item: key,
        fdcId: food,
        description: 'Red curry paste',
        dataType: typedFoodDataType,
        decidedBy: null,
      );
      await compute(_satay);
      expect((rowAt(_satay, 1).status, rowAt(_satay, 1).grams), ('auto', 15));
      expect(
        await basisOf(_satay, 1),
        '1 tablespoon = 1 serving of 1 Tbsp (15 g)',
      );
      db.updateTypedFood(
        food,
        'Red curry paste',
        '1 Tbsp (18 g)',
        _onlySodium(600),
      );
      expect(rowAt(_satay, 1).grams, 15);
      expect(await basisOf(_satay, 1), isNull);
      await compute(_satay);
      expect(rowAt(_satay, 1).grams, 18);
      expect(
        await basisOf(_satay, 1),
        '1 tablespoon = 1 serving of 1 Tbsp (18 g)',
      );
    });

    test('with no typed food the stored sums and the label are what they were '
        'before typed foods existed', () async {
      await cook(_porkRecipe());
      // Read off the tree before this step (9bb42d0), byte for byte.
      const sums = {
        _pork:
            'f07cbbe8002a28056cd3c7bbd70bcac60ae8b3007067ae55b76773a349d3c889',
        '$_pork#Miso Glaze':
            'c60e7f715709ea33a9ac66e96d054c4c004e8a26b5e85047515b33feee978828',
        _satay:
            '00fe04cda78af3dc7b9caa825b5b30d687a9fbd5366be1563e71146ecb739cf4',
        _hoisin:
            'a05dd0658c7cd9974990b2334aaf4b41f9e25431db48be573ea2ea6ec6ecd9ca',
      };
      for (final MapEntry(key: id, value: hash) in sums.entries) {
        final json = db.nutritionFor(id)!.lineSumsJson!;
        expect(sha256.convert(utf8.encode(json)).toString(), hash, reason: id);
        expect(labelOf(id).containsKey('typed_figures'), isFalse, reason: id);
      }
    });
  });

  group('the weigher', () {
    GramResolution? weigh(String line, String serving, [Amount? amount]) {
      final read = parseIngredientLine(line);
      return lineGrams(
        db,
        IngredientLine(
          raw: line,
          item: read.item,
          prep: read.prep,
          amounts: amount == null ? read.amounts : [amount],
        ),
        draftFood(
          typedFoodIdBase,
          'Example',
          parsePackageServing(serving)!,
          const {'energy': 10},
        ),
      );
    }

    // Each line is the library's, but the peanut butter cups, the one kiwi and
    // the milk in metric volumes: SYNTHESIZED, no library line counts a thing
    // named by a volume's word, nor one of a thing whose plural the key word
    // misses, nor prints a metric volume that is not a bottle's (750 ml).
    for (final (why, line, serving, grams, basis) in [
      (
        'the same unit before a volume by its milliliters: not 25.36',
        '1 (750-ml) bottle Chianti',
        '2 Tbsp (30 mL / 34 g)',
        850.0,
        '750 ml = 25 servings of 2 Tbsp (30 mL / 34 g)',
      ),
      (
        "one serving, the unit table's fifth figure aside",
        '16 tablespoons unsalted butter, cut into ½-inch pieces and chilled',
        '1 cup (227 g)',
        227.0,
        '16 tablespoon = 1 serving of 1 cup (227 g)',
      ),
      (
        'one of a thing the package counts by two',
        '1 kiwi, peeled',
        '2 kiwis (138 g)',
        69.0,
        '1 = ½ serving of 2 kiwis (138 g)',
      ),
      (
        'milliliters by the milliliters, however the print rounds a small '
            'spoon: not 1217.31',
        '1 (750-ml) bottle Chianti',
        '⅛ tsp (1 mL)',
        750.0,
        '750 ml = 750 servings of ⅛ tsp (1 mL); mL read as grams',
      ),
      (
        'milliliters by the milliliters beside a printed weight: not 730.38',
        '1 (750-ml) bottle Chianti',
        '¼ tsp (2 mL / 1.2 g)',
        450.0,
        '750 ml = 375 servings of ¼ tsp (2 mL / 1.2 g)',
      ),
      (
        'teaspoons by the teaspoons of the same serving',
        '1 teaspoon vanilla extract',
        '¼ tsp (2 mL / 1.2 g)',
        4.8,
        '1 teaspoon = 4 servings of ¼ tsp (2 mL / 1.2 g)',
      ),
      (
        'teaspoons by the teaspoons, printed after the milliliters: not 2.96',
        '1 teaspoon vanilla extract',
        '2 mL (¼ tsp / 1.2 g)',
        4.8,
        '1 teaspoon = 4 servings of 2 mL (¼ tsp / 1.2 g)',
      ),
      (
        'liters by the milliliters, printed after the cup: not 528.34',
        '0.5 L milk',
        '1 cup (250 mL)',
        500.0,
        '0.5 liter = 2 servings of 1 cup (250 mL); mL read as grams',
      ),
      (
        'deciliters by the milliliters: not 528.34',
        '5 dl milk',
        '1 cup (250 mL)',
        500.0,
        '5 deciliter = 2 servings of 1 cup (250 mL); mL read as grams',
      ),
      (
        'centiliters by the milliliters, printed after the spoon: not 135.26',
        '10 cl milk',
        '1 Tbsp (20 mL)',
        100.0,
        '10 centiliter = 5 servings of 1 Tbsp (20 mL); mL read as grams',
      ),
      (
        'liters by the milliliters beside a printed weight: not 549.48',
        '0.5 L milk',
        '1 cup (250 mL / 260 g)',
        520.0,
        '0.5 liter = 2 servings of 1 cup (250 mL / 260 g)',
      ),
      (
        'milliliters by the centiliters, printed after the cup: not 760.82',
        '750 ml milk',
        '¾ cup (18 cl / 180 g)',
        750.0,
        '750 milliliter = 4⅙ servings of ¾ cup (18 cl / 180 g)',
      ),
      (
        'liters by the liters, before the milliliters: not 500',
        '0.5 L milk',
        '1 cup (0.25 L / 245 mL)',
        490.0,
        '0.5 liter = 2 servings of 1 cup (0.25 L / 245 mL); mL read as grams',
      ),
      (
        'milliliters by the milliliters, after the liters: not 507.14',
        '500 ml milk',
        '12 fl oz (0.35 L / 355 mL)',
        500.0,
        '500 milliliter = 1.41 servings of 12 fl oz (0.35 L / 355 mL); mL '
            'read as grams',
      ),
      (
        'milliliters by the milliliters, after the liters: not 747.24',
        '750 ml milk',
        '1/2 gallon (1.9 L / 1893 mL)',
        750.0,
        '750 milliliter = 0.40 serving of 1/2 gallon (1.9 L / 1893 mL); mL '
            'read as grams',
      ),
      (
        "a bottle's ml by the centiliters, after the cup: not 760.82",
        '1 (750-ml) bottle Chianti',
        '¾ cup (18 cl / 180 g)',
        750.0,
        '750 ml = 4⅙ servings of ¾ cup (18 cl / 180 g)',
      ),
      (
        "a bottle's ml by the centiliters, after the cup: not 792.52",
        '1 (750-ml) bottle Chianti',
        '1 cup (25 cL / 250 g)',
        750.0,
        '750 ml = 3 servings of 1 cup (25 cL / 250 g)',
      ),
      (
        "a bottle's ml is the milliliter's own unit, before the liters: not "
            '747.24',
        '1 (750-ml) bottle Chianti',
        '1/2 gallon (1.9 L / 1893 mL)',
        750.0,
        '750 ml = 0.40 serving of 1/2 gallon (1.9 L / 1893 mL); mL read as '
            'grams',
      ),
      (
        'milliliters by the first of two: not 781.25',
        '750 ml milk',
        '250 mL (240 mL / 250 g)',
        750.0,
        '750 milliliter = 3 servings of 250 mL (240 mL / 250 g)',
      ),
      (
        'liters by the first metric volume, with no liters printed: not 500',
        '0.5 L milk',
        '1 cup (25 cL / 245 mL)',
        490.0,
        '0.5 liter = 2 servings of 1 cup (25 cL / 245 mL); mL read as grams',
      ),
      (
        'centiliters are no dessertspoon, 10 mL each: not 60',
        '5 cl milk',
        '12 mL (1 dessertspoon)',
        50.0,
        '5 centiliter = 4⅙ servings of 12 mL (1 dessertspoon); mL read as '
            'grams',
      ),
      (
        'centiliters by the milliliters, after the dessertspoon: not 60',
        '5 cl milk',
        '1 dessertspoon (12 mL)',
        50.0,
        '5 centiliter = 4⅙ servings of 1 dessertspoon (12 mL); mL read as '
            'grams',
      ),
      (
        'dessertspoons by the dessertspoon, after the milliliters',
        '2 dessertspoons milk',
        '12 mL (1 dessertspoon)',
        24.0,
        '2 dessertspoon = 2 servings of 12 mL (1 dessertspoon); mL read as '
            'grams',
      ),
      (
        'cups by the cup, the centiliters aside: not 236.59',
        '1 cup whole milk',
        '¾ cup (18 cl / 180 g)',
        240.0,
        '1 cup = 1⅓ servings of ¾ cup (18 cl / 180 g)',
      ),
      (
        'tablespoons by the first volume of the serving: not 8.87',
        '1 tablespoon vanilla extract',
        '¼ tsp (2 mL / 1.2 g)',
        14.4,
        '1 tablespoon = 12 servings of ¼ tsp (2 mL / 1.2 g)',
      ),
      (
        'cups by the cup of the same serving: not 473.18',
        '2 cups whole milk',
        '1 cup (250 mL)',
        500.0,
        '2 cup = 2 servings of 1 cup (250 mL); mL read as grams',
      ),
      (
        'cups by the cup, printed after the milliliters: not 473.18',
        '2 cups whole milk',
        '250 mL (1 cup)',
        500.0,
        '2 cup = 2 servings of 250 mL (1 cup); mL read as grams',
      ),
      (
        'a measure in decimals, "about" before it',
        '1 cup whole milk',
        'about 0.25 cup (62 g)',
        248.0,
        '1 cup = 4 servings of about 0.25 cup (62 g)',
      ),
      (
        'a noun with an accent, on the line and on the package',
        '2 jalapeños, stemmed, seeded, and sliced into thin rings',
        '1 jalapeño (14 g)',
        28.0,
        '2 = 2 servings of 1 jalapeño (14 g)',
      ),
      (
        'a noun in capitals on the package',
        '2 large eggs',
        '1 EGG (50 g)',
        100.0,
        '2 = 2 servings of 1 EGG (50 g)',
      ),
      (
        'a fraction of one is singular',
        '2 teaspoons sugar',
        '1 Tbsp (15 g)',
        10.0,
        '2 teaspoon = ⅔ serving of 1 Tbsp (15 g)',
      ),
      (
        'rounded once, to two decimals',
        '1 teaspoon sugar',
        '1 Tbsp (12.5 g)',
        4.17,
        '1 teaspoon = ⅓ serving of 1 Tbsp (12.5 g)',
      ),
      (
        "a plus part's range stands as the line prints it",
        '1 cup beef broth, plus 1 to 2 cups for the sauce',
        '1 cup (240 g)',
        600.0,
        '1 cup + 1 to 2 cups = 2½ servings of 1 cup (240 g)',
      ),
      (
        'a bare count of its own noun',
        '4 garlic cloves, minced',
        '1 clove (3 g)',
        12.0,
        '4 = 4 servings of 1 clove (3 g)',
      ),
      (
        'a pinch with no number is one, by its own word',
        'Pinch ground allspice',
        '1 pinch (0.3 g)',
        0.3,
        'pinch = 1 serving of 1 pinch (0.3 g)',
      ),
      (
        'a pinch no measure names is 1/16 teaspoon',
        'Pinch ground allspice',
        '¼ tsp (0.6 g)',
        0.15,
        'pinch = ¼ serving of ¼ tsp (0.6 g)',
      ),
      (
        'a dash with no number is one',
        'Dash of hot sauce',
        '1 dash (0.6 g)',
        0.6,
        'dash = 1 serving of 1 dash (0.6 g)',
      ),
      (
        'a whole egg is not its white',
        '3 large egg whites',
        '1 egg (50 g)',
        null,
        null,
      ),
      (
        "a count unit is not another count unit's",
        '2 slices hearty white sandwich bread, torn into 1-inch pieces',
        '1 loaf (400 g)',
        null,
        null,
      ),
      (
        'a bare count is no cupful, whatever the last word',
        '8 miniature peanut butter cups',
        '1 cup (250 g)',
        null,
        null,
      ),
      (
        "of a two-part line the count is the first part's",
        '2 large eggs plus 6 large yolks',
        '1 yolk (17 g)',
        null,
        null,
      ),
      (
        'a count is no volume',
        '4 garlic cloves, minced',
        '1 tsp (3 g)',
        null,
        null,
      ),
      (
        'a weight with bone in it counts whole: a package has no refuse',
        '1 (2½-pound) smoked bone-in picnic ham',
        '3 oz (84 g)',
        1133.98,
        'from the printed weight',
      ),
    ]) {
      test('$why: "$line" on "$serving"', () {
        final read = weigh(line, serving);
        expect(read?.grams, grams == null ? isNull : closeTo(grams, 1e-9));
        expect(read?.basis, basis);
      });
    }

    // SYNTHESIZED: a recipe file may give an amount in a unit the recipe parser
    // never writes, a spelling of the liter or a noun with an accent.
    for (final (why, line, amount, serving, grams) in [
      (
        'the unit "L" is a metric volume: not 528.34',
        '0.5 L milk',
        const Amount(measure: Measure.volume, quantity: '0.5', unit: 'L'),
        '1 cup (250 mL)',
        500.0,
      ),
      (
        "an accent in the line's own unit",
        '2 crêpes',
        const Amount(measure: Measure.count, quantity: '2', unit: 'Crêpe'),
        '1 crêpe (30 g)',
        60.0,
      ),
    ]) {
      test('$why: "$line" on "$serving"', () {
        expect(weigh(line, serving, amount)?.grams, closeTo(grams, 1e-9));
      });
    }
  });

  test(
    'every serving the reader takes makes a food, its figures per 100 g',
    () {
      for (final (serving, grams) in [
        ('¼ tsp (0.6 g)', 0.6),
        ('1 bar (0,6 g)', 0.6),
        ('1/8 tsp (0.6g)', 0.6),
        ('0.5 oz', 14.175),
        ('15 crackers (102,5 g)', 102.5),
        ('1 oz (28 g)', 28.0),
        ('2 oz', 56.699),
        ('0.1 kg', 100.0),
        ('1 lb', 453.592),
        ('1 fl oz (30 mL)', 30.0),
      ]) {
        final id = db.insertTypedFood('Food $serving', serving, const {
          'energy': 50,
        });
        final food = typedFoodOf(db.typedFood(id))!;
        expect(food.serving!.text, serving);
        expect(servingGrams(food.serving!), closeTo(grams, 1e-3));
        expect(food.portions, isEmpty);
        final energy = nutrientDefs.firstWhere((def) => def.key == 'energy');
        expect(food.nutrientsPer100g.keys, [energy.fdcNumbers.first]);
        expect(
          food.nutrientsPer100g.values.single,
          closeTo(5000 / servingGrams(food.serving!), 1e-9),
        );
      }
      expect(typedFoodOf(null), isNull);
    },
  );

  group('a typed food is never asked of USDA, nor kept in its cache', () {
    test('the cache takes no row of one, and no write is counted', () {
      final writes = db.fdcCacheWrites;
      db.fdcFoodCachePut(typedFoodIdBase + 1, '{}');
      expect(db.fdcFoodCacheGet(typedFoodIdBase + 1), isNull);
      expect(db.fdcCacheWrites, writes);
    });

    test("the provider itself answers no food: no request, so the key's "
        'refusal is never met', () async {
      final usda = UsdaFdcProvider(apiKey: () => null);
      expect(await usda.food(typedFoodIdBase + 1), isNull);
      await expectLater(
        usda.food(169231),
        throwsA(isA<NutritionProviderException>()),
      );
    });

    test(
      'an id the table does not hold is no food: refused, not asked',
      () async {
        await cook(_porkRecipe());
        final asked = provider.foodCalls;
        await expectLater(
          pick(_satay, 1, typedFoodIdBase + 7),
          throwsA(anything),
        );
        expect(await cachedFood(db, provider, typedFoodIdBase + 7), isNull);
        expect(provider.foodCalls, asked);
        expect(rowAt(_satay, 1).fdcId, isNull);
      },
    );

    test(
      'nor is a draft, whose id is the base itself, asked for portions',
      () async {
        final asked = provider.foodCalls;
        final read = parseIngredientLine('3 garlic cloves, minced');
        final (food, grams) = await gramsFor(
          db,
          provider,
          draftFood(
            typedFoodIdBase,
            'Example',
            parsePackageServing('1 tsp (3 g)')!,
            const {'energy': 5},
          ),
          IngredientLine(
            raw: '3 garlic cloves, minced',
            item: read.item,
            prep: read.prep,
            amounts: read.amounts,
          ),
        );
        expect((food.fdcId, grams), (typedFoodIdBase, null));
        expect(provider.foodCalls, asked);
      },
    );
  });
}
