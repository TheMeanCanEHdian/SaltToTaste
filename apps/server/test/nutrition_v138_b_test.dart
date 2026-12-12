// Matcher v138, lane B1 (KNOWN-GAPS L11, ruled 2026-12-09) — a person's
// Recompute (the per-recipe compute JOB: `POST /recipes/<id>/nutrition/
// compute`, the stale banner's "Recompute" and the empty state's "Compute")
// re-reads, after its compute and in the same job, the recipes reading what
// it computed: the recipe used whole (R132's readers) and each section it
// computed (a section's parents) — one level, no request, never the job's
// own recipe. Not `matchAndCompute` (nutrition_v135_s_test.dart's S2 group
// pins that a compute alone re-reads none) and not the bulk sweep.
//
// Real corpus recipes over the recorded FDC answers (FixtureProvider): the
// readers of 0973 are 0977 / 0978 / 0979 — the brief's fourth, 0981
// sweet-cherry-pie, is not recorded ("sweet cherries or frozen cherries"
// throws `unrecorded fixture`); it is measured on the library's copy. The
// stale state the app offers the button in is made the way production makes
// it: a writer's mark left held, then the boot's reset
// ([SaltDatabase.resetInterruptedComputes]: `interrupted`). SYNTHESIZED,
// stated: 0973's "1 tablespoon sugar" edited to "2 tablespoons" (P4, the
// same edit nutrition_v135_s_test.dart makes) — a person's edit no corpus
// text is.
import 'dart:convert';
import 'dart:io';

import 'package:logging/logging.dart';
import 'package:salt_server/src/config.dart';
import 'package:salt_server/src/db/salt_database.dart';
import 'package:salt_server/src/nutrition/bulk_job.dart';
import 'package:salt_server/src/nutrition/engine.dart';
import 'package:salt_server/src/nutrition/provider.dart';
import 'package:salt_server/src/services/recipe_edit_service.dart';
import 'package:salt_shared/salt_shared.dart';
import 'package:sqlite3/sqlite3.dart' as sq;
import 'package:test/test.dart';

import 'support/corpus.dart';
import 'support/fdc_fixtures.dart';

const String _dough = '0973-all-butter-double-crust-pie-dough.yaml';
const String _apple = '0977-classic-apple-pie.yaml';
const String _deepDish = '0978-deep-dish-apple-pie.yaml';
const String _blueberry = '0979-blueberry-pie.yaml';
const String _pieHost = '0972-basic-double-crust-pie-dough.yaml';
const String _quiche = '0742-quiche-lorraine.yaml';
const String _pumpkin = '0987-pumpkin-pie.yaml';
const String _pecan = '0988-pecan-pie.yaml';
const String _lemon = '0989-lemon-meringue-pie.yaml';
const String _single = 'Basic Single-Crust Pie Dough';

/// A fresh database on a temp dir, its config and its file path.
(SaltDatabase, ServerConfig, String) _open() {
  final dir = Directory.systemTemp.createTempSync('salt-v138b-');
  addTearDown(() => dir.deleteSync(recursive: true));
  final config = ServerConfig(
    dataDir: dir.path,
    logLevel: Level.WARNING,
    trustProxy: false,
  );
  final db = SaltDatabase.open(config.dbPath)
    ..upsertSource(slug: 'src', name: 'Test', type: 'book');
  addTearDown(db.dispose);
  return (db, config, config.dbPath);
}

FixtureProvider _provider() => FixtureProvider(pending: pendingSearches);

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

/// (fresh, the card's figure) of [id].
(bool, double?) _state(SaltDatabase db, String id) =>
    (_fresh(db, id), db.nutritionFor(id)!.caloriesPerServing);

/// [ids] left stale as production leaves them: a writer's mark held, then
/// the boot's reset (`interrupted`, the figure cleared).
void _interrupt(SaltDatabase db, List<String> ids) {
  for (final id in ids) {
    expect(db.markComputing(id), isTrue);
  }
  expect(db.resetInterruptedComputes(), ids.length);
}

/// A person's Recompute of [id]: the per-recipe job, run to its end; its
/// status.
Future<String> _recompute(
  SaltDatabase db,
  String id, {
  NutritionProvider? provider,
}) async {
  final job = startRecipeComputeJob(
    db,
    provider ?? _provider(),
    _recipe(db, id),
  );
  while (recipeComputeJobId(id) != null) {
    await Future<void>.delayed(const Duration(milliseconds: 5));
  }
  return db.nutritionJob(job)!['status']! as String;
}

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

