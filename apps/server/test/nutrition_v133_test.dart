// Matcher v133 (batch PG1, no matcherVersion bump: 114 stays) — what grams
// a person's PICK stores on a line with no amount, and a kosher-salt volume
// on a record with a unit portion. Every pin is a REAL corpus row through
// the REAL PUT ([applyMatchOverride]) on the recorded fixtures
// (FixtureProvider; records 173468 "Salt, table", 746775 "Salt, table,
// iodized" — its one portion a 6.1 g teaspoon —, 748608 "Oil, olive, extra
// virgin" — 90.7 g a 100 mL —, 746784 "Sugars, granulated" and the cached
// search hit 171083 "Turkey, whole, giblets, raw"), unless a test says it
// is SYNTHESIZED. Each value is derived by hand in its comment from the
// recipe's printed step and the record before it is pinned:
//   salt 1.22 g/mL and kosher salt 0.60865 g/mL (grams.dart's density
//   table), flake / coarse sea salt 0.72 g/mL (its `_flakeSaltDensity`); a
//   teaspoon 4.92892 mL, a tablespoon 14.7868 mL.
// THE RULE (engine.dart `_byHoldKind` / `_recipeWeighs`): a pick on a line
// with no amount keeps the weight the engine itself measures for the line
// on the picked record (a step's printed amount, `stepAmountGrams`; the host
// bird's giblets, `hostWeighedGiblets`) when it is above 0 g and the line is
// not the 0 g seasoning rule row's; else no grams, as before. grams.dart
// `_resolveGrams` step 2: a kosher, flake or coarse sea salt volume weighs by
// its salt density before a record's unit-field portion.
import 'package:salt_server/src/db/salt_database.dart';
import 'package:salt_server/src/handlers/nutrition_handlers.dart';
import 'package:salt_server/src/nutrition/engine.dart';
import 'package:salt_server/src/nutrition/matcher.dart';
import 'package:salt_shared/salt_shared.dart';
import 'package:test/test.dart';

import 'nutrition_writepath_test.dart' as wp;
import 'support/corpus.dart';
import 'support/fdc_fixtures.dart';

const _tsp = 4.92892;
const _tbsp = 14.7868;

const _meatballs = '0000-italian-style-turkey-meatballs.yaml';
const _norcina = '0345-pasta-alla-norcina.yaml';
const _greens = '0685-quick-cooked-tough-greens.yaml';
const _tamales = '0475-tamales.yaml';
const _pizza = '0398-ultimate-grilled-pizza.yaml';
const _turkey = '0154-classic-roast-turkey.yaml';
const _porkChops = '0206-crunchy-baked-pork-chops.yaml';
const _katsu = '0115-chicken-katsu-crispy-pan-fried-chicken-cutlets.yaml';
const _stuffedChops = '0207-stuffed-pork-chops.yaml';
const _farfalle = '0329-farfalle-with-tomatoes-olives-and-feta.yaml';
const _breasts = '0120-roasted-bone-in-chicken-breasts.yaml';
const _pecanBars = '0850-ultranutty-pecan-bars.yaml';
const _gazpacho = '0032-creamy-gazpacho-andaluz.yaml';
const _mashed = '0000-garlic-and-olive-oil-mashed-potatoes.yaml';
const _alcatra = '0007-alcatra-portuguese-style-beef-stew.yaml';
const _curry = '0548-thai-green-curry-with-chicken-broccoli-and-mushrooms.yaml';

