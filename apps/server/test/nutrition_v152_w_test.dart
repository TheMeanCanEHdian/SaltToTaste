// Matcher v152, lane w (2026-12-17): five weights the fifth label check
// found. 1: a cut size in inches is no second count, so a counted onion,
// carrot or celery rib that prints its volume weighs it on the
// `volumeSiblings` record's cup (engine.dart `_pieceVolumeOnSibling`,
// `_inchSize`); 2: garlic grated or minced TO A PASTE keeps its count
// (`_toAPaste`); 3: a small shallot is ATK's tablespoon print, 10 g
// (grams.dart `_pieceWeights`, `_approximatePieces`); 4: a spoon of yeast
// weighs as its teaspoon and envelope lines do, never FNDDS 2710005's
// '1 tablespoon' 12 g (the set beside 'kosher salt'; nutritional yeast is
// `_notTheKeysFood`); 5: a large or small bell pepper by SR 170108's and
// 170427's own sizes (`_srSizePieces`). Each row is a real corpus line
// computed alone (with its recipe's steps) on the recorded fixtures, at the
// record, grams, bucket and basis the cache-only replay of the v152 library
// derives (0619|12's "red or green bell pepper" has no recorded search:
// 0654|3 and 0424 carry the large size). Every corpus read sits in a test body: each test skips without
// SALT_CORPUS_DIR.
// ignore_for_file: lines_longer_than_80_chars
import 'dart:io';

import 'package:salt_server/src/db/salt_database.dart';
import 'package:salt_server/src/nutrition/engine.dart';
import 'package:salt_shared/salt_shared.dart';
import 'package:test/test.dart';

import 'support/corpus.dart';
import 'support/fdc_fixtures.dart';

const _shallot = ' g each · approximate (ATK: 1 small shallot ≈ 1 tablespoon)';
const _onion = ' · USDA portion of "Onions, raw"';
const _carrot = ' · USDA portion of "Carrots, raw"';
const _celery = ' · USDA portion of "Celery, raw"';

