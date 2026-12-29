// Matcher v142, lane D (2026-12-11) — no stored row of the library moves.
//
// D1 (KNOWN-GAPS v138 / v134): an un-skip that leaves a person's food on an
// `auto` row with NO grams (a pick of a food that cannot weigh the line, a
// line-local salt-and-pepper pick) runs the recipe's compute in the PUT, so
// the un-skip IS the compute's row (docs/API.md: "the row is what a compute
// writes"). Neighbours: a typed-grams row's skip + un-skip, and a decided
// pick that weighs its line, run no compute; an engine row's runs it too
// since 2026-12-29 (a row skipped on the app's food: `applyMatchOverride`).
//
// D2 (KNOWN-GAPS v132): a recipe reading a LIBRARY sub-recipe whole reads
// that child's stamp as it reads a section's ([staleSectionsReadBy]), so a
// save of the child stales its readers at once (the save's card sync clears
// their figures); a reader's own Recompute (the per-recipe job) computes the
// stale child first and re-reads its siblings (`bulk_job.dart` `_runOne`).
//
// Real corpus recipes over the recorded FDC answers (FixtureProvider) —
// their figures are the fixtures' (crispy-thai-eggplant-salad 682.75 kcal a
// serving here, 682.61 on the library; beef-burgundy's pick 2346408 and
// sweet-cherry-pie are not recorded: measured on a library copy).
// SYNTHESIZED, stated: 0973's "1 tablespoon sugar" edited to "2 tablespoons"
// (the edit nutrition_v138_b_test.dart and v135_s make) — a person's edit no
// corpus text is.
import 'dart:io';

import 'package:logging/logging.dart';
import 'package:salt_server/src/config.dart';
import 'package:salt_server/src/db/salt_database.dart';
import 'package:salt_server/src/handlers/nutrition_handlers.dart';
import 'package:salt_server/src/nutrition/bulk_job.dart';
import 'package:salt_server/src/nutrition/engine.dart';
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
const String _single =
    '0975-foolproof-all-butter-dough-for-single-crust-pie.yaml';
const String _peach = '1006-peach-tarte-tatin.yaml';
const String _crispy = '0053-crispy-thai-eggplant-salad.yaml';
const String _almond =
    '0042-almond-crusted-chicken-with-wilted-spinach-salad.yaml';
const String _broccoli = '0022-broccoli-cheese-soup.yaml';
const String _brussels =
    '0050-brussels-sprout-salad-with-warm-mustard-vinaigrette.yaml';
const String _roastChicken = '0074-roast-chicken-with-warm-bread-salad.yaml';