void main() {
  test('matcherVersion 115 (PG1 bumped nothing; v134 did)', () {
    // RE-PIN (fix134 batch, v134): matcherVersion 115 (was 114).
    // RE-PIN (v139 batch, 2026-12-10): matcherVersion 117 (was 116).
    // RE-PIN (v140 batch, 2026-12-11): matcherVersion 118 (was 117).
    // RE-PIN (v141 batch, 2026-12-11): matcherVersion 119 (was 118).
    // RE-PIN (v142 gate, 2026-12-12): matcherVersion 120 (was 119).
    // RE-PIN (v143 gate, 2026-12-16): matcherVersion 121 (was 120).
    // RE-PIN (v144 gate, 2026-12-16): matcherVersion 122 (was 121).
    // RE-PIN (v145 gate, 2026-12-16): matcherVersion 123 (was 122).
    // RE-PIN (v146 gate, 2026-12-16): matcherVersion 124 (was 123).
    // RE-PIN (v147 gate, 2026-12-16): matcherVersion 125 (was 124).
    // RE-PIN (v148 gate, 2026-12-17): matcherVersion 126 (was 125).
    // RE-PIN (v149 gate, 2026-12-17): matcherVersion 127 (was 126).
    // RE-PIN (v150 gate, 2026-12-17): matcherVersion 128 (was 127).
    // RE-PIN (v151 gate, 2026-12-17): matcherVersion 129 (was 128).
    // RE-PIN (v153 gate, 2026-12-17): matcherVersion 130 (was 129).
    // RE-PIN (v154 gate, 2026-12-18): matcherVersion 131 (was 130).
    // RE-PIN (v156 gate, 2026-12-28): matcherVersion 132 (was 131).
    expect(matcherVersion, 132);
  });
  group(
    'v133 (PG1: a pick keeps the weight the recipe prints)',
    skip: skipIfNoCorpus,
    () {
      late FixtureProvider fx;
      setUpAll(() => fx = FixtureProvider(pending: pendingSearches));

      /// A fresh database holding [files], each stored and computed (its
      /// sections first, the bulk order).
      Future<SaltDatabase> library(List<String> files) async {
        final db = wp.tempDb();
        for (final file in files) {
          final host = loadCorpusRecipe(file);
          wp.saveRecipe(db, host);
          final stored = db.recipeByIdOrSlug(host.id)!.recipe;
          for (final key in sectionChildKeysOf(db, stored, ResolverMemo(db))) {
            expect(
              await matchAndCompute(db, fx, nutritionRecipeOf(db, key)!.recipe),
              isNull,
            );
          }
          expect(await matchAndCompute(db, fx, stored), isNull, reason: file);
        }
        return db;
      }

      Recipe recipeOf(SaltDatabase db, String file, [String? section]) {
        final host = db.recipeByIdOrSlug(loadCorpusRecipe(file).id)!.recipe;
        return section == null
            ? host
            : nutritionRecipeOf(db, sectionKeyOf(host.id, section))!.recipe;
      }

      IngredientMatchRow rowOf(SaltDatabase db, Recipe r, int position) => db
          .ingredientMatchesFor(r.id)
          .singleWhere((m) => m.position == position);

      String bucketOf(IngredientMatchRow r) => matchBucketFor(
        status: r.status,
        fdcId: r.fdcId,
        grams: r.grams,
        confidence: r.confidence,
        hold: r.hold,
        gramSource: r.gramSource,
      ).name;

      /// The matches GET's (`gram_basis`, `hold_note`) on line [position].
      Future<(Object?, Object?)> getOf(
        SaltDatabase db,
        Recipe r,
        int position,
      ) async {
        final body = await matchesBody(db, fx, r);
        final m = ((body['items']! as List)[position] as Map)['match']! as Map;
        return (m['gram_basis'], m['hold_note']);
      }

      Future<void> put(
        SaltDatabase db,
        Recipe r,
        int position,
        Map<String, Object> body,
      ) => applyMatchOverride(db, fx, r, position, {
        'raw': nutritionLines(r)[position].raw,
        ...body,
      });

      /// The stored row, its bucket, the GET's basis and note and the
      /// recipe's status, as one record.
      Future<
        (
          String,
          int?,
          double?,
          String?,
          String?,
          String,
          Object?,
          Object?,
          String,
        )
      >
      read(SaltDatabase db, Recipe r, int position) async {
        final row = rowOf(db, r, position);
        final (basis, note) = await getOf(db, r, position);
        return (
          row.status,
          row.fdcId,
          row.grams,
          row.gramSource,
          row.hold,
          bucketOf(row),
          basis,
          note,
          db.nutritionFor(r.id)!.status,
        );
      }

      void same(
        (
          String,
          int?,
          double?,
          String?,
          String?,
          String,
          Object?,
          Object?,
          String,
        )
        got,
        (
          String,
          int?,
          double?,
          String?,
          String?,
          String,
          Object?,
          Object?,
          String,
        )
        want, {
        String? reason,
      }) {
        final (s, f, g, src, h, b, basis, note, st) = got;
        final (ws, wf, wg, wsrc, wh, wb, wbasis, wnote, wst) = want;
        expect(
          (s, f, src, h, b, basis, note, st),
          (ws, wf, wsrc, wh, wb, wbasis, wnote, wst),
          reason: reason,
        );
        if (wg == null) {
          expect(g, isNull, reason: reason);
        } else {
          expect(g, closeTo(wg, 1e-6), reason: reason);
        }
      }

      // PIN 1: italian-style-turkey-meatballs|6 "Salt and pepper"; step 2
      // prints "1 teaspoon salt": 1 × 4.92892 mL × 1.22 g/mL = 6.0132824 g
      // `density`. A pick of 173468 (the row's own record) keeps it (it stored
      // no grams, `no_grams`, the recipe `partial`, until v133); a Confirm, a
      // recompute, a skip and an un-skip keep it too.
      test('pin 1: meatballs|6 pick 173468 keeps the step print; Confirm, '
          'recompute, skip, un-skip', () async {
        final db = await library([_meatballs]);
        final r = recipeOf(db, _meatballs);
        expect(nutritionLines(r)[6].raw, 'Salt and pepper');
        const g = 1 * _tsp * 1.22;
        expect(g, closeTo(6.0132824, 1e-9));
        const basis = 'from step 2: 1 teaspoon (no amount on the line)';
        (
          String,
          int?,
          double?,
          String?,
          String?,
          String,
          Object?,
          Object?,
          String,
        )
        at(String status) => (
          status,
          173468,
          g,
          'density',
          null,
          status == 'skipped' ? 'skipped' : 'counted',
          basis,
          null,
          'complete',
        );
        same(await read(db, r, 6), at('auto'), reason: 'start');
        await put(db, r, 6, {'fdc_id': 173468});
        same(await read(db, r, 6), at('overridden'), reason: 'pick');
        await put(db, r, 6, {'confirmed': true});
        same(await read(db, r, 6), at('confirmed'), reason: 'confirm');
        await matchAndCompute(db, fx, r);
        same(await read(db, r, 6), at('confirmed'), reason: 'recompute');
        await put(db, r, 6, {'skipped': true});
        same(await read(db, r, 6), at('skipped'), reason: 'skip');
        await put(db, r, 6, {'skipped': false});
        same(await read(db, r, 6), at('auto'), reason: 'un-skip');
      });

      // PIN 1b: pasta-alla-norcina|0 "Kosher salt and pepper".
      // RE-PIN (v138 batch, 2026-12-09, R-A (a')): step 1's "1⅛ teaspoons"
      // (the pork's soda water, never drained) is counted beside step 5's
      // "⅛ teaspoon": 1.25 × 4.92892 × 0.60865 = 3.749984 g `density` (was
      // ⅛ teaspoon alone, 0.374998 g, "from step 5: ⅛ teaspoon …"). The
      // grams test's threshold below 1 g stays pinned by pin 1c (0.19 g and
      // 0.03 g on quick-cooked-tough-greens|4).
      // RE-PIN (v140 batch, 2026-12-11, lane K, the owner's ruling 1): step
      // 4's pasta-pot "2 tablespoons" counts at the 1½ cups of its 4 quarts
      // the steps keep — + 2 × 14.7868 × 0.60865 × (1½ × 236.588) / (4 ×
      // 946.353) = 1.687495 g (grams.dart's volumes), 5.437480 g in all,
      // the basis flagged (measured; was 1⅛ + ⅛
      // teaspoon, 3.749984 g, "… · not counted: 2 tablespoons …").
      test('pin 1b: pasta-alla-norcina|0 pick 173468 keeps 1⅛ + ⅛ teaspoon '
          'and the kept share of 2 tablespoons of kosher salt '
          '(5.437480 g)', () async {
        final db = await library([_norcina]);
        final r = recipeOf(db, _norcina);
        expect(nutritionLines(r)[0].raw, 'Kosher salt and pepper');
        const g =
            (1.125 + .125) * _tsp * .60865 +
            2 * 14.7868 * .60865 * (1.5 * 236.588) / (4 * 946.353);
        expect(g, closeTo(5.437480, 1e-6));
        final (basis, _) = await getOf(db, r, 0);
        expect(
          basis,
          'from steps 1, 4, 5: 1⅛ teaspoons + 2 tablespoons + ⅛ teaspoon (no '
          'amount on the line) · approximate (2 tablespoons counted at 1½ '
          'cups of 4 quarts, the part of its cooking liquid the steps keep)',
        );
        await put(db, r, 0, {'fdc_id': 173468});
        same(await read(db, r, 0), (
          'overridden',
          173468,
          g,
          'density',
          null,
          'counted',
          basis,
          null,
          'complete',
        ));
      });

      // PIN 1c (the owner gate's): the grams test far below 1 g, on records
      // lighter than the line's own — quick-cooked-tough-greens|4 "Red pepper
      // flakes"; step 2 prints "¼ teaspoon red pepper flakes", 1/192 cup. A
      // pick of 168570 "Peppers, hot chile, sun-dried" weighs it by that
      // record's 37 g cup, 37 / 192 = 0.192708 g `portion`; a pick of 169373
      // "Peppers, sweet, red, freeze-dried" by the median of its two volume
      // portions (a 1.6 g quarter cup and a 0.4 g tablespoon: 6.4 g a cup
      // either way), 6.4 / 192 = 0.033333 g `portion` (a threshold above
      // either would store none).
      for (final (fdcId, g) in [(168570, 37 / 192), (169373, 6.4 / 192)]) {
        test('pin 1c: quick-cooked-tough-greens|4 pick $fdcId keeps ¼ '
            'teaspoon at ${g.toStringAsFixed(6)} g', () async {
          final db = await library([_greens]);
          final r = recipeOf(db, _greens);
          expect(nutritionLines(r)[4].raw, 'Red pepper flakes');
          expect(g, closeTo(fdcId == 168570 ? .192708 : .033333, 1e-6));
          const basis = 'from step 2: ¼ teaspoon (no amount on the line)';
          expect((await getOf(db, r, 4)).$1, basis);
          await put(db, r, 4, {'fdc_id': fdcId});
          same(await read(db, r, 4), (
            'overridden',
            fdcId,
            g,
            'portion',
            null,
            'counted',
            basis,
            null,
            'complete',
          ));
        });
      }

      // PIN 2: ultimate-grilled-pizza|12, a non-salt line: the engine reads
      // steps 8 and 9 (by position) as "1 tablespoon × 3" twice — 6 × 14.7868
      // mL × 0.907 g/mL (748608's 90.7 g a 100 mL) = 80.4698 g `portion`; the
      // label a serving the engine's.
      test('pin 2: ultimate-grilled-pizza|12 pick 748608 keeps 80.4698 g and '
          "the engine's kcal a serving", () async {
        final db = await library([_pizza]);
        final r = recipeOf(db, _pizza);
        final kcal = db.nutritionFor(r.id)!.caloriesPerServing!;
        final start = await read(db, r, 12);
        const g = 6 * _tbsp * .907;
        expect(g, closeTo(80.4698, 1e-4));
        same(start, (
          'auto',
          748608,
          g,
          'portion',
          null,
          'counted',
          start.$7,
          null,
          'complete',
        ));
        await put(db, r, 12, {'fdc_id': 748608});
        same(await read(db, r, 12), (
          'overridden',
          748608,
          g,
          'portion',
          null,
          'counted',
          start.$7,
          null,
          'complete',
        ));
        expect(db.nutritionFor(r.id)!.caloriesPerServing, closeTo(kcal, 1e-9));
        // The fixtures' library reads 978.43 (the replayed snapshot 978.48:
        // the probe's figure, other lines matched there).
        expect(kcal, closeTo(978.43, .005));
      });

      // PIN 3: classic-roast-turkey#Giblet Pan Gravy|1, the giblets the host
      // bird weighs: "12- to 14-pound" → 13 lb × 453.592 g (resolveGrams'
      // pound) × 7/85 × 6/10
      // = 291.36616 g `weight` (v68's AH-102 split); a pick of 171083 keeps it,
      // the section and the host `complete`.
      test("pin 3: the Giblet Pan Gravy|1 pick 171083 keeps the host bird's "
          'giblets', () async {
        final db = await library([_turkey]);
        final host = recipeOf(db, _turkey);
        final gravy = recipeOf(db, _turkey, 'Giblet Pan Gravy');
        const g = 13 * 453.592 * 7 / 85 * 6 / 10;
        expect(g, closeTo(291.36616, 1e-5));
        final start = await read(db, gravy, 1);
        expect((start.$2, start.$4, start.$9), (171083, 'weight', 'complete'));
        expect(start.$3, closeTo(g, 1e-6));
        await put(db, gravy, 1, {'fdc_id': 171083});
        final picked = await read(db, gravy, 1);
        same(picked, (
          'overridden',
          171083,
          picked.$3,
          'weight',
          null,
          'counted',
          start.$7,
          null,
          'complete',
        ));
        // = the replayed snapshot's engine row (the census probe's figure).
        expect(picked.$3, closeTo(291.3661552941177, 1e-9));
        expect(picked.$3, closeTo(g, 1e-9));
        // A Confirm on a fresh library stores the same grams.
        final again = await library([_turkey]);
        final gravy2 = recipeOf(again, _turkey, 'Giblet Pan Gravy');
        await put(again, gravy2, 1, {'confirmed': true});
        expect(rowOf(again, gravy2, 1).grams, picked.$3);
        await matchAndCompute(db, fx, host);
        expect(db.nutritionFor(host.id)!.status, 'complete');
      });

      // PIN 3b (the owner gate's): a step-measured line of a SECTION is
      // weighed on the SECTION's own lines and steps, not its host's —
      // tamales#Red Chile Chicken Filling|7 "Salt and pepper"; the section's
      // step prints "½ teaspoon salt": 0.5 × 4.92892 × 1.22 = 3.006641 g
      // `density`.
      test('pin 3b: tamales#Red Chile Chicken Filling|7 pick 173468 keeps the '
          "section's step print", () async {
        final db = await library([_tamales]);
        final filling = recipeOf(db, _tamales, 'Red Chile Chicken Filling');
        expect(nutritionLines(filling)[7].raw, 'Salt and pepper');
        const g = .5 * _tsp * 1.22;
        expect(g, closeTo(3.006641, 1e-6));
        final start = await read(db, filling, 7);
        expect(
          (start.$1, start.$2, start.$4, start.$6, start.$9),
          ('auto', 173468, 'density', 'counted', 'complete'),
        );
        expect(start.$3, closeTo(g, 1e-9));
        await put(db, filling, 7, {'fdc_id': 173468});
        same(await read(db, filling, 7), (
          'overridden',
          173468,
          g,
          'density',
          null,
          'counted',
          start.$7,
          null,
          'complete',
        ));
      });

      // PIN 4: a 0 g `unmeasured` amount-less line stays no grams on a pick
      // (v26, ruling R4): italian-style-turkey-meatballs|17 "Sugar" pick
      // 746784.
      test('pin 4: meatballs|17 "Sugar" pick 746784 stores no grams; a '
          "Confirm keeps the engine's 0 g", () async {
        final db = await library([_meatballs]);
        final r = recipeOf(db, _meatballs);
        expect(nutritionLines(r)[17].raw, 'Sugar');
        final start = rowOf(db, r, 17);
        expect((start.grams, start.gramSource), (0.0, 'unmeasured'));
        await put(db, r, 17, {'fdc_id': 746784});
        same(await read(db, r, 17), (
          'overridden',
          746784,
          null,
          null,
          null,
          'noAmount',
          null,
          null,
          'partial',
        ));
        // Then a Confirm keeps the engine's 0 g `unmeasured` (the v26
        // contract; a Confirm is no pick).
        await put(db, r, 17, {'confirmed': true});
        same(await read(db, r, 17), (
          'confirmed',
          746784,
          0.0,
          'unmeasured',
          null,
          'counted',
          'no amount on the line — counted as 0 g',
          null,
          'complete',
        ));
      });

      // PIN 5: a seasoning RULE ROW whose steps print the seasoning stays no
      // grams on a pick (ruling R3; v131's "H3 fails closed") — the drift pin
      // of `_recipeWeighs`' copy of `_lineRuleRow`'s seasoning test (RB3).
      // The last two (the owner gate's) are "Ground black pepper" rule rows
      // whose step 2 prints the pepper's amount (⅛ and ¼ teaspoon): the salt
      // test is asked of the LINE's item — asked of 'salt' it answers true
      // on these two, and a pick stored the pepper's print (0.29 g, 0.58 g).
      for (final (file, position, grams, source) in [
        (_porkChops, 6, null, null),
        // RE-PIN (Matcher v138, lane P, 2026-12-09; REPORTED to the
        // orchestrator — it narrows R3 on a DIP line): the plan weighs a pick
        // with no grams typed, and katsu's "Salt" is a part of the egg dip
        // (step 1 "Whisk eggs and 1 teaspoon salt", step 2 "allowing excess
        // egg to drip off"), so the picked salt reads the dip's share as the
        // eggs do, 3.03 g `discarded` (was no grams). The three other rule
        // rows here are on no plan line and still store none.
        // RE-PIN (Matcher v142, lane B4, 2026-12-11, the owner's ruling 4
        // "The same share as the eggs"): the engine row itself counts the
        // dip's teaspoon at the eggs' share (no rule row to start from), and
        // a pick stores that same figure — 3.21 g, the salt no longer
        // sharing the dip's budget with the eggs (was 3.03 g, a rule row).
        (_katsu, 2, 3.21, 'discarded'),
        (_stuffedChops, 14, null, null),
        (_farfalle, 6, null, null),
      ]) {
        test('pin 5: $file|$position, a seasoning rule row, pick 173468 '
            'stores no grams (a dip part since v138: its dip share)', () async {
          final db = await library([file]);
          final r = recipeOf(db, file);
          final start = rowOf(db, r, position);
          // RE-PIN (Matcher v142, lane B4): katsu|2 starts as the engine's
          // dip-share row (was a rule row, as the three others still are).
          expect(isEngineRuleRow(start), file != _katsu);
          expect(
            (start.status, start.fdcId),
            file == _katsu ? ('auto', 173468) : ('confirmed', null),
          );
          await put(db, r, position, {'fdc_id': 173468});
          final row = rowOf(db, r, position);
          expect(
            (
              row.status,
              row.fdcId,
              row.grams == null
                  ? null
                  : double.parse(row.grams!.toStringAsFixed(2)),
              row.gramSource,
              row.hold,
            ),
            ('overridden', 173468, grams, source, null),
          );
        });
      }

      // PIN 6 (O3): a kosher / flake / coarse sea salt volume on 746775 weighs
      // by its salt density, not 746775's 6.1 g teaspoon (table salt's);
      // a table-salt line keeps the record's portion.
      for (final (file, position, raw, g, source) in [
        // "1½ teaspoons kosher salt": 1.5 × 4.92892 × 0.60865 (was 9.15 g).
        (
          _breasts,
          1,
          '1½ teaspoons kosher salt',
          1.5 * _tsp * .60865,
          'density',
        ),
        // "½ teaspoon flake sea salt (optional)": 0.5 × 4.92892 × 0.72 (the
        // `!kosher` operand: a flake salt packs as kosher; was 3.05 g, ½ ×
        // 6.1). The census's fougasse|8 (coarse sea salt) is the same class;
        // its recipe asks a search the fixtures do not record ("king arthur
        // all-purpose flour"), so this pin sits on the pecan bars.
        (
          _pecanBars,
          10,
          '½ teaspoon flake sea salt (optional)',
          .5 * _tsp * .72,
          'density',
        ),
        // "Kosher salt", step 1 prints 1½ teaspoons and step 2 ½ teaspoon:
        // (1.5 + 0.5) × 4.92892 × 0.60865 (an amount-less kosher line: the
        // pick keeps its prints).
        (_gazpacho, 6, 'Kosher salt', 2 * _tsp * .60865, 'density'),
      ]) {
        test(
          'pin 6: $file|$position pick 746775 weighs the kosher density',
          () async {
            final db = await library([file]);
            final r = recipeOf(db, file);
            expect(nutritionLines(r)[position].raw, raw);
            await put(db, r, position, {'fdc_id': 746775});
            final row = rowOf(db, r, position);
            expect(
              (row.status, row.fdcId, row.gramSource, row.hold),
              ('overridden', 746775, source, null),
            );
            expect(row.grams, closeTo(g, 1e-9));
          },
        );
      }
      test('pin 6: garlic-and-olive-oil-mashed-potatoes|2, a TABLE salt line, '
          "keeps 746775's 6.1 g teaspoon", () async {
        final db = await library([_mashed]);
        final r = recipeOf(db, _mashed);
        final line = nutritionLines(r)[2];
        expect(line.raw, contains('table salt'));
        await put(db, r, 2, {'fdc_id': 746775});
        final row = rowOf(db, r, 2);
        expect((row.fdcId, row.gramSource), (746775, 'portion'));
        // "2⅛ teaspoons table salt": 2.125 × 6.1 g (the record's teaspoon).
        expect(line.raw, '2⅛ teaspoons table salt');
        expect(row.grams, closeTo(2.125 * 6.1, 1e-9));
      });

      // PIN 7: a pick of 746775 applied to all FROM meatballs|6 — the FROM
      // row stores what the apply writes on the rows it reaches
      // (alcatra-portuguese-style-beef-stew|1 "Salt and pepper", whose step
      // prints 1 teaspoon too): 1 × 6.1 g `portion`, a table-salt line.
      test('pin 7: apply-to-all 746775 from meatballs|6: the FROM row equals '
          'the rows it reaches', () async {
        final db = await library([_meatballs, _alcatra]);
        final m = recipeOf(db, _meatballs);
        final a = recipeOf(db, _alcatra);
        expect(nutritionLines(a)[1].raw, 'Salt and pepper');
        final ap = (await applyMatchOverride(db, fx, m, 6, {
          'raw': nutritionLines(m)[6].raw,
          'fdc_id': 746775,
          'apply_to_all': true,
        }))!;
        // The one other recipe of this library and its one line of the key.
        expect((ap.recipes, ap.lines, ap.failed), (1, 1, 0));
        final from = rowOf(db, m, 6);
        final to = rowOf(db, a, 1);
        expect(
          (from.status, from.fdcId, from.grams, from.gramSource),
          ('overridden', 746775, 6.1, 'portion'),
        );
        expect(
          (to.status, to.fdcId, to.grams, to.gramSource),
          ('auto', 746775, 6.1, 'portion'),
        );
      });

      // PIN 8 (O2, ruling R7): thai-green-curry…#Green Curry Paste|1, twelve
      // chiles counted by the piece on 2709798's own per-item weight — 173468
      // has none and no line prints one, so a pick stores no grams (the
      // section `partial`); typed 50 g finish it: `override`, the section and
      // the host `complete`.
      test('pin 8: the Green Curry Paste|1 pick 173468 stays no grams; typed '
          '50 g finish it', () async {
        final db = await library([_curry]);
        final host = recipeOf(db, _curry);
        final paste = recipeOf(db, _curry, 'Green Curry Paste');
        await put(db, paste, 1, {'fdc_id': 173468});
        var row = rowOf(db, paste, 1);
        expect(
          (row.status, row.fdcId, row.grams),
          ('overridden', 173468, null),
        );
        expect(db.nutritionFor(paste.id)!.status, 'partial');
        await put(db, paste, 1, {'grams': 50});
        row = rowOf(db, paste, 1);
        expect(
          (row.status, row.fdcId, row.grams, row.gramSource),
          ('overridden', 173468, 50.0, 'override'),
        );
        expect(db.nutritionFor(paste.id)!.status, 'complete');
        await matchAndCompute(db, fx, host);
        expect(db.nutritionFor(host.id)!.status, 'complete');
      });
    },
  );
}
