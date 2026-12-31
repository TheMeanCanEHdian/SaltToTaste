// Typed-in nutrition, step III: the API. A food typed from its package on a
// line (`PUT …/matches/<pos>` `typed_food`), its refusals, the earlier typed
// foods offered on later lines and in the food search, the admin-only `typed`
// block, and the form's live sentence (`GET /api/v1/nutrition/search` with
// `serving`).
//
// The package names, servings and figures are EXAMPLE INPUT, as a person
// types it; not a real package's. The recipes are real: from the corpus, or
// (0601) the committed copy in fixtures/contract-recipes/v44.json, so those
// tests run without it. USDA's answers are the recorded ones
// (FixtureProvider: an ask nobody recorded throws). Everything goes through
// the production middleware over a socket. SYNTHESIZED: the credentials, the
// placeholder USDA key, every refused request (malformed on purpose) and one
// count of loaves.

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dart_frog/dart_frog.dart';
import 'package:salt_server/src/app_pipeline.dart';
import 'package:salt_server/src/auth/rate_limiter.dart';
import 'package:salt_server/src/auth/tokens.dart';
import 'package:salt_server/src/bootstrap.dart' show fdcApiKeySetting;
import 'package:salt_server/src/config.dart';
import 'package:salt_server/src/db/salt_database.dart';
import 'package:salt_server/src/handlers/auth_handlers.dart';
import 'package:salt_server/src/handlers/nutrition_handlers.dart' show usdaWait;
import 'package:salt_server/src/logging/log_store.dart';
import 'package:salt_server/src/nutrition/bulk_job.dart';
import 'package:salt_server/src/nutrition/engine.dart';
import 'package:salt_server/src/nutrition/grams.dart';
import 'package:salt_server/src/nutrition/provider.dart';
import 'package:salt_server/src/nutrition/typed_food.dart';
import 'package:salt_server/src/search/search_service.dart';
import 'package:salt_shared/salt_shared.dart';
import 'package:test/test.dart';

import '../routes/api/v1/nutrition/search.dart' as search_route;
import '../routes/api/v1/recipes/[id]/nutrition/matches/[pos].dart'
    as match_route;
import '../routes/api/v1/recipes/[id]/nutrition/matches/index.dart'
    as matches_route;
import 'support/corpus.dart';
import 'support/fdc_fixtures.dart';

const _source = 'atk-tv-2023';
const _pork = '$_source-0601-grilled-glazed-pork-tenderloin-roast';
const _satay = '$_pork#Satay Glaze';

/// The form's figures for a seasoning of salt.
const _salty = {'energy': 0, 'fat': 0, 'sodium': 140};

typedef _Json = Map<String, dynamic>;

FutureOr<Response> _dispatch(RequestContext context) {
  final path = context.request.uri.path;
  if (path == '/api/v1/nutrition/search') {
    return search_route.onRequest(context);
  }
  final match = RegExp(
    r'^/api/v1/recipes/([^/]+)/nutrition/matches(?:/(\d+))?$',
  ).firstMatch(path)!;
  return match[2] == null
      ? matches_route.onRequest(context, match[1]!)
      : match_route.onRequest(context, match[1]!, match[2]!);
}

/// 0601 as committed (its three glazes in it).
Recipe _porkRecipe() {
  final docs =
      (jsonDecode(
                File(
                  'test/fixtures/contract-recipes/v44.json',
                ).readAsStringSync(),
              )
              as List<dynamic>)
          .cast<_Json>();
  return RecipeMapper.fromMap({
    ...docs.singleWhere(
          (d) => '$_source-${d['corpus_file']}' == '$_pork.yaml',
        )['recipe']
        as _Json,
    'id': _pork,
    'slug': 'grilled-glazed-pork-tenderloin-roast',
    'source': {'name': 'ATK', 'type': 'epub'},
  });
}

