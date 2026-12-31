// The picks (docs/mockups/choice-picks.html, approved 2026-12-30): `choice` on
// a line of the matches GET. When it is sent and what it holds: `_choiceOf`
// (nutrition_handlers.dart). How the names are cut: [choiceFoodsOf]. Where a
// search by hand is kept: [handSearchKey].
//
// Real lines of the re-written ATK files and of NYT Cooking recipes, by title,
// on the recorded USDA answers (FixtureProvider); the figures expected are
// those records'. The rows are written, not computed, but where a test says so.
// Loads without the recipe folders.
import 'dart:io';

import 'package:salt_server/src/db/salt_database.dart';
import 'package:salt_server/src/handlers/nutrition_handlers.dart';
import 'package:salt_server/src/nutrition/engine.dart';
import 'package:salt_server/src/nutrition/matcher.dart';
import 'package:salt_server/src/nutrition/provider.dart';
import 'package:salt_shared/salt_shared.dart';
import 'package:sqlite3/sqlite3.dart' as sqlite;
import 'package:test/test.dart';

import 'support/fdc_fixtures.dart';

typedef _Item = Map<String, Object?>;

// Peach Crisp; Roasted Radishes with Yogurt-Tahini Sauce; Pasta with Tomato,
// Bacon, and Onion; Free-Form Summer Fruit Tart; Risotto With Roasted Peppers
// and Pecorino; Quinoa and Vegetable Stew; Tortilla Soup.
const _nuts =
    '¾ cup (about 4 ounces) coarsely chopped pecans, walnuts, or almonds';
const _pistachios = '2 tablespoons chopped toasted pistachios or almonds';
const _bucatini = '1 pound bucatini, perciatelli, or linguine';
const _berries = '1 cup (5 ounces) blueberries, raspberries, or blackberries';
const _rice = '1 ½ cups Carnaroli or Arborio rice';
const _queso = '8 ounces queso fresco or feta cheese, crumbled (2 cups)';
const _epazote =
    '2 sprigs fresh epazote or 8 to 10 sprigs fresh cilantro plus 1 sprig '
    'fresh oregano';

/// [raw] as the parser reads it; [item] for a comma list, which the parser
/// cuts at its first comma and the re-written files do not.
IngredientLine _line(String raw, {String? item}) {
  final read = parseIngredientLine(raw);
  return IngredientLine(
    raw: raw,
    item: item ?? read.item,
    prep: item == null ? read.prep : null,
    amounts: read.amounts,
  );
}

/// The app's own row of [raw]: held for its score alone unless said otherwise.
IngredientMatchRow _row(
  String raw,
  int? fdcId,
  String description,
  double confidence, {
  double? grams,
  String? source,
  String dataType = 'SR Legacy',
  String status = 'auto',
  String? hold,
}) => IngredientMatchRow(
  recipeId: 'r',
  position: 0,
  raw: raw,
  fdcId: fdcId,
  description: description,
  dataType: fdcId == null ? null : dataType,
  confidence: confidence,
  grams: grams,
  gramSource: source,
  status: status,
  hold: hold,
);

/// One entry of `choice`: its words, food, score to four places and calories
/// to one.
typedef _Pick = (Object?, Object?, String?, String?);

List<_Pick> _picks(_Item item) => [
  for (final entry in (item['choice']! as List).cast<_Item>())
    _pick(entry['words'], entry['match'] as _Item?),
];

_Pick _pick(Object? words, _Item? match) => (
  words,
  match?['fdc_id'],
  (match?['confidence'] as double?)?.toStringAsFixed(4),
  (match?['kcal_per_100g'] as double?)?.toStringAsFixed(1),
);

/// A food no good answer is stored for: its search.
_Pick _search(String words) => (words, null, null, null);

/// STATED: USDA failing every record it is asked for.
class _FoodsDown extends FixtureProvider {
  @override
  Future<FdcFood?> food(int fdcId) async =>
      throw const NutritionProviderException('down', scope: FailureScope.food);
}

