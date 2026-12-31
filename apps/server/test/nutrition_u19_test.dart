// Run 095 U19 + U20 (2026-12-04): "Search live" asks for the LINE.
//
// `GET /api/v1/nutrition/search?recipe=&position=[&section=]` answers a
// line's own search — the cache row the line reads (the matches GET's
// `candidates_query`), ranked with the line's own flags and record moves in
// its recipe ([candidatesForLine]); `fresh=true` replaces THAT row. A typed
// `q` keeps today's path (re-keyed, ranked with no line flags).
//
// Driven through the production middleware chain (`buildAppMiddleware`)
// over a real socket, on the recorded FDC answers (FixtureProvider) and the
// real corpus recipes. The corpus group skips without SALT_CORPUS_DIR; every
// corpus read sits in its setUpAll or a test body. Synthesized inputs are
// the negative paths only (an unknown recipe id, a bad position, a section
// title no recipe has, the credentials and the placeholder FDC key), each
// STATED where it is used.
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
import 'package:salt_server/src/logging/log_store.dart';
import 'package:salt_server/src/nutrition/engine.dart';
import 'package:salt_server/src/nutrition/provider.dart';
import 'package:salt_server/src/search/search_service.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:test/test.dart';

import '../routes/api/v1/nutrition/search.dart' as search_route;
import '../routes/api/v1/recipes/[id]/nutrition/matches/index.dart'
    as matches_route;
import 'support/corpus.dart';
import 'support/fdc_fixtures.dart';

/// The recorded provider, recording every search it is asked.
class _Asked implements NutritionProvider {
  _Asked(this.inner);
  final FixtureProvider inner;
  final List<String> asked = [];

  @override
  Future<List<FdcCandidate>> search(String query) {
    asked.add(query);
    return inner.search(query);
  }

  @override
  Future<FdcFood?> food(int fdcId) => inner.food(fdcId);
}

/// The first record of a list as the wire carries it.
Object? _lead(Object? items) => ((items! as List).first as Map)['fdc_id'];

FutureOr<Response> _dispatch(RequestContext context) {
  final path = context.request.uri.path;
  if (path == '/api/v1/nutrition/search') {
    return search_route.onRequest(context);
  }
  final matches = RegExp(
    r'^/api/v1/recipes/([^/]+)/nutrition/matches$',
  ).firstMatch(path);
  if (matches != null) {
    return matches_route.onRequest(context, matches.group(1)!);
  }
  return Response(statusCode: HttpStatus.notFound, body: 'no route');
}

const _salmon = 'atk-tv-2023-0259-miso-marinated-salmon';
const _stew = 'atk-tv-2023-0005-best-beef-stew';
const _brisket =
    'atk-tv-2023-0224-braised-brisket-with-pomegranate-cumin-and-cilantro';
const _glazed = 'atk-tv-2023-0262-glazed-salmon';
const _corned = 'atk-tv-2023-0091-home-corned-beef-with-vegetables';
const _mujaddara =
    'atk-tv-2023-0711-mujaddara-rice-and-lentils-with-crispy-onions';
const _glaze = 'Soy-Mustard Glaze';

