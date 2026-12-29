// Matcher v134, group W (the Run 095/096 fix batch — weights and the
// matcher; matcherVersion 114 → 115): U33 a slice on a record that sizes
// its slices takes the "medium or regular" one, the "large or thick" one
// where the line prints `thick`; U34 a drained can or jar that also prints
// its drained VOLUME, on a record with no drained share, weighs that volume;
// U35 a weight paren printed for the ALTERNATIVE after ", or one/a/an/<n>"
// is not the primary amount's; U38 a paren weight's number starts at a
// digit or a vulgar fraction ("(1½ cups/5 ounces)" reads 5 ounces); U37
// 'country-style bread' ranks as 'crusty bread'; U31 an amount-less line
// opening on a cut size continues the line above; U32 every basis or note
// naming a step names its PRINTED number (`RecipeStep.number`).
//
// Real corpus recipes computed whole (sections first) over the recorded
// real FDC answers (FixtureProvider), never the network; each moved figure
// equals the fixpoint sweep of the deployed library (a copy of
// review095/tip_library.db replayed by tool/replay/rp43.dart) unless the
// comment says otherwise. Corpus-backed groups skip without
// SALT_CORPUS_DIR; every corpus read sits inside a test body or setUpAll.
// STATED: the fixtures record neither hearty-tuscan-bean-stew's "country
// white bread" search nor its record 2707598, so U33's row is driven
// through `resolveGrams` on its real line and the real FNDDS record
// 2707614, which publishes the same slice sizes (24 / 31 / 43 g; 2707598:
// 24 / 28 / 43); the sweep moves the stored row 192.00 → 344.00 g. U32's
// renumbered recipes (every step number + 10) are SYNTHESIZED, a stated
// exception: four of the six naming sites reach no real recipe whose
// printed numbers differ from its list positions.
// ignore_for_file: lines_longer_than_80_chars
import 'dart:io';

import 'package:logging/logging.dart';
import 'package:salt_server/src/config.dart';
import 'package:salt_server/src/db/salt_database.dart';
import 'package:salt_server/src/nutrition/engine.dart';
import 'package:salt_server/src/nutrition/grams.dart';
import 'package:salt_server/src/nutrition/matcher.dart';
import 'package:salt_server/src/nutrition/provider.dart';
import 'package:salt_shared/salt_shared.dart';
import 'package:test/test.dart';

import 'support/corpus.dart';
import 'support/fdc_fixtures.dart';

const _source = 'atk-tv-2023';

const _hungarian = '0086-hungarian-beef-stew.yaml';
const _campanelle =
    '0337-campanelle-with-arugula-goat-cheese-and-sun-dried-tomato-pesto.yaml';
const _enchiladas = '0487-chicken-enchiladas-with-red-chile-sauce.yaml';
const _antipasto = '0060-antipasto-pasta-salad.yaml';
const _nachos = '0471-cheesy-nachos-with-guacamole-and-salsa.yaml';
const _salsa = 'One-Minute Salsa';
const _peppers = '0308-classic-stuffed-bell-peppers.yaml';
const _pakoras = '1137-pakoras-south-asian-spiced-vegetable-fritters.yaml';
const _roastChicken = '0074-roast-chicken-with-warm-bread-salad.yaml';
const _migas = '1099-spanish-migas-with-fried-eggs.yaml';
const _pastaSalad = '0061-italian-pasta-salad.yaml';
const _bunCha = '0559-bun-cha.yaml';
const _paella = '0106-paella-on-the-grill.yaml';
const _baba = '0659-grilled-baba-ghanoush.yaml';
const _pizza = '0398-ultimate-grilled-pizza.yaml';
const _beerCan = '0640-grill-roasted-beer-can-chicken.yaml';
const _nasi = '0523-nasi-goreng-indonesian-style-fried-rice.yaml';
const _potatoes = '0659-grilled-potatoes-with-garlic-and-rosemary.yaml';
const _cornedBeef = '0091-home-corned-beef-with-vegetables.yaml';
const _beefStew = '0005-best-beef-stew.yaml';

