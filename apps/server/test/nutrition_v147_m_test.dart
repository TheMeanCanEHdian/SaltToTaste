// Matcher v147, lane M: lines on no food or a wrong food.
//   M1 "3 cups cornflakes" (0198|4) reads FNDDS 2708453 "Cereal, corn flakes,
//      plain" in the cached 'flake sea salt' answer (matcher `_rankAs`); the
//      coat plan reads it as a part of the breading, so the cornflakes and
//      the cornstarch share the coat's budget.
//   M2 ajwain (1137|6, 1139|8) on dried thyme, pakoras' own printed
//      substitute, flagged (`_rankAs`, `approximationRecords`).
//   M4 "1½–2 ounds bone-in split chicken breasts" (0125|1), the book's
//      misprint, read as pounds (engine `nutritionLines`, `_oundsTypo`).
//   M5 five items whose cached answers hold no right food: a no-record veto
//      (`noFdcRecordItems`); a person can still pick a food.
//   M6 the mousse cake's "Shaved chocolate or cocoa powder" on dark chocolate
//      SR 170271, the first food, at 0 g (`_rankAs`).
// Every valid input is a real corpus recipe on the recorded fixtures (the
// 'flake sea salt' answer and 2708453's detail copied from the library's
// cache with tool/record_fdc_fixtures.dart --from-db).
// Corpus-backed: every corpus read sits inside a test body; the group skips
// without SALT_CORPUS_DIR.
// ignore_for_file: lines_longer_than_80_chars
import 'package:salt_server/src/db/salt_database.dart';
import 'package:salt_server/src/handlers/nutrition_handlers.dart';
import 'package:salt_server/src/nutrition/engine.dart';
import 'package:salt_server/src/nutrition/matcher.dart';
import 'package:salt_shared/salt_shared.dart';
import 'package:test/test.dart';

import 'nutrition_v25_decided_test.dart' as d;
import 'support/corpus.dart';
import 'support/fdc_fixtures.dart';

final _fx = FixtureProvider(pending: pendingSearches);

/// The matches GET's (description, grams, gram_basis) of line [p].
Future<(Object?, Object?, Object?)> _seen(
  SaltDatabase db,
  Recipe r,
  int p,
) async {
  final body = await matchesBody(db, _fx, r);
  final m = ((body['items']! as List)[p] as Map)['match']! as Map;
  return (m['description'], m['grams'], m['gram_basis']);
}

(String?, String?, int, int) _label(SaltDatabase db, Recipe r) {
  final n = db.nutritionFor(r.id)!;
  return (
    n.status,
    n.caloriesPerServing?.toStringAsFixed(2),
    n.matchedCount,
    n.totalCount,
  );
}

const _coatNote =
    'discarded in cooking — only the coat on the food counted · '
    'approximation (coat: 5.73 g carbohydrate per 100 g of the raw pork — '
    'USDA FNDDS 2705975 recipe: 15 g breading per 104.76 g raw chicken '
    'breast (no record for pork; read as Chicken breast, fried, coated, '
    "prepared skinless, coating eaten, from raw); the dredge's excess not "
    'counted)';

MatchBucket _bucket(IngredientMatchRow row) => matchBucketFor(
  status: row.status,
  fdcId: row.fdcId,
  grams: row.grams,
  confidence: row.confidence,
  hold: row.hold,
  gramSource: row.gramSource,
);

