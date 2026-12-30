// Matcher v153, prints: another site's print of an amount ("2lb", "1 tbsp",
// "one", "• ", "3 pounds/1.35 kilograms", "2 x 400g tins", "+", Title Case)
// is read as the ATK print is (`canonicalPrint`, salt_shared). Each case
// quotes real ATK lines and steps, computed as printed and as REPRINTED
// from the amount side (parsed as a pasted line, the raw kept as
// reprinted) on the recorded fixtures: equal grams. No corpus read.
// ignore_for_file: lines_longer_than_80_chars
import 'dart:io';

import 'package:salt_server/src/db/salt_database.dart';
import 'package:salt_server/src/handlers/nutrition_handlers.dart';
import 'package:salt_server/src/nutrition/engine.dart';
import 'package:salt_server/src/nutrition/grams.dart';
import 'package:salt_shared/salt_shared.dart';
import 'package:test/test.dart';

import 'support/fdc_fixtures.dart';

final _fx = FixtureProvider();

/// [raws] and [steps] imported as pasted and computed: rows' grams, raws.
Future<(List<double?>, List<String>)> _grams(
  List<String> raws,
  List<String> steps,
) async {
  final dir = Directory.systemTemp.createTempSync('salt-v153p');
  addTearDown(() => dir.deleteSync(recursive: true));
  final db = SaltDatabase.open('${dir.path}/salt.db');
  addTearDown(db.dispose);
  db.upsertSource(slug: 'src', name: 'Test', type: 'book');
  final recipe = Recipe(
    id: 'r',
    title: 'r',
    slug: 'r',
    source: const RecipeSource(name: 'Test', type: 'book'),
    ingredients: [
      IngredientGroup(
        items: [
          for (final raw in raws)
            switch (parseIngredientLine(raw)) {
              final p => IngredientLine(
                raw: raw,
                amounts: p.amounts,
                item: p.item,
                prep: p.prep,
              ),
            },
        ],
      ),
    ],
    steps: [
      for (final (i, text) in steps.indexed)
        RecipeStep(number: i + 1, text: text),
    ],
  );
  db.upsertRecipe(recipe, sourceSlug: 'src', contentHash: 'h');
  await matchAndCompute(db, _fx, recipe);
  final rows = db.ingredientMatchesFor('r');
  return ([for (final r in rows) r.grams], [for (final r in rows) r.raw]);
}

/// The ATK [lines] and [steps] against their [reprint]s: equal grams on
/// every row (within [tolerance] of a gram: a metric reprint rounds; a
/// reprinted line's grams more than 0), and every row keeps the raw AS
/// PRINTED.
Future<List<double?>> _same(
  List<String> lines,
  List<String> reprint, {
  List<String> steps = const [],
  List<String>? reprintSteps,
  double tolerance = 0.005,
}) async {
  final (atk, _) = await _grams(lines, steps);
  final (other, raws) = await _grams(reprint, reprintSteps ?? steps);
  expect(raws, reprint, reason: 'a row keeps the printed raw');
  for (final (i, g) in atk.indexed) {
    if (reprint[i] == lines[i] && (g ?? 0) <= 0) {
      expect(other[i], g, reason: reprint[i]);
      continue;
    }
    // A reprinted line weighs: the original's grams, never none.
    expect(g, isNotNull, reason: lines[i]);
    expect(g, greaterThan(0), reason: lines[i]);
    expect(other[i], closeTo(g!, tolerance), reason: reprint[i]);
  }
  return atk;
}

