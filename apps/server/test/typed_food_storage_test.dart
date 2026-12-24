// Typed-in nutrition, step I: the storage of foods typed from their packages
// (migration 025, the `typed_foods` methods of SaltDatabase). The CHECKs of
// the table itself are pinned in migration_upgrade_test.dart.
//
// The package figures and servings are EXAMPLE INPUT, as a person types it;
// not a real package's. The recipes are real, the committed copies in
// fixtures/contract-recipes/v44.json, so the file needs no corpus. The match
// rows are written by hand on their real lines, with the key and the USDA
// record the engine gives those lines: no engine code is under test here.

import 'dart:convert';
import 'dart:io';

import 'package:salt_server/src/db/salt_database.dart';
import 'package:salt_server/src/nutrition/provider.dart';
import 'package:salt_shared/salt_shared.dart';
import 'package:sqlite3/sqlite3.dart' show SqliteException;
import 'package:test/test.dart';

const _source = 'atk-tv-2023';
const _pork = '$_source-0601-grilled-glazed-pork-tenderloin-roast';
const _miso = '$_pork#Miso Glaze';
const _hoisin = '$_pork#Sweet and Spicy Hoisin Glaze';
const _satay = '$_pork#Satay Glaze';
const _pie = '$_source-0987-pumpkin-pie';

/// "Ginger root, raw", what the engine gives every ginger line below.
const _usdaGinger = 169231;

const _tbsp = '1 Tbsp (15 g)';
const Map<String, double> _figures = {'energy': 15, 'fat': 0, 'sodium': 390};

