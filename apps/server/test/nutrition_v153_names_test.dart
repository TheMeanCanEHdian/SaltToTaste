// Matcher v153, lane names (2026-12-17): the guards of the name core
// ([coreItemOf], read by `lineSearchFor` only for a line its own words leave
// in doubt).
//   1. The core lifts a line only when its top record names the core's head
//      noun as its food: the last word of one of the record's comma
//      segments ([namesHeadAsFood]). 'bitters' tops "Balsam-pear (bitter
//      gourd), pods, raw": the line stays on its own words, in doubt.
//   2. Two capitalized names before one food read the first with the food
//      ("Arborio or Carnaroli rice" is 'arborio rice', whose rewrite answer
//      ranks short-grain white rice); the bare 'rice' answer holds no plain
//      rice, and its top is "Rice crackers".
//   3. A core that joins two foods by "and" is no core ("Butter and sugar
//      for the muffin tins" is not "Cookie, butter or sugar").
//   4. The compute asks a line's own words before it reads a stored core: a
//      line its own words count is never moved by a core another line
//      cached first.
// Lines: the test recipes (Saffitz, Dessert Person and What's for Dessert)
// quoted as lines, and the ATK corpus (0669); answers: the recorded
// fixtures (bitters, the bitters line and the rice line from the Saffitz
// books' cache). Loads without SALT_CORPUS_DIR.
import 'dart:io';

import 'package:salt_server/src/db/salt_database.dart';
import 'package:salt_server/src/handlers/nutrition_handlers.dart';
import 'package:salt_server/src/nutrition/engine.dart';
import 'package:salt_server/src/nutrition/matcher.dart';
import 'package:salt_server/src/nutrition/provider.dart';
import 'package:salt_shared/salt_shared.dart';
import 'package:test/test.dart';

import 'support/fdc_fixtures.dart';

