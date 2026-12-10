// Matcher v138, lane G (2026-12-09; KNOWN-GAPS L23 and L25, the
// orchestrator's ruling under the owner's standing matcher authorization):
// G1 — fava in the pod weighed shelled: `produceYields` gains the in-pod
// fava record 168574 'shelled' 0.34 (USDA AH-102 item 407, broadbeans, raw
// → shelled beans 34 % (31–36); transcribed on disk since 2026-11-17).
// G2 — canned butter beans weighed drained: `cannedBeanShares` gains FNDDS
// 2709850 "Lima beans, from canned" at ruling (b)'s median (a seventh
// record: its own cup is 185 g, a cup of drained beans), and
// `_keepsBeanLiquid` no longer reads a MEASURED reserve ("2 tablespoons
// liquid reserved") as keeping the can's liquid.
//
// Each row is a real corpus line alone in its recipe (the real steps and
// prep notes), matched and computed on the recorded fixtures; every grams
// value is the cache-only replay's (rp43 on the deployed library, the v138
// lane-G tree): exactly these three rows move. Hand derivations (grams.dart's
// 453.592 g a pound, 28.3495 g an ounce):
//   fava|3 "1 pound fava beans, shelled (1 cup)": 453.592 × 0.34 = 154.22
//     (was 453.59).
//   succotash|0, paella-de-verduras|11 "1 (15-ounce) can butter beans, …":
//     425.24 × 0.610 = 259.40 (was 425.24).
// Corpus-backed tests skip without SALT_CORPUS_DIR; every corpus read sits
// inside a test body.
// ignore_for_file: lines_longer_than_80_chars
import 'dart:io';

import 'package:salt_server/src/db/salt_database.dart';
import 'package:salt_server/src/nutrition/engine.dart';
import 'package:salt_server/src/nutrition/grams.dart';
import 'package:salt_shared/salt_shared.dart';
import 'package:test/test.dart';

import 'support/corpus.dart';
import 'support/fdc_fixtures.dart';

const _median =
    "× 0.610 drained · approximate (drained weight: the median of FDC's three canned-bean pairs, 0.610)";

/// [file]'s line at [position], alone in a recipe with its steps and prep
/// notes, matched and computed on the fixtures: (record, gram source,
/// grams to 2 dp, hold, basis), and the line's raw.
Future<(String, (int?, String?, String?, String?, String?))> _row(
  String file,
  int position,
) async {
  final from = loadCorpusRecipe(file);
  final line = nutritionLines(from)[position];
  final dir = Directory.systemTemp.createTempSync('salt-v138g');
  addTearDown(() => dir.deleteSync(recursive: true));
  final db = SaltDatabase.open('${dir.path}/salt.db');
  addTearDown(db.dispose);
  db.upsertSource(slug: 'src', name: 'Test', type: 'book');
  final recipe = Recipe(
    id: 'r',
    title: 'r',
    slug: 'r',
    source: const RecipeSource(name: 'Test', type: 'book'),
    prepNotes: from.prepNotes,
    steps: from.steps,
    ingredients: [
      IngredientGroup(items: [line]),
    ],
  );
  db.upsertRecipe(recipe, sourceSlug: 'src', contentHash: 'hr');
  await matchAndCompute(db, FixtureProvider(pending: pendingSearches), recipe);
  final row = db.ingredientMatchesFor('r').single;
  return (
    line.raw,
    (
      row.fdcId,
      row.gramSource,
      row.grams?.toStringAsFixed(2),
      row.hold,
      gramBasisFor(db, line, row, recipe: db.recipeByIdOrSlug('r')!.recipe),
    ),
  );
}