/// [ids]' stored rows and labels, every column (timestamps too), through a
/// second read-only connection: `recipe_id|position` / `recipe_id` → the
/// columns.
Map<String, String> _dump(String path, Iterable<String> ids) {
  final raw = sq.sqlite3.open(path, mode: sq.OpenMode.readOnly);
  try {
    String cols(sq.Row r) => [for (final c in r.keys) '$c=${r[c]}'].join(' ');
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

/// From now on, every write of a label's totals in [path] counted by recipe
/// id (a trigger on `computed_at`, set by each write of totals) — how many
/// times a job wrote each label ([_writes]).
void _countWrites(String path) {
  final raw = sq.sqlite3.open(path);
  try {
    raw
      ..execute('CREATE TABLE label_writes (recipe_id TEXT)')
      ..execute(
        'CREATE TRIGGER label_write_count AFTER UPDATE OF computed_at ON '
        'recipe_nutrition BEGIN INSERT INTO label_writes VALUES '
        '(NEW.recipe_id); END',
      );
  } finally {
    raw.dispose();
  }
}

/// The label writes [_countWrites] counted: recipe id → writes.
Map<String, int> _writes(String path) {
  final raw = sq.sqlite3.open(path, mode: sq.OpenMode.readOnly);
  try {
    return {
      for (final r in raw.select(
        'SELECT recipe_id, count(*) AS n FROM label_writes GROUP BY recipe_id '
        'ORDER BY recipe_id',
      ))
        r['recipe_id'] as String: r['n'] as int,
    };
  } finally {
    raw.dispose();
  }
}

/// Each of [ids] fresh and stored as a compute of it alone writes it: its
/// card figure unmoved by [matchAndCompute] of it (the re-read handed it
/// what its own compute would).
Future<void> _asComputed(SaltDatabase db, List<String> ids) async {
  for (final id in ids) {
    expect(_fresh(db, id), isTrue, reason: '$id reads fresh');
    final figure = db.nutritionFor(id)!.caloriesPerServing;
    expect(await matchAndCompute(db, _provider(), _recipe(db, id)), isNull);
    expect(db.nutritionFor(id)!.caloriesPerServing, figure, reason: id);
  }
}

void main() {
  group(
    "B1: a person's Recompute re-reads the recipes reading what it computed",
    () {
      test(
        'P1: 0973 all-butter pie dough left stale (the boot reset), its '
        'Recompute job: 0977 / 0978 / 0979 read fresh with their '
        'figures (on 3a60210: stale, no figure); no request',
        () async {
          final (db, _, _) = _open();
          final [child, ...readers] = await _settled(db, [
            _dough,
            _apple,
            _deepDish,
            _blueberry,
          ]);
          expect(db.recipesReadingChildren([child]), readers);
          final figures = [
            for (final id in readers) db.nutritionFor(id)!.caloriesPerServing,
          ];
          expect(figures, [556.21, 593.23, 559.43]);
          expect(_state(db, child), (true, 3026.12));
          _interrupt(db, [child]);
          expect(_state(db, child), (false, null));
          // RE-PIN (v142, 2026-12-11, lane D2 — KNOWN-GAPS v132): the
          // readers read their library child's stamp as a section's, so the
          // child's `interrupted` stales them — was: fresh. Their figures
          // stay until a compute: the boot reset syncs no reader's card
          // (the rare state KNOWN-GAPS "v136 (S2)" states for a section,
          // L41's — measured here for a library child).
          expect(
            [for (final id in readers) _state(db, id)],
            [
              for (final f in figures) (false, f),
            ],
          );
          final provider = _provider();
          expect(await _recompute(db, child, provider: provider), 'done');
          expect((provider.searchCalls, provider.foodCalls), (0, 0));
          expect(_state(db, child), (true, 3026.12));
          expect(
            [for (final id in readers) _state(db, id)],
            [
              for (final f in figures) (true, f),
            ],
          );
          expect(_property(db), isEmpty);
          await _asComputed(db, readers);
        },
      );

      test(
        "P2: 0972's Basic Single-Crust Pie Dough left stale, quiche-lorraine's "
        'Recompute job computes it and re-reads its other readers: pumpkin, '
        'pecan and lemon-meringue pie fresh with their figures (on 3a60210: '
        'stale, no figure); quiche itself fresh, its label written by its '
        'own compute alone (never re-read), each sibling re-read once',
        () async {
          final (db, _, path) = _open();
          final [host, quiche, ...others] = await _settled(db, [
            _pieHost,
            _quiche,
            _pumpkin,
            _pecan,
            _lemon,
          ]);
          final section = sectionKeyOf(host, _single);
          expect(db.recipesReadingChildren([section]), [quiche, ...others]);
          final figures = [
            for (final id in [quiche, ...others])
              db.nutritionFor(id)!.caloriesPerServing,
          ];
          expect(figures, [513.36, 491.99, 679.25, 432.8]);
          _interrupt(db, [section]);
          // Stale (the section they read is), figure kept: L41's state.
          expect(
            [for (final id in others) _fresh(db, id)],
            [
              false,
              false,
              false,
            ],
          );
          final provider = _provider();
          _countWrites(path);
          expect(await _recompute(db, quiche, provider: provider), 'done');
          expect((provider.searchCalls, provider.foodCalls), (0, 0));
          expect(_writes(path), {
            section: 1,
            quiche: 1,
            for (final id in others) id: 1,
          });
          expect(_fresh(db, section), isTrue);
          expect(
            [
              for (final id in [quiche, ...others]) _state(db, id),
            ],
            [
              for (final f in figures) (true, f),
            ],
          );
          expect(_property(db), isEmpty);
          await _asComputed(db, others);
        },
      );

      test(
        'P3: 0977 classic-apple-pie stale on its OWN stamp too (both left by '
        'the boot reset): the Recompute of 0973 cannot make it read fresh — '
        'it keeps no figure; 0978 / 0979 fresh with theirs',
        () async {
          final (db, _, _) = _open();
          final [child, apple, ...others] = await _settled(db, [
            _dough,
            _apple,
            _deepDish,
            _blueberry,
          ]);
          final figures = [
            for (final id in others) db.nutritionFor(id)!.caloriesPerServing,
          ];
          _interrupt(db, [child, apple]);
          expect(await _recompute(db, child), 'done');
          expect(_state(db, child).$1, isTrue);
          expect(_state(db, apple), (false, null));
          expect(
            [for (final id in others) _state(db, id)],
            [
              for (final f in figures) (true, f),
            ],
          );
          expect(_property(db), isEmpty);
        },
      );

      test(
        "P4: 0973's sugar line edited (1 → 2 tablespoons) and its Recompute: "
        'the readers hold the NEW figures, fresh — each what its own compute '
        'writes — not the old ones under a fresh stamp',
        () async {
          final (db, config, _) = _open();
          final [child, ...readers] = await _settled(db, [
            _dough,
            _apple,
            _deepDish,
            _blueberry,
          ]);
          final old = [
            for (final id in readers) db.nutritionFor(id)!.caloriesPerServing,
          ];
          final dough = _recipe(db, child);
          updateRecipe(db, config, child, {
            'ingredients': [
              for (final group in dough.ingredients)
                group
                    .copyWith(
                      items: [
                        for (final line in group.items)
                          line.raw == '1 tablespoon sugar'
                              ? line.copyWith(
                                  raw: '2 tablespoons sugar',
                                  amounts: [
                                    for (final (i, a) in line.amounts.indexed)
                                      i == 0 ? a.copyWith(quantity: '2') : a,
                                  ],
                                )
                              : line,
                      ],
                    )
                    .toMap(),
            ],
          });
          expect(_state(db, child), (false, null));
          // RE-PIN (v142, 2026-12-11, lane D2 — KNOWN-GAPS v132): the
          // readers read stale at once, the save's card sync clearing their
          // figures — was: fresh with the OLD figures (`(true, f)`).
          expect(
            [for (final id in readers) _state(db, id)],
            [
              for (final _ in old) (false, null),
            ],
          );
          expect(await _recompute(db, child), 'done');
          expect(
            [for (final id in readers) _state(db, id)],
            [
              (true, 562.18),
              (true, 599.19),
              (true, 565.4),
            ],
          );
          expect(old, [556.21, 593.23, 559.43]);
          expect(_property(db), isEmpty);
          await _asComputed(db, readers);
        },
      );

      test(
        "neighbour: quiche-lorraine's Recompute with its section FRESH "
        'computes no section and re-reads no sibling: pumpkin, pecan and '
        "lemon-meringue pie's rows and labels unmoved, every column (their "
        'timestamps too); the host 0972 unmoved',
        () async {
          final (db, _, path) = _open();
          final [host, quiche, ...others] = await _settled(db, [
            _pieHost,
            _quiche,
            _pumpkin,
            _pecan,
            _lemon,
          ]);
          final before = _dump(path, [host, ...others]);
          _interrupt(db, [quiche]);
          expect(await _recompute(db, quiche), 'done');
          expect(_state(db, quiche).$1, isTrue);
          expect(_dump(path, [host, ...others]), before);
        },
      );
    },
    skip: skipIfNoCorpus,
  );
}
