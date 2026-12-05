import 'package:dart_frog/dart_frog.dart';
import 'package:salt_server/src/bootstrap.dart' show fdcApiKeySetting;
import 'package:salt_server/src/db/salt_database.dart';
import 'package:salt_server/src/exceptions.dart';
import 'package:salt_server/src/handlers/nutrition_handlers.dart';
import 'package:salt_server/src/http/method_guard.dart';
import 'package:salt_server/src/middleware/auth.dart';
import 'package:salt_server/src/nutrition/provider.dart';
import 'package:salt_shared/salt_shared.dart';

/// `GET /api/v1/nutrition/search?q=<term>` (admin, full scope) — search USDA
/// FoodData Central for a term and return ranked candidates, so an admin can
/// re-pick a match by hand when none of the auto-found candidates fit.
///
/// Admin + full scope because a cache miss SPENDS the FDC request budget;
/// the per-line `matches` GET stays cache-only so members never can.
///
/// `?recipe=<id-or-slug>&position=<n>[&section=<title>]` (Run 095 U19 +
/// U20): the line's own search instead of a term — the answer its matches
/// GET reads, ranked as the line ([foodSearchBody]'s `line`); `q` is not
/// read. 404 for an unknown recipe, section or line, 422 for a bad position
/// (the matches routes' own failures). No `raw` guard: the pick that follows
/// is guarded by the PUT's `line_moved`.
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
  // `fresh=true`: bypass the search cache and replace its row — a person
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
  final key = db.getSetting(fdcApiKeySetting);
  if (key == null || key.isEmpty) {
    throw const ValidationException(
      'No FoodData Central API key is configured. Add one in '
      'Settings → Nutrition first (free at api.data.gov/signup).',
    );
  }
  try {
    return Response.json(
      body: await foodSearchBody(
        db,
        context.read<NutritionProvider>(),
        query,
        fresh: fresh,
        line: line,
      ),
    );
    // A provider failure (rejected key, drained hourly budget, FDC outage)
    // is an expected, actionable condition — a 422 with the provider's own
    // message, exactly like the sibling nutrition routes, never a 500
    // (review B15).
  } on NutritionProviderException catch (error) {
    throw ValidationException(error.message);
  }
}
