// Run 095 U47 (2026-12-04, the orchestrator's ruling under the owner's
// standing matcher authorization): after a bulk sweep's first GLOBAL
// failure the job stops ASKING and goes on from the caches alone
// ([cacheOnly]) — v29 returned there, so a cached library sweep stopped at
// done 0 of 1,198 though most recipes need no request. A recipe whose pass
// would ask is counted failed and left stale; the outage is never its rows'
// state (the owner's ruling on Run 059 O11): no `retry_count`, no
// `food_unavailable` hold, no decided row written.
//
// Real corpus recipes — 0148 Crispy Fried Chicken, 0488 Enchiladas Verdes,
// 0806 Pita Bread, 0857 Rich Chocolate Bundt Cake (no sections; the bulk
// order is their ids') — and recorded FDC answers (FixtureProvider), never
// the network. Synthesized, each a stated exception: FDC failing (a
// provider throwing the scope FdcProvider gives — GLOBAL for a network
// outage, FOOD for one food's 503 detail) and FDC's records missing from
// the cache (food-cache rows deleted, so a pass must ask).
// ignore_for_file: lines_longer_than_80_chars
import 'package:salt_server/src/db/salt_database.dart';
import 'package:salt_server/src/handlers/nutrition_handlers.dart';
import 'package:salt_server/src/nutrition/bulk_job.dart';
import 'package:salt_server/src/nutrition/engine.dart';
import 'package:salt_server/src/nutrition/provider.dart';
import 'package:salt_shared/salt_shared.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:test/test.dart';

import 'nutrition_v26_rule_a_test.dart' as a;
import 'nutrition_v27_rule_a_test.dart' as ra;
import 'nutrition_writepath_test.dart' as wp;
import 'support/corpus.dart';
import 'support/fdc_fixtures.dart';

const _files = [
  '0148-crispy-fried-chicken.yaml',
  '0488-enchiladas-verdes.yaml',
  '0806-pita-bread.yaml',
  '0857-rich-chocolate-bundt-cake.yaml',
];

const _chicken = 'atk-tv-2023-0148-crispy-fried-chicken';
const _enchiladas = 'atk-tv-2023-0488-enchiladas-verdes';
const _pita = 'atk-tv-2023-0806-pita-bread';
const _cake = 'atk-tv-2023-0857-rich-chocolate-bundt-cake';

/// The network down (GLOBAL, as FdcProvider classes it); counts every
/// request that reached it.
class _Down implements NutritionProvider {
  static const reason =
      "Could not reach FoodData Central: SocketException. Check the server's "
      'connectivity.';
  int calls = 0;

  @override
  Future<List<FdcCandidate>> search(String query) async {
    calls += 1;
    throw const NutritionProviderException(reason);
  }

  @override
  Future<FdcFood?> food(int fdcId) async {
    calls += 1;
    throw const NutritionProviderException(reason);
  }
}

/// Every DETAIL a 503 after the retries (FOOD, as FdcProvider classes it);
/// searches answered by [inner]. Counts the details asked.
class _DetailDown implements NutritionProvider {
  _DetailDown(this.inner);
  static const reason =
      'FoodData Central is unavailable (HTTP 503); try again later.';
  final NutritionProvider inner;
  final List<int> ids = [];

  @override
  Future<List<FdcCandidate>> search(String query) => inner.search(query);

  @override
  Future<FdcFood?> food(int fdcId) async {
    ids.add(fdcId);
    throw const NutritionProviderException(reason, scope: FailureScope.food);
  }
}

/// 0148's paprika (asked first in the sweep), 0806's yeast (its confirmed
/// line 1) and honey (its engine line 4).
const _paprika = 171329;
const _yeast = 2710005;
const _honey = 169640;

/// The four recipes stored and computed from the recorded answers (all
/// fresh), 0806's yeast (line 1) CONFIRMED by a person, then the food-cache
/// rows of [uncached] deleted (stated): a pass needing one must ask FDC.
Future<(SaltDatabase, String, FixtureProvider)> _library(
  List<int> uncached,
) async {
  final (db, path) = a.pathDb();
  final fixture = FixtureProvider(pending: pendingSearches);
  for (final file in _files) {
    final r = loadCorpusRecipe(file);
    wp.saveRecipe(db, r);
    await matchAndCompute(db, fixture, r);
  }
  final pita = nutritionRecipeOf(db, _pita)!.recipe;
  await applyMatchOverride(db, fixture, pita, 1, {
    'raw': nutritionLines(pita)[1].raw,
    'confirmed': true,
  });
  final marks = List.filled(uncached.length, '?').join(', ');
  sqlite3.open(path)
    ..execute('DELETE FROM fdc_food_cache WHERE fdc_id IN ($marks)', uncached)
    ..dispose();
  return (db, path, fixture);
}

