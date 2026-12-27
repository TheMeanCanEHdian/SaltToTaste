// v128 (batch YL1, the yield label — the approved per-loaf label,
// docs/mockups/per-loaf-label.html): rule G5 (the default basis: 1 for a
// unit yield whose count is not one whole number), the person flag
// (`basis_set`, migration 023: the stored basis is read only when a person
// set it), rule U (`basis_unit`) and the cookbook's words (`yield_words`)
// on the nutrition GET.
//
// Real corpus recipes and recorded FDC answers (FixtureProvider), never the
// network. SYNTHESIZED, each a stated exception: P3 (e)'s servings edit of
// 0784 pumpkin-bread to "MAKES 3 LOAVES" (a person's edit, through the real
// recipe PUT); P3 (h)'s edit of the same recipe to "MAKES A LOAF", the
// texts "MAKES 1½ LOAVES" / "MAKES 1 TO 2 LOAVES" (a loaf yield with no
// whole count, which no corpus text prints) and its three one-unit texts
// ("MAKES ONE 12-INCH PIZZA", "MAKES 1 BAGUETTE", "MAKES ONE 1-PINT JAR":
// no corpus yield is exactly one pizza, baguette or jar); P3 (i)'s edit of
// 0472 chunky-guacamole to "MAKES 2½ TO 3 CUPS; SERVES 4 TO 6" (a serves
// count beside a unit yield with no whole count, which no corpus text
// prints); P3 (j)'s edit, P3 (e)'s again, after a PUT of the stored
// count; P3 (k)'s outage (the food cache emptied and every food detail
// failing); P5's row stored before migration 023 (the column dropped and
// user_version set back to 22 on a real computed database).
import 'dart:convert';
import 'dart:io';

import 'package:dart_frog/dart_frog.dart' as frog;
import 'package:logging/logging.dart';
import 'package:salt_server/src/config.dart';
import 'package:salt_server/src/db/migrations.dart';
import 'package:salt_server/src/db/salt_database.dart';
import 'package:salt_server/src/handlers/nutrition_handlers.dart';
import 'package:salt_server/src/middleware/auth.dart';
import 'package:salt_server/src/middleware/error_handler.dart';
import 'package:salt_server/src/middleware/request_context.dart';
import 'package:salt_server/src/nutrition/bulk_job.dart';
import 'package:salt_server/src/nutrition/engine.dart';
import 'package:salt_server/src/nutrition/provider.dart';
import 'package:salt_shared/salt_shared.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:test/test.dart';

import '../routes/api/v1/recipes/[id]/index.dart' as recipe_route;
import '../routes/api/v1/recipes/[id]/nutrition/index.dart' as basis_route;
import 'support/corpus.dart';
import 'support/fdc_fixtures.dart';