void main() {
  group('Matcher v147 lane M', skip: skipIfNoCorpus, () {
    test('M1: the cornflakes count on 2708453 at the coat share — B = 5.73 '
        '% × 793.79 g pork = 45.48 g carbohydrate over the cornstarch (75.60 '
        'g × 91.27 %) and the cornflakes (90 g × 79.5 %): f = .3236, '
        'cornstarch 24.46 g (was 49.83 at .6592), cornflakes 29.13 g, the '
        "station salt's ½ teaspoon 0.97 g (was 1.98); the dip unchanged; "
        'the label complete', () async {
      final (db, _, r) = await d.computed(
        '0198-crispy-pan-fried-pork-chops.yaml',
      );
      expect(nutritionLines(r)[4].raw, '3 cups cornflakes');
      expect(rankAsFor('cornflakes'), (
        query: 'cereal corn flakes plain',
        answer: 'flake sea salt',
      ));
      final rows = {
        for (final p in [0, 1, 4, 5])
          p: (
            d.rowOf(db, r, p).fdcId,
            d.rowOf(db, r, p).grams?.toStringAsFixed(2),
            d.rowOf(db, r, p).gramSource,
            d.rowOf(db, r, p).status,
          ),
      };
      expect(rows, {
        0: (169698, '24.46', 'discarded', 'auto'),
        1: (2705393, '46.85', 'discarded', 'auto'),
        4: (2708453, '29.13', 'discarded', 'auto'),
        5: (173468, '0.97', 'discarded', 'auto'),
      });
      expect(await _seen(db, r, 4), (
        'Cereal, corn flakes, plain',
        29.13,
        _coatNote,
      ));
      expect((await _seen(db, r, 0)).$3, _coatNote);
      expect(_label(db, r), ('complete', '482.90', 9, 9));
    });

    test(
      "M2: ajwain reads dried thyme (pakoras' printed substitute), "
      "flagged — 1 teaspoon on the record's own tsp portion, 1 g; the "
      "pakoras complete; the parathas' ¼ teaspoon reads the same key",
      () async {
        final (db, _, r) = await d.computed(
          '1137-pakoras-south-asian-spiced-vegetable-fritters.yaml',
        );
        expect(nutritionLines(r)[6].raw, '1 teaspoon ajwain');
        expect(await _seen(db, r, 6), (
          'Spices, thyme, dried',
          1.0,
          '1 teaspoon · USDA portion · approximation (counted as Spices, '
              'thyme, dried)',
        ));
        expect(_label(db, r), ('complete', '212.27', 15, 15));
        final parathas = loadCorpusRecipe(
          '1139-alu-parathas-punjabi-potato-stuffed-griddle-breads.yaml',
        );
        final line = nutritionLines(parathas)[8];
        expect(line.raw, '¼ teaspoon ajwain');
        expect(rankAsFor(normalizeItem(lineItemOf(line))), (
          query: 'spices thyme dried',
          answer: 'dried thyme',
        ));
        expect(approximationRecords['ajwain'], 170938);
      },
    );

    test(
      'M4: "1½–2 ounds" is read as pounds — the amounts, item and prep '
      'the leg quarters line parses, the raw text as the book prints it; '
      '1¾ lb × 453.59 × 0.74 edible = 587.40 g; the label complete',
      () async {
        final (db, _, r) = await d.computed(
          '0125-braised-chicken-with-mustard-and-herbs.yaml',
        );
        final line = nutritionLines(r)[1];
        expect(
          line.raw,
          startsWith('1½–2 ounds bone-in split chicken breasts'),
        );
        expect(
          (
            line.item,
            line.prep,
            [
              for (final a in line.amounts)
                '${a.measure} ${a.quantity} ${a.unit}',
            ].join(', '),
          ),
          (
            'bone-in split chicken breasts',
            'trimmed and each cut crosswise into 2 pieces of equal mass',
            'Measure.weight 1 1/2–2 pound',
          ),
        );
        final row = d.rowOf(db, r, 1);
        expect(row.raw, line.raw);
        final (name, grams, basis) = await _seen(db, r, 1);
        expect(
          (name, (grams! as num).toStringAsFixed(2), basis),
          (
            'Chicken, breast, meat and skin, raw',
            '587.40',
            'from 1 1/2–2 pound (the midpoint) × 0.74 edible · approximate (USDA '
                'AH-102 item 584: chicken breast, raw → meat and skin 74 % '
                '(59–84))',
          ),
        );
        expect(_label(db, r), ('complete', '546.64', 14, 14));
      },
    );

    test('M5: the five wrong-food items land no_match with no record shown '
        'and no search sent; the label keeps its figures; a person can '
        'still pick a food on such a line', () async {
      for (final (file, p, raw, kcal) in [
        (
          '1070-vospov-kofte-red-lentil-kofte.yaml',
          17,
          '1 teaspoon ground sumac',
          '569.56',
        ),
        (
          '1163-struffoli-neapolitan-honey-balls.yaml',
          12,
          '8 candied cherries (optional)',
          '640.51',
        ),
        (
          '0905-chocolate-volcano-cakes-with-espresso-ice-cream.yaml',
          1,
          '1½ tablespoons finely ground espresso beans',
          // RE-PIN (Matcher v151, lane c): |4's 8 ounces bittersweet on SR
          // 170272, 226.80 g × 33 / 100 ÷ 8 = 9.36 — was 678.50.
          '687.86',
        ),
        (
          '1193-crispy-tempeh-with-sambal-sauce.yaml',
          3,
          '2 teaspoons shrimp paste',
          '323.72',
        ),
      ]) {
        final (db, _, r) = await d.computed(file);
        final line = nutritionLines(r)[p];
        final item = normalizeItem(lineItemOf(line));
        expect(line.raw, raw, reason: file);
        expect(noFdcRecordItems, contains(item), reason: file);
        final row = d.rowOf(db, r, p);
        expect(
          (row.fdcId, row.description, row.status, row.grams, _bucket(row)),
          (
            null,
            'No FoodData Central match',
            'unmatched',
            null,
            MatchBucket.noMatch,
          ),
          reason: file,
        );
        expect(
          db.fdcSearchCacheGet(searchQueryFor(item)),
          isNull,
          reason: file,
        );
        expect(_label(db, r).$1, 'partial', reason: file);
        expect(_label(db, r).$2, kcal, reason: file);
      }
      // Lahmajun's line: its recipe does not compute on the fixtures.
      expect(
        noFdcRecordItems,
        contains(normalizeItem('mild biber salçası')),
      );
      // The pick: FNDDS 2706366 "Shrimp, dried" on the shrimp paste line.
      final (db, _, r) = await d.computed(
        '1193-crispy-tempeh-with-sambal-sauce.yaml',
      );
      await applyMatchOverride(db, _fx, r, 3, {
        'raw': nutritionLines(r)[3].raw,
        'fdc_id': 2706366,
      });
      final picked = d.rowOf(db, r, 3);
      expect((picked.status, picked.fdcId), ('overridden', 2706366));
      expect((await _seen(db, r, 3)).$1, 'Shrimp, dried');
    });

    test(
      'M6: the mousse cake\'s amount-less "Shaved chocolate or cocoa powder" '
      "reads the 'dark chocolate' answer under its own words — SR 170271 "
      'first (0.866667), the first food; no amount, so 0 g',
      () async {
        final line = nutritionLines(
          loadCorpusRecipe('0903-triple-chocolate-mousse-cake.yaml'),
        )[17];
        expect(
          line.raw,
          'Shaved chocolate or cocoa powder, for serving (optional)',
        );
        expect(line.amounts, isEmpty);
        final search = rankAsFor(normalizeItem(lineItemOf(line)))!;
        expect(search, (query: 'dark chocolate', answer: 'dark chocolate'));
        final ranked = rankCandidates(
          search.query,
          await _fx.search(search.answer),
        );
        expect(
          (
            ranked.first.candidate.fdcId,
            ranked.first.confidence.toStringAsFixed(6),
          ),
          (170271, '0.866667'),
        );
      },
    );
  });
}
