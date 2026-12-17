// Matcher v147, lane G (2026-12-16): lines on the right food that had no
// weight, each weighed from a source the tables already take — a maker's
// label through an FDC Branded record for a printed volume or count (the
// owner's Q11 standing rule), another USDA record's piece portion (the
// turnip's and the kiwi's form), the corpus's own print (the grated Parmesan
// figure), a volume sibling (the pistachio's form) — and three re-points
// onto cached answers (malted milk powder, nori / gim, xanthan gum).
// (grams.dart `_densities`, `_approximateDensities`, `_pieceWeights`,
// `_approximatePieces`, `_unsizedPieces`, `_pieceLookup`'s runs, the grated
// form, `volumeSiblings`; matcher.dart `_rankAs`, `approximationRecords`.)
// Each row is a real corpus line computed alone on the recorded fixtures
// (three foods and three searches added with tool/record_fdc_fixtures.dart
// --from-db from the v147 library copy: 168147, 170571, 2685572; 'vital
// wheat gluten', 'bok choy', 'heads baby bok choy'), at the record, grams, bucket and basis the
// cache-only replay of that library derives. G3's chocolate is weighed on
// its recorded search hit (170271's detail is not recorded: it would move
// the shared contract goldens' bundt cake). Every corpus read sits in a test
// body: each test skips without SALT_CORPUS_DIR.
// ignore_for_file: lines_longer_than_80_chars
import 'dart:io';

import 'package:salt_server/src/db/salt_database.dart';
import 'package:salt_server/src/nutrition/engine.dart';
import 'package:salt_server/src/nutrition/grams.dart';
import 'package:salt_server/src/nutrition/matcher.dart';
import 'package:salt_shared/salt_shared.dart';
import 'package:test/test.dart';

import 'support/corpus.dart';
import 'support/fdc_fixtures.dart';

const _approx = ' · approximate (';

const _tiramisu = (
  '0910-tiramisu.yaml',
  10,
  '¼ cup grated semisweet or bittersweet chocolate (optional)',
);
const _shortbread = (
  '0847-millionaires-shortbread.yaml',
  10,
  '8 ounces bittersweet chocolate (6 ounces chopped fine, 2 ounces grated)',
);