void main() {
  group('v138 lane G', skip: skipIfNoCorpus, () {
    // G1: the real row — the in-pod fava record reads its 'shelled' row.
    test('G1: fava|3 "1 pound fava beans, shelled" counts AH-102 item 407 '
        '(453.59 → 154.22 g)', () async {
      expect(
        await _row(
          '0680-fava-beans-with-artichokes-asparagus-and-peas.yaml',
          3,
        ),
        (
          '1 pound fava beans, shelled (1 cup)',
          (
            168574,
            'weight',
            '154.22',
            null,
            'from 1 pound × 0.34 edible · approximate (USDA AH-102 item 407: broadbeans, raw → shelled beans 34 % (31–36))',
          ),
        ),
      );
    });
    // G1's neighbour: the same recipe's shelled peas keep their own row.
    test('G1 neighbour: fava|10 "1 pound fresh peas, shelled" stays on '
        'item 1751 (172.36 g)', () async {
      expect(
        await _row(
          '0680-fava-beans-with-artichokes-asparagus-and-peas.yaml',
          10,
        ),
        (
          '1 pound fresh peas, shelled (1¼ cups)',
          (
            2709797,
            'weight',
            '172.36',
            null,
            'from 1 pound × 0.38 edible · approximate (USDA AH-102 item 1751: peas, green, immature, raw, in pods → shelled 38 % (20–80))',
          ),
        ),
      );
    });

    // G2: the two real butter-bean rows — the median, and the measured
    // reserve no longer keeps the whole can.
    test('G2: paella-de-verduras|11 "1 (15-ounce) can butter beans, rinsed" '
        'counts the median (425.24 → 259.40 g)', () async {
      expect(
        await _row(
          '1074-paella-de-verduras-cauliflower-and-bean-paella.yaml',
          11,
        ),
        (
          '1 (15-ounce) can butter beans, rinsed',
          (
            2709850,
            'weight',
            '259.40',
            null,
            'from the printed weight $_median',
          ),
        ),
      );
    });
    test('G2: modern-succotash|0 "…, 2 tablespoons liquid reserved, rinsed" '
        'counts the median (425.24 → 259.40 g)', () async {
      expect(
        await _row('0677-modern-succotash.yaml', 0),
        (
          '1 (15-ounce) can butter beans, 2 tablespoons liquid reserved, rinsed',
          (
            2709850,
            'weight',
            '259.40',
            null,
            'from the printed weight $_median',
          ),
        ),
      );
    });
    // G2's neighbour: an UNMEASURED reserve still keeps the whole can.
    test('G2 neighbour: acquacotta|9 "drained with liquid reserved" keeps the '
        'whole can (850.49 g)', () async {
      expect(
        await _row(
          '0405-acquacotta-tuscan-white-bean-and-escarole-soup.yaml',
          9,
        ),
        (
          '2 (15-ounce) cans cannellini beans, drained with liquid reserved, rinsed',
          (2644287, 'weight', '850.49', null, '2 × 425 g (printed weight)'),
        ),
      );
    });
    // G2's reader on every real bean-can line that names its liquid (the
    // brief's MUST-NOT list): only the measured reserve flips.
    test('G2: keepsWholeCan on the real bean-can lines that name their '
        'liquid', () {
      final raws = [
        for (final (file, position) in [
          ('0677-modern-succotash.yaml', 0),
          ('0405-acquacotta-tuscan-white-bean-and-escarole-soup.yaml', 9),
          ('1096-chana-masala.yaml', 11),
          ('0340-pasta-e-ceci-pasta-with-chickpeas.yaml', 10),
          (
            '1075-espinacas-con-garbanzos-andalusian-spinach-and-chickpeas.yaml',
            1,
          ),
          ('0429-garlicky-shrimp-tomato-and-white-bean-stew.yaml', 8),
        ])
          nutritionLines(loadCorpusRecipe(file))[position].raw,
      ];
      expect(
        {for (final raw in raws) raw: keepsWholeCan(raw)},
        {
          '1 (15-ounce) can butter beans, 2 tablespoons liquid reserved, rinsed':
              false,
          '2 (15-ounce) cans cannellini beans, drained with liquid reserved, rinsed':
              true,
          '2 (15-ounce) cans chickpeas, undrained': true,
          '2 (15-ounce) cans chickpeas (do not drain)': true,
          // The half rule: neither counts whole.
          '2 (15-ounce) cans chickpeas (1 can drained, 1 can undrained)': false,
          '2 (15-ounce) cans cannellini beans (1 can drained and rinsed, 1 can left undrained)':
              false,
        },
      );
    });
  });
  test('G2: 2709850 sits at the canned-bean median', () {
    expect(cannedBeanShares[2709850]?.share, cannedBeanMedian);
  });
}
