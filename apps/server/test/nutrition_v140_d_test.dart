// Matcher v140, lane D (2026-12-11 — the owner's ruling 5, "Shrimp only"):
// raw shrimp SR 175179 "Crustaceans, shrimp, raw" takes the panel numbers
// it lacks from USDA's other raw-shrimp record, SR 174210 "Crustaceans,
// shrimp, mixed species, raw (may contain additives to retain moisture)" —
// one ordinary line of tool/panel_fills.tsv (grade variant), the table
// regenerated (`panelFills[175179]`). 175179 publishes no fiber (291), no
// sugars (269) and no vitamin D (328): the fill gives 0, 0 and 0.1 µg per
// 100 g, USDA's own; every number 175179 publishes stays its own. Tri-tip,
// lamb, Italian sausage and every other record without vitamin D stay
// refused.
//
// Real corpus recipes over the recorded real FDC answers (FixtureProvider),
// the food cache seeded with every foods.json detail (the v132 / v134
// harness). Each figure equals the cache-only replay's (rp43 on the lane D
// tree over the v139 library); the base value is quoted beside it.
// Corpus-backed tests skip without SALT_CORPUS_DIR; every corpus read sits
// in setUpAll. SYNTHESIZED: nothing.

import 'dart:convert';
import 'dart:io';

import 'package:logging/logging.dart';
import 'package:salt_server/src/config.dart';
import 'package:salt_server/src/db/salt_database.dart';
import 'package:salt_server/src/handlers/nutrition_handlers.dart';
import 'package:salt_server/src/nutrition/engine.dart';
import 'package:salt_server/src/nutrition/provider.dart';
import 'package:test/test.dart';

import 'support/corpus.dart';
import 'support/fdc_fixtures.dart';

const _cocktail = '0285-shrimp-cocktail.yaml';
const _steakTips = '0583-grilled-steak-tips.yaml';

final Map<String, dynamic> _foods =
    jsonDecode(File('test/fixtures/fdc/foods.json').readAsStringSync())
        as Map<String, dynamic>;

FdcFood _food(int id) =>
    FdcFood.fromJson(_foods['$id'] as Map<String, dynamic>);

Future<String> _compute(
  SaltDatabase db,
  NutritionProvider provider,
  String file,
) async {
  final r = loadCorpusRecipe(file);
  db.upsertRecipe(r, sourceSlug: 'src', contentHash: contentHashOf(r));
  final stored = db.recipeByIdOrSlug(r.id)!.recipe;
  expect(await matchAndCompute(db, provider, stored), isNull, reason: file);
  return r.id;
}

SaltDatabase _open() {
  final dir = Directory.systemTemp.createTempSync('salt-v140d-');
  final db = SaltDatabase.open(
    ServerConfig(
      dataDir: dir.path,
      logLevel: Level.WARNING,
      trustProxy: false,
    ).dbPath,
  )..upsertSource(slug: 'src', name: 'Test', type: 'book');
  for (final MapEntry(:key, :value) in _foods.entries) {
    if (value is Map<String, dynamic>) {
      db.fdcFoodCachePut(int.parse(key), jsonEncode(value));
    }
  }
  addTearDown(() {
    db.dispose();
    dir.deleteSync(recursive: true);
  });
  return db;
}

/// The stored per-serving amount of [key] on [id].
Object? _amount(SaltDatabase db, String id, String key) =>
    ((jsonDecode(db.nutritionFor(id)!.nutrientsJson)
            as Map<String, dynamic>)[key]
        as Map<String, dynamic>?)?['amount'];

/// The stored six sums of [key] on [id], each to 4 places.
Map<String, String> _sums(SaltDatabase db, String id, String key) => {
  for (final MapEntry(:key, :value)
      in ((jsonDecode(db.nutritionFor(id)!.lineSumsJson!)
                  as Map<String, dynamic>)[key]
              as Map<String, dynamic>)
          .entries)
    key: (value as num).toStringAsFixed(4),
};

/// The GET's per-serving entry of [key] on [id] (the shares the app reads).
Map<String, dynamic>? _get(SaltDatabase db, String id, String key) =>
    ((nutritionBody(db, db.recipeByIdOrSlug(id)!.recipe, forAdmin: true)
                as Map<String, dynamic>)['per_serving']
            as Map<String, dynamic>)[key]
        as Map<String, dynamic>?;

