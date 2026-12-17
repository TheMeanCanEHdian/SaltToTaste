// Matcher v150, lane G (2026-12-17): the right weight for lines on the
// right food that the third label check found weighed wrong — the corpus's
// own print (the ½-inch bread cubes, ditalini), a maker's label through an
// FDC Branded record (phyllo sheets, steel-cut oats, orzo: the owner's Q11
// standing rule), another USDA record of the same food (wild rice's raw
// cup, the leek's raw cup, the 8-inch flour tortilla by area) and the
// record's own '1 thin slice' over its '1 surface inch' (prosciutto).
// (grams.dart `_densities`, `_approximateDensities`, the set of keys whose
// print goes before the record's cup, `_pieceWeights`, `_approximatePieces`,
// `_portionServingWords`, `_perArea`, `volumeSiblings`; engine.dart
// `lineGrams`.) Each row is a real corpus line computed alone on the
// recorded fixtures, at the record, grams, bucket and basis the cache-only
// replay of the v150 library derives. Every corpus read sits in a test
// body: each test skips without SALT_CORPUS_DIR.
// ignore_for_file: lines_longer_than_80_chars
import 'dart:convert';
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
const _leekCup =
    ' · USDA portion of "Leeks, (bulb and lower leaf-portion), raw" · nutrients of "Leeks, (bulb and lower leaf-portion), raw"';
const _tortilla =
    ' g per surface inch)${_approx}FDC: 1 Mission flour tortilla (8 inch) = 51 g, π × ';
const _phyllo =
    '${_approx}Athens label: 5 sheets = 57 g (FDC Branded 2679563; two Wegmans labels print 4 sheets = 50 g))';

