// Matcher v155, the frying oil the plan sizes nothing for (engine.dart
// `_unsizedOilFlag`; the rule is written there): an engine row counted 0 g
// whose line is a frying oil with no fried food the plan can size keeps its
// 0 g and its label, and its basis carries the approximation. Every value is
// the compute of the WHOLE corpus recipe on the recorded real FDC answers
// (FixtureProvider), never the network; the group skips without
// SALT_CORPUS_DIR.
// ignore_for_file: lines_longer_than_80_chars
import 'dart:io';

import 'package:salt_server/src/db/salt_database.dart';
import 'package:salt_server/src/handlers/nutrition_handlers.dart';
import 'package:salt_server/src/nutrition/engine.dart';
import 'package:salt_shared/salt_shared.dart';
import 'package:test/test.dart';

import 'support/corpus.dart';
import 'support/fdc_fixtures.dart';

/// ATK 1077, Turkey Thigh Confit with Citrus-Mustard Sauce: line 6 "6 cups
/// duck fat, chicken fat, or vegetable oil for confit" is the engine's
/// frying oil (step 2 heats it to 165 degrees and submerges the thighs) and
/// no fried food is sized; line 2 "2½ tablespoons table salt for curing" is
/// a rinsed cure counted 0 g on the same fallback (the neighbour).
const _file = '1077-turkey-thigh-confit-with-citrus-mustard-sauce.yaml';
const _oil = 6;
const _cure = 2;

void main() {
  group('matcher v155 (the unsized frying oil)', skip: skipIfNoCorpus, () {
    late Directory dir;
    late SaltDatabase db;
    final fx = FixtureProvider();

    setUp(() {
      dir = Directory.systemTemp.createTempSync('salt-v155-oil-');
      db = SaltDatabase.open('${dir.path}/salt.db')
        ..upsertSource(slug: 'atk', name: 'ATK', type: 'epub');
    });

    tearDown(() {
      db.dispose();
      dir.deleteSync(recursive: true);
    });

    Future<Recipe> computed() async {
      final r = loadCorpusRecipe(_file);
      db.upsertRecipe(r, sourceSlug: 'atk', contentHash: r.id);
      final stored = db.recipeByIdOrSlug(r.id)!.recipe;
      expect(await matchAndCompute(db, fx, stored), isNull);
      return db.recipeByIdOrSlug(r.id)!.recipe;
    }

    Future<Map<String, Object?>> matchAt(Recipe r, int position) async =>
        ((await matchesBody(db, fx, r))['items']! as List)
                .cast<Map<String, Object?>>()
                .firstWhere((x) => x['position'] == position)['match']!
            as Map<String, Object?>;

    test('the oil: 0 g, the label complete, its basis approximate', () async {
      final r = await computed();
      final row = db
          .ingredientMatchesFor(r.id)
          .singleWhere((m) => m.position == _oil);
      expect(
        (row.status, row.grams, row.gramSource),
        ('auto', 0.0, 'discarded'),
      );
      expect(db.nutritionFor(r.id)!.status, 'complete');
      expect(
        (await matchAt(r, _oil))['gram_basis'],
        'discarded in cooking — counted as 0 g · approximate (frying oil: what the fried food absorbs is not counted — no USDA figure for it) · approximation (counted as Fat, goose)',
      );
    });

    test(
      'neighbour: the rinsed cure on the same fallback keeps its words',
      () async {
        final r = await computed();
        expect(
          (await matchAt(r, _cure))['gram_basis'],
          'discarded in cooking — counted as 0 g',
        );
      },
    );

    test("a person's Confirm reads its own words, typed grams count", () async {
      final r = await computed();
      final raw = nutritionLines(r)[_oil].raw;
      await applyMatchOverride(db, fx, r, _oil, {
        'raw': raw,
        'confirmed': true,
      });
      expect(
        (await matchAt(r, _oil))['gram_basis'],
        'poured away — counted as 0 g · approximation (counted as Fat, goose)',
      );
      final before = db.nutritionFor(r.id)!.caloriesPerServing!;
      await applyMatchOverride(db, fx, r, _oil, {'raw': raw, 'grams': 60});
      final m = await matchAt(r, _oil);
      expect(
        (m['grams'], m['gram_basis']),
        (
          60.0,
          'entered by hand · approximation (counted as Fat, goose)',
        ),
      );
      expect(db.nutritionFor(r.id)!.caloriesPerServing, greaterThan(before));
    });
  });
}
