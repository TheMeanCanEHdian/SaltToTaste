// Matcher v131 (batch P9b, the orchestrator's rulings R1–R9 on the prep
// under the owner's standing matcher authorization of 2026-10-07, and the
// owner's answer of 2026-11-23, "go with your recommendations" — option A of
// docs/mockups/v130-divided-salt-copy.html): an amount-less seasoning salt
// line whose steps print at least one amount that no medium takes and the
// steps do not lose counts those prints on 173468; a print a medium takes
// is DROPPED and named like a lost one, the tail by the dropped print's
// medium (a brine "the steps leave out of the food"; drained cooking
// water, a lost print's default, "the steps drain off or discard"; a print
// lost AND taken by a brine: the medium wins) — `_droppedSaltPrint`,
// `_printedSaltMedium` (`memo:printedSaltMedium`), [stepAmountGrams],
// `_weighPrints`, `_notCounted`, [measuredStepSalt]. matcherVersion
// 112 → 113.
//
// Every valid input is a real corpus recipe on the recorded FDC answers
// (173468 "Salt, table"; 746775 "Salt, table, iodized"; 748608 "Oil,
// olive, extra virgin" — its nutrients 171413's; 173430 in the class
// table and the refused-line walk; the searches the batch's recipes ask,
// recorded from SNAPW2 with tool/record_fdc_fixtures.dart --from-db).
// SYNTHESIZED, each said so: the
// fifteen shapes of (g) — (g5), (g5b), (g5c), (g5d), (g6), (g7), (g8), (g9),
// (g10), (g11) and (g12) the owner gate's — and the cost shape. The class
// table's
// typed amount is a person's 5 g, as the refused-line walk's. Corpus-backed
// groups skip without SALT_CORPUS_DIR; every corpus read sits inside a test
// body.
// ignore_for_file: lines_longer_than_80_chars
import 'dart:convert';
import 'dart:io';

import 'package:logging/logging.dart';
import 'package:salt_server/src/config.dart';
import 'package:salt_server/src/db/salt_database.dart';
import 'package:salt_server/src/exceptions.dart';
import 'package:salt_server/src/handlers/nutrition_handlers.dart';
import 'package:salt_server/src/nutrition/engine.dart';
import 'package:salt_server/src/nutrition/grams.dart';
import 'package:salt_server/src/nutrition/matcher.dart';
import 'package:salt_server/src/nutrition/nutrients.dart';
import 'package:salt_server/src/nutrition/panel_fills.g.dart';
import 'package:salt_server/src/nutrition/provider.dart';
import 'package:salt_server/src/services/nutrition_review.dart';
import 'package:salt_shared/salt_shared.dart';
import 'package:test/test.dart';

import 'nutrition_v25_decided_test.dart' as d;
import 'nutrition_v26_cost_test.dart' show capLines, capStep, capSteps, capped;
import 'nutrition_writepath_test.dart' as wp;
import 'support/corpus.dart';
import 'support/cost_bounds.dart';
import 'support/fdc_fixtures.dart';

final _fx = FixtureProvider(pending: pendingSearches);

