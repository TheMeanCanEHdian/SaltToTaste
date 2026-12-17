// Matcher v149, lane P (grams.dart):
//   P1 a "plus <amount> … for <use>" part of the SAME food counts as those
//      words on a line of their own would (`_plusPartOf`): "plus 2
//      tablespoons for cooking" is 2 more tablespoons; a ranged part reads
//      its midpoint; a part naming a second food keeps no part.
//   P2 blanched sliced or slivered almonds by the cup weigh on SR 170567's
//      cut cup, the food staying SR 170568 (`volumeSiblings`, engine
//      `_cutOnSibling`); a printed weight and whole kernels keep their own.
//   P3 a leek's white and light green part reads AH-102's 44 % even when
//      the line also names its dark greens (`produceYieldOf`).
// Every valid input is a real corpus recipe on the recorded fixtures, or a
// line copied from one. Corpus-backed: every corpus read sits inside a test
// body; that group skips without SALT_CORPUS_DIR.
// ignore_for_file: lines_longer_than_80_chars
import 'package:salt_server/src/db/salt_database.dart';
import 'package:salt_server/src/handlers/nutrition_handlers.dart';
import 'package:salt_server/src/nutrition/engine.dart';
import 'package:salt_server/src/nutrition/grams.dart';
import 'package:salt_shared/salt_shared.dart';
import 'package:test/test.dart';

import 'nutrition_v25_decided_test.dart' as d;
import 'support/corpus.dart';
import 'support/fdc_fixtures.dart';

final _fx = FixtureProvider(pending: pendingSearches);

