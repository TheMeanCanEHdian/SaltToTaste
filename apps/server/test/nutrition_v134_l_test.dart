// Matcher v134, group L (Run 095/096 — the label's figures; matcherVersion
// 114 → 115 is group W's): U4 a label line that has a base and no entry,
// U5 cholesterol on the plant records that publish none, U6 the % Daily
// Value rounded once, U7 a serving-basis change moves no `computed_at`.
// (U9 is a docs sentence: API.md, no code.)
//
// Real corpus recipes over the recorded real FDC answers (FixtureProvider),
// the food cache seeded with every foods.json detail (the v132 harness).
// Each pinned figure was run on this tree and, with the item's candidate
// patch reversed, on the base (the base value is quoted in each title).
// SYNTHESIZED: nothing.

import 'dart:convert';
import 'dart:io';

import 'package:dart_frog/dart_frog.dart' as frog;
import 'package:logging/logging.dart';
import 'package:salt_server/src/config.dart';
import 'package:salt_server/src/db/salt_database.dart';
import 'package:salt_server/src/handlers/nutrition_handlers.dart';
import 'package:salt_server/src/middleware/auth.dart';
import 'package:salt_server/src/middleware/error_handler.dart';
import 'package:salt_server/src/middleware/request_context.dart';
import 'package:salt_server/src/nutrition/engine.dart';
import 'package:salt_server/src/nutrition/nutrients.dart';
import 'package:salt_server/src/nutrition/provider.dart';
import 'package:salt_server/src/services/recipe_health.dart';
import 'package:test/test.dart';

import '../routes/api/v1/recipes/[id]/nutrition/index.dart' as basis_route;
import 'support/corpus.dart';
import 'support/fdc_fixtures.dart';

const _steakTips = '0583-grilled-steak-tips.yaml';
const _champagne = '1155-champagne-cocktail.yaml';
const _nasi = '0523-nasi-goreng-indonesian-style-fried-rice.yaml';
const _potatoes = '0690-best-baked-potatoes.yaml';
const _galette = '0442-mushroom-and-leek-galette-with-gorgonzola.yaml';
const _soup = '0017-creamy-mushroom-soup.yaml';
const _asparagus = '0666-stir-fried-asparagus-with-shiitake-mushrooms.yaml';
const _tatin = '1005-30-minute-tarte-tatin.yaml';
const _strata = '0743-breakfast-strata-with-spinach-and-gruyere.yaml';
const _dough = '0975-foolproof-all-butter-dough-for-single-crust-pie.yaml';
const _peach = '1006-peach-tarte-tatin.yaml';

/// The library the tests compute (each recipe's sections first; the dough
/// before the tarte tatin that routes to it).
const _files = [
  _steakTips, _champagne, _nasi, _potatoes, _galette, _soup, _asparagus, //
  _tatin, _strata, _dough, _peach,
];

/// The 13 label lines, written here (never read from `labelLineKeys`).
const _lines = [
  'fat', 'saturated', 'trans', 'cholesterol', 'sodium', 'carbs', 'fiber', //
  'sugars', 'protein', 'vitamin_d', 'calcium', 'iron', 'potassium',
];

/// U5's twelve plant records and v150's two (pearled farro, red leaf
/// lettuce), written here (never read from the engine).
const _plants = {
  748608, 1999628, 2727583, 2747662, 173745, 172241, //
  2747675, 2644281, 171186, 2261420, 747430, 2003586,
  2710828, 2346390,
};

final Map<String, dynamic> _foods =
    jsonDecode(File('test/fixtures/fdc/foods.json').readAsStringSync())
        as Map<String, dynamic>;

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
  final dir = Directory.systemTemp.createTempSync('salt-v134l-$name-');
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

Map<String, dynamic> _perServing(Map<String, dynamic> body) =>
    body['per_serving'] as Map<String, dynamic>;

/// The STORED label (`nutrients`) of [recipeId].
Map<String, dynamic> _stored(SaltDatabase db, String recipeId) =>
    jsonDecode(db.nutritionFor(recipeId)!.nutrientsJson)
        as Map<String, dynamic>;