void main() {
  test('a glued unit, a peeled purchase weight: "2lb …", "907g Yukon Gold '
      'potatoes, peeled" weigh as "2 pounds …" (907.18 g less the peel, '
      'read in the canonical print by resolveGrams)', () async {
    for (final reprint in ['2lb', '907g']) {
      final g = await _same(
        ['2 pounds Yukon Gold potatoes, peeled and cut into ¾-inch pieces'],
        ['$reprint Yukon Gold potatoes, peeled and cut into ¾-inch pieces'],
        tolerance: 0.5,
      );
      expect(g.single, lessThan(907.18 * 0.95));
    }
  });

  test('Title Case and a number word: "Four (12- To 14-Ounce) Bone-In Pork '
      'Rib Chops" reads its size as the ATK line (the range\'s "To")', () async {
    await _same(
      ['4 (12- to 14-ounce) bone-in pork rib chops, 1 inch thick, trimmed'],
      ['Four (12- To 14-Ounce) Bone-In Pork Rib Chops, 1 Inch Thick, Trimmed'],
    );
  });

  test('package prints: "1 14.5-oz can", "1 (14.5 oz) can", "• 1 x 411g '
      'tin" weigh as "1 (14.5-ounce) can"', () async {
    for (final reprint in [
      '1 14.5-oz can diced tomatoes',
      '1 (14.5 oz) can diced tomatoes',
      '• 1 x 411g tin diced tomatoes',
    ]) {
      await _same(
        ['1 (14.5-ounce) can diced tomatoes'],
        [reprint],
        tolerance: 0.5,
      );
    }
  });

  test('a slash dual with "of", a "+" with "of": "3 pounds/1.35 kilograms '
      'of spaghetti", "½ cup + 2 tbsp of extra-virgin olive oil"', () async {
    await _same(
      [
        '3 pounds spaghetti',
        '½ cup plus 2 tablespoons extra-virgin olive oil',
      ],
      [
        '3 pounds/1.35 kilograms of spaghetti',
        '½ cup + 2 tbsp of extra-virgin olive oil',
      ],
    );
  });

  test('a step\'s amount abbreviated: "remaining 3 tbsp oil" keeps the '
      'oil the step keeps (pepper-crusted-beef-tenderloin-roast|3: 3 of 9 '
      'tablespoons)', () async {
    const step =
        'Adjust oven rack to middle position and heat oven to 300 degrees. '
        'Combine salt, sugar, and baking soda in bowl; set aside. Heat 6 '
        'tablespoons oil and peppercorns in small saucepan over low heat '
        'until faint bubbles appear. Continue to cook at bare simmer, '
        'swirling pan occasionally, until pepper is fragrant, 7 to 10 '
        'minutes. Using fine-mesh strainer, drain cooking oil from '
        'peppercorns. Discard cooking oil and mix peppercorns with remaining '
        '3 tablespoons oil, orange zest, and nutmeg.';
    final g = await _same(
      ['9 tablespoons olive oil'],
      ['9 tbsp olive oil'],
      steps: [step],
      reprintSteps: [
        step
            .replaceAll('6 tablespoons', '6 tbsp')
            .replaceAll('3 tablespoons', '3 tbsp'),
      ],
    );
    expect(g.single, lessThan(9 * 14.7868 * 0.5));
  });

  test('a step\'s amount glued: "Measure out 1tbsp fat" keeps the bacon '
      'fat the step keeps (foolproof-spaghetti-carbonara|0)', () async {
    const step =
        'Bring bacon and water to simmer in 10-inch nonstick skillet over '
        'medium heat; cook until water evaporates and bacon begins to '
        'sizzle, about 8 minutes. Reduce heat to medium-low and continue to '
        'cook until fat renders and bacon browns, 5 to 8 minutes longer. Add '
        'garlic and cook, stirring constantly, until fragrant, about 30 '
        'seconds. Strain bacon mixture through fine-mesh strainer set in '
        'bowl. Set aside bacon mixture. Measure out 1 tablespoon fat and '
        'place in medium bowl. Whisk Pecorino, eggs and yolk, and pepper '
        'into fat until combined.';
    // The deli ham (0118|7) first: it caches 168322, the kept fat's bacon.
    const ham = '4 slices (about 4 ounces) thin-sliced cooked deli ham';
    const bacon = '8 slices bacon, cut into ½-inch pieces';
    await _same(
      [ham, bacon],
      [ham, bacon],
      steps: [step],
      reprintSteps: [step.replaceAll('1 tablespoon fat', '1tbsp fat')],
    );
  });

  test('a "plus" line\'s first part abbreviated or a word: "1tbsp plus ¾ '
      'cup vegetable oil", "one tablespoon plus …" beaten into the dip '
      '(breaded-chicken-cutlets, 0114)', () async {
    const steps = [
      'Use a meat pounder to pound the chicken breasts to an even ½-inch thickness. Sprinkle the cutlets with salt and pepper and set aside. Set a large wire rack over a large baking sheet and set aside.',
      'Adjust an oven rack to the lower-middle position, set a heatproof plate on the rack, and heat the oven to 200 degrees. Process the bread in a food processor until evenly fine-textured, 20 to 30 seconds. Transfer the crumbs to a pie plate or shallow dish. Spread the flour in a second plate. Beat the eggs with 1 tablespoon of the oil in a third plate.',
      'Working with one cutlet at a time, dredge each cutlet in the flour, shaking off the excess. Using tongs, dip both sides of the cutlets in the egg mixture, allowing the excess to drip off. Dip both sides of the cutlets in the bread crumbs, pressing the crumbs with your fingers to form an even, cohesive coat. Place the breaded cutlets on the wire rack and allow the coating to dry for about 5 minutes.',
      'Meanwhile, heat 6 tablespoons more oil in a 12-inch nonstick skillet over medium-high heat until shimmering but not smoking, about 2 minutes. Lay 2 cutlets gently in the skillet; cook until deep golden brown and crisp on the first side, gently pressing down on the cutlets with a metal spatula, about 2½ minutes. Using tongs, flip the cutlets, reduce the heat to medium, and continue to cook until the meat feels firm when pressed gently and the second side is deep golden brown and crisp, 2½ to 3 minutes longer. Line the warmed plate with a double layer of paper towels and set the cutlets on top; return the plate to the oven.',
      'Discard the oil in the skillet and wipe the skillet clean with paper towels. Repeat step 4 using the remaining 6 tablespoons oil and remaining cutlets; serve with lemon wedges.',
    ];
    const lines = [
      '4 (5- to 6-ounce) boneless, skinless chicken breasts, tenderloins removed and breasts trimmed',
      'Table salt and ground black pepper',
      '3 slices high-quality white sandwich bread, torn into quarters',
      '¾ cup unbleached all-purpose flour',
      '2 large eggs',
      '1 tablespoon plus ¾ cup vegetable oil',
      'Lemon wedges, for serving',
    ];
    for (final oil in [
      '1tbsp plus ¾ cup vegetable oil',
      'one tablespoon plus ¾ cup vegetable oil',
      '1 tablespoon + ¾ cup vegetable oil',
    ]) {
      final g = await _same(
        lines,
        [...lines.take(5), oil, lines.last],
        steps: steps,
      );
      expect(g[5], lessThan(0.75 * 236.588 * 0.5));
    }
  });

  test('metric, tins, Title Case: "454g shallots, peeled" (the peel yield), '
      '"1 x 425g tin navy beans" (drained, a can), "6 Slices … Crusts '
      'Removed" weigh as the ATK lines', () async {
    for (final (atk, reprint) in [
      ('1 pound shallots, peeled', '454g shallots, peeled'),
      (
        '1 (15-ounce) can navy beans, rinsed',
        '1 x 425g tin navy beans, rinsed',
      ),
      (
        '6 slices hearty white sandwich bread, crusts removed',
        '6 Slices Hearty White Sandwich Bread, Crusts Removed',
      ),
      // The cut size in inches, Title Case: no second count (0456|6).
      (
        '2 medium onions, halved pole to pole and cut into ⅛-inch-thick '
            'slices (about 4 cups)',
        '2 Medium Onions, Halved Pole To Pole And Cut Into ⅛-Inch-Thick '
            'Slices (About 4 Cups)',
      ),
      // A new unit at its one size: 2.37 dl = 237 ml, the cup's 236.59.
      ('1 cup whole milk', '2.37 dl whole milk'),
      // A size after its container, a pint abbreviated.
      (
        '2 (1-pint) containers coffee ice cream',
        '2 containers (1 pt) coffee ice cream',
      ),
    ]) {
      await _same([atk], [reprint], tolerance: 0.5);
    }
  });

  // v153 round 2 (tests): grams.dart's print rules, one case each.
  group('grams.dart reads the print', () {
    double? ml(String line) => volumeMlOf(parseIngredientLine(line).amounts);

    test('a line is read in its canonical print, memoised by text; the '
        'memo clears past its cap', () {
      // ATK's "1 tablespoon sugar", reprinted from the amount side.
      final line = IngredientLine(raw: '1 tbsp sugar', amounts: const []);
      expect(line.read, '1 tablespoon sugar');
      expect(
        identical(readPrint('1 tbsp sugar'), readPrint('1 tbsp sugar')),
        isTrue,
        reason: 'one memoised answer per text',
      );
      memoCapForTest = 1;
      addTearDown(() => memoCapForTest = null);
      final first = readPrint('1 tbsp sugar');
      readPrint('2 tbsp sugar');
      expect(
        identical(readPrint('1 tbsp sugar'), first),
        isFalse,
        reason: 'the cap cleared the memo',
      );
    });

    test('a line\'s "+" is its "plus"; an item text is read as stored, so '
        'its decision key does not change (and does not throw)', () {
      // ATK's "½ teaspoon finely grated lemon zest plus 2 tablespoons
      // juice", reprinted with "+" (the line) and its item so stored.
      expect(
        plusPartOf(
          '½ teaspoon finely grated lemon zest + 2 tablespoons juice',
        )?.text,
        '2 tablespoons juice',
      );
      const item = 'finely grated lemon zest + 2 tablespoons juice';
      expect(plusPartOf(item, item: true), isNull);
      expect(decisionKeyFor(item), 'lemon zest');
    });

    test('a metric volume twin goes first only when it is larger than the '
        'primary by more than a tenth, and never for a teaspoon', () {
      // Reprints of ATK's "½ cup whole milk" / "1¼ cups whole milk" from
      // the amount side; the 1-cup boundary prints are synthesized.
      expect(ml('½ pint (300 milliliters) whole milk'), 300);
      expect(ml('½ cup (118 milliliters) whole milk'), ml('½ cup whole milk'));
      expect(ml('1 cup (260 milliliters) whole milk'), closeTo(236.588, 1e-3));
      expect(ml('1 cup (261 milliliters) whole milk'), 261);
      // v153 gate (the reader's F2): a SMALLER twin is a rounded-down print
      // ("¼ cup (50 mL)"), not another country's cup; a teaspoon has one
      // size everywhere, so its twin is rounding either way (STATED
      // SYNTHESIZED: the amount side of ATK's milk and salt lines).
      expect(ml('1 cup (212 milliliters) whole milk'), closeTo(236.588, 1e-3));
      expect(ml('¼ cup (50 milliliters) whole milk'), closeTo(59.147, 1e-3));
      expect(ml('½ teaspoon (3 milliliters) table salt'), closeTo(2.464, 1e-3));
      expect(ml('1 tablespoon (20 milliliters) soy sauce'), 20);
      // Only a metric twin: a spoon twin never leads.
      expect(ml('1 cup (20 tablespoons) whole milk'), closeTo(236.588, 1e-3));
      // v153 gate (mut_prints): a liter twin leads as a milliliter one does
      // (the same reprint, its 300 ml as 0.3 liter); a printed 0 of the
      // primary has no ratio, so no twin leads (synthesized negative).
      expect(ml('½ pint (0.3 liter) whole milk'), closeTo(300, 1e-9));
      expect(ml('0 cups (240 milliliters) whole milk'), 0);
    });

    test('a plus part under a metric twin that leads is the whole line: '
        '"⅔ cup plus 2 tablespoons (190 milliliters)" weighs its 190 ml; '
        'the ATK line with no twin still adds its part', () async {
      // ATK 0788 (pão de queijo)|3 "⅔ cup plus 2 tablespoons whole milk",
      // and its reprint from the amount side with the metric total
      // (STATED SYNTHESIZED: 157.7 + 29.6 = 187.3 ml printed as 190).
      final milk = await _fx.food(2705385);
      double g(String raw) => resolveGrams(
        amounts: parseIngredientLine(raw).amounts,
        food: milk,
        normalizedItem: 'whole milk',
        raw: raw,
      )!.grams;
      expect(
        g('⅔ cup plus 2 tablespoons (190 milliliters) whole milk'),
        closeTo(g('190 milliliters whole milk'), 1e-9),
      );
      expect(
        g('⅔ cup plus 2 tablespoons whole milk'),
        closeTo(g('⅔ cup whole milk') + g('2 tablespoons whole milk'), 1e-9),
      );
    });

    test('a slash beside a sum of cups and spoons weighs what the line '
        'prints; a sum after the slash is more', () async {
      // NYT Cooking's lines, their amounts as the final format's files give
      // them (1027089, 797278774; the neighbour 780503452).
      Future<double> g(String raw, List<Amount> amounts, int fdcId) async =>
          resolveGrams(
            amounts: amounts,
            food: await _fx.food(fdcId),
            normalizedItem: parseIngredientLine(raw).item!,
            raw: raw,
          )!.grams;
      Amount volume(String quantity, String unit, {bool primary = true}) =>
          Amount(
            measure: Measure.volume,
            quantity: quantity,
            unit: unit,
            primary: primary,
          );
      Amount grams(String quantity, {bool primary = false}) => Amount(
        measure: Measure.weight,
        quantity: quantity,
        unit: 'gram',
        primary: primary,
      );
      expect(
        await g(
          '1 cup plus 3 tablespoons/300 grams cold unsalted butter',
          [volume('1', 'cup'), grams('300')],
          173430,
        ),
        closeTo(300, 1e-9),
      );
      expect(
        await g(
          '19 grams/1 tablespoon plus ¼ teaspoon fine sea salt',
          [
            grams('19', primary: true),
            volume('1', 'tablespoon', primary: false),
          ],
          173468,
        ),
        closeTo(19, 1e-9),
      );
      final spoons = await g(
        '2 tablespoons sugar',
        [volume('2', 'tablespoon')],
        746784,
      );
      expect(spoons, greaterThan(20));
      expect(
        await g(
          '1 cup/200 grams plus 2 tablespoons sugar, divided',
          [volume('1', 'cup'), grams('200')],
          746784,
        ),
        closeTo(200 + spoons, 1e-9),
      );
    });

    test('a metric weight twin goes first when it differs from the '
        'primary weight by more than a twentieth, either way', () {
      double? g(String line) =>
          weightGramsOf(parseIngredientLine(line).amounts);
      // STATED SYNTHESIZED: ATK prints no grams; these are another site's
      // "25g/1oz butter" and "500g/1lb spaghetti" (ATK 0337|0 "1 pound
      // spaghetti", 0005|2 "2 tablespoons unsalted butter" as foods).
      expect(g('25g/1oz butter'), 25);
      expect(g('1 ounce (25 grams) butter'), 25);
      expect(g('10g/½oz butter'), 10);
      expect(g('1 pound (500 grams) spaghetti'), 500);
      // A conversion that agrees is no other figure: the primary stays.
      expect(g('8 ounces (225 grams) cream cheese'), closeTo(226.796, 1e-3));
      expect(g('3 pounds/1.35 kilograms spaghetti'), closeTo(1360.776, 1e-3));
      // The boundary, a twentieth: 100 g against 1/0.95 and 1/0.951 of it.
      expect(g('105.3 grams (100 grams) butter'), 100);
      expect(g('105.2 grams (100 grams) butter'), closeTo(105.2, 1e-9));
      // Only a metric twin, only of a weight.
      expect(g('25 grams (1 ounce) butter'), 25);
      expect(g('1 cup (130 grams) flour'), 130);
      // A twin that prints no size is no figure (STATED SYNTHESIZED: a
      // malformed print).
      expect(g('1 pound (0 grams) sugar'), closeTo(453.592, 1e-3));
      // gate round 3 (mut3): a twin in ounces never leads, even one that
      // disagrees with the pound (a deliberately odd input no source
      // prints, STATED SYNTHESIZED).
      expect(g('1 pound (12 ounces) butter'), closeTo(453.592, 1e-3));
    });

    test('of the weights beside the primary amount the grams go before the '
        'ounces; a primary ounce or pound stays', () {
      // Printed lines with their amounts as the final format's files list
      // them, the first amount primary.
      double g(String raw, List<(Measure, String, String?)> amounts) =>
          resolveGrams(
            amounts: [
              for (final (i, (measure, quantity, unit)) in amounts.indexed)
                Amount(
                  measure: measure,
                  quantity: quantity,
                  unit: unit,
                  primary: i == 0,
                ),
            ],
            food: null,
            normalizedItem: parseIngredientLine(raw).item!,
            raw: raw,
          )!.grams;
      const volume = Measure.volume;
      const weight = Measure.weight;
      const count = Measure.count;
      // Dessert Person 0037 (spiced honey and rye cake).
      expect(
        g('¼ cup sugar (1.8 oz / 50g)', [
          (volume, '1/4', 'cup'),
          (weight, '1.8', 'ounce'),
          (weight, '50', 'gram'),
        ]),
        50,
      );
      // What's for Dessert 0113 (floating islands).
      expect(
        g('2 cups whole milk (16 oz / 480g)', [
          (volume, '2', 'cup'),
          (weight, '16', 'ounce'),
          (weight, '480', 'gram'),
        ]),
        480,
      );
      // Dessert Person 0155 (minty lime bars): a counted line.
      expect(
        g('1 large egg (1.8 oz / 50g)', [
          (count, '1', null),
          (weight, '1.8', 'ounce'),
          (weight, '50', 'gram'),
        ]),
        50,
      );
      // ChefSteps (ultimate grilled chuck steak): a kilogram listed after the
      // pounds.
      expect(
        g(
          '1 each Beef chuck steak, about 1.4 kg (3 pounds), 1 1/2 to 2 inches '
          '(4 to 5 cm) thick',
          [
            (count, '1', null),
            (weight, '3', 'pound'),
            (weight, '1.4', 'kilogram'),
          ],
        ),
        closeTo(1400, 1e-6),
      );
      // What must not move. The primary is an ounce or a pound and its gram
      // twin agrees: What's for Dessert 0075 (no-bake grapefruit bars),
      // Dessert Person 0324 (classic cream cheese frosting).
      expect(
        g('8 ounces (227g) cream cheese, chilled', [
          (weight, '8', 'ounce'),
          (weight, '227', 'gram'),
        ]),
        closeTo(226.796, 1e-3),
      );
      expect(
        g(
          '1 pound (454g) full-fat cream cheese, preferably Philadelphia, at '
          'room temperature',
          [(weight, '1', 'pound'), (weight, '454', 'gram')],
        ),
        closeTo(453.592, 1e-3),
      );
      // NYT Cooking 1027455 (sweet potato layer cake): the twin that
      // disagrees turns it already.
      expect(
        g('16 ounces/500 grams cream cheese, at room temperature', [
          (weight, '16', 'ounce'),
          (weight, '500', 'gram'),
        ]),
        500,
      );
      // A volume and one weight: ATK 0857 (rich chocolate Bundt cake), NYT
      // Cooking 1026724 (all-purpose gluten-free flour blend).
      expect(
        g('1¾ cups (8¾ ounces) unbleached all-purpose flour', [
          (volume, '1 3/4', 'cup'),
          (weight, '8 3/4', 'ounce'),
        ]),
        closeTo(248.058, 1e-3),
      );
      expect(
        g('3 cups/415 grams white rice flour', [
          (volume, '3', 'cup'),
          (weight, '415', 'gram'),
        ]),
        415,
      );
    });

    test('dessertspoon, deciliter, centiliter: one true size each', () {
      expect(ml('1 dessertspoon sugar'), 10);
      expect(ml('2 dsp sugar'), 20);
      expect(ml('1 deciliter whole milk'), 100);
      expect(ml('1 centiliter whole milk'), 10);
    });

    test('a British "½ pint (300 milliliters)" weighs by its 300 ml; "½ cup '
        '(118 milliliters)" weighs exactly as "½ cup"', () async {
      // 300 ml against the ATK 1¼ cups' 295.7 ml: within 5 g of milk; the
      // American half pint (236.6 ml) is some 60 g short.
      await _same(
        ['1¼ cups whole milk'],
        ['½ pint (300 milliliters) whole milk'],
        tolerance: 5,
      );
      await _same(['½ cup whole milk'], ['½ cup (118 milliliters) whole milk']);
    });
  });

  // v153 round 2 (tests): the engine's print seams, each on real ATK lines
  // and steps quoted below (no corpus read) on the recorded fixtures.
  group('engine reads the print', () {
    /// [items] stored as given (an item with no amounts stays so) and
    /// computed: the rows and the GET's items.
    Future<(List<IngredientMatchRow>, List<Map<String, Object?>>)> rows(
      List<IngredientLine> items,
      List<String> steps,
    ) async {
      final dir = Directory.systemTemp.createTempSync('salt-v153r');
      addTearDown(() => dir.deleteSync(recursive: true));
      final db = SaltDatabase.open('${dir.path}/salt.db');
      addTearDown(db.dispose);
      db.upsertSource(slug: 'src', name: 'Test', type: 'book');
      final recipe = Recipe(
        id: 'r',
        title: 'r',
        slug: 'r',
        source: const RecipeSource(name: 'Test', type: 'book'),
        ingredients: [IngredientGroup(items: items)],
        steps: [
          for (final (i, text) in steps.indexed)
            RecipeStep(number: i + 1, text: text),
        ],
      );
      db.upsertRecipe(recipe, sourceSlug: 'src', contentHash: 'h');
      await matchAndCompute(db, _fx, recipe);
      final body = await matchesBody(db, _fx, recipe);
      return (
        db.ingredientMatchesFor('r'),
        (body['items']! as List).cast<Map<String, Object?>>(),
      );
    }

    IngredientLine parsed(String raw) => switch (parseIngredientLine(raw)) {
      final p => IngredientLine(
        raw: raw,
        amounts: p.amounts,
        item: p.item,
        prep: p.prep,
      ),
    };

    test('coq au vin (0451|0): a LATER step read in its print — "Pour off '
        'all but 1 tbsp of the fat" keeps the bacon fat as "1 tablespoon" '
        'does (69.03 g, not the whole 170.10 g)', () async {
      const steps = [
        'Fry the bacon in a large Dutch oven over medium heat until crisp, 5 to 7 minutes. Transfer the bacon to a paper towel–lined plate, leaving the fat in the pot (you should have about 2 tablespoons; if necessary, add vegetable oil to make this amount). Set aside.',
        'Pat the chicken dry with paper towels and season with salt and pepper. Return the pot with the bacon fat to medium-high heat until shimmering. Brown half of the chicken on both sides, 5 to 8 minutes per side, reducing the heat if the pan begins to scorch. Transfer the chicken to a plate, leaving the fat in the pot. Return the pot to medium-high heat and repeat with the remaining chicken; transfer the chicken to the plate.',
        'Pour off all but 1 tablespoon of the fat in the pot (or add vegetable oil if needed to make this amount). Add the onions and mushrooms and cook over medium heat, stirring occasionally, until lightly browned, about 10 minutes. Stir in the garlic and tomato paste and cook until fragrant, about 30 seconds. Stir in the flour and cook for 1 minute. Stir in the wine, broth, thyme, and bay leaves, scraping up any browned bits.',
      ];
      // The deli ham (0118|7) first: it caches 168322, the kept fat's bacon.
      const ham = '4 slices (about 4 ounces) thin-sliced cooked deli ham';
      const bacon = '6 ounces thick-cut bacon (about 5 slices), chopped medium';
      final g = await _same(
        [ham, bacon],
        [ham, bacon],
        steps: steps,
        reprintSteps: [
          ...steps.take(2),
          steps[2].replaceFirst('1 tablespoon of the fat', '1 tbsp of the fat'),
        ],
      );
      expect(g[1], closeTo(69.03, 0.005));
    });

    test(
      'a line STORED with no amount whose text prints one is read by the '
      'parser; a unit with no number, or a printed 0, is no amount',
      () async {
        // ATK's "2 pounds Yukon Gold potatoes, peeled and cut into ¾-inch
        // pieces", reprinted in grams and stored whole as its item (as an
        // importer that cannot read "907g" keeps it), weighs as the ATK line.
        const atk =
            '2 pounds Yukon Gold potatoes, peeled and cut into ¾-inch pieces';
        const reprint =
            '907g Yukon Gold potatoes, peeled and cut into ¾-inch pieces';
        final (atkRows, _) = await rows([parsed(atk)], const []);
        final (stored, _) = await rows([
          const IngredientLine(raw: reprint, amounts: [], item: reprint),
        ], const []);
        expect(stored.single.raw, reprint);
        expect(stored.single.grams, closeTo(atkRows.single.grams!, 0.5));
        // 0010 (pho)'s own "Sprigs fresh Thai or Italian basil", stored as
        // the corpus stores it (no amounts); and a synthesized printed 0.
        for (final raw in [
          'Sprigs fresh Thai or Italian basil',
          '0 grams sugar',
        ]) {
          final (none, items) = await rows([
            IngredientLine(raw: raw, amounts: const [], item: raw),
          ], const []);
          expect(
            (none.single.grams, none.single.gramSource),
            (0.0, 'unmeasured'),
            reason: raw,
          );
          expect(
            (items.single['match']! as Map)['gram_basis'],
            startsWith('no amount on the line'),
            reason: raw,
          );
        }
      },
    );

    test('a stored item that is not the whole line stays, with the amount '
        'the text prints: 0661 (mechouia)|11 "2 tablespoons juice", the '
        'book\'s split line, as stored and with the item a person wrote '
        '("lemon juice": synthesized)', () async {
      const raw = '2 tablespoons juice';
      final (own, _) = await rows([
        const IngredientLine(raw: raw, amounts: [], item: raw),
      ], const []);
      final (named, _) = await rows([
        const IngredientLine(raw: raw, amounts: [], item: 'lemon juice'),
      ], const []);
      expect(own.single.itemKey, 'juice');
      expect(named.single.itemKey, 'lemon juice');
      expect(named.single.description, startsWith('Lemon juice'));
      expect(named.single.grams, greaterThan(25));
      // An item that still holds the amount names no food: 0129 (mahogany
      // chicken thighs)|7 "1 (2-inch) piece ginger, peeled, halved, and
      // smashed", reprinted without its count and stored as an import that
      // could not read it would (synthesized), is read as the ATK line.
      const ginger = '1 (2-inch) piece ginger, peeled, halved, and smashed';
      final (atk, _) = await rows([parsed(ginger)], const []);
      final (kept, _) = await rows([
        const IngredientLine(
          raw: '2-inch piece ginger, peeled, halved, and smashed',
          amounts: [],
          item: '2-inch piece ginger',
        ),
      ], const []);
      expect(atk.single.grams, 12);
      expect(
        (kept.single.grams, kept.single.itemKey),
        (atk.single.grams, atk.single.itemKey),
      );
    });

    // v153 gate (mut_prints): the prep follows the item. A line stored
    // whole as its item takes the prep the parser reads there; a stored
    // item that names the food keeps its own prep.
    test('a line stored with no amount: its item and prep both as read, or '
        'both as stored', () {
      Recipe one(IngredientLine line) => Recipe(
        id: 'r',
        title: 'r',
        slug: 'r',
        source: const RecipeSource(name: 'Test', type: 'book'),
        ingredients: [
          IngredientGroup(items: [line]),
        ],
        steps: const [],
      );
      // ATK "2 pounds Yukon Gold potatoes, peeled and cut into ¾-inch
      // pieces", reprinted in grams and stored whole as its item.
      const atk =
          '2 pounds Yukon Gold potatoes, peeled and cut into ¾-inch pieces';
      const reprint =
          '907g Yukon Gold potatoes, peeled and cut into ¾-inch pieces';
      final read = nutritionLines(
        one(const IngredientLine(raw: reprint, amounts: [], item: reprint)),
      ).single;
      final printed = parseIngredientLine(atk);
      expect((read.item, read.prep), (printed.item, printed.prep));
      // 0661 (mechouia)|11 "2 tablespoons juice" with the item and prep a
      // person wrote ("lemon juice", "strained": synthesized).
      final named = nutritionLines(
        one(
          const IngredientLine(
            raw: '2 tablespoons juice',
            amounts: [],
            item: 'lemon juice',
            prep: 'strained',
          ),
        ),
      ).single;
      expect((named.item, named.prep), ('lemon juice', 'strained'));
    });

    // v153 gate (fix round S4): an item replaced by the parser's is one
    // that still holds the LINE's first amount — not a food a person named
    // that begins with another number.
    test('a stored item beginning with its own number stays: "93 percent '
        'lean ground beef" on "454g ground beef" reads 454 grams of it; '
        '"1/2-inch piece ginger" on "½-inch piece ginger, peeled" is the '
        "parser's", () async {
      Recipe one(IngredientLine line) => Recipe(
        id: 'r',
        title: 'r',
        slug: 'r',
        source: const RecipeSource(name: 'Test', type: 'book'),
        ingredients: [
          IngredientGroup(items: [line]),
        ],
      );
      // ATK 0356 (weeknight tagliatelle)|0 "1 pound 93 percent lean ground
      // beef": reprinted in grams with the food cut short, the item the
      // person wrote kept (STATED SYNTHESIZED).
      const beef = IngredientLine(
        raw: '454g ground beef',
        item: '93 percent lean ground beef',
      );
      final read = nutritionLines(one(beef)).single;
      expect(read.item, '93 percent lean ground beef');
      expect(
        [for (final a in read.amounts) (a.quantity, a.unit)],
        [('454', 'gram')],
      );
      final (beefRows, _) = await rows([beef], const []);
      expect(
        (beefRows.single.itemKey, beefRows.single.grams),
        ('93 percent lean ground beef', 454),
      );
      // ATK 1194 (lumpiang Shanghai)|10 "1 (½-inch) piece ginger, peeled",
      // reprinted without its count and stored with its amount still in
      // the item (STATED SYNTHESIZED): the item is the parser's.
      final ginger = nutritionLines(
        one(
          const IngredientLine(
            raw: '½-inch piece ginger, peeled',
            item: '1/2-inch piece ginger',
          ),
        ),
      ).single;
      final printed = parseIngredientLine('½-inch piece ginger, peeled');
      expect((ginger.item, ginger.prep), (printed.item, 'peeled'));
      // v153 gate round 2: the item is a piece of the line when it has an
      // amount and no word the line lacks — its SECOND amount too (another
      // site's "2 x 400g tins tomatoes", its importer's leftover item);
      // a word the line lacks is a person's ("1 duck egg" on "1 egg").
      // STATED SYNTHESIZED, both.
      final tins = nutritionLines(
        one(
          const IngredientLine(
            raw: '2 x 400g tins tomatoes',
            item: '400g tins tomatoes',
          ),
        ),
      ).single;
      expect(tins.item, parseIngredientLine('2 x 400g tins tomatoes').item);
      expect(tins.amounts.first.quantity, '2');
      final duck = nutritionLines(
        one(const IngredientLine(raw: '1 egg', item: '1 duck egg')),
      ).single;
      expect(duck.item, '1 duck egg');
      expect(duck.amounts.single.quantity, '1');
      // gate round 3 (mut3): BOTH tests hold. An item of the line's own
      // words that holds no amount is a person's, with its prep: ATK 0033
      // (caldo verde) "2 pounds Yukon Gold potatoes, peeled and cut into
      // ¾-inch pieces" reprinted in grams, its item and prep as a person
      // stored them (STATED SYNTHESIZED).
      final kept = nutritionLines(
        one(
          const IngredientLine(
            raw: '907g Yukon Gold potatoes, peeled and cut into ¾-inch pieces',
            item: 'Yukon Gold potatoes',
            prep: 'peeled',
          ),
        ),
      ).single;
      expect((kept.item, kept.prep), ('Yukon Gold potatoes', 'peeled'));
      // The words are compared in lower case: the Title Case print of the
      // tins line above (STATED SYNTHESIZED) is still the item's line.
      final titled = nutritionLines(
        one(
          const IngredientLine(
            raw: '2 x 400g Tins Tomatoes',
            item: '400g tins tomatoes',
          ),
        ),
      ).single;
      expect(titled.item, parseIngredientLine('2 x 400g Tins Tomatoes').item);
    });

    test('a note quotes a step AS PRINTED, not its canonical print (corn '
        'fritters 0674|8, ambiguous_medium)', () async {
      const lines = [
        '4 ears corn, husks and silk removed',
        '1 large egg, lightly beaten',
        '3 tablespoons unbleached all-purpose flour',
        '3 tablespoons cornmeal',
        '2 tablespoons heavy cream',
        '1 small shallot, minced (about 1 tablespoon)',
        '½ teaspoon salt',
        'Pinch cayenne pepper',
        '¼ cup vegetable oil, plus more as needed',
      ];
      const steps = [
        'Stand the corn upright inside a large bowl and, using a paring knife, carefully cut the kernels from 2 ears of the corn; you should have about 1 cup. Transfer the kernels to a medium bowl. Use the back of a butter knife to scrape off any pulp remaining on the cobs and transfer it to the bowl. Grate the kernels from the remaining 2 ears of corn on the large holes of a box grater, then firmly scrape off any pulp remaining on the cobs with the back of a butter knife; you should have a generous cup of kernels and pulp. Transfer the grated kernels and pulp to the bowl with the cut kernels.',
        'Mix the egg, flour, cornmeal, cream, shallot, salt, and cayenne into the corn mixture to form a thick batter.',
        'Heat the oil in a 12-inch skillet over medium-high heat until almost smoking, about 2 minutes. Drop heaping tablespoons of batter into the oil (half the batter, or six fritters, should fit into the pan at once). Fry until golden brown, about 1 minute. Using a thin metal spatula, turn the fritters and fry until the second side is golden brown, about 1 minute longer. Transfer the fritters to a paper towel–lined plate. Repeat with the remaining batter, adding more oil to the skillet if necessary. Serve.',
      ];
      // Synthesized (stated): the quoted sentence given an abbreviated
      // amount, which no ATK frying sentence prints.
      final (_, items) = await rows(
        [
          for (final l in lines) parsed(l),
        ],
        [
          ...steps.take(2),
          steps[2].replaceFirst(
            'Fry until golden brown, about 1 minute.',
            'Fry until golden brown, about 1 minute, in 2 tbsp oil.',
          ),
        ],
      );
      final match = items[8]['match']! as Map;
      expect(
        (match['hold'], match['hold_note']),
        (
          'ambiguous_medium',
          '"Fry until golden brown, about 1 minute, in 2 tbsp oil."',
        ),
      );
    });

    test(
      '"2 large eggs + 1 large yolk" (a reprint of 0789 and 1156: "2 large eggs '
      'plus 1 large yolk") computes as the ATK line, each part on its own '
      'record, and does not throw',
      () async {
        final (atk, _) = await rows([
          parsed('2 large eggs plus 1 large yolk'),
        ], const []);
        for (final reprint in [
          '2 large eggs + 1 large yolk',
          '2 large eggs + 1 large egg yolk',
        ]) {
          final (other, _) = await rows([parsed(reprint)], const []);
          expect(
            (other.single.grams, other.single.parts, other.single.fdcId),
            (atk.single.grams, atk.single.parts, atk.single.fdcId),
            reason: reprint,
          );
        }
        expect(atk.single.parts, contains('"role":"yolk"'));
      },
    );

    // v153 gate round 2 (seam E_stepPrint_flag): a step is printed AS A
    // STEP — printed as a line, "Transfer 3 cups (16 ounces) warm
    // potatoes" would lead "3 cups Transfer (16 ounces) …" and the kept
    // part is lost.
    test('0365 (potato gnocchi): the step "Transfer 3 cups (16 ounces) warm '
        'potatoes" keeps its part of the riced potatoes (550.43 g of the 2 '
        'pounds on the recorded record, not all of it)', () async {
      const steps = [
        'Adjust an oven rack to the middle position and heat the oven to 450 degrees. Poke each potato 8 times with a paring knife over the entire surface. Place the potatoes on a plate and microwave until slightly softened at the ends, about 10 minutes, flipping the potatoes halfway through cooking. Transfer the potatoes directly to the oven rack and bake until a skewer glides easily through the flesh and the potatoes yield to gentle pressure, 18 to 20 minutes.',
        'Hold a potato with a pot holder or kitchen towel and peel with a paring knife. Process the potato through a ricer or food mill onto a rimmed baking sheet. Repeat with the remaining potatoes. Gently spread the riced potatoes into an even layer and cool for 5 minutes.',
        'Transfer 3 cups (16 ounces) warm potatoes to a large bowl. Using a fork, gently stir in the egg until just combined. Sprinkle the flour and 1 teaspoon salt over the potato mixture. Using a fork, gently combine until no pockets of dry flour remain. Press the mixture into a rough dough, transfer to a lightly floured work surface and gently knead until smooth but slightly sticky, about 1 minute, lightly dusting the work surface with flour as needed to prevent sticking.',
      ];
      final (r, _) = await rows([parsed('2 pounds russet potatoes')], steps);
      expect(
        (r.single.grams?.toStringAsFixed(2), r.single.gramSource),
        ('550.43', 'discarded'),
      );
    });

    // v153 gate round 2 (seam K01_composite_share): a reference row with
    // no stored share (no recipe of the name to route to) shows the share
    // its print writes.
    test('0184 (restaurant-style herb sauce)|3 "¼ cup Sauce Base (½ recipe; '
        'recipe follows)" and its reprint "(1⁄2 recipe; …)" (a fraction '
        'slash: STATED SYNTHESIZED from the amount side) show one share, '
        '"½", held with nothing to route to', () async {
      for (final raw in [
        '¼ cup Sauce Base (½ recipe; recipe follows)',
        '¼ cup Sauce Base (1⁄2 recipe; recipe follows)',
      ]) {
        final (r, items) = await rows([parsed(raw)], const []);
        expect(r.single.childShare, isNull, reason: raw);
        final child = (items.single['match']! as Map)['child']! as Map;
        expect(
          (child['state'], child['share_text']),
          (
            'held',
            '½',
          ),
          reason: raw,
        );
      }
    });

    // v153 gate round 2 (seam E_reach_second): a decision's reach reads a
    // stored row's print — "+ 1 lemon, cut into wedges" is ATK's "plus 1
    // lemon, cut into wedges", a serving extra, never a second food that
    // keeps the row out of the reach.
    test('0075 (chicken under a brick)|6 "2 tablespoons juice from 1 lemon, '
        'plus 1 lemon, cut into wedges" and its reprint "2 Tbsp … + 1 '
        'lemon, …" are both reached by a decision on their key (STATED '
        'SYNTHESIZED: the reprint, and the rows left unmatched as FDC '
        'finding nothing)', () async {
      final dir = Directory.systemTemp.createTempSync('salt-v153reach');
      addTearDown(() => dir.deleteSync(recursive: true));
      final db = SaltDatabase.open('${dir.path}/salt.db');
      addTearDown(db.dispose);
      db.upsertSource(slug: 'src', name: 'Test', type: 'book');
      const atk =
          '2 tablespoons juice from 1 lemon, plus 1 lemon, cut into wedges';
      const reprint = '2 Tbsp juice from 1 lemon, + 1 lemon, cut into wedges';
      for (final (id, raw) in [('a', atk), ('b', atk), ('c', reprint)]) {
        final recipe = Recipe(
          id: id,
          title: id,
          slug: id,
          source: const RecipeSource(name: 'Test', type: 'book'),
          ingredients: [
            IngredientGroup(items: [parsed(raw)]),
          ],
        );
        db.upsertRecipe(recipe, sourceSlug: 'src', contentHash: 'h$id');
        await matchAndCompute(db, _fx, recipe);
        if (id != 'a') {
          final row = db.ingredientMatchesFor(id).single;
          db.upsertIngredientMatch(
            row.copyWith(
              clearGrams: true,
              clearGramSource: true,
              status: 'unmatched',
              description: 'No FoodData Central match',
              confidence: 0,
              clearHold: true,
            ),
          );
        }
      }
      final key = db.ingredientMatchesFor('a').single.itemKey!;
      expect(db.ingredientMatchesFor('c').single.itemKey, key);
      expect(
        [
          for (final row in decisionReach(
            db,
            key,
            excluding: (recipeId: 'a', position: 0),
            fdcId: db.ingredientMatchesFor('a').single.fdcId,
          ))
            (row.recipeId, row.raw),
        ],
        unorderedEquals([('b', atk), ('c', reprint)]),
      );
    });

    test('readers of the print: a "tin" whose liquid the steps add (soupe '
        'au pistou 0029), "One recipe" (a sub-recipe), a range in words '
        'before the book\'s "ounds" (0125) read as the ATK '
        'lines', () async {
      // 0029's can line and its step 3, the beans added "and their liquid": the
      // whole can (canLiquidEatenIn reads the print's "can").
      const pistou =
          'Stir in pasta and simmer until slightly softened, about 5 minutes. Stir in haricots verts and simmer until bright green but still crunchy, 3 to 5 minutes. Stir in cannellini beans and their liquid, zucchini, and tomato and simmer until pasta and vegetables are tender, about 3 minutes. Season with salt and pepper to taste. Serve, topping individual portions with generous tablespoon pistou.';
      await _same(
        ['1 (15-ounce) can cannellini or navy beans'],
        ['1 x 425g tin cannellini or navy beans'],
        steps: [pistou],
        tolerance: 0.5,
      );
      // A sub-recipe by a number word (isReferenceIn reads "1 recipe").
      for (final raw in [
        '1 recipe double-crust pie dough',
        'One recipe double-crust pie dough',
      ]) {
        final (r, _) = await rows([parsed(raw)], const []);
        expect(
          (r.single.gramSource, r.single.hold),
          ('recipe', 'choose_recipe'),
          reason: raw,
        );
      }
      // The book's one "ounds" line (braised chicken with mustard and
      // herbs), its range reprinted in words: read as pounds (the
      // nutritionLines guard and _asPounds read the print).
      const ounds =
          '1½–2 ounds bone-in split chicken breasts, trimmed and each cut crosswise into 2 pieces of equal mass';
      await _same(
        [ounds, ounds],
        [
          ounds.replaceFirst('1½–2', '1½ to 2'),
          ounds.replaceFirst('1½–2', '1 1/2 to 2'),
        ],
      );
    });
  });
}