/// (corpus file, position, raw, fdc id, grams, basis). A position of -1
/// finds the line in the recipe's subsections.
const List<(String, int, String, int, String, String?)> _rows = [
  // 1: the sibling's cup — SR 170000 onion 'cup, sliced' 115 g where the
  // line slices, else the median of its cups (160, 115: 137.5); SR 170393
  // carrot's median cup 122 g; SR 169988 celery 'cup chopped' 101 g.
  (
    '0456-daube-provencal.yaml',
    6,
    '2 medium onions, halved pole to pole and cut into ⅛-inch-thick slices (about 4 cups)',
    790646,
    // v153 (amounts): 550 → 460, "slices" now names 'cup, sliced' 4 × 115.
    '460.00',
    '4 cup$_onion',
  ),
  (
    '0456-daube-provencal.yaml',
    7,
    '4 large carrots, peeled and cut into 1-inch-thick rounds (about 2 cups)',
    2258586,
    '244.00',
    '2 cup$_carrot',
  ),
  (
    '0445-potatoes-lyonnaise.yaml',
    1,
    '1 large onion, halved pole to pole and sliced ¼ inch thick (about 3 cups)',
    790646,
    '345.00',
    '3 cup$_onion',
  ),
  (
    '0234-pan-seared-oven-roasted-pork-tenderloin.yaml',
    -1,
    '1 large onion, halved and sliced ½ inch thick (about 1½ cups)',
    790646,
    '172.50',
    '1 1/2 cup$_onion',
  ),
  (
    '0028-hearty-minestrone.yaml',
    6,
    '1 medium carrot, peeled and cut into ½-inch pieces (about ¾ cup)',
    2258586,
    '91.50',
    '3/4 cup$_carrot',
  ),
  (
    '0028-hearty-minestrone.yaml',
    7,
    '2 small onions, peeled and cut into ½-inch pieces (about 1½ cups)',
    790646,
    '206.25',
    '1 1/2 cup$_onion',
  ),
  (
    '0086-hungarian-beef-stew.yaml',
    8,
    '4 large carrots, peeled and cut into 1-inch-thick rounds (about 2 cups)',
    2258586,
    '244.00',
    '2 cup$_carrot',
  ),
  (
    '0098-chicken-pot-pie-with-savory-crumble-topping.yaml',
    4,
    '3 medium carrots, peeled and cut crosswise into ¼-inch-thick slices (about 1 cup)',
    2258586,
    '122.00',
    '1 cup$_carrot',
  ),
  (
    '0290-crab-towers-with-avocado-and-gazpacho-salsas.yaml',
    11,
    '1 small celery rib, cut into ⅛-inch pieces (about ½ cup)',
    2346405,
    '50.50',
    '1/2 cup$_celery',
  ),
  (
    '0406-hearty-tuscan-bean-stew.yaml',
    5,
    '2 medium celery ribs, cut into ½-inch pieces (about ¾ cup)',
    2346405,
    '75.75',
    '3/4 cup$_celery',
  ),
  (
    '0406-hearty-tuscan-bean-stew.yaml',
    6,
    '2 medium carrots, peeled and cut into ½-inch pieces (about 1 cup)',
    2258586,
    '122.00',
    '1 cup$_carrot',
  ),
  // 2: 3 g a clove (4.5 for "4-5"), not SR 169230's minced tsp 2.8 g.
  (
    '0234-pan-seared-oven-roasted-pork-tenderloin.yaml',
    -1,
    '10 garlic cloves, peeled and grated to a fine paste on a rasp grater (about 2 tablespoons)',
    1104647,
    '30.00',
    '10 × 3 g each',
  ),
  (
    '0400-really-good-garlic-bread.yaml',
    5,
    '4-5 garlic cloves, minced to paste (1 tablespoon)',
    1104647,
    '13.50',
    '4-5 × 3 g each',
  ),
  // 3: 10 g a small shallot.
  (
    '0287-easy-salmon-cakes.yaml',
    5,
    '1 small shallot, minced',
    170499,
    '10.00',
    '1 × 10$_shallot',
  ),
  (
    '0581-grilled-stuffed-flank-steak.yaml',
    2,
    '1 small shallot, minced',
    170499,
    '10.00',
    '1 × 10$_shallot',
  ),
  (
    '1073-wheat-berry-salad-with-radicchio-dried-cherries-and-pecans.yaml',
    2,
    '1 small shallot, minced',
    170499,
    '10.00',
    '1 × 10$_shallot',
  ),
  (
    '0627-grilled-glazed-bone-in-chicken-breasts.yaml',
    -1,
    '1 small shallot, minced',
    170499,
    '10.00',
    '1 × 10$_shallot',
  ),
  (
    '0265-poached-fish-fillets-with-crispy-artichokes-and-sherry-tomato-vinaigrette.yaml',
    8,
    '½ small shallot, peeled',
    170499,
    '5.00',
    '1/2 × 10$_shallot',
  ),
  // 4: 0.64 g/mL, as 1 teaspoon is 3.15 g: 14.79 mL × 0.64 = 9.46.
  (
    '0801-cinnamon-swirl-bread.yaml',
    4,
    '1 tablespoon instant or rapid-rise yeast',
    2710005,
    '9.46',
    '1 tablespoon ≈ 15 mL',
  ),
  (
    '1152-kanelbullar-swedish-cinnamon-buns.yaml',
    4,
    '1 tablespoon instant or rapid-rise yeast',
    2710005,
    '9.46',
    '1 tablespoon ≈ 15 mL',
  ),
  (
    '0808-best-whole-wheat-sandwich-bread.yaml',
    8,
    '2 tablespoons instant or rapid-rise yeast',
    2710005,
    '18.93',
    '2 tablespoon ≈ 30 mL',
  ),
  // 5: large 164 g, small 74 g (SR 170108, 170427).
  (
    '0654-grilled-shrimp-and-vegetable-kebabs.yaml',
    3,
    '3 large red or yellow bell peppers, stemmed, seeded, and cut into ¾-inch-wide by 3-inch-long strips',
    2258589,
    '492.00',
    '3 × 164 g each',
  ),
  (
    '0424-pork-chops-with-vinegar-and-sweet-peppers.yaml',
    5,
    '1 large red bell pepper, stemmed, seeded, and cut into ¼-inch-wide strips (about 1½ cups)',
    2258590,
    '164.00',
    '1 × 164 g each',
  ),
  (
    '0424-pork-chops-with-vinegar-and-sweet-peppers.yaml',
    6,
    '1 large yellow bell pepper, stemmed, seeded, and cut into ¼-inch-wide strips (about 1½ cups)',
    2258589,
    '164.00',
    '1 × 164 g each',
  ),
  (
    '0484-grilled-chicken-fajitas.yaml',
    10,
    '2 large bell peppers, quartered, stemmed, and seeded',
    2258588,
    '328.00',
    '2 × 164 g each',
  ),
  (
    '0485-steak-fajitas.yaml',
    4,
    '2 large bell peppers, quartered, stemmed, and seeded',
    2258588,
    '328.00',
    '2 × 164 g each',
  ),
  (
    '0620-grilled-lamb-kebabs.yaml',
    2,
    '1 large bell pepper, stemmed, seeded, and cut into 1-inch pieces',
    2258588,
    '164.00',
    '1 × 164 g each',
  ),
  (
    '0290-crab-towers-with-avocado-and-gazpacho-salsas.yaml',
    8,
    '1 small yellow bell pepper, cored, seeded, and cut into ⅛-inch pieces (about ½ cup)',
    2258589,
    '74.00',
    '1 × 74 g each',
  ),
  (
    '0528-stir-fried-chicken-with-bok-choy-and-crispy-noodle-cake.yaml',
    21,
    '1 small red bell pepper, stemmed, seeded, and cut into ¼-inch strips',
    2258590,
    '74.00',
    '1 × 74 g each',
  ),
  (
    '0531-stir-fried-beef-and-broccoli-with-oyster-sauce.yaml',
    13,
    '1 small red bell pepper, stemmed, seeded, and cut into ½-inch pieces',
    2258590,
    '74.00',
    '1 × 74 g each',
  ),
  (
    '0712-red-beans-and-rice.yaml',
    4,
    '1 small green bell pepper, stemmed, seeded and chopped fine',
    2258588,
    '74.00',
    '1 × 74 g each',
  ),
  (
    '0101-arroz-con-pollo-latin-style-chicken-and-rice.yaml',
    7,
    '1 small green pepper, stemmed, seeded, and chopped fine',
    2258588,
    '74.00',
    '1 × 74 g each',
  ),
  // Step 2 discards 1 of the 4 halves: ¾ × 2 × 164 (the library's basis
  // names step 2; a line alone cannot).
  (
    '0103-cuban-style-black-beans-and-rice.yaml',
    4,
    '2 large green bell peppers, stemmed, seeded, and halved',
    2258588,
    '246.00',
    null,
  ),
];

