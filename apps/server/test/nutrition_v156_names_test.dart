// Matcher v156, the name batch (2026-12-28): eight rules, each written at its
// function; here, for each, a line it reads and a line it must leave alone.
//   1. `_printsAmountOf`: a line that prints no amount owns no step's amount.
//   2. [isSeasoningToTaste]: seasoning by pattern, not by a list.
//   3. [normalizeItem]: "crushed red pepper" is the flakes.
//   4. [coreItemOf]: more words that only describe leave the core.
//   5. [coreItemOf] (`choice`): a counted line reads the first food of its
//      choice when a table knows it.
//   6. [tableKeyIn]: a line in doubt reads the table key inside its name (of
//      a choice, inside its first food).
//   7. [agreeOnEnergy] (`silent`): a record whose figures hold no energy has
//      no voice, for a line in doubt only.
//   8. `_packsLikeKosher`: flaky salt packs like flaky sea salt.
// Lines, quoted as printed: NYT Cooking recipes by title, the ATK corpus by
// number, one line each of Dessert Person and ChefSteps. Answers: the recorded
// fixtures. Loads without SALT_CORPUS_DIR.
import 'dart:io';

import 'package:salt_server/src/db/salt_database.dart';
import 'package:salt_server/src/nutrition/engine.dart';
import 'package:salt_server/src/nutrition/matcher.dart';
import 'package:salt_shared/salt_shared.dart';
import 'package:test/test.dart';

import 'support/fdc_fixtures.dart';