const _all = [
  _hungarian,
  _campanelle,
  _enchiladas,
  _antipasto,
  _nachos,
  _peppers,
  _pakoras,
  _roastChicken,
  _migas,
  _pastaSalad,
  _bunCha,
  _paella,
  _baba,
  _pizza,
  _beerCan,
  _nasi,
  _potatoes,
  _cornedBeef,
  _beefStew,
];

final _fx = FixtureProvider(pending: pendingSearches);

/// The first line of [file] (main list or a section) whose raw starts with
/// [raw].
IngredientLine _lineOf(String file, String raw) {
  final r = loadCorpusRecipe(file);
  return [
    for (final g in r.ingredients) ...g.items,
    for (final s in r.subsections)
      for (final g in s.ingredients ?? const <IngredientGroup>[]) ...g.items,
  ].firstWhere((l) => l.raw.startsWith(raw));
}

/// [line]'s grams and basis on [food], as `resolveGrams` gives them.
String? _on(IngredientLine line, FdcFood? food) {
  final g = resolveGrams(
    amounts: line.amounts,
    food: food,
    normalizedItem: normalizeItem(lineItemOf(line)),
    raw: line.raw,
  );
  return g == null ? null : '${g.grams.toStringAsFixed(2)} ${g.basis}';
}

void main() {
  test('matcherVersion 115 (v134: a rank and stored weights move)', () {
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

  test("U37: 'country-style bread' reads the 'crusty bread' rank-as pair; "
      "a pork rib named 'country-style' does not", () {
    expect(rankAsFor('country-style bread'), rankAsFor('crusty bread'));
    expect(rankAsFor('country-style bread'), (
      query: 'bread italian grecian armenian',
      answer: 'sprigs thai or italian basil',
    ));
    expect(rankAsFor('boneless country-style pork ribs'), isNull);
  });

  group('v134 W — the resolver on real lines', resolver, skip: skipIfNoCorpus);
  group(
    'v134 W — whole recipes on the fixtures',
    wholeRecipes,
    skip: skipIfNoCorpus,
  );
}

/// U33 and U38 on real corpus lines and real cached records.
void resolver() {
  test(
    'U33: hearty-tuscan-bean-stew|15 "8 slices country white bread, each '
    '1¼ inches thick" took the FNDDS "1 large or thick slice" (43 g; '
    'base: the first-listed "1 small or thin/very thin slice", 192.00) — '
    'since v142 (ruling 5) the rustic slice, 50 g',
    () async {
      final bread = (await _fx.food(2707614))!;
      final thick = _lineOf(
        '0406-hearty-tuscan-bean-stew.yaml',
        '8 slices country white bread, each 1¼ inches thick',
      );
      // RE-PIN (v142 batch, 2026-12-11, lane C3, the owner's ruling 5 "The
      // app's rustic slice, 50 g"): a rustic bread's slices the line prints
      // thick take the rustic slice, never the record's "large or thick
      // slice" (measured; was '344.00 8 slice · USDA portion'). U33's thick
      // arm now sizes no corpus row (the class: nutrition_v142_c_test).
      expect(_on(thick, bread), '400.00 8 slice × 50 g each');
    },
  );

  test('U33: a slice the line does not print thick takes the "1 medium or '
      'regular slice" (31 g on 2707614; base 24 g) — a real corpus line on '
      'the real record, a pairing no stored row holds (measure: no plain '
      'slice line sits on an FNDDS sized-slice record)', () async {
    final bread = (await _fx.food(2707614))!;
    final plain = _lineOf(
      '0299-grown-up-grilled-cheese-sandwiches-with-cheddar-and-shallot.yaml',
      '8 slices hearty white sandwich bread',
    );
    expect(_on(plain, bread), '248.00 8 slice · USDA portion');
  });

  test('U33 neighbours: a record with no sized slice keeps its first slice '
      '(American cheese 2705764 "1 slice" 21 g, best-old-fashioned-burgers|6); '
      "SR 174913's bare 'slice' 29 g (acquacotta|16, v118) though the line "
      'prints "thick"', () async {
    final cheese = (await _fx.food(2705764))!;
    final burgers = _lineOf(
      '0310-best-old-fashioned-burgers.yaml',
      '4 slices American cheese',
    );
    expect(_on(burgers, cheese), '84.00 4 slice · USDA portion');
    final italian = (await _fx.food(174913))!;
    final acquacotta = _lineOf(
      '0405-acquacotta-tuscan-white-bean-and-escarole-soup.yaml',
      '10 (½-inch-thick) slices thick-crusted country bread',
    );
    expect(_on(acquacotta, italian), '290.00 10 slice · USDA portion');
  });

  test('U38 neighbour: a paren weight that starts at a vulgar fraction still '
      'reads — chilled-lemon-souffle|1 "1 (¼-ounce) package gelatin" 7.09 g '
      '(v118)', () async {
    final gelatin = (await _fx.food(169599))!;
    final line = _lineOf(
      '0937-chilled-lemon-souffle.yaml',
      '1 (¼-ounce) package gelatin',
    );
    expect(_on(line, gelatin), '7.09 from the printed weight');
  });
}

/// Every recipe of [_all] stored and computed whole on the fixtures, its
/// sections first (the replay's order); the rows, bases and labels.
void wholeRecipes() {
  late Directory tempDir;
  late SaltDatabase db;
  final recipes = <String, Recipe>{};

  Future<Recipe> compute(Recipe recipe) async {
    db.upsertRecipe(recipe, sourceSlug: _source, contentHash: recipe.id);
    final stored = db.recipeByIdOrSlug(recipe.id)!.recipe;
    for (final key in sectionChildKeysOf(db, stored, ResolverMemo(db))) {
      expect(
        await matchAndCompute(db, _fx, nutritionRecipeOf(db, key)!.recipe),
        isNull,
      );
    }
    expect(await matchAndCompute(db, _fx, stored), isNull);
    return db.recipeByIdOrSlug(recipe.id)!.recipe;
  }

  setUpAll(() async {
    tempDir = Directory.systemTemp.createTempSync('salt-v134w-');
    db = SaltDatabase.open(
      ServerConfig(
        dataDir: tempDir.path,
        logLevel: Level.WARNING,
        trustProxy: false,
      ).dbPath,
    )..upsertSource(slug: _source, name: 'ATK', type: 'epub');
    for (final file in _all) {
      recipes[file] = await compute(loadCorpusRecipe(file));
    }
  });

  tearDownAll(() {
    db.dispose();
    tempDir.deleteSync(recursive: true);
  });

  Recipe recipeIn(String file, String? section) => section == null
      ? recipes[file]!
      : nutritionRecipeOf(
          db,
          sectionKeyOf(recipes[file]!.id, section),
        )!.recipe;

  /// [file]'s (or its [section]'s) row [position]: the line's raw, the
  /// record and its description, the grams, the gram source, the status
  /// and the basis.
  (String, int?, String?, String?, String?, String, String?) row(
    String file,
    int position, {
    String? section,
    Recipe? recipe,
  }) {
    final r = recipe ?? recipeIn(file, section);
    final m = db
        .ingredientMatchesFor(r.id)
        .singleWhere((m) => m.position == position);
    final line = nutritionLines(r)[position];
    return (
      line.raw,
      m.fdcId,
      m.description,
      m.grams?.toStringAsFixed(2),
      m.gramSource,
      m.status,
      gramBasisFor(db, line, m, recipe: r),
    );
  }

  String kcal(String file) => db
      .nutritionFor(recipes[file]!.id)!
      .caloriesPerServing!
      .toStringAsFixed(
        2,
      );

  test('U34: a drained jar or can that prints its drained volume, on a '
      'record with no drained share, weighs that volume (base: the net '
      'weight, 340.19 / 240.97 / 113.40 g)', () {
    expect(row(_hungarian, 2), (
      '1 (12-ounce) jar roasted red peppers, drained and rinsed (about 1 cup)',
      2258590,
      'Peppers, bell, red, raw',
      '192.00',
      'density',
      'auto',
      '1 cup ≈ 237 mL · approximate (pimento density, FDC 168559 cup 192 g)',
    ));
    expect(row(_campanelle, 0), (
      '1 cup oil-packed sun-dried tomatoes (one 8½-ounce jar), drained, rinsed, patted dry, and chopped coarse',
      169384,
      'Tomatoes, sun-dried, packed in oil, drained',
      '110.00',
      'portion',
      'auto',
      '1 cup · USDA portion',
    ));
    expect(row(_enchiladas, 13), (
      '1 (4-ounce) can pickled jalapeño chiles, drained and chopped (about ¼ cup)',
      2710096,
      'Peppers, jalapenos',
      '37.50',
      'portion',
      'auto',
      '1/4 cup · USDA portion',
    ));
    // The labels the sweep moves (hungarian 666.92 → 660.25, campanelle
    // 895.23 → 825.49); the fixtures' compute gives the sweep's figures.
    // RE-PIN (v148 lanes R1, R5): hungarian|10 "1 cup beef broth" on the regular SR 171538 (7 kcal and 372 mg sodium a 100 g, was 172889's 6 and 225):
    // 236.59 g × 0.01 ÷ 6 = +0.39 (was '660.25'); campanelle|3's walnuts on
    // SR 170187's cup, 32.53 → 25.00 g × 6.7866 ÷ 4 = −12.78 (was '825.49').
    // RE-PIN (v152 lane w): hungarian|8's carrots weigh their printed 2
    // cups on SR 170393's median cup 122 g, 288 → 244 g × 0.44979 (2258586,
    // nutrient 958) ÷ 6 = −3.30 (was '660.64').
    expect(kcal(_hungarian), '657.35');
    // RE-PIN (Matcher v151, lane a1): campanelle|8's 85.05 g of goat
    // cheese on the soft SR 173435 (264 kcal a 100 g, was 364): × −1.00 ÷
    // 4 = −21.26 (was '812.71').
    expect(kcal(_campanelle), '791.45');
  });

  test('U34 neighbours: the drained jars that print no volume stay at their '
      'net weight (antipasto-pasta-salad|5 pepperoncini, |12 the same '
      'roasted red peppers on the same record) — STATED, not built', () {
    expect(row(_antipasto, 5).$4, '340.19');
    expect(row(_antipasto, 5).$7, startsWith('from the printed weight'));
    expect(row(_antipasto, 12), (
      '1 (12-ounce) jar roasted red peppers, drained, patted dry, and chopped coarse',
      2258590,
      'Peppers, bell, red, raw',
      '340.19',
      'weight',
      'auto',
      'from the printed weight',
    ));
  });

  test('U35: the One-Minute Salsa\'s "2 small ripe tomatoes, …, or one '
      '(14.5-ounce) can diced tomatoes, drained" is its 2 tomatoes, not the '
      "alternative can's weight (base 411.07 g); the nachos' routed line "
      'follows (base 450.90 g)', () {
    expect(row(_nachos, 7, section: _salsa), (
      '2 small ripe tomatoes, each cored and cut into eighths, or one (14.5-ounce) can diced tomatoes, drained',
      170457,
      'Tomatoes, red, ripe, raw, year round average',
      '182.00',
      'piece',
      'auto',
      '2 × 91 g each',
    ));
    expect(row(_nachos, 5), (
      '1 recipe One-Minute Salsa (recipe follows)',
      null,
      null,
      '221.80',
      'recipe',
      'auto',
      'from the recipe One-Minute Salsa: 222 g, 48 kcal',
    ));
  });

  test("U35 neighbour: a paren that is the primary's own after an \"or\" "
      'with no comma and no number — classic-stuffed-bell-peppers|1 "4 '
      'medium red, yellow, or orange bell peppers (about 6 ounces each)"', () {
    expect(row(_peppers, 1).$4, '680.39');
    expect(row(_peppers, 1).$7, '4 × 170 g (printed weight)');
  });

  test('U38: "(1½ cups/5 ounces)" reads 5 ounces — pakoras|0 the onion and '
      '|1 the potato at their printed weights (base: the piece table, 150.00 '
      '/ 213.00 g), |14 the frying oil 8.43 % of the lighter batter (base '
      '40.72 g); the label 225.00 → 211.39 kcal a serving', () {
    expect(row(_pakoras, 0), (
      '1 large red onion, halved and sliced thin (1½ cups/5 ounces)',
      790577,
      'Onions, red, raw',
      '141.75',
      'weight',
      'auto',
      'from the printed weight',
    ));
    expect(row(_pakoras, 1), (
      '1 large russet potato, peeled and shredded (1½ cups/6½ ounces)',
      2346401,
      'Potatoes, russet, without skin, raw',
      '184.27',
      'weight',
      'auto',
      'from the printed weight',
    ));
    // RE-PIN (lane M, v147): the ajwain |6 now counts 1 g on dried thyme
    // (pakoras' printed substitute), a line of the batter — the oil 8.43 %
    // of 1 g more batter: was 37.60; the label: was 211.39.
    expect(row(_pakoras, 14).$4, '37.69');
    expect(kcal(_pakoras), '212.27');
  });

  test("U37: roast-chicken-with-warm-bread-salad|2's country-style bread on "
      'FNDDS 2707614 "Bread, Italian, Grecian, Armenian" (base: 2707608 '
      '"Bread, lard, Puerto Rican style"), its printed 8 ounces kept', () {
    expect(row(_roastChicken, 2), (
      '4 (1-inch-thick) slices country-style bread (8 ounces), bottom crust removed, cut into ¾- to 1-inch pieces (5 cups)',
      2707614,
      'Bread, Italian, Grecian, Armenian',
      '226.80',
      'weight',
      'auto',
      'from 8 ounce',
    ));
    expect(kcal(_roastChicken), '968.38');
  });

  test("U37 neighbour: spanish-migas|3's rustic, crusty bread stays on "
      '2707614 at its printed 9 ounces', () {
    expect(row(_migas, 3).$2, 2707614);
    expect(row(_migas, 3).$4, '255.15');
  });

  test('U31: italian-pasta-salad|12 "⅜-inch dice and patted dry with paper '
      'towels" (no amount) continues the line above, confirmed on no food '
      '(base: auto on 173311 "McDONALD\'S, Hotcakes …", 0 g, counted '
      'matched); the mozzarella line above weighs its 8 ounces', () {
    expect(row(_pastaSalad, 12), (
      '⅜-inch dice and patted dry with paper towels',
      null,
      'Continues the line above — counted with it',
      null,
      null,
      'confirmed',
      null,
    ));
    // RE-PIN (v150 lane R5): the fresh mozzarella on whole-milk SR 170845
    // (was FNDDS 2705722 "Cheese, Mozzarella, NFS"), the same 8 ounces.
    expect(row(_pastaSalad, 11).$2, 170845);
    expect(row(_pastaSalad, 11).$4, '226.80');
  });

  test('U31 neighbour: bun-cha|3 (a cutting direction) still continues the '
      'line above', () {
    expect(
      row(_bunCha, 3).$3,
      'Continues the line above — counted with it',
    );
  });

  test("U32: a step-measured basis names the page's printed step number — "
      'paella-on-the-grill|1, grilled-baba-ghanoush|5, ultimate-grilled-pizza|12 '
      'and grill-roasted-beer-can-chicken|0 (each recipe prints one number '
      'twice; base: the list positions "steps 1, 6", "step 5", "steps 8, 9", '
      '"(step 7)")', () {
    expect(
      row(_paella, 1).$7,
      'from steps 1, 5: 1 teaspoon + ¼ teaspoon + ½ teaspoon (no amount on the line)',
    );
    expect(
      row(_baba, 5).$7,
      'from step 4: ¼ teaspoon (no amount on the line)',
    );
    expect(
      row(_pizza, 12).$7,
      'from steps 7, 8: 1 tablespoon × 3 + 1 tablespoon × 3 (the ¼ cup base left; no amount on the line) · nutrients of "Oil, olive, salad or cooking"',
    );
    expect(
      row(_beerCan, 0).$7,
      'the rest discarded (step 6) — counted as 0 g',
    );
    // The printed numbers the bases name, from the corpus.
    String numbers(String file) => [
      for (final s in loadCorpusRecipe(file).steps) s.number,
    ].join(',');
    expect(numbers(_paella), '1,2,3,4,4,5,6,7');
    expect(numbers(_beerCan), '1,2,3,4,5,5,6');
  });

  test('U32: the reserved-use site indexes STEPS, not sentences — '
      'nasi-goreng|9 names steps 3 and 4, each holding more than one '
      'sentence', () {
    final steps = loadCorpusRecipe(_nasi).steps;
    expect(steps[2].text.split('. ').length, greaterThan(1));
    expect(steps[3].text.split('. ').length, greaterThan(1));
    expect(row(_nasi, 9).$7, contains('of it used (from steps 3, 4)'));
  });

  test('U32, every naming site: each real recipe with its step numbers '
      'shifted by 10 (SYNTHESIZED, a stated exception) names its step + 10 '
      '— the reserved use, the discard by name, the rest discarded, the step '
      'prints, the kept strained solids and the brisket trim', () async {
    for (final (file, position, base, shifted) in const [
      (_nasi, 9, '(from steps 3, 4)', '(from steps 13, 14)'),
      (
        _beefStew,
        11,
        'removed and discarded (step 5)',
        'removed and discarded (step 15)',
      ),
      (
        _beerCan,
        0,
        'the rest discarded (step 6)',
        'the rest discarded (step 16)',
      ),
      (_paella, 1, 'from steps 1, 5:', 'from steps 11, 15:'),
      (_potatoes, 1, 'the steps keep (step 1)', 'the steps keep (step 11)'),
      (
        _cornedBeef,
        0,
        'trim the fat cap to ⅛ inch (step 1)',
        'trim the fat cap to ⅛ inch (step 11)',
      ),
    ]) {
      expect(row(file, position).$7, contains(base), reason: file);
      final corpus = loadCorpusRecipe(file);
      final renumbered = await compute(
        corpus.copyWith(
          id: '${corpus.id}-renumbered',
          slug: '${corpus.slug}-renumbered',
          steps: [
            for (final s in corpus.steps) s.copyWith(number: s.number + 10),
          ],
        ),
      );
      expect(
        row(file, position, recipe: renumbered).$7,
        contains(shifted),
        reason: file,
      );
    }
  });

  test('U32 neighbours: a recipe numbering its steps by position names the '
      'same step as before (grilled-potatoes|1 step 1, home-corned-beef|0 '
      'step 1, best-beef-stew|11 step 5)', () {
    expect(row(_potatoes, 1).$7, contains('the steps keep (step 1)'));
    expect(row(_cornedBeef, 0).$7, contains('(step 1)'));
    expect(
      row(_beefStew, 11).$7,
      'removed and discarded (step 5) — counted as 0 g',
    );
  });
}
