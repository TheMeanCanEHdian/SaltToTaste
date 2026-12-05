import 'dart:io';

import 'package:logging/logging.dart';
import 'package:salt_server/src/config.dart';
import 'package:salt_server/src/db/salt_database.dart';
import 'package:salt_server/src/exceptions.dart';
import 'package:salt_server/src/handlers/admin_handlers.dart';
import 'package:salt_server/src/nutrition/engine.dart';
import 'package:salt_server/src/nutrition/provider.dart';
import 'package:salt_server/src/services/import_service.dart';
import 'package:salt_server/src/services/recipe_health.dart';
import 'package:salt_shared/salt_shared.dart';
import 'package:test/test.dart';

import 'support/corpus.dart';
import 'support/fdc_fixtures.dart';

/// The admin recipe-review scan (#6/#7). Real corpus recipes are clean, so the
/// defect cases introduce a single flaw into a real recipe (a real recipe minus
/// its steps, etc.) rather than fabricating a document.
void main() {
  // Schema-level guard, corpus-independent so it ALSO runs in CI: the review
  // report's two hand-written queries (the memo fingerprint and the scan) must
  // stay in sync with the real table columns. An empty migrated DB exercises
  // both against the live schema — no recipe data needed, so it is exempt from
  // the real-data rule (there is no data, only the schema). This is the exact
  // guard that was missing when the fingerprint queried a non-existent
  // `recipe_nutrition.updated_at` (the column is `computed_at`) and 500'd every
  // recipe-review request, a regression the corpus-gated tests below skipped
  // straight past on a corpus-less run.
  group('review queries match the schema (empty DB, no corpus)', () {
    late Directory tempDir;
    late SaltDatabase db;

    setUpAll(() {
      tempDir = Directory.systemTemp.createTempSync('salt_review_schema_');
      db = SaltDatabase.open('${tempDir.path}/salt.db');
    });

    tearDownAll(() {
      db.dispose();
      tempDir.deleteSync(recursive: true);
    });

    test('recipeReviewFingerprint runs against the live columns', () {
      // The bug threw here (no such column). An empty DB → zero counts, empty
      // maxes: '0||0|'. The point is that it RUNS, not the exact value.
      expect(db.recipeReviewFingerprint(), '0||0|');
    });

    test('the report handler runs end-to-end on an empty library', () {
      final body = recipeReviewHandler(db, page: 1, limit: 1);
      expect(body['total'], 0);
      expect(body['items'], isEmpty);
    });
  });

  if (!corpusAvailable) {
    test(
      'recipe-review tests (skipped: corpus absent)',
      () {},
      skip: skipIfNoCorpus,
    );
    return;
  }

  String? detailFor(String checkId, RecipeHealth health) =>
      recipeChecks.firstWhere((c) => c.id == checkId).evaluate(health);

  group('checks (a real recipe with one flaw)', () {
    late Recipe bundt; // has steps, serves, parsed amounts, no warnings

    setUpAll(() {
      bundt = loadCorpusRecipe('0857-rich-chocolate-bundt-cake.yaml');
    });

    test('no_instructions fires only when steps are empty', () {
      expect(detailFor('no_instructions', RecipeHealth(recipe: bundt)), isNull);
      expect(
        detailFor(
          'no_instructions',
          RecipeHealth(recipe: bundt.copyWith(steps: [])),
        ),
        isNotNull,
      );
    });

    test('no_servings fires only when the numeric yield is missing', () {
      expect(detailFor('no_servings', RecipeHealth(recipe: bundt)), isNull);
      expect(
        detailFor(
          'no_servings',
          RecipeHealth(recipe: bundt.copyWith(serves: null)),
        ),
        isNotNull,
      );
    });

    test('unparsed_ingredients: quantity + unit with no parsed amount', () {
      RecipeHealth withLine(String raw) => RecipeHealth(
        recipe: bundt.copyWith(
          ingredients: [
            IngredientGroup(items: [IngredientLine(raw: raw)]),
          ],
        ),
      );

      // Genuinely amountless prose is not a defect.
      expect(
        detailFor('unparsed_ingredients', withLine('Salt to taste')),
        isNull,
      );
      // A number that is NOT an amount — a dimension or equipment — is not a
      // defect either (the noise the tightened check drops).
      expect(
        detailFor('unparsed_ingredients', withLine('1- to 2-inch lengths')),
        isNull,
      );
      expect(
        detailFor(
          'unparsed_ingredients',
          withLine('2 disposable aluminum pie plates'),
        ),
        isNull,
      );
      // A quantity + measurement unit that parsed nothing IS a defect.
      final detail = detailFor(
        'unparsed_ingredients',
        withLine('2 tablespoons juice'),
      );
      expect(detail, contains('juice'));
    });

    test('extraction_warnings surfaces the recorded warnings', () {
      expect(
        detailFor('extraction_warnings', RecipeHealth(recipe: bundt)),
        isNull,
      );
      final warned = bundt.copyWith(
        extraction: const Extraction(warnings: ['duplicate step numbering']),
      );
      expect(
        detailFor('extraction_warnings', RecipeHealth(recipe: warned)),
        contains('duplicate step'),
      );
    });

    test('nutrition: none vs partial vs complete', () {
      expect(detailFor('no_nutrition', RecipeHealth(recipe: bundt)), isNotNull);
      final partial = RecipeHealth(
        recipe: bundt,
        nutrition: const NutritionSummary(
          status: 'partial',
          matched: 12,
          total: 13,
        ),
      );
      expect(detailFor('no_nutrition', partial), isNull);
      expect(detailFor('incomplete_nutrition', partial), '12 / 13 matched');
      final complete = RecipeHealth(
        recipe: bundt,
        nutrition: const NutritionSummary(
          status: 'complete',
          matched: 13,
          total: 13,
        ),
      );
      expect(detailFor('incomplete_nutrition', complete), isNull);
    });
  });

  group('scan over a seeded library', () {
    late Directory tempDir;
    late SaltDatabase db;
    late List<String> ids;

    setUpAll(() {
      tempDir = Directory.systemTemp.createTempSync('salt_review_test_');
      db = SaltDatabase.open('${tempDir.path}/salt.db')
        ..upsertSource(slug: 'atk', name: 'ATK', type: 'epub');
      final files =
          (Directory(corpusRecipesDir)
                  .listSync()
                  .whereType<File>()
                  .where(
                    (f) => f.path.endsWith('.yaml'),
                  )
                  .toList()
                ..sort((a, b) => a.path.compareTo(b.path)))
              .take(30);
      ids = [];
      for (final file in files) {
        final recipe = RecipeYamlCodec.decode(file.readAsStringSync()).recipe;
        db.upsertRecipe(
          recipe,
          sourceSlug: 'atk',
          contentHash: contentHashOf(recipe),
        );
        ids.add(recipe.id);
      }
    });

    tearDownAll(() {
      db.dispose();
      tempDir.deleteSync(recursive: true);
    });

    int count(RecipeReviewReport r, String id) =>
        r.categories.firstWhere((c) => c.id == id).count;

    test('a fresh import flags every recipe as No nutrition data', () {
      final report = buildRecipeReviewReport(db, page: 1, limit: 100);
      expect(count(report, 'no_nutrition'), 30);
      expect(
        report.total,
        30,
        reason: 'every recipe has at least the nutrition gap',
      );
      // The categories list is the full registry, in order.
      expect(
        report.categories.map((c) => c.id),
        recipeChecks.map((c) => c.id),
      );
    });

    test('computing nutrition moves a recipe out of No nutrition data', () {
      void seedNutrition(
        String id, {
        required int matched,
        required int total,
        required String status,
      }) {
        db.upsertRecipeNutrition(
          recipeId: id,
          servingBasis: 8,
          basisSet: false,
          caloriesPerServing: 300,
          nutrientsJson: '{}',
          totalGrams: 1000,
          matchedCount: matched,
          totalCount: total,
          status: status,
          ingredientsHash: 'h',
        );
      }

      seedNutrition(ids[0], matched: 12, total: 13, status: 'partial');
      seedNutrition(ids[1], matched: 13, total: 13, status: 'complete');

      final report = buildRecipeReviewReport(db, page: 1, limit: 100);
      expect(
        count(report, 'no_nutrition'),
        28,
        reason: '2 now have a nutrition row',
      );
      expect(
        count(report, 'incomplete_nutrition'),
        1,
        reason: 'the partial one',
      );

      // Filtering narrows the items to the one partial recipe.
      final filtered = buildRecipeReviewReport(
        db,
        page: 1,
        limit: 100,
        issue: 'incomplete_nutrition',
      );
      expect(filtered.items, hasLength(1));
      expect(filtered.items.single.id, ids[0]);
      expect(
        filtered.items.single.issues.map((i) => i.check),
        contains('incomplete_nutrition'),
      );
      // total stays whole-library (the "need attention" number), filter or not.
      expect(filtered.total, greaterThanOrEqualTo(29));
    });

    test('pagination slices the flagged list', () {
      final p1 = buildRecipeReviewReport(db, page: 1, limit: 10);
      final p2 = buildRecipeReviewReport(db, page: 2, limit: 10);
      expect(p1.items, hasLength(10));
      expect(p2.items, hasLength(10));
      expect(
        {
          ...p1.items.map((i) => i.id),
        }.intersection({...p2.items.map((i) => i.id)}),
        isEmpty,
        reason: 'pages do not overlap',
      );
    });

    test('an unknown issue filter is a 422', () {
      expect(
        () => recipeReviewHandler(db, page: 1, limit: 10, issue: 'not_a_check'),
        throwsA(isA<ValidationException>()),
      );
    });

    // Runs last: it adds a recipe, so it must not run before the count tests.
    test('the memoized scan is invalidated by a recipe write', () {
      final before = buildRecipeReviewReport(db, page: 1, limit: 100);
      final noStepsBefore = count(before, 'no_instructions');

      // A new recipe with no steps is a fresh no_instructions flag. If the
      // scan were served from the stale cache (fingerprint ignored), neither
      // the total nor the count would move.
      final flawed = loadCorpusRecipe(
        '0857-rich-chocolate-bundt-cake.yaml',
      ).copyWith(steps: []);
      db.upsertRecipe(
        flawed,
        sourceSlug: 'atk',
        contentHash: contentHashOf(flawed),
      );

      final after = buildRecipeReviewReport(db, page: 1, limit: 100);
      expect(
        after.total,
        before.total + 1,
        reason: 'the write moved the fingerprint, so the scan re-ran',
      );
      expect(count(after, 'no_instructions'), noStepsBefore + 1);
    });
  });

  // Run 095 U1 (the approved mockup docs/mockups/u1-nothing-counted.html):
  // "Nothing to count" — a stored row `complete` with 0 g counted. The four
  // real recipes whose ingredient list holds nothing the label can count,
  // computed through the engine: Tacos Dorados (five toppings with no
  // amount) asks FDC, answered by the recorded fixtures; the Thai chicken
  // (one equipment line), Best Baked Potatoes and Latin Flan (`ingredients:
  // []`) ask nothing — a provider that refuses every request computes them.
  // The three partial 0 g recipes and Ground Beef Tacos (complete, 20/20)
  // on the fixtures.
  group('nothing_to_count on real computed recipes (Run 095 U1)', () {
    late Directory tempDir;
    late SaltDatabase db;
    final refusing = _Refusing();

    Recipe recipe(String slug) => db.recipeByIdOrSlug(slug)!.recipe;

    setUpAll(() async {
      tempDir = Directory.systemTemp.createTempSync('salt_review_u1_');
      final config = ServerConfig(
        dataDir: tempDir.path,
        logLevel: Level.WARNING,
        trustProxy: false,
      );
      db = SaltDatabase.open(config.dbPath);
      final root = Directory('${tempDir.path}/source')..createSync();
      Directory('${root.path}/recipes').createSync();
      for (final file in [..._asksFdc, ..._asksNothing, ..._counted]) {
        File(
          '$corpusRecipesDir/$file',
        ).copySync('${root.path}/recipes/$file');
      }
      importSourceRoot(sourceRootPath: root.path, db: db, config: config);
      final fixtures = FixtureProvider();
      for (final file in [..._asksFdc, ..._counted]) {
        expect(await matchAndCompute(db, fixtures, recipe(_slug(file))), null);
      }
      for (final file in _asksNothing) {
        expect(await matchAndCompute(db, refusing, recipe(_slug(file))), null);
      }
    });

    tearDownAll(() {
      db.dispose();
      tempDir.deleteSync(recursive: true);
    });

    Map<String, String> flagged(String check) => {
      for (final item in buildRecipeReviewReport(
        db,
        page: 1,
        limit: 100,
        issue: check,
      ).items)
        item.slug: item.issues.singleWhere((i) => i.check == check).detail,
    };

    test('the three that ask nothing reached no provider', () {
      expect(refusing.calls, 0);
    });

    test('each of the four is flagged with its detail; the three partial 0 g '
        'recipes stay under Incomplete nutrition only; Ground Beef Tacos is '
        'not flagged', () {
      expect(flagged('nothing_to_count'), {
        'tacos-dorados-crispy-tacos': '5 lines, nothing counted',
        'thai-style-grilled-chicken-with-spicy-sweet-and-sour-dipping-sauce':
            '1 line, nothing counted',
        'best-baked-potatoes': 'no ingredient lines',
        'latin-flan': 'no ingredient lines',
      });
      expect(flagged('incomplete_nutrition'), {
        'homemade-ricotta-cheese': '0 / 4 matched',
        'cold-brew-coffee-concentrate': '2 / 3 matched',
        'sourdough-starter': '1 / 3 matched',
      });
      final report = buildRecipeReviewReport(db, page: 1, limit: 100);
      final category = report.categories.singleWhere(
        (c) => c.id == 'nothing_to_count',
      );
      expect(
        (category.label, category.description, category.count),
        (
          'Nothing to count',
          'Nutrition was computed, but the ingredient list has nothing the '
              'label can count, so the recipe shows no label.',
          4,
        ),
      );
      // Right after Incomplete nutrition in the registry's order.
      final ids = report.categories.map((c) => c.id).toList();
      expect(
        ids.indexOf('nothing_to_count'),
        ids.indexOf('incomplete_nutrition') + 1,
      );
      // The stored rows the rule reads: the seven counted 0 g; Ground Beef
      // Tacos is complete and counted grams.
      for (final file in [..._asksFdc, ..._asksNothing, ..._counted.take(3)]) {
        final row = db.nutritionFor(recipe(_slug(file)).id)!;
        expect((row.totalGrams, row.nutrientsJson), (0, '{}'), reason: file);
      }
      expect(
        db.nutritionFor(recipe('ground-beef-tacos').id)!.status,
        'complete',
      );
      expect(
        db.nutritionFor(recipe('ground-beef-tacos').id)!.totalGrams,
        greaterThan(0),
      );
      expect(
        report.items
            .where((i) => i.slug == 'ground-beef-tacos')
            .expand((i) => i.issues)
            .map((i) => i.check),
        isNot(contains('nothing_to_count')),
      );
    });

    // Runs last: it edits a recipe.
    test('the memoized scan follows a compute that changes the answer: Tacos '
        'Dorados saved with the ingredient lines of Ground Beef Tacos (the '
        'same book page) stays flagged until its Recompute', () async {
      expect(
        flagged('nothing_to_count'),
        contains('tacos-dorados-crispy-tacos'),
      );
      final tacos = recipe('tacos-dorados-crispy-tacos');
      final edited = tacos.copyWith(
        ingredients: recipe('ground-beef-tacos').ingredients,
      );
      db.upsertRecipe(
        edited,
        sourceSlug: db.recipeByIdOrSlug(tacos.id)!.sourceSlug,
        contentHash: contentHashOf(edited),
      );
      // Saved, not recomputed: the stored row still counted nothing.
      expect(
        flagged('nothing_to_count'),
        contains('tacos-dorados-crispy-tacos'),
      );
      final fingerprint = db.recipeReviewFingerprint();
      expect(
        await matchAndCompute(db, FixtureProvider(), recipe(tacos.id)),
        null,
      );
      expect(db.recipeReviewFingerprint(), isNot(fingerprint));
      expect(db.nutritionFor(tacos.id)!.totalGrams, greaterThan(0));
      expect(
        flagged('nothing_to_count').keys,
        isNot(contains('tacos-dorados-crispy-tacos')),
      );
      expect(flagged('nothing_to_count'), hasLength(3));
    });
  });
}

/// The corpus files of the Run 095 U1 group: the one of the four that asks
/// FDC, the three that ask nothing, and the four that count something or
/// need review.
const _asksFdc = ['0478-tacos-dorados-crispy-tacos.yaml'];
const _asksNothing = [
  // ignore: no_adjacent_strings_in_list
  '0556-thai-style-grilled-chicken-with-spicy-sweet-and-sour-'
      'dipping-sauce.yaml',
  '0690-best-baked-potatoes.yaml',
  '0929-latin-flan.yaml',
];
const _counted = [
  '0380-homemade-ricotta-cheese.yaml',
  '0779-cold-brew-coffee-concentrate.yaml',
  '0799-sourdough-starter.yaml',
  '0478-ground-beef-tacos.yaml',
];

String _slug(String file) => file.substring(5, file.length - 5);

/// A provider that refuses every request (no recorded answer, no network).
class _Refusing implements NutritionProvider {
  int calls = 0;

  @override
  Future<List<FdcCandidate>> search(String query) async {
    calls++;
    throw NutritionProviderException('refused: search "$query"');
  }

  @override
  Future<FdcFood?> food(int fdcId) async {
    calls++;
    throw NutritionProviderException('refused: food $fdcId');
  }
}
