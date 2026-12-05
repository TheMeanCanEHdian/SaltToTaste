// R132 (2026-12-04) — a recipe that uses ANOTHER WHOLE RECIPE ("1 recipe
// Chunky Guacamole", "1 recipe double-crust pie dough") is re-read when a
// PERSON'S ACT recomputes that recipe, in the same request, exactly as a
// section's parents are (`recomputeParentsOf`, v47 F3): the match PUT in
// every form, the apply-to-all loops and the withdrawal. A compute
// (`matchAndCompute`) re-reads no reader — pinned in
// nutrition_v135_s_test.dart's S2 group ("a library child's recompute").
// The promise (the grouped queue's `finishes_recipes`) and the report (the
// receipt's `completed_recipes`) count a whole recipe's readers the same way
// as a section's parents.
//
// Real corpus recipes over the recorded FDC answers (FixtureProvider), every
// act through the PUT's own functions ([applyMatchOverride],
// [withdrawLineDecision]). SYNTHESIZED, stated: in the promise case 0973's
// sugar line's score set below the gate (0.3) — no recorded answer leaves a
// whole recipe read by another partial on a line a confirm can count (the
// same state in the apply loop's report case).
import 'dart:convert';
import 'dart:io';

import 'package:logging/logging.dart';
import 'package:salt_server/src/config.dart';
import 'package:salt_server/src/db/salt_database.dart';
import 'package:salt_server/src/handlers/nutrition_handlers.dart';
import 'package:salt_server/src/nutrition/bulk_job.dart';
import 'package:salt_server/src/nutrition/engine.dart';
import 'package:salt_server/src/nutrition/provider.dart';
import 'package:salt_shared/salt_shared.dart';
import 'package:sqlite3/sqlite3.dart' as sq;
import 'package:test/test.dart';

import 'support/corpus.dart';
import 'support/fdc_fixtures.dart';

const String _guac = '0472-chunky-guacamole.yaml';
const String _nachos = '0471-cheesy-nachos-with-guacamole-and-salsa.yaml';
const String _dough = '0973-all-butter-double-crust-pie-dough.yaml';
const String _apple = '0977-classic-apple-pie.yaml';
const String _deepDish = '0978-deep-dish-apple-pie.yaml';
const String _blueberry = '0979-blueberry-pie.yaml';

/// A fresh database on a temp dir; its file path.
(SaltDatabase, String) _open() {
  final dir = Directory.systemTemp.createTempSync('salt-r132-');
  addTearDown(() => dir.deleteSync(recursive: true));
  final config = ServerConfig(
    dataDir: dir.path,
    logLevel: Level.WARNING,
    trustProxy: false,
  );
  final db = SaltDatabase.open(config.dbPath)
    ..upsertSource(slug: 'src', name: 'Test', type: 'book');
  addTearDown(db.dispose);
  return (db, config.dbPath);
}

NutritionProvider _provider() => FixtureProvider(pending: pendingSearches);

/// Every label computed again, in [bulkScopeIds]' order (children first).
Future<void> _sweep(SaltDatabase db) async {
  for (final id in bulkScopeIds(db, BulkScope.all)) {
    expect(
      await matchAndCompute(db, _provider(), nutritionRecipeOf(db, id)!.recipe),
      isNull,
    );
  }
}

/// [files] stored and swept twice (a first sweep of a child and its readers
/// is not always their fixpoint — nutrition_v135_s_test.dart); their ids.
Future<List<String>> _settled(SaltDatabase db, List<String> files) async {
  final ids = <String>[];
  for (final file in files) {
    final r = loadCorpusRecipe(file);
    db.upsertRecipe(r, sourceSlug: 'src', contentHash: contentHashOf(r));
    ids.add(r.id);
  }
  await _sweep(db);
  await _sweep(db);
  return ids;
}

Recipe _recipe(SaltDatabase db, String id) => nutritionRecipeOf(db, id)!.recipe;

bool _fresh(SaltDatabase db, String id) =>
    nutritionIsFresh(db, _recipe(db, id));

IngredientMatchRow _row(SaltDatabase db, String id, int position) =>
    db.ingredientMatchesFor(id).singleWhere((r) => r.position == position);

/// [id]'s rows routed to [child].
List<IngredientMatchRow> _on(SaltDatabase db, String id, String child) => [
  for (final r in db.ingredientMatchesFor(id))
    if (r.childRecipeId == child) r,
];

/// The batch energy of [id]'s label.
double _energy(SaltDatabase db, String id) =>
    batchTotalsOf(db.nutritionFor(id)!)['energy']!;

