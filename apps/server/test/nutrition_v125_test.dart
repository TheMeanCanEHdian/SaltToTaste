// Matcher v125 (batch PB2b, prep53 — the panel fill: a same-food record's
// number where a record publishes none; matcherVersion 110 → 111). The
// totals read, per panelFillKeys def a record publishes under NONE of its
// numbers, the number its `panelFills` entry carries (generated from the raw
// FDC details by tool/gen_panel_fills.dart) — own-first per def; saturated
// and trans scaled by own fat ÷ the fill's fat. Real corpus recipes over the
// recorded real FDC answers (FixtureProvider); every pinned recipe is pinned
// on its WHOLE panel by a model written here from its stored rows, the
// records' own values and the TABLE's entry (`panelFills[id]`) — never by
// calling `withPanelFill`. The generator and the shared raw-dir loop
// (`readRawDetails`) are run as subprocesses on a committed mini input
// (test/fixtures/panel_fills/: three real table lines and their verbatim raw
// details).

import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:dart_frog/dart_frog.dart' as frog;
import 'package:logging/logging.dart';
import 'package:salt_server/src/config.dart';
import 'package:salt_server/src/db/salt_database.dart';
import 'package:salt_server/src/middleware/auth.dart';
import 'package:salt_server/src/middleware/error_handler.dart';
import 'package:salt_server/src/middleware/request_context.dart';
import 'package:salt_server/src/nutrition/engine.dart';
import 'package:salt_server/src/nutrition/fdc_provider.dart';
import 'package:salt_server/src/nutrition/grams.dart';
import 'package:salt_server/src/nutrition/nutrients.dart';
import 'package:salt_server/src/nutrition/panel_fills.g.dart';
import 'package:salt_server/src/nutrition/provider.dart';
import 'package:salt_shared/salt_shared.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:test/test.dart';

import '../routes/api/v1/recipes/[id]/nutrition/index.dart' as nutrition_route;
import 'support/corpus.dart';
import 'support/fdc_fixtures.dart';

const _source = 'atk-tv-2023';
const _bisque = '0017-mushroom-bisque.yaml';
const _fluffy =
    '0885-fluffy-yellow-layer-cake-with-milk-chocolate-frosting.yaml';
const _avgolemono =
    '0005-avgolemono-greek-chicken-and-rice-soup-with-egg-and-lemon.yaml';
const _catalan = '0084-catalan-style-beef-stew-with-mushrooms.yaml';
const _pancakes = '0747-100-percent-whole-wheat-pancakes.yaml';
const _apples = '0953-best-baked-apples.yaml';
const _crust = '0977-graham-cracker-crust.yaml';
const _keyLime = '0989-key-lime-pie.yaml';

/// The recipes computed (a child before the parent that routes to it).
const _files = [
  _bisque, _fluffy, _avgolemono, _catalan, _pancakes, _apples, _crust, //
  _keyLime,
];

/// The records these recipes' rows read on the replay (G1's rows_main.tsv)
/// that are foods.json entries, plus the three parts records: seeded as the
/// snapshot holds them, so a line reads the cached detail, never a hit.
const _seed = [
  167587, 167747, 167749, 168434, 168833, 168837, 169103, 169594, 169656, //
  169661, 169994, 170827, 170917, 170922, 170931, 171320, 171329, 172233,
  172804, 173430, 173468, 173470, 173471, 174536, 174924, 175040, 175112,
  746784, 747997, 748236, 748967, 790085, 790646, 1104647, 1750342, 1999627,
  1999628, 1999629, 2346386, 2346393, 2346395, 2346396, 2512381, 2646170,
  2705393, 2708133, 2709202, 2709319, 2709351, 2709719, 2709796, 2710180,
  2710186, 2710689,
];

/// The ten keys, written here (never read from `panelFillKeys`: a mutant of
/// that set must not move the model with the engine).
const _ten = {
  'saturated', 'trans', 'cholesterol', 'sodium', 'fiber', 'sugars', //
  'vitamin_d', 'calcium', 'iron', 'potassium',
};

final Map<String, dynamic> _foods =
    jsonDecode(File('test/fixtures/fdc/foods.json').readAsStringSync())
        as Map<String, dynamic>;
final Map<String, dynamic> _searches =
    jsonDecode(File('test/fixtures/fdc/searches.json').readAsStringSync())
        as Map<String, dynamic>;

Map<String, dynamic> _entry(String id) =>
    (_foods[id]! as Map).cast<String, dynamic>();

/// [id] as `knownFood` reads it from the fixtures: the foods.json detail,
/// else the first searches.json hit (file order) naming it; null if neither.
FdcFood? _fixtureFood(int id) {
  if (_foods['$id'] case final Map<String, dynamic> e) {
    return FdcFood.fromJson(e);
  }
  for (final hits in _searches.values) {
    for (final hit in (hits as List).cast<Map<String, dynamic>>()) {
      if (hit['fdc_id'] == id) {
        return FdcFood(
          fdcId: id,
          description: hit['description'] as String,
          dataType: hit['data_type'] as String,
          nutrientsPer100g: {
            for (final MapEntry(:key, :value)
                in (hit['nutrients'] as Map<String, dynamic>).entries)
              key: (value as num).toDouble(),
          },
          portions: const [],
        );
      }
    }
  }
  return null;
}

SaltDatabase _open(Directory temp, String name) {
  final config = ServerConfig(
    dataDir: '${temp.path}/$name',
    logLevel: Level.WARNING,
    trustProxy: false,
  );
  Directory(config.dataDir).createSync();
  return SaltDatabase.open(config.dbPath)
    ..upsertSource(slug: _source, name: 'ATK', type: 'epub');
}

/// Stores [file] and computes it (its child sections first, the bulk order).
Future<Recipe> _compute(
  SaltDatabase db,
  NutritionProvider provider,
  String file,
) async {
  final host = loadCorpusRecipe(file);
  db.upsertRecipe(host, sourceSlug: _source, contentHash: host.id);
  final stored = db.recipeByIdOrSlug(host.id)!.recipe;
  for (final key in sectionChildKeysOf(db, stored, ResolverMemo(db))) {
    expect(
      await matchAndCompute(db, provider, nutritionRecipeOf(db, key)!.recipe),
      isNull,
    );
  }
  expect(await matchAndCompute(db, provider, stored), isNull, reason: file);
  return db.recipeByIdOrSlug(host.id)!.recipe;
}

Map<String, dynamic> _totals(SaltDatabase db, String recipeId) =>
    jsonDecode(db.nutritionFor(recipeId)!.totalsJson!) as Map<String, dynamic>;

/// The record's first present number of [numbers], or null.
double? _first(Map<String, double> per100, List<String> numbers) {
  for (final n in numbers) {
    if (per100[n] case final v?) return v;
  }
  return null;
}