/// The stored six sums of [key] on [recipeId].
Map<String, dynamic> _sums(SaltDatabase db, String recipeId, String key) =>
    (jsonDecode(db.nutritionFor(recipeId)!.lineSumsJson!)
            as Map<String, dynamic>)[key]
        as Map<String, dynamic>;

double _unread(SaltDatabase db, String recipeId, String key) {
  final s = _sums(db, recipeId, key);
  final b = (s['b'] as num).toDouble();
  return b > 0 ? double.parse(((s['u'] as num) / b).toStringAsFixed(4)) : 0;
}

/// The serving-basis PUT through the real route and pipeline, as an admin.
Future<Map<String, dynamic>> _put(
  SaltDatabase db,
  ServerConfig config,
  String recipeId,
  int basis,
) async {
  final adminId =
      db.userByUsername('admin')?.id ??
      db.createUser(username: 'admin', passwordHash: 'unused', role: 'admin');
  final pipeline =
      ((frog.RequestContext c) => basis_route.onRequest(c, recipeId))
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
    final request = await client.open('PUT', '127.0.0.1', server.port, '/');
    request.headers
      ..contentType = ContentType.json
      ..set('X-Requested-With', csrfHeaderValue);
    request.write(jsonEncode({'serving_basis': basis}));
    final response = await request.close();
    final text = await utf8.decoder.bind(response).join();
    expect(response.statusCode, HttpStatus.ok, reason: text);
    return jsonDecode(text) as Map<String, dynamic>;
  } finally {
    client.close();
    await server.close(force: true);
  }
}

