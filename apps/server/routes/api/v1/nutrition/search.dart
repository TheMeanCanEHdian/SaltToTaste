import 'dart:async';

import 'package:dart_frog/dart_frog.dart';
import 'package:salt_server/src/bootstrap.dart' show fdcApiKeySetting;
import 'package:salt_server/src/db/salt_database.dart';
import 'package:salt_server/src/exceptions.dart';
import 'package:salt_server/src/handlers/nutrition_handlers.dart';
import 'package:salt_server/src/http/method_guard.dart';
import 'package:salt_server/src/middleware/auth.dart';
import 'package:salt_server/src/nutrition/engine.dart' show nutritionLines;
import 'package:salt_server/src/nutrition/provider.dart';
import 'package:salt_shared/salt_shared.dart';

/// The searches [usdaWait] cut off, by the term or the line asked, each with
/// when: they run on, and the next ask of the same is given their answer.
/// Without it a `fresh` one, which reads no cache, would start USDA over at
/// every try and never show what the try before fetched. One that fails is
/// dropped. A plain ask never waits for a `fresh` one: it reads the cache. By
/// database, so that no answer outlives the one it was read from.
final _late =
    Expando<
      Map<
        Object,
        ({Future<Map<String, Object?>> body, bool fresh, DateTime at})
      >
    >();

/// `GET /api/v1/nutrition/search?q=<term>` (admin, full scope) — search USDA
/// FoodData Central for a term and return ranked candidates, so an admin can
/// re-pick a match by hand when none of the auto-found candidates fit.
///
/// Admin + full scope because a cache miss SPENDS the FDC request budget;
/// the per-line `matches` GET stays cache-only so members never can. Where a
/// term's answer is kept: `handSearchKey` (engine.dart).
///
/// `?recipe=<id-or-slug>&position=<n>[&section=<title>]` (Run 095 U19 +
/// U20): the line's own search instead of a term — the answer its matches
/// GET reads, ranked as the line ([foodSearchBody]'s `line`); `q` is not
/// read. 404 for an unknown recipe, section or line, 422 for a bad position
/// (the matches routes' own failures). No `raw` guard: the pick that follows
/// is guarded by the PUT's `line_moved`.
///
/// `&serving=<text>&raw=<line text>` beside a line: not a search but what the
/// line would count on a food typed with that serving size
/// ([servingPreviewBody]); no request, no write, and no key needed.
///
/// With no USDA key, or USDA failing or slow ([usdaWait]), the foods typed
/// from their packages that match are answered all the same, `usda_error`
/// beside them; with none, the 422.
Future<Response> onRequest(RequestContext context) async {
  requireGet(context);
  final user = requireAdmin(context);
  requireFullScope(user);
  // Not cross-site drivable: a cache miss spends up to 2 calls of a 900/hr
  // shared FDC budget and writes a cache row, and requireCsrf gates mutating
  // METHODS only. Above every line below it, because the guard exists to stop
  // the COST — including the cache keys an unguarded drive would mint.
  requireNotCrossSite(context);
  final params = context.request.uri.queryParameters;
  final query = params['q']?.trim() ?? '';
  // `fresh=true`: bypass the search cache and replace the search's own row
  // (engine `handSearchKey`; with a line, the row the line reads) — a person
  // asking for a live answer, which costs one FDC request.
  final freshParam = params['fresh'];
  if (freshParam != null && freshParam != 'true' && freshParam != 'false') {
    throw const ValidationException("'fresh' must be true or false.");
  }
  final fresh = freshParam == 'true';
  final db = context.read<SaltDatabase>();
  // Run 095 U19 + U20: `recipe` + `position` (+ `section`) — a LINE's own
  // search (its cache key, its flags, in its recipe); `q` is then not read.
  // Resolved as the matches routes resolve them, with their failures.
  final recipeParam = params['recipe'];
  ({Recipe recipe, int position})? line;
  if (recipeParam != null) {
    final found = db.recipeByIdOrSlug(recipeParam);
    if (found == null) {
      throw NotFoundException('recipe not found: $recipeParam');
    }
    final target = routeRecipeOf(db, found.recipe, params['section']);
    final position = int.tryParse(params['position'] ?? '');
    if (position == null || position < 0) {
      throw const ValidationException('Position must be a non-negative index.');
    }
    if (params['serving'] case final serving?) {
      return Response.json(
        body: await servingPreviewBody(
          db,
          target,
          position,
          raw: params['raw'],
          serving: serving,
        ),
      );
    }
    line = (recipe: target, position: position);
  } else {
    if (query.isEmpty) {
      throw const ValidationException('Pass a search term as ?q=.');
    }
    // Bounded so a caller cannot mint unbounded cache keys.
    if (query.length > 120) {
      throw const ValidationException(
        'Search term is too long (120 characters max).',
      );
    }
  }
  Response withoutUsda(ValidationException error) {
    final typed = typedSearchItems(db, query, line: line);
    if (typed.isEmpty) throw error;
    return Response.json(
      body: {
        'items': typed,
        'usda_error': {'code': error.code, 'message': error.message},
      },
    );
  }

  final key = db.getSetting(fdcApiKeySetting);
  if (key == null || key.isEmpty) {
    return withoutUsda(
      const ValidationException(
        'No FoodData Central API key is configured. Add one in '
        'Settings → Nutrition first (free at api.data.gov/signup).',
      ),
    );
  }
  final late = (_late[db] ??= {})
    ..removeWhere(
      (_, search) => DateTime.now().difference(search.at) > lateSearchKept,
    );
  final asked = line == null
      ? query
      : (
          line.recipe.id,
          nutritionLines(line.recipe).elementAtOrNull(line.position)?.raw,
        );
  final kept = fresh || late[asked]?.fresh == false ? late.remove(asked) : null;
  final body =
      kept?.body ??
      foodSearchBody(
        db,
        context.read<NutritionProvider>(),
        query,
        fresh: fresh,
        line: line,
      );
  try {
    final answer = await body.timeout(
      usdaWait,
      onTimeout: () {
        // Kept as it was started, whoever waited for it last.
        final live = kept?.fresh ?? fresh;
        late[asked] = (body: body, fresh: live, at: DateTime.now());
        unawaited(
          body.then(
            (_) {},
            onError: (_) =>
                late.removeWhere((_, search) => identical(search.body, body)),
          ),
        );
        // USDA is slow here, not unreachable: the words blame no
        // connection.
        throw const NutritionProviderException(
          'FoodData Central is slow to answer. '
          'Try again in a little while.',
        );
      },
    );
    return Response.json(
      body: {
        ...answer,
        // A kept answer is minutes old; the typed foods are those of now.
        if (kept != null)
          'items': [
            ...typedSearchItems(db, query, line: line),
            for (final item in answer['items']! as List<Map<String, Object?>>)
              if (!isTypedFoodId(item['fdc_id'] as int?)) item,
          ],
      },
    );
    // A provider failure (rejected key, drained hourly budget, FDC outage)
    // is an expected, actionable condition — a 422 with the provider's own
    // message, exactly like the sibling nutrition routes, never a 500
    // (review B15).
  } on NutritionProviderException catch (error) {
    return withoutUsda(ValidationException(error.message));
  }
}
