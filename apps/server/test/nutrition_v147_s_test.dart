// Matcher v147, lane S (2026-12-16): lines that name a second food and were
// held `second_food`, and the canned chipotle's weight.
//   S1 one canned chipotle in adobo = 15 g, the makers' labels (grams.dart
//      `_pieceWeights`, `_approximatePieces`); the dried chipotle keeps 4.6 g.
//   S2 the can's own adobo sauce is the can's food (grams.dart
//      `_plusPartOf`): both parts add on the one stand-in 171186, unheld.
//   S3/S4 a first part the steps discard by name ("Discard Parmesan rind",
//      "Remove bay leaf and parsley stems") leaves its second food's part
//      counted (engine.dart `_firstPartOf`, `_discardedByName`); 1082's
//      stems read the plant's answer (matcher.dart `_queryRewrites`).
// Every valid input is a real corpus recipe on the recorded fixtures; the
// label figures are the fixtures' (the library replay's are in the report).
// Corpus-backed: every corpus read sits inside a test body; the group skips
// without SALT_CORPUS_DIR.
// ignore_for_file: lines_longer_than_80_chars
import 'dart:convert';

import 'package:salt_server/src/db/salt_database.dart';
import 'package:salt_server/src/handlers/nutrition_handlers.dart';
import 'package:salt_server/src/nutrition/engine.dart';
import 'package:salt_server/src/nutrition/grams.dart';
import 'package:salt_shared/salt_shared.dart';
import 'package:test/test.dart';

import 'nutrition_v25_decided_test.dart' as d;
import 'nutrition_writepath_test.dart' as wp;
import 'support/corpus.dart';
import 'support/fdc_fixtures.dart';

final _fx = FixtureProvider(pending: pendingSearches);

const _labels =
    'approximate (chipotle in adobo labels (FDC Branded 2676978 La Costena, '
    '2580223 La Morena): 2 chiles = 30 g)';
const _standIn = 'approximation (counted as Sauce, hot chile, sriracha)';

/// The row as (status, record, grams 2 dp, source, hold).
(String, int?, String?, String?, String?) _row(IngredientMatchRow m) =>
    (m.status, m.fdcId, m.grams?.toStringAsFixed(2), m.gramSource, m.hold);

/// The matches GET's `gram_basis` of [r]'s line at [position].
Future<String?> _basis(SaltDatabase db, Recipe r, int position) async {
  final body = await matchesBody(db, _fx, r);
  final item = (body['items']! as List)
      .cast<Map<String, Object?>>()
      .singleWhere((i) => i['position'] == position);
  return (item['match']! as Map<String, Object?>)['gram_basis'] as String?;
}

/// The label of [id]: (status, kcal a serving, sodium a serving, counted).
(String?, double?, Object?, String) _label(SaltDatabase db, String id) {
  final n = db.nutritionFor(id)!;
  return (
    n.status,
    n.caloriesPerServing,
    ((jsonDecode(n.nutrientsJson) as Map)['sodium'] as Map)['amount'],
    '${n.matchedCount}/${n.totalCount}',
  );
}

// (file, section title or null, line, record, grams, source, basis, label).
// Base (v146, library replay): 0214§ 534.82 kcal partial (|1 no grams);
// 0272§ 433.07 partial (|1 held, no grams); 0403 |8 85.05 g weight held;
// 0482 |7 39.00 g held; 0582 |1 13.00 g held; 1082 |10 12.00 g held at
// 0.185.
const _oracle = [
  (
    '0214-roast-beef-tenderloin.yaml',
    'Chipotle and Garlic Butter with Lime and Cilantro',
    1,
    171186,
    // RE-PIN (v150): its ", with 1 teaspoon adobo sauce" counts as 0272's
    // "plus" does, 6.5 g (was 15.00 g; 548.77 kcal, 1493.05 mg).
    '21.50',
    'piece',
    '1 × 15 g each · $_labels + 1 teaspoon adobo sauce · $_standIn',
    ('complete', 554.82, 1631.11, '7/7'),
  ),
  (
    '0272-pan-roasted-halibut-steaks.yaml',
    'Chipotle-Garlic Butter with Lime and Cilantro',
    1,
    171186,
    '21.50',
    'piece',
    '1 × 15 g each · $_labels + 1 teaspoon adobo sauce · $_standIn',
    ('complete', 453.07, 1629.4, '7/7'),
  ),
  (
    '0403-italian-chicken-soup-with-parmesan-dumplings.yaml',
    null,
    8,
    170848,
    '85.05',
    'discarded',
    'removed and discarded (step 2): 1 Parmesan cheese rind — only the rest '
        'counted',
    ('complete', 389.39, 2547.65, '14/14'),
  ),
  (
    '0482-tinga-de-pollo-shredded-chicken-tacos.yaml',
    null,
    7,
    171186,
    '52.00',
    'portion',
    '2 tablespoon · USDA portion + 2 teaspoons adobo sauce · $_standIn',
    ('complete', 505.08, 617.19, '18/18'),
  ),
  (
    '0582-tacos-al-carbon-grilled-steak-tacos.yaml',
    null,
    1,
    171186,
    '19.50',
    'portion',
    '2 teaspoon · USDA portion + 1 teaspoon adobo sauce · $_standIn',
    ('complete', 605.36, 827.53, '11/11'),
  ),
  (
    '1082-pesce-allacqua-pazza-southern-italianstyle-poached-fish.yaml',
    null,
    10,
    2709796,
    '11.25',
    'discarded',
    'removed and discarded (step 3): 12 parsley stems — only the rest '
        'counted',
    // RE-PIN (v156 gate, 2026-12-28): |7 "8 ounces cherry or grape tomatoes,
    // halved" on the first food printed, SR 170457 (18 kcal a 100 g; the grape
    // tomatoes 321360 have 27): was 222.14, 659.42.
    ('complete', 217.03, 658.86, '11/11'),
  ),
];