/// Every stored row and label, write-time columns aside (`updated_at`,
/// `child_stamp`, `computed_at`), for [ids] (all when null).
String _stored(String path, [List<String>? ids]) {
  final raw = sqlite3.open(path);
  final marks = List.filled(ids?.length ?? 0, '?').join(', ');
  final where = ids == null ? '' : 'WHERE recipe_id IN ($marks)';
  final args = ids ?? const <String>[];
  try {
    return [
      for (final row in raw.select(
        'SELECT recipe_id, position, raw, fdc_id, description, data_type, '
        'confidence, grams, gram_source, status, item_key, hold, derived_seq, '
        'retry_count, child_recipe_id, child_share, parts, held_on '
        'FROM ingredient_matches $where ORDER BY recipe_id, position',
        args,
      ))
        row.values.join('|'),
      for (final row in raw.select(
        'SELECT recipe_id, serving_basis, calories_per_serving, nutrients, '
        'total_grams, matched_count, total_count, status, ingredients_hash, '
        'layout_seq, totals, computing, basis_set, line_sums '
        'FROM recipe_nutrition $where ORDER BY recipe_id',
        args,
      ))
        row.values.join('|'),
    ].join('\n');
  } finally {
    raw.dispose();
  }
}

/// Each of [id]'s rows: position → `retry_count`.
Map<int, int> _retries(String path, String id) {
  final raw = sqlite3.open(path);
  try {
    return {
      for (final row in raw.select(
        'SELECT position, retry_count FROM ingredient_matches '
        'WHERE recipe_id = ? ORDER BY position',
        [id],
      ))
        row['position'] as int: row['retry_count'] as int,
    };
  } finally {
    raw.dispose();
  }
}

/// [id]'s stored stamp (`ingredients_hash`).
String _stamp(String path, String id) {
  final raw = sqlite3.open(path);
  try {
    return raw.select(
          'SELECT ingredients_hash FROM recipe_nutrition WHERE recipe_id = ?',
          [id],
        ).single['ingredients_hash']
        as String;
  } finally {
    raw.dispose();
  }
}

/// How many of [id]'s rows are held `food_unavailable`.
int _heldUnavailable(SaltDatabase db, String id) => db
    .ingredientMatchesFor(id)
    .where((m) => m.hold == foodUnavailableHold)
    .length;

Future<Map<String, Object?>> _sweep(
  SaltDatabase db,
  NutritionProvider provider,
) async {
  final job = startBulkJob(db, provider, scope: BulkScope.all)!;
  await ra.settle();
  return db.nutritionJob(job)!;
}

bool _fresh(SaltDatabase db, String id) =>
    nutritionIsFresh(db, nutritionRecipeOf(db, id)!.recipe);

List<Object?> _counts(Map<String, Object?> job) => [
  job['status'],
  job['total'],
  job['done'],
  job['failed'],
];