void main() {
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

    // ---------------------------------------------------------------- U4
    test('U4: grilled-steak-tips — no counted record publishes Trans Fat or '
        'Vitamin D, both with a base: the GET gives each an entry at amount '
        '0 with its share (base: no entry), the stored label still lacks '
        'both (GET-only)', () {
      final ps = _perServing(_body(db, id(_steakTips)));
      expect(ps['trans'], {
        'label': 'Trans Fat',
        'amount': 0.0,
        'unit': 'g',
        'unread_share': 1.0,
      });
      expect(ps['vitamin_d'], {
        'label': 'Vitamin D',
        'amount': 0.0,
        'unit': 'µg',
        'dv_percent': 0.0,
        'unread_share': 1.0,
      });
      final stored = _stored(db, id(_steakTips));
      expect(stored.containsKey('trans'), isFalse);
      expect(stored.containsKey('vitamin_d'), isFalse);
    });

    test('U4: champagne-cocktail — Trans Fat has a base but every fat it '
        "counts is a can't-matter one (under 0.5 g per 100 g): the entry at "
        'amount 0 carries NO share (base: no entry)', () {
      expect(_sums(db, id(_champagne), 'trans')['b'], greaterThan(0));
      expect(_sums(db, id(_champagne), 'trans')['u'], 0);
      expect(_perServing(_body(db, id(_champagne)))['trans'], {
        'label': 'Trans Fat',
        'amount': 0.0,
        'unit': 'g',
      });
    });

    test('U4: the section body (?section=) and the serving-basis PUT body '
        'carry it — nasi-goreng#Faux Leftover Rice Trans Fat (unread 1.0); '
        'grilled-steak-tips through the real PUT at its own basis', () async {
      final section = '${id(_nasi)}#Faux Leftover Rice';
      expect(ids[_nasi], contains(section));
      expect(_perServing(_body(db, section))['trans'], {
        'label': 'Trans Fat',
        'amount': 0.0,
        'unit': 'g',
        'unread_share': 1.0,
      });
      final basis = db.nutritionFor(id(_steakTips))!.servingBasis!;
      final body = await _put(db, config, id(_steakTips), basis);
      expect((_perServing(body)['trans'] as Map)['amount'], 0.0);
      expect((_perServing(body)['vitamin_d'] as Map)['amount'], 0.0);
      expect(
        _perServing(body).keys.toSet(),
        _perServing(_body(db, id(_steakTips))).keys.toSet(),
      );
    });

    test('U4 NEIGHBOURS: on every stored id of the library a GET entry is '
        'the stored entry plus its shares, and a line the stored label lacks '
        'is drawn exactly when its base is above 0 — best-baked-potatoes '
        '(0/0, nothing counted) gains none of its absent lines', () {
      var gained = 0;
      for (final recipeId in ids.values.expand((v) => v)) {
        final stored = _stored(db, recipeId);
        final ps = _perServing(_body(db, recipeId));
        for (final MapEntry(:key, :value) in stored.entries) {
          final got = Map<String, dynamic>.of(ps[key] as Map<String, dynamic>)
            ..remove('unread_share')
            ..remove('filled_share');
          expect(got, value, reason: '$recipeId $key');
        }
        for (final k in _lines) {
          if (stored.containsKey(k)) continue;
          final b = (_sums(db, recipeId, k)['b'] as num).toDouble();
          expect(ps.containsKey(k), b > 0, reason: '$recipeId $k');
          if (b > 0) gained++;
        }
        expect(
          ps.keys.toSet().difference(stored.keys.toSet()),
          everyElement(isIn(_lines)),
          reason: recipeId,
        );
      }
      expect(gained, greaterThan(0));
      final potatoes = _perServing(_body(db, id(_potatoes)));
      expect(potatoes.keys.where(_lines.contains), isEmpty);
    });

    // ---------------------------------------------------------------- U5
    test(
      'U5: a plant record publishes no cholesterol and holds none — '
      'mushroom-and-leek-galette-with-gorgonzola cholesterol unread 0 '
      '(base 0.4059), creamy-mushroom-soup#Sautéed Wild Mushrooms 0 (base '
      '0.8888), stir-fried-asparagus-with-shiitake-mushrooms 0 (base '
      '0.2619, drawn "not known"); the GET prints no unread_share on the line',
      () {
        final soup = '${id(_soup)}#Sautéed Wild Mushrooms';
        expect(ids[_soup], contains(soup));
        for (final recipeId in [id(_galette), soup, id(_asparagus)]) {
          expect(_unread(db, recipeId, 'cholesterol'), 0, reason: recipeId);
          expect(
            (_perServing(_body(db, recipeId))['cholesterol'] as Map)
                .containsKey(
                  'unread_share',
                ),
            isFalse,
            reason: recipeId,
          );
        }
        // The three count a record of the set (the cause, on their rows).
        for (final recipeId in [id(_galette), soup, id(_asparagus)]) {
          expect(
            db
                .ingredientMatchesFor(recipeId)
                .where((r) => (r.grams ?? 0) > 0 && _plants.contains(r.fdcId)),
            isNotEmpty,
            reason: recipeId,
          );
        }
      },
    );

    test('U5 NEIGHBOURS: the rule is cholesterol only — grilled-steak-tips '
        'Vitamin D stays unread 1.0 (an animal food holds it: STATED, not '
        'built); the galette keeps every other line unread as it was (trans '
        '0.2809)', () {
      expect(_unread(db, id(_steakTips), 'vitamin_d'), 1.0);
      expect(_unread(db, id(_galette), 'trans'), 0.2809);
    });

    // ---------------------------------------------------------------- U6
    test('U6: the % Daily Value is rounded ONCE, to a whole number — '
        '30-minute-tarte-tatin Total Fat 34.68 g a serving (44.46 %): '
        'dv_percent 44.0 (base 44.5, which the app printed 45%)', () {
      final fat = _stored(db, id(_tatin))['fat'] as Map<String, dynamic>;
      expect(fat['amount'], 34.68);
      expect(fat['dv_percent'], 44.0);
      expect(
        (_perServing(_body(db, id(_tatin)))['fat'] as Map)['dv_percent'],
        44.0,
      );
    });

    test('U6 THE PROPERTY: on every stored id of the library every '
        'dv_percent is the whole number nearest (half away from zero) to '
        'total ÷ basis ÷ daily value × 100 from the STORED totals, and every '
        'amount is still total ÷ basis to 2 places (the neighbour: amounts '
        'do not move)', () {
      var checked = 0;
      for (final recipeId in ids.values.expand((v) => v)) {
        final n = db.nutritionFor(recipeId)!;
        final totals = jsonDecode(n.totalsJson!) as Map<String, dynamic>;
        final basis = n.servingBasis!;
        for (final MapEntry(:key, :value)
            in (jsonDecode(n.nutrientsJson) as Map<String, dynamic>).entries) {
          final e = value as Map<String, dynamic>;
          final total = (totals[key] as num).toDouble();
          expect(
            e['amount'],
            double.parse((total / basis).toStringAsFixed(2)),
            reason: '$recipeId $key',
          );
          final dv = nutrientDefs.singleWhere((d) => d.key == key).dailyValue;
          if (dv == null) {
            expect(e.containsKey('dv_percent'), isFalse);
            continue;
          }
          expect(
            e['dv_percent'],
            (total / basis / dv * 100).round().toDouble(),
            reason: '$recipeId $key',
          );
          checked++;
        }
      }
      expect(checked, greaterThan(100));
    });

    // ---------------------------------------------------------------- U7
    test("U7: a sub-recipe's serving-basis PUT leaves its parents fresh — "
        'foolproof-all-butter-dough-for-single-crust-pie at 2 through the '
        'real route: peach-tarte-tatin (row 0 routed to it) stays complete '
        "(base: stale, underived); the dough's computed_at does not move, "
        'its basis and label do', () async {
      final dough = id(_dough);
      final peach = id(_peach);
      final row = db
          .ingredientMatchesFor(peach)
          .singleWhere((r) => r.position == 0);
      expect(row.childRecipeId, dough);
      expect(_body(db, peach)['status'], 'complete');
      final before = db.nutritionFor(dough)!;
      final basis = before.servingBasis! + 1;
      await _put(db, config, dough, basis);
      final after = db.nutritionFor(dough)!;
      expect(after.servingBasis, basis);
      expect(after.nutrientsJson, isNot(before.nutrientsJson));
      expect(after.computedAt, before.computedAt);
      expect(row.childStamp, after.computedAt);
      final body = _body(db, peach);
      expect(body['status'], 'complete');
      expect(body['stale_reason'], isNull);
      await _put(db, config, dough, before.servingBasis!);
      expect(db.nutritionFor(dough)!.nutrientsJson, before.nutrientsJson);
      // The PUT back DOWN moves no stamp either (the owner gate; the batch's
      // verifier's mutant — a stamp only when the basis falls — passed
      // without these two).
      expect(db.nutritionFor(dough)!.computedAt, before.computedAt);
      expect(_body(db, peach)['status'], 'complete');
    });

    test(
      "U7 NEIGHBOUR: the child's real recompute still stales its parent "
      '(the child-stamp arm kept): the dough recomputed, peach-tarte-tatin '
      'reads stale, underived; its own recompute makes it complete',
      () async {
        final provider = FixtureProvider(pending: pendingSearches);
        final dough = nutritionRecipeOf(db, id(_dough))!.recipe;
        final stamp = db.nutritionFor(id(_dough))!.computedAt;
        await Future<void>.delayed(const Duration(milliseconds: 5));
        expect(await matchAndCompute(db, provider, dough), isNull);
        expect(db.nutritionFor(id(_dough))!.computedAt, isNot(stamp));
        final stale = _body(db, id(_peach));
        expect(
          (stale['status'], stale['stale_reason']),
          ('stale', 'underived'),
        );
        final peach = nutritionRecipeOf(db, id(_peach))!.recipe;
        expect(await matchAndCompute(db, provider, peach), isNull);
        expect(_body(db, id(_peach))['status'], 'complete');
      },
    );

    test('U7 CHECK (Run 058 O17(e) made the rebase move computed_at for the '
        "review queue's fingerprint): the recipe-review report a basis PUT "
        'leaves is the report a FRESH scan builds — the scan reads status '
        'and counts (and, since 2026-12-04, Run 095 U1, the grams), never '
        'what a rebase writes', () async {
      Map<String, dynamic> report() =>
          buildRecipeReviewReport(db, page: 1, limit: 500).toMap();
      final first = report();
      await _put(db, config, id(_dough), 3);
      final cached = report();
      // Evict the one-entry memo: a scan of another database in between.
      final (other, _) = _open('evict');
      buildRecipeReviewReport(other, page: 1, limit: 10);
      final fresh = report();
      expect(cached, first);
      expect(fresh, first);
    });
  });
}
