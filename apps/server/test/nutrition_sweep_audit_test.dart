import 'dart:convert';
import 'dart:io';

import 'package:logging/logging.dart';
import 'package:salt_server/src/config.dart';
import 'package:salt_server/src/db/salt_database.dart';
import 'package:salt_server/src/handlers/nutrition_handlers.dart';
import 'package:salt_server/src/nutrition/engine.dart';
import 'package:salt_server/src/nutrition/grams.dart';
import 'package:salt_server/src/nutrition/matcher.dart';
import 'package:salt_server/src/nutrition/provider.dart';
import 'package:salt_server/src/services/import_service.dart';
import 'package:salt_shared/salt_shared.dart';
import 'package:test/test.dart';

import 'support/applied.dart';
import 'support/corpus.dart';
import 'support/fdc_fixtures.dart';

/// The recorded provider, recording what it is asked.
class _Recording implements NutritionProvider {
  final FixtureProvider inner = FixtureProvider();
  final List<String> searched = [];
  final List<int> fetched = [];

  /// Every detail 404s — a superseded record (negative path).
  bool detail404 = false;

  /// Every call throws, as with no key set or the hourly budget spent.
  bool down = false;

  @override
  Future<List<FdcCandidate>> search(String query) {
    searched.add(query);
    if (down) {
      throw const NutritionProviderException('budget used up');
    }
    return inner.search(query);
  }

  @override
  Future<FdcFood?> food(int fdcId) async {
    fetched.add(fdcId);
    if (down) {
      throw const NutritionProviderException('budget used up');
    }
    return detail404 ? null : inner.food(fdcId);
  }
}

