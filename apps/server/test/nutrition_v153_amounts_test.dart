// Matcher v153, lane amounts: where an existing rule of amounts and use
// stopped one step short (engine.dart, grams.dart). Each case quotes the
// real lines (and step sentences) of a test recipe — never a whole recipe —
// computed on the recorded fixtures; each has a neighbour that must not
// move. No corpus read: the file runs without SALT_CORPUS_DIR.
// ignore_for_file: lines_longer_than_80_chars
import 'dart:io';

import 'package:salt_server/src/db/salt_database.dart';
import 'package:salt_server/src/handlers/nutrition_handlers.dart';
import 'package:salt_server/src/nutrition/engine.dart';
import 'package:salt_server/src/nutrition/grams.dart';
import 'package:salt_server/src/nutrition/matcher.dart';
import 'package:salt_shared/salt_shared.dart';
import 'package:test/test.dart';

import 'support/fdc_fixtures.dart';

final _fx = FixtureProvider();

/// The item a source stores where the parser reads another; the ChefSteps
/// fat stores no amount ("0 as needed").
const _items = {
  '0 as needed Oil for frying, we use canola': 'Oil for frying',
  '1 each Vanilla bean, split lengthwise and scraped, pod and seeds reserved separately (see “Before we begin” note)':
      'Vanilla bean',
  '100 g neutral oil for frying, e.g., avocado, peanut, or canola':
      'neutral oil for frying, e.g., avocado, peanut, or canola',
};

IngredientLine _line(String raw) {
  final p = parseIngredientLine(raw);
  return IngredientLine(
    raw: raw,
    amounts: raw.startsWith('0 as needed') ? const [] : p.amounts,
    item: _items[raw] ?? p.item,
    prep: p.prep,
  );
}

/// [groups] (heading → lines) and [steps] computed alone.
Future<(SaltDatabase, Recipe)> _computed(
  Map<String?, List<String>> groups,
  List<String> steps,
) async {
  final dir = Directory.systemTemp.createTempSync('salt-v153a');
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
      for (final MapEntry(key: group, value: raws) in groups.entries)
        IngredientGroup(group: group, items: raws.map(_line).toList()),
    ],
    steps: [
      for (final (i, text) in steps.indexed)
        RecipeStep(number: i + 1, text: text),
    ],
  );
  db.upsertRecipe(recipe, sourceSlug: 'src', contentHash: 'hr');
  await matchAndCompute(db, _fx, recipe);
  return (db, recipe);
}

/// Each row's (grams %.2f, gram source, hold), in line order.
List<(String?, String?, String?)> _rows(SaltDatabase db) => [
  for (final r in db.ingredientMatchesFor('r'))
    (r.grams?.toStringAsFixed(2), r.gramSource, r.hold),
];

(String, String, String?) _w(String g) => (g, 'weight', null);