/// THE MODEL'S per-100 g value of [def] on [record] (A26): its own first
/// present number, a negative read as 0; else the TABLE's entry for the
/// record — × own fat ÷ the entry's fat for saturated / trans when both are
/// present and the entry's fat is above 0.
double? _modelPer100(FdcFood record, NutrientDef def) {
  final own = _first(record.nutrientsPer100g, def.fdcNumbers);
  if (own != null) return own < 0 ? 0 : own;
  final fill = panelFills[record.fdcId];
  if (fill == null) return null;
  final value = _first(fill.numbers, def.fdcNumbers);
  if (value == null) return null;
  final ownFat = _first(record.nutrientsPer100g, const ['204', '298']);
  final fillFat = fill.fat;
  if ((def.key == 'saturated' || def.key == 'trans') &&
      ownFat != null &&
      fillFat != null &&
      fillFat > 0) {
    return value * ownFat / fillFat;
  }
  return value;
}

/// THE WHOLE-PANEL MODEL of [recipeId]'s stored totals, every key but energy
/// (A26): the rows `recomputeTotals` counts, in its order — a routed row by
/// its child's STORED totals × its stored share; a parts row by its parts;
/// any other by its record (`nutrientSiblings` applied) — each def by
/// [_modelPer100]. [except]: row positions left out (a pin's "the others").
/// No braise / dry-heat term: a recipe whose deduction fires is never a
/// whole-panel pin.
Map<String, double> _model(
  SaltDatabase db,
  String recipeId, {
  Set<int> except = const {},
}) {
  final recipe = nutritionRecipeOf(db, recipeId)!.recipe;
  final lines = nutritionLines(recipe);
  final sums = <String, double>{};
  void add(FdcFood record, double grams) {
    for (final def in nutrientDefs.skip(1)) {
      final v = _modelPer100(record, def);
      if (v != null) sums[def.key] = (sums[def.key] ?? 0) + v * grams / 100;
    }
  }

  FdcFood read(int id, IngredientLine line) {
    final own = knownFood(db, id, line: line)!;
    final sibling = nutrientSiblings[id];
    return sibling == null ? own : knownFood(db, sibling)!;
  }

  for (final row in db.ingredientMatchesFor(recipeId)) {
    if (row.position >= lines.length || except.contains(row.position)) {
      continue;
    }
    if (row.status == 'skipped' || recipeChoiceHolds.contains(row.hold)) {
      continue;
    }
    if (row.childRecipeId case final child?) {
      final share = row.childShare;
      if (share == null) continue;
      for (final MapEntry(:key, :value) in _totals(db, child).entries) {
        if (key != 'energy') {
          sums[key] = (sums[key] ?? 0) + (value as num) * share;
        }
      }
      continue;
    }
    final grams = row.grams;
    if (row.fdcId == null || grams == null || grams <= 0) continue;
    if (row.status == 'auto' &&
        (belowConfidenceGate(row.confidence) || row.hold != null)) {
      continue;
    }
    if (noRecordHolds.contains(row.hold)) continue;
    final line = lines[row.position];
    if (row.parts != null && row.gramSource != GramSource.override.name) {
      for (final part in partsOf(row.parts)) {
        add(read(part.fdcId, line), part.grams);
      }
      continue;
    }
    add(read(row.fdcId!, line), grams);
  }
  return sums;
}

/// The stored totals of [recipeId] equal the model on EVERY key but energy,
/// and the key sets are equal.
void _expectWholePanel(SaltDatabase db, String recipeId) {
  final model = _model(db, recipeId);
  final totals = _totals(db, recipeId)..remove('energy');
  expect(totals.keys.toSet(), model.keys.toSet(), reason: recipeId);
  for (final MapEntry(:key, :value) in model.entries) {
    expect(
      totals[key] as num,
      closeTo(value, 1e-9),
      reason: '$recipeId $key',
    );
  }
}