void main() {
  late Directory dir;
  late SaltDatabase db;
  late HttpServer server;
  late FixtureProvider provider;
  late String admin;
  late String adminRead;
  late String member;

  setUp(() async {
    dir = Directory.systemTemp.createTempSync('salt-typed-api-');
    final config = ServerConfig.fromEnvironment(
      environment: {'DATA_DIR': dir.path, 'LOG_LEVEL': 'ERROR'},
    );
    configureLogging(config);
    db = SaltDatabase.open(config.dbPath)
      ..upsertSource(slug: _source, name: 'ATK', type: 'epub');
    provider = FixtureProvider();
    server = await serve(
      buildAppMiddleware(
        _dispatch,
        config: config,
        database: db,
        authRuntime: AuthRuntime(),
        nutritionProvider: provider,
        searchRateLimiter: RequestRateLimiter(maxRequests: 0),
        searchService: () => InlineSearchService(db),
        logStore: LogStore(directory: config.logDir),
      ),
      InternetAddress.loopbackIPv4,
      0,
    );
    String pat(String role, String scope) {
      final minted = generatePat();
      db.createApiToken(
        userId: db.createUser(
          username: 'typed-$role-$scope',
          passwordHash: 'not-a-hash',
          role: role,
        ),
        name: 'pat',
        prefix: minted.prefix,
        tokenHash: hashToken(minted.token),
        scope: scope,
      );
      return minted.token;
    }

    admin = pat('admin', 'full');
    adminRead = pat('admin', 'read');
    member = pat('member', 'full');
  });

  tearDown(() async {
    await server.close(force: true);
    db.dispose();
    dir.deleteSync(recursive: true);
  });

  Future<(int, _Json)> send(
    String method,
    String path, {
    Map<String, String> query = const {},
    Object? body,
    String? as,
  }) async {
    final client = HttpClient();
    try {
      final request = await client.openUrl(
        method,
        Uri(
          scheme: 'http',
          host: '127.0.0.1',
          port: server.port,
          path: path,
          queryParameters: query.isEmpty ? null : query,
        ),
      );
      request.headers.set('Authorization', 'Bearer ${as ?? admin}');
      if (body != null) {
        request.headers.contentType = ContentType.json;
        request.write(body is String ? body : jsonEncode(body));
      }
      final response = await request.close();
      final text = await utf8.decoder.bind(response).join();
      return (response.statusCode, jsonDecode(text) as _Json);
    } finally {
      client.close();
    }
  }

  /// The route's recipe and `?section=` of a stored key.
  (String, Map<String, String>) address(String id) {
    final hash = id.indexOf('#');
    return hash < 0
        ? (id, const {})
        : (id.substring(0, hash), {'section': id.substring(hash + 1)});
  }

  Recipe stored(String id) => nutritionRecipeOf(db, id)!.recipe;

  String rawAt(String id, int position) =>
      nutritionLines(stored(id))[position].raw;

  Future<(int, _Json)> put(
    String id,
    int position,
    Object body, {
    String? as,
  }) {
    final (recipe, query) = address(id);
    return send(
      'PUT',
      '/api/v1/recipes/$recipe/nutrition/matches/$position',
      query: query,
      body: body,
      as: as,
    );
  }

  /// [name] typed on line [position] of [id]: the line's item afterwards.
  Future<_Json> type(
    String id,
    int position,
    String name,
    String serving, {
    Map<String, num> figures = _salty,
  }) async {
    final (status, body) = await put(id, position, {
      'raw': rawAt(id, position),
      'typed_food': {'name': name, 'serving': serving, 'figures': figures},
    });
    expect(status, HttpStatus.ok, reason: '$body');
    return (body['items'] as List)[position] as _Json;
  }

  Future<_Json> itemAt(String id, int position, {String? as}) async {
    final (recipe, query) = address(id);
    final (status, body) = await send(
      'GET',
      '/api/v1/recipes/$recipe/nutrition/matches',
      query: query,
      as: as,
    );
    expect(status, HttpStatus.ok, reason: '$body');
    return (body['items'] as List)[position] as _Json;
  }

  /// The form's live sentence for [serving] on line [position] of [id].
  Future<(int, _Json)> preview(
    String id,
    int position,
    String serving, {
    String? raw,
    String? as,
  }) {
    final (recipe, query) = address(id);
    return send(
      'GET',
      '/api/v1/nutrition/search',
      query: {
        'recipe': recipe,
        'position': '$position',
        'raw': raw ?? rawAt(id, position),
        'serving': serving,
        ...query,
      },
      as: as,
    );
  }

  /// [recipe] saved, no line of it computed; returns its id.
  String save(Recipe recipe) {
    db.upsertRecipe(
      recipe,
      sourceSlug: _source,
      contentHash: contentHashOf(recipe),
    );
    return recipe.id;
  }

  /// [recipe] saved and computed, its sections first; returns its id.
  Future<String> cook(Recipe recipe) async {
    save(recipe);
    for (final id in bulkScopeIds(db, BulkScope.all)) {
      if (id == recipe.id || id.startsWith('${recipe.id}#')) {
        await computeUntilFresh(db, provider, stored(id));
      }
    }
    return recipe.id;
  }

  String saveFile(String file) => save(loadCorpusRecipe('$file.yaml'));

  Future<String> cookFile(String file) => cook(loadCorpusRecipe('$file.yaml'));

  IngredientMatchRow rowAt(String id, int position) =>
      db.ingredientMatchesFor(id).singleWhere((r) => r.position == position);

  /// What a refused write must leave alone: the typed foods, the rows, their
  /// ingredients' decisions, the FDC caches.
  String kept() => jsonEncode([
    db.fdcCacheWrites,
    db.typedFoodEdits,
    for (final f in db.typedFoods())
      '${f.id}|${f.name}|${f.serving}|${f.figures}',
    for (final id in bulkScopeIds(db, BulkScope.all))
      for (final r in db.ingredientMatchesFor(id))
        [
          '$id|${r.position}|${r.fdcId}|${r.grams}|${r.status}|${r.hold}',
          db.decisionFor(r.itemKey ?? '')?.fdcId,
        ],
  ]);

  group("typed on a glaze's line (0601, committed)", () {
    setUp(() => cook(_porkRecipe()));

    Map<String, Object?> body({
      Object? name = 'Red curry paste',
      Object? serving = '1 Tbsp (15 g)',
      Object? figures = _salty,
      Object? id,
    }) => {
      'raw': '1 tablespoon red curry paste',
      'typed_food': {
        'name': name,
        'serving': serving,
        'figures': figures,
        'id': ?id,
      },
    };

    test('the food is stored, picked and counted; the same form again is the '
        'same food; its figures go to admins alone', () async {
      expect((await itemAt(_satay, 1))['match'], isNot(contains('typed')));
      final item = await type(
        _satay,
        1,
        '  Red curry paste ',
        ' 1 Tbsp (15 g) ',
      );
      final food = db.typedFoods().single;
      final match = item['match'] as _Json;
      expect(
        [
          match['fdc_id'],
          match['description'],
          match['data_type'],
          match['grams'],
          match['gram_source'],
          match['gram_basis'],
          match['status'],
          match['confidence'],
        ],
        [
          food.id,
          'Red curry paste',
          'Typed from a package',
          15,
          'package',
          '1 tablespoon = 1 serving of 1 Tbsp (15 g)',
          'overridden',
          1,
        ],
      );
      expect(food.id, greaterThan(typedFoodIdBase));
      expect(item['portions'], isEmpty);
      expect(match['typed'], {
        'id': food.id,
        'name': 'Red curry paste',
        'serving': '1 Tbsp (15 g)',
        'figures': _salty,
      });
      expect(
        db.decisionFor(rowAt(_satay, 1).itemKey!)?.fdcId,
        food.id,
        reason: 'a pick like any other: the ingredient is decided',
      );
      expect(
        db.decisionFor(rowAt(_satay, 1).itemKey!)?.decidedBy,
        db.userByUsername('typed-admin-full')!.id,
        reason: 'the one record of who typed it',
      );

      // Capitals and extra spaces make no other name.
      for (final name in ['Red curry paste', ' red  Curry\tpaste']) {
        await type(_satay, 1, name, '1 Tbsp (15 g)');
        expect(db.typedFoods().single.id, food.id);
        expect(db.typedFoods().single.name, 'Red curry paste');
      }
      await type(_satay, 1, 'Mild red curry paste', '1 Tbsp (16 g)');
      expect(db.typedFoods(), hasLength(2));
      expect(rowAt(_satay, 1).grams, 16);

      final seen = await itemAt(_satay, 1, as: member);
      expect(seen['match'], isNot(contains('typed')));
      expect(seen['match'], containsPair('gram_source', 'package'));
      expect(seen['candidates'], isEmpty, reason: "an offer is an admin's");
    });

    test('an earlier food is picked by its id; an id no typed food has is '
        'refused, and USDA is not asked', () async {
      final id = db.insertTypedFood('Curry paste', '1 Tbsp (15 g)', const {
        'energy': 20,
      });
      final raw = rawAt(_satay, 1);
      final before = kept();
      final (refused, answer) = await put(_satay, 1, {
        'raw': raw,
        'fdc_id': id + 1,
      });
      expect(refused, HttpStatus.unprocessableEntity);
      expect((answer['error'] as _Json)['code'], 'typed_food');
      expect(kept(), before);
      final calls = provider.foodCalls;
      final (status, _) = await put(_satay, 1, {'raw': raw, 'fdc_id': id});
      expect(status, HttpStatus.ok);
      expect((rowAt(_satay, 1).fdcId, rowAt(_satay, 1).grams), (id, 15));
      expect(provider.foodCalls, calls);
    });

    test('every refusal is a 422 `typed_food` that writes nothing', () async {
      // The food an edit would name, on another line.
      final other = db.insertTypedFood('Sugar', '1 tsp (4 g)', const {
        'energy': 15,
      });
      final food = body()['typed_food']! as Map<String, Object?>;
      Map<String, Object?> form(Map<String, Object?> more) => {
        ...body(),
        'typed_food': {...food, ...more},
      };
      final bad = <String, Object>{
        'not an object': {'typed_food': 'Red curry paste'},
        'null': {'typed_food': null},
        'beside grams': {...body(), 'grams': 5},
        'beside another food': {...body(), 'fdc_id': 171331},
        'beside the apply': {...body(), 'apply_to_all': true},
        'beside a withdrawal': {...body(), 'withdraw': true},
        'no name': body(name: null),
        'a name that is no text': body(name: 5),
        'a blank name': body(name: '   '),
        'a long name': body(name: 'a' * 201),
        'no serving': body(serving: null),
        'a serving that is no text': body(serving: 15),
        'a serving with no weight': body(serving: '1 Tbsp'),
        'a serving of 0 g': body(serving: '1 Tbsp (0 g)'),
        'a serving heavier than its volume': body(serving: '1 Tbsp (454 g)'),
        'a serving above 100 kg': body(serving: '100001 g'),
        // 121 characters.
        'a long serving': body(serving: '1 ${'a' * 112} (15 g)'),
        'no figures': body(figures: null),
        'figures in a list': body(figures: [0]),
        'an unknown line': body(figures: {'energy': 0, 'caffeine': 1}),
        'a line of the other nutrients': body(
          figures: {'energy': 0, 'zinc': 1},
        ),
        'a figure that is text': body(figures: {'energy': '0'}),
        'an empty figure': body(figures: {'energy': 0, 'fat': null}),
        'a negative figure': body(figures: {'energy': 0, 'fat': -1}),
        'a figure past the bound': body(figures: {'energy': 1000001}),
        'an infinite figure': jsonEncode(
          body(),
        ).replaceFirst('"energy":0', '"energy":1e400'),
        'no Calories': body(figures: {'fat': 0}),
        'an id that is text': body(id: '$other'),
        'the USDA food of this line': {
          ...body(id: 169231),
          'raw': '½ teaspoon grated fresh ginger',
        },
        // Each would store a second food for the one it means to change.
        'an id of null': form({'id': null}),
        'a food named by another key': form({'fdc_id': other}),
        'an older food with no id': form({'was': food}),
        'an older food that is none': form({'id': other, 'was': null}),
        'an older food with no Calories': form({
          'id': other,
          'was': {...food, 'figures': <String, num>{}},
        }),
        'an older food with a key of its own': form({
          'id': other,
          'was': {...food, 'id': other},
        }),
      };
      final before = kept();
      for (final MapEntry(key: what, value: sent) in bad.entries) {
        final at = what.startsWith('the USDA') ? 3 : 1;
        final (status, answer) = await put(_satay, at, sent);
        expect(status, HttpStatus.unprocessableEntity, reason: what);
        expect((answer['error'] as _Json)['code'], 'typed_food', reason: what);
        expect(kept(), before, reason: what);
      }
      // The bounds themselves pass.
      final (status, answer) = await put(
        _satay,
        1,
        body(
          name: 'a' * 200,
          serving: '100000 g',
          figures: {'energy': 1000000},
        ),
      );
      expect(status, HttpStatus.ok, reason: '$answer');
    });

    test('an edit of a food its line does not stand on is a 409 that writes '
        'nothing: another line, no such food, a line since put on USDA '
        'or on another typed food', () async {
      Future<void> refused(String why, int position, int id) async {
        final before = kept();
        final (status, answer) = await put(_satay, position, {
          ...body(id: id),
          'raw': rawAt(_satay, position),
        });
        expect(status, HttpStatus.conflict, reason: why);
        final error = answer['error'] as _Json;
        expect(error['code'], 'line_moved', reason: why);
        expect(error['position'], position, reason: why);
        expect(kept(), before, reason: why);
      }

      final sugar = db.insertTypedFood('Sugar', '1 tsp (4 g)', const {
        'energy': 15,
      });
      await refused('another line', 1, sugar);
      await refused('no such food', 1, sugar + 1);
      final usda = rowAt(_satay, 3).fdcId;
      await type(_satay, 3, 'Ginger', '1 tsp (4 g)');
      final ginger = rowAt(_satay, 3).fdcId!;
      for (final food in [usda, sugar]) {
        await put(_satay, 3, {'raw': rawAt(_satay, 3), 'fdc_id': food});
        expect(rowAt(_satay, 3).fdcId, food);
        await refused('on $food', 3, ginger);
      }
    });

    test('an edit that sends the food its form read is refused once that food '
        'is another, by its name, its serving or a figure; not when it is '
        'the very food being saved, nor when it sends none', () async {
      final typed = await type(_satay, 1, 'Paste', '1 Tbsp (15 g)');
      final read = {...(typed['match'] as _Json)['typed'] as _Json};
      final id = read.remove('id') as int;
      db.insertTypedFood('Sugar', '1 tsp (4 g)', const {'energy': 15});
      Future<(int, _Json)> edit(_Json food, {_Json? was}) => put(_satay, 1, {
        'raw': rawAt(_satay, 1),
        'typed_food': {...food, 'id': id, 'was': ?was},
      });
      Future<void> refused(_Json food, _Json was, String why) async {
        final before = kept();
        final (status, answer) = await edit(food, was: was);
        expect(status, HttpStatus.conflict, reason: why);
        final error = answer['error'] as _Json;
        expect(
          (error['code'], error['position']),
          ('line_moved', 1),
          reason: why,
        );
        expect(kept(), before, reason: why);
      }

      // The figures in another order, a whole number for 140.0.
      final corrected = {...read, 'serving': '1 Tbsp (16 g)'};
      final (first, _) = await edit(
        corrected,
        was: {
          ...read,
          'figures': {'sodium': 140, 'fat': 0, 'energy': 0},
        },
      );
      expect(first, HttpStatus.ok);

      final figures = read['figures'] as _Json;
      for (final (why, change) in [
        ('the name', {'name': 'paste'}),
        ('the serving', {'serving': '1 Tbsp (15 g)'}),
        (
          'a figure',
          {
            'figures': {...figures, 'sodium': 180},
          },
        ),
        // An empty box is not a 0.
        (
          'an empty figure',
          {
            'figures': {...figures}..remove('fat'),
          },
        ),
      ]) {
        final was = {...corrected, ...change};
        await refused({...was, 'name': 'Curry paste'}, was, why);
      }
      // Before the name's own refusal, which would keep the old form up.
      await refused({...read, 'name': 'Sugar'}, read, 'a taken name');

      // The first save again, its answer lost: the food is what it saves.
      final (again, _) = await edit(corrected, was: read);
      expect(again, HttpStatus.ok);
      final (unguarded, _) = await edit(read);
      expect(unguarded, HttpStatus.ok);
      expect(db.typedFood(id)!.serving, '1 Tbsp (15 g)');
    });

    test('a name another typed food has is refused with its own code, on a '
        'new food and on a rename, and nothing is written; a food may change '
        'the capitals and spaces of its own', () async {
      final paste = await type(_satay, 1, 'Éclat paste', '1 Tbsp (15 g)');
      final id = ((paste['match'] as _Json)['typed'] as _Json)['id'] as int;
      final sugar = db.insertTypedFood('Sugar', '1 tsp (4 g)', const {
        'energy': 15,
      });
      final before = kept();
      for (final (why, sent) in [
        ('other serving', body(name: 'Éclat paste', serving: '1 Tbsp (16 g)')),
        (
          'other figures',
          body(name: 'éclat  PASTE ', figures: {'energy': 0, 'sodium': 140}),
        ),
        ('a rename', body(name: ' sugar', id: id)),
        (
          'a rename to its very twin',
          body(
            name: 'Sugar',
            serving: '1 tsp (4 g)',
            figures: {'energy': 15},
            id: id,
          ),
        ),
      ]) {
        final (status, answer) = await put(_satay, 1, sent);
        expect(status, HttpStatus.unprocessableEntity, reason: why);
        final error = answer['error'] as _Json;
        expect(error['code'], 'typed_food_name_taken', reason: why);
        expect(error['message'], 'Another typed food has that name.');
        expect(kept(), before, reason: why);
      }
      for (final name in ['éclat  Paste', 'Other paste', 'Éclat paste']) {
        final (status, answer) = await put(_satay, 1, body(name: name, id: id));
        expect(status, HttpStatus.ok, reason: '$answer');
        expect(db.typedFood(id)!.name, name);
      }
      expect([for (final food in db.typedFoods()) food.id], [sugar, id]);
    });

    test('SYNTHESIZED: names with half a surrogate pair are compared as '
        'they are stored, so the index never answers a 500', () async {
      final half = await type(_satay, 1, 'Paste \ud800', '1 Tbsp (15 g)');
      final id = ((half['match'] as _Json)['typed'] as _Json)['id'];
      for (final name in ['Paste \ud800', 'Paste \ud801']) {
        final again = await type(_satay, 1, name, '1 Tbsp (15 g)');
        expect(((again['match'] as _Json)['typed'] as _Json)['id'], id);
      }
      final (status, answer) = await put(
        _satay,
        1,
        body(name: 'Paste \ud801', serving: '1 Tbsp (16 g)'),
      );
      expect(status, HttpStatus.unprocessableEntity);
      expect((answer['error'] as _Json)['code'], 'typed_food_name_taken');
    });

    test('with no USDA key, or USDA failing, the typed foods that match are '
        'found all the same, with the error USDA gave; with none, the 422 '
        'stands', () async {
      final id = db.insertTypedFood('Red curry paste', '1 Tbsp (15 g)', const {
        'energy': 20,
      });
      final offer = {
        'fdc_id': id,
        'description': 'Red curry paste',
        'data_type': 'Typed from a package',
        'confidence': 1,
      };
      const line = {
        'recipe': _pork,
        'section': 'Satay Glaze',
        'position': '1',
        'fresh': 'true',
      };
      Future<(int, _Json)> search(Map<String, String> query) =>
          send('GET', '/api/v1/nutrition/search', query: query);
      Future<void> answers(String message) async {
        final before = kept();
        for (final query in [
          {'q': 'red cur'},
          {'q': 'curry paste'},
          line,
        ]) {
          final (status, body) = await search(query);
          expect(status, HttpStatus.ok, reason: '$query $body');
          expect(body, {
            'items': [offer],
            'usda_error': {'code': 'validation', 'message': message},
          });
        }
        for (final query in [
          {'q': 'green curry paste'},
          {...line, 'position': '3'},
        ]) {
          final (status, body) = await search(query);
          expect(status, HttpStatus.unprocessableEntity, reason: '$query');
          expect((body['error'] as _Json)..remove('request_id'), {
            'code': 'validation',
            'message': message,
          });
        }
        expect(kept(), before, reason: 'no search is kept');
      }

      final asked = provider.searchCalls;
      await answers(
        'No FoodData Central API key is configured. Add one in '
        'Settings → Nutrition first (free at api.data.gov/signup).',
      );
      // With no key the line is not looked up: no 404 where a 422 stood.
      final (gone, _) = await search({...line, 'position': '99'});
      expect(gone, HttpStatus.unprocessableEntity);
      expect(provider.searchCalls, asked);

      // SYNTHESIZED: a USDA key, and an outage.
      db.setSetting(fdcApiKeySetting, 'placeholder-not-a-real-key');
      provider.failWith = 'FoodData Central is down.';
      await answers('FoodData Central is down.');
      for (final who in [member, adminRead]) {
        final (status, _) = await send(
          'GET',
          '/api/v1/nutrition/search',
          query: {'q': 'red cur'},
          as: who,
        );
        expect(status, HttpStatus.forbidden);
      }
    });

    test(
      'a USDA slow to answer: after the wait the typed foods and the '
      'error, or the 422; the search goes on and is kept',
      () async {
        // SYNTHESIZED: a USDA key, and an answer held back.
        db
          ..setSetting(fdcApiKeySetting, 'placeholder-not-a-real-key')
          ..insertTypedFood('Red curry paste', '1 Tbsp (15 g)', const {
            'energy': 20,
          });
        final gate = Completer<void>();
        final before = usdaWait;
        addTearDown(() => usdaWait = before);
        expect(before, lessThan(const Duration(seconds: 10)));
        usdaWait = const Duration(milliseconds: 300);
        provider
          ..gate = gate
          ..noHits = {'red cur', 'green curry paste'};
        const message =
            'FoodData Central is slow to answer. Try again in a little while.';
        try {
          final (found, body) = await send(
            'GET',
            '/api/v1/nutrition/search',
            query: {'q': 'red cur'},
          ).timeout(const Duration(seconds: 5));
          expect(found, HttpStatus.ok);
          expect(
            (body['items'] as List).single,
            containsPair('description', 'Red curry paste'),
          );
          expect(body['usda_error'], {
            'code': 'validation',
            'message': message,
          });
          final (none, answer) = await send(
            'GET',
            '/api/v1/nutrition/search',
            query: {'q': 'green curry paste'},
          ).timeout(const Duration(seconds: 5));
          expect(none, HttpStatus.unprocessableEntity);
          expect((answer['error'] as _Json)['message'], message);
          expect(db.fdcSearchCacheGet('hand:red cur'), isNull);
        } finally {
          // Let the two searches end before the database closes.
          gate.complete();
          await pumpEventQueue();
        }
        expect(db.fdcSearchCacheGet('hand:red cur'), '[]');
        expect(db.fdcSearchCacheGet('hand:green curry paste'), '[]');
      },
    );

    test(
      'a live search cut off: the next one is given its answer, and USDA is '
      'asked once; one that failed behind is asked anew',
      () async {
        // SYNTHESIZED: a USDA key, and an answer held back.
        db.setSetting(fdcApiKeySetting, 'placeholder-not-a-real-key');
        final before = usdaWait;
        addTearDown(() => usdaWait = before);
        usdaWait = const Duration(milliseconds: 300);
        final asked = provider.searchCalls;
        Future<(int, _Json)> live(Map<String, String> what) => send(
          'GET',
          '/api/v1/nutrition/search',
          query: {...what, 'fresh': 'true'},
        ).timeout(const Duration(seconds: 5));
        final line = {
          'recipe': _pork,
          'section': 'Satay Glaze',
          'position': '1',
        };
        var gate = provider.gate = Completer<void>();
        try {
          for (var press = 1; press <= 2; press++) {
            final (status, _) = await live(line);
            expect(status, HttpStatus.unprocessableEntity);
            expect(provider.searchCalls, asked + 1, reason: 'press $press');
          }
        } finally {
          gate.complete();
          await pumpEventQueue();
        }
        final (status, body) = await live(line);
        expect(status, HttpStatus.ok);
        expect(body['items'], hasLength(8));
        expect(body['cached'], isFalse);
        expect(provider.searchCalls, asked + 1);
        // Given once: the next press is a live search again.
        await live(line);
        expect(provider.searchCalls, asked + 2);

        gate = provider.gate = Completer<void>();
        try {
          expect((await live({'q': 'red cur'})).$1, 422);
        } finally {
          // Nobody recorded the term: the search fails behind.
          gate.complete();
          await pumpEventQueue();
        }
        provider.noHits = {'red cur'};
        expect((await live({'q': 'red cur'})).$1, HttpStatus.ok);
        expect(provider.searchCalls, asked + 4);
      },
    );

    test('a live search cut off: a plain one still reads the cache at once, '
        'and a food typed since is in the kept answer', () async {
      // SYNTHESIZED: a USDA key, and an answer held back.
      db.setSetting(fdcApiKeySetting, 'placeholder-not-a-real-key');
      final before = usdaWait;
      addTearDown(() => usdaWait = before);
      usdaWait = const Duration(milliseconds: 300);
      Future<(int, _Json)> search({bool live = false}) => send(
        'GET',
        '/api/v1/nutrition/search',
        query: {'q': 'red curry paste', if (live) 'fresh': 'true'},
      );
      expect((await search()).$1, HttpStatus.ok);
      final gate = provider.gate = Completer<void>();
      try {
        expect((await search(live: true)).$1, 422);
        final (status, plain) = await search();
        expect((status, plain['cached']), (HttpStatus.ok, true));
      } finally {
        gate.complete();
        await pumpEventQueue();
      }
      final asked = provider.searchCalls;
      await type(_satay, 1, 'Red curry paste', '1 Tbsp (15 g)');
      final (_, body) = await search(live: true);
      expect(provider.searchCalls, asked, reason: 'the kept answer');
      expect(
        ((body['items'] as List).first as _Json)['fdc_id'],
        db.typedFoods().single.id,
      );
    });

    test('a plain search cut off stays a plain one, also after a live ask '
        'waited for it, and outlives the failure of another', () async {
      // SYNTHESIZED: a USDA key, answers held back, and one that fails.
      db.setSetting(fdcApiKeySetting, 'placeholder-not-a-real-key');
      final before = usdaWait;
      addTearDown(() => usdaWait = before);
      usdaWait = const Duration(milliseconds: 300);
      Future<int> search({bool live = false}) async => (await send(
        'GET',
        '/api/v1/nutrition/search',
        query: {'q': 'red curry paste', if (live) 'fresh': 'true'},
      )).$1;
      final failing = provider.gate = Completer<void>();
      expect(await search(live: true), 422);
      final gate = provider.gate = Completer<void>();
      try {
        expect(await search(), 422);
        failing.completeError(const NutritionProviderException('down'));
        await pumpEventQueue();
        final asked = provider.searchCalls;
        for (final live in [false, true, false]) {
          expect(await search(live: live), 422);
          expect(provider.searchCalls, asked, reason: 'live: $live');
        }
      } finally {
        gate.complete();
        await pumpEventQueue();
      }
    });

    test('with its id the food itself is changed, from the line it was typed '
        'on or from one that follows it: every line on it is counted again, '
        'nothing is decided, applied or offered', () async {
      Map<String, Object?> change(int id, String serving, int position) => {
        'raw': rawAt(_satay, position),
        'typed_food': {
          'id': id,
          'name': ' Ginger root ',
          'serving': serving,
          'figures': {'energy': 4},
        },
      };
      const miso = '$_pork#Miso Glaze';
      final typed = await type(_satay, 3, 'Ginger', '1 tsp (4 g)');
      final id = ((typed['match'] as _Json)['typed'] as _Json)['id'] as int;
      final (_, answer) = await put(_satay, 3, {
        'raw': typed['raw'],
        'fdc_id': id,
        'apply_to_all': true,
      });
      expect(answer['applied'], containsPair('lines', 2));
      final decided = db.decisionFor('ginger')!;

      final (status, body) = await put(
        _satay,
        3,
        change(id, ' 1 tsp (6 g) ', 3),
      );
      expect(status, HttpStatus.ok, reason: '$body');
      expect(body, isNot(contains('applied')));
      final item = (body['items'] as List)[3] as _Json;
      expect(item['others'], 0, reason: 'no offer is raised');
      expect(item['match'], containsPair('grams', 3));
      expect(item['match'], containsPair('status', 'overridden'));
      expect((item['match'] as _Json)['typed'], {
        'id': id,
        'name': 'Ginger root',
        'serving': '1 tsp (6 g)',
        'figures': {'energy': 4},
      });
      expect(db.typedFoods().single.id, id);
      expect(rowAt(miso, 6).grams, 1.5);

      // From a follower's sheet: it stays a follower.
      final (again, _) = await put(miso, 6, {
        ...change(id, '1 tsp (8 g)', 3),
        'raw': rawAt(miso, 6),
      });
      expect(again, HttpStatus.ok);
      expect((rowAt(miso, 6).status, rowAt(miso, 6).grams), ('auto', 2));
      expect(rowAt(_satay, 3).grams, 4);
      final now = db.decisionFor('ginger')!;
      expect(
        (now.fdcId, now.decidedAt, now.decidedBy),
        (decided.fdcId, decided.decidedAt, decided.decidedBy),
      );
      for (final who in [member, adminRead]) {
        final (refused, _) = await put(
          _satay,
          3,
          change(id, '1 tsp (9 g)', 3),
          as: who,
        );
        expect(refused, HttpStatus.forbidden);
      }
      final (moved, _) = await put(_satay, 3, {
        ...change(id, '1 tsp (9 g)', 3),
        'raw': 'ginger',
      });
      expect(moved, HttpStatus.conflict);
      expect(db.typedFood(id)!.serving, '1 tsp (8 g)');
    });

    test('a line that moved is a 409, no line a 404, a member a 403: no food '
        'is left behind', () async {
      final before = kept();
      final (moved, answer) = await put(_satay, 1, {
        ...body(),
        'raw': '1 tablespoon green curry paste',
      });
      expect(moved, HttpStatus.conflict);
      expect((answer['error'] as _Json)['code'], 'line_moved');
      final (none, _) = await put(_satay, 99, body()..remove('raw'));
      expect(none, HttpStatus.notFound);
      for (final who in [member, adminRead]) {
        final (status, _) = await put(_satay, 1, body(), as: who);
        expect(status, HttpStatus.forbidden);
      }
      expect(kept(), before);
    });

    test("the form's sentence: an admin's alone, with no USDA key, no request "
        'and no write', () async {
      expect(db.getSetting(fdcApiKeySetting), isNull);
      final before = kept();
      final calls = (provider.searchCalls, provider.foodCalls);
      final (status, answer) = await preview(_satay, 1, '1 Tbsp (15 g)');
      expect(status, HttpStatus.ok, reason: '$answer');
      expect(answer, {
        'state': 'counts',
        'grams': 15,
        'line_amount': '1 tablespoon',
        'servings': '1',
        'one': true,
        'ml_as_grams': false,
      });
      expect((await preview(_satay, 1, '100 g')).$2, {
        'state': 'unreadable',
        'line_amount': '1 tablespoon',
      });
      // A serving being typed, or one no save takes.
      for (final serving in ['', '1 Tb', '1 Tbsp', '(100001 g)']) {
        expect((await preview(_satay, 1, serving)).$2, {
          'state': 'silent',
        }, reason: serving);
      }
      for (final who in [member, adminRead]) {
        final (refused, _) = await preview(_satay, 1, '100 g', as: who);
        expect(refused, HttpStatus.forbidden);
      }
      final (moved, error) = await preview(_satay, 1, '100 g', raw: 'salt');
      expect(moved, HttpStatus.conflict);
      expect((error['error'] as _Json)['code'], 'line_moved');
      expect((await preview(_satay, 99, '100 g', raw: 'x')).$1, 409);
      expect(kept(), before);
      expect((provider.searchCalls, provider.foodCalls), calls);
    });

    test('on a typed food, a line skipped or weighed by hand keeps its grams: '
        "nothing is said; on USDA's food, the save weighs it anew", () async {
      for (final change in [
        {'skipped': true},
        {'grams': 4},
      ]) {
        final (status, _) = await put(_satay, 3, {
          'raw': rawAt(_satay, 3),
          ...change,
        });
        expect(status, HttpStatus.ok);
        expect(rowAt(_satay, 3).fdcId, 169231);
        expect((await preview(_satay, 3, '1 tsp (4 g)')).$2, {
          'state': 'counts',
          'grams': 2,
          'line_amount': '½ teaspoon',
          'servings': '½',
          'one': true,
          'ml_as_grams': false,
        }, reason: '$change');
      }
      final item = await type(_satay, 1, 'Red curry paste', '1 Tbsp (15 g)');
      final raw = item['raw'];
      expect(
        (await preview(_satay, 1, '1 Tbsp (18 g)')).$2,
        containsPair('grams', 18),
      );
      for (final change in [
        {'skipped': true},
        {'grams': 4},
      ]) {
        await put(_satay, 1, {'raw': raw, 'skipped': false});
        await put(_satay, 1, {'raw': raw, ...change});
        expect((await preview(_satay, 1, '1 Tbsp (18 g)')).$2, {
          'state': 'silent',
        }, reason: '$change');
      }
    });

    test('on a line that follows the typed food, a serving size it cannot be '
        'read through is not said to wait: the edit sends it to its USDA '
        'match', () async {
      const miso = '$_pork#Miso Glaze';
      // On USDA's own match a save is a person's pick, which waits.
      expect((rowAt(miso, 6).status, rowAt(miso, 6).fdcId), ('auto', 169231));
      expect((await preview(miso, 6, '100 g')).$2, {
        'state': 'unreadable',
        'line_amount': '¼ teaspoon',
      });
      final item = await type(_satay, 3, 'Ginger', '1 tsp (4 g)');
      final id = ((item['match'] as _Json)['typed'] as _Json)['id'] as int;
      await put(_satay, 3, {
        'raw': item['raw'],
        'fdc_id': id,
        'apply_to_all': true,
      });
      expect((rowAt(miso, 6).status, rowAt(miso, 6).fdcId), ('auto', id));
      expect((await preview(miso, 6, '1 tsp (8 g)')).$2['grams'], 2);
      expect((await preview(miso, 6, '100 g')).$2, {'state': 'silent'});
      // The person's own line does wait.
      expect((await preview(_satay, 3, '100 g')).$2, {
        'state': 'unreadable',
        'line_amount': '½ teaspoon',
      });
      final (status, _) = await put(miso, 6, {
        'raw': rawAt(miso, 6),
        'typed_food': {
          'id': id,
          'name': 'Ginger',
          'serving': '100 g',
          'figures': _salty,
        },
      });
      expect(status, HttpStatus.ok);
      expect((rowAt(miso, 6).fdcId, rowAt(miso, 6).grams), (169231, 0.5));
      expect((rowAt(_satay, 3).fdcId, rowAt(_satay, 3).grams), (id, null));
    });

    test('earlier foods are found by the words of their names', () async {
      for (final name in [
        'Red curry paste',
        'Thai Kitchen red curry paste',
        'Soy sauce',
        'Curry leaves',
        'Tomatoes',
      ]) {
        db.insertTypedFood(name, '1 Tbsp (15 g)', const {'energy': 20});
      }
      List<Object?> found(String text, {bool term = false}) => [
        for (final food in typedCandidates(db.typedFoods(), text, term: term))
          food['description'],
      ];
      // One side's words hold the other's; the fewest words apart first.
      expect(found('red curry paste'), [
        'Red curry paste',
        'Thai Kitchen red curry paste',
      ]);
      expect(found('Thai Kitchen red curry paste, spicy'), [
        'Thai Kitchen red curry paste',
        'Red curry paste',
      ]);
      expect(found('tomato'), ['Tomatoes']);
      expect(found('green curry paste'), isEmpty);
      expect(found(''), isEmpty);
      // The start of a word finds a food for a search term, never a line.
      expect(found('red cur'), isEmpty);
      expect(found('red cur', term: true).first, 'Red curry paste');
      expect(found('soy', term: true), ['Soy sauce']);
      expect(found('oy', term: true), isEmpty);
      // So does a word the item reader drops, as it is printed.
      for (final (half, name) in [
        ('unsa', 'Unsalted butter'),
        ('extra cru', 'Extra-crunchy panko'),
        ('large pit', 'Large pitted olives'),
      ]) {
        db.insertTypedFood(name, '1 Tbsp (14 g)', const {'energy': 9});
        expect(found(half, term: true), [name], reason: half);
        expect(found(half), isEmpty, reason: half);
      }
      expect(found('large', term: true), ['Large pitted olives']);
      expect(found('large'), isEmpty);
      // A name of nothing but such words is offered for them alone.
      db.insertTypedFood('Medium', '1 Tbsp (15 g)', const {'energy': 9});
      expect(found('tomato'), ['Tomatoes']);
      expect(found('tomato', term: true), ['Tomatoes']);
      expect(found('med', term: true), ['Medium']);
      const brands = 'ABCDEFGHI';
      for (final brand in brands.split('')) {
        db.insertTypedFood('Soy sauce $brand', '1 Tbsp (15 g)', const {
          'energy': 9,
        });
      }
      final eight = [
        'Soy sauce',
        for (final brand in brands.split('').take(7)) 'Soy sauce $brand',
      ];
      // By name, in whatever order the foods come.
      db.insertTypedFood('Curry blend', '1 tsp (2 g)', const {'energy': 7});
      for (final foods in [db.typedFoods(), db.typedFoods().reversed]) {
        List<Object?> order(String text, String key) => [
          for (final food in typedCandidates([...foods], text)) food[key],
        ];
        expect(order('curry', 'description').take(2), [
          'Curry blend',
          'Curry leaves',
        ]);
        expect(order('soy sauce', 'description'), eight);
      }
    });
  });

  group('the sentence says what the save stores (corpus)', () {
    // Line, serving, then: the sentence's amount and servings, and the
    // amount as the saved note writes it. A `servings` of null: from the
    // line's printed weight.
    const lines = [
      (
        '0288-maryland-crab-cakes',
        3,
        '¼ tsp (0.6 g)',
        3.6,
        '1½ teaspoons',
        '6',
        '1 1/2 teaspoon',
      ),
      (
        '1193-crispy-tempeh-with-sambal-sauce',
        8,
        '1 Tbsp (15 mL)',
        30.0,
        '2 tablespoons',
        '2',
        '2 tablespoon',
      ),
      (
        '0551-panang-beef-curry',
        2,
        '1 Tbsp (15 g)',
        45.0,
        '2–4 tablespoons (the midpoint)',
        '3',
        '2–4 tablespoon (the midpoint)',
      ),
      (
        '0179-classic-green-bean-casserole',
        4,
        '¼ cup (7 g)',
        170.097,
        '6 ounces',
        null,
        'from 6 ounce',
      ),
      (
        '0572-ultracreamy-hummus',
        0,
        '½ cup (130 g)',
        850.485,
        'printed weight',
        null,
        '2 × 425 g (printed weight)',
      ),
      (
        '0000-italian-style-turkey-meatballs',
        2,
        '1 slice (43 g)',
        86.0,
        '2 slices',
        '2',
        '2 slice',
      ),
      (
        '1163-struffoli-neapolitan-honey-balls',
        12,
        '1 cherry (5 g)',
        40.0,
        '8',
        '8',
        '8',
      ),
      (
        '0553-thai-style-stir-fried-noodles-with-chicken-and-broccolini',
        7,
        '1 Tbsp (18 g)',
        30.0,
        '1 tablespoon + 2 teaspoons',
        '1⅔',
        '1 tablespoon + 2 teaspoons',
      ),
      (
        '0601-grilled-glazed-pork-tenderloin-roast'
            '#Sweet and Spicy Hoisin Glaze',
        4,
        '2 Tbsp (32 g)',
        128.0,
        '½ cup',
        '4',
        '1/2 cup',
      ),
      // A line in cups on a serving in tablespoons.
      (
        '0750-easy-buttermilk-waffles',
        1,
        '3 Tbsp (23 g)',
        61.33,
        '½ cup',
        '2⅔',
        '1/2 cup',
      ),
      // One cookie and sixteen, one kiwi and two.
      (
        '0992-chocolate-cream-pie-with-oreo-cookie-crust',
        0,
        '1 cookie (11.3 g)',
        180.8,
        '16',
        '16',
        '16',
      ),
      (
        '0997-fresh-fruit-tart-with-pastry-cream',
        9,
        '1 kiwi (69 g)',
        138.0,
        '2',
        '2',
        '2',
      ),
      // A volume or a count the line prints in parentheses, in its own words.
      (
        '0918-baked-alaska',
        0,
        '⅔ cup (130 g)',
        780.0,
        '2 (1-pint) containers',
        '6',
        '2 (1-pint) containers',
      ),
      (
        '1155-champagne-cocktail',
        2,
        '5 fl oz (150 mL)',
        165.0,
        '½ cup + 3 tablespoons',
        '1⅒',
        '½ cup + 3 tablespoons',
      ),
      (
        '0331-spaghetti-puttanesca',
        5,
        '5 fillets (15 g)',
        24.0,
        '8',
        '1⅗',
        '8',
      ),
    ];

    for (final (file, position, serving, grams, amount, servings, note)
        in lines) {
      test('$file line $position on "$serving"', () async {
        final id = '$_source-$file';
        await cookFile(file.split('#').first);
        final ml = serving.contains('mL');
        final (status, said) = await preview(id, position, serving);
        expect(status, HttpStatus.ok, reason: '$said');
        expect(said, {
          'state': servings == null ? 'weight' : 'counts',
          'grams': closeTo(grams, 1e-9),
          'line_amount': amount,
          'servings': ?servings,
          if (servings != null) 'one': false,
          'ml_as_grams': ml,
        });
        await type(id, position, 'A package', serving);
        final match = (await itemAt(id, position))['match'] as _Json;
        expect(match['grams'], said['grams']);
        expect(match['hold'], isNull);
        final tail = ml ? '; mL read as grams' : '';
        expect(
          match['gram_basis'],
          servings == null
              ? '$note$tail'
              : '$note = ${said['servings']} servings of $serving$tail',
        );
      });
    }

    test('a serving of milliliters alone: the note of a rule that keeps a '
        'share says so too, and a line that waits says no calories per 100 g; '
        'nothing is said of 0 g or of typed grams', () async {
      final doughnuts = await cookFile('1105-yeasted-doughnuts');
      expect(rawAt(doughnuts, 3), '1½ cups milk');
      Future<Object?> note() async =>
          ((await itemAt(doughnuts, 3))['match'] as _Json)['gram_basis'];
      await type(doughnuts, 3, 'Whole milk', '1 cup (240 mL)');
      expect(
        await note(),
        startsWith(
          'discarded in cooking — only the cut dough counted; mL read as '
          'grams · approximation (the cut share',
        ),
      );
      final id = db.typedFoods().single.id;
      final (status, _) = await put(doughnuts, 3, {
        'raw': rawAt(doughnuts, 3),
        'fdc_id': id,
        'grams': 200,
      });
      expect(status, HttpStatus.ok);
      expect(await note(), isNot(contains('mL read as grams')));

      // A spoon of two that the steps discard whole.
      final soup = await cookFile('0002-classic-chicken-noodle-soup');
      expect(rawAt(soup, 5), '2 bay leaves');
      final bay = await type(soup, 5, 'Bay leaves', '1 leaf (1 mL)');
      expect((bay['match'] as _Json)['grams'], 0);
      expect(
        (bay['match'] as _Json)['gram_basis'],
        isNot(contains('mL read as grams')),
      );

      final balls = await cookFile('1163-struffoli-neapolitan-honey-balls');
      expect(rawAt(balls, 12), startsWith('8 candied cherries'));
      final waits = await type(balls, 12, 'Cherries', '2 Tbsp (30 mL)');
      expect((waits['match'] as _Json)['grams'], isNull);
      expect(waits['kcal_per_100g'], isNull);
      final weight = await type(
        balls,
        12,
        'Candied cherries',
        '2 Tbsp (30 g)',
        figures: {'energy': 100},
      );
      expect((weight['match'] as _Json)['grams'], isNull);
      expect(weight['kcal_per_100g'], closeTo(333.33, 0.01));
    });

    test('a serving the line cannot be read through, and a line with no '
        'amount: the save waits for one, whatever the recipe does with the '
        'line', () async {
      final crab = await cookFile('0288-maryland-crab-cakes');
      expect((await preview(crab, 3, '100 g')).$2, {
        'state': 'unreadable',
        'line_amount': '1½ teaspoons',
      });
      final sauce = await cookFile('0329-quick-tomato-sauce');
      expect(rawAt(sauce, 9), 'Ground black pepper');
      expect((await preview(sauce, 9, '¼ tsp (0.6 g)')).$2, {
        'state': 'no_amount',
      });
      for (final (id, position, serving) in [
        (crab, 3, '100 g'),
        (sauce, 9, '¼ tsp (0.6 g)'),
      ]) {
        final item = await type(id, position, 'Food on $id', serving);
        expect(item['match'], containsPair('grams', null));
        expect(item['match'], containsPair('hold', null));
      }
      for (final (file, position, raw, serving, amount, hold) in const [
        (
          '0755-blueberry-scones',
          0,
          '16 tablespoons (2 sticks) unsalted butter, frozen whole',
          '100 g',
          '16 tablespoons',
          null,
        ),
        (
          '0316-classic-french-fries',
          1,
          '2 quarts peanut oil',
          '100 g',
          '2 quarts',
          null,
        ),
        (
          '0114-breaded-chicken-cutlets',
          3,
          '¾ cup unbleached all-purpose flour',
          '31 g',
          '¾ cup',
          'coating',
        ),
      ]) {
        final id = await cookFile(file);
        expect(rawAt(id, position), raw);
        expect((await preview(id, position, serving)).$2, {
          'state': 'unreadable',
          'line_amount': amount,
        });
        final item = await type(id, position, 'Food on $id', serving);
        expect(item['match'], containsPair('grams', null));
        expect(item['match'], containsPair('hold', hold));
      }
    });

    test('a salt line with no amount: named as the form prefills it, the '
        "save counts the steps' salt, so nothing is said", () async {
      for (final (file, position, raw) in const [
        ('0019-butternut-squash-soup', 4, 'Table salt'),
        ('0000-italian-style-turkey-meatballs', 6, 'Salt and pepper'),
      ]) {
        final id = await cookFile(file);
        expect(rawAt(id, position), raw);
        const serving = '1 Tbsp (15 mL)';
        expect((await preview(id, position, serving)).$2, {'state': 'silent'});
        final item = await type(id, position, raw, serving);
        expect((item['match'] as _Json)['grams'], 5);
      }
    });

    test("amounts in a person's words, before any compute: a bottle, a "
        'bunch, two weights of one line', () async {
      final coq = saveFile('0451-coq-au-vin');
      expect(rawAt(coq, 9), startsWith('1 (750-milliliter) bottle'));
      expect(
        (await preview(coq, 9, '5 fl oz (150 mL)')).$2,
        containsPair('line_amount', '750 ml'),
      );
      for (final (file, position, serving, amount, grams) in const [
        (
          '1136-rose-sangria',
          0,
          '5 fl oz (150 mL)',
          '2 (750-ml) bottles',
          1500,
        ),
        (
          '0458-slow-cooker-beef-burgundy',
          5,
          '1 tsp (3 g)',
          '2 tablespoons + 2 teaspoons',
          24,
        ),
      ]) {
        final (_, said) = await preview(saveFile(file), position, serving);
        expect((said['line_amount'], said['grams']), (amount, grams));
      }
      final pasta = saveFile(
        '0323-spaghetti-with-pecorino-romano-and-black-pepper',
      );
      final (_, cheese) = await preview(pasta, 0, '1 oz (28 g)');
      expect(cheese, containsPair('line_amount', 'printed weight'));
      expect(cheese['grams'], closeTo(6 * 28.3495, 1e-6));
      final pork = saveFile('0540-pork-lo-mein');
      expect((await preview(pork, 14, '100 g')).$2, {
        'state': 'unreadable',
        'line_amount': '2 bunches',
      });
      for (final (file, position, raw, amount) in const [
        ('0510-goi-cuo-n-vietnamese-summer-rolls', 16, '12 leaves', null),
        ('0745-blueberry-pancakes', 9, '1–2 teaspoons vegetable oil', null),
        ('0288-maryland-crab-cakes', 1, '4 scallions', '½ cup'),
        // Neither its first amount nor its "plus" part: the first is named.
        (
          '0000-garlic-and-olive-oil-mashed-potatoes',
          3,
          '½ cup plus 2 tablespoons',
          '½ cup',
        ),
      ]) {
        final id = saveFile(file);
        expect(rawAt(id, position), startsWith(raw));
        expect((await preview(id, position, '100 g')).$2, {
          'state': 'unreadable',
          'line_amount': amount ?? raw.split(' ').take(2).join(' '),
        });
      }
      // SYNTHESIZED: no library line counts two loaves.
      expect(
        spokenLineAmount(const [
          Amount(
            measure: Measure.count,
            quantity: '2',
            unit: 'loaf',
            primary: true,
          ),
        ]),
        '2 loaves',
      );
    });

    // Why each says nothing: the save stores something else than the plain
    // weighing, which only the save knows.
    for (final (why, file, position, raw, serving) in const [
      (
        "a sauté's fat the steps pour off",
        '0002-classic-chicken-noodle-soup',
        0,
        '1 tablespoon vegetable oil',
        '1 Tbsp (14 g)',
      ),
      (
        'a seasoning of a breading station',
        '0416-lighter-chicken-parmesan',
        4,
        '1½ teaspoons garlic powder',
        '¼ tsp (0.8 g)',
      ),
      (
        'a dip',
        '0416-lighter-chicken-parmesan',
        6,
        '3 large egg whites',
        '1 white (33 g)',
      ),
      (
        'bay leaves the steps discard',
        '0002-classic-chicken-noodle-soup',
        5,
        '2 bay leaves',
        '1 leaf (0.02 g)',
      ),
      (
        'mussels bought in the shell',
        '0294-oven-steamed-mussels',
        6,
        '4 pounds mussels, scrubbed and debearded',
        '3 oz (85 g)',
      ),
      (
        'a braising liquid of which a part is kept: held',
        '0129-indoor-pulled-chicken',
        0,
        '1 cup chicken broth',
        '100 g',
      ),
      (
        'a rub used in part',
        '0616-barbecued-baby-back-ribs',
        3,
        '1 tablespoon plus ½ teaspoon paprika',
        '¼ tsp (0.6 g)',
      ),
      (
        "giblets weighed by the host's turkey",
        '0154-classic-roast-turkey#Giblet Pan Gravy',
        1,
        'Reserved turkey giblets, neck, and tailpiece',
        '4 oz (113 g)',
      ),
      (
        'an amount only a step prints',
        '0398-ultimate-grilled-pizza',
        4,
        'Vegetable oil',
        '1 Tbsp (14 g)',
      ),
      (
        'a coat line with no amount to name',
        '0115-chicken-katsu-crispy-pan-fried-chicken-cutlets',
        2,
        'Salt',
        '100 g',
      ),
      (
        'the second of two foods, the first thrown away: the save counts it',
        '1082-pesce-allacqua-pazza-southern-italianstyle-poached-fish',
        10,
        '12 parsley stems, plus 3 tablespoons chopped fresh parsley leaves',
        '1 Tbsp (4 g)',
      ),
      (
        'the same on a serving that cannot read it: a better one would',
        '1082-pesce-allacqua-pazza-southern-italianstyle-poached-fish',
        10,
        '12 parsley stems, plus 3 tablespoons chopped fresh parsley leaves',
        '30 g',
      ),
      (
        'a coat held already',
        '0257-pan-seared-salmon-steaks',
        2,
        '¼ cup cornstarch',
        '100 g',
      ),
      (
        "a line made from the recipe's own paste, which takes no food",
        '0548-thai-green-curry-with-chicken-broccoli-and-mushrooms',
        1,
        '1 recipe Green Curry Paste (recipe follows) or 2 tablespoons '
            'store-bought green curry paste',
        '1 Tbsp (15 g)',
      ),
    ]) {
      test('silent: $why', () async {
        await cookFile(file.split('#').first);
        final id = '$_source-$file';
        expect(rawAt(id, position), raw);
        expect((await preview(id, position, serving)).$2, {'state': 'silent'});
      });
    }

    // docs/API.md, the PUT's `typed_food`, W3: the sentence, then the save it
    // speaks of, on a serving that reads the first food and on one that reads
    // neither; and the same of an edit of the food the line then stands on.
    for (final (file, position, raw, serving) in const [
      (
        '0979-blueberry-pie',
        6,
        '2 teaspoons grated zest plus 2 teaspoons juice from 1 lemon',
        '1 tsp (5 g)',
      ),
      (
        '0005-avgolemono-greek-chicken-and-rice-soup-with-egg-and-lemon',
        9,
        '2 large eggs plus 2 large yolks',
        '1 egg (50 g)',
      ),
      (
        '0347-shrimp-fra-diavolo',
        11,
        '1½ teaspoons minced pepperoncini, plus 1 teaspoon brine',
        '1 Tbsp (15 g)',
      ),
      (
        '0607-grill-roasted-bone-in-pork-rib-roast'
            '#Orange Salsa with Cuban Flavors',
        0,
        '½ teaspoon grated orange zest plus 5 oranges peeled and segmented; '
            'each segment quartered crosswise',
        '1 tsp (2 g)',
      ),
    ]) {
      test('two foods: "$raw" waits for an amount, and the sentence says '
          'so', () async {
        await cookFile(file.split('#').first);
        final id = '$_source-$file';
        expect(rawAt(id, position), raw);
        for (final text in [serving, '30 g']) {
          expect((await preview(id, position, text)).$2, {
            'state': 'two_foods',
          }, reason: text);
          final item = await type(id, position, 'Food of $text', text);
          final food = db.typedFoods().singleWhere(
            (food) => food.name == 'Food of $text',
          );
          final row = rowAt(id, position);
          expect(
            (row.fdcId, row.status, row.grams, row.hold),
            (food.id, 'overridden', null, null),
          );
          expect(item['match'], containsPair('grams', null));
          // An edit of that food.
          expect((await preview(id, position, '1 Tbsp (16 g)')).$2, {
            'state': 'two_foods',
          });
          final (status, _) = await put(id, position, {
            'raw': raw,
            'typed_food': {
              'id': food.id,
              'name': food.name,
              'serving': '1 Tbsp (16 g)',
              'figures': _salty,
            },
          });
          expect(status, HttpStatus.ok);
          expect(rowAt(id, position).grams, isNull);
        }
      });
    }

    test('two foods, where the line does not come to wait for being two: '
        'silent', () async {
      const line = 11;
      final id = await cookFile('0347-shrimp-fra-diavolo');
      final raw = rawAt(id, line);
      await type(id, line, 'Pepperoncini', '1 Tbsp (15 g)');
      expect((await preview(id, line, '30 g')).$2, {'state': 'two_foods'});
      // A skip, or grams typed: an edit leaves either as it is. The skip
      // first: typed grams stay on the row under a later skip, and would be
      // what is read.
      for (final change in [
        {'skipped': true},
        {'grams': 13},
      ]) {
        await put(id, line, {'raw': raw, ...change});
        for (final serving in ['1 Tbsp (16 g)', '30 g']) {
          expect((await preview(id, line, serving)).$2, {
            'state': 'silent',
          }, reason: '$change $serving');
        }
      }

      /// [file] with line [raw] naming a second food. SYNTHESIZED: no library
      /// line takes no food, or is held with a coat, and names two.
      Recipe second(String file, String raw, String plus) {
        final recipe = loadCorpusRecipe('$file.yaml');
        final read = parseIngredientLine('$raw $plus');
        return recipe.copyWith(
          ingredients: [
            for (final group in recipe.ingredients)
              group.copyWith(
                items: [
                  for (final line in group.items)
                    if (line.raw == raw)
                      line.copyWith(
                        raw: '$raw $plus',
                        item: read.item,
                        prep: read.prep,
                        amounts: read.amounts,
                      )
                    else
                      line,
                ],
              ),
          ],
        );
      }

      // The save is refused: the line is made from the recipe's own paste.
      final curry = await cook(
        second(
          '0548-thai-green-curry-with-chicken-broccoli-and-mushrooms',
          '1 recipe Green Curry Paste (recipe follows) or 2 tablespoons '
              'store-bought green curry paste',
          'plus 1 teaspoon lime juice',
        ),
      );
      expect(namesSecondFood(rawAt(curry, 1)), isTrue);
      expect((await preview(curry, 1, '30 g')).$2, {'state': 'silent'});
      final (refused, _) = await put(curry, 1, {
        'raw': rawAt(curry, 1),
        'typed_food': {
          'name': 'Green curry paste',
          'serving': '30 g',
          'figures': _salty,
        },
      });
      expect(refused, HttpStatus.unprocessableEntity);

      // Skipped, so not held: its coat's hold comes with the save.
      final pork = await cookFile('0235-maple-glazed-pork-tenderloin');
      save(
        second(
          '0235-maple-glazed-pork-tenderloin',
          '2 teaspoons ground black pepper',
          'plus 1 teaspoon ground cumin',
        ),
      );
      expect(namesSecondFood(rawAt(pork, 9)), isTrue);
      await put(pork, 9, {'raw': rawAt(pork, 9), 'skipped': true});
      expect(rowAt(pork, 9).hold, isNull);
      expect((await preview(pork, 9, '30 g')).$2, {'state': 'silent'});
      final item = await type(pork, 9, 'Pepper', '30 g');
      expect(item['match'], containsPair('hold', 'coating'));
    });

    test('a printed weight and a part read through the serving: silent, the '
        'save counts both; on a serving that cannot read the part, the part '
        'waits', () async {
      final soup = await cookFile(
        '0032-spanish-chilled-almond-and-garlic-soup',
      );
      final position = nutritionLines(stored(soup)).indexWhere(
        (line) =>
            line.raw ==
            '2½ cups (8¾ ounces) plus ⅓ cup sliced blanched almonds',
      );
      expect((await preview(soup, position, '1 Tbsp (15 g)')).$2, {
        'state': 'silent',
      });
      expect((await preview(soup, position, '100 g')).$2, {
        'state': 'unreadable',
        'line_amount': '⅓ cup',
      });
      final waits = await type(soup, position, 'Almonds', '100 g');
      expect((waits['match'] as _Json)['grams'], isNull);
      final item = await type(soup, position, 'More almonds', '1 Tbsp (15 g)');
      expect((item['match'] as _Json)['grams'], closeTo(328.06, 0.01));
    });

    test('a recipe made apart with a part of its oil: the part is the line, '
        'one food', () async {
      final id = await cookFile(
        '0711-mujaddara-rice-and-lentils-with-crispy-onions',
      );
      expect(rawAt(id, 7), startsWith('1 recipe Crispy Onions, plus 3 tab'));
      expect((await preview(id, 7, '1 Tbsp (10 g)')).$2, {
        'state': 'counts',
        'grams': 30,
        'line_amount': '3 tablespoons',
        'servings': '3',
        'one': false,
        'ml_as_grams': false,
      });
    });
  }, skip: skipIfNoCorpus);

  group('earlier foods on later lines (corpus)', skip: skipIfNoCorpus, () {
    test('applied to its ingredient: the other crab cakes and a flavored '
        'butter count it, and the corn made with the butter is re-read; '
        'withdrawn, they wait again', () async {
      final crab = await cookFile('0288-maryland-crab-cakes');
      final best = await cookFile('0289-best-crab-cakes');
      final corn = await cookFile('0657-grilled-corn-with-flavored-butter');
      final butter = '$corn#Spicy Old Bay Butter';
      final (onButter, _) = await put(corn, 0, {
        'raw': rawAt(corn, 0),
        'child': corn,
        'section': 'Spicy Old Bay Butter',
      });
      expect(onButter, HttpStatus.ok);
      final cornBefore = rowAt(corn, 0).grams!;

      final typed = await type(crab, 3, 'Old Bay seasoning', '¼ tsp (0.6 g)');
      expect((typed['others'], typed['others_lines']), (2, 2));
      final id = db.typedFoods().single.id;
      final (status, body) = await put(crab, 3, {
        'raw': typed['raw'],
        'fdc_id': id,
        'apply_to_all': true,
      });
      expect(status, HttpStatus.ok, reason: '$body');
      expect(body['applied'], containsPair('lines', 2));
      expect(db.typedFoods(), hasLength(1));
      expect((rowAt(best, 13).fdcId, rowAt(best, 13).grams), (id, 1.2));
      expect((rowAt(butter, 3).fdcId, rowAt(butter, 3).grams), (id, 3.6));
      expect(rowAt(corn, 0).grams, closeTo(cornBefore + 3.6, 1e-6));
      // A follower's sheet opens the same form.
      expect(
        ((await itemAt(best, 13))['match'] as _Json)['typed'],
        containsPair('id', id),
      );

      final (withdrawn, answer) = await put(crab, 3, {
        'raw': typed['raw'],
        'withdraw': true,
      });
      expect(withdrawn, HttpStatus.ok, reason: '$answer');
      expect((rowAt(best, 13).fdcId, rowAt(best, 13).grams), (null, null));
      expect((rowAt(butter, 3).fdcId, rowAt(butter, 3).grams), (null, null));
      expect(rowAt(corn, 0).grams, closeTo(cornBefore, 1e-6));
    });

    test('listed first on the lines that name it and in the food search, '
        'which caches none of it', () async {
      final gado = await cookFile('1192-gado-gado');
      final curry = await cookFile('0551-panang-beef-curry');
      final soup = await cookFile('0517-thai-style-chicken-soup');
      await type(gado, 0, 'Red curry paste', '1 Tbsp (15 g)');
      final id = db.typedFoods().single.id;
      final offer = {
        'fdc_id': id,
        'description': 'Red curry paste',
        'data_type': 'Typed from a package',
        'confidence': 1,
      };
      Object? first(Object? list) => (list! as List).first;
      for (final (recipe, position) in [(curry, 2), (soup, 11)]) {
        // An admin's read token included.
        for (final who in [admin, adminRead]) {
          final item = await itemAt(recipe, position, as: who);
          expect(first(item['candidates']), offer);
        }
        final seen = await itemAt(recipe, position, as: member);
        expect(jsonEncode(seen), isNot(contains('Typed from a package')));
        // Another ingredient's key: an offer, not a decision.
        expect(rowAt(recipe, position).fdcId, isNull);
      }

      // SYNTHESIZED: a USDA key; no request leaves the recordings.
      db.setSetting(fdcApiKeySetting, 'placeholder-not-a-real-key');
      Future<_Json> search(Map<String, String> query) async {
        final (status, body) = await send(
          'GET',
          '/api/v1/nutrition/search',
          query: query,
        );
        expect(status, HttpStatus.ok, reason: '$body');
        return body;
      }

      provider.noHits = {'curry paste', 'red cur', 'thai red curry paste'};
      final term = await search({'q': 'curry paste'});
      expect(first(term['items']), offer);
      expect(term['query'], 'curry paste');
      expect(
        db.fdcSearchCacheGet('hand:curry paste'),
        '[]',
        reason: "USDA's own",
      );
      expect(first((await search({'q': 'red cur'}))['items']), offer);
      final line = await search({'recipe': curry, 'position': '2'});
      expect(first(line['items']), offer);

      final (status, _) = await put(curry, 2, {
        'raw': rawAt(curry, 2),
        'fdc_id': id,
      });
      expect(status, HttpStatus.ok);
      expect((rowAt(curry, 2).fdcId, rowAt(curry, 2).grams), (id, 45));
    });
  });
}