/// The neighbours each rule must not reach, at their v151 rows.
const List<(String, int, String, int, String, String?)> _kept = [
  // 1: a true second count keeps its pieces; "sliced thin" its cup.
  (
    '0491-spicy-mexican-shredded-pork-tostadas.yaml',
    2,
    '5 medium garlic cloves, 3 peeled and smashed and 2 minced or pressed through a garlic press (about 2 teaspoons)',
    1104647,
    '15.00',
    null,
  ),
  (
    '0544-stir-fried-shrimp-with-snow-peas-and-red-bell-pepper-in-hot-and-sour-sauce.yaml',
    3,
    '2 medium garlic cloves, 1 minced or pressed through a garlic press (about 1 teaspoon), 1 sliced thin',
    1104647,
    '6.00',
    null,
  ),
  (
    '0103-cuban-style-black-beans-and-rice.yaml',
    6,
    '1 head garlic, 5 medium cloves minced or pressed through a garlic press (about 5 teaspoons), remaining head halved at equator with skin left intact',
    1104647,
    '50.00',
    null,
  ),
  (
    '0461-simplified-cassoulet-with-pork-and-kielbasa.yaml',
    5,
    '1 medium head garlic, outer papery skin removed and top ½ inch sliced off, plus 2 medium garlic cloves, minced or pressed through a garlic press (about 2 teaspoons)',
    1104647,
    '50.00',
    null,
  ),
  (
    '0083-old-fashioned-pot-roast.yaml',
    3,
    '2 medium onions, halved and sliced thin (about 2 cups)',
    790646,
    '230.00',
    '2 cup$_onion',
  ),
  // 2: minced, not to a paste, keeps the minced teaspoon; a paste with no
  // volume keeps its count.
  (
    '0004-pressure-cooker-chicken-noodle-soup.yaml',
    2,
    '3 garlic cloves, minced (about 1 teaspoon)',
    1104647,
    '2.80',
    null,
  ),
  (
    '1131-garlicky-broiled-shrimp.yaml',
    4,
    '6 garlic cloves, minced to paste',
    1104647,
    '18.00',
    null,
  ),
  // 3: a printed spoon keeps 170499's tablespoon; an unsized shallot 30 g.
  (
    '0040-arugula-salad-with-figs-prosciutto-walnuts-and-parmesan.yaml',
    5,
    '1 small shallot, minced (about 1 tablespoon)',
    170499,
    '10.00',
    null,
  ),
  (
    '0365-potato-gnocchi-with-browned-butter-and-sage-sauce.yaml',
    5,
    '1 small shallot, minced (about 2 tablespoons)',
    170499,
    '20.00',
    null,
  ),
  (
    '0121-crispy-skinned-chicken-breasts-with-vinegar-pepper-pan-sauce.yaml',
    3,
    '1 shallot, minced',
    170499,
    '30.00',
    null,
  ),
  // 4: nutritional yeast is another food: 2710005's tablespoon 12 g.
  (
    '1096-skillet-roasted-broccoli.yaml',
    -1,
    '1 tablespoon nutritional yeast',
    2710005,
    '12.00',
    null,
  ),
  (
    '0380-rosemary-focaccia.yaml',
    5,
    '1 teaspoon instant or rapid-rise yeast',
    2710005,
    '3.15',
    null,
  ),
  (
    '0394-pepperoni-pan-pizza.yaml',
    4,
    '1 envelope instant yeast',
    2710005,
    '7.10',
    null,
  ),
  // 5: an unsized pepper stays medium.
  (
    '0012-quinoa-and-vegetable-stew.yaml',
    2,
    '1 red bell pepper, stemmed, seeded, and cut into ½-inch pieces',
    2258590,
    '119.00',
    '1 × 119 g each',
  ),
];