void main() {
  late Directory dir;
  late SaltDatabase db;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('salt-typed-storage-');
    db = SaltDatabase.open('${dir.path}/salt.db')
      ..upsertSource(slug: _source, name: 'ATK', type: 'epub');
    final docs = [
      for (final entry
          in jsonDecode(
                File(
                  'test/fixtures/contract-recipes/v44.json',
                ).readAsStringSync(),
              )
              as List<dynamic>)
        entry as Map<String, dynamic>,
    ];
    for (final id in [_pork, _pie]) {
      final slug = id.substring('$_source-0000-'.length);
      final doc = docs.singleWhere(
        (d) => '$_source-${d['corpus_file']}' == '$id.yaml',
      );
      db.upsertRecipe(
        RecipeMapper.fromMap({
          ...doc['recipe'] as Map<String, dynamic>,
          'id': id,
          'slug': slug,
          'source': {'name': 'ATK', 'type': 'epub'},
        }),
        sourceSlug: _source,
        contentHash: id,
      );
    }
  });

  tearDown(() {
    db.dispose();
    dir.deleteSync(recursive: true);
  });

  /// Writes a match row; [food] null: `unmatched`'s shape.
  void row(
    String recipe,
    int position,
    String raw,
    String key, {
    required String status,
    int? food,
    String? description,
  }) => db.upsertIngredientMatch(
    IngredientMatchRow(
      recipeId: recipe,
      position: position,
      raw: raw,
      fdcId: food,
      description: description,
      dataType: null,
      confidence: 1,
      grams: null,
      gramSource: null,
      status: status,
      itemKey: key,
    ),
  );

  void decide(String key, int food, String description) => db.putDecision(
    itemKey: key,
    item: key,
    fdcId: food,
    description: description,
    dataType: typedFoodDataType,
    decidedBy: null,
  );

  String? nameOn(String recipe, int position) => db
      .ingredientMatchesFor(recipe)
      .singleWhere((r) => r.position == position)
      .description;

  test('a typed id lies above the base; no USDA id and no null does', () {
    expect(isTypedFoodId(null), isFalse);
    expect(isTypedFoodId(_usdaGinger), isFalse);
    expect(isTypedFoodId(typedFoodIdBase), isFalse);
    expect(isTypedFoodId(typedFoodIdBase + 1), isTrue);
    expect(isTypedFoodId(0x7fffffff), isTrue);
  });

  test('a typed food is read back as typed, also after a reopen: an empty '
      'box absent, a typed 0 as 0; the ids run up from the first', () {
    expect(db.typedFoods(), isEmpty);
    final curry = db.insertTypedFood('Red curry paste', _tbsp, _figures);
    final bay = db.insertTypedFood('Old Bay seasoning', '¼ tsp (0.6 g)', {
      'energy': 0,
      'sodium': 140.5,
    });
    expect((curry, bay), (typedFoodIdBase + 1, typedFoodIdBase + 2));

    db.dispose();
    db = SaltDatabase.open('${dir.path}/salt.db');
    final food = db.typedFood(curry)!;
    expect(
      (food.id, food.name, food.serving),
      (curry, 'Red curry paste', _tbsp),
    );
    expect(food.figures, _figures);
    expect(food.figures.containsKey('carbs'), isFalse);
    expect(db.typedFood(bay)!.figures, {'energy': 0.0, 'sodium': 140.5});
    expect(db.typedFood(typedFoodIdBase), isNull);
    // By name.
    expect(db.typedFoods().map((f) => f.id), [bay, curry]);
  });

  test('a food without Calories is refused by the table itself', () {
    expect(
      () => db.insertTypedFood('Red curry paste', _tbsp, {'fat': 0}),
      throwsA(isA<SqliteException>()),
    );
    expect(db.typedFoods(), isEmpty);
  });

  test('the twin is the food equal in serving and every figure, in any order '
      'of the figures, and in name but for capitals and extra spaces', () {
    final id = db.insertTypedFood('Red curry paste', _tbsp, _figures);
    int? twin({
      String name = 'Red curry paste',
      String serving = _tbsp,
      Map<String, double> figures = _figures,
    }) => db.twinTypedFood(name, serving, figures);
    expect(twin(), id);
    expect(twin(figures: {'sodium': 390, 'fat': 0, 'energy': 15}), id);
    expect(twin(name: ' red  Curry paste'), id);
    expect(twin(name: 'Redcurry paste'), isNull);
    expect(twin(serving: '1 Tbsp (16 g)'), isNull);
    expect(twin(figures: {..._figures, 'sodium': 391}), isNull);
    // Not known is not 0.
    expect(twin(figures: {'energy': 15, 'sodium': 390}), isNull);
    expect(twin(figures: {..._figures, 'carbs': 0}), isNull);
  });

  test('an edit rewrites the food and both copies of its name, on no other '
      'food; the memos and the running writers can see it', () {
    final id = db.insertTypedFood('Red curry paste', _tbsp, _figures);
    final other = db.insertTypedFood('Ginger', '1 tsp (2 g)', {'energy': 2});
    row(
      _satay,
      1,
      '1 tablespoon red curry paste',
      'red curry paste',
      status: 'overridden',
      food: id,
      description: 'Red curry paste',
    );
    row(
      _satay,
      3,
      '½ teaspoon grated fresh ginger',
      'ginger',
      status: 'overridden',
      food: other,
      description: 'Ginger',
    );
    decide('red curry paste', id, 'Red curry paste');
    decide('ginger', other, 'Ginger');
    expect(db.typedFoodEdits, 0, reason: 'an insert is no edit');

    final writes = db.fdcCacheWrites;
    db.updateTypedFood(id, 'Thai red curry paste', '1 Tbsp (16 g)', {
      'energy': 20,
    });
    final food = db.typedFood(id)!;
    expect(
      (food.name, food.serving),
      ('Thai red curry paste', '1 Tbsp (16 g)'),
    );
    expect(food.figures, {'energy': 20.0});
    expect(nameOn(_satay, 1), 'Thai red curry paste');
    expect(
      db.decisionFor('red curry paste')!.description,
      'Thai red curry paste',
    );
    expect(db.typedFood(other)!.name, 'Ginger');
    expect(nameOn(_satay, 3), 'Ginger');
    expect(db.decisionFor('ginger')!.description, 'Ginger');
    expect(db.fdcCacheWrites, writes + 1);
    expect(db.typedFoodEdits, 1);
  });

  test('a new typed food counts as a cache write (the memos read it)', () {
    final writes = db.fdcCacheWrites;
    db.insertTypedFood('Red curry paste', _tbsp, _figures);
    expect(db.fdcCacheWrites, writes + 1);
  });

  group('the recipes an edit recomputes', () {
    late int id;

    setUp(() {
      id = db.insertTypedFood('Ginger', '1 tsp (2 g)', {'energy': 2});
      // Every ginger line of the two recipes, on its own USDA match.
      for (final (recipe, position, raw) in [
        (_miso, 6, '¼ teaspoon grated fresh ginger'),
        (_hoisin, 2, '1 teaspoon grated fresh ginger'),
        (_satay, 3, '½ teaspoon grated fresh ginger'),
        (_pie, 9, '2 teaspoons grated or minced fresh ginger'),
      ]) {
        row(recipe, position, raw, 'ginger', status: 'auto', food: _usdaGinger);
      }
    });

    test('none for a food nothing stands on', () {
      expect(db.recipesToRecomputeFor(id), isEmpty);
    });

    test('each with a row on the food, whatever its status and its key', () {
      for (final status in ['auto', 'confirmed', 'overridden', 'skipped']) {
        row(
          _miso,
          6,
          '¼ teaspoon grated fresh ginger',
          'ginger',
          status: status,
          food: id,
        );
        expect(db.recipesToRecomputeFor(id), [_miso], reason: status);
      }
    });

    test('and each whose undecided line is decided on it but stands on its '
        'own USDA match, or on none; never a person’s own row', () {
      decide('ginger', id, 'Ginger');
      row(
        _satay,
        3,
        '½ teaspoon grated fresh ginger',
        'ginger',
        status: 'unmatched',
      );
      row(
        _pie,
        9,
        '2 teaspoons grated or minced fresh ginger',
        'ginger',
        status: 'overridden',
        food: _usdaGinger,
      );
      expect(db.recipesToRecomputeFor(id), [_miso, _satay, _hoisin]);
      row(
        _pie,
        9,
        '2 teaspoons grated or minced fresh ginger',
        'ginger',
        status: 'skipped',
        food: _usdaGinger,
      );
      expect(db.recipesToRecomputeFor(id), isNot(contains(_pie)));
    });

    test('and one whose undecided line is the 0 g sub-recipe row (a marked '
        'count the old serving could not weigh); on no other rule row', () {
      decide('ginger', id, 'Ginger');
      for (final note in engineRuleNotes) {
        row(
          _pie,
          9,
          '2 teaspoons grated or minced fresh ginger',
          'ginger',
          status: 'confirmed',
          description: note,
        );
        expect(
          db.recipesToRecomputeFor(id).contains(_pie),
          note == engineRuleNotes.first,
          reason: note,
        );
      }
      // A person's own confirm of a food under that name is theirs.
      row(
        _pie,
        9,
        '2 teaspoons grated or minced fresh ginger',
        'ginger',
        status: 'confirmed',
        food: _usdaGinger,
        description: engineRuleNotes.first,
      );
      expect(db.recipesToRecomputeFor(id), isNot(contains(_pie)));
    });

    test('not one whose ingredient is decided on another typed food; one with '
        'two such lines once', () {
      final other = db.insertTypedFood('Rice vinegar', _tbsp, {'energy': 3});
      decide('rice vinegar', other, 'Rice vinegar');
      row(
        _miso,
        5,
        '1 teaspoon rice vinegar',
        'rice vinegar',
        status: 'auto',
        food: other,
      );
      expect(db.recipesToRecomputeFor(other), [_miso]);
      expect(db.recipesToRecomputeFor(id), isEmpty);
      decide('ginger', id, 'Ginger');
      // Miso's ginger on the food AND decided on it.
      row(
        _miso,
        6,
        '¼ teaspoon grated fresh ginger',
        'ginger',
        status: 'auto',
        food: id,
      );
      expect(db.recipesToRecomputeFor(id), [_miso, _satay, _hoisin, _pie]);
    });
  });
}