void main() {
  late Directory tempDir;
  late ServerConfig config;
  late SaltDatabase db;
  late HttpServer server;
  late Uri baseUri;
  late _Asked provider;
  late String adminFull;
  late String adminRead;
  late String memberFull;
  late int adminId;

  setUpAll(() async {
    tempDir = Directory.systemTemp.createTempSync('salt-u19-');
    config = ServerConfig.fromEnvironment(
      environment: {'DATA_DIR': tempDir.path, 'LOG_LEVEL': 'ERROR'},
    );
    configureLogging(config);
    db = SaltDatabase.open(config.dbPath)
      ..upsertSource(slug: 'atk', name: 'ATK', type: 'epub');
    provider = _Asked(FixtureProvider(pending: pendingSearches));
    final pipeline = buildAppMiddleware(
      _dispatch,
      config: config,
      database: db,
      authRuntime: AuthRuntime(),
      nutritionProvider: provider,
      searchRateLimiter: RequestRateLimiter(maxRequests: 0),
      searchService: () => InlineSearchService(db),
      logStore: LogStore(directory: config.logDir),
    );
    server = await serve(pipeline, InternetAddress.loopbackIPv4, 0);
    baseUri = Uri.parse('http://127.0.0.1:${server.port}');
    // Synthesized credentials: auth inputs cannot come from the corpus.
    const placeholderHash = 'not-a-hash; nothing signs in with a password';
    adminId = db.createUser(
      username: 'u19-admin',
      passwordHash: placeholderHash,
      role: 'admin',
    );
    final memberId = db.createUser(
      username: 'u19-member',
      passwordHash: placeholderHash,
      role: 'member',
    );
    String pat(int userId, String scope) {
      final minted = generatePat();
      db.createApiToken(
        userId: userId,
        name: '$scope pat',
        prefix: minted.prefix,
        tokenHash: hashToken(minted.token),
        scope: scope,
      );
      return minted.token;
    }

    adminFull = pat(adminId, 'full');
    adminRead = pat(adminId, 'read');
    memberFull = pat(memberId, 'full');
    // Synthesized (an API key cannot come from the corpus); never sent:
    // the provider is the recordings.
    db.setSetting(fdcApiKeySetting, 'u19-placeholder-not-a-real-key');
  });

  tearDownAll(() async {
    await server.close(force: true);
    db.dispose();
    tempDir.deleteSync(recursive: true);
  });

  /// A GET of [path] with [headers] (default: the admin's full-scope PAT).
  Future<(int, Map<String, dynamic>)> get(
    String path, {
    Map<String, String>? headers,
  }) async {
    final client = HttpClient();
    try {
      final request = await client.getUrl(baseUri.resolve(path));
      (headers ?? {'Authorization': 'Bearer $adminFull'}).forEach(
        request.headers.set,
      );
      final response = await request.close();
      final body = await utf8.decoder.bind(response).join();
      return (response.statusCode, jsonDecode(body) as Map<String, dynamic>);
    } finally {
      client.close();
    }
  }

  String? message(Map<String, dynamic> body) =>
      (body['error'] as Map<String, dynamic>?)?['message'] as String?;

  /// The line's search (the route's `recipe` / `position` / `section`).
  String lineSearch(
    String recipe,
    int position, {
    String? section,
    bool fresh = false,
  }) => Uri(
    path: '/api/v1/nutrition/search',
    queryParameters: {
      'recipe': recipe,
      'position': '$position',
      'section': ?section,
      if (fresh) 'fresh': 'true',
    },
  ).toString();

  /// A typed term's search (today's path).
  String termSearch(String q, {bool fresh = false}) => Uri(
    path: '/api/v1/nutrition/search',
    queryParameters: {'q': q, if (fresh) 'fresh': 'true'},
  ).toString();

  /// The matches GET's entry for [position] of [recipe] (or its [section]).
  Future<Map<String, dynamic>> sheetLine(
    String recipe,
    int position, {
    String? section,
  }) async {
    final (status, body) = await get(
      Uri(
        path: '/api/v1/recipes/$recipe/nutrition/matches',
        queryParameters: {'section': ?section},
      ).toString(),
    );
    expect(status, HttpStatus.ok, reason: '$body');
    return (body['items'] as List)[position] as Map<String, dynamic>;
  }

  group('corpusless: the term path and the refusals', () {
    test('without `recipe` the route is the term search, byte for byte: '
        '`position` / `section` alone are no line', () async {
      final asked = provider.asked.length;
      final (status, body) = await get(
        '/api/v1/nutrition/search?position=3&section=x',
      );
      expect(status, HttpStatus.unprocessableEntity);
      expect(message(body), 'Pass a search term as ?q=.');
      final (long, longBody) = await get(termSearch('a' * 121));
      expect(long, HttpStatus.unprocessableEntity);
      expect(
        message(longBody),
        'Search term is too long (120 characters max).',
      );
      expect(provider.asked.length, asked, reason: 'no FDC call');
    });

    test("an unknown recipe is the matches routes' 404, with no q and no "
        'FDC call', () async {
      // STATED synthesized: an id no recipe has (a negative path).
      final asked = provider.asked.length;
      final (status, body) = await get(lineSearch('u19-no-such-recipe', 0));
      expect(status, HttpStatus.notFound, reason: '$body');
      expect(message(body), 'recipe not found: u19-no-such-recipe');
      expect(provider.asked.length, asked);
    });

    test(
      'the guards come first, in their order: a member, a read-scope '
      'PAT, a cross-site cookie are refused before the line is read',
      () async {
        final asked = provider.asked.length;
        // An unknown recipe: a guard placed after the lookup would answer 404.
        final path = lineSearch('u19-no-such-recipe', 0, fresh: true);
        final (member, _) = await get(
          path,
          headers: {'Authorization': 'Bearer $memberFull'},
        );
        expect(member, HttpStatus.forbidden);
        final (read, _) = await get(
          path,
          headers: {'Authorization': 'Bearer $adminRead'},
        );
        expect(read, HttpStatus.forbidden);
        final token = generateOpaqueToken();
        db.createSession(
          tokenHash: hashToken(token),
          userId: adminId,
          expiresAt: DateTime.now().toUtc().add(const Duration(hours: 1)),
          remember: false,
        );
        final (crossSite, crossBody) = await get(
          path,
          headers: {
            'Cookie': '$sessionCookieName=$token',
            'Sec-Fetch-Site': 'cross-site',
          },
        );
        expect(crossSite, HttpStatus.forbidden);
        expect((crossBody['error'] as Map)['code'], 'csrf');
        expect(provider.asked.length, asked);
      },
    );
  });

  group(
    'corpus: the line search (recorded FDC answers)',
    skip: skipIfNoCorpus,
    () {
      setUpAll(() async {
        for (final file in [
          '0259-miso-marinated-salmon.yaml',
          '0005-best-beef-stew.yaml',
          '0224-braised-brisket-with-pomegranate-cumin-and-cilantro.yaml',
          '0262-glazed-salmon.yaml',
          '0091-home-corned-beef-with-vegetables.yaml',
          '0711-mujaddara-rice-and-lentils-with-crispy-onions.yaml',
        ]) {
          final recipe = loadCorpusRecipe(file);
          db.upsertRecipe(recipe, sourceSlug: 'atk', contentHash: recipe.id);
        }
        // The rows the sheet lists candidates for (the miso salmon is left
        // uncomputed: its mirin row is the U19 test's to ask).
        for (final id in [_stew, _brisket, _corned, _mujaddara]) {
          final recipe = db.recipeByIdOrSlug(id)!.recipe;
          expect(await matchAndCompute(db, provider, recipe), isNull);
        }
        final section = nutritionRecipeOf(db, sectionKeyOf(_glazed, _glaze))!;
        expect(await matchAndCompute(db, provider, section.recipe), isNull);
      });

      /// The stored row of [query] in the search cache, as SQLite holds it.
      List<Object?>? row(String query) {
        final raw = sqlite3.open(config.dbPath);
        try {
          final found = raw.select(
            'SELECT query, response, fetched_at FROM fdc_search_cache '
            'WHERE query = ?',
            [query],
          );
          return found.isEmpty ? null : found.single.values;
        } finally {
          raw.dispose();
        }
      }

      void age(String query) {
        sqlite3.open(config.dbPath)
          ..execute(
            "UPDATE fdc_search_cache SET fetched_at = '2026-01-01 00:00:00' "
            'WHERE query = ?',
            [query],
          )
          ..dispose();
      }

      test('U19: a fresh LINE search asks FDC for the answer the mirin line '
          "reads ('sherry', its candidates_query) and no other, replaces THAT "
          "row, and leaves 'wine dessert dry' byte for byte; the typed term "
          "still asks 'wine dessert dry'", () async {
        final line = await sheetLine(_salmon, 3);
        expect(line['raw'], '3 tablespoons mirin');
        expect(line['candidates_query'], 'sherry');
        // Today's path, as it is: the typed term is re-keyed.
        final (typed, typedBody) = await get(termSearch('sherry'));
        expect(typed, HttpStatus.ok, reason: '$typedBody');
        expect(typedBody['query'], 'wine dessert dry');
        // The line's own row exists (asked once if the cache lacks it).
        final (first, _) = await get(lineSearch(_salmon, 3));
        expect(first, HttpStatus.ok);
        age('sherry');
        age('hand:wine dessert dry');
        final wine = row('hand:wine dessert dry');
        expect(wine, isNotNull, reason: "the typed term's own row");
        final asked = provider.asked.length;
        final (status, body) = await get(lineSearch(_salmon, 3, fresh: true));
        expect(status, HttpStatus.ok, reason: '$body');
        expect(provider.asked.sublist(asked), ['sherry']);
        expect(body['query'], line['candidates_query']);
        expect(body['cached'], isFalse);
        expect(
          row('sherry')![2],
          isNot('2026-01-01 00:00:00'),
          reason: 'moved',
        );
        expect(row('hand:wine dessert dry'), wine, reason: 'byte for byte');
        expect(_lead(body['items']), 2710692);
        // The same press through `q` (today's app): another row is asked.
        final before = provider.asked.length;
        final (_, todayBody) = await get(termSearch('sherry', fresh: true));
        expect(provider.asked.sublist(before), ['wine dessert dry']);
        expect(todayBody['query'], 'wine dessert dry');
        // … and it is the search's own, never the one a line reads.
        expect(row('hand:wine dessert dry')![2], isNot(wine![2]));
        expect(row('wine dessert dry'), isNull);
      });

      test("U20: the unbleached flour line's search leads with the sheet's "
          'record (789951); the typed term of the same words still leads with '
          'the bleached 789890', () async {
        final line = await sheetLine(_stew, 7);
        expect(line['raw'], '¼ cup unbleached all-purpose flour');
        expect(_lead(line['candidates']), 789951);
        final asked = provider.asked.length;
        final (_, body) = await get(lineSearch(_stew, 7));
        expect(_lead(body['items']), 789951);
        final term = line['candidates_query'] as String;
        final (_, typed) = await get(termSearch(term));
        expect(_lead(typed['items']), 789890);
        expect(provider.asked.length, asked, reason: 'both from the cache');
      });

      test(
        'a cached line searched NOT fresh spends no request and answers the '
        "matches GET's candidates — same ids, order and confidences, its "
        'query and cached_at: a plain line, a section line, a record move',
        () async {
          for (final (recipe, section, position, lead) in [
            (_stew, null, 7, 789951),
            (_glazed, _glaze, 2, 2710692),
            // trimDepthRecord: "fat trimmed to ¼ inch" moves 168743 → 173128.
            (_brisket, null, 0, 173128),
            // The one library line whose list moves by its RECIPE (measured on
            // the library: 1 of every line): the step-printed trim moves
            // 168743 → 173128 only when ranked in its recipe.
            (_corned, null, 0, 173128),
            // A sub-recipe line: its weighedLine ("3 tablespoons reserved
            // oil") is what the sheet matches and asks; the line as written
            // ("1 recipe Crispy Onions, …") reads another key.
            (_mujaddara, null, 7, 2710180),
          ]) {
            final reason = '$recipe|$section|$position';
            final line = await sheetLine(recipe, position, section: section);
            final asked = provider.asked.length;
            final (status, body) = await get(
              lineSearch(recipe, position, section: section),
            );
            expect(status, HttpStatus.ok, reason: '$reason $body');
            expect(provider.asked.length, asked, reason: reason);
            expect(body['items'], line['candidates'], reason: reason);
            expect(
              _lead(body['items']),
              lead,
              reason: reason,
            );
            expect(body['query'], line['candidates_query'], reason: reason);
            expect(
              body['cached_at'],
              line['candidates_cached_at'],
              reason: reason,
            );
            expect(body['cached'], isTrue, reason: reason);
          }
        },
      );

      test(
        'a line search refuses as the matches routes do: a bad position '
        '422, a position past the last line 404, an unknown section 404',
        () async {
          final asked = provider.asked.length;
          // STATED synthesized negative paths: positions and a section title no
          // recipe has.
          for (final (path, status, text) in [
            (
              '/api/v1/nutrition/search?recipe=$_stew',
              HttpStatus.unprocessableEntity,
              'Position must be a non-negative index.',
            ),
            (
              '/api/v1/nutrition/search?recipe=$_stew&position=x',
              HttpStatus.unprocessableEntity,
              'Position must be a non-negative index.',
            ),
            (
              lineSearch(_stew, -1),
              HttpStatus.unprocessableEntity,
              'Position must be a non-negative index.',
            ),
            (
              lineSearch(_stew, 19),
              HttpStatus.notFound,
              'No ingredient line at position 19.',
            ),
            (
              lineSearch(_glazed, 0, section: 'No Such Glaze'),
              HttpStatus.notFound,
              'No section with that title.',
            ),
          ]) {
            final (got, body) = await get(path);
            expect((got, message(body)), (status, text), reason: path);
          }
          expect(provider.asked.length, asked);
        },
      );

      test('a line the matcher never searches (water) answers no items and '
          'asks nothing, even fresh: its query the key its words read, '
          'cached when a stored answer stands', () async {
        for (final position in [16]) {
          final line = await sheetLine(_stew, position);
          expect(line['raw'], '½ cup water');
          expect(line['candidates'], isEmpty, reason: '${line['raw']}');
          // Re-pinned v139 (H, 2026-12-10): the matches GET reports no search
          // for a line the matcher never searches (it gave 'water' here);
          // the line search still names the key, as before.
          expect(line['candidates_query'], isNull);
          expect(line['candidates_cached_at'], isNull);
          final asked = provider.asked.length;
          final (status, body) = await get(
            lineSearch(_stew, position, fresh: true),
          );
          expect(status, HttpStatus.ok, reason: '$body');
          expect(provider.asked.length, asked, reason: '${line['raw']}');
          expect(body['items'], isEmpty);
          expect(body['query'], 'water');
          expect(body['cached_at'], isNull);
          expect(body['cached'], isFalse);
        }
      });

      test('the FDC key check holds on the line path', () async {
        db.deleteSetting(fdcApiKeySetting);
        addTearDown(
          () =>
              db.setSetting(fdcApiKeySetting, 'u19-placeholder-not-a-real-key'),
        );
        final (status, body) = await get(lineSearch(_stew, 7, fresh: true));
        expect(status, HttpStatus.unprocessableEntity);
        expect(message(body), startsWith('No FoodData Central API key'));
      });

      test('the no-hits rule on the line path: a fresh empty answer is '
          'reported and does not evict the stored one with hits', () async {
        final line = await sheetLine(_stew, 7);
        final key = line['candidates_query'] as String;
        final stored = row(key);
        // STATED synthesized: FDC answering a recorded query with no hits (the
        // recordings cannot supply that for a query they hold).
        provider.inner.noHits = {key};
        addTearDown(() => provider.inner.noHits = {});
        final asked = provider.asked.length;
        final (status, body) = await get(lineSearch(_stew, 7, fresh: true));
        expect(status, HttpStatus.ok, reason: '$body');
        expect(provider.asked.sublist(asked), [key]);
        expect(body['items'], isEmpty);
        expect(body['cached'], isFalse);
        expect(row(key), stored, reason: 'row kept');
        expect((await sheetLine(_stew, 7))['candidates'], line['candidates']);
      });
    },
  );
}