/// (corpus file, position, raw, fdc id, grams, bucket, basis). A position
/// of -1 finds the line in the recipe's subsections.
const List<(String, int, String, int?, String?, String, String?)> _rows = [
  // 1: 2 cups × 236.588 mL × 1.5 × 453.592 / (12 × 236.588) = 113.40.
  (
    '0015-carrot-ginger-soup.yaml',
    -1,
    '3 large slices high-quality sandwich bread, cut into ½-inch cubes (about 2 cups)',
    174924,
    '113.40',
    'counted',
    '2 cup ≈ 473 mL${_approx}ATK: 1½ pounds high-quality white sandwich bread, cut into ½-inch cubes ≈ 12 cups)',
  ),
  // 2: '1 thin slice' 9.2 g × 4, never '1 surface inch' 0.35 g.
  (
    '0628-grilled-stuffed-chicken-breasts-with-prosciutto-and-fontina.yaml',
    6,
    '4 thin slices prosciutto',
    2705879,
    '36.80',
    'counted',
    '4 · USDA per-item weight',
  ),
  // 3: raw SR 169246 'cup' 89 g, not FNDDS 2709935's cooked '1 cup' 170 g.
  (
    '0268-cod-baked-in-foil-with-leeks-and-carrots.yaml',
    7,
    '2 medium leeks, white and light green parts halved lengthwise, washed, and cut into matchsticks (about 2 cups)',
    2709935,
    '178.00',
    'counted',
    '2 cup$_leekCup',
  ),
  (
    '0448-french-style-stuffed-chicken-breasts.yaml',
    3,
    '1 small leek, white part only, chopped and rinsed thoroughly (about 1 cup)',
    2709935,
    '89.00',
    'counted',
    '1 cup$_leekCup',
  ),
  (
    '0450-chicken-bouillabaisse.yaml',
    3,
    '1 large leek (white and light green parts only), halved lengthwise, rinsed, and sliced thin (about 1 cup)',
    2709935,
    '89.00',
    'counted',
    '1 cup$_leekCup',
  ),
  // 4: 14 × 57 / 5 = 159.60; 10 × 11.4 = 114.00.
  (
    '0956-apple-strudel.yaml',
    9,
    '14 (14 by 9-inch) phyllo sheets, thawed',
    172791,
    '159.60',
    'counted',
    '14 × 11.4 g each$_phyllo',
  ),
  (
    '0957-easy-apple-strudel.yaml',
    11,
    '10 (14 by 9-inch) sheets phyllo, thawed',
    172791,
    '114.00',
    'counted',
    '10 sheet × 11.4 g each$_phyllo',
  ),
  // 5: 4 × 40 g.
  (
    '0775-ten-minute-steel-cut-oatmeal.yaml',
    1,
    '1 cup steel-cut oats',
    2346397,
    '160.00',
    'counted',
    '1 cup ≈ 237 mL${_approx}steel-cut oats labels (FDC Branded 2285250 Quaker, 2033575 365 Everyday Value; the modal of sixteen ¼-cup labels, 36–84 g): ¼ cup = 40 g)',
  ),
  // 6: 226.796 / 1.5 = 151.20; ½ cup × 194 = 97.00.
  (
    '0402-italian-wedding-soup.yaml',
    22,
    '1 cup ditalini pasta',
    169736,
    '151.20',
    'counted',
    '1 cup ≈ 237 mL${_approx}ATK: 8 ounces ditalini = 1½ cups)',
  ),
  (
    '0026-harira-moroccan-lentil-and-chickpea-soup.yaml',
    17,
    '½ cup orzo',
    169736,
    '97.00',
    'counted',
    '1/2 cup ≈ 118 mL${_approx}orzo labels (FDC Branded 2616364 Riviana, 2484513 Wegmans; the median of six dry orzo labels, 55–56 g printed as ¼ to ½ cup): 1 cup = 194 g)',
  ),
  // 7: π × 4² × 1.0146 = 51.00 each; the 6-inch π × 3² × 1.0146 = 28.69,
  // × 10 (8–12).
  (
    '0472-quesadillas.yaml',
    0,
    '2 (8-inch) flour tortillas',
    2707824,
    '102.00',
    'counted',
    '2 × 51.00 g each (8-inch round: 50.27 sq in × 1.0146${_tortilla}4²)',
  ),
  (
    '0484-grilled-chicken-fajitas.yaml',
    11,
    '8–12 (6-inch) flour tortillas',
    2707824,
    '286.87',
    'counted',
    '8–12 × 28.69 g each (6-inch round: 28.27 sq in × 1.0146${_tortilla}3²)',
  ),
  // 8: SR 169726's raw 'cup' 160 g.
  (
    '0018-wild-rice-and-mushroom-soup.yaml',
    7,
    '1 cup wild rice',
    2710821,
    '160.00',
    'counted',
    '1 cup ≈ 237 mL',
  ),
];

/// The neighbours each rule must not reach, at their v149 rows.
const List<(String, int, String, int?, String?, String, String?)> _kept = [
  // 1: the ¼-inch cut keeps the record's 'cup, cubes' 35 g.
  (
    '0207-stuffed-pork-chops.yaml',
    12,
    '2 slices high-quality white sandwich bread, cut into ¼-inch cubes (about 2 cups)',
    174924,
    '70.00',
    'counted',
    '2 cup · USDA portion',
  ),
  // 2: a slice unit and an 8-inch pita keep theirs.
  (
    '1129-beef-wellington.yaml',
    16,
    '12 slices prosciutto',
    2705879,
    '110.40',
    'counted',
    '12 slice · USDA portion',
  ),
  (
    '0636-grilled-chicken-souvlaki.yaml',
    16,
    '4 (8-inch) pitas',
    2707616,
    '402.12',
    'counted',
    "4 × 100.53 g each (8-inch round: 50.27 sq in × 2 g per surface inch)${_approx}derived from USDA FNDDS 2707616 '1 surface inch' 2 g × the printed diameter's area, π × 4²)",
  ),
  // 3: a leek weight keeps the record's AH-102 yield; a counted leek its
  // piece.
  (
    '0021-rustic-potato-leek-soup.yaml',
    1,
    '4–5 pounds leeks, white and light green parts only, halved lengthwise, sliced crosswise 1 inch thick, and rinsed thoroughly (about 11 cups)',
    2709935,
    '898.11',
    'counted',
    null,
  ),
  (
    '0017-creamy-cauliflower-soup.yaml',
    2,
    '1 leek, white and light green parts only, halved lengthwise, sliced thin, and washed thoroughly',
    2709935,
    '89.00',
    'counted',
    null,
  ),
  // 6: another shape keeps the record's median cup.
  (
    '0029-soupe-au-pistou-provencal-vegetable-soup.yaml',
    12,
    '½ cup orecchiette or other short pasta',
    169736,
    '45.50',
    'counted',
    '1/2 cup · USDA portion',
  ),
];