void main() {
  late SaltDatabase db;
  late FixtureProvider provider;
  late String path;

  setUp(() {
    final dir = Directory.systemTemp.createTempSync('salt-choice-picks');
    addTearDown(() => dir.deleteSync(recursive: true));
    path = '${dir.path}/salt.db';
    db = SaltDatabase.open(path);
    addTearDown(db.dispose);
    db.upsertSource(slug: 'src', name: 'Test', type: 'book');
    provider = FixtureProvider();
  });

  int asked() => provider.searchCalls + provider.foodCalls;

  /// A stored recipe of [line] alone.
  Recipe stored(IngredientLine line, {String id = 'r'}) {
    final recipe = Recipe(
      id: id,
      title: id,
      slug: id,
      source: const RecipeSource(name: 'Test', type: 'book'),
      ingredients: [
        IngredientGroup(items: [line]),
      ],
    );
    db.upsertRecipe(recipe, sourceSlug: 'src', contentHash: 'h');
    return recipe;
  }

  /// Fills the shelf the lines read, as a compute that asked [names] does.
  Future<void> known(List<String> names) async {
    for (final name in names) {
      await searchCandidates(db, provider, name);
    }
  }

  /// The one line of [recipe], as a member's matches GET gives it.
  Future<_Item> seen(Recipe recipe) async =>
      ((await matchesBody(db, provider, recipe))['items']! as List).single
          as _Item;

  /// The same after [body] is saved on it.
  Future<_Item> saved(Recipe recipe, _Item body) async {
    await applyMatchOverride(db, provider, recipe, 0, {
      'raw': recipe.ingredients.single.items.single.raw,
      ...body,
    });
    return seen(recipe);
  }

  Matcher onFood(int? fdcId, String status) => containsPair(
    'match',
    allOf(containsPair('fdc_id', fdcId), containsPair('status', status)),
  );
  final noKey = isNot(contains('choice'));

  /// The app's guess for the radishes' line, as its compute stores it.
  IngredientMatchRow guess({String status = 'auto', double grams = 15.38}) =>
      _row(
        _pistachios,
        2515379,
        'Nuts, pistachio nuts, raw',
        0.1033,
        grams: grams,
        source: status == 'overridden' ? 'override' : 'portion',
        dataType: 'Foundation',
        status: status,
      );

  test('1: the foods a printed name offers, in its order', () {
    for (final (item, foods) in [
      ('ziti, rigatoni, or penne', ['ziti', 'rigatoni', 'penne']),
      (
        'coarsely chopped pecans, walnuts, or almonds',
        ['coarsely chopped pecans', 'walnuts', 'almonds'],
      ),
      ('medium red or white onion', ['medium red onion', 'white onion']),
      ('black or pinto beans', ['black beans', 'pinto beans']),
      ('Carnaroli or Arborio rice', ['Carnaroli rice', 'Arborio rice']),
      // Poor cuts, as they are: a word lent wrongly, a describing word read
      // as a food.
      (
        'shredded cabbage or coleslaw mix',
        ['shredded cabbage mix', 'coleslaw mix'],
      ),
      (
        'water or beef stock (store-bought or, ideally, homemade)',
        ['water stock', 'beef stock'],
      ),
      (
        'fusilli, cavatappi or other short, shaped pasta',
        ['fusilli', 'cavatappi', 'short', 'shaped pasta'],
      ),
      (
        'cod, haddock, or other thick whitefish fillets',
        [
          'cod whitefish fillets',
          'haddock whitefish fillets',
          'thick whitefish fillets',
        ],
      ),
      (
        'Thai, holy or sweet basil leaves',
        ['Thai', 'holy basil leaves', 'sweet basil leaves'],
      ),
      // A choice in brackets is not read.
      ('Shaoxing wine (or dry sherry)', <String>[]),
      (
        'rotini (or other short, corkscrew-shaped pasta, such as cavatappi)',
        <String>[],
      ),
      // A stand-in stands as printed.
      (
        'dry vermouth or dry white wine',
        ['dry vermouth', 'dry white wine'],
      ),
      // A later food's own amount is no part of its name …
      (
        'meaty smoked ham shank or 2–3 smoked ham hocks',
        ['meaty smoked ham shank', 'smoked ham hocks'],
      ),
      // … but where two numbers are the choice.
      (
        '85 or 93 percent lean ground turkey',
        ['85 percent lean ground turkey', '93 percent lean ground turkey'],
      ),
      // No guess is made of the first; one food is no choice.
      ('slivered or sliced almonds', <String>[]),
      ('kosher salt or kosher salt', <String>[]),
      ('queso fresco', <String>[]),
    ]) {
      expect(choiceFoodsOf(item), foods, reason: item);
    }
  });

  test('3: Peach Crisp: three picks, each with its score and calories, and '
      'no request', () async {
    final recipe = stored(
      _line(_nuts, item: 'coarsely chopped pecans, walnuts, or almonds'),
    );
    db.upsertIngredientMatch(
      _row(
        _nuts,
        2707490,
        'Almonds, flavored',
        0.2967,
        grams: 113.4,
        source: 'weight',
        dataType: 'Survey (FNDDS)',
      ),
    );
    await known(['pecans', 'walnuts', 'almonds']);
    final before = asked();
    final item = await seen(recipe);
    expect(asked(), before);
    expect(_picks(item), [
      ('coarsely chopped pecans', 2346395, '0.9200', '700.0'),
      ('walnuts', 2346394, '0.9100', '679.0'),
      ('almonds', 170567, '0.9000', '579.0'),
    ]);
    expect(((item['choice']! as List).first as _Item)['match'], {
      'fdc_id': 2346395,
      'description': 'Nuts, pecans, halves, raw',
      'data_type': 'Foundation',
      'confidence': closeTo(0.92, 1e-9),
      'kcal_per_100g': isA<double>(),
    });
  });

  test("4: Roasted Radishes: the line's order, not the scores'", () async {
    final recipe = stored(_line(_pistachios));
    db.upsertIngredientMatch(guess());
    await known(['toasted pistachios', 'almonds']);
    expect(_picks(await seen(recipe)), [
      ('chopped toasted pistachios', 2515379, '0.5117', '561.0'),
      ('almonds', 170567, '0.9000', '579.0'),
    ]);
  });

  test('5: bucatini: two foods on one record are one pick, one never asked '
      'is a search, on a line with no food at all', () async {
    final recipe = stored(
      _line(_bucatini, item: 'bucatini, perciatelli, or linguine'),
    );
    db.upsertIngredientMatch(
      _row(
        _bucatini,
        null,
        'No FoodData Central match',
        0,
        status: 'unmatched',
      ),
    );
    await known(['bucatini']);
    expect(_picks(await seen(recipe)), [
      ('bucatini, linguine', 169736, '1.0000', '371.0'),
      _search('perciatelli'),
    ]);

    // Pasta alla Norma: three.
    const three = '1 pound ziti, rigatoni, or penne';
    final norma = stored(_line(three, item: 'ziti, rigatoni, or penne'));
    db.upsertIngredientMatch(
      _row(three, null, 'No FoodData Central match', 0, status: 'unmatched'),
    );
    expect(_picks(await seen(norma)), [
      ('ziti, rigatoni, penne', 169736, '1.0000', '371.0'),
    ]);
  });

  test('6: Summer Fruit Tart: the blackberries the app would count, not the '
      'record above them that has protein alone', () async {
    final recipe = stored(
      _line(_berries, item: 'blueberries, raspberries, or blackberries'),
    );
    db.upsertIngredientMatch(
      _row(
        _berries,
        173946,
        'Blackberries, raw',
        0.3867,
        grams: 141.75,
        source: 'weight',
      ),
    );
    await known(['blueberries', 'raspberries']);
    final top = await searchCandidates(db, provider, 'blackberries');
    expect(top.first.candidate.fdcId, 2727581);
    expect(_picks(await seen(recipe)), [
      ('blueberries', 2346411, '0.9700', '57.4'),
      ('raspberries', 2346410, '0.9700', '51.4'),
      ('blackberries', 173946, '0.9200', '43.0'),
    ]);
  });

  test('7: a food under the gate is a search: Carnaroli rice beside the '
      'Arborio pick; none of the foods USDA has no record of is a '
      'pick', () async {
    final recipe = stored(_line(_rice));
    db.upsertIngredientMatch(
      _row(
        _rice,
        173161,
        'Rice crackers',
        0.3667,
        grams: 301.65,
        source: 'density',
      ),
    );
    final carnaroli = await searchCandidates(db, provider, 'Carnaroli rice');
    expect(carnaroli.first.confidence, closeTo(0.475, 1e-9));
    await known(['Arborio rice']);
    expect(_picks(await seen(recipe)), [
      _search('Carnaroli rice'),
      ('Arborio rice', 168931, '0.9533', '358.0'),
    ]);

    // The names of [noFdcRecordItems] with a recorded answer.
    for (final name in [
      'red curry paste',
      'old bay seasoning',
      'ground sumac',
      'candied cherries',
      'ground espresso beans',
      'shrimp paste',
    ]) {
      expect(noFdcRecordItems, contains(name));
      await known([name]);
      final line = _line('1 teaspoon $name');
      final pick = await storedPickFor(db, recipe, line, name);
      expect(
        pick,
        isNull,
        reason:
            '$name: ${pick?.pick.candidate.description} '
            '${pick?.pick.confidence}',
      );
    }
  });

  test("8: no key on a line counted by the app's own reading, nor on one held "
      'for its second food', () async {
    final stew = stored(_line(_queso));
    db.upsertIngredientMatch(
      _row(
        _queso,
        2705745,
        'Queso Fresco',
        0.99,
        grams: 226.8,
        source: 'weight',
        dataType: 'Survey (FNDDS)',
      ),
    );
    await known(['queso fresco', 'feta cheese']);
    final counted = await seen(stew);
    expect(counted, noKey);
    expect(counted, onFood(2705745, 'auto'));

    // Tortilla Soup's row but for its grams. STATED edit: 2 g in place of 0,
    // which would settle the line by itself.
    final soup = stored(_line(_epazote));
    db.upsertIngredientMatch(
      _row(
        _epazote,
        171328,
        'Spices, oregano, dried',
        0.18666666666666665,
        grams: 2,
        source: 'piece',
        hold: 'second_food',
      ),
    );
    expect(choiceFoodsOf(lineItemOf(_line(_epazote))), hasLength(2));
    final held = await seen(soup);
    expect(held, noKey);
    expect(held, onFood(171328, 'auto'));
  });

  test('9: no key on a skipped row nor on typed grams, both at the score the '
      'app gave', () async {
    final recipe = stored(_line(_pistachios));
    await known(['toasted pistachios', 'almonds']);
    for (final row in [
      guess(status: 'skipped'),
      guess(status: 'overridden', grams: 20),
    ]) {
      db.upsertIngredientMatch(row);
      final item = await seen(recipe);
      expect(item, noKey);
      expect(item, onFood(2515379, row.status));
      expect((item['match']! as _Item)['confidence'], 0.1033);
    }
    db.upsertIngredientMatch(guess());
    expect(await seen(recipe), contains('choice'));
  });

  test('10: water is not offered', () async {
    const raw = '2 ½ cups broth or water';
    final recipe = stored(_line(raw));
    db.upsertIngredientMatch(
      _row(
        raw,
        172921,
        'Soup, vegetable with beef broth, canned, prepared with equal volume '
        'water',
        0.42,
        grams: 591.47,
        source: 'density',
      ),
    );
    expect(choiceFoodsOf('broth or water'), ['broth', 'water']);
    expect(_picks(await seen(recipe)), [_search('broth')]);
  });

  // Of the two foods the store has an answer for the almonds alone: with one
  // for the pistachios the app reads this line as pistachios, and it counts.
  Future<Recipe> computedRadishes() async {
    final recipe = stored(_line(_pistachios));
    await known(['almonds']);
    expect(await matchAndCompute(db, provider, recipe), isNull);
    final item = await seen(recipe);
    expect(item, onFood(2515379, 'auto'), reason: 'held: the app has a guess');
    expect((item['match']! as _Item)['confidence'], closeTo(0.1033, 1e-4));
    expect(_picks(item), [
      _search('chopped toasted pistachios'),
      ('almonds', 170567, '0.9000', '579.0'),
    ]);
    return recipe;
  }

  test('11: from the compute to a pick: the line counts on it and offers '
      'nothing more, skipped and included again too', () async {
    final recipe = await computedRadishes();
    final picked = await saved(recipe, {'fdc_id': 170567});
    expect(picked, noKey);
    expect(picked, onFood(170567, 'overridden'));
    expect((picked['match']! as _Item)['grams'], greaterThan(0));

    final skipped = await saved(recipe, {'skipped': true});
    expect(skipped, noKey);
    expect(skipped, onFood(170567, 'skipped'));

    final back = await saved(recipe, {'skipped': false});
    expect(back, noKey);
    expect(back, onFood(170567, 'auto'));
    expect((back['match']! as _Item)['confidence'], 1);
    expect((back['match']! as _Item)['grams'], greaterThan(0));
  });

  test('12: nobody chose: skipped, nothing is offered; included again, the '
      'line is as computed, its picks back, and USDA is not asked', () async {
    final recipe = await computedRadishes();
    expect(db.fdcFoodCacheGet(2515379), isNull, reason: 'no record is stored');
    final before = await seen(recipe);
    Object? label() => nutritionBody(db, recipe, forAdmin: true)['status'];
    final read = label();
    final requests = asked();
    final skipped = await saved(recipe, {'skipped': true});
    expect(skipped, noKey);
    expect(skipped, onFood(2515379, 'skipped'));

    final back = await saved(recipe, {'skipped': false});
    expect(back, before);
    expect(label(), read);
    expect(asked(), requests);
  });

  test('13: a search by hand gives no line a food: the line reads its whole '
      'phrase after it, and the first food once a line has asked for '
      'it', () async {
    final line = _line(_queso);
    ({String query, String answer}) read() => lineSearchFor(
      db,
      normalizeItem(lineItemOf(line)),
      lineKeyOf(line),
      line: line,
    );
    const whole = 'queso fresco or feta cheese';
    await known([whole]);
    expect(read().answer, whole);
    final body = await foodSearchBody(db, provider, 'queso fresco');
    expect(body['items'], isNotEmpty);
    expect(read().answer, whole);
    await known(['queso fresco']);
    expect(read().answer, 'queso fresco');
  });

  test('14: a search by hand is kept: the repeat asks nothing, its foods have '
      'their calories, and one is saved with USDA out of reach', () async {
    final recipe = stored(_line(_queso));
    final first = await foodSearchBody(db, provider, 'feta cheese');
    expect((first['query'], first['cached']), ('feta cheese', false));
    expect(asked(), 1);
    final again = await foodSearchBody(db, provider, 'feta cheese');
    expect(asked(), 1);
    expect(again['cached'], isTrue);
    expect(again['cached_at'], isNotNull);
    expect(again['cached_at'], first['cached_at']);
    expect(again['items'], first['items']);
    final foods = (again['items']! as List).cast<_Item>();
    expect(foods, hasLength(4));
    expect(
      [for (final food in foods) food['kcal_per_100g']],
      everyElement(
        isA<double>(),
      ),
    );

    // A food with no record of its own, known from that answer alone.
    const dressing = 2710203;
    expect([for (final food in foods) food['fdc_id']], contains(dressing));
    expect(db.fdcSearchCacheHolding(dressing), hasLength(1));
    expect(db.fdcFoodCacheGet(dressing), isNull);
    await applyMatchOverride(db, cacheOnly, recipe, 0, {
      'raw': _queso,
      'fdc_id': dressing,
    });
    final item = await seen(recipe);
    expect(item, onFood(dressing, 'overridden'));
    expect((item['match']! as _Item)['grams'], closeTo(226.8, 0.01));
  });

  test('15: of the two rows the newer is read, with its date; an empty live '
      'answer replaces neither', () async {
    const query = 'feta cheese';
    void date(String key, String at) {
      final raw = sqlite.sqlite3.open(path);
      try {
        raw.execute(
          'UPDATE fdc_search_cache SET fetched_at = ? WHERE query = ?',
          [at, key],
        );
        expect(raw.updatedRows, 1, reason: key);
      } finally {
        raw.dispose();
      }
    }

    Future<(int, Object?)> search({bool fresh = false}) async {
      final body = await foodSearchBody(db, provider, query, fresh: fresh);
      return ((body['items']! as List).length, body['cached_at']);
    }

    // A STATED synthesized answer: USDA has no hits for the line's own ask.
    provider.noHits = {query};
    await known([query]);
    date(query, '2026-02-01 00:00:00');
    expect(await search(), (0, '2026-02-01T00:00:00Z'));
    expect(asked(), 1, reason: 'the plain row answers a search by hand');
    provider.noHits = {};
    expect((await search(fresh: true)).$1, 4);
    expect(db.fdcSearchCacheGet(query), '[]', reason: 'the plain row stays');

    final hand = handSearchKey(query);
    date(hand, '2026-03-01 00:00:00');
    expect(await search(), (4, '2026-03-01T00:00:00Z'));
    date(hand, '2026-01-01 00:00:00');
    expect(await search(), (0, '2026-02-01T00:00:00Z'));
    expect(asked(), 2);

    // Nothing found live: the foods of the search's own row stay …
    provider.noHits = {query};
    final kept = db.fdcSearchCacheEntry(hand);
    expect((await search(fresh: true)).$1, 0);
    expect(db.fdcSearchCacheEntry(hand), kept);
    // … and those of the plain row alone are not hidden behind an empty one.
    provider.noHits = {};
    await known(['queso fresco']);
    provider.noHits = {'queso fresco'};
    await foodSearchBody(db, provider, 'queso fresco', fresh: true);
    expect(db.fdcSearchCacheGet(handSearchKey('queso fresco')), isNull);
    provider.noHits = {};
    final again = await foodSearchBody(db, provider, 'queso fresco');
    expect(again['items'], hasLength(3));
  });

  /// A person's decision on [name], as a save on a line of it stores it.
  void decide(String name, int fdcId, {bool asPicked = false}) =>
      db.putDecision(
        itemKey: decisionKeyFor(name),
        item: name,
        fdcId: fdcId,
        description: knownFood(db, fdcId)?.description,
        dataType: 'SR Legacy',
        decidedBy: null,
        asPicked: asPicked,
      );

  /// Peach Crisp's line, left out, beside a stored answer for each food.
  Future<Recipe> peachCrisp() async {
    final recipe = stored(
      _line(_nuts, item: 'coarsely chopped pecans, walnuts, or almonds'),
    );
    db.upsertIngredientMatch(_row(_nuts, 2707490, 'Almonds, flavored', 0.2967));
    await known(['pecans', 'walnuts', 'almonds']);
    return recipe;
  }

  // Nut-Crusted Chicken Breasts with Lemon and Thyme (ATK).
  const almonds = '1 cup almonds, chopped coarse';

  test('16: a food a person decided on its own line is the pick, with no '
      'request', () async {
    final recipe = await peachCrisp();
    final plain = stored(_line(almonds), id: 'plain');
    expect(await matchAndCompute(db, provider, plain), isNull);
    expect(await seen(plain), onFood(170567, 'auto'));
    await saved(plain, {'fdc_id': 170568});

    final before = asked();
    expect(_picks(await seen(recipe)), [
      ('coarsely chopped pecans', 2346395, '0.9200', '700.0'),
      ('walnuts', 2346394, '0.9100', '679.0'),
      ('almonds', 170568, '1.0000', '590.0'),
    ]);
    expect(asked(), before);
  });

  test('17: a food decided on one typed from a package is a search', () async {
    final recipe = await peachCrisp();
    final plain = stored(_line(almonds), id: 'plain');
    // EXAMPLE INPUT, as a person types a package.
    final typed = db.insertTypedFood('Almonds', '1/4 cup (30 g)', const {
      'energy': 170,
    });
    await saved(plain, {'fdc_id': typed});
    expect(db.decisionFor('almond')?.fdcId, typed);
    expect(_picks(await seen(recipe)).last, _search('almonds'));
  });

  test("18: a decision is read under the food's own key, and moved as the "
      "line's own words move it, but where it is kept as picked; one on a food "
      'that cannot be read is none', () async {
    Future<(int?, double?)> pick(IngredientLine line, String food) async {
      final found = await storedPickFor(db, stored(line), line, food);
      expect(found?.food.fdcId, found?.pick.candidate.fdcId);
      return (found?.food.fdcId, found?.pick.confidence);
    }

    // Juicy Pub-Style Burgers (ATK): lean only, and the record of the cut.
    final beef = _line(
      '2 pounds sirloin steak tips or boneless beef short ribs, trimmed and '
      'cut into ½-inch chunks',
    );
    const ribs = 'boneless beef short ribs';
    await known([ribs]);
    decide(ribs, 170783);
    expect(await pick(beef, ribs), (170827, 1));
    decide(ribs, 170783, asPicked: true);
    expect(await pick(beef, ribs), (170783, 1));

    // The whole line's key names its second food too.
    await known(['dried oregano']);
    decide('epazote', 171328);
    expect(await pick(_line(_epazote), 'fresh epazote'), (171328, 1));

    // STATED: a food no answer lists, and one whose nutrient record
    // ([nutrientSiblings]) is not stored.
    await known(['almonds', 'napa cabbage']);
    for (final gone in [174582, 2727583]) {
      decide('almonds', gone);
      expect(await pick(_line(almonds), 'almonds'), (170567, 0.9));
    }
  });

  test("19: Burrito Bowls: the line's own text ranks a pick, the canned "
      'beans', () async {
    final line = _line('1 (15-ounce) can black or pinto beans');
    await known(['black beans']);
    final pick = await storedPickFor(db, stored(line), line, 'black beans');
    expect(pick?.food.fdcId, 2644285, reason: 'canned; without it 2707359');
  });

  test('20: the un-skip itself, no record stored: unheld on the guess of the '
      'app, held on a food without its mark, on one at the gate and beside a '
      'decision that USDA cannot serve now', () async {
    final recipe = stored(_line(_pistachios));
    await known(['toasted pistachios or almonds']);
    Future<(String?, bool)> back({
      double confidence = 0.1033,
      bool appsFood = true,
    }) async {
      var outage = false;
      final row = await unskippedRow(
        db,
        _FoodsDown(),
        recipe,
        0,
        _row(
          _pistachios,
          2515379,
          'Nuts, pistachio nuts, raw',
          confidence,
          dataType: 'Foundation',
          status: 'skipped',
        ).copyWith(appsFood: appsFood),
        onUnavailable: () => outage = true,
      );
      return (row.hold, outage);
    }

    const held = ('food_unavailable', true);
    expect(await back(), (null, false));
    expect(await back(appsFood: false), held);
    expect(await back(confidence: 0.5), held);
    decide('chopped toasted pistachios or almonds', 2515379);
    expect(await back(), held);
  });
}
