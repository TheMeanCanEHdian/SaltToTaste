// Matcher v132 (batch PB3 — the label-line marks the owner approved on
// 2026-11-23, docs/mockups/label-line-marks.html; matcherVersion 113 → 114).
// Every compute keeps, per label line, six batch sums (`line_sums`, migration
// 024): u the base no figure reaches, b the base (the fat for saturated and
// trans, the carbohydrate for fiber and sugars, the counted grams
// otherwise; before the braise and alcohol deductions), f the borrowed
// (panel-fill) amount, a the line's amount, fg the borrowed grams, hg the
// grams that report the line; a routed row adds its child's sums × its
// share. The nutrition GET writes on each per_serving entry `unread_share`
// = u / b and `filled_share` = f / a, else fg / hg, each to 4 places and
// only above 0.
//
// Real corpus recipes over the recorded real FDC answers (FixtureProvider),
// the food cache seeded with every foods.json detail (as the replay
// snapshot holds them, so a line reads the cached detail, never a hit). Each
// figure is the v131 tip replay's (the brief's pins.out), re-derived here by
// a model written from the rule — never by calling the engine's `add`.
// SYNTHESIZED, each a stated exception (no corpus data reaches it):
// P3's 1 g carbohydrate record (the real cube-steak detail 2646173 with 205
// set to 1.0, then 0.99 — no lacking record on disk sits at exactly 1 g);
// P5's routed child whose `line_sums` is NULL (a stored state no compute
// writes on the replay: every child computes first); P7's outage (the food
// cache emptied, every detail failing); P8's row stored before migration 024
// (the column dropped and user_version set back to 23 on a real computed
// database); the owner gate's order test of P5 (the same NULL child, on each
// of a recipe's two routed sections in turn).
//
// BRIEF DEVIATIONS, stated: P2's µg line is maryland-crab-cakes' vitamin D
// (0.6453, "≥0.3µg") and P4's FNDDS line classic-chicken-noodle-soup's trans
// (0.9060, its 2710180 "Vegetable oil, NFS" publishes no 605) — the brief's
// baked-brie-en-croute and old-fashioned-slow-cooker-chicken-noodle-soup ask
// searches the fixtures do not record ("firm brie cheese"; "thyme or dried",
// which the replay snapshot does not hold either).

import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:dart_frog/dart_frog.dart' as frog;
import 'package:logging/logging.dart';
import 'package:salt_server/src/config.dart';
import 'package:salt_server/src/db/migrations.dart';
import 'package:salt_server/src/db/salt_database.dart';
import 'package:salt_server/src/handlers/nutrition_handlers.dart';
import 'package:salt_server/src/middleware/auth.dart';
import 'package:salt_server/src/middleware/error_handler.dart';
import 'package:salt_server/src/middleware/request_context.dart';
import 'package:salt_server/src/nutrition/engine.dart';
import 'package:salt_server/src/nutrition/grams.dart';
import 'package:salt_server/src/nutrition/matcher.dart';
import 'package:salt_server/src/nutrition/nutrients.dart';
import 'package:salt_server/src/nutrition/panel_fills.g.dart';
import 'package:salt_server/src/nutrition/provider.dart';
import 'package:salt_shared/salt_shared.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:test/test.dart';

import '../routes/api/v1/recipes/[id]/nutrition/index.dart' as basis_route;
import '../routes/api/v1/recipes/[id]/nutrition/matches/[pos].dart'
    as match_route;
import 'support/corpus.dart';
import 'support/fdc_fixtures.dart';

const _mash = '0000-garlic-and-olive-oil-mashed-potatoes.yaml';
const _noodle = '0002-classic-chicken-noodle-soup.yaml';
const _stew = '0005-best-beef-stew.yaml';
const _chili = '0009-best-ground-beef-chili.yaml';
const _guay =
    '0011-guay-tiew-tom-yum-goong-thai-hot-and-sour-noodle-soup-with-shrimp'
    '.yaml';
const _minestrone = '0028-hearty-minestrone.yaml';
const _paella = '0105-paella.yaml';
const _breasts = '0120-roasted-bone-in-chicken-breasts.yaml';
const _adobo = '0128-filipino-chicken-adobo.yaml';
const _broiled = '0137-one-hour-broiled-chicken-and-pan-sauce.yaml';
const _peruvian = '0139-peruvian-roast-chicken-with-garlic-and-lime.yaml';
const _cranberry = '0177-classic-cranberry-sauce.yaml';
const _fluffy =
    '0885-fluffy-yellow-layer-cake-with-milk-chocolate-frosting.yaml';
const _crab = '0288-maryland-crab-cakes.yaml';
const _steaks = '0304-chicken-fried-steaks.yaml';
const _galette = '0442-mushroom-and-leek-galette-with-gorgonzola.yaml';
const _nasi = '0523-nasi-goreng-indonesian-style-fried-rice.yaml';
const _lamb = '0622-grilled-rack-of-lamb.yaml';
const _tapenade = '0703-boiled-potatoes-with-black-olive-tapenade.yaml';
const _kimchi = '1094-kimchi-bokkeumbap-kimchi-fried-rice.yaml';
const _granita = '1165-berry-granita.yaml';

// The owner gate's three (outside the library P1 walks).
const _espinacas =
    '1075-espinacas-con-garbanzos-andalusian-spinach-and-chickpeas.yaml';
const _pupusas = '1101-pupusas-with-quick-salsa-and-curtido.yaml';
const _thai = '0548-thai-green-curry-with-chicken-broccoli-and-mushrooms.yaml';

/// The library the tests compute (each recipe's sections first).
const _files = [
  _mash, _noodle, _stew, _chili, _guay, _minestrone, _paella, _breasts, //
  _adobo, _broiled, _peruvian, _cranberry, _crab, _steaks, _galette, _nasi,
  _lamb, _tapenade, _kimchi, _granita, _fluffy,
];

/// The 13 label lines, written here (never read from `labelLineKeys`: a
/// mutant of that set must not move the model with the engine).
const _lines = [
  'fat', 'saturated', 'trans', 'cholesterol', 'sodium', 'carbs', 'fiber', //
  'sugars', 'protein', 'vitamin_d', 'calcium', 'iron', 'potassium',
];