void _rows() {
  for (final (file, title, p, fdc, grams, source, basis, label) in _oracle) {
    test('$file${title == null ? '' : ' § $title'} |$p: $grams g $source on '
        '$fdc, unheld — the engine row, the GET, the label; a Confirm keeps '
        'it', () async {
      final (db, _, host) = await d.computed(file);
      final r = title == null
          ? host
          : sectionRecipeOf(
              host,
              host.subsections.singleWhere((s) => s.title == title),
            );
      if (title != null) {
        await matchAndCompute(db, _fx, r);
      }
      expect(_row(d.rowOf(db, r, p)), ('auto', fdc, grams, source, null));
      expect(await _basis(db, r, p), basis);
      expect(_label(db, r.id), label);
      await applyMatchOverride(db, _fx, r, p, {
        'raw': nutritionLines(r)[p].raw,
        'confirmed': true,
      });
      expect(
        _row(d.rowOf(db, r, p)),
        ('confirmed', fdc, grams, source, null),
      );
      expect(await _basis(db, r, p), basis);
    });
  }
}

void _neighbours() {
  test('S1: "1 chipotle chile in adobo sauce, plus up to 1 tablespoon adobo '
      'sauce" (0473 |11) counts the chile alone, 15 g — "plus up to" is no '
      "second amount; 0141's dried chipotle keeps 4.6 g each", () async {
    for (final (file, raw, grams, basis) in [
      (
        '0473-tortilla-soup.yaml',
        '1 chipotle chile in adobo sauce, plus up to 1 tablespoon adobo sauce',
        '15.00',
        '1 × 15 g each · $_labels · $_standIn',
      ),
      (
        '0141-pollo-en-mole-poblano-chicken-in-puebla-style-mole.yaml',
        '½ dried chipotle chile, stemmed, seeded, and torn into ½-inch pieces (scant tablespoon)',
        '2.30',
        '1/2 × 4.6 g each · approximate (ATK: ½ dried chipotle chile ≈ a '
            'scant tablespoon)',
      ),
    ]) {
      final r = d.oneLine(file, raw);
      final db = wp.tempDb();
      wp.saveRecipe(db, r);
      await matchAndCompute(db, _fx, r);
      expect(d.rowOf(db, r, 0).grams?.toStringAsFixed(2), grams, reason: raw);
      expect(await _basis(db, r, 0), basis, reason: raw);
    }
  });
}

void _corpusless() {
  test("(corpusless) S2/S5: only the can's own sauce joins its food — the "
      'pickle-brine lines and the epazote line still name a second food', () {
    for (final raw in [
      '1 medium chipotle chile in adobo sauce, seeded and minced, plus 1 teaspoon adobo sauce',
      '2 tablespoons minced canned chipotle chile in adobo sauce plus 2 teaspoons adobo sauce',
      '2 teaspoons minced canned chipotle chile in adobo sauce, plus 1 teaspoon adobo sauce, divided',
    ]) {
      expect(plusPartOf(raw)!.sameFood, isTrue, reason: raw);
      expect(namesSecondFood(raw), isFalse, reason: raw);
    }
    for (final raw in [
      '1 cup pepperoncini, stemmed, plus 2 tablespoons reserved liquid',
      '¼ cup chopped pickled hot cherry peppers, plus ¼ cup brine',
      '6 tablespoons minced cornichons plus 1 teaspoon brine',
      '1½ teaspoons finely chopped dill pickles plus ½ teaspoon brine',
      '1½ teaspoons minced pepperoncini, plus 1 teaspoon brine',
      '2 sprigs fresh epazote or 8 to 10 sprigs fresh cilantro plus 1 sprig fresh oregano',
      '1 Parmesan cheese rind, plus 3 ounces Parmesan, shredded (1 cup)',
    ]) {
      expect(namesSecondFood(raw), isTrue, reason: raw);
    }
  });
}

void main() {
  _corpusless();
  group(
    'v147 lane S: second foods and the canned chipotle',
    skip: skipIfNoCorpus,
    () {
      _rows();
      _neighbours();
    },
  );
}