void main() {
  SaltDatabase tempDb() {
    final dir = Directory.systemTemp.createTempSync('salt-v156');
    addTearDown(() => dir.deleteSync(recursive: true));
    final db = SaltDatabase.open('${dir.path}/salt.db');
    addTearDown(db.dispose);
    return db;
  }

  IngredientLine lineOf(String raw) {
    final parsed = parseIngredientLine(raw);
    return IngredientLine(
      raw: raw,
      item: parsed.item,
      prep: parsed.prep,
      amounts: parsed.amounts,
    );
  }

  Recipe recipeOf(List<IngredientGroup> groups, List<String> steps) => Recipe(
    id: 'r',
    title: 'r',
    slug: 'r',
    source: const RecipeSource(name: 'Test', type: 'book'),
    ingredients: groups,
    steps: [
      for (final (i, text) in steps.indexed)
        RecipeStep(number: i + 1, text: text),
    ],
  );

  /// [raw]'s row as the compute writes it for a recipe of that one line:
  /// (record, confidence, grams).
  Future<(int?, String, String?)> rowOf(String raw) async {
    final db = tempDb();
    final recipe = recipeOf([
      IngredientGroup(items: [lineOf(raw)]),
    ], const []);
    db
      ..upsertSource(slug: 'src', name: 'Test', type: 'book')
      ..upsertRecipe(recipe, sourceSlug: 'src', contentHash: 'hr');
    await matchAndCompute(db, FixtureProvider(), recipe);
    final row = db.ingredientMatchesFor('r').single;
    return (
      row.fdcId,
      row.confidence.toStringAsFixed(3),
      row.grams?.toStringAsFixed(2),
    );
  }

  /// Each (line, its row).
  Future<void> expectRows(
    List<(String, (int?, String, String?))> rows,
  ) async {
    for (final (raw, want) in rows) {
      expect(await rowOf(raw), want, reason: raw);
    }
  }

  String nameOf(String raw) => normalizeItem(lineItemOf(lineOf(raw)));

  String? coreOf(String raw, {bool choice = false}) {
    final line = lineOf(raw);
    return coreItemOf(lineItemOf(line), raw: line.raw, choice: choice);
  }

  group('1: an amount printed in a step', () {
    // Braised Butter Beans with Broccolini: no step carries either group, and
    // the first salt line reads the step's salt.
    const soak =
        'Soak dried beans in 2 quarts of cold water mixed with 1 tablespoon '
        'salt; leave at room temperature to soak overnight.';
    List<String> saltsOf(String broccoliniSalt) {
      final recipe = recipeOf(
        [
          IngredientGroup(
            group: 'For the Butter Beans',
            items: [
              lineOf('2 cups dried butter beans, see Tip'),
              lineOf('Kosher salt, such as Diamond Crystal'),
            ],
          ),
          IngredientGroup(
            group: 'For the Broccolini',
            items: [lineOf(broccoliniSalt)],
          ),
        ],
        const [soak],
      );
      String readOf(IngredientLine line) =>
          '${measuredStepSalt(recipe, line, normalizeItem(lineItemOf(line)))} '
          '${[for (final p in stepAmountsOf(recipe, line)) p.amount]}';
      return nutritionLines(recipe).skip(1).map(readOf).toList();
    }

    test('is never owned by "Salt to taste", which prints none (it threw)', () {
      expect(saltsOf('Salt to taste'), [
        'true [1 tablespoon]',
        'false []',
      ]);
    });

    test('is still owned by a line that prints exactly that amount', () {
      // The line of Sauerkraut and Caraway Pork Belly Rolls, in the place of
      // "Salt to taste" (a synthesized negative path).
      expect(saltsOf('1 tablespoon kosher salt'), [
        'false []',
        'false []',
      ]);
    });
  });

  group('2: seasoning to taste', () {
    test('is any salt or pepper under any quality words', () {
      for (final (raw, salt) in [
        // 0288, 0556 and 0282.
        ('Table salt and ground white pepper', 'table salt'),
        ('Salt and coarsely ground white pepper', 'salt'),
        ('Ground white pepper', null),
        // Olive Oil-Poached Tuna with Garlic Aioli; Mojo Shrimp with Couscous
        // and Fried Capers; Spiced Chickpea and Lentil Salad.
        ('Flaky salt and freshly ground black pepper', 'flaky salt'),
        ('Fine sea salt or kosher salt', 'sea salt'),
        ('Sea salt and black pepper', 'sea salt'),
      ]) {
        expect(isSeasoningToTaste(nameOf(raw)), isTrue, reason: raw);
        expect(seasoningSaltOf(nameOf(raw)), salt, reason: raw);
      }
    });

    test('is never another spice beside the salt', () {
      for (final raw in [
        // 0013; Chickpea Salad with Cucumber and Roast Lemon Salsa.
        'Table salt and cayenne pepper',
        '¼ teaspoon celery salt (or fine sea salt)',
      ]) {
        expect(isSeasoningToTaste(nameOf(raw)), isFalse, reason: raw);
      }
    });
  });

  group('3: "crushed red pepper"', () {
    test('is the flakes, not a bell pepper', () async {
      // Glazed Pork Tenderloin with Gingery Carrots.
      expect(nameOf('½ teaspoon crushed red pepper'), 'red pepper flakes');
      await expectRows([
        ('½ teaspoon crushed red pepper', (170932, '1.000', '0.90')),
      ]);
    });

    test('reads the words whatever stands before them, but for another food '
        'of a choice', () {
      // 1082 prints the flakes itself.
      expect(
        nameOf('¼ teaspoon crushed red pepper flakes'),
        'red pepper flakes',
      );
      // Creamy Tomato Hummus Soup: after another food of a choice.
      expect(
        nameOf(
          '1 teaspoon Aleppo pepper or crushed red pepper, plus more for '
          'serving',
        ),
        'aleppo pepper or red pepper',
      );
      // Meatballs with Lentils and Greens, typed with no stored item: the
      // parser leaves "of" in it. A person's pick follows the item key, so
      // the pinch and the measured line must share one.
      expect(nameOf('Pinch of crushed red pepper'), 'red pepper flakes');
      expect(
        lineKeyOf(lineOf('Pinch of crushed red pepper')),
        lineKeyOf(lineOf('½ teaspoon crushed red pepper')),
      );
      // Lazy Sugo, typed alike; a typed food's name.
      expect(nameOf('1 large pinch crushed red pepper'), 'red pepper flakes');
      expect(
        nameOf('McCormick Crushed Red Pepper'),
        'mccormick red pepper flakes',
      );
    });
  });

  group('4: words that only describe', () {
    test('leave the core: the line counts its food', () async {
      await expectRows([
        // Charred Shrimp with Shimi Sauce; Steakhouse Shrimp Cocktail.
        (
          '1 pound peeled and deveined jumbo shrimp, tails on or off',
          (175179, '0.953', '453.59'),
        ),
        (
          '2 pounds peeled, deveined jumbo shrimp, tails on',
          (175179, '0.953', '907.18'),
        ),
        // Crispy Beans and Juicy Tomatoes over Tahini Yogurt; Matar Tofu;
        // Chickpea Salad with Grated Tomato Dressing; Sticky Toffee Carrot
        // Cake.
        (
          '3 tablespoons well-stirred tahini, plus more as desired',
          (2707587, '0.990', '45.00'),
        ),
        (
          '2 tablespoons neutral-flavored oil (such as avocado or canola oil)',
          (748278, '0.950', '27.21'),
        ),
        ('1 large (8-ounce) heirloom tomato', (1999634, '0.920', '226.80')),
        (
          '½ teaspoon flaky sea salt, plus more for garnish',
          (173468, '1.000', '1.77'),
        ),
      ]);
      // The table key 'shrimp' would count the shrimp lines without the core.
      // The last: Grilled Shrimp Ceviche with Corn and Coconut.
      for (final raw in [
        '1 pound peeled and deveined jumbo shrimp, tails on or off',
        '2 pounds peeled, deveined jumbo shrimp, tails on',
        '1 pound peeled, deveined extra-large shrimp',
      ]) {
        expect(coreOf(raw), 'shrimp', reason: raw);
      }
      // A comma after a word that only describes: the item whole, as the
      // recipe file stores it.
      expect(
        coreItemOf(
          'peeled, deveined jumbo shrimp',
          raw: '2 pounds peeled, deveined jumbo shrimp, tails on',
        ),
        'shrimp',
      );
    });

    test('are never "hard-shelled" or "short-grain": the clams stay in '
        'doubt, the rice keeps its own answer', () async {
      // Stuffies (New England-Style Stuffed Clams); 0104.
      const clams =
          '10 pounds large hard-shelled clams (12 to 16 large quahogs or 24 '
          'to 36 cherrystones), see Tip';
      const rice = '1¾ cups short-grain brown rice';
      expect(coreOf(clams), isNull);
      expect(coreOf(rice), isNull);
      await expectRows([
        (clams, (2706338, '0.377', '4535.92')),
        (rice, (2512380, '0.708', '351.92')),
      ]);
    });
  });

  group('5: a choice of foods', () {
    test('reads its first food when a table knows it', () async {
      await expectRows([
        // 1088, 0240, 1186 and 0407.
        (
          '12 ounces cherry or grape tomatoes, halved',
          (170457, '0.847', '340.19'),
        ),
        (
          '1 ounce Parmesan or Pecorino Romano cheese, grated (½ cup), divided',
          (170848, '1.000', '28.35'),
        ),
        (
          '1 pound cremini or white mushrooms, trimmed and sliced ¼ inch thick',
          (168434, '1.000', '439.98'),
        ),
        (
          '8 ounces whole-milk or part-skim mozzarella cheese, shredded (about '
              '2 cups)',
          (170846, '1.000', '226.80'),
        ),
      ]);
    });

    test("keeps its own answer where the first food is not the line's, no "
        'table knows it, or the line is in doubt', () async {
      // An animal lends its kind: never a whole chicken.
      expect(
        coreOf('1 cup chicken or vegetable broth', choice: true),
        'chicken broth',
      );
      // 0071: vermouth is a stand-in, never read for the wine.
      expect(
        coreOf('¼ cup dry vermouth or dry white wine', choice: true),
        isNull,
      );
      await expectRows([
        // Ravioli with Roasted Red Pepper Sauce; 0071; Burrito Bowls.
        ('1 cup chicken or vegetable broth', (171583, '0.550', '236.59')),
        ('¼ cup dry vermouth or dry white wine', (175112, '0.395', '58.56')),
        (
          '1 (15-ounce) can black or pinto beans',
          (2709033, '0.239', '425.24'),
        ),
        // Three-Bean Soup; Cranberry Cookie Butter Cheesecake; Harissa
        // Chickpeas with Turmeric Rice.
        (
          '1 (15-ounce) can kidney beans or chickpeas, rinsed',
          (2644282, '0.492', '425.24'),
        ),
        (
          '1 cup/286 grams cookie butter or other smooth speculoos-style '
              'spread',
          (2707544, '0.326', '286.00'),
        ),
        ('2 ½ cups broth or water', (172921, '0.420', '591.47')),
      ]);
    });
  });

  group('6: the table key inside a name', () {
    test('is read by a line in doubt', () async {
      await expectRows([
        // Tini Younger's Mac and Cheese; Pasta with White Beans, Olives and
        // Fennel; A Little Bit of Everything Bagels (Dessert Person).
        (
          '1 pound dried cavatappi pasta (or another hollow pasta such as '
              'elbows)',
          (169736, '1.000', '453.59'),
        ),
        (
          '8 ounces short pasta, such as shells, campanelle, cavatappi or '
              'fusilli',
          (169736, '1.000', '226.80'),
        ),
        ('2 tablespoons dried minced onion', (170002, '1.000', '10.00')),
      ]);
      // Nm Nashef Rubyan (Shrimp in Tamarind-Tomato Sauce): the key and the
      // line's own words share a stored answer, and the key ranks it.
      final db = tempDb();
      await searchCandidates(db, FixtureProvider(), 'ripe tomatoes');
      final line = lineOf(
        '1 pound vine-ripened tomatoes, coarsely grated on a box grater',
      );
      expect(
        lineSearchFor(db, nameOf(line.raw), lineKeyOf(line), line: line),
        (query: 'ripe tomatoes', answer: 'ripe tomatoes'),
      );
    });

    test('is not read beside a word it does not explain, nor by a counted '
        'line', () async {
      for (final raw in [
        // Creamy White Bean and Sausage Stew; 1193; Eru (Cameroonian Stewed
        // Greens); Mariscos Sazon (ChefSteps).
        '1 Parmesan rind, plus finely grated Parmesan, for serving',
        '2 teaspoons shrimp paste',
        '1 to 2 Scotch bonnet chiles, stemmed and kept whole',
        '35 gram Chicken bouillon powder',
      ]) {
        expect(tableKeyIn(nameOf(raw)), isNull, reason: raw);
      }
      await expectRows([
        ('2 teaspoons shrimp paste', (null, '0.000', null)),
        // Ranch Grilled Chicken: 'plain yogurt' stands in the name.
        ('1 cup plain full-fat Greek yogurt', (2705423, '0.633', '245.00')),
      ]);
    });
  });

  test('7: a record whose figures hold no energy has no voice in the energy '
      'check of a line in doubt, and keeps it for a counted line', () async {
    // The short pasta ties with "Pasta, dry, enriched, spaghetti", which
    // carries minerals only; 0823's peanut butter is counted.
    await expectRows([
      (
        '8 ounces short pasta, such as shells, campanelle, cavatappi or '
            'fusilli',
        (169736, '1.000', '226.80'),
      ),
      (
        '1 cup extra-crunchy peanut butter, at room temperature',
        (2707537, '0.565', '257.88'),
      ),
    ]);
  });

  test('8: flaky salt weighs like flaky sea salt; coarse salt like table '
      'salt', () async {
    await expectRows([
      // Vegan Banana Muffins; Roasted Chicken with Dates and Olives.
      ('2 teaspoons flaky salt', (173468, '0.900', '7.10')),
      ('2 teaspoons coarse salt, or to taste', (173468, '0.900', '12.03')),
    ]);
  });
}