void main() {
  test('D: withPanelFill on the recorded raw shrimp 175179 writes 174210’s '
      'vitamin D 0.1, fiber 0 and sugars 0 (base: none of the three), and '
      'leaves every number 175179 publishes its own', () {
    final own = _food(175179);
    for (final n in ['328', '324', '291', '269', '269.3']) {
      expect(own.nutrientsPer100g.containsKey(n), isFalse, reason: n);
    }
    final filled = withPanelFill(own)!.nutrientsPer100g;
    expect(
      {
        for (final n in ['328', '291', '269']) n: filled[n],
      },
      {'328': 0.1, '291': 0.0, '269': 0.0},
    );
    // NEIGHBOUR: the own's published numbers (174210 reads protein 13.61,
    // sodium 566, energy 71, cholesterol 126 — none is written).
    for (final MapEntry(:key, :value) in own.nutrientsPer100g.entries) {
      expect(filled[key], value, reason: key);
    }
    expect(
      [filled['208'], filled['203'], filled['307'], filled['601']],
      [85.0, 20.1, 119.0, 161.0],
    );
    expect(filled.length, own.nutrientsPer100g.length + 3);
  });

  group('the library (real recipes)', skip: skipIfNoCorpus, () {
    late SaltDatabase db;
    late String cocktail;
    late String steakTips;

    setUpAll(() async {
      db = _open();
      final provider = FixtureProvider(pending: pendingSearches);
      cocktail = await _compute(db, provider, _cocktail);
      steakTips = await _compute(db, provider, _steakTips);
    });

    test('D: shrimp-cocktail (367.41 g of 175179 on row 0) — vitamin D a '
        'serving 0.0 → 0.09 µg, its line no longer unread (base '
        'unread_share 0.4017, the app\'s "not known") and borrowed whole '
        '(filled_share 1.0)', () {
      expect(db.ingredientMatchesFor(cocktail).first.fdcId, 175179);
      expect(_amount(db, cocktail, 'vitamin_d'), 0.09);
      // Base: u 367.4095, f 0, a 0, fg 0, hg 547.2027.
      expect(_sums(db, cocktail, 'vitamin_d'), {
        'u': '0.0000',
        'b': '914.6122',
        'f': '0.3674',
        'a': '0.3674',
        'fg': '367.4095',
        'hg': '914.6122',
      });
      final entry = _get(db, cocktail, 'vitamin_d')!;
      expect(entry.containsKey('unread_share'), isFalse);
      expect(entry['filled_share'], 1.0);
    });

    test('D: shrimp-cocktail — fiber and sugars amounts do not move (the '
        'fill is 0.0); their borrowed grams gain the shrimp (base fg 0, hg '
        '547.2027 / 547.0527); kcal, sodium and protein unchanged', () {
      expect(_amount(db, cocktail, 'fiber'), 0.63);
      expect(_amount(db, cocktail, 'sugars'), 15.62);
      expect(_sums(db, cocktail, 'fiber'), {
        'u': '0.0000',
        'b': '84.5721',
        'f': '0.0000',
        'a': '2.5263',
        'fg': '367.4095',
        'hg': '914.6122',
      });
      expect(_sums(db, cocktail, 'sugars'), {
        'u': '0.1025',
        'b': '84.5721',
        'f': '0.0000',
        'a': '62.4894',
        'fg': '367.4095',
        'hg': '914.4622',
      });
      final n = db.nutritionFor(cocktail)!;
      expect(
        (
          n.caloriesPerServing!.toStringAsFixed(2),
          _amount(db, cocktail, 'sodium'),
          _amount(db, cocktail, 'protein'),
        ),
        ('205.52', 776.61, 19.43),
      );
    });

    test('D NEIGHBOUR: grilled-steak-tips counts tri-tip 168736 (refused, '
        'no table entry) and no shrimp — its vitamin D line stays wholly '
        'unread (the app\'s "not known")', () {
      expect(
        db.ingredientMatchesFor(steakTips).map((m) => m.fdcId),
        isNot(contains(175179)),
      );
      expect(_amount(db, steakTips, 'vitamin_d'), isNull);
      expect(_sums(db, steakTips, 'vitamin_d'), {
        'u': '907.1840',
        'b': '907.1840',
        'f': '0.0000',
        'a': '0.0000',
        'fg': '0.0000',
        'hg': '0.0000',
      });
      expect(_get(db, steakTips, 'vitamin_d')!['unread_share'], 1.0);
      expect(
        db.nutritionFor(steakTips)!.caloriesPerServing!.toStringAsFixed(2),
        '394.63',
      );
    });
  });
}