/// The contract table (the brief's R4 (c), contract70.md): slug →
/// (the default basis, basis_unit at it, yield_words).
const Map<String, (int, String?, String?)> _contract = {
  'almost-no-knead-bread': (1, 'loaf', '1 round loaf'),
  'challah': (1, 'loaf', '1 loaf'),
  'classic-banana-bread': (1, 'loaf', 'one 9-inch loaf'),
  'easy-sandwich-bread': (1, 'loaf', '1 loaf'),
  'irish-brown-soda-bread': (1, 'loaf', 'one 8-inch loaf'),
  'irish-soda-bread': (1, 'loaf', '1 loaf'),
  'quick-cheese-bread': (1, 'loaf', 'one 8-inch loaf'),
  'rustic-country-bread': (1, 'loaf', '1 large round loaf'),
  'southern-cornbread': (1, 'loaf', 'one 8-inch loaf'),
  'ultimate-banana-bread': (1, 'loaf', 'one 9-inch loaf'),
  'zucchini-bread': (1, 'loaf', '1 loaf'),
  'best-whole-wheat-sandwich-bread': (2, 'loaf', 'two 8-inch loaves'),
  'chicago-style-deep-dish-pizza': (2, 'pizza', 'two 9-inch pizzas'),
  'ciabatta': (2, 'loaf', '2 loaves'),
  'cinnamon-swirl-bread': (2, 'loaf', '2 loaves'),
  'multigrain-bread': (2, 'loaf', 'two 8-inch loaves'),
  'no-knead-brioche': (2, 'loaf', '2 loaves'),
  'one-hour-pizza': (2, 'pizza', 'two 11½-inch pizzas'),
  'pane-francese': (2, 'loaf', '2 loaves'),
  'pepperoni-pan-pizza': (2, 'pizza', 'two 9-inch pizzas'),
  'pumpkin-bread': (2, 'loaf', '2 loaves'),
  'rosemary-focaccia': (2, 'loaf', 'two 9-inch round loaves'),
  'the-best-gluten-free-pizza': (2, 'pizza', 'two 12-inch pizzas'),
  'thin-crust-whole-wheat-pizza-with-garlic-oil-three-cheeses-and-basil': (
    2,
    'pizza',
    'two 13-inch pizzas',
  ),
  'authentic-baguettes-at-home': (4, 'baguette', 'four 15-inch-long baguettes'),
  'all-butter-double-crust-pie-dough': (
    1,
    'batch',
    'enough for one 9-inch pie',
  ),
  'all-purpose-cornbread': (1, 'batch', 'one 8-inch square'),
  'basic-double-crust-pie-dough': (1, 'batch', 'enough for one 9-inch pie'),
  'classic-tart-dough': (1, 'batch', 'enough for one 9-inch tart'),
  'foolproof-all-butter-dough-for-double-crust-pie': (
    1,
    'batch',
    'one 9-inch double crust',
  ),
  'foolproof-all-butter-dough-for-single-crust-pie': (
    1,
    'batch',
    'one 9-inch single crust',
  ),
  'foolproof-double-crust-pie-dough': (1, 'batch', 'enough for one 9-inch pie'),
  'foolproof-vinaigrette': (1, 'batch', 'about ¼ cup'),
  'frozen-yogurt': (1, 'batch', 'about 1 quart'),
  'graham-cracker-crust': (1, 'batch', 'enough for one 9-inch pie'),
  'homemade-vanilla-ice-cream': (1, 'batch', 'about 1 quart'),
  'latin-flan': (1, 'batch', null),
  'pistachio-gelato': (1, 'batch', 'about 1 quart'),
  'raspberry-sorbet': (1, 'batch', '1 quart'),
  'sous-vide-soft-poached-eggs': (1, 'batch', '1 to 16 eggs'),
  'classic-guacamole': (2, 'cup', '2 cups'),
  'classic-tuna-salad': (2, 'cup', 'about 2 cups'),
  'dark-chocolate-fudge-sauce': (2, 'cup', '2 cups'),
  'fresh-bulk-sausage': (2, 'pound', 'about 2 pounds sausage'),
  'grilled-baba-ghanoush': (2, 'cup', '2 cups'),
  'grilled-tomatoes': (2, 'cup', 'about 2 cups'),
  'homemade-ricotta-cheese': (2, 'pound', 'about 2 pounds (4 cups)'),
  'sourdough-starter': (2, 'cup', 'about 2 cups'),
  'spiced-pecans-with-rum-glaze': (2, 'cup', 'about 2 cups'),
  'cranberry-chutney-with-apples-and-crystallized-ginger': (
    3,
    'cup',
    'about 3 cups',
  ),
  'quick-tomato-sauce': (3, 'cup', 'about 3 cups'),
  'bread-and-butter-pickles': (4, 'jar', 'four 1-pint jars'),
  'classic-strawberry-jam': (4, 'jar', 'four 1-cup jars'),
  'marinara-sauce': (4, 'cup', '4 cups'),
  'simple-israeli-couscous': (4, 'cup', 'about 4 cups'),
  'beef-short-rib-ragu': (5, 'cup', '5 cups'),
  'meatless-meat-sauce-with-chickpeas-and-mushrooms': (6, 'cup', '6 cups'),
  'ragu-alla-bolognese': (6, 'cup', 'about 6 cups'),
  'simple-italian-style-meat-sauce': (6, 'cup', 'about 6 cups'),
  'strawberries-and-grapes-with-balsamic-and-red-wine-reduction': (
    6,
    'cup',
    'about 6 cups',
  ),
  'almond-granola-with-dried-fruit': (9, 'cup', 'about 9 cups'),
  'chocolate-hazelnut-spread': (1, 'batch', '1½ cups'),
  'chocolate-toffee-bark': (1, 'batch', 'about 1½ pounds'),
  'classic-cranberry-sauce': (1, 'batch', '2¼ cups'),
  'cold-brew-coffee-concentrate': (1, 'batch', 'about 1½ cups'),
  'creamy-herbed-spinach-dip': (1, 'batch', 'about 1½ cups'),
  'vegetable-broth-base': (1, 'batch', 'about 1¾ cups base'),
  'chunky-guacamole': (1, 'batch', '2½ to 3 cups'),
  'simple-farro': (1, 'batch', '2½ cups'),
  'simple-applesauce': (1, 'batch', 'about 3½ cups'),
};

/// Rule G5's nine (R7): the default basis 2 / 3 / 4 → 1.
const Map<String, int> _nine = {
  'vegetable-broth-base': 2,
  'classic-cranberry-sauce': 2,
  'chunky-guacamole': 3,
  'simple-applesauce': 4,
  'creamy-herbed-spinach-dip': 2,
  'simple-farro': 3,
  'chocolate-hazelnut-spread': 2,
  'cold-brew-coffee-concentrate': 2,
  'chocolate-toffee-bark': 2,
};