void main() {
  test('frying oil with no amount (ChefSteps doughnuts): the fried mix '
      'absorbs 14.15 % of its raw weight, (55 + 55 + 530 + 150 + 940 + 170) '
      '× 0.1415 = 268.85 g; the dough oil beside the one line labelled "for '
      'frying" counts whole, 55 g', () async {
    final (db, _) = await _computed(
      {
        null: [
          '55 gram Butter',
          '55 gram Vegetable oil',
          '530 gram Milk, whole',
          '150 gram Egg(s), whole, beaten',
          '940 gram Bread flour',
          '170 gram Sugar, granulated',
          '0 as needed Oil for frying, we use canola',
        ],
      },
      [
        'Melt the butter in a small saucepan over medium-low heat. Whisk in the vegetable oil and the milk, followed by the egg.',
        'In a large pot over medium heat, bring at least 2 inches of fry oil  to 350 °F.',
        'Working one at a time until you get the hang of it, place a doughnut in the fryer and fry it for 15 seconds, then flip with a spider strainer and cook until the bottom has a dark, amber color, about 80 seconds.',
      ],
    );
    expect(_rows(db), [
      for (final g in ['55', '55', '530', '150', '940', '170']) _w('$g.00'),
      ('268.85', 'discarded', null),
    ]);
  });

  // v153 gate (fix round S9): "for pan frying" with a SPACE is the frying
  // label "for pan-frying" is ([_labelledFrying]).
  test('0357 (spaghetti and meatballs): "Vegetable oil, for pan-frying" and '
      'its reprint "for pan frying" (STATED SYNTHESIZED: the label printed '
      "with a space) are one frying oil — the browned meatballs' uptake, "
      '10.02 g', () async {
    const meatballs = [
      '2 slices high-quality white sandwich bread, crusts removed and bread torn into small pieces',
      '½ cup buttermilk',
      '¾ pound 85 percent lean ground beef',
      '¼ pound ground pork',
      '¼ cup grated Parmesan cheese',
      '2 tablespoons minced fresh parsley leaves',
      '1 large egg yolk',
      '1 medium garlic clove, minced or pressed through a garlic press (about 1 teaspoon)',
      '¾ teaspoon table salt',
      '⅛ teaspoon ground black pepper',
    ];
    const steps = [
      'Mash the bread and buttermilk to a smooth paste in a large bowl. Let stand for 10 minutes.',
      'Add the beef, pork, cheese, parsley, egg yolk, garlic, salt, and pepper to the mashed bread; stir gently until uniform. Gently form into 1½-inch round meatballs (about 14 meatballs). (When forming the meatballs use a light touch; if you compact the meatballs too much, they can become dense and hard.)',
      'Pour the vegetable oil into a 12-inch skillet until it measures a depth of ¼ inch. Heat over medium-high heat until shimmering. Add the meatballs in a single layer and cook until nicely browned on all sides, about 10 minutes. Transfer the meatballs to a paper towel–lined plate and discard the oil left in the skillet.',
    ];
    for (final oil in [
      'Vegetable oil, for pan-frying',
      'Vegetable oil, for pan frying',
    ]) {
      final (db, _) = await _computed({
        'MEATBALLS': [...meatballs, oil],
      }, steps);
      expect(_rows(db).last, ('10.02', 'discarded', null), reason: oil);
    }
  });

  test('an oil heading its own group (Saffitz\'s "FRYING AND ASSEMBLY") '
      'fries the group before it: (293 + 45 + 100 + 57 + 180) × 0.1415 = '
      '95.51 g; the dough keeps its printed metric grams', () async {
    final (db, _) = await _computed(
      {
        'DONUT DOUGH': [
          '2⅓ cups cake flour (10.3 oz / 293g)',
          '3 large egg yolks (1.6 oz / 45g), at room temperature',
          '½ cup sugar (3.5 oz / 100g)',
          '4 tablespoons unsalted butter (2 oz / 57g), melted and cooled',
          '¾ cup sour cream (6.3 oz / 180g), at room temperature',
        ],
        'FRYING AND ASSEMBLY': [
          '6 cups neutral oil (2.9 lb / 1.3kg), such as peanut, for frying',
        ],
      },
      [
        'In a large bowl, whisk the egg yolks and sugar until combined (it will be very thick at first), then whisk vigorously until the mixture is pale and light, about 2 minutes. Whisking constantly, slowly stream in the melted butter and continue to whisk until the mixture is satiny and smooth. Add about half of the dry ingredients and whisk just until the last trace of flour disappears, then add the sour cream and vanilla and whisk until the mixture is smooth.',
        'Clip a deep-fry thermometer to the side of a medium Dutch oven or large heavy-bottomed saucepan and pour in the oil until it reaches between one-third and halfway up the sides, but no higher (if you have any remaining oil, save it for another use). Heat the oil over medium-high heat until it reaches 325°F.',
        'When the oil is at 350°F, slide a thin metal spatula underneath a square of parchment paper and lift and lower the ring of dough carefully into the oil, parchment and all.',
        'Fry the donuts until the side that’s submerged in the oil is deep golden brown, about 2 minutes, then turn gently with a spider and fry until the second side is deep golden brown, another 2 minutes or so.',
      ],
    );
    expect(_rows(db), [
      for (final g in ['293', '45', '100', '57', '180']) _w('$g.00'),
      ('95.51', 'discarded', null),
    ]);
  });

  test('a pod taken out "from milk mixture" and reserved leaves the milk '
      'counted (ChefSteps pastry cream); the cream and the pod do not '
      'move', () async {
    final (db, _) = await _computed(
      {
        null: [
          '380 gram Whole milk',
          '135 gram Heavy cream',
          '1 each Vanilla bean, split lengthwise and scraped, pod and seeds reserved separately (see “Before we begin” note)',
        ],
      },
      [
        'Combine milk and cream in a 2-quart saucepan. Add sugar mixture and reserved vanilla bean pod to saucepan and whisk to combine.',
        'Remove vanilla bean pod from milk mixture; discard or rinse and reserve for another use. Return milk mixture to stovetop and bring back to a boil over medium heat.',
      ],
    );
    expect(_rows(db), [
      _w('380.00'),
      _w('135.00'),
      ('0.00', 'unmeasured', null),
    ]);
  });

  test('a step\'s "Add 45g salt to the boiling water" is the line "45 g '
      'salt", held as the drained pot\'s; the dressing\'s "5 g kosher salt" '
      'counts (Lagerstrom pasta salad)', () async {
    final (db, _) = await _computed(
      {
        'Pasta Salad': ['2000 g water', '45 g salt, (for pasta water)'],
        'Italian Dressing': ['5 g kosher salt'],
      },
      [
        'To make the dressing, add red wine vinegar, white distilled vinegar, rinsed chopped red onion, garlic clove, chopped red bell pepper, grainy mustard, sugar, salt, and oregano, basil, black pepper, and chile flake to a tall, narrow container.',
        'Add 45g salt to the boiling water. Add rotini, stir and boil for 11 to 12 minutes, or about 20% longer than the box instructions, until fully tender with no chalky center.',
        'Drain the pasta without rinsing.',
      ],
    );
    expect(_rows(db), [
      (null, null, null),
      (null, null, 'discarded_medium'),
      _w('5.00'),
    ]);
  });

  test('a gram weight is one key however printed: the line "45 gram salt" '
      'is the step\'s "45g" (v153 gate, mut_engine; STATED: the Lagerstrom '
      'line reprinted from the amount side in ChefSteps\' "gram")', () async {
    final (db, _) = await _computed(
      {
        'Pasta Salad': ['2000 g water', '45 gram salt, (for pasta water)'],
      },
      [
        'Add 45g salt to the boiling water. Add rotini, stir and boil for 11 to 12 minutes, or about 20% longer than the box instructions, until fully tender with no chalky center.',
        'Drain the pasta without rinsing.',
      ],
    );
    expect(_rows(db)[1], (null, null, 'discarded_medium'));
  });

  test('a printed weight in grams: of "(8 oz / 228g)" the metric one '
      '(Saffitz), ChefSteps\' "[g 70]"; ATK\'s "(7 ounces)" stays 198.45 '
      'g', () async {
    final (db, _) = await _computed({
      null: [
        '1¾ cups all-purpose flour (8 oz / 228g)',
        '3 fluid ounce Coffee, freshly brewed, [g 70]',
        '1 cup (7 ounces) sugar',
      ],
    }, []);
    expect(_rows(db), [_w('228.00'), _w('70.00'), _w('198.45')]);
  });

  test('"slices" and "sliced" name one portion, on the line and on the '
      "record: 0456's onions read SR 170000's 'cup, sliced' 115 g, pears "
      "SR 169118's 'cup, slices' 140 g — never the median of the cups", () async {
    final (db, _) = await _computed({
      null: [
        '2 medium onions, halved pole to pole and cut into ⅛-inch-thick slices (about 4 cups)',
      ],
    }, const []);
    expect(_rows(db).single.$1, '460.00');
    // STATED SYNTHESIZED: no test recipe prints a cup of pear slices.
    final pears = _line('2 cups pears, cut into ½-inch slices');
    final sized = resolveGrams(
      amounts: pears.amounts,
      food: await _fx.food(169118),
      normalizedItem: normalizeItem(pears.item!),
      raw: pears.raw,
    );
    expect(sized?.grams, 280);
  });

  test('a coat is held while the largest meat line is doubted — never '
      "sized on the dressing's 15 g anchovy; confirmed, the chicken sizes "
      'it (Lagerstrom Caesar)', () async {
    final (db, r) = await _computed(
      {
        'CHICKEN CUTLETS:': [
          '680 g chicken breast filets, 2 filets, 6 oz each',
          '250 g all-purpose flour',
          '4 large eggs',
          '150 g panko breadcrumbs',
          '150 g parmesan cheese, grated',
          '100 g neutral oil for frying, e.g., avocado, peanut, or canola',
        ],
        'QUICK CAESAR DRESSING:': ['15 g anchovy paste'],
      },
      [
        'Set up a breading station with three shallow plates or trays: one for the flour, one for the whisked eggs, and one for the breadcrumb mixture.',
        'On the first plate, spread out the flour',
        'Whisk the 4 eggs until smooth, then put on the second plate/tray',
        'Mix together panko, parmesan, 3g salt and black pepper and spread out on third tray/plate.',
        'Dredge each chicken cutlet in the flour, pressing firmly to ensure it adheres, then shake off any excess.',
        'Dip the floured cutlet into the egg mixture, ensuring it is fully coated, then let any excess egg drip off.',
        'Press the cutlet into the breadcrumb mixture, ensuring it is completely coated with the crumbs and cheese. Press down to adhere the mixture well.',
        'Heat 100g (1/2 cup) of neutral oil in a large non-stick pan over medium heat. Once the oil reaches 350°F (175°C), carefully place two breaded cutlets into the pan. Fry for about 2 ½ minutes per side until golden brown, moving them slightly to ensure even cooking.',
      ],
    );
    final chicken = db.ingredientMatchesFor('r').first;
    expect((chicken.fdcId, chicken.status), (2646170, 'auto'));
    expect(chicken.confidence, lessThan(0.5));
    const held = (null, null, 'coating');
    expect(_rows(db), [
      _w('680.00'),
      held,
      held,
      (null, null, null),
      held,
      ('0.00', 'discarded', null),
      _w('15.00'),
    ]);
    await applyMatchOverride(db, _fx, r, 0, {
      'raw': nutritionLines(r)[0].raw,
      'fdc_id': 2646170,
    });
    expect(_rows(db), [
      _w('680.00'),
      ('49.18', 'discarded', null),
      ('45.71', 'discarded', null),
      (null, null, null),
      ('29.51', 'discarded', null),
      ('45.42', 'discarded', null),
      _w('15.00'),
    ]);
  });
}
