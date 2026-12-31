// Option A (docs/mockups/similar-foods.html, approved 2026-12-27): each USDA
// food a line lists, and each a search by hand finds, says its calories per
// 100 g (`kcal_per_100g`), by the one rule the line's own figure reads.
//
// Real corpus lines on the recorded USDA answers (FixtureProvider); the
// figures expected are those records'. The first group needs no corpus.
import 'dart:convert';
import 'dart:io';

import 'package:salt_server/src/db/salt_database.dart';
import 'package:salt_server/src/handlers/nutrition_handlers.dart';
import 'package:salt_server/src/nutrition/engine.dart';
import 'package:salt_shared/salt_shared.dart';
import 'package:test/test.dart';

import 'support/corpus.dart';
import 'support/fdc_fixtures.dart';

typedef _Item = Map<String, Object?>;

// Soupe au Pistou (0029), Hearty Lentil Soup (0024), Pork Lo Mein (0540).
const _oil = '1 tablespoon extra-virgin olive oil';
const _salt = '1 teaspoon table salt';
const _napa =
    '1 pound napa cabbage (1 small head), cored and cut into ½-inch strips';

List<_Item> _items(_Item body, [String key = 'items']) =>
    (body[key]! as List).cast<_Item>();

/// Food id → its figure, of a list of foods.
Map<Object?, Object?> _figures(List<_Item> foods) => {
  for (final food in foods) food['fdc_id']: food['kcal_per_100g'],
};

/// The figure each line of [sheet] gives its current food, beside the one the
/// same food's row gives, for the lines that list it.
List<(Object?, Object?)> _ownAndRow(_Item sheet) => [
  for (final line in _items(sheet))
    if (line['match'] case {'fdc_id': final int id})
      for (final food in _items(line, 'candidates'))
        if (food['fdc_id'] == id)
          (line['kcal_per_100g'], food['kcal_per_100g']),
];