/// (corpus file, position, raw, fdc id, grams, bucket, basis).
const List<(String, int, String, int?, String?, String, String?)> _rows = [
  // G1: the labels' tablespoon, 9 g: 4 × 4.92892 mL × 9 / 14.7868 = 12.
  (
    '0810-new-york-bagels.yaml',
    3,
    '4 teaspoons vital wheat gluten',
    168147,
    '12.00',
    'counted',
    '4 teaspoon ≈ 20 mL${_approx}vital wheat gluten labels (FDC Branded 2102078 Arrowhead Mills, 2395735 King Arthur): 1 tablespoon = 9 g)',
  ),
  // G2: was the prepared chocolate drink 174867, no grams; Carnation's 3
  // tablespoons = 21 g.
  (
    '1150-deluxe-blueberry-pancakes.yaml',
    2,
    '3 tablespoons malted milk powder',
    173220,
    '21.00',
    'counted',
    '3 tablespoon ≈ 44 mL${_approx}malted milk labels (FDC Branded 2778416, 2731693, 2265424 Carnation): 3 tablespoons = 21 g)',
  ),
  // G4: the piece table's cinnamon stick.
  (
    '0493-sous-vide-cochinita-pibil.yaml',
    4,
    '1 (4-inch) stick canela cinnamon',
    171320,
    '3.00',
    'counted',
    '1 stick × 3 g each',
  ),
  // G5: 12 × SR 168431's 'leaf outer' 17 g.
  (
    '0510-goi-cuo-n-vietnamese-summer-rolls.yaml',
    16,
    '12 leaves red or green leaf lettuce, thick ribs removed',
    2346390,
    '204.00',
    'counted',
    "12 leaves × 17 g each${_approx}SR 168431's 'leaf outer' portion read as one leaf)",
  ),
  // G6: SR 170390's one head, 840 g, read for a small one (the kiwi's form).
  (
    '0528-stir-fried-chicken-with-bok-choy-and-crispy-noodle-cake.yaml',
    20,
    '1 small head bok choy, stalks cut on the bias into ¼-inch pieces and greens cut into ½-inch strips',
    2685572,
    '840.00',
    'counted',
    '1 × 840 g each${_approx}one head, SR 170390: 840 g; no small size published)',
  ),
  // G7: 4 × FNDDS 2709955's '1 whole' 100 g.
  (
    '0006-hearty-beef-and-vegetable-stew.yaml',
    15,
    '4 parsnips, peeled, halved lengthwise, and sliced 1 inch thick',
    2747659,
    '400.00',
    'counted',
    "4 × 100 g each${_approx}FNDDS 2709955's '1 whole' portion read as one parsnip)",
  ),
  // G8: SR 170571's 'cup, halves and whole' 137 g.
  (
    '1186-ultimate-veggie-burgers.yaml',
    9,
    '1 cup raw cashews',
    2515374,
    '137.00',
    'counted',
    '1 cup · USDA portion of "Nuts, cashew nuts, dry roasted, without salt added"',
  ),
  // G9: was unmatched; FNDDS 2709988 at the labels' sheet.
  (
    '0061-chilled-soba-noodles-with-cucumber-snow-peas-and-radishes.yaml',
    1,
    '1 (8-inch square) sheet nori (optional)',
    2709988,
    '2.50',
    'counted',
    '1 sheet × 2.5 g each${_approx}nori labels: 1 sheet = 2.5 g (FDC Branded 2488997 and four more; all nine whole-sheet labels print 2.1–2.8 g))',
  ),
  (
    '1094-kimchi-bokkeumbap-kimchi-fried-rice.yaml',
    0,
    '1 (8-inch square) sheet gim',
    2709988,
    '2.50',
    'counted',
    '1 sheet × 2.5 g each${_approx}nori labels: 1 sheet = 2.5 g (FDC Branded 2488997 and four more; all nine whole-sheet labels print 2.1–2.8 g))',
  ),
  // G10: 6 quarter cups × 47 g, on the pearled record, flagged.
  (
    '0412-parmesan-farrotto.yaml',
    0,
    '1½ cups whole farro',
    2710828,
    '282.00',
    'counted',
    '1 1/2 cup ≈ 355 mL${_approx}whole grain emmer farro labels (FDC Branded 1852515, 2014536 Bluebird Grain): ¼ cup = 47 g) · approximation (counted as Farro, pearled, dry, raw)',
  ),
  (
    '0717-simple-farro.yaml',
    0,
    '1½ cups whole farro, rinsed',
    2710828,
    '282.00',
    'counted',
    '1 1/2 cup ≈ 355 mL${_approx}whole grain emmer farro labels (FDC Branded 1852515, 2014536 Bluebird Grain): ¼ cup = 47 g) · approximation (counted as Farro, pearled, dry, raw)',
  ),
  // G11: was "Chewing gum"; 3.6967 mL × 9 / 14.7868 = 2.25, flagged.
  (
    '0819-gluten-free-chocolate-chip-cookies.yaml',
    2,
    '¾ teaspoon xanthan gum',
    169045,
    '2.25',
    'counted',
    "3/4 teaspoon ≈ 4 mL${_approx}xanthan gum labels (FDC Branded 2287701 Hodgson Mill, 2014723 Bob's Red Mill and two more): 1 tablespoon = 9 g) · approximation (counted as Gums, seed gums (includes locust bean, guar))",
  ),
];