/// THE S2 PROPERTY over every label: a figure only on a label that reads
/// fresh, and a fresh label shows its stored energy per serving. The labels
/// breaking it (empty: it holds).
List<String> _property(SaltDatabase db) => [
  for (final id in [...db.allRecipeIds(), ...db.sectionKeysWithNutrition()])
    if (db.nutritionFor(id) case final row?)
      if ((row, _fresh(db, id)) case (final row, final fresh)
          when (row.caloriesPerServing != null && !fresh) ||
              (fresh &&
                  row.caloriesPerServing !=
                      ((jsonDecode(row.nutrientsJson) as Map)['energy']
                          as Map?)?['amount']))
        '$id fresh $fresh figure ${row.caloriesPerServing}',
];

/// [ids]' stored rows and labels, every column but [skip], read through a
/// second (read-only) connection: `recipe_id|position` / `recipe_id` → the
/// columns.
Map<String, String> _dump(
  String path,
  Iterable<String> ids, {
  Set<String> skip = const {'updated_at', 'computed_at'},
}) {
  final raw = sq.sqlite3.open(path, mode: sq.OpenMode.readOnly);
  try {
    String cols(sq.Row r) => [
      for (final c in r.keys)
        if (!skip.contains(c)) '$c=${r[c]}',
    ].join(' ');
    final list = jsonEncode(ids.toList());
    return {
      for (final r in raw.select(
        'SELECT * FROM ingredient_matches WHERE recipe_id IN '
        '(SELECT value FROM json_each(?)) ORDER BY recipe_id, position',
        [list],
      ))
        '${r['recipe_id']}|${r['position']}': cols(r),
      for (final r in raw.select(
        'SELECT * FROM recipe_nutrition WHERE recipe_id IN '
        '(SELECT value FROM json_each(?)) ORDER BY recipe_id',
        [list],
      ))
        '${r['recipe_id']}': cols(r),
    };
  } finally {
    raw.dispose();
  }
}

/// The columns a write moves whatever it writes (its time, its stamps).
const Set<String> _moving = {
  'updated_at',
  'computed_at',
  'child_stamp',
  'derived_seq',
};

/// The keys of [a] and [b] whose columns differ.
List<String> _diff(Map<String, String> a, Map<String, String> b) => [
  for (final k in {...a.keys, ...b.keys})
    if (a[k] != b[k]) k,
];

/// Each of [readers] fresh, and stored as a compute of it writes it: its
/// rows and label dumped, then [matchAndCompute] of it alone, then dumped
/// again — no column moved (the act left what the compute writes).
Future<void> _asComputed(
  SaltDatabase db,
  String path,
  List<String> readers,
) async {
  for (final id in readers) {
    expect(_fresh(db, id), isTrue, reason: '$id reads fresh after the act');
    final left = _dump(path, [id]);
    expect(await matchAndCompute(db, _provider(), _recipe(db, id)), isNull);
    expect(_diff(left, _dump(path, [id])), isEmpty, reason: id);
  }
}