void main() {
  test('matcherVersion 115', () {
    // RE-PIN (PB3 batch, v132): matcherVersion 114 (was 113).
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
  synthesized();
  group(
    'v131 (P9b: a step salt line counts its prints no medium takes)',
    skip: skipIfNoCorpus,
    () {
      moved();
      conditions();
      property();
      wholePanel();
      rulePerson();
      classTable();
      leftAlone();
      applyAll();
      queues();
      gateRepeat();
    },
  );
  caps();
}

/// THE 36 (G1 on SNAPW2 = these fixtures): file, position, the stored
/// grams (the kept prints' sum, unrounded), the basis (R2).
const _moved = [
  // RE-PIN (v142 lane A, 2026-12-11, the owner's ruling 1 "Count the part
  // used"): the rub's ¾ teaspoon counts at 6 of its 12 teaspoons, the part
  // the steps put on the 2 racks, flagged [mixShareFlag] (measured; was
  // 4.509961799999999 and the basis without the flag).
  (
    '0616-barbecued-baby-back-ribs.yaml',
    0,
    2.2549808999999995,
    'from step 2: ¾ teaspoon (no amount on the line) · not counted: ½ cup the steps leave out of the food · approximate (¾ teaspoon counted at 6 of 12 teaspoons, the part of the seasoning mix the steps use)',
  ),
  (
    '0718-barley-salad-with-pomegranate-pistachios-and-feta.yaml',
    1,
    3.0066412,
    'from step 2: ½ teaspoon (no amount on the line) · not counted: 1 tablespoon the steps drain off or discard',
  ),
  (
    '0143-best-roast-chicken-with-root-vegetables.yaml',
    1,
    6.0132824,
    'from step 7: 1 teaspoon (no amount on the line) · not counted: ½ cup the steps leave out of the food',
  ),
  (
    '0498-best-vegetarian-chili.yaml',
    0,
    7.516602999999999,
    'from step 4: 1¼ teaspoons (no amount on the line) · not counted: 3 tablespoons the steps drain off or discard',
  ),
  // RE-PIN (v140 batch, 2026-12-11, lane K, the owner's ruling 1): the
  // pot's print counts at the part of its cooking liquid the steps keep
  // (measured; was 3.0066412, 'from step 1: ½ teaspoon (no amount on the line) · not counte…').
  (
    '0337-campanelle-with-arugula-goat-cheese-and-sun-dried-tomato-pesto.yaml',
    5,
    3.852260431443235,
    'from steps 1, 2: ½ teaspoon + 1 tablespoon (no amount on the line) · approximate (1 tablespoon counted at ¾ cup of 4 quarts, the part of its cooking liquid the steps keep)',
  ),
  // RE-PIN (v140 batch, 2026-12-11, lane K, the owner's ruling 1): the
  // pot's print counts at the part of its cooking liquid the steps keep
  // (measured; was 3.0066412, 'from step 3: ½ teaspoon (no amount on the line) · not counte…').
  (
    '0341-campanelle-with-asparagus-basil-and-balsamic-glaze.yaml',
    0,
    3.57038735429549,
    'from steps 1, 3: 1 tablespoon + ½ teaspoon (no amount on the line) · approximate (1 tablespoon counted at ½ cup of 4 quarts, the part of its cooking liquid the steps keep)',
  ),
  (
    '0452-chicken-with-40-cloves-of-garlic.yaml',
    0,
    3.0066412,
    'from step 2: ½ teaspoon (no amount on the line) · not counted: ¼ cup the steps leave out of the food',
  ),
  (
    '0483-chorizo-and-potato-tacos.yaml',
    1,
    4.509961799999999,
    'from step 2: ¾ teaspoon (no amount on the line) · not counted: 1 teaspoon the steps drain off or discard',
  ),
  (
    '0179-classic-green-bean-casserole.yaml',
    5,
    6.0132824,
    'from step 4: 1 teaspoon (no amount on the line) · not counted: 2 tablespoons the steps drain off or discard',
  ),
  (
    '0700-crispy-roasted-potatoes.yaml',
    1,
    3.0066412,
    'from step 1: ½ teaspoon (no amount on the line) · not counted: 1 tablespoon the steps drain off or discard',
  ),
  // RE-PIN (v140 batch, 2026-12-11, lane K, the owner's ruling 1): the
  // pot's print counts at the part of its cooking liquid the steps keep
  // (measured; was 3.0066412, 'from step 3: ½ teaspoon (no amount on the line) · not counte…').
  (
    '0335-farfalle-with-pesto.yaml',
    5,
    3.57038735429549,
    'from steps 3, 4: ½ teaspoon + 1 tablespoon (no amount on the line) · approximate (1 tablespoon counted at ½ cup of 4 quarts, the part of its cooking liquid the steps keep)',
  ),
  // RE-PIN (v140 batch, 2026-12-11, lane K, the owner's ruling 1): the
  // pot's print counts at the part of its cooking liquid the steps keep
  // (measured; was 3.0066412, 'from step 2: ½ teaspoon (no amount on the line) · not counte…').
  (
    '0329-farfalle-with-tomatoes-olives-and-feta.yaml',
    0,
    3.57038735429549,
    'from steps 1, 2: 1 tablespoon + ½ teaspoon (no amount on the line) · approximate (1 tablespoon counted at ½ cup of 4 quarts, the part of its cooking liquid the steps keep)',
  ),
  // RE-PIN (v140 batch, 2026-12-11, lane K, the owner's ruling 1): the
  // pot's print counts at the part of its cooking liquid the steps keep
  // (measured; was 3.0066412, 'from step 1: ½ teaspoon (no amount on the line) · not counte…').
  (
    '0354-fettuccine-with-slow-simmered-bolognese-sauce.yaml',
    5,
    3.57038735429549,
    'from steps 1, 3: ½ teaspoon + 1 tablespoon (no amount on the line) · approximate (1 tablespoon counted at ½ cup of 4 quarts, the part of its cooking liquid the steps keep)',
  ),
  (
    '0447-french-mashed-potatoes-with-cheese-and-garlic-aligot.yaml',
    1,
    9.019923599999998,
    'from step 2: 1½ teaspoons (no amount on the line) · not counted: 1 tablespoon the steps drain off or discard',
  ),
  (
    '0522-fried-brown-rice-with-pork-and-shrimp.yaml',
    1,
    4.509961799999999,
    'from steps 2, 3: ½ teaspoon + ¼ teaspoon (no amount on the line) · not counted: 2 teaspoons the steps drain off or discard',
  ),
  // RE-PIN (v140 batch, 2026-12-11, lane K, the owner's ruling 1): the
  // pot's print counts at the part of its cooking liquid the steps keep
  // (measured; was 1.5033206, 'from step 1: ¼ teaspoon (no amount on the line) · not counte…').
  (
    '0346-garlicky-shrimp-pasta.yaml',
    3,
    2.06706675429549,
    'from steps 1, 3: ¼ teaspoon + 1 tablespoon (no amount on the line) · approximate (1 tablespoon counted at ½ cup of 4 quarts, the part of its cooking liquid the steps keep)',
  ),
  (
    '0429-garlicky-shrimp-tomato-and-white-bean-stew.yaml',
    1,
    1.5033206,
    'from step 3: ¼ teaspoon (no amount on the line) · not counted: 1 tablespoon the steps leave out of the food',
  ),
  (
    '0654-grilled-shrimp-and-vegetable-kebabs.yaml',
    0,
    1.5033206,
    'from steps 2, 3: ⅛ teaspoon + ⅛ teaspoon (no amount on the line) · not counted: 2 tablespoons the steps leave out of the food',
  ),
  (
    '0261-herb-crusted-salmon.yaml',
    0,
    0.7516603,
    'from step 2: ⅛ teaspoon (no amount on the line) · not counted: 5 tablespoons the steps leave out of the food',
  ),
  // RE-PIN (v140 batch, 2026-12-11, lane K, the owner's ruling 1): the
  // pot's print counts at the part of its cooking liquid the steps keep
  // (measured; was 3.0066412, 'from step 2: ½ teaspoon (no amount on the line) · not counte…').
  (
    '0345-orecchiette-with-broccoli-rabe-and-sausage.yaml',
    0,
    3.57038735429549,
    'from steps 1, 2: 1 tablespoon + ½ teaspoon (no amount on the line) · approximate (1 tablespoon counted at ½ cup of 4 quarts, the part of its cooking liquid the steps keep)',
  ),
  (
    '0008-our-favorite-chili.yaml',
    0,
    9.019923599999998,
    'from steps 3, 5: ½ teaspoon + 1 teaspoon (no amount on the line) · not counted: 3 tablespoons the steps drain off or discard',
  ),
  (
    '0256-pan-seared-brined-salmon.yaml',
    0,
    2.2499903685000002,
    'from step 2: ½ teaspoon + ¼ teaspoon (no amount on the line) · not counted: ½ cup the steps leave out of the food',
  ),
  // RE-PIN (v138 batch, 2026-12-09, R-A (a')): the 1⅛ teaspoons go into the pork's
  // soda water, which nothing drains — the later drain is the pasta's
  // (was 0.37499839475, "from step 5: ⅛ teaspoon … not counted: 1⅛
  // teaspoons + 2 tablespoons …").
  // RE-PIN (v140 batch, 2026-12-11, lane K, the owner's ruling 1): the
  // pot's print counts at the part of its cooking liquid the steps keep
  // (measured; was 3.7499839474999996, 'from steps 1, 5: 1⅛ teaspoons + ⅛ teaspoon (no amount on the…').
  (
    '0345-pasta-alla-norcina.yaml',
    0,
    5.437479505591559,
    'from steps 1, 4, 5: 1⅛ teaspoons + 2 tablespoons + ⅛ teaspoon (no amount on the line) · approximate (2 tablespoons counted at 1½ cups of 4 quarts, the part of its cooking liquid the steps keep)',
  ),
  (
    '0327-pasta-caprese.yaml',
    4,
    3.0066412,
    'from step 1: ½ teaspoon (no amount on the line) · not counted: 1 tablespoon the steps drain off or discard',
  ),
  // RE-PIN (v140 batch, 2026-12-11, lane K, the owner's ruling 1): the
  // pot's print counts at the part of its cooking liquid the steps keep
  // (measured; was 7.516602999999999, 'from steps 2, 3: ½ teaspoon + ¾ teaspoon (no amount on the l…').
  (
    '0322-pasta-with-garlic-and-oil.yaml',
    0,
    7.892433769530326,
    'from steps 1, 2, 3: 1 tablespoon + ½ teaspoon + ¾ teaspoon (no amount on the line) · approximate (1 tablespoon counted at ⅓ cup of 4 quarts, the part of its cooking liquid the steps keep)',
  ),
  // RE-PIN (v140 batch, 2026-12-11, lane K, the owner's ruling 1): the
  // pot's print counts at the part of its cooking liquid the steps keep
  // (measured; was 3.0066412, 'from step 2: ½ teaspoon (no amount on the line) · not counte…').
  (
    '0343-pasta-with-sauteed-mushrooms-and-thyme.yaml',
    0,
    3.57038735429549,
    'from steps 1, 2: 1 tablespoon + ½ teaspoon (no amount on the line) · approximate (1 tablespoon counted at ½ cup of 4 quarts, the part of its cooking liquid the steps keep)',
  ),
  // RE-PIN (v140 batch, 2026-12-11, lane K, the owner's ruling 1): the
  // pot's print counts at the part of its cooking liquid the steps keep
  // (measured; was 1.5033206, 'from step 4: ¼ teaspoon (no amount on the line) · not counte…').
  (
    '0355-pasta-with-streamlined-bolognese-sauce.yaml',
    12,
    2.06706675429549,
    'from steps 4, 5: ¼ teaspoon + 1 tablespoon (no amount on the line) · approximate (1 tablespoon counted at ½ cup of 4 quarts, the part of its cooking liquid the steps keep)',
  ),
  // RE-PIN (v140 batch, 2026-12-11, lane K, the owner's ruling 1): the
  // pot's print counts at the part of its cooking liquid the steps keep
  // (measured; was 3.0066412, 'from step 3: ½ teaspoon (no amount on the line) · not counte…').
  (
    '0361-penne-alla-vodka-penne-with-vodka-sauce.yaml',
    6,
    3.57038735429549,
    'from steps 3, 4: ½ teaspoon + 1 tablespoon (no amount on the line) · approximate (1 tablespoon counted at ½ cup of 4 quarts, the part of its cooking liquid the steps keep)',
  ),
  // RE-PIN (v140 batch, 2026-12-11, lane K, the owner's ruling 1): the
  // pot's print counts at the part of its cooking liquid the steps keep
  // (measured; was 3.0066412, 'from step 2: ½ teaspoon (no amount on the line) · not counte…').
  (
    '0334-penne-arrabbiata.yaml',
    8,
    3.57038735429549,
    'from steps 2, 4: ½ teaspoon + 1 tablespoon (no amount on the line) · approximate (1 tablespoon counted at ½ cup of 4 quarts, the part of its cooking liquid the steps keep)',
  ),
  (
    '0062-rice-salad-with-oranges-olives-and-almonds.yaml',
    1,
    6.0132824,
    'from step 3: 1 teaspoon (no amount on the line) · not counted: 1½ teaspoons the steps drain off or discard',
  ),
  // RE-PIN (v140 batch, 2026-12-11, lane K, the owner's ruling 1): the
  // pot's print counts at the part of its cooking liquid the steps keep
  // (measured; was 1.5033206, 'from step 6: ¼ teaspoon (no amount on the line) · not counte…').
  (
    '0360-sausage-meatballs-and-spaghetti.yaml',
    18,
    2.06706675429549,
    'from steps 6, 8: ¼ teaspoon + 1 tablespoon (no amount on the line) · approximate (1 tablespoon counted at ½ cup of 4 quarts, the part of its cooking liquid the steps keep)',
  ),
  (
    '0261-sesame-crusted-salmon-with-lemon-and-ginger.yaml',
    0,
    0.7516603,
    'from step 3: ⅛ teaspoon (no amount on the line) · not counted: 5 tablespoons the steps leave out of the food',
  ),
  // RE-PIN (v138 batch, 2026-12-09, R-A (a')): the beef's 1 teaspoon (with 2 tablespoons
  // water and soda) is eaten — the later drain is the potatoes' (was
  // 3.0066412, "from step 3: ½ teaspoon … not counted: 1 teaspoon + 1
  // tablespoon …").
  (
    '0094-shepherds-pie.yaml',
    2,
    9.019923599999998,
    'from steps 1, 3: 1 teaspoon + ½ teaspoon (no amount on the line) · not counted: 1 tablespoon the steps drain off or discard',
  ),
  // RE-PIN (v140 batch, 2026-12-11, lane K, the owner's ruling 1): the
  // pot's print counts at the part of its cooking liquid the steps keep
  // (measured; was 3.0066412, 'from step 2: ½ teaspoon (no amount on the line) · not counte…').
  (
    '0322-spaghetti-al-limone-spaghetti-with-lemon-and-olive-oil.yaml',
    0,
    4.979752740034216,
    'from steps 1, 2: 1 tablespoon + ½ teaspoon (no amount on the line) · approximate (1 tablespoon counted at 1¾ cups of 4 quarts, the part of its cooking liquid the steps keep)',
  ),
  // RE-PIN (v140 batch, 2026-12-11, lane K, the owner's ruling 1): the
  // pot's print counts at the part of its cooking liquid the steps keep
  // (measured; was 1.5033206, 'from step 1: ¼ teaspoon (no amount on the line) · not counte…').
  (
    '0343-tagliatelle-with-prosciutto-and-peas.yaml',
    3,
    3.7583052171819604,
    'from steps 1, 2: ¼ teaspoon + 1 tablespoon (no amount on the line) · approximate (1 tablespoon counted at 2 cups of 4 quarts, the part of its cooking liquid the steps keep)',
  ),
  // RE-PIN (v140 batch, 2026-12-11, lane K, the owner's ruling 1): the
  // pot's print counts at the part of its cooking liquid the steps keep
  // (measured; was 3.0066412, 'from step 4: ½ teaspoon (no amount on the line) · not counte…').
  (
    '0303-turkey-tetrazzini.yaml',
    7,
    3.288514277147745,
    'from steps 3, 4: 1 tablespoon + ½ teaspoon (no amount on the line) · approximate (1 tablespoon counted at ¼ cup of 4 quarts, the part of its cooking liquid the steps keep)',
  ),
];

/// Each of the 36 recipes on the fixtures: (status, matched, total) — the
/// same on 8e86d7a — and the total grams on 8e86d7a, then on this tree.
const _recs = [
  // RE-PIN (v142 lane A, 2026-12-11, the owner's ruling 1): every rub line
  // of the ribs at 6 of its 12 teaspoons — after 1200.2 measured; before =
  // after less the salt row's 2.255 g, the other rub lines at the same share
  // (was 1211.0, 1215.5).
  ('complete', 11, 11, 1197.9, 1200.2),
  ('complete', 12, 12, 696.5, 699.5),
  ('complete', 10, 10, 2227.7, 2233.7),
  // RE-PIN (v148 lane R5): best-vegetarian-chili|6 "½ cup walnuts, toasted"
  // on SR 170187's cup (median 100 g), 65.06 → 50.00 g: −15.06 on both
  // totals; the salt's +7.5 stays (measured; was 2581.4, 2588.9).
  ('complete', 18, 18, 2566.4, 2573.9),
  // RE-PIN (fix134 batch, v134, Run 095 U34): campanelle|0's drained sun-dried
  // tomatoes weigh their printed 1 cup, 110.00 g, not the jar's 240.97 g —
  // −130.97 g on both totals; the salt's +3.0 stays (was 1042.4, 1045.4).
  // RE-PIN (v140 batch, 2026-12-11, lane K): campanelle-with-arugula-goat-cheese-and-sun-dried-tomato-pesto|5's kept share
  // (measured; was 914.4).
  // RE-PIN (v148 lane R5): campanelle|3 "¼ cup walnuts, toasted" on SR
  // 170187's cup, 32.53 → 25.00 g: −7.53 on both totals; the salt's +3.8
  // stays (measured; was 911.4, 915.2).
  ('complete', 9, 9, 903.9, 907.7),
  // RE-PIN (v140 batch, 2026-12-11, lane K): campanelle-with-asparagus-basil-and-balsamic-glaze|0's kept share
  // (measured; was 1231.7).
  ('complete', 11, 11, 1228.7, 1232.3),
  ('partial', 10, 11, 1255.1, 1258.1),
  ('complete', 25, 25, 1446.7, 1451.2),
  ('complete', 18, 18, 2815.7, 2821.7),
  ('complete', 4, 4, 1204.0, 1207.0),
  // RE-PIN (v140 batch, 2026-12-11, lane K): farfalle-with-pesto|5's kept share
  // (measured; was 661.7).
  ('complete', 8, 8, 658.7, 662.3),
  // RE-PIN (v140 batch, 2026-12-11, lane K): farfalle-with-tomatoes-olives-and-feta|0's kept share
  // (measured; was 1352.3).
  ('complete', 8, 8, 1349.3, 1352.8),
  // RE-PIN (v140 batch, 2026-12-11, lane K): fettuccine-with-slow-simmered-bolognese-sauce|5's kept share
  // (measured; was 2190.7).
  ('complete', 11, 11, 2187.7, 2191.3),
  ('complete', 8, 8, 1357.3, 1366.3),
  ('complete', 16, 16, 1388.0, 1392.5),
  // RE-PIN (v140 batch, 2026-12-11, lane K): garlicky-shrimp-pasta|3's kept share
  // (measured; was 1346.0).
  ('complete', 13, 13, 1344.5, 1346.6),
  ('complete', 12, 12, 1479.4, 1480.9),
  // RE-PIN (v152 lane w): grilled-shrimp-and-vegetable-kebabs|3's three
  // large peppers at SR 170108's large 164 g, was 119 g: + 135 g (measured;
  // was 1849.1, 1850.6).
  ('complete', 14, 14, 1984.1, 1985.6),
  ('complete', 10, 10, 908.3, 909.1),
  // RE-PIN (v140 batch, 2026-12-11, lane K): orecchiette-with-broccoli-rabe-and-sausage|0's kept share
  // (measured; was 1314.8).
  ('complete', 9, 9, 1311.8, 1315.4),
  ('complete', 17, 17, 3626.1, 3635.1),
  ('complete', 3, 3, 793.8, 796.0),
  // RE-PIN (v138 batch, 2026-12-09, R-A (a')): norcina's 1⅛ teaspoons
  // counted — + 3.4 g (was 1309.1).
  // RE-PIN (v140 batch, 2026-12-11, lane K): pasta-alla-norcina|0's kept share
  // (measured; was 1312.5).
  ('complete', 15, 15, 1308.8, 1314.2),
  ('complete', 10, 10, 1487.4, 1490.4),
  // RE-PIN (v140 batch, 2026-12-11, lane K): pasta-with-garlic-and-oil|0's kept share
  // (measured; was 626.5).
  ('complete', 8, 8, 619.0, 626.9),
  // RE-PIN (v140 batch, 2026-12-11, lane K): pasta-with-sauteed-mushrooms-and-thyme|0's kept share
  // (measured; was 1745.1).
  ('complete', 15, 15, 1742.1, 1745.6),
  // RE-PIN (v140 batch, 2026-12-11, lane K): pasta-with-streamlined-bolognese-sauce|12's kept share
  // (measured; was 2737.4).
  ('complete', 16, 16, 2735.9, 2737.9),
  // RE-PIN (v140 batch, 2026-12-11, lane K): penne-alla-vodka-penne-with-vodka-sauce|6's kept share
  // (measured; was 1535.1).
  ('complete', 12, 12, 1532.1, 1535.7),
  // RE-PIN (v140 batch, 2026-12-11, lane K): penne-arrabbiata|8's kept share
  // (measured; was 1410.2).
  ('complete', 11, 11, 1407.2, 1410.8),
  ('complete', 11, 11, 701.5, 707.5),
  // RE-PIN (v140 batch, 2026-12-11, lane K): sausage-meatballs-and-spaghetti|18's kept share
  // (measured; was 2115.8).
  ('complete', 20, 20, 2114.3, 2116.4),
  ('complete', 9, 9, 958.7, 959.5),
  // RE-PIN (v138 batch, 2026-12-09, R-A (a')): shepherd's pie's 1
  // teaspoon counted — + 6.1 g (was 2603.1).
  ('complete', 22, 22, 2600.1, 2609.2),
  // RE-PIN (v140 batch, 2026-12-11, lane K): spaghetti-al-limone-spaghetti-with-lemon-and-olive-oil|0's kept share
  // (measured; was 694.6).
  ('complete', 8, 8, 691.5, 696.5),
  // RE-PIN (v140 batch, 2026-12-11, lane K): tagliatelle-with-prosciutto-and-peas|3's kept share
  // (measured; was 1166.0).
  ('complete', 9, 9, 1164.5, 1168.3),
  // RE-PIN (v140 batch, 2026-12-11, lane K): turkey-tetrazzini|7's kept share
  // (measured; was 3076.7).
  ('complete', 18, 18, 3073.7, 3077.0),
];

/// THE 17 RULE ROWS (R6 (e)): file, position, and per record (748608,
/// 173468) the row after a pick then a Confirm — and after a recompute —
/// the grams after the pick alone, then (grams, source, hold note, basis);
/// then the base's grams (8e86d7a).
final _rule17 = [
  (
    '0129-indoor-pulled-chicken.yaml',
    5,
    [
      (
        null,
        0.0,
        'unmeasured',
        null,
        'no amount on the line — counted as 0 g',
        6.0132824,
      ),
      (
        null,
        0.0,
        'unmeasured',
        null,
        'no amount on the line — counted as 0 g',
        6.0132824,
      ),
    ],
  ),
  (
    '0198-sauteed-pork-cutlets-with-mustard-cider-sauce.yaml',
    0,
    [
      (
        null,
        0.0,
        'unmeasured',
        null,
        'no amount on the line — counted as 0 g',
        18.039896,
      ),
      (
        null,
        0.0,
        'unmeasured',
        null,
        'no amount on the line — counted as 0 g',
        18.039896,
      ),
    ],
  ),
  (
    '0206-crunchy-baked-pork-chops.yaml',
    0,
    [
      (null, 0.0, 'discarded', null, 'poured away — counted as 0 g', 0.0),
      // RE-PIN (since v143, 2026-12-15, lane X, the owner's ruling "The
      // flour's share"): the line is measured — its crumbs' ¼ teaspoon at
      // their share, the brine's ¼ cup none — so the pick of 173468 weighs
      // it and the Confirm stores it under the coat's note (measured; was
      // (null, 0.0, 'discarded', null, 'poured away — counted as 0 g',
      // 0.0)).
      (
        0.68,
        0.68,
        'discarded',
        null,
        "discarded in cooking — only the coat on the food counted · approximation (coat: 6.61 g carbohydrate per 100 g of the raw pork — USDA FNDDS 2705871 recipe: 10 g breading per 108.38 g raw pork chop; the dredge's excess not counted)",
        0.0,
      ),
    ],
  ),
  (
    '0209-red-winebraised-pork-chops.yaml',
    0,
    [
      (
        null,
        0.0,
        'unmeasured',
        null,
        'no amount on the line — counted as 0 g',
        54.119688,
      ),
      (
        null,
        0.0,
        'unmeasured',
        null,
        'no amount on the line — counted as 0 g',
        54.119688,
      ),
    ],
  ),
  (
    '0237-milk-braised-pork-loin.yaml',
    0,
    [
      (
        null,
        0.0,
        'unmeasured',
        null,
        'no amount on the line — counted as 0 g',
        72.15934,
      ),
      (
        null,
        0.0,
        'unmeasured',
        null,
        'no amount on the line — counted as 0 g',
        72.15934,
      ),
    ],
  ),
  (
    '0257-pan-seared-salmon-steaks.yaml',
    0,
    [
      (
        null,
        0.0,
        'unmeasured',
        null,
        'no amount on the line — counted as 0 g',
        72.15934,
      ),
      (
        null,
        0.0,
        'unmeasured',
        null,
        'no amount on the line — counted as 0 g',
        72.15934,
      ),
    ],
  ),
  (
    '0298-classic-chicken-salad.yaml',
    0,
    [
      (
        null,
        0.0,
        'unmeasured',
        null,
        'no amount on the line — counted as 0 g',
        36.079792,
      ),
      (
        null,
        0.0,
        'unmeasured',
        null,
        'no amount on the line — counted as 0 g',
        36.079792,
      ),
    ],
  ),
  // RE-PIN (v138 batch, 2026-12-09, M1): the print is read at its own mention — the
  // line is measured, so a pick of 173468 weighs the eaten print and
  // the Confirm stores it `density` (was the pick's null and the
  // Confirm's 0 g `unmeasured`, KNOWN-GAPS L16).
  (
    '0315-pinto-beanbeet-burgers.yaml',
    0,
    [
      (
        null,
        0.0,
        'unmeasured',
        null,
        'no amount on the line — counted as 0 g',
        9.019923599999998,
      ),
      (
        9.019923599999998,
        9.019923599999998,
        'density',
        null,
        'from step 2: 1½ teaspoons (no amount on the line) · not counted: ½ teaspoon the steps drain off or discard',
        9.019923599999998,
      ),
    ],
  ),
  (
    '0318-thick-cut-sweet-potato-fries.yaml',
    1,
    [
      (
        0.0,
        0.0,
        'discarded',
        'poured away after your confirm',
        'poured away — counted as 0 g',
        0.0,
      ),
      (
        0.0,
        0.0,
        'discarded',
        'poured away after your confirm',
        'poured away — counted as 0 g',
        0.0,
      ),
    ],
  ),
  // RE-PIN (v138 batch, 2026-12-09, M1): the print is read at its own mention — the
  // line is measured, so a pick of 173468 weighs the eaten print and
  // the Confirm stores it `density` (was the pick's null and the
  // Confirm's 0 g `unmeasured`, KNOWN-GAPS L16).
  (
    '0336-pasta-with-pesto-potatoes-and-green-beans.yaml',
    3,
    [
      (
        null,
        0.0,
        'unmeasured',
        null,
        'no amount on the line — counted as 0 g',
        21.0465372,
      ),
      // RE-PIN (v142 batch, 2026-12-11, lane C1): step 2's tablespoon
      // counts at its kept share — 1¼ cups of 3 quarts (measured; was
      // 3.0066412 both and 'from step 4: ½ teaspoon (no amount on the line)
      // · not counted: 1 tablespoon + ¼ teaspoon the steps drain off or
      // discard').
      (
        4.885795047651634,
        4.885795047651634,
        'density',
        null,
        'from steps 2, 4: 1 tablespoon + ½ teaspoon (no amount on the line) · not counted: ¼ teaspoon the steps drain off or discard · ${keptShareFlag('1 tablespoon', '1¼ cups', '3 quarts')}',
        21.0465372,
      ),
    ],
  ),
  (
    '0424-pork-chops-with-vinegar-and-sweet-peppers.yaml',
    1,
    [
      (
        null,
        0.0,
        'unmeasured',
        null,
        'no amount on the line — counted as 0 g',
        144.31868,
      ),
      (
        null,
        0.0,
        'unmeasured',
        null,
        'no amount on the line — counted as 0 g',
        144.31868,
      ),
    ],
  ),
  (
    '0601-grilled-glazed-pork-tenderloin-roast.yaml',
    1,
    [
      (
        null,
        0.0,
        'unmeasured',
        null,
        'no amount on the line — counted as 0 g',
        54.119688,
      ),
      (
        null,
        0.0,
        'unmeasured',
        null,
        'no amount on the line — counted as 0 g',
        54.119688,
      ),
    ],
  ),
  (
    '0628-grilled-stuffed-chicken-breasts-with-prosciutto-and-fontina.yaml',
    1,
    [
      (
        null,
        0.0,
        'unmeasured',
        null,
        'no amount on the line — counted as 0 g',
        72.15934,
      ),
      (
        null,
        0.0,
        'unmeasured',
        null,
        'no amount on the line — counted as 0 g',
        72.15934,
      ),
    ],
  ),
  (
    '0636-grilled-chicken-souvlaki.yaml',
    7,
    [
      (
        null,
        0.0,
        'unmeasured',
        null,
        'no amount on the line — counted as 0 g',
        36.079792,
      ),
      (
        null,
        0.0,
        'unmeasured',
        null,
        'no amount on the line — counted as 0 g',
        36.079792,
      ),
    ],
  ),
  (
    '0637-grilled-lemon-chicken-with-rosemary.yaml',
    2,
    [
      (
        null,
        0.0,
        'unmeasured',
        null,
        'no amount on the line — counted as 0 g',
        216.47802,
      ),
      (
        null,
        0.0,
        'unmeasured',
        null,
        'no amount on the line — counted as 0 g',
        216.47802,
      ),
    ],
  ),
  // RE-PIN (v138 batch, 2026-12-09, M1): the print is read at its own mention — the
  // line is measured, so a pick of 173468 weighs the eaten print and
  // the Confirm stores it `density` (was the pick's null and the
  // Confirm's 0 g `unmeasured`, KNOWN-GAPS L16).
  (
    '0711-mujaddara-rice-and-lentils-with-crispy-onions.yaml',
    5,
    [
      (
        null,
        0.0,
        'unmeasured',
        null,
        'no amount on the line — counted as 0 g',
        6.0132824,
      ),
      (
        6.0132824,
        6.0132824,
        'density',
        null,
        'from step 4: 1 teaspoon (no amount on the line) · not counted: 1 teaspoon the steps drain off or discard',
        6.0132824,
      ),
    ],
  ),
  // RE-PIN (v140 batch, 2026-12-11, lane K, the owner's ruling 1): the
  // line is measured — step 2's 1 tablespoon at the kept 1 cup of 4 quarts
  // — so a pick of 173468 weighs it and the Confirm stores it `density`
  // (measured; was the pick's null and the Confirm's 0 g `unmeasured`).
  (
    '1132-orecchiette-with-broccoli-rabe-and-sausage.yaml',
    5,
    [
      (
        null,
        0.0,
        'unmeasured',
        null,
        'no amount on the line — counted as 0 g',
        18.039896,
      ),
      (
        1.1274923085909803,
        1.1274923085909803,
        'density',
        null,
        'from step 2: 1 tablespoon (no amount on the line) · approximate (1 tablespoon counted at 1 cup of 4 quarts, the part of its cooking liquid the steps keep)',
        18.039896,
      ),
    ],
  ),
];

/// v121's 15 clause rows (R3, byte for byte): file, position, grams,
/// basis.
const _v121 = [
  (
    '0025-hearty-spanish-style-lentil-and-chorizo-soup.yaml',
    1,
    6.0132824,
    'from step 2: 1 teaspoon (no amount on the line) · not counted: 2 teaspoons the steps drain off or discard',
  ),
  (
    '0028-hearty-minestrone.yaml',
    0,
    3.0066412,
    'from step 2: ½ teaspoon (no amount on the line) · not counted: 1½ tablespoons the steps drain off or discard',
  ),
  // RE-PIN (v139 batch, 2026-12-10, lane S (b'')): step 2's ½ teaspoon
  // drains over a bowl and step 3 uses "the tomato juices" — counted (was
  // 1.5033206, "from step 1: ¼ teaspoon … not counted: ½ teaspoon …").
  (
    '0047-panzanella-italian-bread-salad.yaml',
    2,
    4.5099618,
    'from steps 1, 2: ¼ teaspoon + ½ teaspoon (no amount on the line)',
  ),
  // RE-PIN (v140 batch, 2026-12-11, lane K, the owner's ruling 1's
  // follow-up "Count in full"): step 2's 1 teaspoon counts in full — its
  // liquid kept, "add water to equal 2½ cups" (measured; was 3.0066412,
  // 'from step 5: ½ teaspoon … · not counted: 1½ tablespoons + 1 teaspoon
  // …').
  (
    '0103-cuban-style-black-beans-and-rice.yaml',
    0,
    9.019923599999998,
    'from steps 2, 5: 1 teaspoon + ½ teaspoon (no amount on the line) · not counted: 1½ tablespoons the steps drain off or discard · approximate (1 teaspoon counted in full: the steps keep its cooking liquid and add water if it runs short)',
  ),
  // RE-PIN (since v143, 2026-12-15, lane S, the owner's ruling "The
  // flour's share"): step 2's crumb-station ½ teaspoon is no longer lost —
  // it counts at the crumbs' share beside step 1's ½ teaspoon counted whole,
  // under the coat's note (measured; was 1.499993579, "from step 1: ½
  // teaspoon (no amount on the line) · not counted: ½ teaspoon the steps
  // drain off or discard").
  (
    '0117-nut-crusted-chicken-breasts-with-lemon-and-thyme.yaml',
    1,
    2.2,
    "discarded in cooking — only the part the recipe keeps and the coat on the food counted · approximation (coat: 31.25 g flour and 81 g dry crumbs per 680.4 g raw chicken breast — USDA FNDDS 2706442 recipe: flour (Foundation 789890) and dry crumbs (SR 174928) as separate inputs, 3.55 g flour carbohydrate and 11.905 g dry crumbs per 100 g raw (the dredge sized by the flour, the crumbs by their dry mass; a fresh bread brought to dry crumbs by carbohydrate) (no record for a nut crust; read as FNDDS 2706442's crumb crust by mass); the record's 18.75 g grated Parmesan follows its mozzarella and sauce — a topping, not read; the dredge's excess not counted)",
  ),
  // RE-PIN (v140 batch, 2026-12-11, lane S, the owner's ruling 2): the
  // rice-wine marinade is no pot — step 1's 1 teaspoon counts, unflagged
  // (was 1.499993579, "from step 6: ½ teaspoon … · not counted: 1 teaspoon
  // the steps drain off or discard").
  (
    '0279-crispy-salt-and-pepper-shrimp.yaml',
    2,
    4.499980737,
    'from steps 1, 6: 1 teaspoon + ½ teaspoon (no amount on the line)',
  ),
  (
    '0366-creamy-baked-four-cheese-pasta.yaml',
    2,
    3.0066412,
    'from steps 1, 4: ¼ teaspoon + ¼ teaspoon (no amount on the line) · not counted: 1 tablespoon the steps drain off or discard',
  ),
  // RE-PIN (v140 batch, 2026-12-11, lane S, the owner's ruling 3b): step
  // 3's ½ teaspoon on the chicken whose skin step 6 discards counts, its
  // amount flagged (was 1.5033206, "from step 4: ¼ teaspoon … · not
  // counted: ½ teaspoon the steps drain off or discard").
  (
    '0454-french-style-chicken-and-stuffing-in-a-pot.yaml',
    17,
    4.5099618,
    'from steps 3, 4: ½ teaspoon + ¼ teaspoon (no amount on the line) · ½ teaspoon $stepSaltSkinFlag',
  ),
  // RE-PIN (v138 batch, 2026-12-09, R-A (e')): the pork's dry 1 tablespoon names no
  // liquid — the discarded soak is the chiles' — counted (was 2.999987158,
  // "from step 3: 1 teaspoon … not counted: 1 tablespoon …").
  (
    '0494-braised-new-mexicostyle-pork-in-red-chile-sauce-carne-adovada.yaml',
    1,
    11.999972978,
    'from steps 1, 3: 1 tablespoon + 1 teaspoon (no amount on the line)',
  ),
  (
    '0554-shrimp-pad-thai.yaml',
    2,
    0.7516603,
    'from step 5: ⅛ teaspoon (no amount on the line) · not counted: ½ teaspoon the steps drain off or discard',
  ),
  (
    '0678-new-england-baked-beans.yaml',
    0,
    1.5033206,
    'from step 2: ¼ teaspoon (no amount on the line) · not counted: 1½ tablespoons the steps drain off or discard',
  ),
  (
    '0679-drunken-beans.yaml',
    0,
    6.0132824,
    'from step 3: 1 teaspoon (no amount on the line) · not counted: 3 tablespoons the steps drain off or discard',
  ),
  (
    '0700-duck-fatroasted-potatoes.yaml',
    1,
    2.999987158,
    'from step 2: 1 teaspoon (no amount on the line) · not counted: ⅓ cup the steps drain off or discard',
  ),
  // RE-PIN (v138 batch, 2026-12-09, R-A (b')): step 1 drains the apples "reserving
  // liquid" whole and brushes it on — counted (was 0.7516603, "from step 2:
  // ⅛ teaspoon … not counted: ⅛ teaspoon …").
  (
    '0956-apple-strudel.yaml',
    5,
    1.5033206,
    'from steps 1, 2: ⅛ teaspoon + ⅛ teaspoon (no amount on the line)',
  ),
  // RE-PIN (Matcher v142, lane B3, 2026-12-11): (c) drops a coat
  // station's salt only where the recipe holds a coat — no line of this
  // recipe is held as one, so step 2's teaspoon in the batter is counted
  // (was 1.5033206, "from step 1: ¼ teaspoon … · not counted: 1 teaspoon
  // the steps drain off or discard").
  (
    '1093-vegan-baja-style-cauliflower-tacos.yaml',
    5,
    7.516603,
    'from steps 1, 2: ¼ teaspoon + 1 teaspoon (no amount on the line)',
  ),
];

/// R6 (f) (j)'s rows: per PUT body the stored (status, grams, source) and
/// the basis.
const _j = [
  (
    '0028-hearty-minestrone.yaml',
    0,
    [
      (
        <String, Object>{'confirmed': true},
        'confirmed',
        3.0066412,
        'density',
        'from step 2: ½ teaspoon (no amount on the line) · not counted: 1½ tablespoons the steps drain off or discard',
      ),
      // RE-PIN (PG1 batch, v133): a pick keeps the step print the engine
      // weighs for the line (was null grams, no source, no basis).
      (
        <String, Object>{'fdc_id': 173468},
        'overridden',
        3.0066412,
        'density',
        'from step 2: ½ teaspoon (no amount on the line) · not counted: 1½ tablespoons the steps drain off or discard',
      ),
      (
        <String, Object>{'skipped': true},
        'skipped',
        3.0066412,
        'density',
        'from step 2: ½ teaspoon (no amount on the line) · not counted: 1½ tablespoons the steps drain off or discard',
      ),
    ],
  ),
  (
    '0300-classic-macaroni-and-cheese.yaml',
    2,
    [
      (
        <String, Object>{'confirmed': true},
        'confirmed',
        6.0132824,
        'discarded',
        'discarded in cooking — only "plus 1 teaspoon table salt" counted · not counted: 1 tablespoon the steps drain off or discard',
      ),
      (
        <String, Object>{'fdc_id': 173468},
        'overridden',
        6.0132824,
        'discarded',
        'discarded in cooking — only "plus 1 teaspoon table salt" counted · not counted: 1 tablespoon the steps drain off or discard',
      ),
      (
        <String, Object>{'skipped': true},
        'skipped',
        6.0132824,
        'discarded',
        'discarded in cooking — only "plus 1 teaspoon table salt" counted · not counted: 1 tablespoon the steps drain off or discard',
      ),
    ],
  ),
  (
    '1203-pistachio-gelato.yaml',
    5,
    [
      (
        <String, Object>{'confirmed': true},
        'confirmed',
        1.5033206,
        'discarded',
        'discarded in cooking — only "plus ¼ teaspoon table salt" counted · not counted: ⅓ cup the steps leave out of the food',
      ),
      (
        <String, Object>{'fdc_id': 173468},
        'overridden',
        1.5033206,
        'discarded',
        'discarded in cooking — only "plus ¼ teaspoon table salt" counted · not counted: ⅓ cup the steps leave out of the food',
      ),
      (
        <String, Object>{'skipped': true},
        'skipped',
        1.5033206,
        'discarded',
        'discarded in cooking — only "plus ¼ teaspoon table salt" counted · not counted: ⅓ cup the steps leave out of the food',
      ),
    ],
  ),
  (
    '0246-indoor-pulled-pork-with-sweet-and-tangy-barbecue-sauce.yaml',
    0,
    [
      (
        <String, Object>{'confirmed': true},
        'confirmed',
        12.0265648,
        'discarded',
        'discarded in cooking — only "plus 2 teaspoons table salt" counted',
      ),
      (
        <String, Object>{'fdc_id': 173468},
        'overridden',
        12.0265648,
        'discarded',
        'discarded in cooking — only "plus 2 teaspoons table salt" counted',
      ),
      (
        <String, Object>{'skipped': true},
        'skipped',
        12.0265648,
        'discarded',
        'discarded in cooking — only "plus 2 teaspoons table salt" counted',
      ),
    ],
  ),
];

/// RE-PIN (v138 batch, 2026-12-09, M1): the rows of [_rule17] a print read at its OWN
/// mention measures — file → the eaten print's grams (each step's text:
/// pinto's step 2 "1½ teaspoons salt … pulse" in the food processor; the
/// pesto's step 4 "½ teaspoon salt"; mujaddara's step 4 "1 teaspoon salt
/// … until all liquid is absorbed").
// RE-PIN (v142 batch, 2026-12-11, lane C1): the pesto moved to
// [_keptGrams] (was 3.0066412 here).
const _m1Grams = {
  '0315-pinto-beanbeet-burgers.yaml': 9.019923599999998,
  '0711-mujaddara-rice-and-lentils-with-crispy-onions.yaml': 6.0132824,
};

/// RE-PIN (v140 batch, 2026-12-11, lane K, the owner's ruling 1): the rows
/// of [_rule17] the kept share measures — file → its grams on 173468
/// (1132's step-2 1 tablespoon counted at 1 cup of 4 quarts: 14.7868 mL ×
/// 1.22 g/mL × 236.588 / 3785.41).
/// RE-PIN (v142 batch, 2026-12-11, lane C1, KNOWN-GAPS G16): the pesto's
/// step-2 1 tablespoon, its step saying "(Do not discard water.)", counts
/// at 1¼ cups of 3 quarts — the gemelli's drain reserves the water and the
/// kept volume is printed at its use — beside step 4's ½ teaspoon
/// (measured; was 3.0066412 in [_m1Grams]).
const _keptGrams = {
  '1132-orecchiette-with-broccoli-rabe-and-sausage.yaml': 1.1274923085909803,
  '0336-pasta-with-pesto-potatoes-and-green-beans.yaml': 4.885795047651634,
};

/// RE-PIN (v138 batch, 2026-12-09, M1): the prints (c)'s amount-keyed
/// [_mediumOf] gives a medium while the engine, reading the print at its
/// own mention, counts it — pinto's step-2 "1½ teaspoons" (the bulgur
/// water's "½ teaspoon" share), the pesto's step-4 "½ teaspoon" (the bean
/// water's "¼ teaspoon" share), mujaddara's step-4 "1 teaspoon" (step 2's
/// lentil-water "1 teaspoon" group).
const _ownMention = {
  '0315-pinto-beanbeet-burgers.yaml atk-tv-2023-0315-pinto-beanbeet-burgers|0 1½ teaspoons',
  '0336-pasta-with-pesto-potatoes-and-green-beans.yaml atk-tv-2023-0336-pasta-with-pesto-potatoes-and-green-beans|3 ½ teaspoon',
  '0711-mujaddara-rice-and-lentils-with-crispy-onions.yaml atk-tv-2023-0711-mujaddara-rice-and-lentils-with-crispy-onions|5 1 teaspoon',
};

/// (c)'s counts over the corpus (measured): the amount-less seasoning salt
/// lines, those measured, those weighed, those weighed with a clause, of
/// them with the left-out tail, the lines whose every print is dropped,
/// and the prints a medium takes on a weighed line.
// RE-PIN (v138 batch, 2026-12-09, R-A + M1): eight more lines measured and
// weighed (pho, bisque, cherry tomato, linguine, dumplings — R-A; pinto,
// pesto, mujaddara — M1), three more with a clause (five gain one, carne
// and strudel lose theirs), eight fewer all-dropped, four more medium
// prints on a weighed line (measured; which four NOT CHECKED) (was (600,
// 201, 203, 53, 8, 71, 38)).
// RE-PIN (v139 batch, 2026-12-10, lane S (b'')): one fewer line with a
// clause — panzanella-italian-bread-salad|2 counts its step-2 ½ teaspoon
// (caught over a bowl, "into the tomato juices"); nothing else moves
// (measured; was (600, 209, 211, 56, 8, 63, 42)).
// RE-PIN (v140 batch, 2026-12-11, lane S, the owner's rulings 2 and 3):
// five more lines measured and weighed — mediterranean-chopped-salad|2,
// crispy-potato-latkes|2 (the dry draw), lighter-chicken-and-dumplings|1
// (the skin) and the chopped salad's two VARIATION sections ("Fennel and
// Apple Chopped Salad"|1, "Pear and Cranberry Chopped Salad"|1: the same
// dry draw, ½ teaspoon; no stored label holds them) — five fewer
// all-dropped; three fewer with a clause (crispy-salt-and-pepper-shrimp|2,
// french-style-chicken-and-stuffing-in-a-pot|17, chinese-pork-dumplings|3
// count the print they named) (measured, the line lists diffed on both
// trees; was (600, 209, 211, 55, 8, 63, 42)).
// RE-PIN (v140 batch, 2026-12-11, lane K, the owner's ruling 1): 18 more
// lines measured and weighed, 19 fewer with a clause, 18 fewer all-dropped
// and 19 fewer medium prints on a weighed line — the pots' prints counted
// at their kept share or in full (the library's 35 rows, of them 16 rule
// rows, and the corpus variation sections that read a share; the split
// over hosts and sections NOT CHECKED) (measured; was (600, 214, 216, 52,
// 8, 58, 42)).
// RE-PIN (v141 batch, 2026-12-11, lane M): 59 more lines measured and
// weighed — the library's 55 main rule rows the lane moves (M1 guard (ii)
// on the salt's own words, M2 its own hedge, M3 esquites' repeat, M5
// light-macaroni-and-cheese, M6 the prints no salt line has in scope) and
// four corpus sections (fresh-pasta-without-a-machine's two sauces, the
// two red-snapper-ceviche variations) — nine more with a clause (the moved
// rows whose basis names a "not counted" print), one more left out
// (creamy-buttermilk-coleslaw|1's cabbage draw); one more all-dropped
// (four lines now read only dropped prints — lentil-salad|1, braised-
// turkey|0's brine, the two coat stations of M4 — and three leave:
// smashed-potatoes|1, diner-style-home-fries|3, horseradish-crusted|1);
// seven more medium prints on a weighed line (measured; which seven NOT
// CHECKED) (the line lists diffed on both trees; was (600, 232, 234, 33,
// 8, 40, 23)).
// RE-PIN (v141 batch, 2026-12-11, lane C, the owner's ruling 3): 8 more
// lines measured and weighed — the 8 main rule rows whose "each <piece>"
// salt the lane counts × the printed pieces or as the printed total
// (crispy-skinned-chicken-breasts|1, pan-seared-thick-cut-pork-chops|1,
// french-style-pork-chops|1, poached-fish-fillets|1, crispy-slow-roasted-
// pork-belly|1, rosemary-focaccia|6, braised-brisket|1, ultimate-charcoal-
// grilled-steaks|1), none with a clause; every other count unchanged
// (measured; was (600, 291, 293, 42, 9, 41, 30)).
// RE-PIN (v141 batch, 2026-12-11, lane S, the owner's ruling 4): one line
// moves from weighed-with-a-clause to every-print-dropped —
// easier-fried-chicken|1, its step-1 tablespoon in the buttermilk soak the
// chicken is lifted out of now a brine.
// RE-PIN (v141 merge, 2026-12-11): lanes C and S together, measured on the
// merged tree (lane C alone (600, 299, 301, 42, 9, 41, 30); lane S alone
// (600, 290, 292, 41, 9, 42, 30)).
// RE-PIN (v142 lane A, 2026-12-11): four lines move from no reading to
// measured and weighed — italian-style-grilled-chicken|7 and easier-roast-
// turkey-and-gravy|1 (A1: a salt mixture used whole), roast-rack-of-lamb|1
// (A3: the mix's part) and american-potato-salad|2 (A2: "the remaining
// ingredients and salt") — the lane's replay rows (measured; was (600, 298,
// 300, 41, 9, 42, 30)).
// RE-PIN (v142 batch, 2026-12-11, lane P, the owner's rulings 2 and 3 of
// that day): 7 more lines measured and weighed — the lane's 7 main rule
// rows (porchetta|4, perfect-pan-seared-pork-tenderloin-steaks|1,
// roast-chicken-with-warm-bread-salad|1, roast-whole-turkey-breast-with-
// gravy (0162)|1, simple-grill-roasted-turkey|1, pollo-en-pepitoria|1,
// pommes-anna|3), none with a clause; one more all-dropped —
// julia-childs-stuffed-turkey-updated|2 now reads its one print not left
// out per piece, step 3's ¾ cup brine, which is dropped (no corpus section
// moves; the line lists diffed on both trees; was (600, 298, 300, 41, 9,
// 42, 30)).
// RE-PIN (Matcher v142, lane B, 2026-12-11): (600, 298, 300, 41, 9, 42,
// 30) → measured +9 (B1's six orphan readers, B2's crowd|21, B4's katsu|2
// and almond|1 — the two dips' lines were weighed but held before), weighed
// +7 (B1's six, B2's one), clauses −1 (B3: horseradish|1 and vegan-baja|5
// lose their "not counted"; B1: potato-gnocchi|3 gains one, its pot's
// tablespoon) and medium prints +1 (that tablespoon, cooking water) — the
// attribution read from the lane's readings and replay, the counters not
// diffed line by line.
// RE-PIN (v142 batch, 2026-12-11, lane C1): one medium print fewer — the
// pesto's step-2 tablespoon (pasta-with-pesto-potatoes-and-green-beans|3)
// now counts at its kept share ([_keptShares]) (measured; was (600, 298,
// 300, 41, 9, 42, 30)).
// RE-PIN (Matcher v142 merge, 2026-12-11): lanes A, P, B and C together,
// measured on the merged tree — each counter's move is the sum of the
// lanes' own: measured +20 (A 4, P 7, B 9), weighed +18 (A 4, P 7, B 7),
// clauses −1 (B), all-dropped +1 (P: julia-childs-stuffed-turkey-
// updated|2), medium prints +1 (B) −1 (C) (lane A alone (600, 302, 304,
// 41, 9, 42, 30); P alone (600, 305, 307, 41, 9, 43, 30); B alone (600,
// 307, 307, 40, 9, 42, 31); C alone (600, 298, 300, 41, 9, 42, 29); was
// (600, 298, 300, 41, 9, 42, 30)).
// RE-PIN (since v143, 2026-12-15, lane S, the owner's ruling "The flour's
// share"): 7 more lines measured and weighed and 7 fewer all-dropped — the
// coat-station salt lines whose station print is no longer lost
// (chicken-kiev|8, easier-fried-chicken|1, crispy-pan-fried-pork-chops|5,
// crunchy-oven-fried-fish|2, chicken-fried-steaks|1, lighter-chicken-
// parmesan|5, chicken-francese|8); clauses unchanged (easier-fried-
// chicken|1 gains "not counted: 1 tablespoon the steps leave out of the
// food", nut-crusted|1 loses its "not counted: ½ teaspoon"), one more left
// out and one more medium print on a weighed line (that tablespoon, the
// buttermilk brine); the line lists (subsections too) dumped on both trees
// and diffed line by line — those 8 lines, nothing else (was (600, 318,
// 318, 40, 9, 43, 30)).
// RE-PIN (since v143, 2026-12-15, lane X, the same ruling): 2 more lines
// measured and weighed and 2 fewer all-dropped — fish-and-chips|7 (its
// coat-station print in the batter left in the bowl) and
// crunchy-baked-pork-chops|0 (its line also the brine's); one more clause,
// one more left out and one more medium print on a weighed line — 0206|0's
// "not counted: ¼ cup the steps leave out of the food" (the brine); the main
// line list dumped on both trees and diffed line by line — those 2 lines,
// nothing else (was (600, 325, 325, 40, 10, 36, 31)).
// RE-PIN (v156 gate, 2026-12-28): 2 more seasoning salt lines by the pattern
// — "Table salt and ground white pepper" (maryland-crab-cakes|6) and "Salt
// and coarsely ground white pepper" (thai-grilled-beef-salad|8) — neither
// measured by its steps (was (600, 327, 327, 41, 11, 34, 32)).
const _census = (602, 327, 327, 41, 11, 34, 32);

/// RE-PIN (v140 batch, 2026-12-11, lane K, the owner's ruling 1): (c)'s
/// cooking-water prints counted at a kept share or in full (measured).
/// RE-PIN (v141 batch, 2026-12-11, lane M): six more — the pasta pots of
/// the lines the lane reads (M1: pasta-salad-with-pesto|1, pasta-with-
/// creamy-tomato-sauce|5, fusilli-with-ricotta-and-spinach|2, classic-
/// shrimp-fra-diavolo|0, fettuccine-alfredo|2; M6: sunday-gravy|15), each
/// at the part its steps keep (measured; was 35).
/// RE-PIN (Matcher v142, lane B1, 2026-12-11): one more — the pasta pot of
/// spaghetti-and-meatballs|15, the orphan reader B1 reads, its tablespoon at
/// ½ cup of 4 quarts (the replay's 0.56 g; measured; was 41).
/// RE-PIN (v142 batch, 2026-12-11, lane C1): one more — the pesto's step-2
/// tablespoon (pasta-with-pesto-potatoes-and-green-beans|3) (measured; was
/// 41).
/// RE-PIN (Matcher v142 merge, 2026-12-11): lanes B1 and C1 together, each
/// one more — spaghetti-and-meatballs|15's pot and the pesto's step-2
/// tablespoon (measured on the merged tree; each lane alone 42; was 41).
const _keptShares = 43;

/// The 36 recipes' kcal a serving on these fixtures — the same on 8e86d7a
/// (measured).
const _kcal = [
  // RE-PIN (v142 lane A, 2026-12-11, ruling 1): every rub line of the ribs
  // at 6 of 12 teaspoons (measured; was 684.48).
  674.01,
  362.09,
  800.48,
  // RE-PIN (v148 lane R5): the chili's walnuts 15.06 g less × 6.7866 kcal/g
  // ÷ 6 (measured; was 599.86).
  582.82,
  // RE-PIN (fix134 batch, v134, Run 095 U34): campanelle's sun-dried jar
  // at its 1 cup, 513.27 → 234.30 kcal ÷ 4 (was 895.23).
  // RE-PIN (v148 lane R5): its walnuts 7.53 g less × 6.7866 ÷ 4 (measured;
  // was 825.49).
  // RE-PIN (Matcher v151, lane a1): its 85.05 g of goat cheese on the soft
  // SR 173435 (264 kcal a 100 g, was 2705716's 364): 85.05 × −1.00 ÷ 4
  // (measured; was 812.71).
  791.45,
  700.65,
  583.66,
  584.77,
  516.5,
  360.48,
  701.02,
  699.1,
  844.25,
  // RE-PIN (v150 lane R5): the aligot's 113.40 g of mozzarella on SR
  // 170845 (299 kcal a 100 g, was 296): 113.40 × 0.03 ÷ 6 (measured; was
  // 355.7).
  // RE-PIN (Matcher v151): that mozzarella on the low-moisture SR 170846
  // (318 kcal a 100 g, was 299): 113.40 × 0.19 ÷ 6 (measured; was 356.27).
  359.86,
  492.49,
  723.43,
  418.8,
  // RE-PIN (v152 lane w): those peppers, 135 g × 0.26581 kcal (2258589,
  // nutrient 958) ÷ 4 = +8.97 (measured; was 395.87).
  404.84,
  480.34,
  678.99,
  727.33,
  373.08,
  569.71,
  // RE-PIN (v150 lane R5): the caprese's 340.19 g of fresh mozzarella on SR
  // 170845 (299 kcal a 100 g, was 296): 340.19 × 0.03 ÷ 4 (measured; was
  // 825.55).
  828.1,
  641.06,
  774.08,
  1049.56,
  668.18,
  407.91,
  294.71,
  737.71,
  573.51,
  // RE-PIN (v148 lane R1): shepherds-pie|16 "1¼ cups beef broth" on SR
  // 171538 (7 kcal a 100 g, was 6): 295.74 g × 0.01 ÷ 4 (measured; was
  // 679.25).
  679.99,
  626.27,
  830.85,
  661.98,
];

/// (k)'s receipts' lines from each key's source on a database of the five
/// sources and the 36 (the same for 746775 and 748608).
const _landedInto = [18, 6, 10, 5, 2];

/// RE-PIN (Run 095 U21, matcher v134): 748608's receipts — the two-food
/// seasoning keys ('salt and pepper', 'table salt and ground black pepper',
/// 'kosher salt and pepper') take only a salt record as their decision, so
/// a pick of the oil there reaches nothing (was [_landedInto]).
/// RE-PIN (Run 095 U24, 2026-12-04, rule N1): the oil weighs nothing of
/// turkey-tetrazzini|2 "Pinch table salt" (0.4 g `piece` on 173468 today),
/// so the apply leaves it on its salt — 'table salt' lands 17 (was 18).
const _landedInto748608 = [17, 6, 0, 0, 0];

/// (k)'s receipts FROM the first moved row of each key: (file, recipes,
/// lines).
const _landedFrom = [
  ('0616-barbecued-baby-back-ribs.yaml', 10, 10),
  ('0498-best-vegetarian-chili.yaml', 17, 18),
  (
    '0337-campanelle-with-arugula-goat-cheese-and-sun-dried-tomato-pesto.yaml',
    5,
    5,
  ),
  ('0522-fried-brown-rice-with-pork-and-shrimp.yaml', 5, 6),
  ('0256-pan-seared-brined-salmon.yaml', 2, 2),
];

/// (l): the plain queue's total and the grouped queue's groups, finishable
/// and open recipes on the 36 and the 17 — the same on 8e86d7a (measured).
const _queue = (11, 11, 1, 6);

/// The distinct-amount cap shape's counts (measured; the prep critic's
/// figures).
// RE-PIN (v138 batch, 2026-12-09, M1): a print line reads its own mention
// alone (`memo:printMentions` 1, once) — no group, share or `_ownsOf`:
// lineMentions 80640 → 2 (the real line's own), memo:firstOwn 161276,
// memo:firstShare 1 and memo:shares 1 gone; mentionVisits unchanged; on
// the compute and the GET.
// RE-PIN (v141 batch, 2026-12-11, lane M, M6): + memo:saltOrphans 1 (the
// steps no salt line has in scope, once per index) on the compute and the
// GET; no other family moves.
// RE-PIN (v141 batch, 2026-12-11, lane S, the owner's ruling 4): +
// memo:soakSentences 1 (the salted-soak sentences, once per index) on the
// compute and the GET; no other family moves.
// RE-PIN (v142 lane A, 2026-12-11, the owner's ruling 1): +
// memo:seasoningMixes 1 (the seasoning mixes the steps make and name, once
// per index) on the compute and the GET; no other family moves (measured).
// RE-PIN (since v143, 2026-12-15, lane S, the owner's ruling "The flour's
// share"): + memo:stationPrints 1 on the GET (a decision's plan gate reads
// the salt line's coat-station prints once per index); the compute and every
// other family unchanged (measured).
const _capCompute =
    // RE-PIN (v145, 2026-12-16): + memo:dipSentences, once per index, in each
    // of this file's count pins (measured).
    '{"allSentences":1,"cheese":1,"ends":120,"heads":1,"hits":360,"indexes":1,"lineMentions":2,"lower":1,"memo:braise":1,"memo:brinedByVolume":1,"memo:browningFat":1,"memo:dipSentences":1,"memo:dips":1,"memo:dissolving":1,"memo:kept":1,"memo:keptSolids":1,"memo:labelScope":1,"memo:lastRinse":1,"memo:leftInBowl":1,"memo:lostSalt":1,"memo:mentions":1,"memo:naming":2,"memo:parted":40319,"memo:parting":1,"memo:pourAway":1,"memo:printMentions":1,"memo:printedSaltMedium":40319,"memo:rinsedCureLines":1,"memo:saltLines":1,"memo:saltOrphans":1,"memo:says":2,"memo:seasoningMixes":1,"memo:soakSentences":1,"memo:starter":1,"memo:stepAmountGrams":2,"memo:stepAmounts":1,"memo:stepAmountsAt":1,"memo:strain":1,"mentionVisits":161276,"mentions":40319,"sentences":40319,"stepPrints":40319,"stepPrintsWalked":40319,"words":201595}';
const _capGet =
    '{"allSentences":1,"carriedReads":1,"cheese":1,"ends":120,"heads":1,"hits":360,"indexes":1,"lineMentions":2,"lower":1,"memo:braise":1,"memo:brineWords":1,"memo:brinedByVolume":1,"memo:brines":1,"memo:browningFat":1,"memo:cutShare":1,"memo:dipSentences":1,"memo:dips":1,"memo:dissolving":1,"memo:kept":1,"memo:keptSolids":1,"memo:labelScope":1,"memo:lastRinse":1,"memo:leftInBowl":1,"memo:liftedFromMarinade":1,"memo:lostSalt":1,"memo:mentions":1,"memo:naming":2,"memo:panFatLines":1,"memo:parted":40319,"memo:parting":1,"memo:pourAway":1,"memo:printMentions":1,"memo:printedSaltMedium":40319,"memo:rinsedCureLines":1,"memo:saltLines":1,"memo:saltOrphans":1,"memo:says":2,"memo:scrapedOff":1,"memo:seasoningMixes":1,"memo:soakSentences":1,"memo:starter":1,"memo:stationPrints":1,"memo:stepAmountGrams":1,"memo:stepAmounts":1,"memo:stepAmountsAt":1,"memo:strain":1,"memo:strainAt":1,"memo:wordHeads":1,"mentionVisits":161276,"mentions":40319,"sentences":40319,"stepPrints":40319,"stepPrintsWalked":40319,"words":201595}';
const _capRow = '173468 auto 396.8766';

Future<(SaltDatabase, Recipe)> _computed(String file) async {
  final (db, _, r) = await d.computed(file);
  return (db, r);
}

Map<Object?, Object?> _matchAt(Map<String, Object?> body, int position) =>
    ((body['items']! as List)[position] as Map)['match']! as Map;

/// The line as if it printed [amount] of its [salt] — the public spelling
/// of the engine's `_printedSaltLine`, the line the medium is asked of.
IngredientLine _printed(String amount, String salt) => IngredientLine(
  raw: '$amount $salt',
  item: salt,
  amounts: parseIngredientLine('$amount $salt').amounts,
);

DiscardedMedium? _mediumOf(Recipe r, String amount, String salt) =>
    discardedMediumOf(r, _printed(amount, salt), salt);

/// The tail [medium] takes (C7): a brine or a salt bath "leave out of the
/// food", any other (cooking water, a lost print's default) "drain off or
/// discard".
String _tailOf(DiscardedMedium? medium) =>
    medium == DiscardedMedium.brine || medium == DiscardedMedium.saltBath
    ? _leftOut
    : _drained;

const _drained = 'the steps drain off or discard';
const _leftOut = 'the steps leave out of the food';
const _clause = ' · not counted: ';

/// The parts of a weighed basis: the kept prints (named before " (no
/// amount on the line)") and each clause's (amounts, tail).
(List<String>, List<(List<String>, String)>) _parts(String basis) {
  final head = basis.split(' (no amount on the line)').first;
  final kept = head.substring(head.indexOf(': ') + 2).split(' + ');
  final clauses = <(List<String>, String)>[];
  // RE-PIN (v142 lane A, 2026-12-11): a mix's share flag follows the
  // clauses (ribs|0, [mixShareFlag]); [_shareIn] reads it (was the whole
  // basis split).
  final clauseText = basis.split(' · approximate (').first;
  for (final c in clauseText.split(_clause).skip(1)) {
    final tail = c.endsWith(_leftOut) ? _leftOut : _drained;
    expect(c.endsWith(tail), isTrue, reason: c);
    clauses.add((
      c.substring(0, c.length - tail.length - 1).split(' + '),
      tail,
    ));
  }
  return (kept, clauses);
}

const _fractions = {
  '½': .5,
  '¼': .25,
  '¾': .75,
  '⅛': .125,
  '⅜': .375,
  '⅓': 1 / 3,
};

/// The teaspoons of a kept print ("1¼ teaspoons": every kept print of the
/// 36 is a teaspoon print).
double _teaspoons(String print) {
  final m = RegExp(r'^(\d*)([½¼¾⅛⅜⅓]?) teaspoons?$').firstMatch(print)!;
  return (m[1]!.isEmpty ? 0 : int.parse(m[1]!)) + (_fractions[m[2]] ?? 0);
}

/// The mL of a kept print (the shipped volumes: a teaspoon 4.92892 mL, a
/// tablespoon 14.7868, a cup 236.588).
double _mlOf(String print) {
  final m = RegExp(
    r'^(\d*)([½¼¾⅛⅜⅓]?) (teaspoon|tablespoon|cup)s?$',
  ).firstMatch(print)!;
  final n = (m[1]!.isEmpty ? 0 : int.parse(m[1]!)) + (_fractions[m[2]] ?? 0);
  return n *
      const {'teaspoon': 4.92892, 'tablespoon': 14.7868, 'cup': 236.588}[m[3]]!;
}

/// The density of the line's salt (grams.dart's, the engine's: 'salt'
/// 1.22 g/mL, 'kosher salt' 0.60865 g/mL — the line's salt word,
/// [seasoningSaltOf]).
double _density(IngredientLine line) =>
    seasoningSaltOf(normalizeItem(lineItemOf(line)))!.contains('kosher')
    ? 0.60865
    : 1.22;

/// The grams a teaspoon of the line's salt weighs.
double _perTeaspoon(IngredientLine line) => _density(line) * 4.92892;

/// The grams a teaspoon of kosher salt weighs ([_perTeaspoon]'s kosher arm).
const _kosherPerTeaspoon = 0.60865 * 4.92892;

/// RE-PIN (v140 batch, 2026-12-11, lane K, the owner's ruling 1): the share
/// a kept [print] counts at — the flag [basis] carries for it
/// ([keptShareFlag]: "{print} counted at {kept} of {pot}") gives kept ÷
/// pot (at most 1), each volume by the shipped [volumeMlOf]; a print
/// counted in full ([toppedUpFlag]) or unflagged counts whole.
double _shareIn(String basis, String print) {
  final m = RegExp(
    'approximate \\(${RegExp.escape(print)} counted at (.+?) of (.+?), ',
  ).firstMatch(basis);
  if (m == null) return 1;
  double ml(String v) => volumeMlOf(parseIngredientLine('$v water').amounts)!;
  // RE-PIN (v142 lane A, 2026-12-11): a seasoning mix's share names its
  // unit once — "counted at 6 of 12 teaspoons" ([mixShareFlag]).
  final unit = m[2]!.split(' ').last;
  final used = RegExp('[a-z]').hasMatch(m[1]!) ? m[1]! : '${m[1]} $unit';
  final share = ml(used) / ml(m[2]!);
  return share < 1 ? share : 1;
}

/// RE-PIN (v140 batch, 2026-12-11, lane K): the kept prints of [b0] on
/// [fdcId] — each teaspoon print by [_weight], a tablespoon or cup print
/// at the line's density (746775's portion is a teaspoon's; measured: the
/// campanelle's 1 tablespoon weighs 18.04 g on it, 1.22 g/mL) — each × its
/// share ([_shareIn]); the source is the first print's, as `_weighPrints`
/// keeps it. On a row with no share and only teaspoon prints this is
/// [_weight] of their sum.
(double, String) _keptOn(int fdcId, String b0, IngredientLine line) {
  var grams = 0.0;
  String? source;
  for (final p in _parts(b0).$1) {
    final (g, s) = p.contains('teaspoon')
        ? _weight(fdcId, _teaspoons(p), _perTeaspoon(line))
        : (_mlOf(p) * _density(line), 'density');
    grams += g * _shareIn(b0, p);
    source ??= s;
  }
  return (grams, source!);
}

/// The sibling-nutrients note of 748608 ([nutrientSiblings]: 171413).
const _oil = ' · nutrients of "Oil, olive, salad or cooking"';

/// v130's twelve `_paths` and the critic's thirteenth (C7, the ruling's
/// ALSO): a pick of 173468 — the row's own record — then a Confirm.
const _paths = <(String, List<Map<String, Object>>)>[
  (
    'pick173468',
    [
      {'fdc_id': 173468},
    ],
  ),
  (
    'skip',
    [
      {'skipped': true},
    ],
  ),
  (
    'skip-unskip',
    [
      {'skipped': true},
      {'skipped': false},
    ],
  ),
  (
    'confirm-skip-unskip',
    [
      {'confirmed': true},
      {'skipped': true},
      {'skipped': false},
    ],
  ),
  (
    'typed-skip-unskip',
    [
      {'grams': 5},
      {'skipped': true},
      {'skipped': false},
    ],
  ),
  (
    'typed-confirm',
    [
      {'grams': 5},
      {'confirmed': true},
    ],
  ),
  (
    'typed-pick173468',
    [
      {'grams': 5},
      {'fdc_id': 173468},
    ],
  ),
  (
    'pick173430-pick173468',
    [
      {'fdc_id': 173430},
      {'fdc_id': 173468},
    ],
  ),
  (
    'pick746775-skip-unskip',
    [
      {'fdc_id': 746775},
      {'skipped': true},
      {'skipped': false},
    ],
  ),
  (
    'pick748608-skip-unskip',
    [
      {'fdc_id': 748608},
      {'skipped': true},
      {'skipped': false},
    ],
  ),
  (
    'pick748608-confirm',
    [
      {'fdc_id': 748608},
      {'confirmed': true},
    ],
  ),
  (
    'pick748608-typed',
    [
      {'fdc_id': 748608},
      {'grams': 5},
    ],
  ),
  (
    'pick173468-confirm',
    [
      {'fdc_id': 173468},
      {'confirmed': true},
    ],
  ),
];

/// A cell of THE CLASS TABLE: the stored row and the basis the GET shows.
typedef _Cell = ({
  String status,
  int fdcId,
  double? grams,
  String? source,
  String? basis,
  bool typed,
});

/// The weight of [fdcId] on a row whose kept prints are [teaspoons] of a
/// salt weighing [perTeaspoon] (DERIVED, never read from the engine, as
/// kit/class_table.py derives it): 173468 and 748608 weigh as the salt
/// (`density`); 746775 "Salt, table, iodized" weighs its one fixture
/// portion, 6.1 g a teaspoon (`portion`) — on a TABLE salt line. RE-PIN
/// (PG1 batch, v133): on a KOSHER salt line 746775 weighs as the salt too
/// (`density`: grams.dart's step 2 reads no record portion for a kosher
/// volume; was 6.1 g a teaspoon, `portion`, ×2.03). RE-PIN (PG1 batch,
/// v133): 173430 "Butter, without salt" joins the table — a pick of it now
/// keeps the line's prints too, weighed as the salt (`density`: its
/// portions are a pat, 'tbsp', a stick and a cup with no unit field, and
/// none names a teaspoon, so `_portionGramsPerUnit` reads none). RE-PIN
/// (Run 095 U21, matcher v134): a seasoning line's step print is its
/// SALT's — `stepAmountGrams` weighs it on a salt record only ([_isSalt]),
/// so 748608 and 173430 weigh nothing on these lines now (a pick stores no
/// grams, a Confirm 0 g `unmeasured`: [_step], [_decided]); this table is
/// what they weighed before.
(double, String) _weight(int fdcId, double teaspoons, double perTeaspoon) =>
    switch (fdcId) {
      173468 || 748608 || 173430 => (teaspoons * perTeaspoon, 'density'),
      746775 when perTeaspoon == _kosherPerTeaspoon => (
        teaspoons * perTeaspoon,
        'density',
      ),
      746775 => (teaspoons * 6.1, 'portion'),
      _ => throw StateError('$fdcId is not in the table'),
    };

/// Whether [fdcId] is a SALT record ("Salt, …", as `publishesNothing` reads
/// one): of the table's four, 173468 "Salt, table" and 746775 "Salt, table,
/// iodized" (Run 095 U21).
bool _isSalt(int? fdcId) => fdcId == 173468 || fdcId == 746775;

/// The basis of a 0 g `unmeasured` row — a shipped string (`_gramBasis`'s
/// unmeasured arm); it carries no "nutrients of" note (measured: 748608
/// confirmed on 0616|0 and 0345|0, Run 095 U21).
const _unmeasured = 'no amount on the line — counted as 0 g';

/// THE CLASS TABLE's rule for one PUT [body] on [cell] (kit/class_table.py's
/// model): a pick stores the record at the kept prints' weight on THAT
/// record ([_weight]) with the row's approved basis B0 — RE-PIN (PG1 batch,
/// v133), the `Q2: today's pick` cells: a pick on an amount-less
/// step-measured line now keeps the weight the engine measures for the line
/// (on 8e86d7a … a63439c it stored NO grams); typed grams
/// are the person's 5 g, "entered by hand"; a Confirm and an un-skip weigh
/// null grams on the record with the row's approved basis B0; a skip
/// changes the status alone. RE-PIN (Run 095 U21, matcher v134): on a record
/// that is no salt ([_isSalt]: 748608, 173430) the step print weighs
/// nothing — a pick stores no grams and shows no basis (the recipe
/// `partial`), a Confirm stores 0 g `unmeasured` ([_unmeasured]); an
/// un-skip is the compute's row on the key's decision — 0 g `unmeasured` on
/// a one-food key (its decision is the pick), no grams on a [twoFood] key
/// (no decision: the line's own pick; the next compute re-matches it —
/// [classTable]; since v142, 2026-12-11, the un-skip runs that compute
/// itself, and [classTable] reads the start cell right after it).
// RE-PIN (v140 batch, 2026-12-11, lane K): a record's weight of the kept
// prints is [_keptOn]'s (each print at its kept share) — was [_weight] of
// the kept teaspoons, which the share and a kept tablespoon print outgrow.
_Cell _step(
  _Cell cell,
  Map<String, Object> body,
  IngredientLine line,
  String b0, {
  required bool twoFood,
}) {
  _Cell weigh(String status) {
    if (cell.grams == null && !_isSalt(cell.fdcId)) {
      final zero = status == 'confirmed' || !twoFood;
      return (
        status: status,
        fdcId: cell.fdcId,
        grams: zero ? 0.0 : null,
        source: zero ? 'unmeasured' : null,
        basis: zero ? _unmeasured : null,
        typed: false,
      );
    }
    if (cell.grams != null) {
      return (
        status: status,
        fdcId: cell.fdcId,
        grams: cell.grams,
        source: cell.source,
        basis: cell.basis,
        typed: cell.typed,
      );
    }
    final (g, source) = _keptOn(cell.fdcId, b0, line);
    return (
      status: status,
      fdcId: cell.fdcId,
      grams: g,
      source: source,
      basis: b0,
      typed: false,
    );
  }

  if (body['fdc_id'] case final int fdcId) {
    // RE-PIN (Run 095 U21): a record that is no salt keeps no print (null
    // grams, no source, no basis — as before v133).
    if (!_isSalt(fdcId)) {
      return (
        status: 'overridden',
        fdcId: fdcId,
        grams: null,
        source: null,
        basis: null,
        typed: false,
      );
    }
    // RE-PIN (PG1 batch, v133): Q2's pick keeps the line's step print on
    // the picked record (was null grams, no source, no basis).
    final (g, source) = _keptOn(fdcId, b0, line);
    return (
      status: 'overridden',
      fdcId: fdcId,
      grams: g,
      source: source,
      basis: b0,
      typed: false,
    );
  }
  if (body['grams'] case final num grams) {
    return (
      status: 'overridden',
      fdcId: cell.fdcId,
      grams: grams.toDouble(),
      source: 'override',
      basis: 'entered by hand',
      typed: true,
    );
  }
  if (body['confirmed'] == true) return weigh('confirmed');
  if (body['skipped'] == true) {
    return (
      status: 'skipped',
      fdcId: cell.fdcId,
      grams: cell.grams,
      source: cell.source,
      basis: cell.basis,
      typed: cell.typed,
    );
  }
  return weigh(cell.typed ? 'overridden' : 'auto');
}

/// R6 (a): each of the 36 by its real slug and position — the row (173468
/// at the kept prints' grams, `density`, `auto`, no hold), its basis (R2,
/// byte for byte), the recipe's status and counts as on 8e86d7a (a rule
/// row is matched) and its total grams the base's plus the row's (stored
/// to 0.1 g).
void moved() {
  for (final (i, (file, position, grams, basis)) in _moved.indexed) {
    test('(a) $file|$position counts its kept prints on 173468', () async {
      final (db, r) = await _computed(file);
      final row = d.rowOf(db, r, position);
      expect(
        (row.fdcId, row.gramSource, row.status, row.hold),
        (173468, 'density', 'auto', null),
      );
      expect(row.grams, closeTo(grams, 1e-9));
      expect(
        gramBasisFor(db, nutritionLines(r)[position], row, recipe: r),
        basis,
      );
      final n = db.nutritionFor(r.id)!;
      final (status, matched, total, before, after) = _recs[i];
      expect(
        (n.status, n.matchedCount, n.totalCount),
        (status, matched, total),
      );
      expect(n.totalGrams, after);
      expect(after - before, closeTo(grams, 0.1));
    });
  }
}

/// R6 (b): the conditions, each on its named row (C1)–(C7).
void conditions() {
  Future<(Recipe, IngredientLine, String, String)> at(
    String file,
    int position,
  ) async {
    final r = loadCorpusRecipe(file);
    final line = nutritionLines(r)[position];
    final n = normalizeItem(lineItemOf(line));
    return (r, line, n, seasoningSaltOf(n)!);
  }

  test('(C1) best-roast-chicken-with-root-vegetables|1: the brine print is '
      'dropped and named with the left-out tail', () async {
    final (r, line, n, salt) = await at(
      '0143-best-roast-chicken-with-root-vegetables.yaml',
      1,
    );
    expect(
      [for (final p in stepAmountsOf(r, line)) p.amount],
      [
        '½ cup',
        '1 teaspoon',
      ],
    );
    expect(_mediumOf(r, '½ cup', salt), DiscardedMedium.brine);
    expect(_mediumOf(r, '1 teaspoon', salt), isNull);
    expect(measuredStepSalt(r, line, n), isTrue);
    final g = stepAmountGrams(r, line, await _fx.food(173468), n)!;
    expect(g.grams, closeTo(6.0132824, 1e-9));
    expect(g.basis, _moved[2].$4);
  });
  test('(C2) shepherds-pie|2: a lost print with no medium reads the drained '
      'tail, ONE clause with the cooking water print', () async {
    final (r, line, n, salt) = await at('0094-shepherds-pie.yaml', 2);
    expect(_mediumOf(r, '1 teaspoon', salt), isNull);
    expect(_mediumOf(r, '1 tablespoon', salt), DiscardedMedium.cookingWater);
    final g = stepAmountGrams(r, line, await _fx.food(173468), n)!;
    // RE-PIN (v138 batch, 2026-12-09, R-A (a')): the 1 teaspoon is no longer lost (the
    // later drain is the potatoes', not the beef's) — counted; the drained
    // clause names the cooking water print alone (was "from step 3: ½
    // teaspoon … not counted: 1 teaspoon + 1 tablespoon …"). The one-clause
    // shape stays pinned on (g6).
    expect(
      g.basis,
      'from steps 1, 3: 1 teaspoon + ½ teaspoon (no amount on the line) · '
      'not counted: 1 tablespoon the steps drain off or discard',
    );
  });
  test('(C3) sesame-crusted-salmon-with-lemon-and-ginger|0: lost AND a '
      'brine — the medium wins', () async {
    final (r, line, n, salt) = await at(
      '0261-sesame-crusted-salmon-with-lemon-and-ginger.yaml',
      0,
    );
    expect(_mediumOf(r, '5 tablespoons', salt), DiscardedMedium.brine);
    final g = stepAmountGrams(r, line, await _fx.food(173468), n)!;
    expect(
      g.basis,
      'from step 3: ⅛ teaspoon (no amount on the line) · not counted: '
      '5 tablespoons the steps leave out of the food',
    );
  });
  for (final (file, position, _) in _rule17) {
    // RE-PIN (v138 batch, 2026-12-09, M1): the three false `cookingWater` print media
    // are gone — each print's medium is read at its own mention — so
    // pinto-beanbeet-burgers|0, pasta-with-pesto-potatoes-and-green-beans|3
    // and mujaddara-rice-and-lentils-with-crispy-onions|5 are measured
    // rows on 173468 at the eaten print's grams (were the 0 g rule row).
    // RE-PIN (v140 batch, 2026-12-11, lane K, the owner's ruling 1): a
    // row of [_keptGrams] counts its kept share — measured on 173468.
    final m1 = _m1Grams[file] ?? _keptGrams[file];
    // RE-PIN (since v143, 2026-12-15, lane X, the owner's ruling "The
    // flour's share"): crunchy-baked-pork-chops|0 is measured — its step-2
    // ¼ teaspoon is the crumbs' station, counted at their share (0.68 g,
    // the coat's row); step 1's ¼ cup stays the brine's (was the 0 g rule
    // row).
    final station = file == '0206-crunchy-baked-pork-chops.yaml';
    test(
      station
          ? '(C5) $file|$position is measured (v143, lane X: its coat station)'
          : m1 == null
          ? '(C5) $file|$position stays the 0 g rule row'
          : _keptGrams.containsKey(file)
          ? '(C5) $file|$position is measured (v140, kept share)'
          : '(C5) $file|$position is measured (v138, M1)',
      () async {
        final (db, r) = await _computed(file);
        final line = nutritionLines(r)[position];
        expect(
          measuredStepSalt(r, line, normalizeItem(lineItemOf(line))),
          m1 != null || station,
        );
        final row = d.rowOf(db, r, position);
        if (station) {
          expect(
            (row.status, row.fdcId, row.grams, row.gramSource, row.hold),
            ('auto', 173468, 0.68, 'discarded', null),
          );
          return;
        }
        expect(
          (row.status, row.fdcId, row.gramSource, row.hold),
          m1 == null
              ? ('confirmed', null, null, null)
              : ('auto', 173468, 'density', null),
        );
        if (m1 == null) {
          expect(row.grams, isNull);
        } else {
          expect(row.grams, closeTo(m1, 1e-9));
        }
      },
    );
  }
  test('(C5) grilled-lemon-chicken-with-rosemary|2: its one print a brine, '
      'nothing is weighed', () async {
    final (r, line, n, salt) = await at(
      '0637-grilled-lemon-chicken-with-rosemary.yaml',
      2,
    );
    final prints = stepAmountsOf(r, line);
    expect(prints, hasLength(1));
    expect(_mediumOf(r, prints.single.amount, salt), DiscardedMedium.brine);
    expect(stepAmountGrams(r, line, await _fx.food(173468), n), isNull);
  });
  for (final (file, position, grams, basis) in _v121) {
    test("(C7) v121's $file|$position byte for byte", () async {
      final (db, r) = await _computed(file);
      final row = d.rowOf(db, r, position);
      expect(
        (row.fdcId, row.gramSource, row.status, row.hold),
        // RE-PIN (since v143, 2026-12-15, the owner's ruling "The flour's
        // share"): nut-crusted|1's step-2 crumb-station print counts at the
        // crumbs' share — the coat plan's row, `discarded` (was `density`).
        (
          173468,
          file.startsWith('0117-') ? 'discarded' : 'density',
          'auto',
          null,
        ),
      );
      expect(row.grams, closeTo(grams, 1e-9));
      expect(
        gramBasisFor(db, nutritionLines(r)[position], row, recipe: r),
        basis,
      );
    });
  }
}

/// R6 (c), THE PROPERTY over the whole library (the rule is unscoped):
/// every amount-less seasoning salt line of every main recipe and every
/// subsection, read from the PUBLIC readers alone — its prints
/// ([stepAmountsOf]), each print's medium (the line as if it printed the
/// amount, [discardedMediumOf]), [measuredStepSalt] and [stepAmountGrams]'
/// basis on 173468: a print a medium takes is never kept and is named
/// under its medium's tail; every print is kept or named; a measured line
/// keeps at least one print; a line whose every print is dropped weighs
/// nothing; the grams are the kept prints' mL × the salt's density (the
/// sum rule); and (C6) no line reads two clauses on the cookbook. The
/// counts are the census's (600 lines; `kit/tails.py`: 53 weighed with a
/// clause, 8 of them left out).
void property() {
  test(
    '(c) every amount-less seasoning salt line of the corpus',
    () async {
      final food = await _fx.food(173468);
      final files =
          Directory(corpusRecipesDir)
              .listSync()
              .whereType<File>()
              .where((f) => f.path.endsWith('.yaml'))
              .map((f) => f.uri.pathSegments.last)
              .toList()
            ..sort();
      var lines = 0;
      var measured = 0;
      var weighed = 0;
      var clauses = 0;
      var leftOut = 0;
      var allDropped = 0;
      var mediumPrints = 0;
      var keptShares = 0;
      for (final file in files) {
        final host = loadCorpusRecipe(file);
        for (final r in [
          host,
          for (final sub in host.subsections) sectionRecipeOf(host, sub),
        ]) {
          for (final (i, line) in nutritionLines(r).indexed) {
            final n = normalizeItem(lineItemOf(line));
            final salt = seasoningSaltOf(n);
            if (line.amounts.isNotEmpty || salt == null) continue;
            lines++;
            final at = '$file ${r.id}|$i';
            final prints = [for (final p in stepAmountsOf(r, line)) p.amount];
            final m = measuredStepSalt(r, line, n);
            final g = stepAmountGrams(r, line, food, n);
            if (m) {
              measured++;
              expect(g, isNotNull, reason: at);
            }
            if (g == null) {
              if (prints.isNotEmpty) allDropped++;
              expect(m, isFalse, reason: at);
              continue;
            }
            weighed++;
            // RE-PIN (v141 batch, 2026-12-11, lane C, the owner's ruling
            // 3): a print counted × the printed pieces reads "<amount> ×
            // n" — kept as its amount, weighed n times (was: every kept
            // token a bare amount).
            final (counted, named) = _parts(g.basis!);
            final kept = [for (final k in counted) k.split(' × ').first];
            final times = [
              for (final k in counted)
                if (k.contains(' × ')) int.parse(k.split(' × ').last) else 1,
            ];
            // RE-PIN (v140 batch, 2026-12-11, lane K, the owner's ruling
            // 1): the basis and its flag (`m50FlagOf`) — a print counted at
            // a kept share or in full is named there ([_shareIn]).
            final flagged = '${g.basis} · ${m50FlagOf(r, line)}';
            expect(kept, isNotEmpty, reason: at);
            expect(g.basis!.contains('base left'), isFalse, reason: at);
            expect(named.length, lessThanOrEqualTo(1), reason: '(C6) $at');
            if (named.isNotEmpty) {
              clauses++;
              if (named.single.$2 == _leftOut) leftOut++;
            }
            final dropped = {
              for (final (amounts, tail) in named)
                for (final a in amounts) a: tail,
            };
            for (final p in prints) {
              final medium = _mediumOf(r, p, salt);
              // RE-PIN (v138 batch, 2026-12-09, M1): [_mediumOf] asks the
              // line as if it printed the AMOUNT — its mention group and
              // smaller written shares; the engine asks each print at its
              // OWN mention. On exactly these prints the two differ and the
              // print is counted ([_ownMention]); any other difference fails.
              if (medium != null && _ownMention.contains('$at $p')) {
                expect(kept.contains(p), isTrue, reason: '$at $p (M1)');
                continue;
              }
              // RE-PIN (v140 batch, 2026-12-11, lane K, the owner's ruling
              // 1): a cooking-water print whose liquid the steps keep a
              // stated part of is counted at that share, or in full where
              // the steps top it up — flagged so; every other print a
              // medium takes stays dropped.
              if (medium == DiscardedMedium.cookingWater &&
                  (flagged.contains('approximate ($p counted at ') ||
                      flagged.contains('approximate ($p counted in full'))) {
                keptShares++;
                expect(kept.contains(p), isTrue, reason: '$at $p (K)');
                continue;
              }
              if (medium != null) {
                mediumPrints++;
                expect(kept.contains(p), isFalse, reason: '$at $p');
                expect(dropped[p], _tailOf(medium), reason: '$at $p');
              }
              expect(
                kept.contains(p) || dropped.containsKey(p),
                isTrue,
                reason: '$at $p',
              );
            }
            for (final a in dropped.keys) {
              expect(prints.contains(a), isTrue, reason: '$at $a');
            }
            // RE-PIN (v140 batch, 2026-12-11, lane K): each kept print at
            // its share ([_shareIn]) (was its whole mL).
            final ml = [
              for (final (j, p) in kept.indexed)
                _mlOf(p) * times[j] * _shareIn(flagged, p),
            ].fold<double>(0, (a, b) => a + b);
            expect(
              g.grams,
              closeTo(ml * _density(line), 1e-9),
              reason: '$at sum rule',
            );
          }
        }
      }
      expect(
        (lines, measured, weighed, clauses, leftOut, allDropped, mediumPrints),
        _census,
      );
      // RE-PIN (v140 batch, 2026-12-11, lane K): the cooking-water prints
      // (c)'s [_mediumOf] drops that the engine counts at a kept share or in
      // full (measured).
      expect(keptShares, _keptShares);
    },
    timeout: const Timeout(Duration(minutes: 3)),
  );
}

/// R6 (d), THE WHOLE PANEL on the 36 (A3): every totals key but energy ==
/// the sum over the rows `recomputeTotals` counts of grams × the record's
/// first present number (`nutrientSiblings` applied; the `panelFills`
/// entry applied AS DATA; a negative read as 0), within 1e-9, and the key
/// SETS equal (on pan-seared-brined-salmon the set gains `trans`, 0.0:
/// 173468 publishes 605 = 0.0). Energy and `calories_per_serving` EQUAL the
/// base tree's on these fixtures (8e86d7a, measured): 173468 publishes 208
/// = 0.0, so the counted salt adds `0.0 × g / 100`, and `x + 0.0 == x` for
/// every finite x — exact by construction.
void wholePanel() {
  for (final (i, (file, _, _, _)) in _moved.indexed) {
    test('(d) $file: the whole panel', () async {
      final (db, r) = await _computed(file);
      final model = _model(db, r.id);
      final totals = _totals(db, r.id)..remove('energy');
      expect(totals.keys.toSet(), model.keys.toSet());
      for (final MapEntry(:key, :value) in model.entries) {
        expect(totals[key] as num, closeTo(value, 1e-9), reason: key);
      }
      expect(db.nutritionFor(r.id)!.caloriesPerServing, _kcal[i]);
    });
  }
}

Map<String, dynamic> _totals(SaltDatabase db, String recipeId) =>
    jsonDecode(db.nutritionFor(recipeId)!.totalsJson!) as Map<String, dynamic>;

double? _first(Map<String, double> per100, List<String> numbers) {
  for (final n in numbers) {
    if (per100[n] case final v?) return v;
  }
  return null;
}

/// The model's per-100 g value of [def] on [record] (v125's model): its
/// own first present number, a negative read as 0; else the TABLE's entry,
/// saturated / trans scaled by own fat ÷ the entry's fat.
double? _per100(FdcFood record, NutrientDef def) {
  final own = _first(record.nutrientsPer100g, def.fdcNumbers);
  if (own != null) return own < 0 ? 0 : own;
  final fill = panelFills[record.fdcId];
  if (fill == null) return null;
  final value = _first(fill.numbers, def.fdcNumbers);
  if (value == null) return null;
  final ownFat = _first(record.nutrientsPer100g, const ['204', '298']);
  final fillFat = fill.fat;
  if ((def.key == 'saturated' || def.key == 'trans') &&
      ownFat != null &&
      fillFat != null &&
      fillFat > 0) {
    return value * ownFat / fillFat;
  }
  return value;
}

/// v125's whole-panel model (nutrition_v125_test.dart `_model`): the rows
/// `recomputeTotals` counts, in its order; none of the 36 routes a row.
Map<String, double> _model(SaltDatabase db, String recipeId) {
  final recipe = nutritionRecipeOf(db, recipeId)!.recipe;
  final lines = nutritionLines(recipe);
  final sums = <String, double>{};
  void add(FdcFood record, double grams) {
    for (final def in nutrientDefs.skip(1)) {
      final v = _per100(record, def);
      if (v != null) sums[def.key] = (sums[def.key] ?? 0) + v * grams / 100;
    }
  }

  FdcFood read(int id, IngredientLine line) {
    final own = knownFood(db, id, line: line)!;
    final sibling = nutrientSiblings[id];
    return sibling == null ? own : knownFood(db, sibling)!;
  }

  for (final row in db.ingredientMatchesFor(recipeId)) {
    if (row.position >= lines.length) continue;
    if (row.status == 'skipped' || recipeChoiceHolds.contains(row.hold)) {
      continue;
    }
    expect(row.childRecipeId, isNull);
    final grams = row.grams;
    if (row.fdcId == null || grams == null || grams <= 0) continue;
    if (row.status == 'auto' &&
        (belowConfidenceGate(row.confidence) || row.hold != null)) {
      continue;
    }
    if (noRecordHolds.contains(row.hold)) continue;
    final line = lines[row.position];
    if (row.parts != null && row.gramSource != GramSource.override.name) {
      for (final part in partsOf(row.parts)) {
        add(read(part.fdcId, line), part.grams);
      }
      continue;
    }
    add(read(row.fdcId!, line), grams);
  }
  return sums;
}

/// R6 (e), THE PERSON PATH on the 17 rule rows through the real PUT: a
/// pick then a Confirm of 748608 and of 173468, the stored row and the
/// GET after each Confirm and again after a recompute. A pick alone weighs
/// nothing (grams null, `Q2: today's pick`, on 8e86d7a too); the Confirm
/// weighs the line's prints through `lineGrams` → [stepAmountGrams]. On
/// 15 rows every print is now dropped, so the Confirm stores 0 g
/// `unmeasured`, "no amount on the line — counted as 0 g" (a shipped
/// string: `_gramBasis`'s unmeasured arm) where 8e86d7a weighed the
/// dropped print `density` (the last field of each cell, measured on the
/// base tree on these fixtures) — 12 a medium the steps take, a latent
/// over-count removed, and the three false `cookingWater` print media
/// (pinto-beanbeet-burgers|0, pasta-with-pesto-potatoes-and-green-beans|3,
/// mujaddara-rice-and-lentils-with-crispy-onions|5: eaten prints a person
/// now loses, STATED). RE-PIN (v138 batch, 2026-12-09, M1): those three
/// read each print's medium at its own mention — the 173468 pick weighs
/// the eaten print and the Confirm stores it (their cells re-pinned). crunchy-baked-pork-chops|0 and
/// thick-cut-sweet-potato-fries|1 read the same on both trees.
void rulePerson() {
  for (final (file, position, cells) in _rule17) {
    test('(e) a pick then a Confirm on $file|$position', () async {
      for (final (k, fdcId) in [748608, 173468].indexed) {
        final (pick, grams, source, note, basis, _) = cells[k];
        final (db, r) = await _computed(file);
        final raw = nutritionLines(r)[position].raw;
        await applyMatchOverride(db, _fx, r, position, {
          'raw': raw,
          'fdc_id': fdcId,
        });
        // Q2: today's pick — no grams until the Confirm (thick-cut fries'
        // pour-away medium stores its 0 g `discarded`).
        expect(d.rowOf(db, r, position).grams, pick);
        await applyMatchOverride(db, _fx, r, position, {
          'raw': raw,
          'confirmed': true,
        });
        for (final at in ['confirmed', 'recomputed']) {
          if (at == 'recomputed') await matchAndCompute(db, _fx, r);
          final row = d.rowOf(db, r, position);
          expect(
            (row.status, row.fdcId, row.gramSource, row.hold),
            ('confirmed', fdcId, source, null),
            reason: '$fdcId $at',
          );
          expect(row.grams, closeTo(grams, 1e-9), reason: '$fdcId $at');
          final m = _matchAt(await matchesBody(db, _fx, r), position);
          expect(
            (m['hold'], m['hold_note'], m['gram_basis']),
            (null, note, basis),
            reason: '$fdcId $at',
          );
        }
      }
    });
  }
}

/// R6 (f) (j): a Confirm, a pick of 173468 and a skip on rows the rule
/// leaves alone — v121's hearty-minestrone|0, M112's
/// classic-macaroni-and-cheese|2 (the drained tail) and pistachio-gelato|5
/// (the left-out tail), and
/// indoor-pulled-pork-with-sweet-and-tangy-barbecue-sauce|0 (a brine's
/// printed plus part: `_gramBasis`'s plus arm, no clause) — each cell as
/// 8e86d7a reads it (measured on both trees: equal).
void leftAlone() {
  for (final (file, position, cells) in _j) {
    test('(j) three decisions on $file|$position', () async {
      for (final (body, status, grams, source, basis) in cells) {
        final (db, r) = await _computed(file);
        await applyMatchOverride(db, _fx, r, position, {
          'raw': nutritionLines(r)[position].raw,
          ...body,
        });
        final row = d.rowOf(db, r, position);
        expect(
          (row.status, row.fdcId, row.gramSource, row.hold),
          (status, 173468, source, null),
          reason: '$body',
        );
        // RE-PIN (PG1 batch, v133): no cell is a no-grams pick any more
        // (Q2's pick on hearty-minestrone|0 keeps its step print).
        expect(row.grams, closeTo(grams, 1e-9), reason: '$body');
        final m = _matchAt(await matchesBody(db, _fx, r), position);
        expect((m['hold_note'], m['gram_basis']), (null, basis));
      }
    });
  }
}

/// R6 (f) (i), THE CLASS TABLE — v130's (i) for this batch's rows, the
/// class and not the cell: on EACH of the 36, the thirteen [_paths]
/// through the real PUT; after every step, and after a recompute at the
/// path's end, the stored row (status, record, grams, source, hold), the
/// matches GET's hold, `hold_note` and `gram_basis`, the portions' fills
/// and the recipe's status are the table's ([_step]): start = `auto` on
/// 173468 at g0 (the kept teaspoons x the salt's weight), `density`, B0;
/// the "nutrients of" note LAST whenever the record is 748608 and a basis
/// is shown; no hold, no hold note and no filled portion on any cell; the
/// recipe `partial` exactly while the grams are null and the row is not
/// skipped (`Q2: today's pick`), else its start status; the recompute
/// moves nothing — RE-PIN (Run 095 U21): but an un-skipped `auto` row on a
/// record that is no salt on a two-food seasoning key, which it re-matches
/// to the start cell (no decision holds the pick there) — since v142
/// (2026-12-11, lane D1) the un-skip itself re-matches it, so the
/// recompute moves nothing there either. The table is checked against an independent walk of the
/// shipped API on the replayed snapshot by kit/class_table.py (the batch's
/// fix.md: 0 differing).
void classTable() {
  for (final (file, position, grams, b0) in _moved) {
    test(
      '(f) (i) the thirteen paths on $file|$position',
      () async {
        for (final (name, path) in _paths) {
          final (db, r) = await _computed(file);
          final line = nutritionLines(r)[position];
          final start = db.nutritionFor(r.id)!.status;
          final _Cell first = (
            status: 'auto',
            fdcId: 173468,
            // RE-PIN (v140 batch, 2026-12-11, lane K): [_keptOn] (was the
            // kept teaspoons × [_perTeaspoon]).
            grams: _keptOn(173468, b0, line).$1,
            source: 'density',
            basis: b0,
            typed: false,
          );
          var cell = first;
          expect(cell.grams, closeTo(grams, 1e-9), reason: 'g0 of $file');
          // Run 095 U21: a two-food seasoning key (its key holds " and ").
          final twoFood = d.rowOf(db, r, position).itemKey!.contains(' and ');
          Future<void> reads(String at) async {
            // RE-PIN (v140 batch, 2026-12-11, lane K): a skipped row's
            // basis carries no "approximate" suffix (Run 046) — the kept
            // share's flag goes with the skip (measured).
            final want = cell.status == 'skipped'
                ? cell.basis?.replaceFirst(RegExp(r' · approximate \(.*$'), '')
                : cell.basis;
            final row = d.rowOf(db, r, position);
            expect(
              (row.status, row.fdcId, row.gramSource, row.hold),
              (cell.status, cell.fdcId, cell.source, null),
              reason: at,
            );
            if (cell.grams == null) {
              expect(row.grams, isNull, reason: at);
            } else {
              expect(row.grams, closeTo(cell.grams!, 1e-9), reason: at);
            }
            final item =
                ((await matchesBody(db, _fx, r))['items']! as List)[position]
                    as Map;
            final m = item['match']! as Map;
            expect(
              (m['hold'], m['hold_note'], m['gram_basis']),
              (
                null,
                null,
                want == null
                    ? null
                    : '$want'
                          '${cell.fdcId == 748608 && want != _unmeasured ? _oil : ''}',
              ),
              reason: at,
            );
            expect(
              [
                for (final p in item['portions']! as List) (p as Map)['fill'],
              ].nonNulls,
              isEmpty,
              reason: at,
            );
            expect(
              db.nutritionFor(r.id)!.status,
              cell.grams == null && cell.status != 'skipped'
                  ? 'partial'
                  : start,
              reason: at,
            );
          }

          await reads('$name start');
          for (final (i, body) in path.indexed) {
            await applyMatchOverride(db, _fx, r, position, {
              'raw': line.raw,
              ...body,
            });
            cell = _step(cell, body, line, b0, twoFood: twoFood);
            // RE-PIN (Run 095 U21): on a two-food seasoning key ("salt and
            // pepper": the key holds " and ") a pick of a record that is no
            // salt is the line's own — no decision — so an un-skip's `auto`
            // row on it is the engine's again and the recompute re-matches the
            // line: the start cell (pick748608-skip-unskip; measured on
            // 0616|0 and 0345|0). On a one-food key the decision carries it.
            // RE-PIN (v142, 2026-12-11, lane D1): the un-skip ITSELF runs
            // the compute (its `auto` row on the pick weighs nothing: no
            // grams), so the start cell is read right after the un-skip —
            // was: the un-skip left the pick with no grams (the recipe
            // `partial`) and only the RECOMPUTE below re-matched the line.
            if (body['skipped'] == false &&
                cell.status == 'auto' &&
                !_isSalt(cell.fdcId) &&
                twoFood) {
              cell = first;
            }
            await reads('$name #${i + 1} $body');
          }
          await matchAndCompute(db, _fx, r);
          await reads('$name RECOMPUTE');
        }
      },
      timeout: const Timeout(Duration(minutes: 3)),
    );
  }
}

/// The first `auto` 173468 row of each of the five keys outside the 36
/// (the walk's sources, on the replayed snapshot as on these fixtures).
const _sources = [
  ('0000-garlic-and-olive-oil-mashed-potatoes.yaml', 2, 'table salt'),
  ('0007-tuscan-style-beef-stew.yaml', 1, 'salt'),
  ('0000-italian-style-turkey-meatballs.yaml', 6, 'salt and pepper'),
  ('0022-broccoli-cheese-soup.yaml', 6, 'table salt and ground black pepper'),
  (
    '0032-spanish-chilled-almond-and-garlic-soup.yaml',
    5,
    'kosher salt and pepper',
  ),
];

/// A database holding the five sources and the 36, each computed.
Future<(SaltDatabase, List<Recipe>, List<Recipe>)> _library() async {
  final db = wp.tempDb();
  final sources = [for (final s in _sources) loadCorpusRecipe(s.$1)];
  final moved = [for (final m in _moved) loadCorpusRecipe(m.$1)];
  for (final r in [...sources, ...moved]) {
    wp.saveRecipe(db, r);
    await matchAndCompute(db, _fx, r);
  }
  return (db, sources, moved);
}

/// R6 (f) (k): a pick of 746775, and one of 748608, APPLIED TO ALL from
/// each key's source lands on every moved row of that key — `auto` on the
/// picked record, grams the kept teaspoons × the record's weight
/// ([_weight]), the row's basis B0 (+ the "nutrients of" note on 748608),
/// unheld, no hold note — and a recompute keeps it. On 8e86d7a the rule row
/// (`confirmed`) is a decision the reach leaves (the receipts' lines: the
/// walk's +16, +3, +10, +5, +2 on the snapshot). And FROM the first moved
/// row of each key, a pick of 746775 applied to all: the receipt, and the
/// source row itself a pick (`Q2: today's pick`: RE-PIN (PG1 batch, v133)
/// — its kept prints on 746775, where it stored no grams).
void applyAll() {
  for (final (fdcId, note, landedInto) in [
    (746775, '', _landedInto),
    (748608, _oil, _landedInto748608),
  ]) {
    test('(k) a pick of $fdcId applied to all from each key lands on every '
        'moved row', () async {
      final (db, sources, moved) = await _library();
      final landed = [
        for (final (k, (_, position, _)) in _sources.indexed)
          (await applyMatchOverride(db, _fx, sources[k], position, {
            'raw': nutritionLines(sources[k])[position].raw,
            'fdc_id': fdcId,
            'apply_to_all': true,
          }))!.lines,
      ];
      expect(landed, landedInto);
      for (final (i, (file, position, _, b0)) in _moved.indexed) {
        final line = nutritionLines(moved[i])[position];
        // RE-PIN (Run 095 U21): the oil is no salt — on a one-food key's
        // row it lands at 0 g `unmeasured` (the step print is the salt's);
        // a two-food key's row it never reaches keeps 173468 at the kept
        // prints (`density`).
        final row0 = d.rowOf(db, moved[i], position);
        final twoFood = row0.itemKey!.contains(' and ');
        final (
          int at,
          double grams,
          String source,
          String basis,
        ) = _isSalt(fdcId)
            // RE-PIN (v140 batch, 2026-12-11, lane K): [_keptOn] (was
            // [_weight] of the kept teaspoons).
            ? (
                fdcId,
                _keptOn(fdcId, b0, line).$1,
                _keptOn(fdcId, b0, line).$2,
                '$b0$note',
              )
            : twoFood
            ? (173468, _keptOn(173468, b0, line).$1, 'density', b0)
            : (fdcId, 0.0, 'unmeasured', _unmeasured);
        Future<void> reads(String where) async {
          final row = d.rowOf(db, moved[i], position);
          expect(
            (row.status, row.fdcId, row.gramSource, row.hold),
            ('auto', at, source, null),
            reason: where,
          );
          expect(row.grams, closeTo(grams, 1e-9), reason: where);
          final m = _matchAt(await matchesBody(db, _fx, moved[i]), position);
          expect(
            (m['hold'], m['hold_note'], m['gram_basis']),
            (null, null, basis),
            reason: where,
          );
        }

        await reads('$file as applied');
        await matchAndCompute(db, _fx, moved[i]);
        await reads('$file recomputed');
      }
    }, timeout: const Timeout(Duration(minutes: 3)));
  }
  test(
    '(k) a pick of 746775 applied to all FROM a moved row of each key',
    () async {
      final (db, _, moved) = await _library();
      final seen = <String>{};
      final receipts = <(String, int, int)>[];
      for (final (i, (file, position, _, b0)) in _moved.indexed) {
        final key = d.rowOf(db, moved[i], position).itemKey!;
        if (!seen.add(key)) continue;
        final ap = (await applyMatchOverride(db, _fx, moved[i], position, {
          'raw': nutritionLines(moved[i])[position].raw,
          'fdc_id': 746775,
          'apply_to_all': true,
        }))!;
        receipts.add((file, ap.recipes, ap.lines));
        final row = d.rowOf(db, moved[i], position);
        // RE-PIN (PG1 batch, v133): Q2's pick — the source row itself now
        // keeps its kept prints on 746775 ([_weight]; was no grams).
        // RE-PIN (v140 batch, 2026-12-11, lane K): [_keptOn] (was
        // [_weight] of the kept teaspoons).
        final (grams, source) = _keptOn(
          746775,
          b0,
          nutritionLines(moved[i])[position],
        );
        expect(
          (row.status, row.fdcId, row.gramSource),
          ('overridden', 746775, source),
          reason: file,
        );
        expect(row.grams, closeTo(grams, 1e-9), reason: file);
      }
      expect(receipts, _landedFrom);
    },
    timeout: const Timeout(Duration(minutes: 3)),
  );
}

/// R6 (f) (l): BOTH REVIEW QUEUES on the 36 and the 17 computed — no moved
/// row enters a queue (each is unheld before, the `confirmed` rule row,
/// and after); the totals the same on 8e86d7a (measured).
void queues() {
  test('(l) the plain and the grouped review queue', () async {
    final db = wp.tempDb();
    final listed = <String>{};
    for (final (file, position) in [
      for (final m in _moved) (m.$1, m.$2),
      for (final m in _rule17) (m.$1, m.$2),
    ]) {
      final r = loadCorpusRecipe(file);
      wp.saveRecipe(db, r);
      await matchAndCompute(db, _fx, r);
      listed.add('${r.id}|$position');
    }
    final q = buildNutritionReview(db, page: 1, limit: 100000);
    final g = buildNutritionReview(db, page: 1, limit: 100000, grouped: true);
    final items = [
      for (final i in (q['items']! as List).cast<Map<String, Object?>>())
        '${(i['recipe']! as Map)['id']}|${i['position']}',
    ];
    expect(items.where(listed.contains), isEmpty);
    expect(
      (q['total'], g['groups'], g['finishable'], g['open_recipes']),
      _queue,
    );
  });
}

/// THE OWNER GATE's (g5) through the compute and a person's decisions:
/// pan-seared-brined-salmon with ONE step re-typed (SYNTHESIZED, a stated
/// exception — no salt print of the corpus has `times` 0: step 2 as a
/// counted repeat, ultimate-grilled-pizza|12's wording, each fillet adding
/// the brine's own "½ cup"). The compute lands the 0 g seasoning rule row,
/// as it does the 17 rule rows (as the batch returned it the compute
/// threw); a pick stores no grams (Q2: today's pick) and a Confirm counts
/// 0 g under the shipped words.
void gateRepeat() {
  test('(g5c) a real brine recipe, step 2 re-typed as a repeat adding the '
      "brine's amount: the rule row, then a person's 0 g", () async {
    final base = loadCorpusRecipe('0256-pan-seared-brined-salmon.yaml');
    final r = base.copyWith(
      steps: [
        for (final s in base.steps)
          s.number == 2
              ? s.copyWith(
                  text:
                      'Season 1 fillet with ½ teaspoon salt. Repeat with remaining 3 fillets, adding ½ cup salt for each fillet.',
                )
              : s,
      ],
    );
    final line = nutritionLines(r)[0];
    expect(line.raw, 'Kosher salt and pepper');
    final db = wp.tempDb();
    wp.saveRecipe(db, r);
    expect(await matchAndCompute(db, _fx, r), isNull);
    var row = d.rowOf(db, r, 0);
    expect(
      (row.status, row.fdcId, row.grams, row.gramSource, row.hold),
      ('confirmed', null, null, null, null),
    );
    await applyMatchOverride(db, _fx, r, 0, {
      'raw': line.raw,
      'fdc_id': 173468,
    });
    row = d.rowOf(db, r, 0);
    expect((row.status, row.fdcId, row.grams), ('overridden', 173468, null));
    await applyMatchOverride(db, _fx, r, 0, {
      'raw': line.raw,
      'confirmed': true,
    });
    for (final at in ['confirmed', 'recomputed']) {
      if (at == 'recomputed') await matchAndCompute(db, _fx, r);
      row = d.rowOf(db, r, 0);
      expect(
        (row.status, row.fdcId, row.grams, row.gramSource, row.hold),
        ('confirmed', 173468, 0.0, 'unmeasured', null),
        reason: at,
      );
      final m = _matchAt(await matchesBody(db, _fx, r), 0);
      expect(
        (m['hold'], m['hold_note'], m['gram_basis']),
        (null, null, 'no amount on the line — counted as 0 g'),
        reason: at,
      );
    }
  });
}

IngredientLine _line(String raw) {
  final p = parseIngredientLine(raw);
  return IngredientLine(
    raw: raw,
    item: p.item,
    prep: p.prep,
    amounts: p.amounts,
  );
}

/// A recipe of [lines] and [steps] (SYNTHESIZED: a STATED exception — each
/// case names the shape the corpus cannot print and the corpus sentences
/// its wording follows).
Recipe _syn(List<String> lines, List<String> steps) => Recipe(
  id: 'syn',
  title: 'syn',
  slug: 'syn',
  source: const RecipeSource(name: 'Test', type: 'book'),
  ingredients: [
    IngredientGroup(items: [for (final raw in lines) _line(raw)]),
  ],
  steps: [
    for (final (i, s) in steps.indexed) RecipeStep(number: i + 1, text: s),
  ],
);

/// [_syn] with HEADED groups and LABELLED steps (SYNTHESIZED), as the
/// cookbook prints them: a heading "BRINE", its steps' label "FOR THE
/// BRINE" — a line's prints are its own group's steps' alone.
Recipe _synScoped(
  List<(String, List<String>)> groups,
  List<(String, String)> steps,
) => Recipe(
  id: 'syn',
  title: 'syn',
  slug: 'syn',
  source: const RecipeSource(name: 'Test', type: 'book'),
  ingredients: [
    for (final (group, lines) in groups)
      IngredientGroup(
        group: group,
        items: [for (final raw in lines) _line(raw)],
      ),
  ],
  steps: [
    for (final (i, (group, text)) in steps.indexed)
      RecipeStep(
        number: i + 1,
        label: 'FOR THE $group',
        text: text,
      ),
  ],
);

/// THE OWNER GATE's (g10), (g11) and (g12): what the WHOLE item of a line
/// [measuredStepSalt] refuses as a medium reads — a person's pick and
/// Confirm are weighed by it ([engineOutcome] asks the whole item).
enum _Whole {
  /// No medium: the salt's own ask refused the line ((g10)).
  none,

  /// A medium the policy zeroes, unheld: a brine, the line's second food
  /// its co-solute ((g9)), or a soak by the line's own words ((g11)).
  policy,

  /// A held medium: drained cooking water, a salt bath, cheese milk.
  held,

  /// A kept cooking liquid ([keptLiquidOf], (g12)): as a held medium, but
  /// a pick stores NO grams and the row stays HELD `partial_pour_away` —
  /// its note the kept part (on a one-food line, with the salt eaten
  /// outside it) — until the person confirms, types or skips.
  pour,
}

/// A cell of the refused-line walk: the stored row and what the GET shows
/// (the row's hold and the GET's are ONE value — null in every cell but a
/// pick on a kept cooking liquid's line, [_Whole.pour]).
typedef _Seen = ({
  String status,
  int? fdcId,
  double? grams,
  String? source,
  String? hold,
  String? note,
  String? basis,
});

/// The 0 g seasoning rule row.
const _Seen _ruleRow = (
  status: 'confirmed',
  fdcId: null,
  grams: null,
  source: null,
  hold: null,
  note: null,
  basis: null,
);

/// Nine sequences of a person's decisions on a rule row.
const _refusedWalks = <(String, List<Map<String, Object>>)>[
  (
    'confirm',
    [
      {'confirmed': true},
    ],
  ),
  (
    'typed',
    [
      {'grams': 5},
    ],
  ),
  (
    'skip-unskip',
    [
      {'skipped': true},
      {'skipped': false},
    ],
  ),
  (
    'pick173468-confirm-skip-unskip',
    [
      {'fdc_id': 173468},
      {'confirmed': true},
      {'skipped': true},
      {'skipped': false},
    ],
  ),
  (
    'pick173468-typed-confirm-skip-unskip',
    [
      {'fdc_id': 173468},
      {'grams': 5},
      {'confirmed': true},
      {'skipped': true},
      {'skipped': false},
    ],
  ),
  (
    'pick173468-skip-unskip',
    [
      {'fdc_id': 173468},
      {'skipped': true},
      {'skipped': false},
    ],
  ),
  (
    'pick746775-confirm',
    [
      {'fdc_id': 746775},
      {'confirmed': true},
    ],
  ),
  (
    'pick748608-confirm',
    [
      {'fdc_id': 748608},
      {'confirmed': true},
    ],
  ),
  (
    'pick173430-pick173468-confirm',
    [
      {'fdc_id': 173430},
      {'fdc_id': 173468},
      {'confirmed': true},
    ],
  ),
];

/// The walk's rule for one PUT [body] on [cell], null where the PUT is
/// refused (422) — DERIVED from the rules, never read from the engine. A
/// pick stores the record with NO grams (`Q2: today's pick`), at 0 g
/// `discarded` where the whole item reads a held medium — and where it
/// reads a kept cooking liquid the pick's row is HELD `partial_pour_away`,
/// its note [liquid]: the kept part and, on a one-food line, the salt
/// eaten outside it. Typed grams need a
/// record — refused on the rule row — and are the person's from then on. A
/// Confirm keeps the rule row; on a record it weighs as the compute asks
/// the line: the kept ½ teaspoon ([_weight], the basis [kept]) where the
/// whole item reads no medium, 0 g `discarded` where it reads one. A skip
/// changes the status alone (a held pick's row is unheld by it); an
/// un-skip is the engine's answer again, the
/// rule row — typed grams stay. THE MODEL'S LIMIT: it is [_refusedWalks]'
/// model alone — the nine send ONE verb a PUT (the app also sends a pick
/// or a Confirm together with grams: the tree stores both — the grams
/// "entered by hand" — where the model reads one verb) and no
/// `confirmed: false` (a no-op on the tree; the model reads the rule row),
/// type grams only on the rule row and on a row
/// picked to 173468 (on a confirmed row typed grams keep the row's status,
/// on a skipped row they make it `overridden` — Run 095 U28,
/// nutrition_v134_p_test.dart; on a row picked to 748608 their basis ends with its
/// "nutrients of" note), type no 0 g (refused, 422), Confirm no skipped
/// row and, where the whole item reads no medium, Confirm no row picked to
/// a record outside [_weight]'s four — 173468, 746775, 748608 and, since
/// the PG1 batch's RE-PIN, 173430 (the tree accepts that Confirm, where
/// [_weight] throws).
_Seen? _decided(
  _Seen cell,
  Map<String, Object> body,
  _Whole whole,
  double perTeaspoon,
  String kept,
  String? liquid,
) {
  const poured = 'poured away — counted as 0 g';
  final typed = cell.source == 'override';
  _Seen same(String status, {String? note}) => (
    status: status,
    fdcId: cell.fdcId,
    grams: cell.grams,
    source: cell.source,
    hold: null,
    note: note,
    basis: cell.basis,
  );
  _Seen zero(String status, int fdcId, String? note) => (
    status: status,
    fdcId: fdcId,
    grams: 0,
    source: 'discarded',
    hold: null,
    note: note,
    basis: poured,
  );
  if (body['fdc_id'] case final int fdcId) {
    final pour = whole == _Whole.pour;
    return whole == _Whole.held
        ? zero('overridden', fdcId, 'poured away after your pick')
        : (
            status: 'overridden',
            fdcId: fdcId,
            grams: null,
            source: null,
            hold: pour ? 'partial_pour_away' : null,
            note: pour ? liquid : null,
            basis: null,
          );
  }
  if (body['grams'] case final num grams) {
    return cell.fdcId == null
        ? null
        : (
            status: 'overridden',
            fdcId: cell.fdcId,
            grams: grams.toDouble(),
            source: 'override',
            hold: null,
            note: null,
            basis: 'entered by hand',
          );
  }
  if (body['confirmed'] == true) {
    final fdcId = cell.fdcId;
    if (fdcId == null) return cell;
    if (typed) return same('confirmed');
    switch (whole) {
      // RE-PIN (Run 095 U21, matcher v134): a record that is no salt weighs
      // no salt print — its Confirm is 0 g `unmeasured` (was 748608 at the
      // kept ½ teaspoon `density`, the basis [kept] + its note).
      case _Whole.none when !_isSalt(fdcId):
        return (
          status: 'confirmed',
          fdcId: fdcId,
          grams: 0,
          source: 'unmeasured',
          hold: null,
          note: null,
          basis: _unmeasured,
        );
      case _Whole.none:
        final (g, source) = _weight(fdcId, .5, perTeaspoon);
        return (
          status: 'confirmed',
          fdcId: fdcId,
          grams: g,
          source: source,
          hold: null,
          note: null,
          basis: '$kept${fdcId == 748608 ? _oil : ''}',
        );
      case _Whole.policy:
        return zero('confirmed', fdcId, null);
      case _Whole.held || _Whole.pour:
        return zero('confirmed', fdcId, 'poured away after your confirm');
    }
  }
  if (body['skipped'] == true) return same('skipped');
  return typed ? same('overridden') : _ruleRow;
}

/// [r]'s first line — one [measuredStepSalt] refuses as a medium — through
/// the weigher (the kept ½ teaspoon, the basis [kept]: it reads the shape
/// all the same), the compute and [_refusedWalks] through the real PUT:
/// after every step, and after a recompute at each sequence's end, the
/// stored row and the GET are [_decided]'s — unheld, but a pick on a kept
/// cooking liquid's line ([liquid], its kept part).
Future<void> _walkRefused(
  Recipe r,
  _Whole whole,
  String kept,
  String at, {
  String? liquid,
}) async {
  final line = nutritionLines(r)[0];
  final per = _perTeaspoon(line);
  final g = stepAmountGrams(
    r,
    line,
    await _fx.food(173468),
    normalizeItem(lineItemOf(line)),
  );
  expect(g?.grams, closeTo(.5 * per, 1e-9), reason: at);
  expect(g?.basis, kept, reason: at);
  for (final (label, bodies) in _refusedWalks) {
    final db = wp.tempDb();
    wp.saveRecipe(db, r);
    expect(await matchAndCompute(db, _fx, r), isNull);
    var cell = _ruleRow;
    Future<void> reads(String step) async {
      final where = '$at: $label $step';
      final row = d.rowOf(db, r, 0);
      expect(
        (row.status, row.fdcId, row.gramSource, row.hold),
        (cell.status, cell.fdcId, cell.source, cell.hold),
        reason: where,
      );
      expect(
        row.grams,
        cell.grams == null ? isNull : closeTo(cell.grams!, 1e-9),
        reason: where,
      );
      final m = _matchAt(await matchesBody(db, _fx, r), 0);
      expect(
        (m['hold'], m['hold_note'], m['gram_basis']),
        (cell.hold, cell.note, cell.basis),
        reason: where,
      );
    }

    await reads('computed');
    for (final (k, body) in bodies.indexed) {
      final next = _decided(cell, body, whole, per, kept, liquid);
      Future<Object?> put() =>
          applyMatchOverride(db, _fx, r, 0, {'raw': line.raw, ...body});
      if (next == null) {
        await expectLater(
          put,
          throwsA(
            isA<AppException>().having((e) => e.statusCode, 'statusCode', 422),
          ),
          reason: '$at: $label step ${k + 1}',
        );
      } else {
        await put();
        cell = next;
      }
      await reads('step ${k + 1}');
    }
    await matchAndCompute(db, _fx, r);
    await reads('recomputed');
  }
}

/// R6 (g), THE STATED-EQUIVALENT SHAPES (the orchestrator's Q4: synthesized
/// pins), each read through [stepAmountGrams] — the engine row's and a
/// person's decision's weigher (`lineGrams`).
void synthesized() {
  group('v131 synthesized shapes (stated exceptions)', () {
    test('(g1) two endings: one clause per ending, in first-print order', () async {
      // SYNTHESIZED: no corpus line drops prints to two media (R2 (c), the
      // orchestrator's Q1 = A — one clause per ENDING since the owner gate:
      // the two brine prints share theirs). The wording joins
      // pasta-with-garlic-and-oil's step 1 (0322: a pot of salted water,
      // drained) and best-roast-chicken-with-root-vegetables' step 1
      // (0143: "Dissolve ½ cup salt and sugar in 2 quarts cold water in
      // large container"), twice for two brine amounts, the drained print
      // FIRST. The line's own medium is a brine here (a dissolving sentence
      // names its salt), so `measuredStepSalt` is false — the weigher reads
      // the shape all the same.
      final r = _syn(
        ['Table salt', '4 bone-in chicken breasts', '1 pound spaghetti'],
        [
          'Bring 4 quarts water to boil in large pot. Add pasta and 1 tablespoon salt and cook, stirring often, until al dente. Drain pasta.',
          'Dissolve ½ cup salt and sugar in 2 quarts cold water in large container. Submerge chicken in brine and refrigerate for 1 hour.',
          'Dissolve ¼ cup salt in 1 quart cold water in second container. Remove chicken from first brine, submerge in second brine, and refrigerate for 30 minutes. Remove chicken from brine and pat dry.',
          'Season chicken with ½ teaspoon salt and roast until done.',
        ],
      );
      final line = nutritionLines(r)[0];
      final n = normalizeItem(lineItemOf(line));
      expect(
        [
          for (final p in stepAmountsOf(r, line))
            '${p.amount}=${_mediumOf(r, p.amount, 'table salt')?.name}',
        ],
        [
          '1 tablespoon=cookingWater',
          '½ cup=brine',
          '¼ cup=brine',
          '½ teaspoon=null',
        ],
      );
      final g = stepAmountGrams(r, line, await _fx.food(173468), n)!;
      expect(g.grams, closeTo(3.0066412, 1e-9));
      expect(
        g.basis,
        'from step 4: ½ teaspoon (no amount on the line) · not counted: 1 '
        'tablespoon the steps drain off or discard · not counted: ½ cup + ¼ '
        'cup the steps leave out of the food',
      );
    });
    test('(g2) a counted repeat leaves a brine print: "base left", never '
        'dropped', () async {
      // SYNTHESIZED: no salt print of the corpus has `times` 0 (the
      // census). The repeat follows ultimate-grilled-pizza|12 ("Repeat with
      // remaining 2 dough rounds, adding 1 tablespoon oil … for each
      // round"), the brine 0143's step 1. Step 2's "½ cup" is the print the
      // repeat leaves (times 0): no medium is asked of it (C1's counted
      // read), so it is named "base left"; step 1's "½ cup" is the brine's.
      final r = _syn(
        ['Table salt', '3 bone-in pork chops'],
        [
          'Dissolve ½ cup salt in 2 quarts cold water in large container. Submerge chops in brine and refrigerate for 1 hour. Remove chops from brine and pat dry.',
          'Season 1 chop with ½ cup salt. Repeat with remaining 2 chops, adding ¼ teaspoon salt for each chop.',
        ],
      );
      final line = nutritionLines(r)[0];
      final g = stepAmountGrams(
        r,
        line,
        await _fx.food(173468),
        normalizeItem(lineItemOf(line)),
      )!;
      expect(g.grams, closeTo(3 * 1.5033206, 1e-9));
      expect(
        g.basis,
        'from step 2: ¼ teaspoon × 3 (the ½ cup base left; no amount on the '
        'line) · not counted: ½ cup the steps leave out of the food',
      );
    });
    test(
      '(g2b) a counted repeat leaves a LOST print: dropped and named',
      () async {
        // SYNTHESIZED (as (g2)): the left print's sentence drains it
        // (`_lostSaltPrint`), so it is dropped to drained cooking water and
        // named in the clause — a lost print needs no counted read.
        // RE-PIN (v140 batch, 2026-12-11, lane S, (b''')): a DRY toss then
        // drain is a dry draw the steps keep, no longer lost — the input
        // now tosses in water (a pot, arm (a)) so the print stays LOST, as
        // this test asks; the dry toss's reading is pinned just below (was
        // 'Toss 1 chop with 1 teaspoon salt in bowl and drain. …').
        final r = _syn(
          ['Table salt', '3 bone-in pork chops'],
          [
            'Toss 1 chop with 1 teaspoon salt and 2 cups water in bowl and drain. Repeat with remaining 2 chops, adding ¼ teaspoon salt for each chop.',
          ],
        );
        final line = nutritionLines(r)[0];
        final n = normalizeItem(lineItemOf(line));
        expect(measuredStepSalt(r, line, n), isTrue);
        final g = stepAmountGrams(r, line, await _fx.food(173468), n)!;
        expect(g.grams, closeTo(3 * 1.5033206, 1e-9));
        expect(
          g.basis,
          'from step 1: ¼ teaspoon × 3 (no amount on the line) · not counted: '
          '1 teaspoon the steps drain off or discard',
        );
      },
    );
    test('(g2c) v140: the same left print tossed DRY is no longer lost — '
        'named "base left", never weighed', () async {
      // SYNTHESIZED: (g2b)'s input before v140 (measured on both trees).
      final r = _syn(
        ['Table salt', '3 bone-in pork chops'],
        [
          'Toss 1 chop with 1 teaspoon salt in bowl and drain. Repeat with remaining 2 chops, adding ¼ teaspoon salt for each chop.',
        ],
      );
      final line = nutritionLines(r)[0];
      final n = normalizeItem(lineItemOf(line));
      expect(measuredStepSalt(r, line, n), isTrue);
      final g = stepAmountGrams(r, line, await _fx.food(173468), n)!;
      expect(g.grams, closeTo(3 * 1.5033206, 1e-9));
      expect(
        g.basis,
        'from step 1: ¼ teaspoon × 3 (the 1 teaspoon base left; no amount on '
        'the line)',
      );
    });
    test('(g4) a brine print BY WEIGHT: the line’s own salt word weighs it '
        '(closer round 2, verifier round 2’s D1’)', () async {
      // SYNTHESIZED: no corpus step prints a salt by weight (every "ounces
      // … salt" of the corpus is salt pork). The wording is
      // best-roast-chicken-with-root-vegetables' step 1 (0143: "Dissolve ½
      // cup salt and sugar in 2 quarts cold water in large container")
      // with a weight for the volume, ONE salt line (guard (i) holds). The
      // medium's `_mediumMl` reads a weight print through the density of
      // the salt WORD the weigher passes on (`seasoningSaltOf`): kosher
      // salt's 1½ ounces is above the brine's 44 ml, table salt's is not —
      // so asked as 'salt' the print is no brine and the line counts both.
      final r = _syn(
        ['Kosher salt', '1 whole chicken'],
        [
          'Dissolve 1½ ounces kosher salt in 2 quarts cold water in large container. Submerge chicken in brine and refrigerate for 1 hour. Remove chicken from brine and pat dry.',
          'Season chicken with ½ teaspoon kosher salt and roast until done.',
        ],
      );
      final line = nutritionLines(r)[0];
      final n = normalizeItem(lineItemOf(line));
      expect(_mediumOf(r, '1½ ounces', 'kosher salt'), DiscardedMedium.brine);
      expect(_mediumOf(r, '1½ ounces', 'salt'), isNull);
      final g = stepAmountGrams(r, line, await _fx.food(173468), n)!;
      // A dissolving sentence names its salt: the line's own medium is a
      // brine, as in (g1) — the weigher reads the shape all the same.
      expect(measuredStepSalt(r, line, n), isFalse);
      expect(g.grams, closeTo(1.499993579, 1e-9));
      expect(
        g.basis,
        'from step 2: ½ teaspoon (no amount on the line) · not counted: 1½ '
        'ounces the steps leave out of the food',
      );
    });
    const brine =
        'Dissolve ¼ cup salt in 2 quarts cold water in large container. Submerge chops in brine and refrigerate for 1 hour. Remove chops from brine and pat dry.';
    test('(g5) a counted repeat whose print a brine takes, its base print '
        'left: nothing is counted (the owner gate)', () async {
      // SYNTHESIZED (as (g2): no salt print of the corpus has `times` 0).
      // (g2)'s repeat with the brine's own amount as the amount each chop
      // ADDS, on a "Salt and pepper" line — its own medium is none, as the
      // eight brine rows'. The brine takes step 2's "¼ cup" (× 3); what is
      // left is "½ teaspoon", the print the repeat leaves (times 0: named,
      // never weighed). Nothing is counted: the line is not measured — it
      // stays the seasoning rule row — and the weigher answers null. As the
      // batch returned it the line read measured and the weigher threw.
      final r = _syn(
        ['Salt and pepper', '3 bone-in pork chops'],
        [
          brine,
          'Season 1 chop with ½ teaspoon salt. Repeat with remaining 2 chops, adding ¼ cup salt for each chop.',
        ],
      );
      final line = nutritionLines(r)[0];
      final n = normalizeItem(lineItemOf(line));
      expect(discardedMediumOf(r, line, seasoningSaltOf(n)!), isNull);
      expect(
        [for (final p in stepAmountsOf(r, line)) '${p.step + 1}: ${p.amount}'],
        ['1: ¼ cup', '2: ¼ cup'],
      );
      expect(_mediumOf(r, '¼ cup', 'salt'), DiscardedMedium.brine);
      expect(measuredStepSalt(r, line, n), isFalse);
      expect(stepAmountGrams(r, line, await _fx.food(173468), n), isNull);
    });
    test('(g5b) the same repeat adding an amount no medium takes: counted, '
        'the base print named (the owner gate)', () async {
      // SYNTHESIZED (as (g5)): the line IS measured when a counted print is
      // kept beside the print the repeat leaves.
      final r = _syn(
        ['Salt and pepper', '3 bone-in pork chops'],
        [
          brine,
          'Season 1 chop with ½ teaspoon salt. Repeat with remaining 2 chops, adding ¼ teaspoon salt for each chop.',
        ],
      );
      final line = nutritionLines(r)[0];
      final n = normalizeItem(lineItemOf(line));
      expect(measuredStepSalt(r, line, n), isTrue);
      final g = stepAmountGrams(r, line, await _fx.food(173468), n);
      expect(g?.grams, closeTo(3 * 1.5033206, 1e-9));
      expect(
        g?.basis,
        'from step 2: ¼ teaspoon × 3 (the ½ teaspoon base left; no amount on '
        'the line) · not counted: ¼ cup the steps leave out of the food',
      );
    });
    test('(g6) two media under ONE ending, a drained print between them: '
        'one clause per ending (the owner gate)', () async {
      // SYNTHESIZED: no corpus line drops prints to two media (as (g1)).
      // A brine (0143's step 1 without its sugar), a print the steps lose
      // (shepherds-pie's step 1, 0094: "Toss beef with 2 tablespoons water,
      // 1 teaspoon salt, …") and a salted, rinsed vegetable — a `saltBath`, the
      // brine's ending. The two left-out prints share ONE clause, in print
      // order; the endings stand in the order of their first dropped
      // print. As the batch returned it (a clause per medium) the left-out
      // ending came twice, the drained one between.
      final r = _syn(
        [
          'Salt and pepper',
          '1 (4-pound) whole chicken',
          '2 pounds green cabbage',
          '1 pound ground beef',
          '½ teaspoon baking soda',
        ],
        [
          'Dissolve ½ cup salt in 2 quarts cold water in large container. Submerge chicken in brine and refrigerate for 1 hour. Remove chicken from brine and pat dry with paper towels.',
          // RE-PIN (v138 batch, 2026-12-09, R-A (a')): the shepherd's-pie
          // step alone is no longer lost (nothing drains the beef's water);
          // its own step now drains it, so the print stays a lost print with
          // no medium (was the step without "Drain beef.").
          'Toss beef with 2 tablespoons water, 1 teaspoon salt, and baking soda in bowl until thoroughly combined. Drain beef.',
          'Toss cabbage with 2 tablespoons salt in colander and let drain for 1 hour. Rinse cabbage and pat dry.',
          'Season chicken with ½ teaspoon salt and roast until done.',
        ],
      );
      final line = nutritionLines(r)[0];
      final n = normalizeItem(lineItemOf(line));
      expect(
        [
          for (final p in stepAmountsOf(r, line))
            '${p.amount}=${_mediumOf(r, p.amount, 'salt')?.name}',
        ],
        [
          '½ cup=brine',
          '1 teaspoon=null',
          '2 tablespoons=saltBath',
          '½ teaspoon=null',
        ],
      );
      expect(measuredStepSalt(r, line, n), isTrue);
      final g = stepAmountGrams(r, line, await _fx.food(173468), n);
      expect(g?.grams, closeTo(3.0066412, 1e-9));
      expect(
        g?.basis,
        'from step 4: ½ teaspoon (no amount on the line) · not counted: ½ cup '
        '+ 2 tablespoons the steps leave out of the food · not counted: 1 '
        'teaspoon the steps drain off or discard',
      );
    });
    test('(g5d) a counted repeat whose print the steps LOSE, its base print '
        'left: nothing is counted (the owner gate)', () async {
      // SYNTHESIZED (as (g5): no salt print of the corpus has `times` 0).
      // (g5)'s repeat with the amount each chop adds going into water a
      // LATER step drains (`_lostSaltPrint`: the print's sentence names
      // water) — no medium takes it, the steps lose it. What is left is the
      // print the repeat leaves: the line is not measured and the weigher
      // answers null. On 8e86d7a this shape THREW (`_weighPrints`), the
      // recipe's whole compute with it; the gate's two guards close it.
      final r = _syn(
        ['Salt and pepper', '3 bone-in pork chops'],
        [
          'Season 1 chop with ½ teaspoon salt. Repeat with remaining 2 chops, adding ¼ teaspoon salt to water for each chop.',
          // RE-PIN (v138 batch, 2026-12-09, R-A (a')): a later drain must be
          // the print's own — "the water" refers back to it (was "Drain
          // chops and pat dry with paper towels.", which the compute's
          // chicken variant below no longer reads as the chops' drain).
          'Drain the water from chops and pat dry with paper towels.',
        ],
      );
      final line = nutritionLines(r)[0];
      final n = normalizeItem(lineItemOf(line));
      expect(
        [for (final p in stepAmountsOf(r, line)) '${p.step + 1}: ${p.amount}'],
        ['1: ¼ teaspoon'],
      );
      expect(_mediumOf(r, '¼ teaspoon', 'salt'), isNull);
      expect(measuredStepSalt(r, line, n), isFalse);
      expect(stepAmountGrams(r, line, await _fx.food(173468), n), isNull);
      // Through the compute, the same steps beside a line whose search is
      // recorded ("bone-in pork chops" is none): the 0 g seasoning rule
      // row, where 8e86d7a's compute threw.
      final c = _syn(
        ['Salt and pepper', '1 (4-pound) whole chicken'],
        [for (final s in r.steps) s.text],
      );
      expect(measuredStepSalt(c, nutritionLines(c)[0], n), isFalse);
      final db = wp.tempDb();
      wp.saveRecipe(db, c);
      expect(await matchAndCompute(db, _fx, c), isNull);
      final row = d.rowOf(db, c, 0);
      expect(
        (row.status, row.fdcId, row.grams, row.gramSource, row.hold),
        ('confirmed', null, null, null, null),
      );
    });
    const pot =
        'Bring 4 quarts water to boil in large pot. Add pasta and 1 tablespoon salt and cook, stirring often, until al dente. Drain pasta.';
    const roast = 'Season chicken with ½ teaspoon salt and roast until done.';
    String brineOf(String amount) =>
        'Dissolve $amount salt in 2 quarts cold water in large container. Submerge chicken in brine and refrigerate for 1 hour. Remove chicken from brine and pat dry with paper towels.';
    test('(g7) one amount dropped twice under one ending: named once per '
        'PRINT (the owner gate)', () async {
      // SYNTHESIZED: no stored clause of the corpus names an amount twice
      // (57 clauses, two amounts at most). Two pots of salted water
      // (pasta-with-garlic-and-oil's step 1, 0322), then two brines (0143's
      // step 1 without its sugar) with ONE pot: every dropped print is
      // named, a repeated amount as often as it is printed — a clause that
      // named each distinct amount once would understate what is left out.
      final lines = [
        'Salt and pepper',
        '1 (4-pound) whole chicken',
        '1 pound spaghetti',
      ];
      for (final (steps, basis) in [
        (
          [
            pot,
            roast,
            'Bring 4 quarts water to boil in large pot. Add pasta and 1 tablespoon salt and cook until al dente. Drain pasta.',
          ],
          'from step 2: ½ teaspoon (no amount on the line) · not counted: 1 '
              'tablespoon + 1 tablespoon the steps drain off or discard',
        ),
        (
          [brineOf('½ cup'), pot, brineOf('½ cup'), roast],
          'from step 4: ½ teaspoon (no amount on the line) · not counted: ½ '
              'cup + ½ cup the steps leave out of the food · not counted: 1 '
              'tablespoon the steps drain off or discard',
        ),
      ]) {
        final r = _syn(lines, steps);
        final line = nutritionLines(r)[0];
        final n = normalizeItem(lineItemOf(line));
        expect(measuredStepSalt(r, line, n), isTrue);
        final g = stepAmountGrams(r, line, await _fx.food(173468), n);
        expect(g?.grams, closeTo(3.0066412, 1e-9));
        expect(g?.basis, basis);
      }
    });
    test('(g8) nine prints under one ending: the clause cut at eight, the '
        'count per print (the owner gate)', () async {
      // SYNTHESIZED (a format shape: no stored clause of the corpus names
      // more than two amounts): nine brines, "¼ cup" twice. The clause
      // names the first eight prints and counts all nine — never the eight
      // distinct amounts, never the nine in full.
      final r = _syn(
        ['Salt and pepper', '1 (4-pound) whole chicken'],
        [
          for (final amount in [
            '¼ cup',
            '½ cup',
            '¼ cup',
            '⅓ cup',
            '¾ cup',
            '1 cup',
            '2 tablespoons',
            '3 tablespoons',
            '6 tablespoons',
          ])
            brineOf(amount),
          roast,
        ],
      );
      final line = nutritionLines(r)[0];
      final n = normalizeItem(lineItemOf(line));
      expect(measuredStepSalt(r, line, n), isTrue);
      final g = stepAmountGrams(r, line, await _fx.food(173468), n);
      expect(g?.grams, closeTo(3.0066412, 1e-9));
      expect(
        g?.basis,
        'from step 10: ½ teaspoon (no amount on the line) · not counted: ¼ '
        'cup + ½ cup + ¼ cup + ⅓ cup + ¾ cup + 1 cup + 2 tablespoons + 3 '
        'tablespoons + … (9 in all) the steps leave out of the food',
      );
    });
    test('(g9) "Salt and pepper" whose PEPPER the brine takes: the rule row, '
        'never a measured row the compute zeroes (the owner gate, H3)', () async {
      // SYNTHESIZED: every measured line of the corpus reads no medium as
      // the compute asks it (the 186 stored rows, in 185 recipes, are
      // counted, unheld). The
      // brine is 0143's step 1 with pepper beside its salt — once with the
      // salt's amount printed, once bare. The line's salt reads no medium,
      // its WHOLE item (head `pepper`, the brine's co-solute) a brine: the
      // compute would land the measured row and zero it ("discarded in
      // cooking — counted as 0 g" while ½ teaspoon goes on the chicken — as
      // the batch returned it on the first shape, and 8e86d7a on the
      // second). The line is not measured: the seasoning rule row, a pick
      // with no grams (Q2) and a Confirm's shipped 0 g. STATED: the ½
      // teaspoon is not counted (the backlog — a seasoning salt line's
      // medium asked of its salt at every reader).
      for (final (salted, clause) in [
        (
          'Dissolve ½ cup salt, ¼ cup sugar, and 1 tablespoon pepper',
          ' · not counted: ½ cup the steps leave out of the food',
        ),
        ('Dissolve salt, sugar, and pepper', ''),
      ]) {
        final r = _syn(
          ['Salt and pepper', '1 (4-pound) whole chicken', '¼ cup sugar'],
          [
            '$salted in 2 quarts cold water in large container. Submerge chicken in brine and refrigerate for 1 hour. Remove chicken from brine and pat dry with paper towels.',
            roast,
          ],
        );
        final line = nutritionLines(r)[0];
        final n = normalizeItem(lineItemOf(line));
        expect(discardedMediumOf(r, line, seasoningSaltOf(n)!), isNull);
        expect(discardedMediumOf(r, line, n), DiscardedMedium.brine);
        expect(measuredStepSalt(r, line, n), isFalse, reason: salted);
        // The weigher reads the shape all the same (as (g1)).
        final g = stepAmountGrams(r, line, await _fx.food(173468), n);
        expect(g?.grams, closeTo(3.0066412, 1e-9));
        expect(
          g?.basis,
          'from step 2: ½ teaspoon (no amount on the line)$clause',
        );
        final db = wp.tempDb();
        wp.saveRecipe(db, r);
        expect(await matchAndCompute(db, _fx, r), isNull);
        var row = d.rowOf(db, r, 0);
        expect(
          (row.status, row.fdcId, row.grams, row.gramSource, row.hold),
          ('confirmed', null, null, null, null),
          reason: salted,
        );
        await applyMatchOverride(db, _fx, r, 0, {
          'raw': line.raw,
          'fdc_id': 173468,
        });
        row = d.rowOf(db, r, 0);
        expect(
          (row.status, row.fdcId, row.grams),
          ('overridden', 173468, null),
        );
        await applyMatchOverride(db, _fx, r, 0, {
          'raw': line.raw,
          'confirmed': true,
        });
        for (final at in ['confirmed', 'recomputed']) {
          if (at == 'recomputed') await matchAndCompute(db, _fx, r);
          row = d.rowOf(db, r, 0);
          expect(
            (row.status, row.fdcId, row.grams, row.gramSource, row.hold),
            ('confirmed', 173468, 0.0, 'discarded', null),
            reason: '$salted $at',
          );
          final m = _matchAt(await matchesBody(db, _fx, r), 0);
          expect(
            (m['hold'], m['hold_note'], m['gram_basis']),
            (null, null, 'poured away — counted as 0 g'),
            reason: '$salted $at',
          );
        }
      }
    });
    String dissolve(String what) =>
        'Dissolve $what in 2 quarts cold water in large container. Submerge chicken in brine and refrigerate for 1 hour. Remove chicken from brine and pat dry with paper towels.';
    const kept = 'from step 2: ½ teaspoon (no amount on the line)';
    const chicken = '1 (4-pound) whole chicken';
    // The steps (g10) and (g11) share — (g9)'s and (g11)'s comments name
    // their corpus sentences.
    const poach =
        'Combine shrimp, ¼ cup lemon juice, and pepper with 2 cups cold water in medium saucepan. Place saucepan over medium heat and cook shrimp until pink, 8 to 10 minutes. Drain shrimp into colander and discard lemon halves, herbs, and spices.';
    const bath =
        'Combine shrimp, ¼ cup lemon juice, and 1 teaspoon pepper with 2 cups cold water in medium saucepan and cook shrimp until pink, 8 to 10 minutes. Drain shrimp into colander and discard lemon halves, herbs, and spices.';
    const curdle =
        'Heat milk and ¼ teaspoon pepper in Dutch oven over medium-high heat until milk registers 185 degrees. Remove pot from heat and slowly stir in lemon juice until mixture curdles. Let sit until mixture fully separates into solid curds and translucent whey. Gently pour mixture into colander and let whey drain.';
    const soak = 'Soak chicken in water for 15 minutes, then drain.';
    const coSolute = '½ cup salt, ¼ cup sugar, and 1 tablespoon pepper';
    test('(g10) "Salt and pepper for brining": the SALT’s own ask refuses '
        'the line — the rule row (the owner gate)', () async {
      // SYNTHESIZED: the corpus prints "for brining" on four lines of three
      // recipes, each with an amount and ONE food ("½ cup table salt, for
      // brining"). An amount-less two-food line with that tail: its salt
      // reads a brine by the line's own words (a reader the whole item's
      // ask — head `pepper` — never reaches), its WHOLE item no medium.
      // The salt's ask is what keeps the line the rule row: with H3's ask
      // alone the compute would count the ½ teaspoon on a line that says
      // its salt is the brine's. The brine is 0143's step 1 without its
      // sugar — its salt printed, kosher, and bare. STATED: a person's pick
      // then Confirm weighs the kept print, the compute's ask being the
      // whole item's (the backlog — a seasoning salt line's medium asked of
      // its salt at every reader).
      const left = ' · not counted: ½ cup the steps leave out of the food';
      for (final (raw, salted, basis) in [
        ('Salt and pepper for brining', '½ cup salt', '$kept$left'),
        (
          'Kosher salt and pepper, for brining',
          '½ cup kosher salt',
          '$kept$left',
        ),
        ('Salt and pepper for brining', 'salt', kept),
      ]) {
        final r = _syn([raw, chicken], [dissolve(salted), roast]);
        final line = nutritionLines(r)[0];
        final n = normalizeItem(lineItemOf(line));
        final at = '$raw / $salted';
        expect(
          discardedMediumOf(r, line, seasoningSaltOf(n)!),
          DiscardedMedium.brine,
          reason: at,
        );
        expect(discardedMediumOf(r, line, n), isNull, reason: at);
        expect(measuredStepSalt(r, line, n), isFalse, reason: at);
        await _walkRefused(r, _Whole.none, basis, at);
      }
      // THE READER'S OTHER ANSWER, and BOTH ASKS AT ONCE (hand-edit
      // verifier rounds 4 and 5). In a recipe whose TITLE poaches, the
      // same words read drained cooking water (`_poached`: a brine the
      // food then poaches in is its cooking liquid) — the salt's ask still
      // refuses the line, and the brine's ½ cup takes the drained ending.
      // And where a medium takes the pepper too, each ask refuses the line
      // on its own: the salt's brine or cooking water beside each of FIVE
      // media of the whole item, TEN ANSWER PAIRS in twelve shapes, a kept
      // print in each (a sixth, a kept cooking liquid, is asked of the line
      // before either reader and gives both asks one answer: (g12)) —
      // (g11)'s steps under this line, a soak by a line that
      // says both purposes, and a cure of pepper the steps rub on the food
      // and rinse off (the rinse is 0090's "Rinse brisket and pat it
      // dry."). The whole item's brine has TWO readers: the co-solute's
      // follows the title (under a poaching one it reads cooking water, as
      // the salt does); the rinsed cure's, by position
      // (`_rinsedCureLines`), reads no title — the one pair of cooking
      // water with a brine (round 5). The walk is the whole item's, as the
      // compute asks it.
      const drained = ' · not counted: ½ cup the steps drain off or discard';
      const title = 'Poached Chicken';
      const brining = 'Salt and pepper for brining';
      const both = 'Salt and pepper for brining, for soaking';
      const shrimp = '1 pound shrimp';
      const milk = '1 gallon whole milk';
      const sugar = '¼ cup sugar';
      const cure =
          'Rub chicken with pepper and refrigerate overnight. Rinse chicken and pat dry.';
      const br = DiscardedMedium.brine;
      const cw = DiscardedMedium.cookingWater;
      const sb = DiscardedMedium.saltBath;
      const cm = DiscardedMedium.cheeseMilk;
      const so = DiscardedMedium.soak;
      for (final (poached, lines, first, own, whole, kind, basis) in [
        (
          true,
          [brining, chicken],
          dissolve('½ cup salt'),
          cw,
          null,
          _Whole.none,
          '$kept$drained',
        ),
        (false, [brining, shrimp, chicken], bath, br, sb, _Whole.held, kept),
        (true, [brining, shrimp, chicken], bath, cw, sb, _Whole.held, kept),
        (false, [brining, milk, chicken], curdle, br, cm, _Whole.held, kept),
        (true, [brining, milk, chicken], curdle, cw, cm, _Whole.held, kept),
        (false, [brining, shrimp, chicken], poach, br, cw, _Whole.held, kept),
        (true, [brining, shrimp, chicken], poach, cw, cw, _Whole.held, kept),
        (
          false,
          [brining, chicken, sugar],
          dissolve(coSolute),
          br,
          br,
          _Whole.policy,
          '$kept$left',
        ),
        (
          true,
          [brining, chicken, sugar],
          dissolve(coSolute),
          cw,
          cw,
          _Whole.held,
          '$kept$drained',
        ),
        (false, [both, chicken], soak, br, so, _Whole.policy, kept),
        (true, [both, chicken], soak, cw, so, _Whole.policy, kept),
        (false, [brining, chicken], cure, br, br, _Whole.policy, kept),
        (true, [brining, chicken], cure, cw, br, _Whole.policy, kept),
      ]) {
        final syn = _syn(lines, [first, roast]);
        final r = poached ? syn.copyWith(title: title) : syn;
        final line = nutritionLines(r)[0];
        final n = normalizeItem(lineItemOf(line));
        final at = '${r.title} / ${lines.first} / ${first.substring(0, 40)}';
        expect(
          discardedMediumOf(r, line, seasoningSaltOf(n)!),
          own,
          reason: at,
        );
        expect(discardedMediumOf(r, line, n), whole, reason: at);
        expect(measuredStepSalt(r, line, n), isFalse, reason: at);
        await _walkRefused(r, kind, basis, at);
      }
    });
    test('(g11) "Salt and pepper" whose PEPPER a medium takes: the rule row, '
        'whatever the medium (the owner gate, H3)', () async {
      // SYNTHESIZED (as (g9), whose brine is one medium of five): the
      // line's salt reads no medium, its WHOLE item the medium that takes
      // the pepper — drained cooking water (shrimp-salad's steps 1 and 2,
      // 0286: "Combine the shrimp, ¼ cup of the lemon juice, … with 2 cups
      // cold water in a medium saucepan" / "Drain the shrimp into a
      // colander and discard the lemon halves, herbs, and spices", pepper
      // for its aromatics; once under a kosher spelling), a salt bath (the
      // poach's combine and cook written as one sentence, the pepper's
      // amount printed), cheese milk (homemade-ricotta-cheese's steps 1 to
      // 3, 0380: "Heat milk and salt in Dutch oven … until milk registers
      // 185 degrees", pepper for its salt), (g9)'s two brines and a soak —
      // read from the line's OWN words, "Salt and pepper for soaking" (no
      // corpus ingredient line prints "for soaking": the reader classifies
      // lines typed through the API; the step follows 0595's "soak wood
      // chips in water for 15 minutes, then drain"). H3 refuses EVERY
      // medium of the whole item, never a brine alone: on 8e86d7a the
      // first four were measured rows the compute zeroed ("no amount on
      // the line — counted as 0 g"), held `discarded_medium` after a skip
      // and an un-skip, typed grams accepted; the soak one a measured row
      // the compute zeroed too ("discarded in cooking — counted as 0 g"),
      // not held after a skip and an un-skip, typed grams accepted.
      // Here each is the rule row through nine sequences of a person's
      // decisions; a pick lands 0 g `discarded` where the medium is a held
      // one ("poured away after your pick"), no grams where it is a brine
      // or a soak (Q2).
      const left = ' · not counted: ½ cup the steps leave out of the food';
      for (final (lines, first, medium, whole, basis) in [
        (
          ['Salt and pepper', '1 pound shrimp', chicken],
          poach,
          DiscardedMedium.cookingWater,
          _Whole.held,
          kept,
        ),
        (
          ['Kosher salt and ground black pepper', '1 pound shrimp', chicken],
          poach,
          DiscardedMedium.cookingWater,
          _Whole.held,
          kept,
        ),
        (
          ['Salt and pepper', '1 pound shrimp', chicken],
          bath,
          DiscardedMedium.saltBath,
          _Whole.held,
          kept,
        ),
        (
          ['Salt and pepper', '1 gallon whole milk', chicken],
          curdle,
          DiscardedMedium.cheeseMilk,
          _Whole.held,
          kept,
        ),
        (
          ['Salt and pepper', chicken, '¼ cup sugar'],
          dissolve(coSolute),
          DiscardedMedium.brine,
          _Whole.policy,
          '$kept$left',
        ),
        (
          ['Salt and pepper', chicken, '¼ cup sugar'],
          dissolve('salt, sugar, and pepper'),
          DiscardedMedium.brine,
          _Whole.policy,
          kept,
        ),
        (
          ['Salt and pepper for soaking', chicken],
          soak,
          DiscardedMedium.soak,
          _Whole.policy,
          kept,
        ),
      ]) {
        final r = _syn(lines, [first, roast]);
        final line = nutritionLines(r)[0];
        final n = normalizeItem(lineItemOf(line));
        final at = '${lines.first} / ${first.substring(0, 40)}';
        expect(
          discardedMediumOf(r, line, seasoningSaltOf(n)!),
          isNull,
          reason: at,
        );
        expect(discardedMediumOf(r, line, n), medium, reason: at);
        expect(measuredStepSalt(r, line, n), isFalse, reason: at);
        await _walkRefused(r, whole, basis, at);
      }
    });
    test('(g12) the census: a ONE-food salt line and a kept cooking liquid '
        '— each answer pair beside a kept print is the rule row (the owner '
        'gate)', () async {
      // SYNTHESIZED (the census after hand-edit verifier round 6: every
      // return of the medium reader mapped for both asks and both
      // families). (g9) to (g11) build the pairs of a TWO-food line. A
      // ONE-food line ("Salt", "Salt for brining") heads at salt on both
      // asks, which read alike — its pairs are (A, A) — and a print is
      // kept beside an answer only where the reader reads what the PRINTED
      // line (`_printedSaltLine`, a line of no recipe) lacks: the line's
      // own words ("for brining"; cooking water under a title that
      // poaches), or its IDENTITY — its position (a rinsed cure's, as
      // (g10)'s), the bare mentions the recipe's one salt line owns
      // (`_ownsOf`: a salt tossed in a colander and rinsed off, 0052's
      // "Toss the cucumbers with the salt in a colander … Rinse and pat
      // dry", shrimp for its cucumbers) and the first line of its head
      // (`_firstOfItsHead`: cheese milk, (g11)'s curdle with
      // 0380's own "Heat milk and salt"; a kept cooking liquid, 0488's
      // "Remove ¼ cup liquid from the saucepan and set aside; discard the
      // remaining liquid."). A PURPOSE TAIL splits the two asks:
      // `_dissolvedWithBrineSalt` reads the item's last two words ("the
      // chicken"), which a dissolve sentence names beside the brined salt
      // of ANOTHER headed group (0452's, verbatim) — the whole item a
      // brine, the salt whatever its own readers say (the pot is 0322's
      // with a bare "salt": in drained water the bare mention is owned by
      // the one salt line no step names with its amount and no volume
      // makes a medium). And A KEPT COOKING LIQUID
      // (`keptLiquidOf`) is asked of the LINE before every salt reader, on
      // both asks and both families — the pair round 6 found: a pick is
      // HELD `partial_pour_away`, its note the kept part ([_Whole.pour]).
      // Each is the rule row through the nine sequences.
      const br = DiscardedMedium.brine;
      const cw = DiscardedMedium.cookingWater;
      const sb = DiscardedMedium.saltBath;
      const cm = DiscardedMedium.cheeseMilk;
      const ppa = DiscardedMedium.partialPourAway;
      const st = DiscardedMedium.starterDiscard;
      const toss =
          'Toss shrimp with salt in colander set over bowl and let drain for 1 hour. Rinse and pat dry.';
      final curdleSalt = curdle.replaceFirst('¼ teaspoon pepper', 'salt');
      String pour(String food) =>
          'Combine chicken, 2 cups water, and $food in medium saucepan and simmer until chicken is cooked, 15 minutes. Transfer chicken to plate. Remove ¼ cup liquid from saucepan and set aside; discard remaining liquid.';
      const brine =
          'Dissolve ¼ cup salt in 2 quarts cold water in a large container; submerge the chicken in the brine, cover with plastic wrap, and refrigerate for 30 minutes.';
      const pot =
          'Bring 4 quarts water to boil in large pot. Add pasta and salt and cook, stirring often, until al dente. Drain pasta.';
      const liquid = '¼ cup liquid';
      const eaten = '; ½ teaspoon salt is used outside the braise, eaten';
      String keptAt(int step) =>
          'from step $step: ½ teaspoon (no amount on the line)';
      // The purpose-tail line first in a CHICKEN group — the first line of
      // its head — and the brined salt in a BRINE group.
      Recipe tailed(List<String> lines, List<String> steps) => _synScoped(
        [
          ('CHICKEN', ['Table salt for the chicken', ...lines, chicken]),
          ('BRINE', ['¼ cup salt']),
        ],
        [('BRINE', brine), for (final s in steps) ('CHICKEN', s)],
      );
      for (final (r, own, whole, kind, basis, note) in [
        // ONE food, one call: (A, A).
        (
          _syn(['Salt for brining', chicken], [roast]),
          br,
          br,
          _Whole.policy,
          keptAt(1),
          null,
        ),
        (
          _syn(
            ['Salt for brining', chicken],
            [roast],
          ).copyWith(title: 'Poached Chicken'),
          cw,
          cw,
          _Whole.held,
          keptAt(1),
          null,
        ),
        (
          _syn(['Salt', '1 pound shrimp', chicken], [toss, roast]),
          sb,
          sb,
          _Whole.held,
          kept,
          null,
        ),
        (
          _syn(
            ['Salt', '1 gallon whole milk', chicken],
            [curdleSalt, roast],
          ),
          cm,
          cm,
          _Whole.held,
          kept,
          null,
        ),
        (
          _syn(['Salt', chicken], [pour('salt'), roast]),
          ppa,
          ppa,
          _Whole.pour,
          kept,
          '$liquid$eaten',
        ),
        // ONE food with a purpose tail: (A, brine).
        (tailed([], [roast]), null, br, _Whole.policy, kept, null),
        (
          tailed(['1 pound spaghetti'], [pot, roast]),
          cw,
          br,
          _Whole.policy,
          keptAt(3),
          null,
        ),
        (
          tailed(['1 gallon whole milk'], [curdleSalt, roast]),
          cm,
          br,
          _Whole.policy,
          keptAt(3),
          null,
        ),
        // TWO foods: the kept liquid, the pepper in its opener — plain,
        // and before the line's own "for brining".
        (
          _syn(['Salt and pepper', chicken], [pour('pepper'), roast]),
          ppa,
          ppa,
          _Whole.pour,
          kept,
          liquid,
        ),
        (
          _syn(
            ['Salt and pepper for brining', chicken],
            [pour('pepper'), roast],
          ),
          ppa,
          ppa,
          _Whole.pour,
          kept,
          liquid,
        ),
      ]) {
        final line = nutritionLines(r)[0];
        final n = normalizeItem(lineItemOf(line));
        final at =
            '${r.title} / ${line.raw} / ${r.steps[r.steps.length ~/ 2].text.substring(0, 24)}';
        expect(
          discardedMediumOf(r, line, seasoningSaltOf(n)!),
          own,
          reason: at,
        );
        expect(discardedMediumOf(r, line, n), whole, reason: at);
        expect(measuredStepSalt(r, line, n), isFalse, reason: at);
        await _walkRefused(r, kind, basis, at, liquid: note);
      }
      // OUT OF THE TABLE, each for ONE reason: the reader is the recipe's,
      // never the line's, so the printed line reads the same medium, every
      // print drops and nothing is weighed — the rule row before the tail
      // is asked. A starter's discard (0799's "Measure out ¼ cup … starter
      // and transfer to clean bowl; discard remaining starter"); a cure of
      // SALT rubbed on and rinsed off (`_rinsedCure`: (g10)'s cure with
      // salt for its pepper); and on a TWO-food line in a recipe where no
      // line heads at salt — there the print too is "the first of its
      // head" — cheese milk by the salt, and a kept liquid whose opener
      // names the salt (the line, read by its pepper, reads none: its
      // print is the liquid's). A person's pick stores no grams (HELD on
      // the starter's line) and a Confirm 0 g — the whole item's medium's,
      // or, where it reads none, `unmeasured`, "no amount on the line —
      // counted as 0 g". STATED: the roast's ½ teaspoon is dropped with
      // the rest (on 8e86d7a, which refused these lines too, that Confirm
      // weighed it where the whole item reads none).
      const poured = 'poured away — counted as 0 g';
      const none = 'no amount on the line — counted as 0 g';
      for (final (lines, first, own, whole, hold, source, note, basis) in [
        (
          ['Salt', chicken],
          'Measure out ¼ cup starter and transfer to clean bowl; discard remaining starter.',
          st,
          st,
          'starter_discard',
          'discarded',
          'poured away after your confirm',
          poured,
        ),
        (
          ['Salt', chicken],
          'Rub chicken with salt and refrigerate overnight. Rinse chicken and pat dry.',
          br,
          br,
          null,
          'discarded',
          null,
          poured,
        ),
        (
          ['Salt and pepper', '1 gallon whole milk', chicken],
          curdleSalt,
          cm,
          null,
          null,
          'unmeasured',
          null,
          none,
        ),
        (
          ['Salt and pepper', chicken],
          pour('salt'),
          null,
          null,
          null,
          'unmeasured',
          null,
          none,
        ),
      ]) {
        final r = _syn(lines, [first, roast]);
        final line = nutritionLines(r)[0];
        final n = normalizeItem(lineItemOf(line));
        final at = '${lines.first} / ${first.substring(0, 24)}';
        expect(
          discardedMediumOf(r, line, seasoningSaltOf(n)!),
          own,
          reason: at,
        );
        expect(discardedMediumOf(r, line, n), whole, reason: at);
        expect(
          [
            for (final p in stepAmountsOf(r, line))
              '${p.step + 1}: ${p.amount}',
          ],
          ['2: ½ teaspoon'],
          reason: at,
        );
        expect(
          stepAmountGrams(r, line, await _fx.food(173468), n),
          isNull,
          reason: at,
        );
        expect(measuredStepSalt(r, line, n), isFalse, reason: at);
        final db = wp.tempDb();
        wp.saveRecipe(db, r);
        expect(await matchAndCompute(db, _fx, r), isNull, reason: at);
        Future<Object> cell() async {
          final row = d.rowOf(db, r, 0);
          final m = _matchAt(await matchesBody(db, _fx, r), 0);
          return (
            (row.status, row.fdcId, row.grams, row.gramSource, row.hold),
            (m['hold'], m['hold_note'], m['gram_basis']),
          );
        }

        expect(
          await cell(),
          (('confirmed', null, null, null, null), (null, null, null)),
          reason: at,
        );
        await applyMatchOverride(db, _fx, r, 0, {
          'raw': line.raw,
          'fdc_id': 173468,
        });
        expect(
          await cell(),
          (('overridden', 173468, null, null, hold), (hold, null, null)),
          reason: '$at: a pick',
        );
        await applyMatchOverride(db, _fx, r, 0, {
          'raw': line.raw,
          'confirmed': true,
        });
        expect(
          await cell(),
          (('confirmed', 173468, 0.0, source, null), (null, note, basis)),
          reason: '$at: a Confirm',
        );
      }
    });
  });
}

/// RULE C, the new memo at the caps (R7 COST): the v121 TRUE cap shape with
/// DISTINCT amounts — every sentence prints its own "<n> teaspoons salt"
/// (SYNTHESIZED, a cost shape; the prep critic's), 400 lines ("Table salt"
/// and 399 "Ground black pepper"), 120 steps of 10,000 characters. The
/// medium is asked once per (position, amount): `memo:printedSaltMedium` =
/// the sentences, never once per print per reader. The counts EXACT, the
/// clock a backstop. STATED: the medium is asked of the line as if it
/// printed each distinct amount, and each such line reads its mentions
/// once — `lineMentions` 2 per distinct amount (and the line's own 2),
/// linear, above the bounds file's `2 * lines` (written for the recipe's
/// own lines); it is pinned
/// exactly here, every other family within its bound. On 8e86d7a the same
/// shape is the rule row (the first print a medium takes refused the line).
/// RE-PIN (v138 batch, 2026-12-09, M1): the medium is asked once per PRINT
/// (its step, sentence and amount), each at its own mention through one
/// placement of the salt mentions (`memo:printMentions`) — a print line
/// asks no `_ownsOf`: `lineMentions` is the real line's own 2.
void caps() {
  test(
    'RULE C: distinct amounts at the caps',
    () async {
      final dir = Directory.systemTemp.createTempSync('salt-v131-cap-');
      final db = SaltDatabase.open(
        ServerConfig(
          dataDir: dir.path,
          logLevel: Level.WARNING,
          trustProxy: false,
        ).dbPath,
      )..upsertSource(slug: 'atk-tv-2023', name: 'ATK', type: 'epub');
      addTearDown(() {
        db.dispose();
        dir.deleteSync(recursive: true);
      });
      final fdc = FixtureProvider(pending: {...pendingSearches});
      var n = 0;
      final steps = List.generate(capSteps, (_) {
        final b = StringBuffer();
        while (true) {
          final s = 'Stir in ${n + 1} teaspoons salt. ';
          if (b.length + s.length > capStep) break;
          b.write(s);
          n++;
        }
        return b.toString().trim();
      });
      final r = capped(
        loadCorpusRecipe(
          '0713-almost-hands-free-risotto-with-parmesan-and-herbs.yaml',
        ),
        ['Table salt', ...List.filled(capLines - 1, 'Ground black pepper')],
        steps,
      ).copyWith(id: 'cap-distinct', slug: 'cap-distinct');
      db.upsertRecipe(
        r,
        sourceSlug: 'atk-tv-2023',
        contentHash: contentHashOf(r),
      );
      final stored = db.recipeByIdOrSlug(r.id)!.recipe;
      stepIndexCounts.clear();
      final sw = Stopwatch()..start();
      expect(await matchAndCompute(db, fdc, stored), isNull);
      expect(sw.elapsedMilliseconds, lessThan(backstopMs));
      final computed = Map.of(stepIndexCounts);
      // RE-PIN (v138 batch, M1): the real line's own 2 (was 2 * n + 2).
      expect(computed['lineMentions'], 2);
      expectBounded(
        stored,
        {...computed}..remove('lineMentions'),
        'distinct compute',
      );
      expect(computed, jsonDecode(_capCompute));
      expect(computed['memo:printedSaltMedium'], n);
      final m = db.ingredientMatchesFor(r.id).first;
      expect('${m.fdcId} ${m.status} ${m.grams?.toStringAsFixed(4)}', _capRow);
      stepIndexCounts.clear();
      sw.reset();
      await matchesBody(db, fdc, db.recipeByIdOrSlug(r.id)!.recipe);
      expect(sw.elapsedMilliseconds, lessThan(backstopMs));
      final got = Map.of(stepIndexCounts);
      // RE-PIN (v138 batch, M1): the real line's own 2 (was 2 * n + 2).
      expect(got['lineMentions'], 2);
      expectBounded(stored, {...got}..remove('lineMentions'), 'distinct GET');
      expect(got, jsonDecode(_capGet));
    },
    timeout: const Timeout(Duration(minutes: 3)),
    skip: skipIfNoCorpus,
  );
}