const String _pumpkin = '0784-pumpkin-bread.yaml';
const String _guacamole = '0472-chunky-guacamole.yaml';
const String _bundt = '0857-rich-chocolate-bundt-cake.yaml';
const String _banana = '0753-classic-banana-bread.yaml';
const String _chraime = '1208-chraime.yaml';
const String _grilledPizza = '0396-grilled-tomato-and-cheese-pizza.yaml';

/// A fresh database on a temp dir, with its config (the recipe PUT exports
/// YAML under it).
(SaltDatabase, ServerConfig) _open() {
  final dir = Directory.systemTemp.createTempSync('salt-v128-');
  addTearDown(() => dir.deleteSync(recursive: true));
  final config = ServerConfig(
    dataDir: dir.path,
    logLevel: Level.WARNING,
    trustProxy: false,
  );
  final db = SaltDatabase.open(config.dbPath)
    ..upsertSource(slug: 'src', name: 'Test', type: 'book');
  addTearDown(db.dispose);
  return (db, config);
}

/// [file] saved and computed on the recorded answers.
Future<Recipe> _computed(SaltDatabase db, String file) async {
  final r = loadCorpusRecipe(file);
  db.upsertRecipe(r, sourceSlug: 'src', contentHash: contentHashOf(r));
  expect(
    await matchAndCompute(db, FixtureProvider(pending: pendingSearches), r),
    isNull,
  );
  return r;
}

/// A plain recompute of the stored recipe [id].
void _recompute(SaltDatabase db, String id) =>
    expect(recomputeTotals(db, db.recipeByIdOrSlug(id)!.recipe), isTrue);

/// [method] on [route] (the recipe's [slug]) through the real pipeline, as a
/// signed-in admin; returns the status and the decoded body.
Future<(int, Map<String, dynamic>)> _send(
  SaltDatabase db,
  ServerConfig config,
  Future<frog.Response> Function(frog.RequestContext, String) route,
  String method,
  String slug, {
  Map<String, Object?>? body,
  String query = '',
}) async {
  final adminId =
      db.userByUsername('admin')?.id ??
      db.createUser(username: 'admin', passwordHash: 'unused', role: 'admin');
  final pipeline = ((frog.RequestContext context) => route(context, slug))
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
    return (response.statusCode, jsonDecode(text) as Map<String, dynamic>);
  } finally {
    client.close();
    await server.close(force: true);
  }
}

/// The nutrition GET of [slug] (or its section [section]).
Future<Map<String, dynamic>> _get(
  SaltDatabase db,
  ServerConfig config,
  String slug, {
  String? section,
}) async {
  final (code, body) = await _send(
    db,
    config,
    basis_route.onRequest,
    'GET',
    slug,
    query: section == null
        ? ''
        : '?section=${Uri.encodeQueryComponent(section)}',
  );
  expect(code, HttpStatus.ok, reason: '$body');
  return body;
}

/// The serving-basis PUT of [slug] to [basis]; returns the body.
Future<Map<String, dynamic>> _put(
  SaltDatabase db,
  ServerConfig config,
  String slug,
  int basis,
) async {
  final (code, body) = await _send(
    db,
    config,
    basis_route.onRequest,
    'PUT',
    slug,
    body: {'serving_basis': basis},
  );
  expect(code, HttpStatus.ok, reason: '$body');
  return body;
}

/// Every food detail fails for the food (a USDA detail outage); searches
/// answer from the recorded fixtures.
class _DetailDown implements NutritionProvider {
  _DetailDown(this.inner);

  final NutritionProvider inner;
  int asked = 0;

  @override
  Future<List<FdcCandidate>> search(String query) => inner.search(query);

  @override
  Future<FdcFood?> food(int fdcId) async {
    asked += 1;
    throw const NutritionProviderException(
      'FDC 503',
      scope: FailureScope.food,
    );
  }
}

(int?, bool) _stored(SaltDatabase db, String id) {
  final row = db.nutritionFor(id)!;
  return (row.servingBasis, row.basisSet);
}