void main() {
  group("R132: a person's act re-reads a whole recipe's readers", () {
    test(
      "a skip of chunky-guacamole|0 (the PUT's own function): "
      'cheesy-nachos reads fresh, its |6 carries the new stamp and the share '
      "of the child's new totals, its energy moved by exactly that share; "
      'the un-skip brings every value back',
      () async {
        final (db, path) = _open();
        final [guac, nachos] = await _settled(db, [_guac, _nachos]);
        expect(db.recipesReadingChildren([guac]), [nachos]);
        final before = _dump(path, [guac, nachos], skip: _moving);
        final childEnergy = _energy(db, guac);
        final readerEnergy = _energy(db, nachos);
        final row6 = _row(db, nachos, 6);
        expect((row6.childRecipeId, row6.childShare), (guac, 1.0));
        final raw = nutritionLines(_recipe(db, guac))[0].raw;
        expect(raw, '3 medium, ripe avocados');
        expect(
          await applyMatchOverride(db, _provider(), _recipe(db, guac), 0, {
            'raw': raw,
            'skipped': true,
          }),
          isNull,
        );
        final child = db.nutritionFor(guac)!;
        final after = _row(db, nachos, 6);
        expect(after.childStamp, child.computedAt);
        expect(after.childShare, 1.0);
        expect(after.grams, closeTo(child.totalGrams! * 1.0, 1e-9));
        expect(_fresh(db, nachos), isTrue);
        expect(
          _energy(db, nachos) - readerEnergy,
          closeTo((_energy(db, guac) - childEnergy) * 1.0, 1e-6),
        );
        expect(_energy(db, guac), lessThan(childEnergy));
        final label = db.nutritionFor(nachos)!;
        expect(label.status, 'complete');
        expect(
          label.caloriesPerServing,
          ((jsonDecode(label.nutrientsJson) as Map)['energy'] as Map)['amount'],
        );
        expect(_property(db), isEmpty);

        await applyMatchOverride(db, _provider(), _recipe(db, guac), 0, {
          'raw': raw,
          'skipped': false,
        });
        expect(_fresh(db, nachos), isTrue);
        expect(
          _row(db, nachos, 6).childStamp,
          db.nutritionFor(guac)!.computedAt,
        );
        // Every column back but the stamps a write moves.
        expect(
          _diff(before, _dump(path, [guac, nachos], skip: _moving)),
          isEmpty,
        );
        expect(_property(db), isEmpty);
      },
      skip: skipIfNoCorpus,
    );

    test(
      "a Confirm of 0973's butter line (|5, no apply): its readers 0977 / "
      '0978 / 0979 read fresh, each stored as a compute of it writes it',
      () async {
        final (db, path) = _open();
        final [dough, ...readers] = await _settled(db, [
          _dough,
          _apple,
          _deepDish,
          _blueberry,
        ]);
        expect(db.recipesReadingChildren([dough]), readers);
        final stamp = db.nutritionFor(dough)!.computedAt;
        final raw = nutritionLines(_recipe(db, dough))[5].raw;
        expect(raw, startsWith('16 tablespoons (2 sticks) unsalted butter'));
        await applyMatchOverride(db, _provider(), _recipe(db, dough), 5, {
          'raw': raw,
          'confirmed': true,
        });
        expect(db.nutritionFor(dough)!.computedAt, isNot(stamp));
        for (final id in readers) {
          expect(
            [for (final r in _on(db, id, dough)) r.childStamp],
            [db.nutritionFor(dough)!.computedAt],
            reason: id,
          );
        }
        expect(_property(db), isEmpty);
        await _asComputed(db, path, readers);
      },
      skip: skipIfNoCorpus,
    );

    test(
      "a pick + apply-to-all reaching 0973: blueberry-pie's sugar picked to "
      "brown sugar (168833) for every recipe lands on 0973|3; the child's "
      'readers read fresh, each stored as a compute of it writes it',
      () async {
        final (db, path) = _open();
        final [dough, ...readers] = await _settled(db, [
          _dough,
          _apple,
          _deepDish,
          _blueberry,
        ]);
        final blueberry = readers.last;
        final applied = await applyMatchOverride(
          db,
          _provider(),
          _recipe(db, blueberry),
          4,
          {'fdc_id': 168833, 'apply_to_all': true},
        );
        expect((applied?.recipes, applied?.lines), (2, 2));
        expect(_row(db, dough, 3).fdcId, 168833);
        // Every recipe was complete before: nothing TURNS complete.
        expect(applied?.completedRecipes, isEmpty);
        expect(_property(db), isEmpty);
        await _asComputed(db, path, readers);
      },
      skip: skipIfNoCorpus,
    );

    test(
      "a withdrawal that recomputes a library child: blueberry-pie's "
      'butter line (|8) confirmed, then the decision withdrawn — its '
      "follower 0973|5 re-matched by the compute; 0973's readers read "
      'fresh, each stored as a compute of it writes it',
      () async {
        final (db, path) = _open();
        final [dough, ...readers] = await _settled(db, [
          _dough,
          _apple,
          _deepDish,
          _blueberry,
        ]);
        final blueberry = readers.last;
        final raw = nutritionLines(_recipe(db, blueberry))[8].raw;
        expect(raw, startsWith('2 tablespoons unsalted butter'));
        await applyMatchOverride(db, _provider(), _recipe(db, blueberry), 8, {
          'raw': raw,
          'confirmed': true,
        });
        final stamp = db.nutritionFor(dough)!.computedAt;
        final withdrawn = await withdrawLineDecision(
          db,
          _provider(),
          _recipe(db, blueberry),
          8,
          {'raw': raw, 'withdraw': true},
        );
        expect((withdrawn.lines, withdrawn.recipes), (1, 1));
        expect(db.nutritionFor(dough)!.computedAt, isNot(stamp));
        expect(_property(db), isEmpty);
        await _asComputed(db, path, readers);
      },
      skip: skipIfNoCorpus,
    );

    test(
      "the promise equals the report: 0973's sugar line below the gate "
      '(STATED SYNTHESIZED, 0.3) leaves 0973 and its three readers partial; '
      "the 'sugar' group promises all four; a Confirm of 0973|3 with "
      'apply_to_all completes them, the receipt naming the promise less the '
      "decided line's own recipe",
      () async {
        final (db, path) = _open();
        final [dough, ...readers] = await _settled(db, [
          _dough,
          _apple,
          _deepDish,
          _blueberry,
        ]);
        sq.sqlite3.open(path)
          ..execute(
            'UPDATE ingredient_matches SET confidence = 0.3 '
            'WHERE recipe_id = ? AND position = 3',
            [dough],
          )
          ..dispose();
        await recomputeTotalsResolving(
          db,
          _provider(),
          _recipe(db, dough),
          only: const {},
        );
        for (final id in readers) {
          expect(
            await matchAndCompute(db, _provider(), _recipe(db, id)),
            isNull,
          );
        }
        for (final id in [dough, ...readers]) {
          expect(db.nutritionFor(id)!.status, 'partial', reason: id);
        }
        final group = db
            .nutritionReviewGroups(limit: 1000, offset: 0)
            .singleWhere((g) => g.match.recipeId == dough);
        expect(
          (group.itemKey, group.match.position, group.lines),
          (
            'sugar',
            3,
            1,
          ),
        );
        expect(group.finishes, 4);
        expect(
          [for (final r in group.finishesRecipes) r.id],
          unorderedEquals([dough, ...readers]),
        );
        final groups = db.nutritionReviewGroups(limit: 100000, offset: 0);
        expect(
          groups.fold<int>(0, (sum, g) => sum + g.finishes),
          db.nutritionReviewFinishable().finishable,
        );
        // The app's promise: the group's recipes less the decided line's own.
        final promised = [
          for (final r in group.finishesRecipes)
            if (r.id != dough) r.id,
        ];
        final applied = await applyMatchOverride(
          db,
          _provider(),
          _recipe(db, dough),
          3,
          {
            'raw': _row(db, dough, 3).raw,
            'confirmed': true,
            'apply_to_all': true,
          },
        );
        final receipt = appliedJson(applied!);
        expect(receipt['completed_recipes'], unorderedEquals(promised));
        expect(receipt['completed'], promised.length);
        for (final id in [dough, ...readers]) {
          expect(db.nutritionFor(id)!.status, 'complete', reason: id);
          expect(_fresh(db, id), isTrue, reason: id);
        }
        expect(db.nutritionReviewFinishable().finishable, 0);
        expect(_property(db), isEmpty);
      },
      skip: skipIfNoCorpus,
    );

    test(
      "the apply loop REPORTS a reached recipe's readers: 0973's sugar line "
      'below the gate (STATED SYNTHESIZED, 0.3) leaves 0973 and its three '
      "readers partial; blueberry-pie's sugar picked to brown sugar (168833) "
      'for every recipe lands on 0973|3 — the receipt names 0973 and every '
      'reader it completed, blueberry-pie (completed through its child) too',
      () async {
        final (db, path) = _open();
        final [dough, ...readers] = await _settled(db, [
          _dough,
          _apple,
          _deepDish,
          _blueberry,
        ]);
        sq.sqlite3.open(path)
          ..execute(
            'UPDATE ingredient_matches SET confidence = 0.3 '
            'WHERE recipe_id = ? AND position = 3',
            [dough],
          )
          ..dispose();
        await recomputeTotalsResolving(
          db,
          _provider(),
          _recipe(db, dough),
          only: const {},
        );
        for (final id in readers) {
          expect(
            await matchAndCompute(db, _provider(), _recipe(db, id)),
            isNull,
          );
        }
        for (final id in [dough, ...readers]) {
          expect(db.nutritionFor(id)!.status, 'partial', reason: id);
        }
        final blueberry = readers.last;
        final applied = await applyMatchOverride(
          db,
          _provider(),
          _recipe(db, blueberry),
          4,
          {'fdc_id': 168833, 'apply_to_all': true},
        );
        expect(_row(db, dough, 3).fdcId, 168833);
        // The loop's `_completedBy(0973)`: 0973 itself, then its readers
        // re-read by `recomputeParentsOf`, each turned complete.
        expect(applied!.completedRecipes, unorderedEquals([dough, ...readers]));
        expect(appliedJson(applied)['completed'], 4);
        for (final id in [dough, ...readers]) {
          expect(db.nutritionFor(id)!.status, 'complete', reason: id);
          expect(_fresh(db, id), isTrue, reason: id);
        }
        expect(_property(db), isEmpty);
      },
      skip: skipIfNoCorpus,
    );
  });
}