void main() {
  late SaltDatabase db;
  late FixtureProvider provider;

  setUp(() {
    final dir = Directory.systemTemp.createTempSync('salt-kcal-row');
    addTearDown(() => dir.deleteSync(recursive: true));
    db = SaltDatabase.open('${dir.path}/salt.db');
    addTearDown(db.dispose);
    db.upsertSource(slug: 'src', name: 'Test', type: 'book');
    provider = FixtureProvider(pending: pendingSearches);
  });

  int asked() => provider.searchCalls + provider.foodCalls;

  Recipe stored(List<String> raws) {
    final recipe = Recipe(
      id: 'r',
      title: 'r',
      slug: 'r',
      source: const RecipeSource(name: 'Test', type: 'book'),
      ingredients: [
        IngredientGroup(
          items: [
            for (final raw in raws)
              if (parseIngredientLine(raw) case final read)
                IngredientLine(
                  raw: raw,
                  item: read.item,
                  amounts: read.amounts,
                ),
          ],
        ),
      ],
    );
    db.upsertRecipe(recipe, sourceSlug: 'src', contentHash: 'h');
    return recipe;
  }

  test('the matches GET: a figure on each food a line lists, the current '
      "food's the line's own, a sibling's where the totals count one, null "
      'where nothing is known, and no request', () async {
    final recipe = stored([_oil, _salt, _napa]);
    expect(await matchAndCompute(db, provider, recipe), isNull);
    final before = asked();
    final sheet = await matchesBody(db, provider, recipe);
    expect(asked(), before);
    final [oil, salt, napa] = _items(sheet);
    // No energy on either: SR 171413's 884 and SR 169979's 16 are counted.
    expect(_figures(_items(oil, 'candidates')), {748608: 884.0});
    expect(_figures(_items(napa, 'candidates')), {
      2727583: 16.0,
      168572: 12.0,
    });
    // A published 0 is a figure; no calories and nothing to work them out
    // from is none.
    expect(_figures(_items(salt, 'candidates')), {173468: 0.0, 746775: null});
    expect(
      _ownAndRow(sheet),
      [(884.0, 884.0), (0.0, 0.0), (16.0, 16.0)],
    );

    // The line's own figure by the same rule: a person's pick of that salt.
    await applyMatchOverride(db, provider, recipe, 1, {
      'raw': _salt,
      'fdc_id': 746775,
    });
    final picked = await matchesBody(db, provider, recipe);
    expect(_items(picked)[1]['match'], containsPair('fdc_id', 746775));
    expect(_ownAndRow(picked)[1], (null, null));
  });

  test('a sibling no cache holds: null on the row and on the line, and it is '
      'not asked for', () async {
    final recipe = stored([_napa]);
    // The answer alone, as before a compute has read the food's sibling.
    await searchCandidates(db, provider, 'napa cabbage');
    db.upsertIngredientMatch(
      const IngredientMatchRow(
        recipeId: 'r',
        position: 0,
        raw: _napa,
        fdcId: 2727583,
        description: 'Cabbage, napa, leaf, destemmed, raw',
        dataType: 'Foundation',
        confidence: 0.95,
        grams: null,
        gramSource: null,
        status: 'auto',
      ),
    );
    final before = asked();
    final sheet = await matchesBody(db, provider, recipe);
    expect(_figures(_items(_items(sheet).single, 'candidates')), {
      2727583: null,
      168572: 12.0,
    });
    expect(_ownAndRow(sheet), [(null, null)]);
    expect(asked(), before);
  });

  test(
    'a search by hand: the figures of its foods, worked out from the fat '
    'where USDA gives no calories, for the one request of the search',
    () async {
      final body = await foodSearchBody(db, provider, 'canola oil');
      final figures = _figures(_items(body));
      expect(figures, hasLength(8));
      expect(figures[748278], 9 * 94.5);
      expect(figures[172336], 884.0);
      expect((provider.searchCalls, provider.foodCalls), (1, 0));
    },
  );

  test('a food known from stored answers alone: the first that gives its '
      'calories, on its row and in the label it is saved on', () async {
    // Paniscia (1133). USDA's answer for it lists the hard salami with no
    // calories; its answer for clams, stored later, has them.
    const salami = '6 ounces salami, cut into ¼-inch dice';
    const hard = 2759005;
    final recipe = stored([salami]);
    await searchCandidates(db, provider, 'salami');
    Future<Object?> figure() async => _figures(
      _items(await foodSearchBody(db, provider, 'salami')),
    )[hard];
    expect(knownFood(db, hard)!.nutrientsPer100g, isNotEmpty);
    expect(await figure(), isNull);
    await searchCandidates(db, provider, 'hard-shelled clams');
    expect(await figure(), 417.0);

    await applyMatchOverride(db, provider, recipe, 0, {
      'raw': salami,
      'fdc_id': hard,
    });
    final totals = jsonDecode(db.nutritionFor('r')!.totalsJson!) as _Item;
    expect(totals['energy'], closeTo(4.17 * 170.1, 0.1));
    expect(provider.foodCalls, 0);

    // No answer has the calories of this one: the oldest answer's figures, 12
    // of them, where the later answer has 13.
    await searchCandidates(db, provider, 'rhubarb');
    await searchCandidates(db, provider, 'rhubarb stalks');
    expect(knownFood(db, 2758975)!.nutrientsPer100g, hasLength(12));
  });

  test("a line's own search: the matches GET's foods, figures and all, and "
      'no request beyond the search', () async {
    final recipe = stored([_oil, _salt, _napa]);
    await matchAndCompute(db, provider, recipe);
    final sheet = _items(await matchesBody(db, provider, recipe));
    for (final (position, line) in sheet.indexed) {
      for (final fresh in [false, true]) {
        final (searches, foods) = (provider.searchCalls, provider.foodCalls);
        final body = await foodSearchBody(
          db,
          provider,
          '',
          fresh: fresh,
          line: (recipe: recipe, position: position),
        );
        expect(body['items'], line['candidates'], reason: '${line['raw']}');
        expect(_items(body), everyElement(contains('kcal_per_100g')));
        expect(
          (provider.searchCalls, provider.foodCalls),
          (searches + (fresh ? 1 : 0), foods),
        );
      }
    }
  });

  test("the full record's figure, where it is stored, before the search "
      "answer's", () async {
    await foodSearchBody(db, provider, 'canola oil');
    // STATED synthesized: no recorded food has two energies, so the stored
    // record of the canola 172336 is given another (its real one is 884).
    final record = (await provider.food(172336))!.toJson();
    record['nutrients'] = {...record['nutrients']! as Map, '208': 880.0};
    db.fdcFoodCachePut(172336, jsonEncode(record));
    final body = await foodSearchBody(db, provider, 'canola oil');
    expect(_figures(_items(body))[172336], 880.0);
  });

  test('a typed food keeps its object, in all three answers', () async {
    final recipe = stored([_oil]);
    await matchAndCompute(db, provider, recipe);
    // EXAMPLE INPUT, as a person types a package.
    db.insertTypedFood('Extra-virgin olive oil', '1 Tbsp (14 g)', const {
      'energy': 120,
    });
    for (final foods in [
      _items(
        _items(await matchesBody(db, provider, recipe, forAdmin: true)).single,
        'candidates',
      ),
      _items(await foodSearchBody(db, provider, 'extra-virgin olive oil')),
      _items(
        await foodSearchBody(
          db,
          provider,
          '',
          line: (recipe: recipe, position: 0),
        ),
      ),
    ]) {
      expect(foods.first['data_type'], typedFoodDataType);
      expect(foods.first.keys, [
        'fdc_id',
        'description',
        'data_type',
        'confidence',
      ]);
      expect(foods.last['kcal_per_100g'], 884.0);
    }
  });

  group('corpus recipes', skip: skipIfNoCorpus, () {
    for (final file in [
      '0857-rich-chocolate-bundt-cake.yaml',
      '0005-best-beef-stew.yaml',
      '0410-corn-risotto.yaml',
    ]) {
      test("$file: every line's current food says one figure, on the line and "
          'on its row', () async {
        final recipe = loadCorpusRecipe(file);
        db.upsertRecipe(recipe, sourceSlug: 'src', contentHash: recipe.id);
        expect(await matchAndCompute(db, provider, recipe), isNull);
        final before = asked();
        final pairs = _ownAndRow(await matchesBody(db, provider, recipe));
        expect(asked(), before);
        expect(pairs.length, greaterThan(5));
        for (final (own, row) in pairs) {
          expect(row, own);
          expect(own, isNotNull);
        }
      });
    }
  });
}