void main() {
  SaltDatabase tempDb() {
    final dir = Directory.systemTemp.createTempSync('salt-v153');
    addTearDown(() => dir.deleteSync(recursive: true));
    final db = SaltDatabase.open('${dir.path}/salt.db');
    addTearDown(db.dispose);
    return db;
  }

  IngredientLine lineOf(String raw) {
    final parsed = parseIngredientLine(raw);
    return IngredientLine(raw: raw, item: parsed.item, amounts: parsed.amounts);
  }

  ({String query, String answer}) searchOf(
    SaltDatabase db,
    IngredientLine line,
  ) => lineSearchFor(
    db,
    normalizeItem(lineItemOf(line)),
    lineKeyOf(line),
    line: line,
  );

  // Cinnamon-and-Sugar Apple Pie (What's for Dessert).
  final bitters = lineOf(
    '1 tablespoon orange bitters or Angostura bitters (optional)',
  );
  // Rice Pudding Cake with Mango Caramel (Dessert Person).
  final rice = lineOf('1 cup Arborio or Carnaroli rice');

  test('1: a core whose top record files its head under another food lifts '
      'nothing — the bitters line keeps its own words; the rice line, whose '
      'top names rice, reads its core', () async {
    final fx = FixtureProvider();
    final db = tempDb();
    for (final query in [
      'orange bitters or Angostura bitters',
      'bitters',
      'Arborio or Carnaroli rice',
      'Arborio rice',
    ]) {
      await searchCandidates(db, fx, query);
    }
    expect(coreSearchOf(bitters)?.answer, 'bitters');
    expect(
      namesHeadAsFood('bitters', 'Balsam-pear (bitter gourd), pods, raw'),
      isFalse,
    );
    expect(searchOf(db, bitters).answer, 'orange bitters or angostura bitters');
    // The neighbour: "Rice, white, short-grain, raw, unenriched" files rice
    // as its first segment.
    expect(searchOf(db, rice).answer, 'short-grain white rice');
    expect(
      namesHeadAsFood(
        'short-grain white rice',
        'Rice, white, short-grain, raw, unenriched',
      ),
      isTrue,
    );
    // And FDC's "Fish, anchovy" files the anchovy as its last segment.
    expect(namesHeadAsFood('anchovies', 'Fish, anchovy'), isTrue);
    expect(namesHeadAsFood('rice', 'Rice crackers'), isFalse);
    // FDC's own names of compound foods (cached answers of the library).
    for (final (query, record) in [
      ('soy sauce', 'Soy sauce'),
      ('ground cumin', 'Spices, cumin seed'),
      ('ginger', 'Ginger root, raw'),
      ('pistachios', 'Nuts, pistachio nuts, raw'),
    ]) {
      expect(namesHeadAsFood(query, record), isTrue, reason: record);
    }
    expect(
      namesHeadAsFood('unsweetened coconut', 'Coconut water, unsweetened'),
      isFalse,
    );
  });

  test('2: two capitalized names before one food read the first with it; a '
      'lowercase first alternative is untouched', () {
    expect(coreItemOf(lineItemOf(rice), raw: rice.raw), 'arborio rice');
    expect(coreItemOf(lineItemOf(bitters), raw: bitters.raw), 'bitters');
  });

  test('2b: a name that IS the food is never cut to its class', () {
    for (final (raw, core) in [
      // Egg Drop Soup (ChefSteps): a homemade cube, not dry bouillon.
      ('35 gram Ultimate Chicken Bouillon Cubes (1 cube)', null),
      // Craveable Meals (Brian Lagerstrom).
      ('kimchi Bibimbap sauce', null),
      // Two prints of our own: a brand before a food, and an accented name.
      ('1 tablespoon Lee Kum Kee oyster sauce', 'oyster sauce'),
      ('4 ounces Gruyère or Emmental cheese', 'gruyere cheese'),
    ]) {
      final line = lineOf(raw);
      expect(coreItemOf(lineItemOf(line), raw: raw), core, reason: raw);
    }
  });

  test('3: a core of two foods joined by "and" is no core; one food for the '
      'pan still cuts to the food', () {
    // Kouign-Amann (Dessert Person); Rhubarb Cake (Dessert Person).
    for (final raw in [
      'Butter and sugar for the muffin tins',
      'Butter and demerara sugar for the pan',
    ]) {
      final line = lineOf(raw);
      expect(coreItemOf(lineItemOf(line), raw: raw), isNull, reason: raw);
    }
    final pan = lineOf('Butter for the pan');
    expect(coreItemOf(lineItemOf(pan), raw: pan.raw), 'butter');
  });

  test('4: a line its own words count keeps them though its core was '
      'cached first — "5 tablespoons extra-virgin olive oil" (0669) on '
      '"Oil, olive, extra virgin", never the bare olive-oil answer', () async {
    final db = tempDb();
    final fx = FixtureProvider();
    await searchCandidates(db, fx, 'olive oil');
    final line = IngredientLine(
      raw: '5 tablespoons extra-virgin olive oil',
      item: 'extra-virgin olive oil',
      amounts: parseIngredientLine(
        '5 tablespoons extra-virgin olive oil',
      ).amounts,
    );
    expect(coreSearchOf(line)?.answer, 'olive oil');
    db.upsertSource(slug: 'src', name: 'Test', type: 'book');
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
    await matchAndCompute(db, fx, recipe);
    final row = db.ingredientMatchesFor('r').single;
    expect(row.fdcId, 748608);
    expect(searchOf(db, line).answer, 'extra-virgin olive oil');
  });

  // v153 gate (mut_engine): each word rule of the cut, on a line it exists
  // for. ATK corpus lines (quoted); the test recipes' lines (Lagerstrom,
  // ChefSteps, Dessert Person, What's for Dessert) where no ATK line prints
  // the form.
  test('5: the cut, rule by rule, on the lines it was built for', () {
    for (final (raw, core) in [
      // A glued "(s)" is the plural (0483 Chorizo and Potato Tacos): the
      // item reads its plural already, so the core changes nothing.
      ('1–2 jalapeño chile(s), stemmed, seeded, and chopped', null),
      // A participle with its place or tool (Spinach Artichoke Dip).
      (
        '120 g shredded cheese grated on large holes of box grater, i like '
            'any of the following combos: pepperjack and smoked gouda, '
            'mozzarella and aged gruyere, or pepperjack and white cheddar',
        'cheese',
      ),
      // A kitchen fraction is an amount, never a grade (0021, 0003).
      ('2 tablespoons plus ½ teaspoon extra-virgin olive oil', 'olive oil'),
      ('2 teaspoons minced fresh thyme or ½ teaspoon dried', null),
      // A lean/fat grade reads "percent lean" (Craveable Meals); a count
      // grade is cut (Shrimp and Grits).
      ('1 kg 85/15 ground beef', '85 percent lean ground beef'),
      (
        '450 g raw 21/25 red Argentinian shrimp, thawed and drained',
        'raw red shrimp',
      ),
      // An all-capitals word is no name (ChefSteps' pectin).
      ('10 gram Rapid set HM pectin', null),
      // Two names joined by "or" before a capitalized pair are one run
      // (0211 French-Style Pork Chops).
      ('4 Gala or Golden Delicious apples, peeled and cored', 'apples'),
      // Qualifiers of ripeness and texture (1006 Peach Tarte Tatin).
      (
        '2 pounds ripe but firm peaches, peeled, pitted, and quartered',
        'peaches',
      ),
      // A shape noun after the food (0000 Italian-Style Turkey Meatballs).
      ('4 anchovy fillets, rinsed, patted dry, and minced', 'anchovy'),
      // A trailing "and/or" (What's for Dessert's slab pie).
      ('3 cups walnut halves and/or pieces', 'walnut halves'),
      // An item with no food word reads on to the next segment (Apple Tart).
      (
        '6 medium Pink Lady or any sweet-tart, firm baking apples',
        'baking apples',
      ),
      // A process compound ("sun-dried") stays (0061 Italian Pasta Salad).
      ('½ cup oil-packed sun-dried tomatoes, sliced thin', null),
      // A taste compound ("sweet-tart") describes (Baked Frangipane Apples).
      ('8 small firm sweet-tart apples, such as Pink Lady', 'apples'),
    ]) {
      final line = lineOf(raw);
      expect(coreItemOf(lineItemOf(line), raw: raw), core, reason: raw);
    }
    // normalizeItem: the glued plural, and a praise word (The Absolute Best
    // Chocolate Chip Cookies).
    expect(
      normalizeItem(
        lineItemOf(
          lineOf('1–2 jalapeño chile(s), stemmed, seeded, and chopped'),
        ),
      ),
      'jalapeno chiles',
    );
    expect(
      normalizeItem(
        lineItemOf(lineOf('220 g nice, unsalted butter, or 2 sticks')),
      ),
      'without salt butter',
    );
    // A core FDC is never asked about is none (0031 Classic Gazpacho).
    expect(coreSearchOf(lineOf('8 ice cubes')), isNull);
  });

  test(
    '6: the core gates, each on a line it decides (recorded answers)',
    () async {
      final fx = FixtureProvider();
      final db = tempDb();
      for (final query in [
        'ripe tomatoes',
        'tomatoes',
        'medium-roast coffee beans',
        'coffee beans',
        'firm mcintosh apples',
        'apples',
        'chicken breast filets',
        'chicken breast',
        'parmesan',
        'parmesan cheese',
        'plain whole-milk yogurt',
      ]) {
        await searchCandidates(db, fx, query);
      }
      for (final (raw, answer) in [
        // A line its own words count never moves (0032 Creamy Gazpacho).
        ('3 pounds (about 6 medium) ripe tomatoes, cored', 'ripe tomatoes'),
        // A core below the gate lifts nothing (0779 Cold-Brew Coffee).
        (
          '9 ounces medium-roast coffee beans, ground coarse (3½ cups)',
          'medium-roast coffee beans',
        ),
        // Records tied at the core's top agree on energy, published or by
        // 4/9/4 (0977 Classic Apple Pie).
        (
          '2 pounds firm McIntosh apples (about 4 large), peeled, cored, and '
              'sliced ¼ inch thick',
          'apples',
        ),
        // ... and within 15 % (Crispy Chicken Caesar: tied chicken breast
        // records 15 %+ apart stay in doubt).
        (
          '680 g chicken breast filets, 2 filets, 6 oz each',
          'chicken breast filets',
        ),
        // Tied records that disagree leave the line on its words (Almond
        // Butter Banana Bread's Greek yogurt).
        (
          '⅓ cup plain whole-milk Greek yogurt',
          'plain whole-milk greek yogurt',
        ),
        // The core reads the rank-as table (Italian Deli Pasta Salad).
        ('75 g aged parmesan, coarsely ground', 'parmesan cheese'),
      ]) {
        expect(searchOf(db, lineOf(raw)).answer, answer, reason: raw);
      }
    },
  );

  // 0278 Pan-Seared Shrimp: its own words' answer holds dishes (olives,
  // shrimp cocktail); its core 'shrimp' reads the 'shrimp raw' answer.
  const shrimp =
      '1½ pounds extra-large shrimp (21 to 25 per pound), peeled and deveined';

  Recipe shrimpRecipe(SaltDatabase db) {
    final parsed = parseIngredientLine(shrimp);
    final recipe = Recipe(
      id: 'r',
      title: 'r',
      slug: 'r',
      source: const RecipeSource(name: 'Test', type: 'book'),
      ingredients: [
        IngredientGroup(
          items: [
            IngredientLine(
              raw: shrimp,
              item: parsed.item,
              prep: parsed.prep,
              amounts: parsed.amounts,
            ),
          ],
        ),
      ],
    );
    db
      ..upsertSource(slug: 'src', name: 'Test', type: 'book')
      ..upsertRecipe(recipe, sourceSlug: 'src', contentHash: 'hr');
    return recipe;
  }

  test('7: a line the core lifts reads the core everywhere — the compute, '
      'the matches GET, the line search and the cached ranking', () async {
    final db = tempDb();
    final fx = FixtureProvider();
    final recipe = shrimpRecipe(db);
    await matchAndCompute(db, fx, recipe);
    expect(db.ingredientMatchesFor('r').single.fdcId, 175179);
    final item =
        ((await matchesBody(db, fx, recipe))['items']! as List).single
            as Map<String, Object?>;
    expect(item['candidates_query'], 'shrimp raw');
    final sheet = await foodSearchBody(
      db,
      fx,
      '',
      line: (recipe: recipe, position: 0),
    );
    expect(sheet['query'], 'shrimp raw');
    expect(
      ((sheet['items']! as List).first as Map<String, Object?>)['fdc_id'],
      175179,
    );
    final line = nutritionLines(recipe).single;
    expect(rankedCachedForTest(db, line).first.candidate.fdcId, 175179);
  });

  test('8: a failed ask fails the compute — the line is asked once, never '
      'again on its own words (STATED SYNTHESIZED: a provider that is '
      'down)', () async {
    final db = tempDb();
    final down = _Down();
    final failed = await matchAndCompute(db, down, shrimpRecipe(db));
    expect(failed, isA<NutritionProviderException>());
    expect(down.asked, ['extra-large shrimp']);
  });

  test('9: a failed ask of the CORE fails the compute as a failed ask of '
      'the own words does (test 8): a search\'s failure is every '
      'request\'s, so nothing is stored on the weaker own-words answer and '
      'the next compute asks again (STATED SYNTHESIZED: a provider down '
      'for the core only)', () async {
    final db = tempDb();
    final coreDown = _CoreDown({'shrimp raw'});
    final recipe = shrimpRecipe(db);
    final fails = throwsA(
      isA<NutritionProviderException>().having(
        (e) => e.scope,
        'scope',
        FailureScope.global,
      ),
    );
    await expectLater(matchAndCompute(db, coreDown, recipe), fails);
    expect(coreDown.asked, ['extra-large shrimp', 'shrimp raw']);
    expect(db.ingredientMatchesFor('r'), isEmpty);
    await expectLater(matchAndCompute(db, coreDown, recipe), fails);
    expect(coreDown.asked.last, 'shrimp raw');
  });

  test('the core\'s energy judge reads a record\'s fat as the totals do: '
      '204, else 298 (STATED SYNTHESIZED records; five cached USDA records '
      'publish their fat as 298 alone, "Oil, olive, extra virgin" 748608 '
      'among them)', () {
    FdcCandidate record(int id, Map<String, double> n) => FdcCandidate(
      fdcId: id,
      description: 'r$id',
      dataType: 'Foundation',
      nutrientsPer100g: n,
    );
    final oil = record(1, {'208': 884});
    // 100 g of fat is 900 kcal, within 15 % of 884, whichever number
    // carries it; with no fat read it is 0 kcal, and no oil.
    expect(
      agreeOnEnergy([
        record(2, {'204': 100}),
        oil,
      ]),
      isTrue,
    );
    expect(
      agreeOnEnergy([
        record(3, {'298': 100}),
        oil,
      ]),
      isTrue,
    );
    expect(
      agreeOnEnergy([
        record(4, {'205': 100}),
        oil,
      ]),
      isFalse,
    );
  });

  test('"pepper" left by a cut is no core: a named kind of pepper is not '
      'the pantry\'s black pepper (STATED SYNTHESIZED: another site\'s "1 '
      'small Anaheim pepper, chopped"; ATK 1123 (pastelon)|1 "1 small '
      'Cubanelle pepper" has a rank-as record of its own)', () {
    const raw = '1 small Anaheim pepper, chopped';
    final line = lineOf(raw);
    // The cut leaves the bare word, which alone is black pepper.
    expect(coreItemOf(lineItemOf(line), raw: raw), 'pepper');
    expect(searchQueryFor('pepper'), 'spices pepper black');
    expect(coreSearchOf(line), isNull);
    // Another head still has its core.
    expect(
      coreSearchOf(lineOf('1 small Vidalia onion, chopped')),
      isNotNull,
    );
  });

  test('10: a core that names no food is never asked: 0495 (chili con '
      'carne)|1 cuts to "pods" (no head noun); FDC is asked its own words '
      'alone', () async {
    const raw =
        '3 medium New Mexican pods (about ¾ ounce), toasted and ground, or 3 '
        'tablespoons New Mexican chile powder';
    final line = lineOf(raw);
    expect(coreItemOf(lineItemOf(line), raw: raw), 'pods');
    expect(coreSearchOf(line), isNull);
    final db = tempDb();
    final asks = _CoreDown(const {});
    final recipe = Recipe(
      id: 'r',
      title: 'r',
      slug: 'r',
      source: const RecipeSource(name: 'Test', type: 'book'),
      ingredients: [
        IngredientGroup(items: [line]),
      ],
    );
    db
      ..upsertSource(slug: 'src', name: 'Test', type: 'book')
      ..upsertRecipe(recipe, sourceSlug: 'src', contentHash: 'hr');
    expect(await matchAndCompute(db, asks, recipe), isNull);
    expect(asks.asked, ['ancho pods']);
  });
}

/// FDC down: every ask fails, and is counted.
class _Down implements NutritionProvider {
  final List<String> asked = [];

  @override
  Future<List<FdcCandidate>> search(String query) async {
    asked.add(query);
    throw const NutritionProviderException('down', scope: FailureScope.food);
  }

  @override
  Future<FdcFood?> food(int fdcId) async =>
      throw const NutritionProviderException('down', scope: FailureScope.food);
}

/// FDC down for [down] only: those asks fail; every other is the recorded
/// answer. Every ask is counted.
class _CoreDown implements NutritionProvider {
  _CoreDown(this.down);

  final Set<String> down;
  final List<String> asked = [];
  final FixtureProvider _fx = FixtureProvider();

  @override
  Future<List<FdcCandidate>> search(String query) async {
    asked.add(query);
    if (down.contains(query)) {
      // As the real provider fails a search: every request's.
      throw const NutritionProviderException(
        'down',
        scope: FailureScope.global,
      );
    }
    return _fx.search(query);
  }

  @override
  Future<FdcFood?> food(int fdcId) => _fx.food(fdcId);
}
