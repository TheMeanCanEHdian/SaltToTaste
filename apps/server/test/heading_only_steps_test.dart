/// A step may be only a heading: the server's check, the export and the
/// rescan, the import, the search and one nutrition compute. Each document is
/// a real ChefSteps recipe cut down to a few keys (the file is named above
/// it), so no corpus is needed.
library;

import 'dart:io';

import 'package:logging/logging.dart';
import 'package:salt_server/src/config.dart';
import 'package:salt_server/src/db/salt_database.dart';
import 'package:salt_server/src/exceptions.dart';
import 'package:salt_server/src/nutrition/engine.dart' show matchAndCompute;
import 'package:salt_server/src/search/fts_compiler.dart';
import 'package:salt_server/src/services/import_service.dart';
import 'package:salt_server/src/services/library_io.dart';
import 'package:salt_server/src/services/library_scan.dart';
import 'package:salt_server/src/services/recipe_edit_service.dart';
import 'package:salt_shared/salt_shared.dart';
import 'package:test/test.dart';

import 'support/fdc_fixtures.dart';

/// chefsteps/recipes/smokerless-smoked-chicken.yaml, step 8 between two of
/// its neighbours.
const _chicken = [
  {
    'number': 1,
    'label': 'Glaze',
    'text':
        'Grab a brush and paint both halves of your chicken with an even '
        'layer of glaze.',
  },
  {'number': 2, 'label': 'Preheat oven to 195 °F', 'text': ''},
  {
    'number': 3,
    'label': 'Bake, reglaze three times',
    'text': 'Place the chicken in the oven and cook for 10 minutes.',
  },
];

/// chefsteps/recipes/french-country-bread-in-one-day.yaml: a counter (3), two
/// headings without a text (12, 31) and three steps with one.
const _bread = '''
id: chefsteps-french-country-bread-in-one-day
kind: recipe
title: French Country Bread in One Day
slug: french-country-bread-in-one-day
source: {name: ChefSteps, type: website}
servings: null
ingredients:
- group: null
  items:
  - raw: 400 gram Bread flour
    amounts:
    - {measure: weight, quantity: '400', unit: gram, approximate: false, primary: true}
    item: Bread flour
    prep: null
  - raw: 300 gram Water
    amounts:
    - {measure: weight, quantity: '300', unit: gram, approximate: false, primary: true}
    item: Water
    prep: null
  - raw: 4 gram Salt
    amounts:
    - {measure: weight, quantity: '4', unit: gram, approximate: false, primary: true}
    item: Salt
    prep: null
steps:
- {number: 3, kind: unnumbered, label: Step 3, text: ''}
- number: 7
  kind: unnumbered
  label: Add the salt
  text: Since salt can thwart the growth of yeast, add it here, after the yeast has fully proofed.
- {number: 12, kind: unnumbered, label: 'After 24 hours, it should look like this', text: ''}
- number: 13
  kind: step
  label: Get ready to shape the bread dough
  text: Pour the dough out onto a lightly floured work surface.
- {number: 31, kind: step, label: Baking—here is the game plan, text: ''}
- number: 32
  kind: unnumbered
  label: Baking the bread—phase one
  text: Lower the preheat temperature and set the oven to 230 °C.
''';

/// chefsteps/recipes/lemon-beurre-blanc-sous-vide-sauce.yaml: a heading
/// without a text (1), an entry with neither (2) and two steps with both.
const _sauce = '''
id: chefsteps-lemon-beurre-blanc-sous-vide-sauce
kind: recipe
title: Lemon Beurre Blanc Sous Vide Sauce
slug: lemon-beurre-blanc-sous-vide-sauce
source: {name: ChefSteps, type: website}
servings: null
ingredients:
- group: null
  items:
  - {raw: 5 gram Kosher salt, amounts: [], item: Kosher salt, prep: null}
steps:
- {number: 1, kind: unnumbered, label: Make this meal with this sauce, text: ''}
- {number: 2, kind: unnumbered, label: null, text: ''}
- number: 3
  kind: step
  label: Cook the vegetables
  text: Set a small saucepan on medium-high heat.
- number: 4
  kind: step
  label: Add the liquids
  text: Turn the heat to medium-low.
''';

