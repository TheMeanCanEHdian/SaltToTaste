// Matcher v138 lane P (2026-12-09, the orchestrator's ruling under the
// owner's standing matcher authorization; docs/KNOWN-GAPS.md L01): a
// person's PICK with no grams typed on a line the coat / frying-oil /
// kept-solids plan weighs keeps the plan, as a Confirm does — variant B:
// (a) [derivedFor] reads the plan entry for a pick unless the entry is
// HELD; (b) `_m52Weighs` admits a pick (no grams typed); (c) the plan loop
// in [recomputeTotals] gives a pick the coat's hold as an engine row (U22).
// And (d), the lane's own measurement: a picked plan row the plan no longer
// covers (its fried food skipped) is re-read by `_unplannedOf` as
// [derivedFor] derives it — without it the PUT and a recompute kept 0316's
// picked oil at 111.60 g while the GET and a full compute read 0 g.
// Before, a pick threw the plan away for its line: 0255 Fish and Chips'
// "3 quarts plus ¼ cup peanut oil or canola oil" picked went 242.53 → 0 g,
// the label 1,011.24 → 475.25 kcal a serving, still `complete`.
//
// Real corpus recipes — 0114 Breaded Chicken Cutlets, 0235 Maple-Glazed
// Pork Tenderloin, 0255 Fish and Chips, 0316 Classic French Fries, 0464
// Steak Frites, 1105 Yeasted Doughnuts — and recorded FDC answers
// (FixtureProvider), never the network. The picks are recorded records
// (172336 canola, 171287 egg, 172370 soybean oil, 2710180 vegetable oil
// NFS, 173410 salted butter); the triage's 171410 (peanut oil) and 1750348
// are not recorded, so 0255 and 0316 are picked to recorded oils. Every
// path after the PUT — the matches GET, a recompute, a full compute — runs
// on a provider that refuses every request (synthesized, the stated
// negative path: FDC answers nothing), and asks it nothing.
// ignore_for_file: lines_longer_than_80_chars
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

const _source = 'atk-tv-2023';

/// FDC answering nothing: every request counted and refused.
class _Refuse implements NutritionProvider {
  int calls = 0;

  @override
  Future<List<FdcCandidate>> search(String query) async {
    calls += 1;
    throw const NutritionProviderException('refused');
  }

  @override
  Future<FdcFood?> food(int fdcId) async {
    calls += 1;
    throw const NutritionProviderException('refused');
  }
}

SaltDatabase _db() {
  final dir = Directory.systemTemp.createTempSync('salt-v138p-');
  final db = SaltDatabase.open(
    ServerConfig(
      dataDir: dir.path,
      logLevel: Level.WARNING,
      trustProxy: false,
    ).dbPath,
  )..upsertSource(slug: _source, name: 'ATK', type: 'epub');
  addTearDown(() {
    db.dispose();
    dir.deleteSync(recursive: true);
  });
  return db;
}

/// [file] stored and computed (its section children first); its id.
Future<String> _computed(SaltDatabase db, String file) async {
  final fdc = FixtureProvider(pending: {...pendingSearches});
  final r = loadCorpusRecipe(file);
  db.upsertRecipe(r, sourceSlug: _source, contentHash: contentHashOf(r));
  final stored = db.recipeByIdOrSlug(r.id)!.recipe;
  for (final key in sectionChildKeysOf(db, stored, ResolverMemo(db))) {
    expect(
      await matchAndCompute(db, fdc, nutritionRecipeOf(db, key)!.recipe),
      isNull,
    );
  }
  expect(await matchAndCompute(db, fdc, stored), isNull);
  return r.id;
}

String _sig(IngredientMatchRow r) =>
    '${r.position} ${r.status}|${r.fdcId}|${r.grams?.toStringAsFixed(2)}|${r.gramSource}|${r.hold}';

String _row(SaltDatabase db, String id, int p) =>
    _sig(db.ingredientMatchesFor(id).singleWhere((m) => m.position == p));

