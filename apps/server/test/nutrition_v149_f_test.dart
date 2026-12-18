// Matcher v149, lane F: food the steps throw away but the label counted.
//   F1 "reserved ½ cup fish cooking oil" is a print of the reserved oil
//      in any step (engine `_reservedUseOf`): 0265|4 keeps ½ of ¾ cup.
//   F2 a prep note's "yields 10 crepes, but only four are needed" with a
//      step's "Reserve remaining crepes for another use" counts the CREPES
//      group at 4 of 10 (engine `_madeNeededOf`, `lineKeptShareOf`).
//   F3 "Discard cooking oil and mix peppercorns with remaining 3
//      tablespoons oil": 0219|3 counts 3 of 9 tablespoons (engine
//      `_oilDiscardedAt`, `_remainingPartOf`).
//   F4 rule B1 reads carbonara's "Strain bacon mixture" and "Measure out 1
//      tablespoon fat and place" (engine `_baconOut`, `_baconReserve`).
//   F5 rule B1 pairs coq au vin's "leaving the fat in the pot" (step 1)
//      with step 3's "Pour off all but 1 tablespoon" (engine `_baconKept`).
//   F6 the milk the crab soaks in and is pressed out of counts 0 g (engine
//      `discardedMediumOf`'s soak arm).
// Every input is a real corpus recipe on the recorded fixtures (the
// searches of 0219, 0436 and 0451 copied from the library's cache with
// tool/record_fdc_fixtures.dart --from-db; 0451's "thyme leaves or dried"
// is held by no snapshot: pending, answered as no hits).
// Corpus-backed: every corpus read sits inside setUpAll or a test body; the
// group skips without SALT_CORPUS_DIR.
// ignore_for_file: lines_longer_than_80_chars
import 'package:salt_server/src/db/salt_database.dart';
import 'package:salt_server/src/handlers/nutrition_handlers.dart';
import 'package:salt_server/src/nutrition/engine.dart';
import 'package:salt_shared/salt_shared.dart';
import 'package:test/test.dart';

import 'nutrition_writepath_test.dart' as wp;
import 'support/corpus.dart';
import 'support/fdc_fixtures.dart';

const _deliHam = '0118-stuffed-chicken-cutlets-with-ham-and-cheddar.yaml';
const _poached =
    '0265-poached-fish-fillets-with-crispy-artichokes-and-sherry-tomato-vinaigrette.yaml';
const _galettes =
    '0436-galettes-completes-buckwheat-crepes-with-ham-egg-and-cheese.yaml';
const _crepes = '0961-crepes-with-sugar-and-lemon.yaml';
const _pepper = '0219-pepper-crusted-beef-tenderloin-roast.yaml';
const _carbonara = '0362-foolproof-spaghetti-carbonara.yaml';
const _coq = '0451-coq-au-vin.yaml';
const _chili = '0495-chili-con-carne.yaml';
const _crab = '0289-best-crab-cakes.yaml';

const _crepesSaved =
    'the remaining 6 crepes saved for another use (step 5) — only the rest '
    'counted';