/// The ten keys the panel fill writes (v125), written here.
const _ten = {
  'saturated', 'trans', 'cholesterol', 'sodium', 'fiber', 'sugars', //
  'vitamin_d', 'calcium', 'iron', 'potassium',
};

/// The page's bases, written here.
const _bases = {
  'saturated': 'fat',
  'trans': 'fat',
  'fiber': 'carbs',
  'sugars': 'carbs',
};

const _fields = ['u', 'b', 'f', 'a', 'fg', 'hg'];

final Map<String, dynamic> _foods =
    jsonDecode(File('test/fixtures/fdc/foods.json').readAsStringSync())
        as Map<String, dynamic>;

NutrientDef _def(String key) => nutrientDefs.singleWhere((d) => d.key == key);

double? _first(Map<String, double> per100, List<String> numbers) {
  for (final n in numbers) {
    if (per100[n] case final v?) return v;
  }
  return null;
}

/// THE MODEL'S figure of [key] on [record] (the record before the fill) and
/// whether it is borrowed: its own first published number, else the TABLE's
/// entry (`panelFills[id]`) for the ten keys — saturated / trans × own fat ÷
/// the entry's fat when both are present and the entry's fat is above 0.
(double?, bool) _figure(FdcFood record, String key) {
  final def = _def(key);
  final own = _first(record.nutrientsPer100g, def.fdcNumbers);
  if (own != null) return (own, false);
  final fill = panelFills[record.fdcId];
  if (fill == null || !_ten.contains(key)) return (null, false);
  final value = _first(fill.numbers, def.fdcNumbers);
  if (value == null) return (null, false);
  final ownFat = _first(record.nutrientsPer100g, const ['204', '298']);
  final fillFat = fill.fat;
  if ((key == 'saturated' || key == 'trans') &&
      ownFat != null &&
      fillFat != null &&
      fillFat > 0) {
    return (value * ownFat / fillFat, true);
  }
  return (value, true);
}

/// Run 095 U5 (Matcher v134): the counted plant records that publish no
/// cholesterol — a plant holds none — written here (never read from the
/// engine's set).
const _plantNoCholesterol = {
  748608, 1999628, 2727583, 2747662, 173745, 172241, //
  2747675, 2644281, 171186, 2261420, 747430, 2003586,
  // v150: pearled farro, red leaf lettuce.
  2710828, 2346390,
};

/// v150: the plant records that held a library label's vitamin D unread.
const _plantNoVitaminD = {2710828, 169744, 171186};

/// The page's "can't matter" cases on [record] (before the fill); since
/// Run 095 U5 also cholesterol on a plant record that publishes none.
bool _explained(FdcFood record, String key) => switch (key) {
  'cholesterol' => _plantNoCholesterol.contains(record.fdcId),
  'vitamin_d' => _plantNoVitaminD.contains(record.fdcId),
  'saturated' || 'trans' => switch (_first(record.nutrientsPer100g, const [
    '204',
    '298',
  ])) {
    final fat? => fat < 0.5,
    null => false,
  },
  'fiber' || 'sugars' => switch (record.nutrientsPer100g['205']) {
    final carbs? => carbs < 1,
    null => false,
  },
  _ => false,
};