/// Changes from the 2026-09-26 sweep audit (plan items 2, 3b, 4, 5, 6),
/// pinned on real corpus lines.
void main() {
  group('matcher v5 on real corpus items', () {
    test('a second amount left in the item leaves the query and the key', () {
      // '½ cup plus 2 tablespoons extra-virgin olive oil'
      expect(
        normalizeItem('plus 2 tablespoons extra-virgin olive oil'),
        'extra-virgin olive oil',
      );
      // '3 tablespoons plus 2 teaspoons kosher salt' matched pickles.
      expect(itemKeyFor('plus 2 teaspoons kosher salt'), 'kosher salt');
      // '2 teaspoons minced fresh thyme or ½ teaspoon dried': B's own amount
      // goes, B stays.
      expect(
        normalizeItem('fresh thyme or 1/2 teaspoon dried'),
        'thyme or dried',
      );
      // '¼ teaspoon finely grated lemon zest plus ½ teaspoon juice'
      expect(
        normalizeItem('finely grated lemon zest plus 1/2 teaspoon juice'),
        'lemon zest',
      );
      // '1 teaspoon grated zest plus 1 tablespoon juice from 1 lemon': the
      // fruit is named before the second amount is cut.
      expect(
        normalizeItem('grated zest plus 1 tablespoon juice from 1 lemon'),
        'lemon zest',
      );
      // '1 teaspoon juice from 1 lemon or 1 teaspoon champagne vinegar'
      expect(
        normalizeItem('juice from 1 lemon or 1 teaspoon champagne vinegar'),
        'lemon juice or champagne vinegar',
      );
      // '¼ cup plus 1 tablespoon juice from 2 to 3 lemons, spent halves
      // reserved' (0286): the moved fruit is not a food ahead of the leading
      // amount — lemon juice, not the whole-lemon key.
      const juice = 'plus 1 tablespoon juice from 2 to 3 lemons';
      expect(normalizeItem(juice), 'lemon juice');
      expect(itemKeyFor(juice), 'lemon juice');
      expect(itemKeyFor(juice), isNot(itemKeyFor('lemons')));
      // '1 teaspoon cornstarch dissolved in 1 teaspoon water' (0673),
      // '½ teaspoon instant espresso powder mixed with 1 tablespoon water'
      // (0930): the dangling connector goes with the cut, and so does the
      // participle before it (audit 3, N8: both base queries are cached).
      expect(
        normalizeItem('cornstarch dissolved in 1 teaspoon water'),
        'cornstarch',
      );
      expect(
        normalizeItem('instant espresso powder mixed with 1 tablespoon water'),
        'instant espresso powder',
      );
      // '1 teaspoon plus 2 pinches table salt, divided' (0049).
      expect(normalizeItem('plus 2 pinches table salt'), 'table salt');
      // 'Small pinch cayenne pepper' (0301): a measure word with no number
      // before it is not an amount — but it is no food either: leading, it
      // leaves the item (matcher v8).
      expect(normalizeItem('Small pinch cayenne pepper'), 'cayenne pepper');
    });

    test('"A or <amount> B" drops only the amount: B is a food', () {
      for (final (item, expected) in [
        // '5 tablespoons masa harina or 3 tablespoons cornstarch' (0495)
        (
          'masa harina or 3 tablespoons cornstarch',
          'masa harina or cornstarch',
        ),
        // '… crushed saltines (about 16) or quick oatmeal or 1⅓ cups fresh
        // bread crumbs' (0306)
        (
          'crushed saltines (about 16) or quick oatmeal or 1 1/3 cups fresh '
              'bread crumbs',
          'saltines or quick oatmeal or bread crumbs',
        ),
        // '1 pound fresh Chinese noodles or 8 ounces dried linguine' (0540)
        (
          'fresh Chinese noodles or 8 ounces dried linguine',
          'chinese noodles or dried linguine',
        ),
      ]) {
        expect(normalizeItem(item), expected, reason: item);
      }
    });

    test('a number that is not an amount stays', () {
      for (final item in [
        '85 or 93 percent lean ground turkey',
        '93 percent lean ground beef',
        'whole or 2 percent low-fat milk',
      ]) {
        expect(normalizeItem(item), item, reason: item);
      }
      // '1 large egg plus 1 large yolk': no measure word, no cut.
      expect(normalizeItem('large egg plus 1 large yolk'), 'egg 1 yolk');
    });

    test('equipment is not food; "pan" and "chips" alone are', () {
      for (final item in [
        'Wooden skewers',
        '12-inch metal skewers',
        '36-inch square cheesecloth',
        'wood chips',
        '(13 by 9-inch) disposable aluminum roasting pan',
        // '4 (2-inch) wood chunks' (0587), '2 wood chunks soaked in water …'
        // (0646)
        '(2-inch) wood chunks',
        'wood chunks',
      ]) {
        expect(isNonFood(normalizeItem(item)), isTrue, reason: item);
      }
      for (final item in [
        'pan sauce (optional; recipes follow)',
        'Giblet Pan Gravy (recipe follows)',
        'Pan-Seared Steaks (this page)',
        'tortilla chips',
      ]) {
        expect(isNonFood(normalizeItem(item)), isFalse, reason: item);
      }
    });

    test('"A or B" searches A only when A is a known query, never an '
        'adjective', () {
      bool always(String _) => true;
      bool never(String _) => false;
      // 'brandy' is a rewrite target: a food noun, cached or not.
      expect(leftAlternative('brandy or dry sherry', never), 'brandy');
      expect(leftAlternative('pecans or walnuts', always), 'pecans');
      // 'pecans' is a rewrite target since matcher v21 ('whole pecans or
      // walnuts'): a food noun, cached or not, as 'brandy' is. An A that
      // is neither cached nor in the rewrite table is no known query.
      expect(leftAlternative('pecans or walnuts', never), 'pecans');
      expect(leftAlternative('pistachios or almonds', never), isNull);
      // A one-word A before a longer B shares B's noun — even when that
      // word is itself a cached query (the snapshot held 'chicken', 'dark',
      // 'light' and 'sweetened').
      for (final item in [
        'green or brown lentils',
        'chicken or vegetable broth',
        'sweetened or unsweetened dried cranberries',
        normalizeItem('semisweet or bittersweet chocolate'),
      ]) {
        expect(leftAlternative(item, always), isNull, reason: item);
      }
      // A rewrite phrase splits: parsley is a rewrite target.
      expect(
        leftAlternative(normalizeItem('fresh parsley or basil leaves'), never),
        'parsley',
      );
      // A rewrite KEY splits too, uncached: '1 pound ziti or other short
      // tubular pasta' (0367) — a one-word A that is a food noun, not an
      // adjective — and '1 pound linguine or spaghetti' (0337).
      expect(
        leftAlternative('ziti or other short tubular pasta', never),
        'ziti',
      );
      expect(leftAlternative('linguine or spaghetti', never), 'linguine');
      // Nothing after the "or": no alternative to split from (a hand-edited
      // item; the corpus has none — negative path).
      expect(leftAlternative('brandy or', always), isNull);
    });
  });

  test('a line whose own words were never searched reads the answer stored '
      "under its key's words — zero FDC calls, ranked under its own", () async {
    final tmp = Directory.systemTemp.createTempSync('salt-sibling');
    addTearDown(() => tmp.deleteSync(recursive: true));
    final db = SaltDatabase.open('${tmp.path}/salt.db');
    addTearDown(db.dispose);
    final provider = _Recording();
    // The recorded answer for 'garlic cloves', stored under the key form.
    final answer = await provider.inner.search('garlic cloves');
    db.fdcSearchCachePut(
      'garlic clove',
      jsonEncode([for (final hit in answer) hit.toJson()]),
    );
    // Garlic and Olive Oil Mashed Potatoes.
    const line = IngredientLine(
      raw:
          '5 medium garlic cloves, minced or pressed through a garlic press '
          '(about 5 teaspoons)',
      item: 'medium garlic cloves',
    );
    expect(
      lineSearchFor(db, 'garlic cloves', 'garlic clove'),
      (query: 'garlic cloves', answer: 'garlic clove'),
    );
    final expected = [
      for (final c in rankCandidates('garlic cloves', answer).take(8))
        (c.candidate.fdcId, c.confidence),
    ];
    for (final cacheOnly in [true, false]) {
      final ranked = await candidatesForLine(
        db,
        provider,
        line,
        cacheOnly: cacheOnly,
      );
      expect(
        [
          for (final c in ranked) (c.candidate.fdcId, c.confidence),
        ],
        expected,
        reason: 'cacheOnly: $cacheOnly',
      );
    }
    expect(provider.searched, isEmpty);
    expect(
      db.fdcSearchCacheGet('garlic cloves'),
      isNull,
      reason: 'the answer is read, not copied: new rows are FDC requests',
    );
  });

  group('the engine on real corpus recipes', skip: skipIfNoCorpus, () {
    late Directory tempDir;
    late SaltDatabase db;
    late _Recording provider;
    late Map<String, Recipe> recipes;

    setUpAll(() async {
      tempDir = Directory.systemTemp.createTempSync('salt-sweep-audit');
      final config = ServerConfig(
        dataDir: tempDir.path,
        logLevel: Level.WARNING,
        trustProxy: false,
      );
      db = SaltDatabase.open(config.dbPath);
      final sourceRoot = Directory('${tempDir.path}/source')
        ..createSync(recursive: true);
      Directory('${sourceRoot.path}/recipes').createSync();
      const files = {
        'mash': '0000-garlic-and-olive-oil-mashed-potatoes.yaml',
        'tomato': '0013-ultimate-cream-of-tomato-soup.yaml',
        'mujaddara': '0711-mujaddara-rice-and-lentils-with-crispy-onions.yaml',
        'stuffed': '0156-old-fashioned-stuffed-turkey.yaml',
        'julia': '0159-julia-childs-stuffed-turkey-updated.yaml',
        'bundt': '0857-rich-chocolate-bundt-cake.yaml',
      };
      for (final name in files.values) {
        File(
          '$corpusRecipesDir/$name',
        ).copySync('${sourceRoot.path}/recipes/$name');
      }
      importSourceRoot(sourceRootPath: sourceRoot.path, db: db, config: config);
      recipes = {
        for (final entry in files.entries)
          entry.key: db
              .recipeByIdOrSlug(
                entry.value.substring(5, entry.value.length - 5),
              )!
              .recipe,
      };
      provider = _Recording();
      // The recorded 'garlic cloves' answer under the key form only.
      final garlic = await provider.inner.search('garlic cloves');
      db
        ..fdcSearchCachePut(
          'garlic clove',
          jsonEncode([for (final hit in garlic) hit.toJson()]),
        )
        // 'green' as a cached query (FDC answered nothing): only the
        // adjective guard keeps "green or brown lentils" whole.
        ..fdcSearchCachePut('green', '[]');
      for (final recipe in recipes.values) {
        await matchAndCompute(db, provider, recipe);
      }
    });

    tearDownAll(() {
      db.dispose();
      tempDir.deleteSync(recursive: true);
    });

    (IngredientLine, IngredientMatchRow) rowOf(String recipe, String raw) {
      final lines = nutritionLines(recipes[recipe]!);
      final position = lines.indexWhere((line) => line.raw == raw);
      expect(position, isNonNegative, reason: raw);
      return (
        lines[position],
        db
            .ingredientMatchesFor(recipes[recipe]!.id)
            .firstWhere((row) => row.position == position),
      );
    }

    test('equipment is a confirmed zero and never searched', () {
      for (final (recipe, raw) in [
        ('stuffed', '1 36-inch square cheesecloth, folded in quarters'),
        ('julia', 'Wooden skewers'),
      ]) {
        final (_, row) = rowOf(recipe, raw);
        expect(row.status, 'confirmed', reason: raw);
        expect(row.fdcId, isNull);
        expect(row.description, 'Equipment — not food, counts as zero');
      }
      expect(
        provider.searched.where(
          (q) => q.contains('cheesecloth') || q.contains('skewer'),
        ),
        isEmpty,
      );
    });

    test('no query carries a second amount', () {
      final (_, salt) = rowOf(
        'stuffed',
        '3 tablespoons plus 2 teaspoons kosher salt',
      );
      expect(salt.itemKey, 'kosher salt');
      expect(provider.searched, contains('extra-virgin olive oil'));
      expect(
        provider.searched.where(
          (q) => RegExp(r'\d+ (teaspoon|tablespoon|cup)').hasMatch(q),
        ),
        isEmpty,
      );
    });

    test('"brandy or dry sherry" searches brandy; "green or brown lentils" '
        'never splits on its adjective', () async {
      final (_, brandy) = rowOf('tomato', '2 tablespoons brandy or dry sherry');
      final top = rankCandidates(
        'brandy',
        await provider.inner.search('brandy'),
      ).first;
      expect(brandy.fdcId, top.candidate.fdcId);
      expect(brandy.confidence, top.confidence);
      expect(brandy.itemKey, 'brandy or dry sherry', reason: 'key unchanged');
      expect(provider.searched, isNot(contains('brandy or dry sherry')));
      final body = await matchesBody(db, provider, recipes['tomato']!);
      final item = (body['items']! as List)
          .cast<Map<String, Object?>>()
          .firstWhere(
            (i) => i['raw'] == '2 tablespoons brandy or dry sherry',
          );
      expect(item['candidates_query'], 'brandy');
      expect(item['candidates_cached_at'], isNotNull);

      // Since matcher v21 the phrase is rewritten to its noun, 'lentils';
      // the adjective guard still never searches 'green' (leftAlternative
      // above).
      expect(provider.searched, contains('lentils'));
      expect(provider.searched, isNot(contains('green or brown lentils')));
      expect(provider.searched, isNot(contains('green')));
    });

    test('a plural line is served by its key-form sibling', () async {
      final (_, garlic) = rowOf(
        'mash',
        '5 medium garlic cloves, minced or pressed through a garlic press '
            '(about 5 teaspoons)',
      );
      expect(provider.searched, isNot(contains('garlic cloves')));
      final top = rankCandidates(
        'garlic cloves',
        await provider.inner.search('garlic cloves'),
      ).first;
      expect(garlic.fdcId, top.candidate.fdcId);
      final body = await matchesBody(db, provider, recipes['mash']!);
      final item = (body['items']! as List)
          .cast<Map<String, Object?>>()
          .firstWhere(
            (i) => i['raw'] == garlic.raw,
          );
      expect(item['candidates_query'], 'garlic clove');
      expect(item['candidates'], isNotEmpty);
    });

    test('a food detail is fetched only for portions; no stand-in reaches '
        'fdc_food_cache, yet the totals count every line', () async {
      final bundt = recipes['bundt']!;
      // Every cached food row is FDC's own detail, portions and all — or,
      // where the detail was asked for and 404'd (the recordings hold no
      // detail for it), the search hit: FDC's only record of that food.
      var details = 0;
      for (final row in db.ingredientMatchesFor(bundt.id)) {
        final cached = row.fdcId == null
            ? null
            : db.fdcFoodCacheGet(row.fdcId!);
        if (cached == null) {
          continue;
        }
        final detail = await provider.inner.food(row.fdcId!);
        if (detail == null) {
          expect(provider.fetched, contains(row.fdcId), reason: row.raw);
        } else {
          details += 1;
          expect(cached, jsonEncode(detail.toJson()), reason: row.raw);
        }
      }
      expect(details, isPositive, reason: 'a portion line fetched its food');
      // Weighed lines whose food no other line needed portions from: never
      // fetched, never cached.
      final weighed = [
        for (final row in db.ingredientMatchesFor(bundt.id))
          if (row.gramSource == 'weight' &&
              row.fdcId != null &&
              db.fdcFoodCacheGet(row.fdcId!) == null)
            row,
      ];
      expect(weighed, isNotEmpty);
      for (final row in weighed) {
        expect(provider.fetched, isNot(contains(row.fdcId)), reason: row.raw);
      }
      final lazy = db.nutritionFor(bundt.id)!;
      expect(lazy.caloriesPerServing, isNotNull);

      // A later recompute (a serving-basis change) reads the stand-ins from
      // the cached search hits: no FDC call, so it works with the budget
      // spent, and it still caches none of them.
      final calls = provider.fetched.length + provider.searched.length;
      provider.down = true;
      try {
        recomputeTotals(
          db,
          bundt,
          servingBasis: lazy.servingBasis! * 2,
        );
      } finally {
        provider.down = false;
      }
      expect(provider.fetched.length + provider.searched.length, calls);
      final halved = db.nutritionFor(bundt.id)!;
      expect(halved.matchedCount, lazy.matchedCount);
      expect(
        halved.caloriesPerServing,
        closeTo(lazy.caloriesPerServing! / 2, 0.01),
      );
      for (final row in weighed) {
        expect(db.fdcFoodCacheGet(row.fdcId!), isNull, reason: row.raw);
      }
      recomputeTotals(
        db,
        bundt,
        servingBasis: lazy.servingBasis,
      );
    });

    test('a decision on a stand-in lands with the budget spent: a pick of '
        'the matched food, a confirm, a confirm applied to all', () async {
      final bundt = recipes['bundt']!;
      final standIns = [
        for (final row in db.ingredientMatchesFor(bundt.id))
          if (row.fdcId != null && db.fdcFoodCacheGet(row.fdcId!) == null) row,
      ];
      // Each threw 'budget used up' when apply_to_all re-read the food from
      // FDC (review round 2).
      expect(standIns, isNotEmpty);
      final calls = provider.fetched.length + provider.searched.length;
      provider.down = true;
      try {
        await applyMatchOverride(db, provider, bundt, standIns.first.position, {
          'fdc_id': standIns.first.fdcId,
        });
        for (final row in standIns) {
          final applied = await applyMatchOverride(
            db,
            provider,
            bundt,
            row.position,
            {'confirmed': true, 'apply_to_all': true},
          );
          expect(applied, isNotNull, reason: row.raw);
        }
      } finally {
        provider.down = false;
      }
      expect(provider.fetched.length + provider.searched.length, calls);
      for (final row in standIns) {
        final now = db
            .ingredientMatchesFor(bundt.id)
            .firstWhere((match) => match.position == row.position);
        expect(now.status, 'confirmed', reason: row.raw);
        expect(now.grams, row.grams, reason: row.raw);
        expect(db.fdcFoodCacheGet(row.fdcId!), isNull, reason: row.raw);
      }
    });

    test(
      "a picked hit the line's own answer does not hold still reads "
      'from the cache: the food is found in whichever answer holds it',
      () async {
        final bundt = recipes['bundt']!;
        final (line, _) = rowOf(
          'bundt',
          '1¾ cups (8¾ ounces) unbleached all-purpose flour',
        );
        // The review sheet's own search: a person looks up another flour.
        final hits = await searchCandidates(db, provider, 'whole-wheat flour');
        final own = db.fdcSearchCacheGet(
          lineSearchFor(
            db,
            normalizeItem(line.item ?? line.raw),
            itemKeyFor(line.item ?? line.raw),
          ).answer,
        )!;
        final pick = hits.firstWhere(
          (hit) =>
              !own.contains('{"fdc_id":${hit.candidate.fdcId},') &&
              db.fdcFoodCacheGet(hit.candidate.fdcId) == null,
        );
        final calls = provider.fetched.length + provider.searched.length;
        provider.down = true;
        try {
          final position = nutritionLines(bundt).indexOf(line);
          await applyMatchOverride(db, provider, bundt, position, {
            'fdc_id': pick.candidate.fdcId,
          });
          recomputeTotals(db, bundt, servingBasis: 8);
        } finally {
          provider.down = false;
        }
        // A weighed line: the hit stands in, no detail fetched or cached.
        expect(provider.fetched.length + provider.searched.length, calls);
        expect(db.fdcFoodCacheGet(pick.candidate.fdcId), isNull);
      },
    );

    GramResolution? onDetail(IngredientLine line, FdcFood food) => resolveGrams(
      amounts: line.amounts,
      food: food,
      normalizedItem: normalizeItem(line.item ?? line.raw),
      raw: line.raw,
    );

    test('a volume line takes its grams from the fetched detail, portions '
        'and all', () async {
      final (line, row) = rowOf('mujaddara', '1 teaspoon sugar');
      final detail = (await provider.inner.food(row.fdcId!))!;
      expect(detail.portions, isNotEmpty);
      final expected = onDetail(line, detail)!;
      expect(expected.source, GramSource.portion);
      expect(row.gramSource, 'portion');
      expect(row.grams, expected.grams);
    });

    test('a macro-complete record below a macro-incomplete top hit is the '
        'food', () async {
      final (line, row) = rowOf('mujaddara', '½ teaspoon salt');
      final search = lineSearchFor(
        db,
        normalizeItem(line.item ?? line.raw),
        itemKeyFor(line.item ?? line.raw),
      );
      final top = rankCandidates(
        search.query,
        await provider.inner.search(search.answer),
      ).first.candidate;
      expect(
        top.nutrientsPer100g!.keys,
        isNot(contains('208')),
        reason: 'the Foundation salt record publishes no energy',
      );
      expect(row.fdcId, isNot(top.fdcId));
    });

    test(
      'a pick on a volume line fetches the detail for its portions',
      () async {
        final bundt = recipes['bundt']!;
        final (line, _) = rowOf('bundt', '1 teaspoon table salt');
        final pick = (await provider.inner.search('table salt')).firstWhere(
          (hit) => db.fdcFoodCacheGet(hit.fdcId) == null,
        );
        await applyMatchOverride(
          db,
          provider,
          bundt,
          nutritionLines(bundt).indexOf(line),
          {'fdc_id': pick.fdcId},
        );
        final (_, row) = rowOf('bundt', '1 teaspoon table salt');
        final expected = onDetail(
          line,
          (await provider.inner.food(pick.fdcId))!,
        )!;
        expect(row.fdcId, pick.fdcId);
        expect(row.gramSource, 'portion');
        expect(row.grams, expected.grams);
        expect(db.fdcFoodCacheGet(pick.fdcId), isNotNull);
      },
    );
  });

  test(
    'a superseded food (detail 404) no compute cached still counts when the '
    'totals are recomputed later: its search hit stands in, as before',
    skip: skipIfNoCorpus,
    () async {
      final tmp = Directory.systemTemp.createTempSync('salt-superseded');
      addTearDown(() => tmp.deleteSync(recursive: true));
      final config = ServerConfig(
        dataDir: tmp.path,
        logLevel: Level.WARNING,
        trustProxy: false,
      );
      final db = SaltDatabase.open(config.dbPath);
      addTearDown(db.dispose);
      const name = '0857-rich-chocolate-bundt-cake.yaml';
      Directory('${tmp.path}/source/recipes').createSync(recursive: true);
      File(
        '$corpusRecipesDir/$name',
      ).copySync('${tmp.path}/source/recipes/$name');
      importSourceRoot(
        sourceRootPath: '${tmp.path}/source',
        db: db,
        config: config,
      );
      final bundt = db.recipeByIdOrSlug('rich-chocolate-bundt-cake')!.recipe;
      final provider = _Recording()..detail404 = true;
      await matchAndCompute(db, provider, bundt);
      final fresh = db.nutritionFor(bundt.id)!;

      recomputeTotals(db, bundt);
      final later = db.nutritionFor(bundt.id)!;
      expect(later.matchedCount, fresh.matchedCount);
      expect(later.caloriesPerServing, fresh.caloriesPerServing);
    },
  );

  group('which cached answer a line reads (review of the sweep batch)', () {
    late Directory tmp;
    late SaltDatabase db;
    final fixtures = FixtureProvider();

    setUp(() {
      tmp = Directory.systemTemp.createTempSync('salt-line-search');
      db = SaltDatabase.open('${tmp.path}/salt.db');
    });
    tearDown(() {
      db.dispose();
      tmp.deleteSync(recursive: true);
    });

    Future<String> recorded(String query) async => jsonEncode([
      for (final hit in await fixtures.search(query)) hit.toJson(),
    ]);

    test('an EMPTY cached answer for A is not a known query: '
        '"mirin or sweet sherry" is searched whole', () {
      // '2 tablespoons mirin or sweet sherry' (0524 Chicken Teriyaki). FDC
      // has no mirin record: the sweep cached 'mirin' -> [].
      db.fdcSearchCachePut('mirin', '[]');
      // The empty answer names no A, read as the line's search reads it
      // (engine.dart lineSearchFor's isCached)...
      expect(
        leftAlternative('mirin or sweet sherry', (query) {
          final answer = db.fdcSearchCacheGet(query);
          return answer != null && answer != '[]';
        }),
        isNull,
      );
      // ...and since matcher v31 (Q7 sweet wines, ruled) the line is a
      // rank-as item, read ahead of any alternative: the cached 'sherry'
      // answer under 'wine dessert sweet', flagged.
      expect(
        lineSearchFor(db, 'mirin or sweet sherry', 'mirin or sweet sherry'),
        (query: 'wine dessert sweet', answer: 'sherry'),
      );
      // '6 ounces pancetta or bacon, sliced …' (0332): pancetta (whose
      // answer is [] too) is a rewrite key since matcher v8, so A is searched
      // as its stand-in.
      db.fdcSearchCachePut('pancetta', '[]');
      expect(
        lineSearchFor(db, 'pancetta or bacon', 'pancetta or bacon'),
        (
          query: 'pork cured bacon unprepared',
          answer: 'pork cured bacon unprepared',
        ),
      );
    });

    test('a rewritten line never reads its key-form sibling', () async {
      // '⅛ teaspoon red pepper flakes' (0000): FDC answers the raw phrase
      // with bell peppers — the reason 'red pepper flakes' is rewritten.
      db.fdcSearchCachePut(
        'red pepper flake',
        await recorded('red pepper flakes'),
      );
      final query = searchQueryFor('red pepper flakes');
      expect(query, isNot('red pepper flakes'));
      expect(
        lineSearchFor(db, 'red pepper flakes', 'red pepper flake'),
        (query: query, answer: query),
      );
    });

    test('the left alternative is searched rewritten', () {
      // '1 pound linguine or spaghetti' (0337): 'linguine' is a rewrite key.
      final query = searchQueryFor('linguine');
      expect(query, isNot('linguine'));
      expect(
        lineSearchFor(db, 'linguine or spaghetti', 'linguine or spaghetti'),
        (query: query, answer: query),
      );
    });

    test("the line's own cached answer beats its key-form sibling's", () async {
      // '3 jalapeño chiles, stemmed, seeded, and minced' (Roasted Bone-In
      // Chicken Breasts, 0120): its own words searched, and the key form
      // holding a different (empty) answer. (Thai chiles were the pin until
      // matcher v14 rewrote them.)
      db
        ..fdcSearchCachePut(
          'jalapeno chiles',
          await recorded('jalapeno chiles'),
        )
        ..fdcSearchCachePut('jalapeno chile', '[]');
      expect(
        lineSearchFor(db, 'jalapeno chiles', 'jalapeno chile'),
        (query: 'jalapeno chiles', answer: 'jalapeno chiles'),
      );
      const line = IngredientLine(
        raw: '3 jalapeño chiles, stemmed, seeded, and minced',
        item: 'jalapeño chiles',
      );
      final ranked = await candidatesForLine(
        db,
        _Recording()..down = true,
        line,
        cacheOnly: true,
      );
      expect(ranked, isNotEmpty);
    });

    test("a sibling answer is ranked under the line's own words", () async {
      // Thai chiles (the pin until matcher v8, whose chile credit ranks
      // 'chil' and 'chile' alike) gave way to prunes, prunes (until v12
      // stemmed 'prunes' as 'prune') to cardamom pods, and cardamom pods
      // (rewritten to 'cardamom pods' in v21: a rewritten line never reads
      // its key's answer) to the egg of an egg-plus-yolks line, keyed
      // 'egg plus yolk': under its own word the answer leads with the whole
      // egg, under the key's with the yolk.
      final answer = await fixtures.search('egg');
      db.fdcSearchCachePut('egg plus yolk', await recorded('egg'));
      String top(String query) =>
          rankCandidates(query, answer).first.candidate.description;
      expect(top('egg'), isNot(top('egg plus yolk')));
      // Duchess Potato Casserole (0447), as its file stores it.
      const line = IngredientLine(
        raw: '1 large egg, separated, plus 2 large yolks',
        item: 'large egg',
        prep: 'separated, plus 2 large yolks',
        amounts: [Amount(measure: Measure.count, quantity: '1', primary: true)],
      );
      expect(lineKeyOf(line), 'egg plus yolk');
      for (final cacheOnly in [true, false]) {
        final ranked = await candidatesForLine(
          db,
          _Recording()..down = true,
          line,
          cacheOnly: cacheOnly,
        );
        expect(
          [for (final c in ranked) (c.candidate.fdcId, c.confidence)],
          [
            for (final c in rankCandidates('egg', answer).take(8))
              (c.candidate.fdcId, c.confidence),
          ],
          reason: 'cacheOnly: $cacheOnly',
        );
      }
    });

    test("knownFood reads the line's own answer first: the other answers' "
        'lookup (an indexed one since migration 016) runs only when that '
        'answer lacks the food', () async {
      // '5 medium garlic cloves, minced …' (0000).
      db.fdcSearchCachePut('garlic cloves', await recorded('garlic cloves'));
      const line = IngredientLine(
        raw:
            '5 medium garlic cloves, minced or pressed through a garlic press '
            '(about 5 teaspoons)',
        item: 'medium garlic cloves',
      );
      final id = (await fixtures.search('garlic cloves')).first.fdcId;
      bool scanned() => db.preparedSqlTexts.any(
        (sql) => sql.contains('FROM fdc_search_cache_foods'),
      );
      expect(knownFood(db, id, line: line)?.fdcId, id);
      expect(scanned(), isFalse);
      // No line: the scan is the only way to find it (the seam works).
      expect(knownFood(db, id)?.fdcId, id);
      expect(scanned(), isTrue);
    });

    test('a cached hit with no nutrients is not a food (negative path: the '
        'recorded answer with its top hit stripped)', () async {
      final hits = await fixtures.search('garlic cloves');
      final bare = hits.first;
      db.fdcSearchCachePut(
        'garlic cloves',
        jsonEncode([
          FdcCandidate(
            fdcId: bare.fdcId,
            description: bare.description,
            dataType: bare.dataType,
          ).toJson(),
          for (final hit in hits.skip(1)) hit.toJson(),
        ]),
      );
      const line = IngredientLine(
        raw: '5 medium garlic cloves',
        item: 'medium garlic cloves',
      );
      expect(knownFood(db, bare.fdcId, line: line), isNull);
      expect(knownFood(db, hits[1].fdcId, line: line)?.fdcId, hits[1].fdcId);
    });

    test('an equipment line never reaches FDC from the review sheet', () async {
      final provider = _Recording();
      const line = IngredientLine(
        raw: '4 (2-inch) wood chunks',
        item: '(2-inch) wood chunks',
      );
      expect(await candidatesForLine(db, provider, line), isEmpty);
      expect(provider.searched, isEmpty);
    });
  });

  test("a search hit carries the detail's nutrients rounded to fewer digits: "
      'every recorded food within 1% on energy and the macros', () async {
    final searches =
        jsonDecode(File('test/fixtures/fdc/searches.json').readAsStringSync())
            as Map<String, dynamic>;
    // Every hit of every recorded answer whose detail is recorded too.
    final foods =
        jsonDecode(File('test/fixtures/fdc/foods.json').readAsStringSync())
            as Map<String, dynamic>;
    final provider = FixtureProvider();
    var compared = 0;
    var differ = 0;
    final seen = <int>{};
    for (final query in searches.keys) {
      for (final hit in await provider.search(query)) {
        if (!foods.containsKey('${hit.fdcId}')) {
          continue;
        }
        final detail = await provider.food(hit.fdcId);
        final fromHit = hit.nutrientsPer100g;
        if (detail == null || fromHit == null || !seen.add(hit.fdcId)) {
          continue;
        }
        compared += 1;
        // Over the HIT's numbers only (v123, batch PB1): a detail widened
        // by `tool/fdc_merge_numbers.dart` holds a 269.3 no trimmed hit
        // carries, which is no rounding difference (the union counted 445
        // on the replaced fixtures; the hit's numbers 430, as at v122).
        final numbers = fromHit.keys;
        if (numbers.any((n) => fromHit[n] != detail.nutrientsPer100g[n])) {
          differ += 1;
        }
        for (final number in const ['208', '203', '204', '205']) {
          final a = fromHit[number];
          final b = detail.nutrientsPer100g[number];
          if (a == null || b == null || b == 0) {
            continue;
          }
          expect(
            (a - b).abs() / b.abs(),
            lessThan(0.01),
            reason: '${hit.fdcId} $number: hit $a, detail $b',
          );
        }
      }
    }
    // Light brown sugar (168833): carbohydrate 98.1 in the hit, 98.09 in
    // the detail. Equal is the exception, not the rule.
    // The accuracy batch recorded seven more foods from the sweep snapshot;
    // five are also a recorded search hit (748608, 2759000, 2708167, 170931,
    // 2709794) and three of those differ in some digit. Audit 3 recorded
    // 2644288 (a hit in 'chickpeas') and its 'mustard seeds' answer holds
    // 170929: two more compared, both differ in some digit. The refix
    // recorded 169599 (gelatin, a hit in 'unsweetened'): equal in every digit.
    // Audit 4 recorded tuna (173708), allspice (171315) and lemon (2709168),
    // and a new answer holds half-and-half (2705594) as a hit: all four
    // differ in some digit. Refix 1 recorded thyme (173470), a hit in
    // 'thyme' and 'thyme leaves': it differs too. Checkpoint 5 recorded 25
    // more foods that are also a recorded hit (the juice, egg, peel,
    // sibling and bird records among them): 19 differ in some digit. Its
    // second refix recorded the skinned leg, turkey thigh and skin-on thigh
    // (173619, 174518, 2727567), all recorded hits that differ in some digit.
    // The checkpoint-5 review (matcher v9) recorded 172370, 2709682,
    // 2727583, 748236, 2709215, 2710078 and 172336 and the answers its pins
    // read from snapshot 7: eight more compared, five of them differ in some
    // digit. Its refix recorded every answer the corpus-backed suites ask
    // for from snapshot 7 (no fixture miss passes as FDC's own answer): 47
    // more compared, 32 of them differ in some digit. Checkpoint 6 (matcher
    // v10) recorded its pins' answers from snapshot 8: 9 more compared, 8
    // of them differ in some digit. The checkpoint-6 review (matcher v11)
    // recorded "Mushroom, oyster" (1999627) from snapshot 9, a hit in
    // 'oysters': it differs too. Checkpoint 7 (matcher v12) recorded
    // pickled hot peppers (2710095), avocado (2710824), egg white (747997)
    // and navel oranges (746771) from snapshot 10, and the foods its
    // repointed Indian Curry pin (0567) reads (172231, 2685581, 2707427):
    // seven more compared, four of them differ in some digit. Its review
    // (matcher v13) recorded "Prune, dried" (2709211) and "Pomegranate,
    // raw" (2709267) from snapshot 11, hits in 'prunes' and 'pomegranate
    // seeds', and the fresh ham's pork record (168367) its cured_for_fresh
    // pin reads, and the marjoram, tarragon and chervil spices (170928,
    // 170937, 171318) the R4 herbs now count on: all six differ in some
    // digit. Its second refix recorded "Crackers, whole-wheat" (172749)
    // from snapshot 11 for the Berry Fool pin, a hit in 'whole cloves': it
    // differs too. The sub-recipe refinement recorded "Egg, whole, cooked,
    // hard-boiled" (173424) and "Taco shells, baked" (172800) from snapshot
    // 11, hits in 'hard-cooked eggs' and 'home-fried taco shells': both
    // differ in some digit. Matcher v14 (checkpoint 8's portion fixes)
    // recorded the Pinot Noir, Boston butt, ancho and sun-dried chile
    // records (174835, 167849, 169396, 168570) from snapshot 12, hits in
    // 'red wine', 'pork boston butt lean and fat', 'pepper' and 'thai
    // chiles', and the plums (169949), a hit in 'red plums'; and its
    // rewrites' recorded 'bosc pear' answer holds the Bosc pear (167778):
    // five of the six differ in some digit. Matcher v15 recorded "Champagne
    // punch" (2710675) from snapshot 12 for the paren-volume pin, a hit in
    // 'champagne': equal in every digit. Its leftovers recorded "Hot pepper
    // sauce" (2710093) from snapshot 12 for the unit-only line_amount pin,
    // a hit in 'pepper': equal in every digit. Matcher v17 recorded garlic
    // powder (171325), the fresh hot pepper (2709798), green cabbage
    // (2346407), baby spinach (1999632) and iceberg (2346388) from snapshot
    // 12: four are hits ('garlic', 'pepper', 'green cabbage', 'spinach'),
    // all four differ in some digit. Its second batch recorded the
    // tenderloin roast (171748) for the capped "roast" pin, a hit in 'beef
    // tenderloin': it differs too (the French bread, 2707610, is a hit in
    // no recorded answer). Its live run (snapshot 13) recorded the 13
    // searches and 12 details it fetched, and the answers the v17 pins read
    // (tapioca 169717, spareribs 167853, and four searches): 14 more
    // compared — 12 newly recorded foods and two recorded before that are
    // hits in the new answers ('french bread' 2707610, 'iceberg lettuce'
    // 2346388); all but celery, carrots, napa and iceberg (169988, 170393,
    // 169979, 169248) differ in some digit. Matcher v18 (the density
    // guard) recorded the 12 records its pins read from snapshot 13: seven
    // are hits ('ice cream' 167575 and 168809, 'oil-packed tuna' 169384,
    // 'radishes' 170122, 'ricotta cheese' 171248, 'cream cheese' 173418,
    // 'seedless raspberry jam' 2747675) and all but the radish differ in
    // some digit. Matcher v19 (Run 050's grams) recorded the eight records
    // its pins read from snapshot 13: five are hits ('salt' 2707517,
    // 'sweetened coconut' 2707571, 'butter' 2707533, 'mcintosh apples'
    // 168816, 'hazelnuts' 2707502), all five differ in some digit.
    // Matcher v20 (Run 051's grams) recorded the three records its pins
    // read from snapshot 13: two are hits ('dutch-processed cocoa powder'
    // 169594, 'snow peas' 170010; mustard greens 169256 is in no recorded
    // answer): the cocoa differs in some digit, the peas are equal.
    // Matcher v21 recorded from snapshot 13 the answers and the cached
    // records its 198 moved rows read (and the apricot preserves, 170645,
    // and the Duchess casserole's half-and-half and nutmeg answers, and
    // the black olives, 2710090, for the below-gate marked-count pins):
    // 68 more compared, 48 of them differ in some digit. Matcher v23
    // recorded the gelatin dessert (2710310) and the coconut water (2707572)
    // for the _asPrepared keep-side pins: the coconut water is a hit (in
    // 'unsweetened' and 'unsweetened desiccated coconut'), equal in every
    // digit. Matcher v24 recorded four searches for the H5(a) pick pins (0279
    // and 0129 Indoor Pulled Chicken: 'sichuan peppercorns', 'liquid
    // smoke', 'boneless skinless chicken thighs', 'hot sauce'): one more
    // recorded food is a hit in them, equal in every digit (differ stays).
    // Matcher v25 recorded 0491 Tostadas' five searches and one record for
    // the RULE C matches-GET pin ('ground chipotle powder', 'corn
    // tortillas', 'queso fresco or feta cheese', 'avocado', 'lime wedges';
    // 'Tortilla, corn' 2707823): the tortilla is a hit, differing in some
    // digit. Matcher v27 recorded 'Tomato, roma' (1999634) for c1's zero_row
    // route pin (its confirm derives on the food; the v26 fixture miss had
    // passed silently as an outage, Run 057 O17): a hit, differing in some
    // digit; and the peppercorn pork tenderloin (168317) a v27 O3 pin picks
    // from 0279's peppercorn candidates (a hit too, differing in a digit).
    // The v27 closer recorded the Sichuan peppercorns' own record (168093)
    // for FDC's answer once an outage ends (its D2/D7 pins): a hit in
    // 'sichuan peppercorns', differing in some digit. Matcher v30 recorded
    // the three bone-in records its Q7 pins read from snapshot 13 (the rib
    // roast 168675, the back ribs 173405, the turkey thigh 171533): each a
    // hit in a recorded answer, each differing in some digit. Matcher v31
    // recorded from snapshot 13 the answers and records its A, B and C pins
    // read (and the records its re-pinned older pins moved to): 24 more
    // compared, 19 of them differ in some digit. Its round-3 closer
    // recorded the whole orange (2709171) and ground ginger (170926) for
    // the per-inch record-gate pin: two more compared, both differing in
    // some digit. Matcher v32 recorded the live step's 12 details from its
    // scratch copy: 11 are hits in a recorded answer (the egg, 171287, is
    // in none), 9 of them differing in some digit. Matcher v35 recorded
    // the portabella (169255) from the 2026-10-04 live copy: a hit in
    // 'mushrooms portabella raw', differing in some digit (niacin).
    // Matcher v37 recorded from snapshot 15 the 13 records its queue-sweep
    // pins read: 13 more compared, 10 of them differ in some digit; its
    // S-group pins three more (pumpkin pie spice 171332, curry powder
    // 170924, fresh parsley 170416), all three differing in some digit,
    // and the Old Bay's poultry seasoning (171331) its re-pinned v7/v26/v27
    // vehicle reads, differing in some digit. Matcher v38 recorded from
    // snapshot 16 (the owner's 2026-10-04 live step) the 22 records and 13
    // searches its pins read: 21 more compared, 15 of them differ in some
    // digit. Matcher v39 (the meat half) recorded from snapshot 16 the 9
    // records and 5 searches its bone, skin and shell pins read: 9 more
    // compared, 7 of them differ in some digit. Its produce half recorded
    // the banana (1105314), the FNDDS tomato (2709719) and the beet
    // (2685576) its pins and the A3 detail read: 3 more compared, 1 of
    // them differing in some digit. Matcher v40 recorded from snapshot 17
    // (the owner's 2026-10-05 live step) the meat-only broiler (171052),
    // the clam (174214) and the mussel (174216) its pins read: 3 more
    // compared, 2 of them differing in some digit. Matcher v41 (step 1)
    // recorded from snapshot 17 the 6 searches and 1 detail its storage
    // pins' recipes read (the graham crust and its pies, blueberry pie,
    // the nachos): the detail (2710703) is a hit in the recorded 'rum'
    // answer, one more compared, differing in no digit. Matcher v41 (step
    // 2) recorded from snapshot 17 the 13 searches and 5 details its engine
    // pins' recipes read (the "thin-sliced cooked deli ham" answer that
    // holds the cooked bacon 168322, the pie and tart doughs, the green
    // curry, the pork chops, the herb sauce, the fruit tart's kiwis): 7
    // more compared, 5 of them differing in some digit. Matcher v41 (step
    // 3) recorded from snapshot 17 the 3 searches and 3 details its API
    // pins' brisket and sweet cherry pie read (ground oregano, whole beef
    // brisket, barbecue sauce; 170933, 174523, 2710700): 3 more compared,
    // 2 of them differing in some digit. Its closer (round 3) recorded
    // from snapshot 17 the 2 searches and 1 detail the no-share pin's
    // indoor pulled pork reads (yellow mustard, worcestershire sauce;
    // 171610, a hit in 'worcestershire sauce'): 1 more compared,
    // differing in some digit. Matcher v42 recorded from snapshot 19 the
    // seven canned-bean pair details its share pin reads (173800, 175206,
    // 174285, 175195, 174286, 175201, 175243) and the "dark red kidney
    // beans" search its chili pin reads: 7 more compared, 6 of them
    // differing in some digit. Matcher v43 recorded from snapshot 19 the
    // two bird details its poultry pins read (2646170, a hit already in
    // 'boneless skinless chicken breasts'; 171497, in 'turkey wings') and
    // five searches (bone-in skin-on split chicken breast, bone-in split
    // chicken breasts, chicken drumsticks, split bone-in chicken breast,
    // turkey wings): 2 more compared, both differing in some digit. Its
    // produce and meat half recorded from snapshot 19 the eight details
    // its pins read (2346401 russet, 1104962 white onion, 2685570
    // butternut, 169177 cured ham, 172641 lamb rack, 172513 lamb
    // foreshank, 169441 beef shank, 168299 baby backs) and eleven searches
    // (golden delicious apples, russet potato, leeks, pears, savoy cabbage,
    // butternut squash, yellow summer squash, dried apples, racks of lamb,
    // beef shanks, smoked bone-in picnic ham): 8 more compared, 7 of
    // them differing in some digit. Matcher v44 recorded from snapshot 19
    // the caraway detail its Tabil section pins read (170918 "Spices,
    // caraway seed", a hit in 'caraway seeds') and the searches 'caraway
    // seeds' and 'virgin olive oil': 1 more compared, differing in some
    // digit. Its engine step (fix S2) recorded from snapshot 19 the 12
    // searches and 8 details its section, read and v41 re-pins read
    // (italian bread, shiitake mushrooms, celery seeds, cremini or white
    // mushrooms, creamy peanut butter, sesame seeds, roasted with salt
    // pepitas, white rice flour, green onion, dried cherries, orange
    // marmalade, dry red wine; 174913, 1999628, 170920, 1999629, 2262072,
    // 2709199, 168819, 172889): compared 431 -> 441, differ 325 -> 332.
    // Its API step (fix S3) recorded from snapshot 19 the 16 searches and 5
    // details the section goldens and the v44 API pins read (maple syrup,
    // red curry paste, hoisin sauce, cream of tartar, honey, crystallized
    // ginger, carrot juice, sharp cheddar cheese, gruyere cheese, almond
    // flour, powdered psyllium husk, vegetable oil spray, red wine vinegar,
    // whole-milk mozzarella cheese, xanthan gum, dark chocolate chips;
    // 169661, 2707441, 2710085, 169640, 2709683): compared 441 -> 448,
    // differ 332 -> 335. Matcher v45 recorded from snapshot 20 the 11
    // option-A searches and 10 details its pins read; 10 of the details
    // are a recorded hit (2710541, 2705617, 2707569, 2709329, 2709175,
    // 2515380, 2515381, 170151, 2710205, 2707586), 9 differing in some
    // digit (2710205 equal): compared 448 -> 458, differ 335 -> 344.
    // Matcher v46 recorded from snapshot 20 the 'pineapple' search and the
    // two details its pins read, each a recorded hit (171722 in
    // 'cranberries', 2346398 in 'pineapple'), both differing in some digit:
    // compared 458 -> 460, differ 344 -> 346. Matcher v47 (closer round 1)
    // recorded from snapshot 20 the 7 searches and 2 details its O3 pin's
    // gado-gado and two glazed recipes read (chunky peanut butter, corn
    // syrup, cucumber, dry-roasted peanuts, green beans, sriracha, sriracha
    // sauce; 172460, 2710274): both details are recorded hits (172460 in
    // 'chunky peanut butter', 2710274 in 'corn' and 'corn syrup') and the
    // recorded 173806 is a hit in 'dry-roasted peanuts', all three
    // differing in some digit: compared 460 -> 463, differ 346 -> 349.
    // Matcher v50 (batch M50) recorded from snapshot 21 the 15 searches and
    // 4 details its whole-recipe pins read (annatto seeds, apple cider,
    // apple cider vinegar, bean sprouts, bone-in pork rib chops, boneless
    // pork loin roast, boneless strip steak, bulk pork sausage, dried
    // porcini mushrooms, flank steak, flour tortillas, gala or golden
    // delicious apples, ground pork, lemons, pomegranate juice; 167787,
    // 168202, 2707824, 2709319): each detail a recorded hit (167787 in
    // 'pomegranate seeds', 168202 in 'golden delicious apples', 2707824 in
    // 'flour tortillas', 2709319 in 'mcintosh apples'), three differing in
    // some digit: compared 463 -> 467, differ 349 -> 352. Its closer round
    // 1 recorded from snapshot 21 the 9 searches and 2 details its new
    // whole-recipe pins read (fennel fronds, marjoram, green bell peppers,
    // lean salt pork, capers, cotija cheese, limes, cold beer, peanut oil
    // or canola oil; 172238, 168155): both details are recorded hits
    // (172238 in 'herb', 168155 in 'lemon or lime wedges'), both differing
    // in some digit: compared 467 -> 469, differ 352 -> 354. Matcher v51
    // (batch M49) recorded from snapshot 21 the 13 searches and 4 details
    // its whole-recipe pins read (canadian bacon, english muffins, goat
    // cheese, green split peas, ham steak, kecap manis, pizza dough, ripe
    // camembert or taleggio cheese, sherry vinegar, shrimp paste, slivered
    // blanched almonds, tempeh, well-drained prepared horseradish; 167869,
    // 170568, 173472, 2707698): each detail a recorded hit (167869 in
    // 'bacon', 170568 in 'almonds', 173472 in 'herb', 2707698 in 'english
    // cucumber'), all four differing in some digit (protein 20.31 / 20.3,
    // fat 52.52 / 52.5, carbohydrate 11.29 / 11.3, 44.2 / 44.17):
    // compared 469 -> 473, differ 354 -> 358. Matcher v52 (batch M51)
    // recorded from snapshot 21 the 4 searches and 6 details its
    // whole-recipe pins read (boneless strip or rib-eye steaks, green bell
    // pepper, ground ginger, sweet or mild curry powder; 171033, 2707150,
    // 2708422, 2709768, 2709803, 2747663): each detail a recorded hit
    // (171033 in 'vegetable oil', 2707150 in 'oysters', 2708422 in 'cold
    // cooked white rice', 2709768 in 'bean sprouts', 2709803 in 'radishes',
    // 2747663 in 'serrano chile'), four differing in some digit (171033,
    // 2707150, 2708422, 2747663 — e.g. carbohydrate 20.97 / 21.0): compared
    // 473 -> 479, differ 358 -> 362. Matcher v53 (batch M52) recorded from
    // snapshot 22 the 12 searches and 3 details its whole-recipe pins read
    // (japanese eggplants, prepared horseradish, cube steaks, peanut oil,
    // globe eggplant, whole-milk or part-skim mozzarella cheese, fontina
    // cheese, plain greek yogurt, very ripe black plantains, table salt for
    // curing, prosciutto slices, dry vermouth or white wine; 2259794,
    // 172233, 2710817): each detail a recorded hit (2259794 in 'whole
    // milk', 172233 in 'herb', 2710817 in 'very ripe bananas'), two
    // differing in some digit (2259794 protein 8.77888 / 8.78, 2710817
    // carbohydrate 30.95215 / 31.0): compared 479 -> 482, differ 362 -> 364.
    // Its closer round 2 (verify2 D2) recorded from snapshot 22 the 8
    // searches and 1 detail its new whole-recipe pins read (heads garlic,
    // plain melba toast, boneless center-cut or loin pork chops, sweet
    // pickle relish, peanut or vegetable oil for frying, leaves bibb lettuce,
    // squid, jarred banana peppers; 168561): 168561 is a recorded hit ('sweet
    // paprika', 'sweet marsala', 'dill or sweet pickles', 'sweet pickle
    // relish') and the recorded 168429 is now a hit in 'leaves bibb
    // lettuce', both differing in some digit (168561 carbohydrate 35.06 /
    // 35.1; 168429 nutrient 430 102.3 / 102.0): compared 482 -> 484,
    // differ 364 -> 366. Matcher v55 (batch M56) recorded from snapshot 23
    // the 28 searches and 8 details its whole-recipe pins read (the
    // searches named in nutrition_v55_test; 171333, 2515376, 2709197,
    // 168607, 172125, 173408, 2705826, 2727572): each detail a recorded hit
    // (171333 in 'rosemary', 2515376 in 'raw peanuts', 2709197 in 'dried
    // mint', 168607 in 'beef brisket', 172125 in 'flat-iron steaks', 173408
    // in 'top sirloin beef roast', 2705826 in 'cube steaks', 2727572 in
    // 'english-style beef short ribs'), all eight differing in some digit
    // (e.g. 2727572 energy 190.0448 / 190.0, 168607 protein 20.72 / 20.7):
    // compared 484 -> 492, differ 366 -> 374. Matcher v56 (batch M57)
    // recorded from snapshot 23 the 3 searches and 1 detail its
    // whole-recipe pins read (bold red wine, boneless beef short ribs, queso
    // fresco; 2685578): the detail a recorded hit (2685578 in 'whole
    // tomatoes' and 'whole plum tomatoes'), differing in some digit (energy
    // 22.4763 / 22.5): compared 492 -> 493, differ 374 -> 375. Matcher
    // v57 (batch M58) recorded from snapshot 23 the 3 searches and 1 detail
    // its whole-recipe pins read (dried currants, hard-cooked egg, low-fat
    // mozzarella cheese; 2709201): the detail a recorded hit (2709201 in
    // 'dried currants', 'dried mint' and others), differing in some digit
    // (carbohydrate 77.0 / 76.98): compared 493 -> 494, differ 375 -> 376.
    // Matcher v59 (batch M60) recorded from snapshot 23 the 4 searches and
    // 1 detail its whole-recipe pins read (rosemary leaves, old-fashioned
    // oats, cider vinegar or white vinegar, whole milk or plain yogurt;
    // 2346396): the detail a recorded hit (2346396 in 'old-fashioned oats'
    // and 'old bay seasoning'), differing in some digit (energy 381.626 /
    // 382.0): compared 494 -> 495, differ 376 -> 377.
    // RE-PIN (M61 batch, v60): matcher v60 recorded from snapshot 24 the 10
    // searches and 2 details its whole-recipe pins read (ajwain, candied
    // orange peel, boneless rib-eye steaks, smoked sweet paprika, very ripe
    // plantains, ground fenugreek, candied cherries, monterey jack cheese,
    // besan, canola oil for frying; 171324, 174288): each detail a recorded
    // hit (171324 in 'ground fenugreek', 174288 in 'chickpeas' and
    // 'besan'), both differing in some digit (171324 carbohydrate 58.35 /
    // 58.4; 174288 protein 22.39 / 22.4): compared 495 -> 497, differ
    // 377 -> 379.
    // RE-PIN (M63 batch, v62, 2026-10-09): matcher v62 recorded from snapshot
    // 24 the 14 searches and 3 details its whole-recipe pins read (ground
    // lamb, pita breads, pitas, pita, feta cheese, plain whole-milk strained
    // yogurt, orange, jicama, serrano chiles, monterey jack or cheddar
    // cheese, vegetable oil for brushing the tortillas, yellow bell pepper,
    // onion powder, boneless shell sirloin steaks; 174414, 171327, 2709787):
    // four more compared — 174414 (a hit in 'racks of lamb'; protein 21.3 /
    // 21.26, fat 16.9 / 16.89), 171327 (in 'onion' and others; carbohydrate
    // 79.1 / 79.12), the recorded 2707616 (now a hit in 'pita breads',
    // 'pitas' and 'pita'; 406 4.632 / 4.63) differing in some digit, and
    // 2709787 (in 'jicama') equal in every digit: compared 497 -> 501,
    // differ 379 -> 382.
    // RE-PIN (M64 batch, v63, 2026-10-09): matcher v63 recorded from snapshot
    // 25 the 9 searches and 2 details its whole-recipe pins read (canola
    // oil, parsnips, makrut lime leaves, oyster mushrooms, spanish chorizo,
    // red yellow or orange bell peppers, ground beef, oil-packed sun-dried
    // tomatoes, english cucumbers; 2747659, 168931): three more compared,
    // each differing in some digit — 168931 (a hit in 'short-grain white
    // rice'; carbohydrate 79.2 / 79.15), the recorded 170417 (now a hit in
    // 'parsnips'; 18.0 / 17.99) and 2747659 (in 'parsnips'; carbohydrate
    // 19.3 / 19.292275 and others): compared 501 -> 504, differ 382 -> 385.
    // RE-PIN (M65 batch, v64, 2026-10-09): matcher v64 recorded from snapshot
    // 25 the 39 searches (34 its whole-recipe pins read, 5 its mutants'
    // pre-M65 answers) and 10 details (167769, 169217, 170284,
    // 170674, 171583, 171670, 173411, 173420, 2705750, 2710333): twelve more
    // compared — eight differing in some digit (167769 in 'dried sour
    // cherries', carbohydrate 10.4 / 10.45; 173420 in 'queso fresco or feta
    // cheese', sodium 1140 / 1139, fat 21.5 / 21.49; 2705750 in 'ricotta
    // cheese'; 169217, 170284, 170674, 173411, 2710333) and four equal in
    // every digit (171583, 171670, and the already-recorded 169991 and
    // 171401, now hits in 'swiss chard' and 'lard'): compared 504 -> 516,
    // differ 385 -> 393.
    // RE-PIN (M70 batch, v69, 2026-10-09): matcher v68 recorded from snapshot
    // 26 the 35 searches (32 its whole-recipe pins read — cassava raw, giblet
    // pan gravy, low- or no-sugar-needed fruit pectin, dried basil, … — and 3
    // its mutants' pre-M70 answers: yuca roots and the two Sure-Jell
    // spellings) and 10 details (nutrition_v69_test; 167587, 168039, 170848,
    // 171317, 172232, 2346392, 2685568, 2709728, 2709731, 2709935): ten more
    // compared, seven differing in some digit (167587 in 'milk chocolate
    // candy', fat 29.7 / 29.66; 168039 in 'yellow cornmeal'; 170848 in
    // 'parmesan cheese', protein 35.8 / 35.75; 171317 in 'basil'; 172232 in
    // 'basil leaves'; 2685568 in 'zucchini'; 2709935 in 'leeks',
    // carbohydrate 14.74 / 14.7) and three equal in every digit (2346392,
    // 2709728, 2709731): compared 516 -> 526, differ 393 -> 400.
    // RE-PIN (M70 closer 1, v69, 2026-10-09): the closer recorded from
    // snapshot 26 the 22 searches and 4 details its full-set negatives read
    // (nutrition_v69_test; 2346390, 2705879, 2706366, 2709320): six more
    // compared, each differing in some digit — 2346390 (a hit in 'banana
    // leaf'; protein 0.883 / 0.883125), 2705879 (in 'prosciutto'; sodium
    // 2695 / 2700), 2706366 (in 'shrimp'; protein 51.05 / 51.0), 2709320 (in
    // 'apple juice'; carbohydrate 11.34 / 11.3), and the already-recorded
    // 170162 and 2515374, now hits in 'raw cashews' (170162 protein 18.2 /
    // 18.22): compared 526 -> 532, differ 400 -> 406.
    // RE-PIN (M71 batch, v71, 2026-10-15): matcher v71 recorded from
    // snapshot 27 the 4 searches and 1 detail its whole-recipe pins read
    // (nutrition_v71_test; 172175): one more compared, differing in some
    // digit — 172175 (a hit in the recorded 'blue cheese'; fat 28.7 / 28.74,
    // sodium 1150 / 1146): compared 532 -> 533, differ 406 -> 407.
    // RE-PIN (M71 follow-up, verify6 D1): the AMOUNTLESS cap shape's lines
    // now fetch their records' details, so 2647443 (cotija, Foundation) was
    // recorded from snapshot 27 — one more compared, differing in some
    // digit: compared 533 -> 534, differ 407 -> 408.
    // RE-PIN (M72 batch, v72, 2026-10-17): matcher v72 recorded from
    // snapshot 27 the 7 searches and 4 details its whole-recipe pins read
    // (nutrition_v72_test; 168932, 170392, 2707751, 2708408): five more
    // compared — 2707751 (a hit in 'hamburger buns'), 168932 (in 'long-grain
    // or basmati rice'), 2708408 (in 'cold cooked white rice') and the
    // already-recorded 2346393, now a hit in the new 'whole blanched
    // almonds', each differing in some digit; 170392 (in 'red or green
    // cabbage') equal in every digit: compared 534 -> 539, differ 408 ->
    // 412.
    // RE-PIN (M77 batch, v77): matcher v77 recorded from snapshot 27 the
    // detail of SR 171413 (748608's nutrient sibling — every EVOO line now
    // reads it): a recorded hit (in 'olive oil', 'extra-virgin olive oil for
    // frying', 'nicoise olives', 'oil-cured black olives'), differing in some
    // digit (saturated 13.8 / 13.808, monounsaturated 73.0 / 72.961):
    // compared 539 -> 540, differ 412 -> 413.
    // RE-PIN (M79 batch, v79): matcher v79 recorded from snapshot 28 the
    // details of SR 167781 (candied fruit — a hit in 'candied yams' and
    // 'candied ginger'; carbohydrate and sugars differ in some digit), SR
    // 174377 (the ⅛-inch domestic rib — a hit in the new 'lamb rib separable
    // lean and fat choice raw'; protein, fat and saturated differ), SR 167765
    // (watermelon — a hit in no recorded answer) and Foundation 747430 (the
    // cold-brew coffee's held record — a hit in 'medium-grind bulgur' and
    // four more, equal in every digit): compared 540 -> 543, differ 413 ->
    // 415.
    // RE-PIN (v81, the Run 065/066 fixes): v81 recorded from snapshot 29 the
    // detail of SR 171977 (canned clam liquid — 0346's clam juice, a hit in
    // a recorded answer, equal in every digit): compared 543 -> 544, differ
    // 415 unchanged.
    // RE-PIN (simplification batch F, F1): the record-first pins recorded
    // from snapshot 29 the details of SR 170054 (tomato sauce — a hit in
    // 'canned chipotle chile in adobo sauce' and two more, equal in every
    // digit) and SR 167694 (turkey-and-pork sausage — a hit in 'bulk pork
    // sausage' and 'hot italian sausage links'; monounsaturated 9.72 /
    // 9.719): compared 544 -> 546, differ 415 -> 416.
    // RE-PIN (v83, batch M81): its F2 pins recorded from snapshot 29 the
    // 'beef chuck-eye roast' search and the details of FNDDS 2710835 (masa
    // harina — a hit in 'corn flour masa harina') and Foundation 2514744
    // (80/20 ground beef — a hit in '80 percent lean ground beef' and six
    // more), both differing in some digit (protein 7.56 / 7.5625, 17.5 /
    // 17.53125): compared 546 -> 548, differ 416 -> 418.
    // RE-PIN (v84, batch M82): its converse pins recorded from snapshot 29
    // the details of SR 167943 (potato bread — a hit in 'yukon gold
    // potatoes' and three more; carbohydrate 47.1 / 47.07) and SR 175158
    // (white tuna in water — a hit in 'skinless white fish fillets';
    // protein 23.6 / 23.62), both differing in some digit: compared 548 ->
    // 550, differ 418 -> 420.
    // RE-PIN (v87, batch M85): its whole-recipe pins recorded from snapshot
    // 29 the 'curly kale', 'rustic whole-grain bread', 'plain low-fat
    // yogurt', 'vegetable or olive oil', 'red onions' and 'swiss cheese'
    // searches and the detail of SR 170886 (low-fat plain yogurt — a hit in
    // 'plain yogurt' and two more, equal in every digit): compared 550 ->
    // 551, differ 420 unchanged.
    // RE-PIN (v93, batch M91): its whole-recipe pins recorded from snapshot
    // 30 the 'soft tofu', 'fermented black beans', 'sichuan chili powder',
    // 'asian broad bean chili paste' and 'asian broad-bean chili paste'
    // searches and the detail of FNDDS 2707359 (black beans — a hit in
    // 'black beans' and 'fermented black beans'; carbohydrate 22.04 /
    // 22.0), differing in some digit: compared 551 -> 552, differ 420 ->
    // 421.
    // RE-PIN (v99, batch M96): its tracer pins recorded from snapshot 31
    // the detail of FNDDS 2709712 (sweet potato fries from fresh — a hit in
    // 'sweet potatoes'; carbohydrate 16.4 / 16.35), differing in some digit;
    // no search recorded (both answers were already in the fixtures):
    // compared 552 -> 553, differ 421 -> 422.
    // v100 (batch M97): its negative pins recorded from snapshot 32 three
    // searches — 'watercress or arugula' (0043), 'low-sodium chicken or
    // vegetable broth' (0546) and 'anise seeds' (0280 garlicky-roasted-
    // shrimp, P10′'s recipe) — no detail: compared 553 and differ 422
    // unchanged (measured).
    // RE-PIN (M100 batch, v113): its pins recorded from snapshot 33 five
    // details — 171493 (turkey leg), 172934 (pork sausage, unprepared),
    // 2646173 (top round, raw), 170903 (Greek yogurt, lowfat), 2708202
    // (tortilla chips, plain) — and three searches ('turkey leg quarters',
    // 'pork sausage', 'whole-milk greek yogurt'), four differing in some
    // digit: compared 553 -> 558, differ 422 -> 426 (measured).
    // RE-PIN (M102 batch, v115): its pins recorded from snapshot 33 the
    // detail of 789951 (all-purpose flour, enriched, unbleached — a hit in
    // 'all-purpose flour'; the search was already in the fixtures):
    // compared 558 -> 559, differ 426 unchanged (measured).
    // RE-PIN (M105 batch, v118): its pins recorded from snapshot 33 the
    // detail of 173474 (Peppermint, fresh — a hit in 'herb'; cached by L55) and
    // the search 'supermarket french or italian bread': compared 559 ->
    // 560, differ 426 -> 427 (173474's detail differs from its 'herb'
    // hit in some digit; measured).
    // RE-PIN (M106 batch, v119): its pins recorded from snapshot 33 the
    // details of 2710823 (Asparagus, green, raw — a hit in 'asparagus') and
    // 2346400 (Beans, snap, green, raw — a hit in 'green beans'): compared
    // 560 -> 562, differ 427 -> 429 (each detail differs from its hit in
    // some digit; measured).
    // RE-PIN (M109 batch, v122): its pins recorded from snapshot 33 the
    // details of 2747674 (Turnips, raw — a hit in 'turnip'), 323505 (Kale,
    // raw — a hit in 'kale') and 168454 (Rutabagas, raw — a hit in
    // 'rutabaga'): compared 562 -> 565, differ 429 -> 430 (2747674's detail
    // differs from its hit in some digit; 323505's and 168454's are equal in
    // every digit; measured).
    // RE-PIN (P9b batch, v131): its pins recorded from SNAPW2 the detail of
    // 2512380 (Rice, brown, long grain, unenriched, raw — a hit in
    // 'long-grain rice' and three more searches): compared 565 -> 566,
    // differ 430 -> 431 (its detail differs from its hit in some digit;
    // measured).
    // RE-PIN (lane M, v147): its pins recorded from the v146 library's
    // cache the 'flake sea salt' search and the detail of 2708453 (Cereal,
    // corn flakes, plain — a hit in that answer): compared 566 -> 567,
    // differ 431 -> 432 (its detail differs from its hit in some digit,
    // carbohydrate 79.52 / 79.5; measured).
    // RE-PIN (lane G, v147 gate): its pins recorded from the same cache the
    // details of 168147 (Vital wheat gluten) and 2685572 (Cabbage, bok choy,
    // raw), each a hit in its own recorded search: compared 567 -> 569,
    // differ 432 -> 434 (each detail differs from its hit in some digit;
    // measured).
    // RE-PIN (lane R, v148): its pins recorded from the v148 library's
    // cache the searches 'skim milk' and 'part-skim mozzarella cheese' and
    // the details of 171538 (beef broth), 2705386 (2 % milk), 2705388 (skim
    // milk), 170187 (walnuts, English), 2705723 (mozzarella) and 2706185
    // (pepperoni), each a hit in a recorded search: compared 569 -> 575,
    // differ 434 -> 436 (170187's and 2706185's details differ from their
    // hits in some digit — carbohydrate 13.71 / 13.7, protein 19.2 / 19.25;
    // measured).
    // RE-PIN (Matcher v148, 2026-12-17): the details of 175156 (skipjack
    // tuna), 2707537 (peanut butter) and 170847 (mozzarella, part skim),
    // each a hit in a recorded search: compared 575 -> 578, differ 436 ->
    // 438 (2707537's and 170847's details differ from their hits in some
    // digit, protein 22.2 / 22.21 and 24.26 / 24.3; 175156's is equal;
    // measured).
    // RE-PIN (Matcher v149, 2026-12-17): SR 170567 (almonds, blanched) is
    // recorded and one hit carries it: was 578, 438.
    // RE-PIN (Matcher v150, 2026-12-17): the details of 172428 (split peas),
    // 175067 (taco shells, without added salt), 169246 (leeks, raw), 2346397
    // (steel-cut oats), 2710821 (wild rice), 172870 (turkey with added
    // solution) and 175082 (Mission 8-inch tortilla) are recorded, each a
    // hit in a recorded search and each differing from its hit in some digit
    // (measured): was 579, 439.
    // RE-PIN (Matcher v151): + the detail of 173632 (wing, meat only), a hit
    // in a recorded search that differs in some digit (measured): was 586,
    // 446.
    // RE-PIN (Matcher v152): + the detail of 174527 (hot sauce, ready to
    // serve), a hit in a recorded search that differs in some digit (sodium
    // 2,640 / 2,643; measured): was 587, 447.
    // RE-PIN (Matcher v154, lane records): + the details of 167758 (rhubarb,
    // raw), a hit in the recorded 'rhubarb' answer, equal in every digit,
    // and 2346384 (cottage cheese, full fat), a hit in the recorded
    // 'unsweetened full-fat coconut milk' answer that differs in some digit
    // (measured): was 588, 448.
    // RE-PIN (the eaten part of a line): the searches 'curly-leaf spinach',
    // 'mustard greens', 'roasted cashews' and 'extra-small red potatoes' and
    // the details of 172225 (buttermilk, whole) and 2707498 (cashews, honey
    // roasted) are recorded; the cashews' answer also lists 170571, recorded
    // before; each of the three differs from its hit in some digit
    // (measured): was 590, 449.
    // RE-PIN (v156 gate, 2026-12-28): + the details of 748278 (canola oil) and
    // 2705423 (Greek yogurt, low fat milk), hits in recorded searches and
    // equal to them in every digit (measured): compared was 593, differ 452
    // unchanged.
    expect(compared, 595);
    expect(differ, 452);
  });

  group('lazy food details on real corpus recipes', skip: skipIfNoCorpus, () {
    // Recipes by slug, imported into a fresh library.
    Future<(SaltDatabase, Map<String, Recipe>)> library(
      List<String> files,
    ) async {
      final tmp = Directory.systemTemp.createTempSync('salt-lazy');
      addTearDown(() => tmp.deleteSync(recursive: true));
      final config = ServerConfig(
        dataDir: tmp.path,
        logLevel: Level.WARNING,
        trustProxy: false,
      );
      final db = SaltDatabase.open(config.dbPath);
      addTearDown(db.dispose);
      Directory('${tmp.path}/source/recipes').createSync(recursive: true);
      for (final name in files) {
        File(
          '$corpusRecipesDir/$name',
        ).copySync('${tmp.path}/source/recipes/$name');
      }
      importSourceRoot(
        sourceRootPath: '${tmp.path}/source',
        db: db,
        config: config,
      );
      return (
        db,
        {
          for (final name in files)
            name.substring(5, name.length - 5): db
                .recipeByIdOrSlug(name.substring(5, name.length - 5))!
                .recipe,
        },
      );
    }

    (IngredientLine, IngredientMatchRow, int) rowIn(
      SaltDatabase db,
      Recipe recipe,
      String raw,
    ) {
      final lines = nutritionLines(recipe);
      final position = lines.indexWhere((line) => line.raw == raw);
      expect(position, isNonNegative, reason: raw);
      return (
        lines[position],
        db
            .ingredientMatchesFor(recipe.id)
            .firstWhere((row) => row.position == position),
        position,
      );
    }

    test('a food whose detail an earlier line cached keeps its portions on '
        'the next volume line', () async {
      final (db, recipes) = await library([
        '0159-julia-childs-stuffed-turkey-updated.yaml',
        '0005-best-beef-stew.yaml',
      ]);
      final provider = _Recording();
      await matchAndCompute(
        db,
        provider,
        recipes['julia-childs-stuffed-turkey-updated']!,
      );
      await matchAndCompute(db, provider, recipes['best-beef-stew']!);
      final (line, row, _) = rowIn(
        db,
        recipes['best-beef-stew']!,
        '2 tablespoons vegetable oil',
      );
      final detail = (await provider.inner.food(row.fdcId!))!;
      final expected = resolveGrams(
        amounts: line.amounts,
        food: detail,
        normalizedItem: normalizeItem(line.item ?? line.raw),
        raw: line.raw,
      )!;
      expect(expected.source, GramSource.portion);
      // RE-PIN (M94 batch, v96) — D1 RULED (best-beef-stew|4 beyond the
      // brief's 15, ACCEPT 2026-10-30): the stored row is the browning-fat
      // plan's (was 'portion' at expected.grams); the line's whole — the
      // engine's outcome on the cached detail, what this pins — keeps the
      // portion.
      final stew = recipes['best-beef-stew']!;
      final whole = engineOutcome(
        stew,
        line,
        detail,
        lineGrams(db, line, detail, recipe: stew),
      );
      expect((whole.source, whole.grams), ('portion', expected.grams));
      expect(
        (row.gramSource, row.grams?.toStringAsFixed(2)),
        ('discarded', '27.57'),
      );
      expect(provider.fetched.where((id) => id == row.fdcId), hasLength(1));
    });

    // v27 (RULE A, Run 057 Opus critic 1): a target whose portion fetch
    // fails is weighed inside the one outcome — not written, counted
    // `unavailable`, never `failed` (no recipe failed).
    test('apply_to_all fetches the portions a target needs, and counts a '
        'failed fetch in `unavailable`', () async {
      final (db, recipes) = await library([
        '0013-ultimate-cream-of-tomato-soup.yaml',
        '0857-rich-chocolate-bundt-cake.yaml',
      ]);
      final soup = recipes['ultimate-cream-of-tomato-soup']!;
      final bundt = recipes['rich-chocolate-bundt-cake']!;
      final provider = _Recording();
      await matchAndCompute(db, provider, soup);
      await matchAndCompute(db, provider, bundt);
      // The review sheet's own search: a person looks up another flour.
      final pick = (await searchCandidates(
        db,
        provider,
        'whole-wheat flour',
      )).first.candidate.fdcId;
      expect(db.fdcFoodCacheGet(pick), isNull);
      const weighed = '1¾ cups (8¾ ounces) unbleached all-purpose flour';
      const spoons = '2 tablespoons unbleached all-purpose flour';
      final (_, before, position) = rowIn(db, bundt, weighed);
      expect(before.fdcId, isNot(pick));
      final target = rowIn(db, soup, spoons).$2;

      provider.down = true;
      final Object? failedRun;
      try {
        failedRun = await applyMatchOverride(db, provider, bundt, position, {
          'fdc_id': pick,
          'apply_to_all': true,
        });
      } finally {
        provider.down = false;
      }
      expect(
        failedRun,
        appliedIs(
          recipes: 0,
          lines: 0,
          failed: 0,
          completed: 0,
          unavailable: 1,
        ),
      );
      expect(rowIn(db, soup, spoons).$2.fdcId, target.fdcId);

      final applied = await applyMatchOverride(db, provider, bundt, position, {
        'fdc_id': pick,
        'apply_to_all': true,
      });
      expect(applied, appliedIs(recipes: 1, lines: 1, failed: 0, completed: 0));
      expect(rowIn(db, soup, spoons).$2.fdcId, pick);
      expect(provider.fetched, contains(pick));
      expect(db.fdcFoodCacheGet(pick), isNotNull);
    });

    test('a decision on a superseded (detail-404) food survives the next '
        'compute, and no compute asks FDC for that 404 again', () async {
      final (db, recipes) = await library([
        '0857-rich-chocolate-bundt-cake.yaml',
        '0072-skillet-tamale-pie.yaml',
      ]);
      final bundt = recipes['rich-chocolate-bundt-cake']!;
      final pie = recipes['skillet-tamale-pie']!;
      final provider = _Recording()..detail404 = true;
      await matchAndCompute(db, provider, bundt);
      await matchAndCompute(db, provider, pie);
      const flour = '1¾ cups (8¾ ounces) unbleached all-purpose flour';
      const pieFlour = '¾ cup (3¾ ounces) unbleached all-purpose flour';
      final (line, row, position) = rowIn(db, bundt, flour);
      final pick = (await candidatesForLine(
        db,
        provider,
        line,
        cacheOnly: true,
      )).firstWhere((c) => c.candidate.fdcId != row.fdcId).candidate.fdcId;
      await applyMatchOverride(db, provider, bundt, position, {
        'fdc_id': pick,
        'apply_to_all': true,
      });
      expect(rowIn(db, pie, pieFlour).$2.fdcId, pick);

      final calls = provider.fetched.length + provider.searched.length;
      final fetched = provider.fetched.length;
      await matchAndCompute(db, provider, pie);
      await matchAndCompute(db, provider, bundt);
      final after = rowIn(db, pie, pieFlour).$2;
      expect(after.fdcId, pick);
      expect(after.confidence, 1);
      // RE-PIN (M82 batch, v84, C3a): the pie's "2 medium garlic cloves, …
      // (about 2 teaspoons)" now weighs its printed volume on SR 169230,
      // fetched by [gramsFor] when no cache holds it; here every detail
      // 404s, and a 404 is cached nowhere (RULE C memoises it per pass), so
      // the pie's recompute asks 169230 once — its first compute stopped at
      // its own record's 404. The superseded pick's 404 is still remembered
      // (never asked again): was `calls` exactly.
      expect(provider.fetched.sublist(fetched), [169230]);
      expect(
        provider.fetched.length + provider.searched.length,
        calls + 1,
        reason: 'every 404 was remembered: ${provider.fetched}',
      );
    });

    test('an override on a superseded (detail-404) food survives an edit of '
        "the line's amount: still overridden, and FDC is not asked", () async {
      final (db, recipes) = await library([
        '0857-rich-chocolate-bundt-cake.yaml',
      ]);
      final bundt = recipes.values.single;
      final provider = _Recording()..detail404 = true;
      await matchAndCompute(db, provider, bundt);
      const flour = '1¾ cups (8¾ ounces) unbleached all-purpose flour';
      final (line, row, position) = rowIn(db, bundt, flour);
      final pick = (await candidatesForLine(
        db,
        provider,
        line,
        cacheOnly: true,
      )).firstWhere((c) => c.candidate.fdcId != row.fdcId).candidate.fdcId;
      await applyMatchOverride(db, provider, bundt, position, {'fdc_id': pick});

      final lines = nutritionLines(bundt);
      db.upsertRecipe(
        bundt.copyWith(
          ingredients: [
            IngredientGroup(
              items: [
                for (final (i, l) in lines.indexed)
                  i == position
                      ? IngredientLine(
                          raw: l.raw.replaceFirst('1¾ cups', '2 cups'),
                          item: l.item,
                          prep: l.prep,
                          amounts: l.amounts,
                        )
                      : l,
              ],
            ),
          ],
        ),
        sourceSlug: db.recipeByIdOrSlug(bundt.id)!.sourceSlug,
        contentHash: 'edited-flour',
      );
      final edited = db.recipeByIdOrSlug(bundt.id)!.recipe;
      provider.fetched.clear();
      await matchAndCompute(db, provider, edited);
      final after = rowIn(
        db,
        edited,
        flour.replaceFirst('1¾ cups', '2 cups'),
      ).$2;
      expect(after.fdcId, pick);
      expect(after.status, 'overridden');
      expect(provider.fetched, isEmpty);
    });

    test(
      'a hit with no nutrients is not the food: its detail is fetched '
      '(negative path: the recorded answer with its top hit stripped)',
      () async {
        const file = '0711-mujaddara-rice-and-lentils-with-crispy-onions.yaml';
        final (db, recipes) = await library([file]);
        final mujaddara = recipes.values.single;
        final line = nutritionLines(mujaddara).firstWhere(
          (line) => line.raw == '1 teaspoon sugar',
        );
        final search = lineSearchFor(
          db,
          normalizeItem(line.item ?? line.raw),
          itemKeyFor(line.item ?? line.raw),
        );
        final provider = _Recording();
        final hits = await provider.inner.search(search.answer);
        final first = rankCandidates(search.query, hits).first.candidate.fdcId;
        final stripped = [
          for (final hit in hits)
            FdcCandidate(
              fdcId: hit.fdcId,
              description: hit.description,
              dataType: hit.dataType,
              nutrientsPer100g: hit.fdcId == first
                  ? null
                  : hit.nutrientsPer100g,
            ),
        ];
        final top = rankCandidates(search.query, stripped).first.candidate;
        expect(
          top.nutrientsPer100g,
          isNull,
          reason: 'the stripped hit ranks top',
        );
        expect(await provider.inner.food(top.fdcId), isNotNull);
        db.fdcSearchCachePut(
          search.answer,
          jsonEncode([for (final hit in stripped) hit.toJson()]),
        );
        await matchAndCompute(db, provider, mujaddara);
        final (_, row, _) = rowIn(db, mujaddara, '1 teaspoon sugar');
        expect(provider.fetched, contains(top.fdcId));
        expect(row.fdcId, top.fdcId);
      },
    );

    test("a sibling answer is ranked under the line's own words when the "
        'engine matches it', () async {
      // The egg of Duchess Potato Casserole's egg-plus-yolks line, keyed
      // 'egg plus yolk' (cardamom pods until v21 rewrote them): 'egg' and
      // 'egg plus yolk' rank apart.
      const file = '0447-duchess-potato-casserole.yaml';
      final (db, recipes) = await library([file]);
      final provider = _Recording();
      final answer = await provider.inner.search('egg');
      db.fdcSearchCachePut(
        'egg plus yolk',
        jsonEncode([for (final hit in answer) hit.toJson()]),
      );
      final casserole = recipes.values.single;
      await matchAndCompute(db, provider, casserole);
      final (_, row, _) = rowIn(
        db,
        casserole,
        '1 large egg, separated, plus 2 large yolks',
      );
      expect(provider.searched, isNot(contains('egg')));
      expect(row.fdcId, isNotNull);
      expect(
        [
          for (final c in rankCandidates('egg', answer).take(3))
            (c.candidate.fdcId, c.confidence),
        ],
        contains((row.fdcId, row.confidence)),
      );
      expect(
        row.fdcId,
        isNot(rankCandidates('egg plus yolk', answer).first.candidate.fdcId),
      );
    });
  });
}