void main() {
  group('Matcher v149 lane F', skip: skipIfNoCorpus, () {
    late SaltDatabase db;
    late FixtureProvider fx;
    final recipes = <String, Recipe>{};

    setUpAll(() async {
      db = wp.tempDb();
      fx = FixtureProvider(
        pending: {...pendingSearches, 'thyme leaves or dried'},
      );
      // The deli ham first: its answer caches 168322, rule B1's cooked
      // bacon (as nutrition_v59_test).
      for (final file in [
        _deliHam,
        _poached,
        _galettes,
        _crepes,
        _pepper,
        _carbonara,
        _coq,
        _chili,
        _crab,
      ]) {
        final r = loadCorpusRecipe(file);
        wp.saveRecipe(db, r);
        await matchAndCompute(db, fx, r);
        recipes[file] = r;
      }
    });

    IngredientMatchRow row(String file, int p) => db
        .ingredientMatchesFor(recipes[file]!.id)
        .singleWhere((m) => m.position == p);

    (String?, String?, String?) shown(String file, int p) {
      final r = row(file, p);
      return (r.grams?.toStringAsFixed(2), r.gramSource, r.hold);
    }

    Future<String?> basis(String file, int p) async {
      final body = await matchesBody(db, fx, recipes[file]!);
      final item = (body['items']! as List)[p] as Map;
      return (item['match']! as Map)['gram_basis'] as String?;
    }

    String? kcal(String file) => db
        .nutritionFor(recipes[file]!.id)!
        .caloriesPerServing
        ?.toStringAsFixed(2);

    test('F1: "¾ cup olive oil" (0265|4) keeps the ½ cup step 5 blends '
        '("reserved ½ cup fish cooking oil", outside the FISH steps): '
        '168 × (1 − ½ ÷ ¾) = 112.00 g', () async {
      expect(shown(_poached, 4), ('112.00', 'discarded', null));
      expect(
        await basis(_poached, 4),
        'only ½ cup of it used (from step 5) — the rest counted as 0 g · '
        'approximate (the steps use ½ cup of the reserved oil; the rest is '
        "not used here — the fried aromatics' oil not counted)",
      );
      // RE-PIN (v152 lane w): |8's ½ small shallot at 5 g, was 15: −10 g ×
      // 0.72 ÷ 4 = −1.80 (was '404.40'; the library 404.36 → 402.56).
      expect(kcal(_poached), '402.60');
    });

    test('F2: the CREPES group of 0436 counts 4 of the 10 crepes it makes; '
        'the filling and its butter count whole; 0961 (no step says what '
        'becomes of its two spare crepes) counts whole', () async {
      expect(
        [for (var p = 0; p < 12; p++) shown(_galettes, p).$1],
        [
          '0.91', // ½ teaspoon oil: 2.27 × 0.4
          '38.27', // 95.68 × 0.4
          '14.17', // 35.44 × 0.4
          '1.20', // 3.01 × 0.4
          '195.20', // 488 × 0.4
          '60.00', // 150 × 0.4
          '22.69', // 56.72 × 0.4
          '56.70',
          '155.92',
          '200.00',
          '14.18',
          '4.00',
        ],
      );
      expect(await basis(_galettes, 1), 'from 3 3/8 ounce · $_crepesSaved');
      expect(await basis(_galettes, 10), '1 tablespoon ≈ 15 mL');
      // RE-PIN (Matcher v151, lane a5): its 22.69 + 14.18 g of salted
      // butter on stick SR 173410 (717 kcal a 100 g, was whipped 173411's
      // 731): 36.87 × −0.14 ÷ 4 = −1.29 (was '416.63'; the library 416.66
      // → 415.37).
      expect(kcal(_galettes), '415.34'); // fixtures; the library: 415.37
      expect(shown(_crepes, 1), ('141.75', 'weight', null));
      // 36 g of sugar with lane P's "plus 8 teaspoons for sprinkling".
      expect(kcal(_crepes), '328.77');
    });

    test('F3: "9 tablespoons olive oil" (0219|3) counts the 3 tablespoons '
        'step 1 keeps after it discards the 6 the peppercorns cooked in: '
        '126 × 3 ÷ 9 = 42.00 g', () async {
      expect(shown(_pepper, 3), ('42.00', 'discarded', null));
      expect(
        await basis(_pepper, 3),
        'removed and discarded (step 1): 6 of 9 tablespoons — only the rest '
        'counted',
      );
      expect(kcal(_pepper), '464.30'); // fixtures; the library: 464.31
    });

    test("F4: carbonara's bacon (0362|0) is rule B1's: 224 × 0.33 = 73.92 g "
        'cooked + 1 tablespoon (14.79 mL × 0.8724 = 12.90 g) grease', () {
      expect(partsOf(row(_carbonara, 0).parts), [
        (fdcId: cookedBaconFdcId, grams: 73.92),
        (fdcId: baconGreaseFdcId, grams: 12.9),
      ]);
      expect(kcal(_carbonara), '679.05');
    });

    test("F5: coq au vin's bacon (0451|0) is rule B1's — step 1 leaves the "
        'fat in the pot, step 3 pours off all but 1 tablespoon: 170.10 × '
        "0.33 = 56.13 g + 12.90 g; chili con carne's (0495|7) poured fat "
        'is set aside and reused: counted raw', () {
      expect(partsOf(row(_coq, 0).parts), [
        (fdcId: cookedBaconFdcId, grams: 56.13),
        (fdcId: baconGreaseFdcId, grams: 12.9),
      ]);
      expect(row(_chili, 7).parts, isNull);
      expect(shown(_chili, 7), ('226.80', 'weight', null));
    });

    test(
      'F6: "1 cup milk" (0289|1), pressed out of the crab, counts 0 g',
      () async {
        expect(shown(_crab, 1), ('0.00', 'discarded', null));
        expect(await basis(_crab, 1), 'discarded in cooking — counted as 0 g');
      },
    );
  });
}