/// THE MODEL of [recipeId]'s six sums per label line, from its STORED rows
/// in `recomputeTotals`' order and conditions: a routed row by its child's
/// STORED sums × its stored share (null when the child stored none — fail
/// closed); a parts row by its parts; any other by its record
/// (`nutrientSiblings` applied). Null: the compute writes no sums.
Map<String, List<double>>? _model(SaltDatabase db, String recipeId) {
  final recipe = nutritionRecipeOf(db, recipeId)!.recipe;
  final lines = nutritionLines(recipe);
  final sums = {for (final k in _lines) k: List<double>.filled(6, 0)};
  void add(FdcFood record, double grams) {
    for (final k in _lines) {
      final s = sums[k]!;
      final base = _bases[k];
      final beta = base == null
          ? grams
          : max(
                  _first(record.nutrientsPer100g, _def(base).fdcNumbers) ?? 0,
                  0,
                ) *
                grams /
                100;
      s[1] += beta;
      final (v, borrowed) = _figure(record, k);
      if (v != null) {
        final amount = max(v, 0) * grams / 100;
        s[3] += amount;
        s[5] += grams;
        if (borrowed) {
          s[2] += amount;
          s[4] += grams;
        }
      } else if (!_explained(record, k)) {
        s[0] += beta;
      }
    }
  }

  FdcFood read(int id, IngredientLine line) {
    final own = knownFood(db, id, line: line)!;
    final sibling = nutrientSiblings[id];
    return sibling == null ? own : knownFood(db, sibling)!;
  }

  var known = true;
  for (final row in db.ingredientMatchesFor(recipeId)) {
    if (row.position >= lines.length) continue;
    if (row.status == 'skipped' || recipeChoiceHolds.contains(row.hold)) {
      continue;
    }
    if (row.childRecipeId case final child?) {
      final share = row.childShare;
      final stored = db.nutritionFor(child);
      if (share == null || stored == null) continue;
      final json = stored.lineSumsJson;
      if (json == null) {
        known = false;
        continue;
      }
      final c = jsonDecode(json) as Map<String, dynamic>;
      for (final k in _lines) {
        for (final (i, f) in _fields.indexed) {
          sums[k]![i] += ((c[k] as Map)[f] as num) * share;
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
  return known ? sums : null;
}

/// The stored six sums of [recipeId], or null.
Map<String, dynamic>? _stored(SaltDatabase db, String recipeId) =>
    switch (db.nutritionFor(recipeId)!.lineSumsJson) {
      final json? => jsonDecode(json) as Map<String, dynamic>,
      null => null,
    };

double _r4(double x) => double.parse(x.toStringAsFixed(4));

/// THE RULE AS ARITHMETIC over [sums] (a model's or the store's): the
/// GET's two shares of each line, absent at 0.
Map<String, Map<String, double>> _shares(Map<String, dynamic> sums) => {
  for (final k in _lines)
    k: {
      if (_ratio(sums, k, 'u', 'b') case final u when u > 0) 'unread_share': u,
      if (((sums[k] as Map)['a'] as num) > 0
              ? _ratio(sums, k, 'f', 'a')
              : _ratio(sums, k, 'fg', 'hg')
          case final f when f > 0)
        'filled_share': f,
    },
};

double _ratio(Map<String, dynamic> sums, String k, String top, String bottom) {
  final s = sums[k] as Map;
  final b = (s[bottom] as num).toDouble();
  return b > 0 ? _r4((s[top] as num) / b) : 0;
}

Map<String, dynamic> _asJson(Map<String, List<double>> sums) => {
  for (final MapEntry(:key, value: s) in sums.entries)
    key: {for (final (i, f) in _fields.indexed) f: s[i]},
};

/// The shares a GET body prints, per label line it holds.
Map<String, Map<String, double>> _bodyShares(Map<String, dynamic> body) => {
  for (final MapEntry(:key, :value)
      in (body['per_serving'] as Map<String, dynamic>).entries)
    if (_lines.contains(key))
      key: {
        for (final f in const ['unread_share', 'filled_share'])
          if ((value as Map)[f] case final num v) f: v.toDouble(),
      },
};

/// The GET body of [recipeId] (a recipe, or `<host>#<section title>`) as
/// the route builds it.
Map<String, dynamic> _body(SaltDatabase db, String recipeId) {
  final [host, ...rest] = recipeId.split('#');
  final recipe = db.recipeByIdOrSlug(host)!.recipe;
  return nutritionBody(
        db,
        rest.isEmpty ? recipe : routeRecipeOf(db, recipe, rest.join('#')),
        forAdmin: true,
      )
      as Map<String, dynamic>;
}

/// [file] stored and computed (its child sections first, the bulk order);
/// returns the recipe's ids, host first.
Future<List<String>> _compute(
  SaltDatabase db,
  NutritionProvider provider,
  String file,
) async {
  final host = loadCorpusRecipe(file);
  db.upsertRecipe(host, sourceSlug: 'src', contentHash: contentHashOf(host));
  final stored = db.recipeByIdOrSlug(host.id)!.recipe;
  final keys = sectionChildKeysOf(db, stored, ResolverMemo(db)).toList();
  for (final key in keys) {
    expect(
      await matchAndCompute(db, provider, nutritionRecipeOf(db, key)!.recipe),
      isNull,
    );
  }
  expect(await matchAndCompute(db, provider, stored), isNull, reason: file);
  return [host.id, ...keys];
}

(SaltDatabase, ServerConfig) _open(String name) {
  final dir = Directory.systemTemp.createTempSync('salt-v132-$name-');
  final config = ServerConfig(
    dataDir: dir.path,
    logLevel: Level.WARNING,
    trustProxy: false,
  );
  final db = SaltDatabase.open(config.dbPath)
    ..upsertSource(slug: 'src', name: 'Test', type: 'book');
  for (final MapEntry(:key, :value) in _foods.entries) {
    if (value is Map<String, dynamic>) {
      db.fdcFoodCachePut(int.parse(key), jsonEncode(value));
    }
  }
  addTearDown(() {
    db.dispose();
    dir.deleteSync(recursive: true);
  });
  return (db, config);
}

/// [method] on [route] through the real pipeline, as a signed-in admin.
Future<(int, Map<String, dynamic>)> _send(
  SaltDatabase db,
  ServerConfig config,
  Future<frog.Response> Function(frog.RequestContext) route,
  String method, {
  Map<String, Object?>? body,
  String query = '',
}) async {
  final adminId =
      db.userByUsername('admin')?.id ??
      db.createUser(username: 'admin', passwordHash: 'unused', role: 'admin');
  final pipeline = route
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
      .use(
        frog.provider<NutritionProvider>(
          (_) => FixtureProvider(pending: pendingSearches),
        ),
      )
      .use(frog.provider<ServerConfig>((_) => config))
      .use(frog.provider<SaltDatabase>((_) => db))
      .use(errorHandler())
      .use(requestIdProvider());
  final server = await frog.serve(pipeline, InternetAddress.loopbackIPv4, 0);
  final client = HttpClient();
  try {
    final request = await client.open(
      method,
      '127.0.0.1',
      server.port,
      '/$query',
    );
    request.headers
      ..contentType = ContentType.json
      ..set('X-Requested-With', csrfHeaderValue);
    if (body != null) {
      request.write(jsonEncode(body));
    }
    final response = await request.close();
    final text = await utf8.decoder.bind(response).join();
    expect(response.statusCode, HttpStatus.ok, reason: text);
    return (response.statusCode, jsonDecode(text) as Map<String, dynamic>);
  } finally {
    client.close();
    await server.close(force: true);
  }
}

/// Every food detail fails (a USDA detail outage); searches answer from the
/// recorded fixtures.
class _DetailDown implements NutritionProvider {
  _DetailDown(this.inner);

  final NutritionProvider inner;

  @override
  Future<List<FdcCandidate>> search(String query) => inner.search(query);

  @override
  Future<FdcFood?> food(int fdcId) async =>
      throw const NutritionProviderException(
        'FDC 503',
        scope: FailureScope.food,
      );
}

void main() {
  test('matcherVersion 115', () {
    // RE-PIN (fix134 batch, v134): matcherVersion 115 (was 114).
    // RE-PIN (v139 batch, 2026-12-10): matcherVersion 117 (was 116).
    // RE-PIN (v140 batch, 2026-12-11): matcherVersion 118 (was 117).
    // RE-PIN (v141 batch, 2026-12-11): matcherVersion 119 (was 118).
    // RE-PIN (v142 gate, 2026-12-12): matcherVersion 120 (was 119).
    // RE-PIN (v143 gate, 2026-12-16): matcherVersion 121 (was 120).
    // RE-PIN (v144 gate, 2026-12-16): matcherVersion 122 (was 121).
    // RE-PIN (v145 gate, 2026-12-16): matcherVersion 123 (was 122).
    // RE-PIN (v146 gate, 2026-12-16): matcherVersion 124 (was 123).
    // RE-PIN (v147 gate, 2026-12-16): matcherVersion 125 (was 124).
    // RE-PIN (v148 gate, 2026-12-17): matcherVersion 126 (was 125).
    // RE-PIN (v149 gate, 2026-12-17): matcherVersion 127 (was 126).
    // RE-PIN (v150 gate, 2026-12-17): matcherVersion 128 (was 127).
    // RE-PIN (v151 gate, 2026-12-17): matcherVersion 129 (was 128).
    // RE-PIN (v153 gate, 2026-12-17): matcherVersion 130 (was 129).
    // RE-PIN (v154 gate, 2026-12-18): matcherVersion 131 (was 130).
    // RE-PIN (v156 gate, 2026-12-28): matcherVersion 132 (was 131).
    expect(matcherVersion, 132);
  });

  test('the two consts: the 13 label lines and the four bases (the page)', () {
    expect(labelLineKeys, _lines.toSet());
    expect(lineBaseKeys, _bases);
  });

  group('the library (real recipes)', skip: skipIfNoCorpus, () {
    late SaltDatabase db;
    late ServerConfig config;
    final ids = <String, List<String>>{};

    setUpAll(() async {
      (db, config) = _open('lib');
      final provider = FixtureProvider(pending: pendingSearches);
      for (final file in _files) {
        ids[file] = await _compute(db, provider, file);
      }
    });

    String id(String file) => ids[file]!.first;
    Map<String, double> share(String recipeId, String key) =>
        _bodyShares(_body(db, recipeId))[key]!;
    double unread(String file, String key) =>
        share(id(file), key)['unread_share'] ?? 0;
    double filled(String file, String key) =>
        share(id(file), key)['filled_share'] ?? 0;

    test('P1 THE PROPERTY: on every stored id of the library (recipes and '
        'sections) the stored six sums of all 13 lines equal the model over '
        'its stored rows and records, and every GET entry carries exactly the '
        "rule's shares (key sets equal; absent ⇔ 0 after rounding)", () {
      var checked = 0;
      var keyed = 0;
      for (final recipeId in ids.values.expand((v) => v)) {
        final model = _model(db, recipeId)!;
        final stored = _stored(db, recipeId)!;
        expect(stored.keys.toSet(), _lines.toSet(), reason: recipeId);
        for (final k in _lines) {
          expect(
            (stored[k] as Map).keys.toSet(),
            _fields.toSet(),
            reason: '$recipeId $k',
          );
          for (final (i, f) in _fields.indexed) {
            final want = model[k]![i];
            expect(
              ((stored[k] as Map)[f] as num).toDouble(),
              closeTo(want, 1e-9 * max(1, want.abs())),
              reason: '$recipeId $k $f',
            );
          }
        }
        final rule = _shares(_asJson(model));
        final body = _bodyShares(_body(db, recipeId));
        for (final MapEntry(:key, :value) in body.entries) {
          expect(value, rule[key], reason: '$recipeId $key');
          keyed += value.length;
        }
        checked += 1;
      }
      expect(checked, ids.values.expand((v) => v).length);
      expect(keyed, greaterThan(0));
    });

    test('P2 one line per base, by value: trans on fat '
        '(garlic-and-olive-oil-mashed-potatoes 0.9754), saturated on fat '
        '(maryland-crab-cakes 0.0424 '
        '— 0.6453 on grams), fiber on carbs (hearty-minestrone 0.6635 — '
        'RE-PIN (v152 lane w): was 0.6935, its carrot and onions now weigh '
        'their printed cups, more of its carbs read with a fiber), sugars '
        'on carbs (best-ground-beef-chili 0.2818, the page example), a gram '
        'line (mushroom-and-leek-galette-with-gorgonzola cholesterol 0 — '
        'RE-PIN (Matcher v134, Run 095 U5): was 0.4059, its unread base all '
        'plant records, which hold no cholesterol) and a µg line on the '
        'counted grams (maryland-crab-cakes vitamin D 0.6453)', () {
      expect(unread(_mash, 'trans'), 0.9754);
      expect(unread(_crab, 'saturated'), 0.0424);
      expect(unread(_minestrone, 'fiber'), 0.6635);
      expect(unread(_chili, 'sugars'), 0.2818);
      expect(unread(_galette, 'cholesterol'), 0);
      expect(unread(_crab, 'vitamin_d'), 0.6453);
      // sugars reads 269 then 269.3 (v123): best-beef-stew's Foundation
      // records publish 269.3 alone — read on the first number only, 0.4622.
      expect(unread(_stew, 'sugars'), 0);
    });

    test('the parts arm reads the record before the fill: '
        'fluffy-yellow-layer-cake…|9 "6 large egg yolks plus 3 large egg '
        'whites" counts the '
        'yolk 748236, whose cholesterol is borrowed (panelFills ← 172184), '
        "so P1's model reads that part's borrowed figure", () {
      final row = db
          .ingredientMatchesFor(id(_fluffy))
          .singleWhere((r) => r.position == 9);
      final parts = {for (final p in partsOf(row.parts)) p.fdcId: p.grams};
      expect(parts.keys, [748236, 747997]);
      expect(panelFills[748236]!.numbers.containsKey('601'), isTrue);
      // P1 walks this row by its parts, each on its record before the fill.
      expect(_model(db, id(_fluffy)), isNotNull);
    });

    test("P3 the can't-matter cases: classic-cranberry-sauce trans 0 (0.5895 "
        'without R1); kimchi-bokkeumbap-kimchi-fried-rice trans 0.9026 (a '
        'record at exactly 0.5 g fat is NOT exempt: 0.8863 under <=); '
        'chicken-fried-steaks fiber 0 (0.0514 without R2)', () {
      expect(share(id(_cranberry), 'trans'), isEmpty);
      // RE-PIN (lane G, v147): was 0.9024 — the gim sheet (2.5 g of
      // 2709988, 4.01 g fat a 100 g, no trans number) adds 0.10025 g of
      // unread fat: (52.3441 + 0.1003) / (58.0036 + 0.1003) = 0.9026.
      expect(unread(_kimchi, 'trans'), 0.9026);
      expect(unread(_steaks, 'fiber'), 0);
      // RE-PIN (since v144, 2026-12-16, lane A, the owner's ruling "Same
      // share"): the flour's cayenne counts at the flour's share .2402 (0.23 ->
      // 0.05 g), so the fiber the panel fills is a larger share (this test's
      // compute): was 0.5789.
      expect(filled(_steaks, 'fiber'), 0.5835);
    });

    test('P4 FNDDS counts as missing: classic-chicken-noodle-soup trans 0.9060 '
        '— its 2710180 "Vegetable oil, NFS" (Survey (FNDDS)) publishes no 605 '
        'and its fat is unread', () {
      final rows = db.ingredientMatchesFor(id(_noodle));
      final oil = rows.singleWhere((r) => r.fdcId == 2710180);
      final record = knownFood(db, 2710180)!;
      expect(record.dataType, 'Survey (FNDDS)');
      expect(record.nutrientsPer100g.containsKey('605'), isFalse);
      expect(record.nutrientsPer100g['204'], greaterThan(0.5));
      expect(oil.grams, greaterThan(0));
      expect(unread(_noodle, 'trans'), 0.9060);
    });

    test('P5 ROUTED: peruvian-roast-chicken-with-garlic-and-lime trans 0.6209 '
        'through its section "Spicy Mayonnaise" (row 12, share 1.0; the '
        "section's own 0.9772); × share — "
        'boiled-potatoes-with-black-olive-tapenade fiber filled 0.8955; '
        'every key, also one the child lacks — '
        'nasi-goreng trans 0.7897; the routed sums at all — guay-tiew trans '
        '0.7805', () {
      final routed = db
          .ingredientMatchesFor(id(_peruvian))
          .singleWhere((r) => r.position == 12);
      expect(routed.childRecipeId, '${id(_peruvian)}#Spicy Mayonnaise');
      expect(routed.childShare, 1.0);
      expect(unread(_peruvian, 'trans'), 0.6209);
      expect(
        share('${id(_peruvian)}#Spicy Mayonnaise', 'trans')['unread_share'],
        0.9772,
      );
      expect(filled(_tapenade, 'fiber'), 0.8955);
      expect(unread(_nasi, 'trans'), 0.7897);
      // RE-PIN (Matcher v149, 2026-12-17): the 4 g more of Thai chiles "for
      // serving" carry read fat (this test's compute): was 0.7808.
      expect(unread(_guay, 'trans'), 0.7805);
    });

    test('P9 the braise base: grilled-rack-of-lamb trans 0.9994 on the fat '
        'BEFORE the deduction (1.6631 on the stored fat); berry-granita '
        'cholesterol and vitamin D filled 0.1544 by the zero-line fallback (a '
        'is 0); one-hour-broiled-chicken-and-pan-sauce saturated: f / a below '
        '0.00005 → NO filled_share', () {
      expect(unread(_lamb, 'trans'), 0.9994);
      final lamb = _stored(db, id(_lamb))!['trans'] as Map;
      final fat =
          (jsonDecode(db.nutritionFor(id(_lamb))!.totalsJson!) as Map)['fat']
              as num;
      expect(_r4((lamb['u'] as num) / fat), 1.6631);
      for (final k in ['cholesterol', 'vitamin_d']) {
        final s = _stored(db, id(_granita))![k] as Map;
        expect(s['a'], 0.0, reason: k);
        expect(filled(_granita, k), 0.1544, reason: k);
      }
      final sat = _stored(db, id(_broiled))!['saturated'] as Map;
      expect(sat['f'] as num, closeTo(0.0020292, 1e-7));
      expect(sat['a'] as num, closeTo(48.4958850864, 1e-9));
      expect(
        share(id(_broiled), 'saturated').containsKey('filled_share'),
        isFalse,
      );
    });

    test(
      "P10 the base's max(·, 0): filipino-chicken-adobo fiber and sugars "
      'unread 0.3877 (row 0 on Foundation 2727567, carbohydrate below zero, '
      'adds 0 to b — 0.4121 without the max); '
      'roasted-bone-in-chicken-breasts (2727569) fiber / sugars b = 0.0, never negative',
      () {
        expect(
          db
              .ingredientMatchesFor(id(_adobo))
              .singleWhere((r) => r.position == 0)
              .fdcId,
          2727567,
        );
        expect(knownFood(db, 2727567)!.nutrientsPer100g['205'], lessThan(0));
        expect(unread(_adobo, 'fiber'), 0.3877);
        expect(unread(_adobo, 'sugars'), 0.3877);
        for (final k in ['fiber', 'sugars']) {
          expect((_stored(db, id(_breasts))![k] as Map)['b'], 0.0, reason: k);
        }
      },
    );

    test('P6 the serving-count PUT (the real route) at 1 and at stored + 1 on '
        'best-ground-beef-chili: line_sums and both share keys byte-identical '
        "before and after, the PUT's own body too; the section body "
        '(?section=) carries them — peruvian\'s "Spicy Mayonnaise"', () async {
      final chili = id(_chili);
      final sums = db.nutritionFor(chili)!.lineSumsJson;
      final before = _bodyShares(_body(db, chili));
      final stored = db.nutritionFor(chili)!.servingBasis!;
      for (final n in [1, stored + 1]) {
        final (_, put) = await _send(
          db,
          config,
          (c) => basis_route.onRequest(c, chili),
          'PUT',
          body: {'serving_basis': n},
        );
        expect(db.nutritionFor(chili)!.servingBasis, n);
        expect(db.nutritionFor(chili)!.lineSumsJson, sums);
        expect(_bodyShares(put), before, reason: 'PUT body at $n');
        expect(_bodyShares(_body(db, chili)), before, reason: 'GET at $n');
      }
      final (_, section) = await _send(
        db,
        config,
        (c) => basis_route.onRequest(c, id(_peruvian)),
        'GET',
        query: '?section=${Uri.encodeQueryComponent('Spicy Mayonnaise')}',
      );
      expect(
        _bodyShares(section),
        _shares(_stored(db, '${id(_peruvian)}#Spicy Mayonnaise')!),
      );
      expect(_bodyShares(section)['trans']!['unread_share'], 0.9772);
    });
  });

  test(
    "P5 FAIL CLOSED (SYNTHESIZED stored state: the routed child's "
    'line_sums set NULL, a state no compute writes on the replay): the '
    "parent's next compute writes NULL and its GET carries no share key; "
    'the child recomputed, the parent writes its sums again',
    skip: skipIfNoCorpus,
    () async {
      final (db, config) = _open('closed');
      final [host, ...sections] = await _compute(
        db,
        FixtureProvider(pending: pendingSearches),
        _peruvian,
      );
      final child = '$host#Spicy Mayonnaise';
      expect(sections, contains(child));
      final sums = db.nutritionFor(host)!.lineSumsJson;
      expect(sums, isNotNull);
      sqlite3.open(config.dbPath)
        ..execute(
          'UPDATE recipe_nutrition SET line_sums = NULL WHERE recipe_id = ?',
          [child],
        )
        ..dispose();
      expect(_model(db, host), isNull);
      expect(recomputeTotals(db, db.recipeByIdOrSlug(host)!.recipe), isTrue);
      expect(db.nutritionFor(host)!.lineSumsJson, isNull);
      // The stored per_serving verbatim: every entry, no share key.
      expect(
        _body(db, host)['per_serving'],
        jsonDecode(db.nutritionFor(host)!.nutrientsJson),
      );
      expect(recomputeTotals(db, nutritionRecipeOf(db, child)!.recipe), isTrue);
      expect(recomputeTotals(db, db.recipeByIdOrSlug(host)!.recipe), isTrue);
      expect(db.nutritionFor(host)!.lineSumsJson, sums);
    },
  );

  test(
    'P3 the R2 bound `< 1` (SYNTHESIZED record, stated: no lacking record '
    'on disk sits at exactly 1 g carbohydrate): chicken-fried-steaks|7 '
    '"6 (5-ounce) cube steaks…" alone on its real detail 2646173 (no 291, '
    'no 269 / 269.3) with 205 set to 1.0 reads fiber and sugars as missing '
    '(u = b); at 0.99 they are explained (u = 0)',
    skip: skipIfNoCorpus,
    () async {
      final r = loadCorpusRecipe(_steaks);
      final line = nutritionLines(r)[7];
      final one = r.copyWith(
        ingredients: [
          IngredientGroup(items: [line]),
        ],
        subsections: const [],
      );
      for (final (carbs, missing) in [(1.0, true), (0.99, false)]) {
        final (db, _) = _open('r2');
        final detail =
            jsonDecode(jsonEncode(_foods['2646173'])) as Map<String, dynamic>;
        final n = detail['nutrients'] as Map<String, dynamic>;
        expect(n.containsKey('291'), isFalse);
        expect(n.containsKey('269') || n.containsKey('269.3'), isFalse);
        n['205'] = carbs;
        db
          ..fdcFoodCachePut(2646173, jsonEncode(detail))
          ..upsertRecipe(
            one,
            sourceSlug: 'src',
            contentHash: contentHashOf(one),
          );
        expect(
          await matchAndCompute(
            db,
            FixtureProvider(pending: pendingSearches),
            one,
          ),
          isNull,
        );
        final row = db.ingredientMatchesFor(one.id).single;
        expect(row.fdcId, 2646173);
        final sums = _stored(db, one.id)!;
        for (final k in ['fiber', 'sugars']) {
          final s = sums[k] as Map;
          expect(s['b'] as num, closeTo(carbs * row.grams! / 100, 1e-9));
          expect(s['u'], missing ? s['b'] : 0.0, reason: '$carbs $k');
        }
      }
    },
  );

  test(
    "P7 a person's decision through the real PUT — a Confirm (paella|3 "
    'the garlic), a pick of another record (paella|2 the olive oil → '
    '2710180 "Vegetable oil, NFS"), a skip (paella|15 the peas), typed grams '
    '(paella|8 the tomatoes, 200 g) — writes line_sums equal to a following '
    "full matchAndCompute's and to the model; a re-match under a detail "
    'outage (SYNTHESIZED: the food cache emptied, every detail failing) '
    'keeps the rule',
    skip: skipIfNoCorpus,
    () async {
      final (db, config) = _open('paella');
      final provider = FixtureProvider(pending: pendingSearches);
      final [paella] = await _compute(db, provider, _paella);
      final recipe = db.recipeByIdOrSlug(paella)!.recipe;
      final lines = nutritionLines(recipe);
      for (final (pos, body, status) in [
        (3, <String, Object?>{'confirmed': true}, 'confirmed'),
        (2, <String, Object?>{'fdc_id': 2710180}, 'overridden'),
        (15, <String, Object?>{'skipped': true}, 'skipped'),
        (8, <String, Object?>{'grams': 200}, 'overridden'),
      ]) {
        await _send(
          db,
          config,
          (c) => match_route.onRequest(c, paella, '$pos'),
          'PUT',
          body: {'raw': lines[pos].raw, ...body},
        );
        final row = db
            .ingredientMatchesFor(paella)
            .singleWhere((r) => r.position == pos);
        expect(row.status, status, reason: '$pos');
        final written = db.nutritionFor(paella)!.lineSumsJson;
        expect(
          _stored(db, paella),
          _asJson(_model(db, paella)!).map(
            (k, v) => MapEntry(k, {
              for (final f in _fields)
                f: closeTo(
                  (v as Map)[f] as double,
                  1e-9 * max(1, (v[f] as double).abs()),
                ),
            }),
          ),
          reason: '$pos',
        );
        expect(
          await matchAndCompute(
            db,
            provider,
            db.recipeByIdOrSlug(paella)!.recipe,
          ),
          isNull,
        );
        expect(db.nutritionFor(paella)!.lineSumsJson, written, reason: '$pos');
      }
      // The sums are written in the totals' own write: each line's `a` IS its
      // stored total (paella braises nothing) — before and after the outage.
      void sameWrite(String when) {
        final row = db.nutritionFor(paella)!;
        final totals = jsonDecode(row.totalsJson!) as Map<String, dynamic>;
        final sums = jsonDecode(row.lineSumsJson!) as Map<String, dynamic>;
        for (final k in _lines) {
          final t = (totals[k] as num? ?? 0).toDouble();
          expect(
            (sums[k] as Map)['a'] as num,
            closeTo(t, 1e-9 * max(1, t)),
            reason: '$when $k',
          );
        }
      }

      sameWrite('before');
      final before = db.nutritionFor(paella)!.totalsJson;
      sqlite3.open(config.dbPath)
        ..execute('DELETE FROM fdc_food_cache')
        ..dispose();
      await matchAndCompute(
        db,
        _DetailDown(provider),
        db.recipeByIdOrSlug(paella)!.recipe,
      );
      expect(db.nutritionFor(paella)!.totalsJson, isNot(before));
      sameWrite('after the outage');
    },
  );

  test(
    'P8 migration 024 on a row stored before it (SYNTHESIZED: the column '
    'dropped, user_version 23, on a real computed database): the column '
    'added NULL, the GET without share keys; the next compute writes it',
    skip: skipIfNoCorpus,
    () async {
      final (db, config) = _open('mig');
      final [chili] = await _compute(
        db,
        FixtureProvider(pending: pendingSearches),
        _chili,
      );
      final sums = db.nutritionFor(chili)!.lineSumsJson;
      expect(sums, isNotNull);
      db.dispose();
      sqlite3.open(config.dbPath)
        ..execute('ALTER TABLE recipe_nutrition DROP COLUMN line_sums')
        // RE-PIN (typed-in nutrition, 2026-12-22): 025's table dropped too
        // (else its CREATE TABLE meets it at the reopen).
        ..execute('DROP TABLE typed_foods')
        // RE-PIN (the eaten part, 2026-12-26): and 026's column.
        ..execute('ALTER TABLE ingredient_matches DROP COLUMN eaten_part')
        // RE-PIN (the eaten part, 2026-12-27): and 027's.
        ..execute('ALTER TABLE ingredient_matches DROP COLUMN apps_food')
        ..execute('PRAGMA user_version = 23')
        ..dispose();
      final again = SaltDatabase.open(config.dbPath);
      addTearDown(again.dispose);
      final raw = sqlite3.open(config.dbPath);
      addTearDown(raw.dispose);
      // RE-PIN (typed-in nutrition, 2026-12-22): migration 025 (typed_foods) —
      // was 24.
      // RE-PIN (the eaten part, 2026-12-26): migration 026 (eaten_part) — was
      // 25.
      // RE-PIN (the eaten part, 2026-12-27): migration 027 — was 26.
      expect(migrations, hasLength(27));
      expect(raw.select('PRAGMA user_version').first.columnAt(0), 27);
      final cols = {
        for (final c in raw.select('PRAGMA table_info(recipe_nutrition)'))
          c['name']: (c['type'], c['notnull'], c['dflt_value']),
      };
      expect(cols['line_sums'], ('TEXT', 0, null));
      expect(again.nutritionFor(chili)!.lineSumsJson, isNull);
      // The stored per_serving verbatim: every entry, no share key.
      expect(
        _body(again, chili)['per_serving'],
        jsonDecode(again.nutritionFor(chili)!.nutrientsJson),
      );
      expect(
        recomputeTotals(again, again.recipeByIdOrSlug(chili)!.recipe),
        isTrue,
      );
      expect(again.nutritionFor(chili)!.lineSumsJson, sums);
    },
  );

  // THE OWNER GATE'S PINS (2026-11-28), each a mutant the batch's tests let
  // live.
  test(
    'P5 (owner gate) FAIL CLOSED whatever the order (SYNTHESIZED stored '
    "state, as P5's): pupusas-with-quick-salsa-and-curtido routes TWO "
    'sections, Quick Salsa (row 6) then Curtido (row 7) — either one with '
    "NULL line_sums makes the parent's NULL, the first also while the one "
    'counted after it holds its sums',
    skip: skipIfNoCorpus,
    () async {
      final (db, config) = _open('order');
      final [host, ...sections] = await _compute(
        db,
        FixtureProvider(pending: pendingSearches),
        _pupusas,
      );
      final salsa = '$host#Quick Salsa';
      final curtido = '$host#Curtido';
      expect(sections, [salsa, curtido]);
      expect(
        [
          for (final r in db.ingredientMatchesFor(host))
            if (r.childRecipeId != null)
              (r.position, r.childRecipeId, r.childShare),
        ],
        [(6, salsa, 1.0), (7, curtido, 1.0)],
      );
      final sums = db.nutritionFor(host)!.lineSumsJson;
      expect(sums, isNotNull);
      for (final child in [salsa, curtido]) {
        sqlite3.open(config.dbPath)
          ..execute(
            'UPDATE recipe_nutrition SET line_sums = NULL WHERE recipe_id = ?',
            [child],
          )
          ..dispose();
        expect(recomputeTotals(db, db.recipeByIdOrSlug(host)!.recipe), isTrue);
        expect(db.nutritionFor(host)!.lineSumsJson, isNull, reason: child);
        expect(
          _body(db, host)['per_serving'],
          jsonDecode(db.nutritionFor(host)!.nutrientsJson),
          reason: child,
        );
        expect(
          recomputeTotals(db, nutritionRecipeOf(db, child)!.recipe),
          isTrue,
        );
        expect(recomputeTotals(db, db.recipeByIdOrSlug(host)!.recipe), isTrue);
        expect(db.nutritionFor(host)!.lineSumsJson, sums, reason: child);
      }
    },
  );

  test(
    'Q4 (owner gate) the smallest share the GET prints: '
    'espinacas-con-garbanzos Total Sugars — 0.0286 g of 353.44 g of '
    'carbohydrate lists no sugars, u / b = 0.0000809, which rounds UP to '
    'unread_share 0.0001 (a key present: the rounded value is above 0)',
    skip: skipIfNoCorpus,
    () async {
      final (db, _) = _open('smallest');
      final [host, ...] = await _compute(
        db,
        FixtureProvider(pending: pendingSearches),
        _espinacas,
      );
      final sugars = _stored(db, host)!['sugars'] as Map<String, dynamic>;
      expect(sugars['u'], closeTo(0.028599375, 1e-9));
      expect(sugars['b'], closeTo(353.436727728685, 1e-6));
      expect(_bodyShares(_body(db, host))['sugars'], {
        'unread_share': 0.0001,
        'filled_share': 0.4194,
      });
    },
  );

  test(
    'P5 (owner gate) ROUTED, the child PARTIAL: a pick of 173468 "Salt, '
    'table" through the real PUT on row 1 (twelve chiles, counted by the '
    'piece) of '
    'thai-green-curry-with-chicken-broccoli-and-mushrooms#Green Curry Paste '
    'stores no grams, the section reads partial, and its host adds '
    "the section's six sums × the share all the same: the host's stored "
    "sums are the model's, its unread shares trans 0.9299, fiber 0.2480 and "
    'sugars 0.2759 (0.9267, 0.2205 and 0.2453 before the pick)',
    skip: skipIfNoCorpus,
    () async {
      final (db, config) = _open('partial');
      final [host, paste] = await _compute(
        db,
        FixtureProvider(pending: pendingSearches),
        _thai,
      );
      expect(paste, '$host#Green Curry Paste');
      Map<String, double?> unread() => {
        for (final k in const ['trans', 'fiber', 'sugars'])
          k: _bodyShares(_body(db, host))[k]!['unread_share'],
      };
      expect(db.nutritionFor(paste)!.status, 'complete');
      expect(unread(), {'trans': 0.9267, 'fiber': 0.2205, 'sugars': 0.2453});
      final chiles = nutritionLines(nutritionRecipeOf(db, paste)!.recipe)[1];
      expect(chiles.raw, startsWith('12 fresh green Thai, serrano, or jala'));
      await _send(
        db,
        config,
        (c) => match_route.onRequest(c, host, '1'),
        'PUT',
        body: {'raw': chiles.raw, 'fdc_id': 173468},
        query: '?section=${Uri.encodeQueryComponent('Green Curry Paste')}',
      );
      final picked = db
          .ingredientMatchesFor(paste)
          .singleWhere((r) => r.position == 1);
      expect(
        (picked.status, picked.fdcId, picked.grams),
        ('overridden', 173468, null),
      );
      expect(db.nutritionFor(paste)!.status, 'partial');
      final routed = db
          .ingredientMatchesFor(host)
          .singleWhere((r) => r.childRecipeId == paste);
      expect((routed.position, routed.childShare), (1, 1.0));
      expect(db.nutritionFor(host)!.status, 'partial');
      expect(
        _stored(db, host),
        _asJson(_model(db, host)!).map(
          (k, v) => MapEntry(k, {
            for (final f in _fields)
              f: closeTo(
                (v as Map)[f] as double,
                1e-9 * max(1, (v[f] as double).abs()),
              ),
          }),
        ),
      );
      expect(unread(), {'trans': 0.9299, 'fiber': 0.2480, 'sugars': 0.2759});
    },
  );

  test(
    'P2 (owner gate) NO BASE FIGURE: a pick of 746775 "Salt, table, '
    'iodized" — a record that lists no fat and no carbohydrate — through '
    'the real PUT on row 1 of roasted-bone-in-chicken-breasts counts its '
    '4.499980737 g (1½ teaspoons of kosher salt at its density, 0.60865 g '
    "a mL — RE-PIN (PG1 batch, v133): was 9.15 g at the record's 6.1 g "
    'a teaspoon) and adds '
    'NOTHING to the fat or the carbohydrate base: Dietary Fiber and Total '
    'Sugars keep u 0 and b 0 and no unread_share, the stored sums are the '
    "model's, and Total Fat, a line weighed in grams, reads unread_share "
    '0.0048 (4.49998 g of 941.56 g; none before the pick)',
    skip: skipIfNoCorpus,
    () async {
      final (db, config) = _open('nobase');
      final [id] = await _compute(
        db,
        FixtureProvider(pending: pendingSearches),
        _breasts,
      );
      expect(
        ((_foods['746775'] as Map)['nutrients'] as Map).keys
            .toSet()
            .intersection(const {'204', '298', '205'}),
        isEmpty,
      );
      Map<String, double> shares(String k) => _bodyShares(_body(db, id))[k]!;
      expect(shares('fat').containsKey('unread_share'), isFalse);
      final salt = nutritionLines(nutritionRecipeOf(db, id)!.recipe)[1];
      expect(salt.raw, '1½ teaspoons kosher salt');
      await _send(
        db,
        config,
        (c) => match_route.onRequest(c, id, '1'),
        'PUT',
        body: {'raw': salt.raw, 'fdc_id': 746775},
      );
      final picked = db
          .ingredientMatchesFor(id)
          .singleWhere((r) => r.position == 1);
      expect(
        (picked.status, picked.fdcId, picked.hold),
        ('overridden', 746775, null),
      );
      // RE-PIN (PG1 batch, v133): was closeTo(9.15, 1e-9), `portion`.
      expect(picked.gramSource, 'density');
      expect(picked.grams, closeTo(4.499980737, 1e-9));
      final stored = _stored(db, id)!;
      for (final k in const ['fiber', 'sugars']) {
        final s = stored[k] as Map<String, dynamic>;
        expect((s['u'], s['b']), (0.0, 0.0), reason: k);
        expect(shares(k).containsKey('unread_share'), isFalse, reason: k);
      }
      expect(
        stored,
        _asJson(_model(db, id)!).map(
          (k, v) => MapEntry(k, {
            for (final f in _fields)
              f: closeTo(
                (v as Map)[f] as double,
                1e-9 * max(1, (v[f] as double).abs()),
              ),
          }),
        ),
      );
      // RE-PIN (PG1 batch, v133): was 0.0097 (9.15 g of 946.21 g).
      expect(shares('fat')['unread_share'], 0.0048);
    },
  );
}