void main() {
  group('Run 095 U47: after a GLOBAL failure a bulk sweep goes on from the '
      'caches alone', () {
    test(
      "P1/P2/P3/P6 — the network down at the sweep's first request (0148's "
      'paprika): ONE request for the whole job; 0488 and 0857, needing none, '
      'computed as a healthy sweep computes them and counted done; 0806, '
      'whose pass would ask (its confirmed yeast, its engine honey), counted '
      'failed with no retry count, no hold, its decided row unwritten and '
      'its stamp cleared (stale: the next sweep asks again); the job '
      '`failed`, done 2 + failed 2 = the 4 visited, "stopped at" once',
      () async {
        final (db, path, _) = await _library([_paprika, _yeast, _honey]);
        final yeastBefore = db
            .ingredientMatchesFor(_pita)
            .singleWhere((m) => m.position == 1);
        final pitaBefore = _stored(path, [_pita]);
        final pitaStamp = _stamp(path, _pita);
        final pitaLabel = db.nutritionFor(_pita)!;
        final pitaCard = '$_pita|${pitaLabel.servingBasis}|';
        expect(pitaLabel.caloriesPerServing, isNotNull);
        expect(
          pitaBefore,
          contains('$pitaCard${pitaLabel.caloriesPerServing}|'),
        );
        final down = _Down();
        final job = await _sweep(db, down);
        // P1: no request after the first failure, every id visited (P6).
        expect(down.calls, 1);
        expect(_counts(job), ['failed', 4, 2, 2]);
        expect(job['log'], ['stopped at $_chicken: ${_Down.reason}']);
        // P2: the twin library swept healthy (the recorded answers).
        final (twin, twinPath, twinFixture) = await _library([
          _paprika,
          _yeast,
          _honey,
        ]);
        expect(_counts(await _sweep(twin, twinFixture)), ['done', 4, 4, 0]);
        expect(
          _stored(path, [_enchiladas, _cake]),
          _stored(twinPath, [_enchiladas, _cake]),
        );
        expect([_fresh(db, _enchiladas), _fresh(db, _cake)], [true, true]);
        // P3: the outage is never a row's state.
        for (final id in [_chicken, _pita]) {
          expect(_retries(path, id).values.toSet(), {0}, reason: id);
          expect(_heldUnavailable(db, id), 0, reason: id);
          expect(_fresh(db, id), isFalse, reason: id);
        }
        final yeast = db
            .ingredientMatchesFor(_pita)
            .singleWhere((m) => m.position == 1);
        expect(
          (yeast.status, yeast.updatedAt, yeast.derivedSeq),
          ('confirmed', yeastBefore.updatedAt, yeastBefore.derivedSeq),
          reason: 'the decided row: no write',
        );
        // What 0806's pass wrote: its stamp cleared and, with it, its card
        // figure (re-pinned 2026-12-04, Run 095 S2's owner gate: a label
        // left `interrupted` shows no kcal on a card), nothing else.
        expect(
          _stored(path, [_pita]),
          pitaBefore
              .replaceFirst(
                '|$pitaStamp|',
                '|${SaltDatabase.interruptedStamp}$pitaStamp|',
              )
              .replaceFirst(
                '$pitaCard${pitaLabel.caloriesPerServing}|',
                '${pitaCard}null|',
              ),
        );
        expect(bulkScopeIds(db, BulkScope.stale), [_chicken, _pita]);
      },
      skip: skipIfNoCorpus,
    );

    test(
      'P4 CONVERGENCE — the outage sweep, then a healthy one, ends in the '
      'same stored library as the healthy sweep alone (write-time columns '
      'aside), asking FDC the same requests; the healthy job `done`',
      () async {
        final (db, path, _) = await _library([_paprika, _yeast, _honey]);
        await _sweep(db, _Down());
        final after = FixtureProvider(pending: pendingSearches);
        expect(_counts(await _sweep(db, after)), ['done', 4, 4, 0]);
        final (twin, twinPath, _) = await _library([
          _paprika,
          _yeast,
          _honey,
        ]);
        final alone = FixtureProvider(pending: pendingSearches);
        expect(_counts(await _sweep(twin, alone)), ['done', 4, 4, 0]);
        expect(_stored(path), _stored(twinPath));
        expect(
          (after.searchCalls, after.foodCalls),
          (alone.searchCalls, alone.foodCalls),
        );
        expect(bulkScopeIds(db, BulkScope.stale), isEmpty);
      },
      skip: skipIfNoCorpus,
    );

    test(
      'P5 — a DETAIL outage (every detail a 503, FOOD): 0148 asks three '
      "failing details and suspends (one recipe: its rows' state, counted, "
      "the recipe done), 0806's confirmed yeast is the fourth — the outage "
      'spans two recipes, it escalates and the count it took STAYS on its '
      'row; the job then asks nothing more: 0857, whose cocoa no cache '
      'holds, failed with NO count; 0488 done',
      () async {
        const cocoa = 169593;
        final threeOf0148 = [_paprika, 2705393, 171447];
        final (db, path, fixture) = await _library([
          ...threeOf0148,
          _yeast,
          cocoa,
        ]);
        final down = _DetailDown(fixture);
        final job = await _sweep(db, down);
        expect(down.ids, [...threeOf0148, _yeast]);
        expect(_counts(job), ['failed', 4, 2, 2]);
        expect(job['log'], [
          '$_chicken: ${_DetailDown.reason}',
          'stopped at $_pita: ${_DetailDown.reason}',
        ]);
        Map<int, int> counted(String id) => {
          for (final m in db.ingredientMatchesFor(id))
            if (_retries(path, id)[m.position]! > 0)
              m.position: _retries(path, id)[m.position]!,
        };
        expect(
          db
              .ingredientMatchesFor(_chicken)
              .where((m) => counted(_chicken).containsKey(m.position))
              .map((m) => m.fdcId)
              .toSet(),
          threeOf0148.toSet(),
        );
        expect(counted(_chicken).values.toSet(), {1});
        expect(counted(_pita), {1: 1}, reason: 'the tipping request (P5)');
        expect(counted(_cake), isEmpty, reason: 'never asked (P3)');
        expect(_heldUnavailable(db, _cake), 0);
        expect(_fresh(db, _cake), isFalse);
        expect(_fresh(db, _enchiladas), isTrue);
      },
      skip: skipIfNoCorpus,
    );

    test(
      "P7 — only the bulk sweep goes on: a single recipe's compute job "
      'still stops on a GLOBAL failure as before (0806 alone: two requests, '
      '`failed` 0 of 1, its reason in the log, no count on a row)',
      () async {
        final (db, path, _) = await _library([_yeast, _honey]);
        final down = _Down();
        final job = startRecipeComputeJob(
          db,
          down,
          nutritionRecipeOf(db, _pita)!.recipe,
        );
        await ra.settle(recipeId: _pita);
        expect(_counts(db.nutritionJob(job)!), ['failed', 1, 0, 1]);
        expect(db.nutritionJob(job)!['log'], ['$_pita: ${_Down.reason}']);
        // The confirmed yeast's failure leaves its row underived and the
        // pass goes on (v28); the engine honey's then throws.
        expect(down.calls, 2);
        expect(_retries(path, _pita).values.toSet(), {0});
      },
      skip: skipIfNoCorpus,
    );
  });
}