void main() {
  SaltDatabase tempDb() {
    final dir = Directory.systemTemp.createTempSync('salt-v150g');
    addTearDown(() => dir.deleteSync(recursive: true));
    final db = SaltDatabase.open('${dir.path}/salt.db');
    addTearDown(db.dispose);
    return db;
  }

  IngredientLine lineAt(String file, int position, String raw) {
    final recipe = loadCorpusRecipe(file);
    final line = position >= 0
        ? nutritionLines(recipe)[position]
        : [
            for (final s in recipe.subsections)
              for (final g in s.ingredients ?? const <IngredientGroup>[])
                ...g.items,
          ].firstWhere((l) => l.raw == raw);
    expect(line.raw, raw, reason: file);
    return line;
  }

  Future<void> expectRows(
    List<(String, int, String, int?, String?, String, String?)> rows, {
    int? cached,
  }) async {
    for (final (file, position, raw, fdcId, grams, bucket, basis) in rows) {
      final line = lineAt(file, position, raw);
      final db = tempDb()
        ..upsertSource(slug: 'src', name: 'Test', type: 'book');
      if (cached != null) {
        final food = (await FixtureProvider().food(cached))!;
        db.fdcFoodCachePut(cached, jsonEncode(food.toJson()));
      }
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
      if (basis != null) {
        expect(gramBasisFor(db, line, row), basis, reason: raw);
      }
    }
  }

  test('each item lands its corpus lines on the record, grams, bucket and '
      'basis the replay derives', () async {
    await expectRows(_rows);
  }, skip: skipIfNoCorpus);

  test('the neighbours keep their rows — with the raw leek 169246 cached, '
      'as in the library: a weight line never reads that sibling', () async {
    await expectRows(_kept, cached: 169246);
  }, skip: skipIfNoCorpus);

  test(
    "1: on SR 174924's detail (the library caches it; a line computed alone "
    'reads only the search hit), the ½-inch cubes weigh the print ahead of '
    "its 'cup, cubes' 35 g; the ¼-inch cut keeps that cup",
    () async {
      final bread = (await FixtureProvider().food(174924))!;
      GramResolution? on(String file, int position, String raw) {
        final line = lineAt(file, position, raw);
        return resolveGrams(
          amounts: line.amounts,
          food: bread,
          normalizedItem: normalizeItem(lineItemOf(line)),
          raw: line.raw,
        );
      }

      for (final (file, position, raw, _, grams, _, basis) in [
        _rows.first,
        _kept.first,
      ]) {
        final g = on(file, position, raw)!;
        expect(g.grams.toStringAsFixed(2), grams, reason: raw);
        expect(g.basis, basis, reason: raw);
      }
    },
    skip: skipIfNoCorpus,
  );

  test(
    "7: the 8-inch tortilla's own record, 175082, picked by a person weighs "
    "its tortillas as the row does, never the piece table's 26 g",
    () async {
      final mission = (await FixtureProvider().food(175082))!;
      for (final (file, position, raw, _, grams, _, basis) in _rows.where(
        (r) => r.$3.endsWith('flour tortillas'),
      )) {
        final line = lineAt(file, position, raw);
        final g = resolveGrams(
          amounts: line.amounts,
          food: mission,
          normalizedItem: normalizeItem(lineItemOf(line)),
          raw: line.raw,
        )!;
        expect(g.grams.toStringAsFixed(2), grams, reason: raw);
        expect(g.basis, basis, reason: raw);
      }
    },
    skip: skipIfNoCorpus,
  );
}