void main() {
  SaltDatabase tempDb() {
    final dir = Directory.systemTemp.createTempSync('salt-v152w');
    addTearDown(() => dir.deleteSync(recursive: true));
    final db = SaltDatabase.open('${dir.path}/salt.db');
    addTearDown(db.dispose);
    return db;
  }

  Future<void> expectRows(
    List<(String, int, String, int, String, String?)> rows,
  ) async {
    for (final (file, position, raw, fdcId, grams, basis) in rows) {
      final host = loadCorpusRecipe(file);
      final line = position >= 0
          ? nutritionLines(host)[position]
          : [
              for (final s in host.subsections)
                for (final g in s.ingredients ?? const <IngredientGroup>[])
                  ...g.items,
            ].firstWhere((l) => l.raw == raw);
      expect(line.raw, raw, reason: file);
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
        steps: position >= 0 ? host.steps : const [],
      );
      db.upsertRecipe(recipe, sourceSlug: 'src', contentHash: 'hr');
      await matchAndCompute(db, FixtureProvider(), recipe);
      final row = db.ingredientMatchesFor('r').single;
      expect(row.fdcId, fdcId, reason: '$file: $raw');
      expect(row.grams?.toStringAsFixed(2), grams, reason: raw);
      expect(row.status, 'auto', reason: raw);
      if (basis != null) {
        expect(
          gramBasisFor(db, line, row),
          basis,
          reason: raw,
        );
      }
    }
  }

  test('each item lands its corpus lines on the record, grams and basis the '
      'replay derives', () async {
    await expectRows(_rows);
  }, skip: skipIfNoCorpus);

  test('the neighbours keep their rows', () async {
    await expectRows(_kept);
  }, skip: skipIfNoCorpus);

  // v153 gate (fix round S3): the size key is read from the item's own
  // words, never the prep's. No ATK shallot or cucumber line prints a size
  // in its prep alone (a scan of every library line), so the prep-side
  // print is STATED SYNTHESIZED from ATK's "1 large shallot, minced"
  // (0063|10); the other two lines are ATK's own (0287|5, 0063|10).
  test('a size in the prep sizes no piece: "1 large shallot, cut into small '
      'dice" is no small shallot (no corpus read)', () async {
    Future<double?> grams(String raw) async {
      final p = parseIngredientLine(raw);
      final db = tempDb()
        ..upsertSource(slug: 'src', name: 'Test', type: 'book');
      final recipe = Recipe(
        id: 'r',
        title: 'r',
        slug: 'r',
        source: const RecipeSource(name: 'Test', type: 'book'),
        ingredients: [
          IngredientGroup(
            items: [
              IngredientLine(
                raw: raw,
                amounts: p.amounts,
                item: p.item,
                prep: p.prep,
              ),
            ],
          ),
        ],
      );
      db.upsertRecipe(recipe, sourceSlug: 'src', contentHash: 'hr');
      await matchAndCompute(db, FixtureProvider(), recipe);
      return db.ingredientMatchesFor('r').single.grams;
    }

    expect(await grams('1 small shallot, minced'), 10);
    expect(await grams('1 large shallot, minced'), 30);
    expect(await grams('1 large shallot, cut into small dice'), 30);
  });
}