/// Line [p]'s (raw, record, grams %.2f, gram source) and the matches GET's
/// gram_basis.
Future<(String, int?, String?, String?, Object?)> _row(
  SaltDatabase db,
  Recipe r,
  int p,
) async {
  final row = d.rowOf(db, r, p);
  final body = await matchesBody(db, _fx, r);
  final m = ((body['items']! as List)[p] as Map)['match']! as Map;
  return (
    nutritionLines(r)[p].raw,
    row.fdcId,
    row.grams?.toStringAsFixed(2),
    row.gramSource,
    m['gram_basis'],
  );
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

void main() {
  test('P1: a part that says what it is for is a part of the same food; '
      'one naming a second food keeps none (corpus lines)', () {
    String? part(String raw) {
      final p = plusPartOf(raw);
      return p == null
          ? null
          : '${p.amount.quantity} ${p.amount.unit} "${p.text}" ${p.sameFood}';
    }

    // 0751|5, 0814|4, 0772|6, 1172|0: cut at the comma or the "for".
    expect(
      part(
        '2 tablespoons unsalted butter, melted, plus 2 tablespoons for cooking',
      ),
      '2 tablespoon "2 tablespoons" true',
    );
    expect(
      part('1½ cups (10½ ounces) sugar, plus ⅓ cup for rolling'),
      '1/3 cup "⅓ cup" true',
    );
    expect(
      part(
        '12 tablespoons (1½ sticks) unsalted butter, softened but still cool, cut into ½-inch cubes, plus 2 tablespoons softened butter, for greasing the pan',
      ),
      '2 tablespoon "2 tablespoons softened butter" true',
    );
    expect(
      part(
        '8 ounces fresh ginger, sliced thin, plus 4 tablespoons peeled and grated for serving',
      ),
      '4 tablespoon "4 tablespoons peeled and grated" true',
    );
    // 0083|7: a range reads its midpoint, as a line's range does.
    expect(
      part('1 cup beef broth, plus 1 to 2 cups for the sauce'),
      '1-2 cup "1 to 2 cups" true',
    );
    // 0731|2: whole parsley leaves for garnishing name a second food.
    expect(
      part(
        '1 tablespoon minced fresh parsley, plus 12 small whole parsley leaves for garnishing',
      ),
      isNull,
    );
  });

  group('Matcher v149 lane P', skip: skipIfNoCorpus, () {
    test('P1: french toast (0751|5) counts its cooking butter: 2 + 2 '
        'tablespoons at 14.18 g = 56.72 g (was 28.36); label 410.21 → 461.05 '
        '(+28.36 g × 7.17 kcal ÷ 4)', () async {
      final (db, _, r) = await d.computed('0751-french-toast.yaml');
      expect(await _row(db, r, 5), (
        '2 tablespoons unsalted butter, melted, plus 2 tablespoons for cooking',
        173430,
        '56.72',
        'density',
        '2 tablespoon ≈ 30 mL + 2 tablespoons',
      ));
      expect(_label(db, r), ('complete', '461.05', 8, 8));
    });

    test('P1: the Bundt pan\'s paste (0857|0, |1) counts as "1 tablespoon '
        'unsalted butter, melted, for the pan" (0766|0) does: 184.35 g and '
        '69.90 g; label 462.41 → 471.91', () async {
      final (db, _, r) = await d.computed(
        '0857-rich-chocolate-bundt-cake.yaml',
      );
      expect(await _row(db, r, 0), (
        '12 tablespoons (1½ sticks) unsalted butter, softened, plus 1 tablespoon, melted, for the pan',
        173430,
        '184.35',
        'density',
        '12 tablespoon ≈ 177 mL + 1 tablespoon',
      ));
      expect(await _row(db, r, 1), (
        '¾ cup natural cocoa powder, plus 1 tablespoon for the pan',
        169593,
        '69.90',
        'portion',
        '3/4 cup · USDA portion + 1 tablespoon',
      ));
      // RE-PIN (Matcher v151, lane c): 0857|2 "6 ounces bittersweet chocolate" on
      // SR 170272 (60-69 %), 170.10 g × (579 − 546) / 100 = 56.13 kcal ÷ 12
      // = 4.68 — was 471.91.
      expect(_label(db, r), ('complete', '476.59', 13, 13));
    });

    test("P1: pot roast (0083|7) adds its sauce broth at the range's "
        'midpoint, 1 + 1½ cups = 591.47 g, and (|8) its ¼ cup of sauce wine: '
        '175.67 g; label 595.93 → 607.28', () async {
      final (db, _, r) = await d.computed('0083-old-fashioned-pot-roast.yaml');
      expect(await _row(db, r, 7), (
        '1 cup beef broth, plus 1 to 2 cups for the sauce',
        171538,
        '591.47',
        'density',
        '1 cup ≈ 237 mL + 1 to 2 cups',
      ));
      expect((await _row(db, r, 8)).$3, '175.67');
      expect(_label(db, r), ('complete', '607.28', 13, 13));
    });

    test('P1: oxtail soup (1172|0) counts its 4 tablespoons of grated ginger '
        'for serving (12 tsp × 2 g = 24.00 g) beside the discarded bundle — '
        "v148's removedAromatic plus-part arm; label 647.26 → 652.06", () async {
      final (db, _, r) = await d.computed(
        '1172-multicooker-hawaiian-oxtail-soup.yaml',
      );
      expect(await _row(db, r, 0), (
        '8 ounces fresh ginger, sliced thin, plus 4 tablespoons peeled and grated for serving',
        169231,
        '24.00',
        'discarded',
        'removed and discarded (step 3): 8 ounces fresh ginger, sliced thin — only the rest counted',
      ));
      expect(_label(db, r), ('partial', '652.06', 12, 13));
    });

    test('P1: a counted part that says what it is for counts the line\'s own '
        'pieces: pissaladière (0439|12) lays 12 more anchovies on its tarts, '
        '(8 + 12) × 4 g = 80.00 g (was 32.00); label 338.80 → 355.60; one '
        'that says nothing stays out (0346|2: the 4 smashed cloves)', () async {
      final (db, _, r) = await d.computed('0439-pissaladiere.yaml');
      expect(await _row(db, r, 12), (
        nutritionLines(r)[12].raw,
        2706232,
        '80.00',
        'piece',
        '8 · USDA per-item weight + 12 fillets',
      ));
      expect(_label(db, r), ('complete', '355.60', 16, 16));
      final (db2, _, pasta) = await d.computed(
        '0346-garlicky-shrimp-pasta.yaml',
      );
      expect((await _row(db2, pasta, 2)).$3, '14.00');
    });

    test("chocolate chips by the cup weigh the corpus's print, 170 g a cup, "
        "never FNDDS 2710333's '1 cup' 225 g: 0923|1's ½ cup and 0820|8's "
        '"½ cup (3 ounces) … plus 1 cup"', () async {
      final chips = (await _fx.food(2710333))!;
      final (db, _, _) = await d.computed('0751-french-toast.yaml');
      String? grams(String file, int p) => lineGrams(
        db,
        nutritionLines(loadCorpusRecipe(file))[p],
        chips,
      )?.grams.toStringAsFixed(2);
      expect(
        grams('0923-chocolate-hazelnut-slow-cooker-bread-pudding.yaml', 1),
        '85.17',
      );
      expect(
        grams('0820-chocolate-chip-cookie-ice-cream-sandwiches.yaml', 8),
        '255.39',
      );
    });

    test("P1: a weight line's volume part fetches its record's detail "
        '(the print decides the fetch): chewy sugar cookies (0814|4) roll in '
        "⅓ cup more sugar at 746784's 'cup' 188 g, 297.67 + 62.67 = 360.34 g, "
        'on a fresh database as in the library', () async {
      final (db, _, r) = await d.computed('0814-chewy-sugar-cookies.yaml');
      expect(await _row(db, r, 4), (
        '1½ cups (10½ ounces) sugar, plus ⅓ cup for rolling',
        746784,
        '360.34',
        'weight',
        'from 10 1/2 ounce + ⅓ cup',
      ));
    });

    test("P2: blanched sliced almonds by the cup weigh on SR 170567's "
        "'cup, sliced' 92 g, both parts (0870|0: 1½ + ⅓ cup = 168.67 g, was "
        "265.83 on 'cup whole kernels' 145 g); slivered on 'cup, slivered' "
        '108 g (0126|11: 54.00 g, was 72.50); the food stays 170568', () async {
      final (db, _, r) = await d.computed('0870-best-almond-cake.yaml');
      expect(await _row(db, r, 0), (
        '1½ cups plus ⅓ cup blanched sliced almonds, toasted',
        170568,
        '168.67',
        'portion',
        '1 1/2 cup · USDA portion + ⅓ cup blanched sliced almonds of "Nuts, almonds"',
      ));
      expect(_label(db, r), ('complete', '490.51', 11, 11));
      final (db2, _, pollo) = await d.computed(
        '0126-pollo-en-pepitoria-spanish-braised-chicken-with-sherry-and-saffron.yaml',
      );
      expect(await _row(db2, pollo, 11), (
        '½ cup slivered blanched almonds, toasted',
        170568,
        '54.00',
        'portion',
        '1/2 cup · USDA portion of "Nuts, almonds"',
      ));
      expect(_label(db2, pollo), ('complete', '500.00', 15, 15));
    });

    test('P2: a printed weight keeps its grams, its "plus ⅓ cup" moves '
        '(0032|2: 248.06 + 30.67 = 278.72 g, was 296.39); "½ cup blanched '
        'almonds" (1000|4) and "½ cup (2¼ ounces) blanched slivered almonds" '
        '(0883|14) keep their own reading', () async {
      final (db, _, r) = await d.computed(
        '0032-spanish-chilled-almond-and-garlic-soup.yaml',
      );
      expect(await _row(db, r, 2), (
        '2½ cups (8¾ ounces) plus ⅓ cup sliced blanched almonds',
        170568,
        '278.72',
        'weight',
        'from 8 3/4 ounce + ⅓ cup sliced blanched almonds of "Nuts, almonds"',
      ));
      final blanched = (await _fx.food(170568))!;
      String? grams(String file, int p) {
        final g = lineGrams(
          db,
          nutritionLines(loadCorpusRecipe(file))[p],
          blanched,
        );
        return g == null ? null : '${g.grams.toStringAsFixed(2)} ${g.basis}';
      }

      expect(grams('1000-linzertorte.yaml', 4), '72.50 1/2 cup · USDA portion');
      expect(
        grams(
          '0883-classic-white-layer-cake-with-butter-frosting-and-raspberry-almond-filling.yaml',
          14,
        ),
        '63.79 from 2 1/4 ounce',
      );
    });

    test("P3: spring vegetable pasta's leek (0339|0) reads AH-102 item 1412's "
        '44 % — its dark greens only flavour the broth step 2 strains and '
        "discards: 680.39 × 0.44 = 299.37 g, as farmhouse soup's (0030|5) "
        'same words; label 857.14 → 799.02', () async {
      final (db, _, r) = await d.computed('0339-spring-vegetable-pasta.yaml');
      expect(await _row(db, r, 0), (
        nutritionLines(r)[0].raw,
        2709935,
        '299.37',
        'weight',
        'from 1 1/2 pound × 0.44 edible · approximate (USDA AH-102 item 1412: '
            'leeks, raw → bulb and lower leaf 44 % (35–58)) · nutrients of '
            '"Leeks, (bulb and lower leaf-portion), raw"',
      ));
      expect(_label(db, r), ('complete', '799.02', 15, 15));
      final leek = (await _fx.food(2709935))!;
      final farmhouse = nutritionLines(
        loadCorpusRecipe('0030-farmhouse-vegetable-and-barley-soup.yaml'),
      )[5].raw;
      expect(
        produceYieldOf(leek, nutritionLines(r)[0].raw),
        produceYieldOf(leek, farmhouse),
      );
    });
  });
}