/// A fresh database on a temp dir, its config and its file path.
(SaltDatabase, ServerConfig, String) _open() {
  final dir = Directory.systemTemp.createTempSync('salt-v142d-');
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

/// [files] stored and swept twice in [bulkScopeIds]' order (children
/// first; a first sweep of a child and its readers is not always their
/// fixpoint — nutrition_v135_s_test.dart); their ids.
Future<List<String>> _settled(SaltDatabase db, List<String> files) async {
  final ids = <String>[];
  for (final file in files) {
    final r = loadCorpusRecipe(file);
    db.upsertRecipe(r, sourceSlug: 'src', contentHash: contentHashOf(r));
    ids.add(r.id);
  }
  for (var i = 0; i < 2; i++) {
    for (final id in bulkScopeIds(db, BulkScope.all)) {
      expect(
        await matchAndCompute(db, _provider(), _recipe(db, id)),
        isNull,
      );
    }
  }
  return ids;
}

Recipe _recipe(SaltDatabase db, String id) => nutritionRecipeOf(db, id)!.recipe;

bool _fresh(SaltDatabase db, String id) =>
    nutritionIsFresh(db, _recipe(db, id));

/// (fresh, the card's figure) of [id].
(bool, double?) _state(SaltDatabase db, String id) =>
    (_fresh(db, id), db.nutritionFor(id)!.caloriesPerServing);

/// A person's Recompute of [id]: the per-recipe job, run to its end; its
/// status.
Future<String> _recompute(
  SaltDatabase db,
  String id,
  FixtureProvider provider,
) async {
  final job = startRecipeComputeJob(db, provider, _recipe(db, id));
  while (recipeComputeJobId(id) != null) {
    await Future<void>.delayed(const Duration(milliseconds: 5));
  }
  return db.nutritionJob(job)!['status']! as String;
}

/// From now on, every write of a label's totals in [path] counted (a
/// trigger on `computed_at`, set by each write of totals): [_writes].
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

/// How many label writes [_countWrites] counted for [id].
int _writes(String path, String id) {
  final raw = sq.sqlite3.open(path, mode: sq.OpenMode.readOnly);
  try {
    return raw.select(
          'SELECT count(*) AS n FROM label_writes WHERE recipe_id = ?',
          [id],
        ).first['n']
        as int;
  } finally {
    raw.dispose();
  }
}

/// The stored row at [position] of [id]: (status, record, grams to the
/// hundredth, gram source, hold).
_Row _row(
  SaltDatabase db,
  String id,
  int position,
) {
  final r = db
      .ingredientMatchesFor(id)
      .firstWhere(
        (r) => r.position == position,
      );
  return (
    r.status,
    r.fdcId,
    r.grams == null ? null : (r.grams! * 100).round() / 100,
    r.gramSource,
    r.hold,
  );
}

/// The stored label of [id]: (status, kcal a serving, the panel).
(String, double?, String) _label(SaltDatabase db, String id) {
  final n = db.nutritionFor(id)!;
  return (n.status, n.caloriesPerServing, n.nutrientsJson);
}

/// A stored row as [_row] reads it.
typedef _Row = (String, int?, double?, String?, String?);

/// A row and its recipe's label ([_label]).
typedef _Both = (_Row, (String, double?, String));

/// What a walk's last step (the un-skip) left, read against the start and
/// against one more compute ([_walk]).
typedef _Walk = ({
  _Both start,
  _Both? afterPick,
  _Both unskipped,
  _Both computed,
  bool freshAtUnskip,
  int unskipWrites,
  int unskipCalls,
});

/// [acts] through the real PUT on [file]|[position] (computed first); the
/// last act's label writes and provider calls counted.
Future<_Walk> _walk(
  String file,
  int position,
  List<Map<String, Object?>> acts,
) async {
  final (db, _, path) = _open();
  final [id] = await _settled(db, [file]);
  final raw = nutritionLines(_recipe(db, id))[position].raw;
  _Both both() => (_row(db, id, position), _label(db, id));
  final start = both();
  final provider = _provider();
  _Both? afterPick;
  for (final act in acts.take(acts.length - 1)) {
    await applyMatchOverride(db, provider, _recipe(db, id), position, {
      'raw': raw,
      ...act,
    });
    afterPick ??= both();
  }
  _countWrites(path);
  final calls = provider.searchCalls + provider.foodCalls;
  await applyMatchOverride(db, provider, _recipe(db, id), position, {
    'raw': raw,
    ...acts.last,
  });
  final unskipCalls = provider.searchCalls + provider.foodCalls - calls;
  final unskipWrites = _writes(path, id);
  final unskipped = both();
  final freshAtUnskip = _fresh(db, id);
  expect(await matchAndCompute(db, _provider(), _recipe(db, id)), isNull);
  return (
    start: start,
    afterPick: afterPick,
    unskipped: unskipped,
    computed: both(),
    freshAtUnskip: freshAtUnskip,
    unskipWrites: unskipWrites,
    unskipCalls: unskipCalls,
  );
}

const _skip = {'skipped': true};
const _unskip = {'skipped': false};

void main() {
  group('D1: an un-skip leaving a picked food with no grams runs the '
      "recipe's compute", () {
    // (file, position, the pick, the start row, the start kcal a serving)
    for (final (file, position, pick, row, kcal) in [
      (_crispy, 7, 333281, ('auto', 170457, 149.0, 'portion', null), 682.75),
      (_almond, 6, 746771, ('auto', 169103, 1.28, 'discarded', null), 527.52),
      (_broccoli, 6, 170931, ('auto', 173468, 6.01, 'density', null), 189.95),
      (_brussels, 3, 170931, ('auto', 173468, 1.5, 'density', null), 270.16),
    ]) {
      test('$file|$position: pick $pick (no grams: the label partial), skip, '
          "un-skip — the row and label are the compute's at once (on "
          'a27b4c5: `auto` on $pick with no grams, partial, until the next '
          'compute); no request', () async {
        final w = await _walk(file, position, [
          {'fdc_id': pick},
          _skip,
          _unskip,
        ]);
        final (startRow, (_, startKcal, _)) = w.start;
        expect(startRow, row);
        expect(startKcal, kcal);
        final (pickRow, (pickStatus, _, _)) = w.afterPick!;
        expect((pickRow.$2, pickRow.$3, pickStatus), (pick, null, 'partial'));
        expect(w.unskipped, w.start);
        expect(w.unskipped, w.computed);
        expect(w.freshAtUnskip, isTrue);
        expect(w.unskipCalls, 0);
      });
    }

    // RE-PIN (2026-12-29): the engine row's un-skip runs the compute too (a
    // row skipped on the app's food: an older matcher may have written it) —
    // two label writes, the PUT's own and the compute's (was 1); no request.
    test(
      'broccoli-cheese-soup|6, the engine row (173468 6.01 g, confidence 1), '
      'skip then un-skip: the row back, two label writes, no request',
      () async {
        final w = await _walk(_broccoli, 6, [_skip, _unskip]);
        expect(w.unskipped, w.start);
        expect(w.unskipped, w.computed);
        expect(w.unskipWrites, 2);
        expect(w.unskipCalls, 0);
      },
    );

    // The neighbours: no compute in the PUT (one label write: its own).

    test('neighbour: crispy-thai-eggplant-salad|7 typed 20 g, skip, un-skip: '
        '`overridden` 20 g kept, one label write', () async {
      final w = await _walk(_crispy, 7, [
        {'grams': 20},
        _skip,
        _unskip,
      ]);
      final (row, _) = w.unskipped;
      expect(row, ('overridden', 170457, 20.0, 'override', null));
      expect(w.unskipped, w.computed);
      expect(w.unskipWrites, 1);
    });

    test('neighbour: roast-chicken-with-warm-bread-salad|0 pick 171052 (a '
        'decided food that weighs the line), skip, un-skip: 171052 788 g '
        'kept, one label write', () async {
      final w = await _walk(_roastChicken, 0, [
        {'fdc_id': 171052},
        _skip,
        _unskip,
      ]);
      final (row, _) = w.unskipped;
      expect((row.$1, row.$2, row.$3), ('auto', 171052, 788.0));
      expect(w.unskipped, w.computed);
      expect(w.unskipWrites, 1);
    });

    // The owner gate (2026-12-12; the lane verifier's LOW 2). SYNTHESIZED,
    // stated: an FDC outage, and a person's edit of a line to a text never
    // searched — a failure and an edit no corpus text is.
    test('crispy-thai-eggplant-salad with |11 saved as "½ cup fresh dill" '
        '(never searched, not recomputed) and FDC down: pick '
        "333281 on |7, skip, un-skip — the un-skip's compute stops at its "
        'first ask, the PUT still answers (the un-skip is written) and the '
        'label reads stale (without the catch: the PUT throws after the '
        'write, a 422 for a saved un-skip)', () async {
      final (db, config, _) = _open();
      final [id] = await _settled(db, [_crispy]);
      updateRecipe(db, config, id, {
        'ingredients': [
          for (final group in _recipe(db, id).ingredients)
            group
                .copyWith(
                  items: [
                    for (final line in group.items)
                      if (line.raw == '½ cup fresh cilantro leaves')
                        line.copyWith(
                          raw: '½ cup fresh dill',
                          item: 'fresh dill',
                        )
                      else
                        line,
                  ],
                )
                .toMap(),
        ],
      });
      final lines = nutritionLines(_recipe(db, id));
      expect(lines[11].raw, '½ cup fresh dill');
      final raw = lines[7].raw;
      final down = _provider()..failWith = 'FDC down';
      for (final act in [
        {'fdc_id': 333281},
        _skip,
      ]) {
        await applyMatchOverride(db, down, _recipe(db, id), 7, {
          'raw': raw,
          ...act,
        });
      }
      expect(_row(db, id, 7).$1, 'skipped');
      expect(
        db.nutritionFor(id)!.ingredientsHash,
        isNot(startsWith(SaltDatabase.interruptedStamp)),
      );
      final asked = down.searchCalls;
      await applyMatchOverride(db, down, _recipe(db, id), 7, {
        'raw': raw,
        ..._unskip,
      });
      expect(down.searchCalls - asked, 1, reason: 'the compute asked once');
      expect(_row(db, id, 7), ('auto', 170457, 149.0, 'portion', null));
      // Stale by the stopped compute's own release — its `interrupted` mark
      // (the label read stale already, by this test's edit of |11).
      expect(_fresh(db, id), isFalse);
      expect(
        db.nutritionFor(id)!.ingredientsHash,
        startsWith(SaltDatabase.interruptedStamp),
      );
    });
  }, skip: skipIfNoCorpus);

  group('D2: a recipe reading a library sub-recipe reads stale when the '
      'sub-recipe changes', () {
    test("0973's sugar line saved as 2 tablespoons: 0977 / 0978 / 0979 read "
        'stale with no figure at once (on a27b4c5: fresh with 556.21 / '
        "593.23 / 559.43); 0977's Recompute computes the dough first and "
        're-reads the other two: 562.18 / 599.19 / 565.4, fresh, each what '
        'its own compute writes; no request', () async {
      final (db, config, path) = _open();
      final [child, ...readers] = await _settled(db, [
        _dough,
        _apple,
        _deepDish,
        _blueberry,
      ]);
      expect(db.recipesReadingChildren([child]), readers);
      expect(
        [for (final id in readers) _state(db, id)],
        [
          (true, 556.21),
          (true, 593.23),
          (true, 559.43),
        ],
      );
      _saveSugar(db, config, child);
      expect(_state(db, child), (false, null));
      expect(
        [for (final id in readers) _state(db, id)],
        [
          (false, null),
          (false, null),
          (false, null),
        ],
      );
      final provider = _provider();
      _countWrites(path);
      expect(await _recompute(db, readers.first, provider), 'done');
      expect((provider.searchCalls, provider.foodCalls), (0, 0));
      expect(_writes(path, child), 1, reason: 'the dough computed first');
      expect(_fresh(db, child), isTrue);
      expect(
        [for (final id in readers) _state(db, id)],
        [
          (true, 562.18),
          (true, 599.19),
          (true, 565.4),
        ],
      );
      for (final id in readers) {
        final figure = db.nutritionFor(id)!.caloriesPerServing;
        expect(await matchAndCompute(db, _provider(), _recipe(db, id)), isNull);
        expect(db.nutritionFor(id)!.caloriesPerServing, figure, reason: id);
      }
    });

    test(
      'neighbour: peach-tarte-tatin reads 0975, which did not change: '
      "after 0973's save it stays fresh with its figure, and so does 0975",
      () async {
        final (db, config, _) = _open();
        final [child, apple, single, peach] = await _settled(db, [
          _dough,
          _apple,
          _single,
          _peach,
        ]);
        expect(db.recipesReadingChildren([single]), [peach]);
        final before = [_state(db, single), _state(db, peach)];
        expect(before.map((s) => s.$1), [true, true]);
        expect(before.map((s) => s.$2), everyElement(isNotNull));
        _saveSugar(db, config, child);
        expect(_state(db, apple), (false, null));
        expect([_state(db, single), _state(db, peach)], before);
      },
    );

    test("neighbour: 0977's Recompute with 0973 FRESH computes no dough and "
        're-reads no sibling (0973 and 0978 written 0 times)', () async {
      final (db, _, path) = _open();
      final [child, apple, deepDish] = await _settled(db, [
        _dough,
        _apple,
        _deepDish,
      ]);
      _countWrites(path);
      expect(await _recompute(db, apple, _provider()), 'done');
      expect((_writes(path, child), _writes(path, deepDish)), (0, 0));
      expect(_fresh(db, apple), isTrue);
    });
  }, skip: skipIfNoCorpus);
}

/// 0973's "1 tablespoon sugar" saved as "2 tablespoons sugar" through the
/// editor's save (`updateRecipe`) — SYNTHESIZED, stated (file header).
void _saveSugar(SaltDatabase db, ServerConfig config, String id) {
  final dough = _recipe(db, id);
  updateRecipe(db, config, id, {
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
  expect(
    nutritionLines(_recipe(db, id)).map((l) => l.raw),
    contains('2 tablespoons sugar'),
  );
}