void main() {
  group('P1 the corpus property (no compute)', () {
    late final List<Recipe> corpus;
    setUpAll(() {
      corpus = [
        for (final f
            in Directory(corpusRecipesDir).listSync().whereType<File>().where(
              (f) => f.path.endsWith('.yaml'),
            ))
          loadCorpusRecipe(f.uri.pathSegments.last),
      ];
    });

    test('every recipe: the 70 by slug exactly (basis, basis_unit, '
        "yield_words); the other 1,128 no unit at today's default; the nine "
        "at 1 where today's default is 2, 3 or 4", () {
      expect(corpus, hasLength(1198));
      final seen = <String>{};
      var others = 0;
      for (final r in corpus) {
        final basis = defaultServingBasisOf(r);
        final today = r.serves?.min ?? parseYieldCount(r.servings)?.min ?? 1;
        final got = (
          basis,
          basisUnitOf(basis, servings: r.servings),
          yieldWordsOf(r.servings),
        );
        if (_contract[r.slug] case final want?) {
          seen.add(r.slug);
          expect(got, want, reason: r.slug);
        } else {
          others += 1;
          expect((got.$1, got.$2), (today, null), reason: r.slug);
        }
        if (_nine[r.slug] case final was?) {
          expect((today, basis), (was, 1), reason: r.slug);
        } else {
          expect(basis, today, reason: r.slug);
        }
      }
      expect(seen, _contract.keys.toSet());
      expect(others, 1128);
      final by = {for (final r in corpus) r.slug: r};
      // G5's unit condition: a piece yield with no whole count keeps
      // today's default (buttermilk-waffles "MAKES 3 TO 4 WAFFLES" 3,
      // baklava 32).
      expect(defaultServingBasisOf(by['buttermilk-waffles']!), 3);
      expect(defaultServingBasisOf(by['baklava']!), 32);
      // The owner gate's pin (2026-11-22, hand-edit verifier round 1): rule
      // U's per-batch arm asks no serves count — 0861 lemon-pound-cake
      // ("MAKES ONE 8-INCH LOAF, SERVING 8": 8 servings, no unit) at a
      // person's 1 is the one loaf it makes, 'loaf', not 'batch'.
      final cake = by['lemon-pound-cake']!.servings;
      expect(
        (
          defaultServingBasisOf(by['lemon-pound-cake']!),
          basisUnitOf(8, servings: cake),
          basisKindOf(1, servings: cake),
          basisUnitOf(1, servings: cake),
        ),
        (8, null, 'per_batch', 'loaf'),
      );
      // The corpus's one mixed-case MAKES (the any-case clause).
      expect(
        yieldWordsOf(by['blueberry-pancakes']!.servings),
        'about sixteen 4-inch pancakes',
      );
    });

    test("every subsection (680) at basis 1: 'batch' on 677, 'loaf' on "
        "sourdough-starter's bread, null on champagne-cocktail's two", () {
      final odd = <String, String?>{};
      var batch = 0;
      var all = 0;
      for (final r in corpus) {
        for (final s in r.subsections) {
          all += 1;
          final unit = basisUnitOf(1, servings: s.servings);
          if (unit == 'batch') {
            batch += 1;
          } else {
            odd['${r.slug}::${s.title}'] = unit;
          }
        }
      }
      expect((all, batch), (680, 677));
      expect(odd, {
        'sourdough-starter::Almost No-Knead Sourdough Bread': 'loaf',
        'champagne-cocktail::Mimosa': null,
        'champagne-cocktail::Bellini': null,
      });
    });
  }, skip: skipIfNoCorpus);

  group(
    'P2–P4 the chain, the person path and the GET (recorded answers)',
    () {
      test(
        'P2: chunky-guacamole (one of the nine) computed twice — basis 1, '
        'basis_set 0, every per-serving amount = its total ÷ 1; the GET '
        "'batch' / '2½ to 3 cups'; rich-chocolate-bundt-cake keeps 12",
        () async {
          final (db, config) = _open();
          final r = await _computed(db, _guacamole);
          _recompute(db, r.id);
          expect(_stored(db, r.id), (1, false));
          final row = db.nutritionFor(r.id)!;
          final totals = batchTotalsOf(row);
          final perServing =
              jsonDecode(row.nutrientsJson) as Map<String, dynamic>;
          expect(perServing.keys.toSet(), totals.keys.toSet());
          for (final MapEntry(:key, :value) in totals.entries) {
            expect(
              (perServing[key] as Map<String, dynamic>)['amount'],
              double.parse(value.toStringAsFixed(2)),
              reason: key,
            );
          }
          expect(
            row.caloriesPerServing,
            double.parse(totals['energy']!.toStringAsFixed(2)),
          );
          final body = await _get(db, config, r.slug);
          expect(
            (body['serving_basis'], body['basis_kind'], body['basis_unit']),
            (1, 'per_batch', 'batch'),
          );
          expect(body['yield_words'], '2½ to 3 cups');
          final bundt = await _computed(db, _bundt);
          expect(_stored(db, bundt.id), (12, false));
          final b = await _get(db, config, bundt.slug);
          expect((b['basis_unit'], b['yield_words']), (null, null));
        },
      );

      test('P3 (a)–(c): pumpkin-bread stepped 3, 1, 2 through the real PUT — '
          "a person's 3 survives two plain recomputes (flag 1); 1 is "
          "'batch'; the cookbook's 2 reads 'loaf' again", () async {
        final (db, config) = _open();
        final r = await _computed(db, _pumpkin);
        expect(_stored(db, r.id), (2, false));
        var body = await _put(db, config, r.slug, 3);
        expect((body['serving_basis'], body['basis_unit']), (3, null));
        _recompute(db, r.id);
        _recompute(db, r.id);
        expect(_stored(db, r.id), (3, true));
        body = await _put(db, config, r.slug, 1);
        expect(
          (body['basis_unit'], body['basis_kind'], body['yield_words']),
          ('batch', 'per_batch', '2 loaves'),
        );
        body = await _put(db, config, r.slug, 2);
        expect((body['serving_basis'], body['basis_unit']), (2, 'loaf'));
        // RE-PIN (Run 095 U10; the owner reversed v128's pin on 2026-12-04):
        // a PUT of the cookbook's own 2 is no person's count — it unpins the
        // person's 1 (was (2, true)).
        expect(_stored(db, r.id), (2, false));
      });

      test("P3 (d): a person's 3 on chunky-guacamole outlives G5", () async {
        final (db, config) = _open();
        final r = await _computed(db, _guacamole);
        expect(_stored(db, r.id), (1, false));
        final body = await _put(db, config, r.slug, 3);
        // The owner gate's pin (2026-11-22): 3 is the yield's ROUNDED count
        // (parseYieldCount reads "MAKES 2½ TO 3 CUPS" as 3), not a whole
        // count — rule U's serving arm asks the WHOLE count, so a person's
        // 3 here is a serving, never 'cup'.
        expect((body['serving_basis'], body['basis_unit']), (3, null));
        _recompute(db, r.id);
        expect(_stored(db, r.id), (3, true));
      });

      // The owner gate's pin (2026-11-22): G5's ORDER — the serves count is
      // asked BEFORE the unit yield. SYNTHESIZED (a stated exception): the
      // corpus prints a serves count beside a unit yield six times, each
      // with a whole count (0324 fresh-pasta-without-a-machine "MAKES 1
      // POUND; SERVES 4 TO 6"), so only a person's servings edit reaches a
      // unit yield with NO whole count and a serves count — 0472
      // chunky-guacamole's own yield in that corpus form.
      test("P3 (i): chunky-guacamole's servings edited to 'MAKES 2½ TO 3 "
          "CUPS; SERVES 4 TO 6' (SYNTHESIZED: a person's edit, the real "
          'recipe PUT): one recompute reads the serves count 4, a serving — '
          "not G5's 1", () async {
        final (db, config) = _open();
        final r = await _computed(db, _guacamole);
        expect(_stored(db, r.id), (1, false));
        final (code, edited) = await _send(
          db,
          config,
          recipe_route.onRequest,
          'PUT',
          r.slug,
          body: {
            'recipe': {'servings': 'MAKES 2½ TO 3 CUPS; SERVES 4 TO 6'},
          },
        );
        expect(code, HttpStatus.ok, reason: '$edited');
        // Hand-edit verifier round 6: a STALE body keeps both keys — the
        // stored 1 ('batch') and the edited text's words.
        final stale = await _get(db, config, r.slug);
        expect(
          (
            stale['status'],
            stale['serving_basis'],
            stale['basis_unit'],
            stale['yield_words'],
          ),
          ('stale', 1, 'batch', '2½ to 3 cups'),
        );
        _recompute(db, r.id);
        final body = await _get(db, config, r.slug);
        expect(
          (body['serving_basis'], body['basis_kind'], body['basis_unit']),
          (4, 'per_serving', null),
        );
        expect(_stored(db, r.id), (4, false));
      });

      test("P3 (e): STALE — pumpkin-bread's servings edited to 'MAKES 3 "
          "LOAVES' (SYNTHESIZED: a person's edit, the real recipe PUT): the "
          "GET reads basis 2, no unit; one recompute: 3, 'loaf'", () async {
        final (db, config) = _open();
        final r = await _computed(db, _pumpkin);
        final (code, edited) = await _send(
          db,
          config,
          recipe_route.onRequest,
          'PUT',
          r.slug,
          body: {
            'recipe': {'servings': 'MAKES 3 LOAVES'},
          },
        );
        expect(code, HttpStatus.ok, reason: '$edited');
        var body = await _get(db, config, r.slug);
        expect(
          (body['status'], body['serving_basis'], body['basis_unit']),
          ('stale', 2, null),
        );
        _recompute(db, r.id);
        body = await _get(db, config, r.slug);
        expect((body['serving_basis'], body['basis_unit']), (3, 'loaf'));
        expect(body['yield_words'], '3 loaves');
        expect(_stored(db, r.id), (3, false));
      });

      // RE-PIN (Run 095 U10): the owner gate's pin of 2026-11-22 (hand-edit
      // verifier round 1: "the PUT of the stored count sets the flag, so the
      // count outlives a later default") was REVERSED BY THE OWNER on
      // 2026-12-04 — a count a person sets that EQUALS the recipe's own
      // default follows the recipe again; any other count stays pinned (P3
      // (a)–(c), (d), (g)). SYNTHESIZED (a stated exception): the servings
      // edit, P3 (e)'s, which the unset 2 follows to 3.
      test("P3 (j): the PUT of pumpkin-bread's own default 2 sets NO flag — "
          "a servings edit to 'MAKES 3 LOAVES' (SYNTHESIZED: a person's "
          "edit, the real recipe PUT) then reads 3, 'loaf'", () async {
        final (db, config) = _open();
        final r = await _computed(db, _pumpkin);
        expect(_stored(db, r.id), (2, false));
        final put = await _put(db, config, r.slug, 2);
        expect((put['serving_basis'], put['basis_unit']), (2, 'loaf'));
        expect(_stored(db, r.id), (2, false));
        // Hand-edit verifier round 2 (re-pinned): a plain recompute keeps
        // the default 2, unflagged.
        _recompute(db, r.id);
        expect(_stored(db, r.id), (2, false));
        // Round 3: so do the two computes a person reaches — a re-match
        // (matchAndCompute) and a match decision (the match PUT's
        // applyMatchOverride, a Confirm of the first matched, unheld line).
        final provider = FixtureProvider(pending: pendingSearches);
        expect(
          await matchAndCompute(
            db,
            provider,
            nutritionRecipeOf(db, r.id)!.recipe,
          ),
          isNull,
        );
        expect(_stored(db, r.id), (2, false));
        final at = db
            .ingredientMatchesFor(r.id)
            .firstWhere((m) => m.fdcId != null && m.hold == null)
            .position;
        await applyMatchOverride(db, provider, r, at, {
          'raw': nutritionLines(r)[at].raw,
          'confirmed': true,
        });
        expect(db.ingredientMatchesFor(r.id)[at].status, 'confirmed');
        expect(_stored(db, r.id), (2, false));
        final (code, edited) = await _send(
          db,
          config,
          recipe_route.onRequest,
          'PUT',
          r.slug,
          body: {
            'recipe': {'servings': 'MAKES 3 LOAVES'},
          },
        );
        expect(code, HttpStatus.ok, reason: '$edited');
        _recompute(db, r.id);
        final body = await _get(db, config, r.slug);
        // RE-PIN (Run 095 U10): was (2, null) and (2, true) — the 2 no
        // longer outlives the edit.
        expect((body['serving_basis'], body['basis_unit']), (3, 'loaf'));
        expect(_stored(db, r.id), (3, false));
      });

      // The owner gate's pin (2026-11-22, hand-edit verifier round 4): a
      // re-match during a USDA detail outage keeps a person's count equal to
      // the cookbook's default. RE-PIN (Run 095 U10, the owner's reversal of
      // 2026-12-04): the PUT of that default sets no flag, so the outage
      // keeps the 2 unflagged (was (2, true) twice). SYNTHESIZED (a stated
      // exception): the stored state — the food cache emptied and every food
      // detail failing (v24's `_FailFood` idiom).
      test('P3 (k): a re-match under a detail outage (SYNTHESIZED: the food '
          "cache emptied, every detail failing) keeps pumpkin-bread's PUT 2, "
          'unflagged', () async {
        final (db, config) = _open();
        final r = await _computed(db, _pumpkin);
        await _put(db, config, r.slug, 2);
        expect(_stored(db, r.id), (2, false));
        sqlite3.open(config.dbPath)
          ..execute('DELETE FROM fdc_food_cache')
          ..dispose();
        final down = _DetailDown(FixtureProvider(pending: pendingSearches));
        expect(
          await matchAndCompute(db, down, nutritionRecipeOf(db, r.id)!.recipe),
          isNotNull,
        );
        expect(down.asked, greaterThan(0));
        expect(_stored(db, r.id), (2, false));
      });

      // SYNTHESIZED (a stated exception, closer round 1): no corpus loaf
      // yield lacks a whole count (every loaf / loaves servings text prints
      // 1 or 2), so only a person's servings edit reaches rule U's per-batch
      // arm with a loaf and no whole count — the brief's CRITIC F3 text
      // "MAKES A LOAF" (rule U: 'batch'), and two counts of the same shape
      // as 0784 pumpkin-bread's "MAKES 2 LOAVES". 'loaf' needs EXACTLY one.
      test("P3 (h): pumpkin-bread's servings edited to 'MAKES A LOAF' "
          "(SYNTHESIZED: a person's edit, the real recipe PUT): one "
          "recompute reads basis 1, per_batch, 'batch' — not 'loaf'", () async {
        final (db, config) = _open();
        final r = await _computed(db, _pumpkin);
        final (code, edited) = await _send(
          db,
          config,
          recipe_route.onRequest,
          'PUT',
          r.slug,
          body: {
            'recipe': {'servings': 'MAKES A LOAF'},
          },
        );
        expect(code, HttpStatus.ok, reason: '$edited');
        _recompute(db, r.id);
        final body = await _get(db, config, r.slug);
        expect(
          (body['serving_basis'], body['basis_kind'], body['basis_unit']),
          (1, 'per_batch', 'batch'),
        );
        expect(_stored(db, r.id), (1, false));
        expect(
          [
            for (final s in ['MAKES 1½ LOAVES', 'MAKES 1 TO 2 LOAVES'])
              basisUnitOf(1, servings: s),
          ],
          ['batch', 'batch'],
        );
        // The owner gate's pin (2026-11-22, hand-edit verifier round 5): the
        // per-batch arm names a LOAF alone — ONE of any other unit is a
        // batch. SYNTHESIZED (stated): the corpus prints no yield of exactly
        // one pizza, baguette or jar (its one-cup and one-pound section
        // yields are P1's), so these three are a person's servings edits.
        expect(
          [
            for (final s in [
              'MAKES ONE 12-INCH PIZZA',
              'MAKES 1 BAGUETTE',
              'MAKES ONE 1-PINT JAR',
            ])
              basisUnitOf(1, servings: s),
          ],
          ['batch', 'batch', 'batch'],
        );
      });

      test('P3 (f): the INSERT arm — the first nutrition write of '
          'pumpkin-bread carries a request basis 5: flag 1, kept by a plain '
          'recompute', () async {
        final (db, _) = _open();
        final r = loadCorpusRecipe(_pumpkin);
        db.upsertRecipe(r, sourceSlug: 'src', contentHash: contentHashOf(r));
        expect(db.nutritionFor(r.id), isNull);
        expect(recomputeTotals(db, r, servingBasis: 5), isTrue);
        expect(_stored(db, r.id), (5, true));
        _recompute(db, r.id);
        expect(_stored(db, r.id), (5, true));
      });

      test("P3 (g): a person's 1 on rich-chocolate-bundt-cake (SERVES 12; "
          "RULED Q7): per_batch, 'batch', no words", () async {
        final (db, config) = _open();
        final r = await _computed(db, _bundt);
        final body = await _put(db, config, r.slug, 1);
        expect(
          (body['basis_kind'], body['basis_unit'], body['yield_words']),
          ('per_batch', 'batch', null),
        );
        // The owner gate's pin (2026-11-22, hand-edit verifier round 2): a
        // person's 1 on a row no person had set (the approved page's "setting
        // the serving count to 1") sets the flag, and a plain recompute
        // keeps the 1 — it does not go back to the cookbook's 12.
        expect(_stored(db, r.id), (1, true));
        _recompute(db, r.id);
        expect(_stored(db, r.id), (1, true));
      });

      test("P4: classic-banana-bread's GET 'loaf' / 'one 9-inch loaf'; "
          "chraime's own section Tabil 'batch' / 'about ½ cup' where its host "
          'reads null / null', () async {
        final (db, config) = _open();
        final banana = await _computed(db, _banana);
        final b = await _get(db, config, banana.slug);
        expect(
          (b['basis_unit'], b['yield_words']),
          ('loaf', 'one 9-inch loaf'),
        );
        // The owner gate's pin (2026-11-22, hand-edit verifier round 6): the
        // GET asks rule U with the WHOLE servings text and sends the words
        // beside a serving too — 0396 grilled-tomato-and-cheese-pizza,
        // "MAKES FOUR 9-INCH PIZZAS, SERVING 4 TO 6": 4 servings, no unit
        // (its serves count follows the comma), the yield's words.
        final pizza = await _computed(db, _grilledPizza);
        final p = await _get(db, config, pizza.slug);
        expect(
          (
            p['serving_basis'],
            p['basis_kind'],
            p['basis_unit'],
            p['yield_words'],
          ),
          (4, 'per_serving', null, 'four 9-inch pizzas'),
        );
        final chraime = loadCorpusRecipe(_chraime);
        db.upsertRecipe(
          chraime,
          sourceSlug: 'src',
          contentHash: contentHashOf(chraime),
        );
        // The engine's own order (bulkScopeIds: the child section first).
        for (final id in bulkScopeIds(db, BulkScope.all)) {
          expect(
            await matchAndCompute(
              db,
              FixtureProvider(pending: pendingSearches),
              nutritionRecipeOf(db, id)!.recipe,
            ),
            isNull,
          );
        }
        final host = await _get(db, config, chraime.slug);
        expect((host['basis_unit'], host['yield_words']), (null, null));
        final tabil = await _get(db, config, chraime.slug, section: 'Tabil');
        expect(
          (tabil['serving_basis'], tabil['basis_unit'], tabil['yield_words']),
          (1, 'batch', 'about ½ cup'),
        );
        expect(_stored(db, '${chraime.id}#Tabil'), (1, false));
        // The owner gate's pin (2026-11-22, hand-edit verifier round 3): a
        // section has no serving basis of its own and never reads its
        // host's — not even one a person set (6 on chraime's SERVES 4).
        await _put(db, config, chraime.slug, 6);
        expect(_stored(db, chraime.id), (6, true));
        expect(
          await matchAndCompute(
            db,
            FixtureProvider(pending: pendingSearches),
            nutritionRecipeOf(db, '${chraime.id}#Tabil')!.recipe,
          ),
          isNull,
        );
        final again = await _get(db, config, chraime.slug, section: 'Tabil');
        expect(
          (again['serving_basis'], again['basis_kind'], again['basis_unit']),
          (1, 'per_batch', 'batch'),
        );
        expect(_stored(db, '${chraime.id}#Tabil'), (1, false));
        expect(_stored(db, chraime.id), (6, true));
        // … and the parents' recompute a section's change sets off
        // (recomputeParentsOf — the compute path apply-to-all shares) keeps
        // a count equal to the cookbook's 4. RE-PIN (Run 095 U10, the owner's
        // reversal of 2026-12-04): the PUT of that default 4 unpins the
        // person's 6 — the recompute keeps 4, unflagged (was (4, true)).
        await _put(db, config, chraime.slug, 4);
        expect(_stored(db, chraime.id), (4, false));
        expect(
          db.recipesReadingChildren(['${chraime.id}#Tabil']),
          contains(chraime.id),
        );
        await recomputeParentsOf(
          db,
          FixtureProvider(pending: pendingSearches),
          '${chraime.id}#Tabil',
        );
        expect(_stored(db, chraime.id), (4, false));
      });
    },
    skip: skipIfNoCorpus,
  );

  test('P5: migration 023 — a row stored before it (SYNTHESIZED: the column '
      'dropped, user_version 22, on a real computed database) reads '
      'basis_set 0; the column INTEGER NOT NULL DEFAULT 0', () async {
    final (db, config) = _open();
    final r = await _computed(db, _pumpkin);
    sqlite3.open(config.dbPath)
      ..execute('ALTER TABLE recipe_nutrition DROP COLUMN basis_set')
      // RE-PIN (PB3 batch, v132): the downgrade drops 024's line_sums too
      // (else 024's ADD COLUMN meets it: "duplicate column name").
      ..execute('ALTER TABLE recipe_nutrition DROP COLUMN line_sums')
      // RE-PIN (typed-in nutrition, 2026-12-22): and 025's table.
      ..execute('DROP TABLE typed_foods')
      // RE-PIN (the eaten part, 2026-12-26): and 026's column.
      ..execute('ALTER TABLE ingredient_matches DROP COLUMN eaten_part')
      // RE-PIN (the eaten part, 2026-12-27): and 027's.
      ..execute('ALTER TABLE ingredient_matches DROP COLUMN apps_food')
      ..execute('PRAGMA user_version = 22')
      ..dispose();
    final again = SaltDatabase.open(config.dbPath);
    addTearDown(again.dispose);
    final raw = sqlite3.open(config.dbPath);
    addTearDown(raw.dispose);
    // RE-PIN (PB3 batch, v132): migration 024 (line_sums) — was 23.
    // RE-PIN (typed-in nutrition, 2026-12-22): migration 025 (typed_foods) —
    // was 24.
    // RE-PIN (the eaten part, 2026-12-26): migration 026 (eaten_part) — was
    // 25.
    // RE-PIN (the eaten part, 2026-12-27): migration 027 (apps_food) — was 26.
    expect(migrations, hasLength(27));
    expect(raw.select('PRAGMA user_version').first.columnAt(0), 27);
    final cols = {
      for (final c in raw.select('PRAGMA table_info(recipe_nutrition)'))
        c['name']: (c['type'], c['notnull'], c['dflt_value']),
    };
    expect(cols['basis_set'], ('INTEGER', 1, '0'));
    expect(_stored(again, r.id), (2, false));
  }, skip: skipIfNoCorpus);
}