String _kcal(SaltDatabase db, String id) {
  final n = db.nutritionFor(id)!;
  return '${n.caloriesPerServing?.toStringAsFixed(2)} ${n.status}';
}

/// Every row and the label: what PUT == recompute == compute compares.
String _state(SaltDatabase db, String id) => [
  for (final r in db.ingredientMatchesFor(id)) _sig(r),
  _kcal(db, id),
].join('\n');

/// A PUT on [p] of the stored [id] with [body] (its line's raw added): a
/// pick whose record no cache holds yet is fetched from the recorded
/// answers (the editor's detail fetch), every other write on [refuse].
Future<void> _put(
  SaltDatabase db,
  _Refuse refuse,
  String id,
  int p,
  Map<String, Object?> body,
) async {
  final recipe = nutritionRecipeOf(db, id)!.recipe;
  final pick = body['fdc_id'];
  final NutritionProvider provider =
      pick is int && db.fdcFoodCacheGet(pick) == null
      ? FixtureProvider(pending: {...pendingSearches})
      : refuse;
  await applyMatchOverride(db, provider, recipe, p, {
    'raw': nutritionLines(recipe)[p].raw,
    ...body,
  });
}

/// After a write: the stored rows == the matches GET == a recompute == a
/// full compute, none asking FDC anything; the stored state returned.
Future<String> _settled(SaltDatabase db, _Refuse refuse, String id) async {
  final put = _state(db, id);
  final body = await matchesBody(db, refuse, nutritionRecipeOf(db, id)!.recipe);
  expect(
    [
      for (final it in (body['items']! as List).cast<Map<String, Object?>>())
        if (it['match'] case final Map<String, Object?> m)
          '${it['position']} ${(m['grams'] as num?)?.toStringAsFixed(2)} ${m['gram_source']} ${m['hold']}',
    ],
    [
      for (final r in db.ingredientMatchesFor(id))
        '${r.position} ${r.grams?.toStringAsFixed(2)} ${r.gramSource} ${r.hold}',
    ],
    reason: 'GET == stored ($id)',
  );
  expect(recomputeTotals(db, nutritionRecipeOf(db, id)!.recipe), isTrue);
  expect(_state(db, id), put, reason: 'PUT == recompute ($id)');
  expect(
    await matchAndCompute(db, refuse, nutritionRecipeOf(db, id)!.recipe),
    isNull,
  );
  expect(_state(db, id), put, reason: 'PUT == compute ($id)');
  expect(refuse.calls, 0, reason: 'no FDC request ($id)');
  return put;
}