/// The neighbours each item must not move, at their base rows.
const List<(String, int, String, int?, String?, String, String?)> _kept = [
  // G4: a stick of butter keeps its record's own 'stick'.
  (
    '0884-classic-yellow-layer-cake-with-vanilla-buttercream.yaml',
    13,
    '4 sticks unsalted butter, cut into chunks and softened',
    173430,
    '452.00',
    'counted',
    '4 stick · USDA portion',
  ),
  // G6: a printed weight.
  (
    '1087-dan-dan-mian-sichuan-noodles-with-chili-sauce-and-pork.yaml',
    11,
    '2 small heads baby bok choy (about 3 ounces each)',
    2685572,
    '170.10',
    'counted',
    '2 × 85 g (printed weight)',
  ),
  // G7: a weighed parsnip line.
  (
    '0143-best-roast-chicken-with-root-vegetables.yaml',
    5,
    '12 ounces parsnips, peeled, halved crosswise, thick ends halved lengthwise',
    2747659,
    '340.19',
    'counted',
    'from 12 ounce',
  ),
];

void main() {
  SaltDatabase tempDb() {
    final dir = Directory.systemTemp.createTempSync('salt-v147g');
    addTearDown(() => dir.deleteSync(recursive: true));
    final db = SaltDatabase.open('${dir.path}/salt.db');
    addTearDown(db.dispose);
    return db;
  }

  /// [file]'s corpus line at [position], checked against [raw].
  IngredientLine lineAt(String file, int position, String raw) {
    final line = nutritionLines(loadCorpusRecipe(file))[position];
    expect(line.raw, raw, reason: file);
    return line;
  }

  Future<void> expectRows(
    List<(String, int, String, int?, String?, String, String?)> rows,
  ) async {
    for (final (file, position, raw, fdcId, grams, bucket, basis) in rows) {
      final line = lineAt(file, position, raw);
      final db = tempDb()
        ..upsertSource(slug: 'src', name: 'Test', type: 'book');
      final recipe = Recipe(
        id: 'r',
        title: 'r',
        slug: 'r',
        source: const RecipeSource(name: 'Test', type: 'book'),
        ingredients: [
          IngredientGroup(items: [line]),
        ],
      );
      db.upsertRecipe(recipe, sourceSlug: 'src', contentHash: 'hr');
      await matchAndCompute(db, FixtureProvider(), recipe);
      final row = db.ingredientMatchesFor('r').single;
      expect(row.fdcId, fdcId, reason: '$file: $raw');
      expect(row.grams?.toStringAsFixed(2), grams, reason: raw);
      expect(
        matchBucketFor(
          status: row.status,
          fdcId: row.fdcId,
          grams: row.grams,
          confidence: row.confidence,
          hold: row.hold,
          gramSource: row.gramSource,
        ).wire,
        bucket,
        reason: raw,
      );
      expect(gramBasisFor(db, line, row), basis, reason: raw);
    }
  }

  test('each of the eleven items lands its corpus lines on the record, grams, '
      'bucket and basis the replay derives', () async {
    await expectRows(_rows);
  }, skip: skipIfNoCorpus);

  test(
    'G3: grated chocolate by volume weighs the corpus print (59.147 mL × '
    '28.35 / 118.29 = 14.18 g); a weighed grated line keeps its weight',
    () async {
      final food = (await FixtureProvider().search(
        'dark or dark chocolate',
      )).firstWhere((c) => c.fdcId == 170271).toFood();
      GramResolution? on((String, int, String) at) {
        final line = lineAt(at.$1, at.$2, at.$3);
        return resolveGrams(
          amounts: line.amounts,
          food: food,
          normalizedItem: normalizeItem(lineItemOf(line)),
          raw: line.raw,
        );
      }

      final grated = on(_tiramisu)!;
      expect(grated.grams.toStringAsFixed(2), '14.18');
      expect(
        grated.basis,
        "1/4 cup ≈ 59 mL · grated, at ATK's printed 1 ounce = ½ cup",
      );
      expect(on(_shortbread)!.grams.toStringAsFixed(2), '226.80');
    },
    skip: skipIfNoCorpus,
  );

  test('the neighbours keep their rows', () async {
    await expectRows(_kept);
  }, skip: skipIfNoCorpus);
}