void main() {
  late Directory dir;
  late ServerConfig config;
  late SaltDatabase db;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('salt-heading-only');
    config = ServerConfig(
      dataDir: '${dir.path}/data',
      logLevel: Level.WARNING,
      trustProxy: false,
    );
    db = SaltDatabase.open(config.dbPath);
  });

  tearDown(() {
    db.dispose();
    dir.deleteSync(recursive: true);
  });

  Recipe create(List<Map<String, Object?>> steps) => createRecipe(db, config, {
    'title': 'Smokerless Smoked Chicken',
    'steps': steps,
  }).recipe;

  Matcher refusedWith(String message) => throwsA(
    isA<ValidationException>().having((e) => e.message, 'message', message),
  );

  group('the check', () {
    const needsText = "'step text' must be 1-10000 characters.";

    test('a step with a heading may have no text, in a sub-recipe too', () {
      final created = create(_chicken);
      expect(created.steps[1].label, 'Preheat oven to 195 °F');
      expect(created.steps[1].text, isEmpty);
      final updated = updateRecipe(db, config, created.id, {
        'subsections': [
          {'title': 'Glaze', 'kind': 'component', 'steps': _chicken},
        ],
      }).recipe;
      expect(updated.subsections.single.steps![1].text, isEmpty);
    });

    test('a step with neither is refused as before', () {
      for (final label in [null, ' ']) {
        final step = {'number': 1, 'label': label, 'text': ''};
        expect(() => create([step]), refusedWith(needsText));
        expect(
          () => createRecipe(db, config, {
            'title': 'Smokerless Smoked Chicken',
            'subsections': [
              {
                'title': 'Glaze',
                'kind': 'component',
                'steps': [step],
              },
            ],
          }),
          refusedWith(needsText),
        );
      }
    });

    test('the caps hold with a heading and without a text', () {
      expect(
        () => create([
          {'number': 1, 'label': 'Glaze', 'text': 'a' * 10001},
        ]),
        refusedWith(needsText),
      );
      expect(
        () => create([
          {'number': 1, 'label': 'a' * 201, 'text': ''},
        ]),
        refusedWith("'step label' must be at most 200 characters."),
      );
      expect(
        () => create([for (var i = 0; i < 121; i++) _chicken[1]]),
        refusedWith('At most 120 steps.'),
      );
    });
  });

  group('the library file', () {
    test('an export reads back equal and is in sync; an edit by hand beside '
        'the heading is taken', () {
      final created = create(_chicken);
      final file = File(exportPathFor(config, manualSourceSlug, created.id));
      final text = file.readAsStringSync();
      expect(RecipeYamlCodec.decode(text).recipe, created);
      var report = scanLibrary(db: db, config: config);
      expect(report.skipped, isEmpty);
      expect(report.updatedFromDisk, isEmpty);

      file.writeAsStringSync(
        text.replaceFirst('cook for 10 minutes', 'cook for 12 minutes'),
      );
      report = scanLibrary(db: db, config: config);
      expect(report.updatedFromDisk, [created.id]);
      final steps = db.recipeByIdOrSlug(created.id)!.recipe.steps;
      expect(steps[1], created.steps[1]);
      expect(steps[2].text, contains('12 minutes'));
    });

    test('a step a person emptied of both is reported, the file kept', () {
      final created = create(_chicken);
      final file = File(exportPathFor(config, manualSourceSlug, created.id));
      final edited = file.readAsStringSync().replaceFirst(
        'label: Preheat oven to 195 °F',
        'label: null',
      );
      file.writeAsStringSync(edited);
      final report = scanLibrary(db: db, config: config);
      expect(
        report.skipped.single.reason,
        "fails validation: 'step text' must be 1-10000 characters.",
      );
      expect(file.readAsStringSync(), edited);
      expect(db.recipeByIdOrSlug(created.id)!.recipe, created);
    });
  });

  test('an import keeps the headings, leaves out the entries without words '
      'and numbers the rest 1, 2, 3', () {
    final root = Directory('${dir.path}/chefsteps/recipes')
      ..createSync(recursive: true);
    File('${root.parent.path}/source.yaml').writeAsStringSync(
      'name: ChefSteps\ntype: website\n',
    );
    File('${root.path}/bread.yaml').writeAsStringSync(_bread);
    File('${root.path}/sauce.yaml').writeAsStringSync(_sauce);

    final summary = importSourceRoot(
      sourceRootPath: root.parent.path,
      db: db,
      config: config,
    );

    expect((summary.imported, summary.skipped, summary.failed), (2, 0, 0));
    expect(summary.warnings, isEmpty);
    List<(int, String?, bool)> steps(String slug) => [
      for (final s in db.recipeByIdOrSlug(slug)!.recipe.steps)
        (s.number, s.label, s.text.isEmpty),
    ];
    expect(steps('french-country-bread-in-one-day'), [
      (1, 'Add the salt', false),
      (2, 'After 24 hours, it should look like this', true),
      (3, 'Get ready to shape the bread dough', false),
      (4, 'Baking—here is the game plan', true),
      (5, 'Baking the bread—phase one', false),
    ]);
    expect(steps('lemon-beurre-blanc-sous-vide-sauce'), [
      (1, 'Make this meal with this sauce', true),
      (2, 'Cook the vegetables', false),
      (3, 'Add the liquids', false),
    ]);
  });

  test('a search in the directions finds the heading of a step without a '
      'text, and no other heading', () {
    final created = create(_chicken);
    updateRecipe(db, config, created.id, {
      'subsections': [
        {
          'title': 'Skin',
          'kind': 'component',
          // The same recipe's step 11.
          'steps': [
            {'number': 1, 'label': 'Preheat oven to 395 °F', 'text': ''},
          ],
        },
      ],
    });
    int hits(String query) => db
        .searchCards(
          compileSearch(parseSearchQuery(query).root!),
          page: 1,
          limit: 10,
        )
        .total;
    expect(hits('direction:preheat'), 1);
    expect(hits('direction:195'), 1);
    expect(hits('direction:395'), 1, reason: 'a sub-recipe');
    expect(hits('direction:brush'), 1, reason: 'a text, as before');
    expect(hits('direction:reglaze'), 0, reason: 'the heading over a text');
  });

  test('nutrition computes a recipe with heading-only steps, as without '
      'them', () async {
    Future<List<Map<String, Object?>>> compute(Recipe recipe) async {
      db
        ..upsertSource(slug: 'chefsteps', name: 'ChefSteps', type: 'website')
        ..upsertRecipe(recipe, sourceSlug: 'chefsteps', contentHash: 'h');
      expect(await matchAndCompute(db, FixtureProvider(), recipe), isNull);
      final label = db.nutritionFor(recipe.id)!;
      expect((label.status, label.matchedCount), ('complete', 3));
      return [
        {'totals': label.totalsJson, 'grams': label.totalGrams},
        for (final row in db.ingredientMatchesFor(recipe.id))
          {
            'raw': row.raw,
            'food': row.fdcId,
            'grams': row.grams,
            'status': row.status,
          },
      ];
    }

    final bread = RecipeYamlCodec.decode(_bread).recipe;
    expect(bread.steps.where((s) => s.text.isEmpty), hasLength(2));
    final withHeadings = await compute(bread);
    expect(withHeadings.first['totals'], isNotNull);
    expect(withHeadings[1]['grams'], 400);
    expect(withHeadings[3]['grams'], 4);
    final without = bread.copyWith(
      id: 'without',
      slug: 'without',
      steps: [
        for (final s in bread.steps)
          if (s.text.isNotEmpty) s,
      ],
    );
    expect(await compute(without), withHeadings);
  });
}