void main() {
  group(
    'THE RULE on whole corpus recipes (own-first per def; the two sites)',
    skip: skipIfNoCorpus,
    () {
      late Directory temp;
      late SaltDatabase db;
      final provider = FixtureProvider(pending: pendingSearches);
      final ids = <String, String>{};

      setUpAll(() async {
        temp = Directory.systemTemp.createTempSync('salt-v125-');
        db = _open(temp, 'rule');
        for (final id in _seed) {
          db.fdcFoodCachePut(id, jsonEncode(_entry('$id')));
        }
        for (final file in _files) {
          ids[file] = (await _compute(db, provider, file)).id;
        }
      });

      tearDownAll(() {
        db.dispose();
        temp.deleteSync(recursive: true);
      });

      IngredientMatchRow rowAt(String file, int position) => db
          .ingredientMatchesFor(ids[file]!)
          .singleWhere((r) => r.position == position);
      Map<String, dynamic> totals(String file) => _totals(db, ids[file]!);
      double others(String file, Set<int> except, String key) =>
          _model(db, ids[file]!, except: except)[key] ?? 0;
      double own(String id, String number) =>
          (_entry(id)['nutrients'] as Map<String, dynamic>)[number] as double;

      test('THE WHOLE PANEL: on all eight recipes every totals key but energy '
          'equals the model (rows × own numbers, else the TABLE entry, '
          'saturated / trans scaled; a routed row by its child × its share) '
          'and the key sets are equal', () {
        for (final file in _files) {
          _expectWholePanel(db, ids[file]!);
        }
      });

      test('THE ONE-RECORD ARM: mushroom-bisque|11 "2 large egg yolks" on '
          '748236 ← 172184 (exact) gains NINE keys — cholesterol 1085, '
          'saturated 9.551 × own fat 28.8 / 26.54, sodium 48, fiber 0, sugars '
          '0.56, vitamin D 5.4, calcium 129, iron 2.73, potassium 109 (per '
          '100 g, raw 172184) — and no trans (172184 publishes no 605)', () {
        final yolk = rowAt(_bisque, 11);
        expect(yolk.fdcId, 748236);
        final g = yolk.grams!;
        expect(g, 34.0);
        expect(own('748236', '204'), 28.8);
        for (final (key, per100) in [
          ('cholesterol', 1085.0),
          ('saturated', 9.551 * 28.8 / 26.54),
          ('sodium', 48.0),
          ('fiber', 0.0),
          ('sugars', 0.56),
          ('vitamin_d', 5.4),
          ('calcium', 129.0),
          ('iron', 2.73),
          ('potassium', 109.0),
          ('trans', 0.0),
        ]) {
          expect(
            totals(_bisque)[key] as num,
            closeTo(others(_bisque, {11}, key) + g * per100 / 100, 1e-9),
            reason: key,
          );
        }
        expect(panelFills[748236]!.numbers.containsKey('605'), isFalse);
      });

      test('THE PARTS ARM: fluffy-yellow-layer-cake…|9 "6 large egg yolks '
          'plus 3 large egg whites" — the yolk part as above and the white '
          '747997 ← 172183: sodium 166, saturated EXACTLY 0 (own fat 0.0), '
          'sugars 0.71, potassium 163, calcium 7, iron 0.08', () {
        final row = rowAt(_fluffy, 9);
        final parts = {for (final p in partsOf(row.parts)) p.fdcId: p.grams};
        expect(parts.keys, [748236, 747997]);
        final y = parts[748236]!;
        final w = parts[747997]!;
        expect(own('747997', '204'), 0.0);
        for (final (key, yolk, white) in [
          ('sodium', 48.0, 166.0),
          ('saturated', 9.551 * 28.8 / 26.54, 0.0),
          ('sugars', 0.56, 0.71),
          ('potassium', 109.0, 163.0),
          ('calcium', 129.0, 7.0),
          ('iron', 2.73, 0.08),
          ('cholesterol', 1085.0, 0.0),
        ]) {
          expect(
            totals(_fluffy)[key] as num,
            closeTo(
              others(_fluffy, {9}, key) + y * yolk / 100 + w * white / 100,
              1e-9,
            ),
            reason: key,
          );
        }
      });

      test('THE TRANS SCALING: avgolemono…|9 "2 large eggs plus 2 large '
          'yolks" — the whole egg 748967 ← 171287 (parent) fills trans 0.038 '
          '× own fat 9.96 / 9.51 (its 204, never its 298 8.65); the yolk '
          'part adds none', () {
        final parts = {
          for (final p in partsOf(rowAt(_avgolemono, 9).parts)) p.fdcId: p,
        };
        expect(parts.keys, [748967, 748236]);
        expect(own('748967', '204'), 9.96);
        expect(own('748967', '298'), 8.65);
        expect(panelFills[748967]!.fat, 9.51);
        expect(panelFills[748967]!.numbers['605'], 0.038);
        final e = parts[748967]!.grams;
        expect(e, 100.0);
        expect(
          totals(_avgolemono)['trans'] as num,
          closeTo(
            others(_avgolemono, {9}, 'trans') + e * (0.038 * 9.96 / 9.51) / 100,
            1e-9,
          ),
        );
      });

      test('OWN-FIRST PER DEF: catalan-style-beef-stew-with-mushrooms|1 onions '
          '790646 ← 170000 read their OWN fiber 1.9, potassium 182 and sugars '
          "(269.3) 5.82 — never the fill's 1.7, 146, 4.24 (269) — and gain "
          'saturated 0.042 × own fat 0.05 / 0.1', () {
        final onion = rowAt(_catalan, 1);
        expect(onion.fdcId, 790646);
        final g = onion.grams!;
        expect(g, 300.0);
        final fill = panelFills[790646]!;
        expect(fill.from, 170000);
        expect(
          [fill.numbers['291'], fill.numbers['306'], fill.numbers['269']],
          [
            1.7,
            146.0,
            4.24,
          ],
        );
        expect(own('790646', '269.3'), 5.82);
        expect(
          (_entry('790646')['nutrients'] as Map).containsKey('269'),
          isFalse,
        );
        for (final (key, per100) in [
          ('fiber', 1.9),
          ('potassium', 182.0),
          ('sugars', 5.82),
          ('saturated', 0.042 * 0.05 / 0.1),
        ]) {
          expect(
            totals(_catalan)[key] as num,
            closeTo(others(_catalan, {1}, key) + g * per100 / 100, 1e-9),
            reason: key,
          );
        }
      });

      test('GARLIC: catalan…|15 "2 garlic cloves" on 1104647 ← 169230 (exact) '
          'owns fiber; the fill writes sodium 17, sugars 1, calcium 181, '
          'iron 1.7, potassium 401 past it', () {
        final garlic = rowAt(_catalan, 15);
        expect(garlic.fdcId, 1104647);
        final g = garlic.grams!;
        expect(g, 6.0);
        for (final (key, per100) in [
          ('sodium', 17.0),
          ('sugars', 1.0),
          ('calcium', 181.0),
          ('iron', 1.7),
          ('potassium', 401.0),
        ]) {
          expect(
            totals(_catalan)[key] as num,
            closeTo(others(_catalan, {15}, key) + g * per100 / 100, 1e-9),
            reason: key,
          );
        }
      });

      test('THE FAT-0 GUARD: 100-percent-whole-wheat-pancakes|1 granulated '
          'sugar 746784 ← 169655 (fill fat 0.0): saturated gains EXACTLY 0 '
          'and is a finite number', () {
        final sugar = rowAt(_pancakes, 1);
        expect(sugar.fdcId, 746784);
        expect(panelFills[746784]!.fat, 0.0);
        expect(panelFills[746784]!.numbers['606'], 0.0);
        final sat = totals(_pancakes)['saturated'] as num;
        expect(sat.isFinite, isTrue);
        expect(sat, closeTo(others(_pancakes, {1}, 'saturated'), 1e-9));
      });

      test('A NON-ZERO FIBER FILL: best-baked-apples|5 old-fashioned oats '
          '2346396 ← 173904 adds fiber 10.1 / 100 g', () {
        final oats = rowAt(_apples, 5);
        expect(oats.fdcId, 2346396);
        expect(panelFills[2346396]!.numbers['291'], 10.1);
        expect(
          totals(_apples)['fiber'] as num,
          closeTo(
            others(_apples, {5}, 'fiber') + oats.grams! * 10.1 / 100,
            1e-9,
          ),
        );
      });

      test('THE ROUTED RESTATEMENT: key-lime-pie|3 routes to '
          'graham-cracker-crust, whose trans a fill FIRST creates (the butter '
          '173430 ← 173410); the parent restates it × the stored share', () {
        final routed = rowAt(_keyLime, 3);
        expect(routed.childRecipeId, ids[_crust]);
        final crust = totals(_crust);
        expect(crust.containsKey('trans'), isTrue);
        expect(crust['trans'] as num, greaterThan(0));
        expect(
          totals(_keyLime)['trans'] as num,
          closeTo(
            others(_keyLime, {3}, 'trans') +
                (crust['trans'] as num) * routed.childShare!,
            1e-9,
          ),
        );
      });

      Future<Map<String, dynamic>> get(String file) async {
        final id = ids[file]!;
        final adminId =
            db.userByUsername('admin')?.id ??
            db.createUser(
              username: 'admin',
              passwordHash: 'unused',
              role: 'admin',
            );
        final pipeline =
            ((frog.RequestContext context) =>
                    nutrition_route.onRequest(context, id))
                .use(
                  frog.provider<AuthUser?>(
                    (_) => AuthUser(
                      id: adminId,
                      username: 'admin',
                      role: 'admin',
                      mustChangePassword: false,
                      scope: 'full',
                      via: 'session',
                    ),
                  ),
                )
                .use(frog.provider<SaltDatabase>((_) => db))
                .use(errorHandler())
                .use(requestIdProvider());
        final server = await frog.serve(
          pipeline,
          InternetAddress.loopbackIPv4,
          0,
        );
        final client = HttpClient();
        try {
          final request = await client.open(
            'GET',
            '127.0.0.1',
            server.port,
            '/',
          );
          final response = await request.close();
          expect(response.statusCode, 200);
          return jsonDecode(await utf8.decoder.bind(response).join())
              as Map<String, dynamic>;
        } finally {
          client.close();
          await server.close(force: true);
        }
      }

      test('A2 — THE ACT THROUGH THE ROUTE: mushroom-bisque’s GET prints the '
          'filled cholesterol per serving (total ÷ basis, 2 dp) and its '
          'dv_percent (÷ 300 mg, a whole number since Run 095 U6 — was 1 dp); '
          "graham-cracker-crust's GET prints the "
          'trans line a fill first creates (OQ4: show the line)', () async {
        final basis = db.nutritionFor(ids[_bisque]!)!.servingBasis ?? 1;
        final total = totals(_bisque)['cholesterol'] as num;
        final cholesterol =
            ((await get(_bisque))['per_serving']
                    as Map<String, dynamic>)['cholesterol']
                as Map;
        expect(
          cholesterol['amount'] as num,
          closeTo(total / basis, 0.005 + 1e-9),
        );
        // RE-PIN (Matcher v134, Run 095 U6): the whole number nearest
        // (was: within 0.05, 1 dp) — 31 for 30.539….
        expect(
          cholesterol['dv_percent'],
          (total / basis / 300 * 100).round().toDouble(),
        );
        final crust =
            (await get(_crust))['per_serving'] as Map<String, dynamic>;
        expect(crust.containsKey('trans'), isTrue);
        expect((crust['trans'] as Map)['amount'] as num, greaterThan(0));
      });
    },
  );

  group('withPanelFill — the unit (fixture records)', () {
    test('null in → null out; a record with no entry is returned as is', () {
      expect(withPanelFill(null), isNull);
      final salt = FdcFood.fromJson(_entry('173468'));
      expect(panelFills.containsKey(173468), isFalse);
      expect(withPanelFill(salt), same(salt));
    });

    test("the yolk 748236: the result keeps the own's id, description, type "
        'and portions and every own number; it gains exactly the nine '
        'numbers its entry carries (saturated scaled by 28.8 / 26.54)', () {
      final yolk = FdcFood.fromJson(_entry('748236'));
      final filled = withPanelFill(yolk)!;
      expect(filled.fdcId, yolk.fdcId);
      expect(filled.description, yolk.description);
      expect(filled.dataType, yolk.dataType);
      expect(filled.portions, same(yolk.portions));
      for (final MapEntry(:key, :value) in yolk.nutrientsPer100g.entries) {
        expect(filled.nutrientsPer100g[key], value, reason: key);
      }
      final added = {
        for (final e in filled.nutrientsPer100g.entries)
          if (!yolk.nutrientsPer100g.containsKey(e.key)) e.key: e.value,
      };
      expect(added.keys.toSet(), {
        '606', '601', '307', '291', '269', '328', '301', '303', '306', //
      });
      expect(added['606'], 9.551 * 28.8 / 26.54);
      expect(added['601'], 1085.0);
      expect(added['306'], 109.0);
    });
  });

  group('readRawDetails — the shared loop’s read order', () {
    test('the dirs in the order given, each dir’s *.json in PATH order, '
        'repeats kept: the three committed mini raws verbatim, one of them '
        'copied once more as z.json into a second dir passed FIRST', () {
      // The file name z.json is synthesized (the content is raw 325524
      // verbatim): no dir on disk holds a repeat of one id.
      const raw = 'test/fixtures/panel_fills/raw';
      final temp = Directory.systemTemp.createTempSync('salt-v125-order-');
      addTearDown(() => temp.deleteSync(recursive: true));
      final first = Directory('${temp.path}/first')..createSync();
      File('$raw/325524.json').copySync('${first.path}/z.json');
      final read = readRawDetails([first.path, raw]);
      expect(read.skipped, 0);
      expect(
        [for (final d in read.details) d.path],
        [
          '${first.path}/z.json',
          '$raw/172183.json',
          '$raw/172184.json',
          '$raw/325524.json',
        ],
      );
      expect(
        [for (final d in read.details) d.id],
        [
          325524, 172183, 172184, 325524, //
        ],
      );
    });
  });

  group('THE TABLE — panelFills, panelFillKeys and tool/panel_fills.tsv', () {
    final tsv = [
      for (final l in File('tool/panel_fills.tsv').readAsLinesSync())
        l.split('\t'),
    ];
    final generated = File(
      'lib/src/nutrition/panel_fills.g.dart',
    ).readAsLinesSync();

    test('panelFillKeys is the ten keys, each a nutrientDefs key', () {
      expect(panelFillKeys, _ten);
      final keys = {for (final d in nutrientDefs) d.key};
      expect(panelFillKeys.every(keys.contains), isTrue);
    });

    // RE-PIN (Matcher v140, 2026-12-11, the owner's ruling "Shrimp only"):
    // one TSV line added, raw shrimp 175179 ← 174210 (a new fill id):
    // 184 → 185 entries, 160 → 161 fill ids.
    // RE-PIN (Matcher v151): one line added, low-moisture whole-milk
    // mozzarella 170846 ← 329370, the fill of 170845: 185 → 186 entries.
    // RE-PIN (Matcher v151, lane c): + 170272 ← 170274 (the bittersweet
    // bar, 170271's fill): 186 → 187 entries, still 161 fill ids.
    test('187 entries; no key is a nutrientSiblings key or target; no entry '
        'fills from itself', () {
      expect(panelFills.length, 187);
      for (final MapEntry(:key, :value) in panelFills.entries) {
        expect(nutrientSiblings.containsKey(key), isFalse, reason: '$key');
        expect(nutrientSiblings.containsValue(key), isFalse, reason: '$key');
        expect(value.from, isNot(key), reason: '$key');
      }
      expect({for (final f in panelFills.values) f.from}.length, 161);
    });

    test('every number belongs to one of the ten defs, AT MOST ONE per def; '
        'none of 208 / 957 / 958 / 204 / 298 / 205 / 203; no value and no '
        'fat is negative', () {
      for (final MapEntry(:key, :value) in panelFills.entries) {
        for (final def in nutrientDefs) {
          final n = def.fdcNumbers.where(value.numbers.containsKey).length;
          expect(
            n,
            lessThanOrEqualTo(_ten.contains(def.key) ? 1 : 0),
            reason: '$key ${def.key}',
          );
        }
        for (final n in ['208', '957', '958', '204', '298', '205', '203']) {
          expect(value.numbers.containsKey(n), isFalse, reason: '$key $n');
        }
        expect(value.numbers.values.every((v) => v >= 0), isTrue);
        expect(value.fat, isNotNull, reason: '$key');
        expect(value.fat, greaterThanOrEqualTo(0), reason: '$key');
      }
    });

    test('NO OWN IS FNDDS: on the 182 table keys the fixtures hold (134 '
        'foods.json entries, 48 search hits only) the data type is not '
        'Survey (FNDDS); the 4th TSV column is the record’s description', () {
      var entries = 0;
      var hits = 0;
      for (final f in tsv) {
        final food = _fixtureFood(int.parse(f[0]));
        if (food == null) continue;
        _foods.containsKey(f[0]) ? entries++ : hits++;
        expect(food.dataType, isNot('Survey (FNDDS)'), reason: f[0]);
        expect(food.description, f[3], reason: f[0]);
      }
      // RE-PIN (P9b batch, v131): the batch's fixtures record the detail of
      // 2512380 (Rice, brown, long grain, unenriched, raw — a hit only until
      // then): (128, 48) → (129, 47).
      // RE-PIN (Matcher v140, 2026-12-11): the new table key 175179 (raw
      // shrimp) is a foods.json entry: (129, 47) → (130, 47), 177 keys.
      // RE-PIN (Matcher v147, 2026-12-16): the fixtures now record the detail
      // of 2685572 (Cabbage, bok choy, raw), a table key: (131, 47), 178 keys.
      // RE-PIN (Matcher v148, 2026-12-17): the fixtures now record the detail
      // of 170847 (mozzarella, part skim), a table key and a hit only until
      // then: (131, 47) → (132, 46).
      // RE-PIN (Matcher v149, 2026-12-17): the almond lines' recorded searches
      // add one table key as a hit only: (132, 46) → (132, 47), 179 keys.
      // RE-PIN (Matcher v150, lane G): the fixtures now record the details of
      // 2346397 (steel-cut oats, a hit only until then) and 2710821 (wild
      // rice, dry, raw), both table keys: (132, 47) → (134, 46), 180 keys.
      // RE-PIN (Matcher v151): + 170846, a hit only: (134, 47), 181 keys.
      // RE-PIN (Matcher v151, lane c): + 170272, a hit only in the recorded
      // 'dark chocolate' answer: (134, 48), 182 keys.
      expect((entries, hits), (134, 48));
    });

    test('THE NARROWED BRAISE PIN: each of the 9 braisedKept / dryHeatKept '
        'records publishes energy, fat, 606, 645 and 646 itself, and '
        'withPanelFill leaves those five unchanged', () {
      const braise = {
        167853, 170827, 171093, 171533, 172513, 174377, 168664, 168743, //
        173128,
      };
      expect({...braisedKept.keys, ...dryHeatKept.keys}, braise);
      for (final id in braise) {
        final food = _fixtureFood(id)!;
        final filled = withPanelFill(food)!;
        for (final n in ['208', '204', '606', '645', '646']) {
          expect(
            food.nutrientsPer100g.containsKey(n),
            isTrue,
            reason: '$id $n',
          );
          expect(filled.nutrientsPer100g[n], food.nutrientsPer100g[n]);
        }
      }
    });

    // RE-PIN (Matcher v140, 2026-12-11): + the shrimp line (variant):
    // 184 → 185 lines, 58 → 59 variant.
    // RE-PIN (Matcher v151): + the low-moisture mozzarella line (variant).
    // RE-PIN (Matcher v151, lane c): + the 170272 line (variant).
    test('THE TSV ↔ TABLE LINK over all 187 lines: own ids == panelFills keys, '
        'fill id == from; grades 78 exact / 48 parent / 61 variant; the '
        'comment above each generated entry carries the own description and '
        'the grade', () {
      expect(tsv.length, 187);
      expect({for (final f in tsv) int.parse(f[0])}, panelFills.keys.toSet());
      final grades = <String, int>{};
      for (final f in tsv) {
        expect(panelFills[int.parse(f[0])]!.from, int.parse(f[1]));
        grades[f[2]] = (grades[f[2]] ?? 0) + 1;
        final at = generated.indexWhere((l) => l.startsWith('  ${f[0]}: '));
        var i = at;
        while (generated[i - 1].startsWith('  // ')) {
          i--;
        }
        final comment = [
          for (final l in generated.sublist(i, at)) l.substring(5),
        ].join(' ');
        expect(comment, startsWith('${f[3]} ← '), reason: f[0]);
        expect(comment, endsWith(' (${f[2]})'), reason: f[0]);
      }
      expect(grades, {'exact': 78, 'parent': 48, 'variant': 61});
    });

    test('THE IMPORT GRAPH: the generated file imports nutrients.dart alone '
        'and holds no part; the generator imports no engine.dart; no line '
        'over 80 characters and no ignore', () {
      expect(
        [
          for (final l in generated)
            if (l.startsWith('import ')) l,
        ],
        ["import 'package:salt_server/src/nutrition/nutrients.dart';"],
      );
      expect(generated.any((l) => l.startsWith('part')), isFalse);
      expect(generated.any((l) => l.contains('ignore')), isFalse);
      expect(generated.where((l) => l.length > 80), isEmpty);
      expect(
        File('tool/gen_panel_fills.dart').readAsLinesSync().where(
          (l) => l.startsWith('import ') && l.contains('engine.dart'),
        ),
        isEmpty,
      );
    });
  });

  // The timeout at the group's end: all but one of its tests start a Dart
  // VM, and one of them, which takes about a second by itself, met
  // package:test's 30 s inside full runs (docs/IMPLEMENTATION.md, the entries
  // of 2026-12-29 and 2026-12-31).
  group('tool/gen_panel_fills.dart — run as a subprocess on the committed '
      'mini input (test/fixtures/panel_fills/: three real table lines in '
      'DESCENDING own order, their raws verbatim)', () {
    const mini = 'test/fixtures/panel_fills/mini.tsv';
    const raw = 'test/fixtures/panel_fills/raw';
    late Directory temp;
    late String packages;
    late String pre;
    var dirs = 0;

    setUpAll(() async {
      packages = (await Isolate.packageConfig)!.toFilePath();
      temp = Directory.systemTemp.createTempSync('salt-v125-gen-');
      pre = '${temp.path}/pre.dart';
      File(pre).writeAsStringSync('pre-existing\n');
    });

    tearDownAll(() => temp.deleteSync(recursive: true));

    Future<ProcessResult> gen(List<String> args) => Process.run(
      Platform.resolvedExecutable,
      ['--packages=$packages', 'tool/gen_panel_fills.dart', ...args],
    );

    /// A refusal: [code], stderr matching [err], the `--out` file's bytes
    /// unchanged (a pre-existing file).
    Future<void> refused(List<String> args, int code, Object err) async {
      final before = File(pre).readAsBytesSync();
      final run = await gen(args);
      expect(run.exitCode, code, reason: '${run.stdout}${run.stderr}');
      expect(run.stderr, err);
      expect(File(pre).readAsBytesSync(), before);
    }

    /// A fresh dir holding the three mini raws plus [extra] (name → text).
    String rawDir([Map<String, String> extra = const {}]) {
      final dir = Directory('${temp.path}/raw${dirs++}')..createSync();
      for (final f in Directory(raw).listSync().whereType<File>()) {
        f.copySync('${dir.path}/${f.uri.pathSegments.last}');
      }
      extra.forEach((name, text) {
        File('${dir.path}/$name').writeAsStringSync(text);
      });
      return dir.path;
    }

    /// A tsv file holding [text].
    String tsvOf(String text) {
      final path = '${temp.path}/t${dirs++}.tsv';
      File(path).writeAsStringSync(text);
      return path;
    }

    Map<String, dynamic> rawOf(String id) =>
        jsonDecode(File('$raw/$id.json').readAsStringSync())
            as Map<String, dynamic>;

    /// Raw [id] with [number]'s amount set to [amount].
    String altered(String id, String number, num amount) {
      final json = rawOf(id);
      for (final e
          in (json['foodNutrients'] as List).cast<Map<String, dynamic>>()) {
        if ((e['nutrient'] as Map?)?['number'] == number) e['amount'] = amount;
      }
      return jsonEncode(json);
    }

    final miniLines = File(mini).readAsLinesSync();

    /// The block of [lines] for own [id]: its comment lines, its entry
    /// line, its numbers and `  }),`.
    List<String> blockOf(List<String> lines, int id) {
      final at = lines.indexWhere((l) => l.startsWith('  $id: '));
      var i = at;
      while (lines[i - 1].startsWith('  // ')) {
        i--;
      }
      return lines.sublist(i, lines.indexOf('  }),', at) + 1);
    }

    test('exit 0 on the mini input; a second run is byte-identical; the '
        "entries ascend; each equals the committed table's block for that "
        'own; the header prints the CANONICAL --out whatever --out was given, '
        'no line over 80, no ignore', () async {
      final a = '${temp.path}/a.dart';
      final b = '${temp.path}/b.dart';
      final run = await gen(['--tsv', mini, '--raw-dir', raw, '--out', a]);
      expect(run.exitCode, 0, reason: '${run.stderr}');
      expect(
        run.stdout,
        'lines: 3; raw files read: 3, skipped: 0; fill ids: 3; wrote $a\n',
      );
      expect(
        (await gen(['--tsv', mini, '--raw-dir', raw, '--out', b])).exitCode,
        0,
      );
      expect(File(b).readAsBytesSync(), File(a).readAsBytesSync());
      final lines = File(a).readAsLinesSync();
      expect(lines.sublist(0, 9), [
        '// GENERATED by tool/gen_panel_fills.dart — do not edit by hand.',
        '// Regenerate (from apps/server):',
        '//   dart run tool/gen_panel_fills.dart',
        '//   --tsv $mini',
        '//   --raw-dir $raw',
        '//   --out lib/src/nutrition/panel_fills.g.dart',
        '// 3 lines; 3 raw files read, 0 skipped; 3 fill ids.',
        '',
        "import 'package:salt_server/src/nutrition/nutrients.dart';",
      ]);
      expect(lines.where((l) => l.length > 80), isEmpty);
      expect(lines.any((l) => l.contains('ignore')), isFalse);
      expect(lines.any((l) => l.contains(temp.path)), isFalse);
      final order = [
        for (final l in lines)
          if (RegExp(r'^  (\d+): PanelFill').firstMatch(l) case final m?)
            int.parse(m[1]!),
      ];
      expect(order, [170154, 747997, 748236]);
      expect(miniLines.map((l) => l.split('\t').first), [
        '748236',
        '747997',
        '170154',
      ]);
      final committed = File(
        'lib/src/nutrition/panel_fills.g.dart',
      ).readAsLinesSync();
      for (final id in order) {
        expect(blockOf(lines, id), blockOf(committed, id), reason: '$id');
      }
    });

    test("the yolk's entry, by hand from raw 172184: fat 26.54 (204), then "
        'one number a line in def order, an integral value as an int', () {
      final amounts = fdcDetailNutrients(rawOf('172184'), (_) => true);
      expect(
        [
          for (final n in [
            '204',
            '606',
            '601',
            '307',
            '291',
            '269',
            '328',
            '301',
            '303',
            '306',
          ])
            amounts[n],
        ],
        [26.54, 9.551, 1085.0, 48.0, 0.0, 0.56, 5.4, 129.0, 2.73, 109.0],
      );
      expect(amounts.containsKey('605'), isFalse);
      final committed = File(
        'lib/src/nutrition/panel_fills.g.dart',
      ).readAsLinesSync();
      expect(blockOf(committed, 748236), [
        '  // Eggs, Grade A, Large, egg yolk ← Egg, yolk, raw, fresh (exact)',
        '  748236: PanelFill(172184, 26.54, {',
        "    '606': 9.551,",
        "    '601': 1085,",
        "    '307': 48,",
        "    '291': 0,",
        "    '269': 0.56,",
        "    '328': 5.4,",
        "    '301': 129,",
        "    '303': 2.73,",
        "    '306': 109,",
        '  }),',
      ]);
    });

    test("170154 ← 325524: sugars under the def's SECOND number ('269.3' "
        "3.14, no '269'); the fat is 204's 56.1, never 298's 52.1", () async {
      final amounts = fdcDetailNutrients(rawOf('325524'), (_) => true);
      expect((amounts['204'], amounts['298']), (56.1, 52.1));
      expect((amounts['269'], amounts['269.3']), (null, 3.14));
      final out = '${temp.path}/sun.dart';
      expect(
        (await gen(['--tsv', mini, '--raw-dir', raw, '--out', out])).exitCode,
        0,
      );
      final block = blockOf(File(out).readAsLinesSync(), 170154);
      expect(block, contains('  170154: PanelFill(325524, 56.1, {'));
      expect(block, contains("    '269.3': 3.14,"));
      expect(block.any((l) => l.startsWith("    '269':")), isFalse);
    });

    test('the raw filter: a JSON that is no detail (a contract golden) and '
        'files with one of the two keys are skipped and counted; a file '
        'that is no .json (README.md) is not read', () async {
      // SYNTHESIZED (the testing rule's exception, as nutrition_v123_test:
      // no file on disk holds exactly one of the two keys): one key each.
      final dir = rawDir({
        'only_fdcid.json': jsonEncode({'fdcId': 172184}),
        'only_foodnutrients.json': jsonEncode({
          'foodNutrients': rawOf('172184')['foodNutrients'],
        }),
        'not_a_detail.json': File(
          '../../packages/salt_shared/test/fixtures/contract/'
          'nutrition_served_with.json',
        ).readAsStringSync(),
        'README.md': '{',
      });
      final run = await gen([
        '--tsv', mini, '--raw-dir', dir, '--out', '${temp.path}/f.dart', //
      ]);
      expect(run.exitCode, 0, reason: '${run.stderr}');
      expect(run.stdout, contains('raw files read: 3, skipped: 3;'));
    });

    test(
      'P1–P5, the arguments → 64: an unknown argument, no --tsv, no '
      '--raw-dir, no --out, a flag with no value (trailing, and empty)',
      () async {
        await refused(
          ['--tsv', mini, '--raw-dir', raw, '--out', pre, '--dryrun'],
          64,
          'unknown argument: --dryrun\n',
        );
        await refused(
          ['--raw-dir', raw, '--out', pre],
          64,
          'refused: no --tsv\n',
        );
        await refused(
          ['--tsv', mini, '--out', pre],
          64,
          'refused: no --raw-dir\n',
        );
        await refused(
          ['--tsv', mini, '--raw-dir', raw],
          64,
          'refused: no --out\n',
        );
        await refused(
          ['--tsv', mini, '--out', pre, '--raw-dir'],
          64,
          'refused: --raw-dir needs a value\n',
        );
        await refused(
          ['--tsv', mini, '--raw-dir', '', '--out', pre],
          64,
          'refused: --raw-dir needs a value\n',
        );
      },
    );

    // P6–P13: SYNTHESIZED malformed tables (the testing rule's exception);
    // each built from the mini's real lines.
    final yolk = miniLines[0];
    final white = miniLines[1];
    String swap(String line, int field, String value) {
      final f = line.split('\t')..[field] = value;
      return f.join('\t');
    }

    test('P6 an unreadable --tsv → 65', () async {
      await refused(
        ['--tsv', '${temp.path}/none.tsv', '--raw-dir', raw, '--out', pre],
        65,
        startsWith('refused: unreadable tsv ${temp.path}/none.tsv'),
      );
    });

    test('P7 a line that is not five fields → 65: four fields, a blank line '
        'inside, a second final newline', () async {
      for (final text in [
        '${yolk.split('\t').take(4).join('\t')}\n',
        '$yolk\n\n$white\n',
        '$yolk\n$white\n\n',
      ]) {
        await refused(
          ['--tsv', tsvOf(text), '--raw-dir', raw, '--out', pre],
          65,
          contains('not five tab-separated fields'),
        );
      }
    });

    test('P8–P13 → 65: an id not a positive integer, an empty own '
        'description, an empty reason, a grade outside the three (self '
        'included), own == fill, a duplicated own', () async {
      for (final (text, err) in [
        ('${swap(yolk, 0, 'x')}\n', 'an id is not a positive integer'),
        ('${swap(yolk, 0, '0')}\n', 'an id is not a positive integer'),
        ('${swap(yolk, 1, '-5')}\n', 'an id is not a positive integer'),
        ('${swap(yolk, 3, '')}\n', 'empty own_description'),
        ('${swap(yolk, 4, '')}\n', 'empty reason'),
        ('${swap(yolk, 2, 'self')}\n', 'grade self is not exact'),
        ('${swap(yolk, 2, 'close')}\n', 'grade close is not exact'),
        ('${swap(yolk, 1, '748236')}\n', 'own id 748236 is its own fill'),
        ('$yolk\n$yolk\n', 'own id 748236 is duplicated'),
      ]) {
        await refused(
          ['--tsv', tsvOf(text), '--raw-dir', raw, '--out', pre],
          65,
          contains(err),
        );
      }
    });

    test('P14–P17, the SHARED loop’s refusals on this caller: a --raw-dir '
        'that is no directory (66), a broken .json (65), a non-integer '
        'fdcId (65), a raw fdcDetailNutrients cannot read (65)', () async {
      // SYNTHESIZED negative paths; the nearest real input is raw 172184.
      await refused(
        ['--tsv', mini, '--raw-dir', '${temp.path}/no-such', '--out', pre],
        66,
        'refused: not a directory: ${temp.path}/no-such\n',
      );
      await refused(
        [
          '--tsv',
          mini,
          '--raw-dir',
          rawDir({'bad.json': '{'}),
          '--out',
          pre,
        ],
        65,
        startsWith('refused: not JSON '),
      );
      final stringId = rawOf('172184')..['fdcId'] = '172184';
      await refused(
        [
          '--tsv', mini, '--out', pre, //
          '--raw-dir', rawDir({'zz.json': jsonEncode(stringId)}),
        ],
        65,
        contains('refused: fdcId is not an integer in '),
      );
      final unreadable = rawOf('172184');
      (unreadable['foodNutrients'] as List).add('not an object');
      await refused(
        [
          '--tsv', mini, '--out', pre, //
          '--raw-dir', rawDir({'zz.json': jsonEncode(unreadable)}),
        ],
        65,
        contains('refused: unreadable raw 172184 '),
      );
    });

    test('P18 a fill with no raw → 65, every one printed in own id order; '
        'THE COMMITTED TSV passes P6–P13 on all 187 lines and refuses here '
        'first at fill 168804 (own 167587)', () async {
      final two = Directory('${temp.path}/two')..createSync();
      for (final id in ['172184', '172183']) {
        File('$raw/$id.json').copySync('${two.path}/$id.json');
      }
      await refused(
        ['--tsv', mini, '--raw-dir', two.path, '--out', pre],
        65,
        'refused: no raw for fill 325524 (own 170154)\n',
      );
      final before = File(pre).readAsBytesSync();
      final run = await gen([
        '--tsv', 'tool/panel_fills.tsv', '--raw-dir', raw, '--out', pre, //
      ]);
      expect(run.exitCode, 65);
      final lines = (run.stderr as String).trim().split('\n');
      expect(lines.first, 'refused: no raw for fill 168804 (own 167587)');
      // RE-PIN (Matcher v140, 2026-12-11): the shrimp line's fill 174210
      // has no raw in the mini set: 181 → 182 refusal lines.
      // RE-PIN (Matcher v151): nor has 170846's: 183.
      // RE-PIN (Matcher v151, lane c): nor has 170272's (fill 170274): 184.
      expect(lines.length, 184);
      expect(File(pre).readAsBytesSync(), before);
    });

    test('P19 two raws of a fill that disagree on an EMITTED number or the '
        'fat → 65; a repeat that agrees, or differs only in a number never '
        'emitted (203), runs', () async {
      // SYNTHESIZED repeats of raw 172184 (no fill id has two raws on disk).
      for (final (number, amount) in [('601', 1000), ('204', 30.0)]) {
        await refused(
          [
            '--tsv', mini, '--raw-dir', raw, '--out', pre, //
            '--raw-dir', rawDir({'zz.json': altered('172184', number, amount)}),
          ],
          65,
          startsWith('refused: raws disagree for fill 172184: '),
        );
      }
      // A repeat that publishes an emitted number the FIRST raw lacks
      // disagrees too (the owner gate's pin: the entries' sizes are
      // compared, not the first's numbers alone) — SYNTHESIZED: raw 172184
      // publishes no 605, the repeat gains one.
      final more = rawOf('172184');
      (more['foodNutrients'] as List).add({
        'nutrient': {'number': '605'},
        'amount': 0.1,
      });
      await refused(
        [
          '--tsv', mini, '--raw-dir', raw, '--out', pre, //
          '--raw-dir', rawDir({'zz.json': jsonEncode(more)}),
        ],
        65,
        startsWith('refused: raws disagree for fill 172184: '),
      );
      final run = await gen([
        '--tsv', mini, '--raw-dir', raw, '--out', '${temp.path}/r.dart', //
        '--raw-dir', rawDir({'zz.json': altered('172184', '203', 99)}),
      ]);
      expect(run.exitCode, 0, reason: '${run.stderr}');
      expect(run.stdout, contains('raw files read: 7, skipped: 0;'));
    });

    test('P20 a fill that publishes none of the ten defs → 65; P21 a '
        'negative emitted value or fat → 65', () async {
      // SYNTHESIZED from raw 172184 (no raw on disk lacks the ten or holds
      // a negative amount of them).
      final none = rawOf('172184');
      (none['foodNutrients'] as List).removeWhere(
        (e) => !const {'203', '204'}.contains(
          ((e as Map)['nutrient'] as Map?)?['number'],
        ),
      );
      final two = Directory('${temp.path}/p20')..createSync();
      File('$raw/172183.json').copySync('${two.path}/172183.json');
      File('$raw/325524.json').copySync('${two.path}/325524.json');
      File('${two.path}/172184.json').writeAsStringSync(jsonEncode(none));
      await refused(
        ['--tsv', mini, '--raw-dir', two.path, '--out', pre],
        65,
        'refused: fill 172184 (own 748236) publishes none of the panel defs\n',
      );
      for (final number in ['601', '204']) {
        final dir = Directory('${temp.path}/p21$number')..createSync();
        File('$raw/172183.json').copySync('${dir.path}/172183.json');
        File('$raw/325524.json').copySync('${dir.path}/325524.json');
        File(
          '${dir.path}/172184.json',
        ).writeAsStringSync(altered('172184', number, -1));
        await refused(
          ['--tsv', mini, '--raw-dir', dir.path, '--out', pre],
          65,
          'refused: fill 172184 (own 748236) has a negative value\n',
        );
      }
    });

    test('P22 an --out that cannot be written → 73', () async {
      final run = await gen([
        '--tsv', mini, '--raw-dir', raw, //
        '--out', '${temp.path}/no-such-dir/x.dart',
      ]);
      expect(run.exitCode, 73);
      expect(run.stderr, startsWith('refused: cannot write '));
    });

    // THE REGENERATION TEST: the committed header's own command, run when
    // the raw archive it names is on this machine (.diag/ is git-ignored:
    // the main checkout only) — a BYTE comparison.
    final header = File(
      'lib/src/nutrition/panel_fills.g.dart',
    ).readAsLinesSync().takeWhile((l) => l.startsWith('//')).toList();
    final tsvArg = header
        .firstWhere((l) => l.startsWith('//   --tsv '))
        .substring('//   --tsv '.length);
    final archive = [
      for (final l in header)
        if (l.startsWith('//   --raw-dir '))
          l.substring('//   --raw-dir '.length),
    ];
    test(
      'THE REGENERATION TEST: the committed file == the generator on the '
      "header's own --tsv and --raw-dirs, byte for byte",
      skip: archive.every((d) => Directory(d).existsSync())
          ? false
          : 'the raw archive is not on this machine',
      () async {
        final out = '${temp.path}/regen.dart';
        final run = await gen([
          '--tsv', tsvArg, //
          for (final d in archive) ...['--raw-dir', d],
          '--out', out,
        ]);
        expect(run.exitCode, 0, reason: '${run.stderr}');
        expect(
          File(out).readAsBytesSync(),
          File('lib/src/nutrition/panel_fills.g.dart').readAsBytesSync(),
        );
      },
    );
  }, timeout: const Timeout(Duration(minutes: 2)));

  // The timeout: as the group above.
  group('tool/fdc_merge_numbers.dart — the shared loop’s new refusals and '
      'the no-value check (R0), run as a subprocess', () {
    late Directory temp;
    late String packages;
    late String db;

    setUpAll(() async {
      packages = (await Isolate.packageConfig)!.toFilePath();
      temp = Directory.systemTemp.createTempSync('salt-v125-merge-');
      db = '${temp.path}/cache.db';
      sqlite3.open(db)
        ..execute(
          'CREATE TABLE fdc_food_cache (fdc_id INTEGER PRIMARY KEY, '
          'response TEXT NOT NULL, fetched_at TEXT NOT NULL)',
        )
        ..execute(
          'INSERT INTO fdc_food_cache VALUES (790646, ?, ?)',
          [jsonEncode(_entry('790646')), '2026-09-26 19:29:00'],
        )
        ..dispose();
    });

    tearDownAll(() => temp.deleteSync(recursive: true));

    Future<void> refused(List<String> args, int code, Object err) async {
      final before = File(db).readAsBytesSync();
      final run = await Process.run(Platform.resolvedExecutable, [
        '--packages=$packages', 'tool/fdc_merge_numbers.dart', ...args, //
      ]);
      expect(run.exitCode, code, reason: '${run.stdout}${run.stderr}');
      expect(run.stderr, err);
      expect(File(db).readAsBytesSync(), before);
    }

    /// A dir holding a copy of the committed raw 790646 and [extra].
    String dirWith(String name, String text) {
      final dir = Directory('${temp.path}/$name')..createSync();
      File('test/fixtures/fdc_raw/790646.json').copySync(
        '${dir.path}/790646.json',
      );
      File('${dir.path}/$name.json').writeAsStringSync(text);
      return dir.path;
    }

    test('L-a a --raw-dir that does not exist → 66', () async {
      await refused(
        ['--db', db, '--raw-dir', '${temp.path}/no-such', '--numbers', '606'],
        66,
        'refused: not a directory: ${temp.path}/no-such\n',
      );
    });

    test('L-b a broken .json beside a real raw → 65', () async {
      // SYNTHESIZED (the exception): `{`; the nearest real input is 790646.
      await refused(
        ['--db', db, '--raw-dir', dirWith('bad', '{'), '--numbers', '606'],
        65,
        startsWith('refused: not JSON '),
      );
    });

    test('L-c a detail whose fdcId is the string "790646" → 65', () async {
      // SYNTHESIZED (the exception) from the committed raw 790646.
      final raw =
          jsonDecode(
                  File('test/fixtures/fdc_raw/790646.json').readAsStringSync(),
                )
                as Map<String, dynamic>
            ..['fdcId'] = '790646';
      await refused(
        [
          '--db', db, '--numbers', '606', //
          '--raw-dir', dirWith('zz', jsonEncode(raw)),
        ],
        65,
        contains('refused: fdcId is not an integer in '),
      );
    });

    test('a flag with no value → 64: a trailing --raw-dir, and an empty '
        'one', () async {
      await refused(
        ['--db', db, '--numbers', '606', '--raw-dir'],
        64,
        'refused: --raw-dir needs a value\n',
      );
      await refused(
        ['--db', db, '--raw-dir', '', '--numbers', '606'],
        64,
        'refused: --raw-dir needs a value\n',
      );
    });
  }, timeout: const Timeout(Duration(minutes: 2)));
}