void main() {
  group('Matcher v138 lane P (L01)', skip: skipIfNoCorpus, () {
    // P1: (file, line, the engine's row, the record picked, the picked row
    // and label at the tip; base before v138 in the comment).
    for (final (file, p, engine, pick, row, kcal) in const [
      // The line's own record in the recorded answers (the API's pick; the
      // editor offers only another): base 0.00 g, 475.25 kcal.
      (
        '0255-fish-and-chips.yaml',
        1,
        '1 auto|172336|242.53|discarded|null',
        172336,
        '1 overridden|172336|242.53|discarded|null',
        // RE-PIN (since v144, 2026-12-16, lane A, the owner's ruling "Same
        // share"): the batter's black pepper counts at the batter's share .4720
        // (this test's compute): was 1011.24.
        '1011.14 complete',
      ),
      (
        '0255-fish-and-chips.yaml',
        1,
        '1 auto|172336|242.53|discarded|null',
        2710180,
        '1 overridden|2710180|242.53|discarded|null',
        // RE-PIN (since v144, 2026-12-16, lane A, the owner's ruling "Same
        // share"): the batter's black pepper counts at the batter's share .4720
        // (this test's compute): was 1020.94.
        '1020.84 complete',
      ),
      // base 0.00 g, 301.71 kcal (and the bacon fat |2 51.60 g).
      (
        '0316-classic-french-fries.yaml',
        1,
        '1 auto|2710187|111.60|discarded|null',
        172336,
        '1 overridden|172336|111.60|discarded|null',
        '440.06 complete',
      ),
      // base 0.00 g, 926.61 kcal.
      (
        '0464-steak-frites.yaml',
        9,
        '9 auto|2710187|141.86|discarded|null',
        172336,
        '9 overridden|172336|141.86|discarded|null',
        '1240.12 complete',
      ),
      // The egg dip: base 100.00 g `piece` (two whole eggs), 381.35 kcal.
      (
        '0114-breaded-chicken-cutlets.yaml',
        4,
        // RE-PIN (v146, 2026-12-16, the owner's ruling "Same as the eggs"): the
        // oil beaten in shares the dip: was 41.92 (and 360.59 picked).
        '4 auto|748967|36.77|discarded|null',
        171287,
        '4 overridden|171287|36.77|discarded|null',
        '338.83 complete',
      ),
      // The frying oil: base 13.60 g, 265.94 kcal.
      (
        '0114-breaded-chicken-cutlets.yaml',
        5,
        // RE-PIN (v146, 2026-12-16): its tablespoon at the dip's share: was
        // 55.66 (picked: 55.27, 358.02).
        '5 auto|2710180|46.81|discarded|null',
        172336,
        '5 overridden|172336|46.68|discarded|null',
        '337.18 complete',
      ),
    ]) {
      test('P1: $file |$p picked to $pick, no grams typed, keeps the '
          "plan's share — $row, $kcal kcal a serving — on the PUT, the GET, "
          'a recompute and a full compute', () async {
        final db = _db();
        final refuse = _Refuse();
        final id = await _computed(db, file);
        expect(_row(db, id, p), engine);
        await _put(db, refuse, id, p, {'fdc_id': pick});
        final state = await _settled(db, refuse, id);
        expect((_row(db, id, p), state.split('\n').last), (row, kcal));
      });
    }

    test(
      "P2: 0114's egg |4 picked FIRST, then the cutlets |0 skipped, then "
      'un-skipped — and the cutlets skipped first — the egg at the '
      "dip's share throughout (since v148 the skipped cutlets size the coat "
      'as the row they were), every path equal (the order that broke the '
      'narrower variant: GET != stored)',
      () async {
        for (final skipFirst in [false, true]) {
          final db = _db();
          final refuse = _Refuse();
          final id = await _computed(db, '0114-breaded-chicken-cutlets.yaml');
          if (!skipFirst) {
            await _put(db, refuse, id, 4, {'fdc_id': 171287});
            await _settled(db, refuse, id);
          }
          await _put(db, refuse, id, 0, {'skipped': true});
          if (skipFirst) {
            await _put(db, refuse, id, 4, {'fdc_id': 171287});
          }
          expect(
            (
              _row(db, id, 4),
              (await _settled(db, refuse, id)).split('\n').last,
            ),
            // RE-PIN (v148): the skipped cutlets read as the row they were,
            // so the coat keeps its budget; only their energy leaves the
            // label (was the egg held `coating`, 31.50 partial).
            ('4 overridden|171287|36.77|discarded|null', '164.20 complete'),
            reason: 'skipFirst: $skipFirst',
          );
          m52PlanRuns = 0;
          await _put(db, refuse, id, 0, {'skipped': false});
          // The held pick is weighed by the un-skip's first plan — no detour
          // through its engine weight and a second plan (a pick weighed only
          // unheld: 2 plans).
          final plans = m52PlanRuns;
          expect(
            (
              _row(db, id, 4),
              (await _settled(db, refuse, id)).split('\n').last,
              plans,
            ),
            // RE-PIN (v146, 2026-12-16): was 41.92, 360.59.
            // RE-PIN (2026-12-29): 3 plans, the un-skip's one and those of
            // the compute it now runs for a row skipped on the app's food
            // (`applyMatchOverride`; measured; was 1).
            ('4 overridden|171287|36.77|discarded|null', '338.83 complete', 3),
            reason: 'skipFirst: $skipFirst',
          );
        }
      },
    );

    test("P2 (d): 0316's oil |1 picked, then the potatoes |0 skipped — "
        'since v148 the skipped potatoes are still the fried food, so the '
        'picked oil keeps its share, 111.60 g, on every path — then '
        'un-skipped: the same', () async {
      final db = _db();
      final refuse = _Refuse();
      final id = await _computed(db, '0316-classic-french-fries.yaml');
      await _put(db, refuse, id, 1, {'fdc_id': 172336});
      await _settled(db, refuse, id);
      await _put(db, refuse, id, 0, {'skipped': true});
      expect(
        (_row(db, id, 1), (await _settled(db, refuse, id)).split('\n').last),
        // RE-PIN (v148): was 0.00 g poured away, null.
        ('1 overridden|172336|111.60|discarded|null', '254.06 complete'),
      );
      await _put(db, refuse, id, 0, {'skipped': false});
      expect(
        (_row(db, id, 1), (await _settled(db, refuse, id)).split('\n').last),
        ('1 overridden|172336|111.60|discarded|null', '440.06 complete'),
      );
    });

    test("P3 (U22 stands): 0235's sugar |7, a part of the cornstarch coat "
        'the plan HOLDS (no budget), picked on its own record — kept held '
        '`coating` as the engine row is, on every path', () async {
      final db = _db();
      final refuse = _Refuse();
      final id = await _computed(db, '0235-maple-glazed-pork-tenderloin.yaml');
      final before = _row(db, id, 7);
      expect(before, endsWith('|null|null|coating'));
      final fdcId = int.parse(before.split('|')[1]);
      await _put(db, refuse, id, 7, {'fdc_id': fdcId});
      await _settled(db, refuse, id);
      expect(_row(db, id, 7), '7 overridden|$fdcId|null|null|coating');
    });

    test("P4: typed grams on a plan line stand — 0255's oil |1 picked with "
        '50 g typed is 50.00 g `override` on every path', () async {
      final db = _db();
      final refuse = _Refuse();
      final id = await _computed(db, '0255-fish-and-chips.yaml');
      await _put(db, refuse, id, 1, {'fdc_id': 172336, 'grams': 50.0});
      await _settled(db, refuse, id);
      expect(_row(db, id, 1), '1 overridden|172336|50.00|override|null');
    });

    test("P5 (neighbour): a pick on a food row no plan weighs — 0464's "
        'butter |0 picked to 173410 — moves that row alone', () async {
      final db = _db();
      final refuse = _Refuse();
      final id = await _computed(db, '0464-steak-frites.yaml');
      final before = _state(db, id).split('\n');
      await _put(db, refuse, id, 0, {'fdc_id': 173410});
      final after = (await _settled(db, refuse, id)).split('\n');
      expect(
        [
          for (final (i, l) in after.indexed)
            if (l != before[i]) l,
        ],
        // Salted butter's energy is unsalted's (717 kcal a 100 g), so the
        // label line is unchanged too.
        ['0 overridden|173410|56.72|density|null'],
      );
    });

    test("P6 (neighbour): a pick un-plans no row the person did not touch — "
        "1105's oil |7 picked to 172370 keeps the cut dough on its plan (the "
        'flour |0 416.20 g; base 637.86 g `weight`)', () async {
      final db = _db();
      final refuse = _Refuse();
      final id = await _computed(db, '1105-yeasted-doughnuts.yaml');
      await _put(db, refuse, id, 7, {'fdc_id': 172370});
      final state = await _settled(db, refuse, id);
      expect(
        (_row(db, id, 0), _row(db, id, 7), state.split('\n').last),
        (
          '0 auto|789890|416.20|discarded|null',
          '7 overridden|172370|139.50|discarded|null',
          '430.89 complete',
        ),
      );
    });
  });
}
