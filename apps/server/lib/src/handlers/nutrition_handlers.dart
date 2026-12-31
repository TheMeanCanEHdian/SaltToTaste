import 'dart:convert';

import 'package:salt_server/src/db/salt_database.dart';
import 'package:salt_server/src/exceptions.dart';
import 'package:salt_server/src/nutrition/bulk_job.dart';
import 'package:salt_server/src/nutrition/engine.dart';
import 'package:salt_server/src/nutrition/grams.dart';
import 'package:salt_server/src/nutrition/matcher.dart';
import 'package:salt_server/src/nutrition/nutrients.dart';
import 'package:salt_server/src/nutrition/provider.dart';
import 'package:salt_server/src/nutrition/typed_food.dart';
import 'package:salt_server/src/services/nutrition_composite.dart';
import 'package:salt_shared/salt_shared.dart';

/// The recipe a nutrition route reads (v44, P3 §3.4): [found] itself, or —
/// with `?section=<title>` — its section of exactly that title, a recipe of
/// its own ([nutritionRecipeOf] on [sectionKeyOf]; the key never reaches a
/// URL). An unknown title: 404 [_noSectionRouteMessage].
Recipe routeRecipeOf(SaltDatabase db, Recipe found, String? section) {
  if (section == null) {
    return found;
  }
  final key = sectionKeyOf(found.id, section);
  final recipe = section.isEmpty ? null : nutritionRecipeOf(db, key)?.recipe;
  if (recipe == null) {
    throw const NotFoundException(_noSectionRouteMessage);
  }
  return recipe;
}

/// `no_amount_count`: how many lines of [recipe] give no amount and add
/// nothing to its label because of that.
///
/// THE RULE, written here alone (docs/API.md, the app and the tests point to
/// it): a line of the recipe's own ingredient list — the lines `total_count`
/// counts, never a section's — whose amounts are empty as the engine reads
/// the line ([nutritionLines]), and whose row in [paired] is the rule row
/// "Seasoning to taste — no measurable amount", or a food that is counted at
/// 0 g with `gram_source` `unmeasured`. The basis alone is not the test: a
/// sprig has it too, and prints an amount. A line printed twice counts twice.
///
/// [paired] is the row each line takes, as the matches GET pairs them
/// ([pairRowsToLines]): a save that moves lines leaves the number as it was,
/// and the ingredient list says the same before the next compute. A line
/// reworded since the compute counts only under a person's Confirm of a food,
/// the one row that list goes on to show at 0 g there: with its old words'
/// weight too, which went with their amount, unless it was poured away. (The
/// list shows no row of the engine's own, and a pick without grams.)
int noAmountCountOf(Recipe recipe, List<IngredientMatchRow?> paired) {
  final lines = nutritionLines(recipe);
  return paired.indexed.where((entry) {
    final (at, row) = entry;
    if (row == null || lines[at].amounts.isNotEmpty) {
      return false;
    }
    final reworded = row.raw != lines[at].raw;
    if (row.fdcId == null) {
      return !reworded &&
          isEngineRuleRow(row) &&
          row.description == engineRuleNotes[1];
    }
    final unmeasured =
        row.grams == 0 && row.gramSource == GramSource.unmeasured.name;
    return (reworded
            ? row.status == 'confirmed' && (unmeasured || row.grams != 0)
            : unmeasured) &&
        _bucketOf(row) == MatchBucket.counted;
  }).length;
}

/// The review bucket of a stored [row] ([matchBucketFor]).
MatchBucket _bucketOf(IngredientMatchRow row) => matchBucketFor(
  status: row.status,
  fdcId: row.fdcId,
  grams: row.grams,
  confidence: row.confidence,
  hold: row.hold,
  gramSource: row.gramSource,
);

/// `GET .../nutrition` body: the label data plus match transparency.
///
/// [forAdmin] gates `computing_job_id`. The id is only useful to a client that
/// can poll `/nutrition/jobs/<id>`, which is admin-only — sending it to a
/// member would have them poll an endpoint that 403s every time and surface
/// the failure as a compute error on a page they cannot compute from anyway.
Map<String, Object?> nutritionBody(
  SaltDatabase db,
  Recipe recipe, {
  required bool forAdmin,
}) {
  // A background compute in flight for this recipe (lets a reopened page
  // re-attach and keep showing progress instead of an enabled Compute button).
  final computingJobId = forAdmin ? recipeComputeJobId(recipe.id) : null;
  final row = db.nutritionFor(recipe.id);
  if (row == null) {
    return {
      'status': 'none',
      if (computingJobId != null) 'computing_job_id': computingJobId,
    };
  }
  // One resolver read for the request: the freshness hash's and the
  // summary's (v41 F14; v47 F2).
  final memo = ResolverMemo(db);
  final stale = !nutritionIsFresh(db, recipe, row, memo);
  // Unreviewed low-confidence or held matches — the `check` bucket: the
  // UI's badge only turns green once every line is matched AND none of these
  // remain (a human confirm/override clears one).
  final lines = nutritionLines(recipe);
  final stored = db.ingredientMatchesFor(recipe.id);
  final lowConfidence = stored
      .where(
        (match) =>
            match.position < lines.length &&
            _bucketOf(match) == MatchBucket.check,
      )
      .length;
  final summary = referenceSummary(db, recipe, stored, memo);
  final perServing = jsonDecode(row.nutrientsJson) as Map<String, dynamic>;
  return {
    'status': stale ? 'stale' : row.status,
    // Why (v28, Run 058 S15 / Opus critic 1 #3): `inputs` — the recipe's
    // inputs or layout moved since the totals were stamped; `underived` —
    // the stamp is current but a person's decision is waiting on USDA (a
    // derivation that could not run). The page names the cause.
    // v29: `interrupted` — a pass is IN PROGRESS or never wrote its totals
    // (migration 017's owned count above zero — a live compute, PUT or
    // apply target, or one a hung await holds — or a stamp the boot or a
    // throw cleared); `underived` also when the stamp
    // says the last totals could not count a food USDA could not serve
    // (`_unavailableStampOf` the current inputs) — never `inputs` when
    // nothing changed (Run 059 O23). [staleReasonOf] reads the recipe's
    // own stamp; v47 (F5): a section its totals count that is not fresh
    // names the reason when the recipe's own stamp is on its inputs — read
    // the same way ([staleSectionsReadBy]; closer round 2's D1: a section
    // waiting on USDA or interrupted is never `inputs`).
    if (stale)
      'stale_reason': switch (staleReasonOf(db, recipe, row, memo)) {
        final own && ('interrupted' || 'inputs') => own,
        final own => staleSectionsReadBy(db, recipe, memo) ?? own,
      },
    'serving_basis': row.servingBasis,
    'basis_kind': basisKindOf(
      row.servingBasis ?? 1,
      servings: recipe.servings,
    ),
    // v128 (YL1, the yield label): the unit the basis counts (rule U) and
    // the cookbook's yield words, from the same recipe read.
    'basis_unit': basisUnitOf(
      row.servingBasis ?? 1,
      servings: recipe.servings,
    ),
    'yield_words': yieldWordsOf(recipe.servings),
    // Run 095 U17: the label's own energy — the stored column is the
    // card's, cleared while a save leaves the label stale.
    'calories_per_serving': ((perServing['energy'] as Map?)?['amount'] as num?)
        ?.toDouble(),
    // v132 (batch PB3): each line's two shares from the stored sums.
    'per_serving': withLineShares(perServing, row.lineSumsJson),
    // Typed-in nutrition: a food typed from its package is in these figures.
    if (typedFiguresIn(row.lineSumsJson)) 'typed_figures': true,
    'total_grams': row.totalGrams,
    'matched_count': row.matchedCount,
    'total_count': row.totalCount,
    'low_confidence': lowConfidence,
    'no_amount_count': noAmountCountOf(
      recipe,
      pairRowsToLines(
        stored,
        lines,
        laidOut: db.layoutOf(recipe.id).lines,
      ),
    ),
    // v41: the child recipes the totals count, and the reference lines that
    // make the label partial ([referenceSummary]); `[]` when none.
    'includes': summary.includes,
    'partial': summary.partial,
    // v52 (M51 Q8): the references served with the dish, accounted and not
    // counted ([referenceSummary]); `[]` when none.
    'served_with': summary.servedWith,
    'computed_at': row.computedAt,
    if (computingJobId != null) 'computing_job_id': computingJobId,
  };
}

/// `kcal_per_100g`: the calories 100 g of [food] counts, as the totals count
/// them ([kcalPer100g]) — a food in [nutrientSiblings] by its sibling's
/// nutrients (napa 2727583 counts 169979's 16, not its own 4.26). Null where
/// nothing is known: no food, a sibling no cache holds, or a record with
/// neither calories nor protein, fat or carbohydrate to work them out from (a
/// table salt, which the totals add as 0); and on a typed food whose package
/// prints no weight — per 100 mL is what it knows, and the panel's words have
/// no place to say it. From the caches alone, never a request.
double? _kcalPer100gOf(SaltDatabase db, FdcFood? food) {
  final sibling = food == null ? null : nutrientSiblings[food.fdcId];
  final counted = sibling == null ? food : knownFood(db, sibling);
  if (counted == null || (counted.serving?.mlAsGrams ?? false)) {
    return null;
  }
  return _caloriesFrom.any(counted.nutrientsPer100g.containsKey)
      ? kcalPer100g(counted)
      : null;
}

/// The numbers [kcalPer100g] reads.
final Set<String> _caloriesFrom = {
  for (final def in nutrientDefs)
    if (const {'energy', 'protein', 'fat', 'carbs'}.contains(def.key))
      ...def.fdcNumbers,
};

/// `GET /api/v1/nutrition/search` body: ranked FDC candidates for an
/// admin-typed term, in the same shape as a line's `candidates` so the review
/// sheet can reuse one row widget.
///
/// Run 095 U19 + U20: with [line] — a recipe (or section) as the matches
/// GET reads it, and a line's position in it — [query] is not read: the
/// answer is the line's own ([candidatesForLine] on its [weighedLine], in
/// its recipe): the cache key the line reads (the GET's `candidates_query`
/// on a line that [asksFdc] — since v139, 2026-12-10, null on the others),
/// ranked with the line's own flags, and `fresh` replaces THAT row. No line
/// at the position: 404, as the PUT says it ([_lineSeen]).
///
/// A term is a search by hand: where its answer is kept, [handSearchKey] says.
///
/// Foods typed from a package come first in either answer
/// ([typedCandidates]); they are no part of what is searched or cached.
Future<Map<String, Object?>> foodSearchBody(
  SaltDatabase db,
  NutritionProvider provider,
  String query, {
  bool fresh = false,
  ({Recipe recipe, int position})? line,
}) async {
  if (line != null) {
    return _lineSearchBody(db, provider, line.recipe, line.position, fresh);
  }
  // What the cache held BEFORE this search decides whether the answer was
  // served from it; the entry afterwards says when it was fetched.
  final key = searchQueryFor(normalizeItem(query));
  final before = key.isEmpty ? null : handSearchEntry(db, key);
  final ranked = await searchCandidates(
    db,
    provider,
    query,
    fresh: fresh,
    byHand: true,
  );
  final after = key.isEmpty ? null : handSearchEntry(db, key);
  return {
    'items': [
      ...typedSearchItems(db, query),
      for (final candidate in ranked)
        {
          'fdc_id': candidate.candidate.fdcId,
          'description': candidate.candidate.description,
          'data_type': candidate.candidate.dataType,
          'confidence': candidate.confidence,
          'kcal_per_100g': _kcalPer100gOf(
            db,
            knownFood(db, candidate.candidate.fdcId),
          ),
        },
    ],
    // The words FDC was actually asked (after normalization and rewrites),
    // whether this answer came from the cache, and when it was fetched.
    'query': key,
    'cached': before != null && !fresh,
    'cached_at': after?.fetchedAt,
  };
}

/// How long the search route waits for USDA, whose retries run for 18 s to
/// some minutes, before it answers with what it has: less than the 10 s the
/// web app waits for a GET. A test shortens it.
Duration usdaWait = const Duration(seconds: 8);

/// How long the search route keeps a search it stopped waiting for, for the
/// next ask of the same term or line.
const Duration lateSearchKept = Duration(minutes: 5);

/// The typed foods [foodSearchBody] lists for [query], or for [line] (none
/// for a line that is not there): read from the database alone, so the route
/// can answer them when USDA cannot be reached.
List<Map<String, Object?>> typedSearchItems(
  SaltDatabase db,
  String query, {
  ({Recipe recipe, int position})? line,
}) {
  if (line == null) {
    return typedCandidates(db.typedFoods(), query, term: true);
  }
  final lines = nutritionLines(line.recipe);
  return line.position >= lines.length
      ? const []
      : typedCandidates(
          db.typedFoods(),
          lineItemOf(weighedLine(line.recipe, lines[line.position])),
        );
}

/// [foodSearchBody] for the line at [position] of [recipe]: the key, the
/// list and the cache line the matches GET gives that line. A line the
/// engine never asks FDC for (no item, water-like, not a food) answers no
/// items and spends no request: nothing is live, so `cached` says whether a
/// stored answer stands (since v139, 2026-12-10, H: the matches GET reports
/// null keys for such a line — [asksFdc] — while this body still names the
/// key its words read).
Future<Map<String, Object?>> _lineSearchBody(
  SaltDatabase db,
  NutritionProvider provider,
  Recipe recipe,
  int position,
  bool fresh,
) async {
  final line = _lineSeen(nutritionLines(recipe), position, null);
  final weighed = weighedLine(recipe, line);
  final normalized = normalizeItem(lineItemOf(weighed));
  // The matches GET's `candidates_query` for this line (when it [asksFdc]).
  final key = lineKeyOf(line).isEmpty
      ? null
      : lineSearchFor(db, normalized, lineKeyOf(weighed), line: weighed).answer;
  final before = key == null ? null : db.fdcSearchCacheEntry(key);
  final asks = asksFdc(normalized);
  final ranked = await candidatesForLine(
    db,
    provider,
    weighed,
    recipe: recipe,
    fresh: fresh,
  );
  return {
    'items': [
      ...typedSearchItems(db, '', line: (recipe: recipe, position: position)),
      for (final candidate in ranked)
        {
          'fdc_id': candidate.candidate.fdcId,
          'description': candidate.candidate.description,
          'data_type': candidate.candidate.dataType,
          'confidence': candidate.confidence,
          'kcal_per_100g': _kcalPer100gOf(
            db,
            knownFood(db, candidate.candidate.fdcId, line: weighed),
          ),
        },
    ],
    'query': key,
    'cached': before != null && !(fresh && asks),
    'cached_at': key == null ? null : db.fdcSearchCacheEntry(key)?.fetchedAt,
  };
}

/// `choice`: the foods a line names, sent when it names two or more and its
/// row, as it stands, is out of the label for want of a match or for a name
/// score under the gate, and for no other reason.
///
/// THE RULE, written here alone (docs/API.md, the app and the tests point to
/// it). [row] is the line's row as [matchesBody] shows it, [weighed] what the
/// line weighs. The bucket does all the leaving out: a skipped row, one a
/// person decided or typed grams on, one that follows a decision and one the
/// engine settles are in other buckets; a hold is another reason.
///
/// One entry per food ([choiceFoodsOf]), in the line's order: its `words` and
/// the USDA food it would count as ([storedPickFor]), null where no stored
/// answer names a good one. Foods on one record are one entry, at the first's
/// place and with its score. Water ([asksFdc]) has none. USDA is never asked.
Future<List<Map<String, Object?>>> _choiceOf(
  SaltDatabase db,
  Recipe recipe,
  IngredientMatchRow? row,
  IngredientLine weighed,
) async {
  final bucket = row == null ? null : _bucketOf(row);
  if (bucket != MatchBucket.noMatch &&
      !(bucket == MatchBucket.check && row!.hold == null)) {
    return const [];
  }
  final entries = <Map<String, Object?>>[];
  final byFood = <int, Map<String, Object?>>{};
  for (final food in choiceFoodsOf(lineItemOf(weighed))) {
    if (!asksFdc(normalizeItem(food))) {
      continue;
    }
    final found = await storedPickFor(db, recipe, weighed, food);
    final same = byFood[found?.pick.candidate.fdcId];
    if (same != null) {
      same['words'] = '${same['words']}, $food';
      continue;
    }
    final entry = <String, Object?>{
      'words': food,
      'match': found == null
          ? null
          : {
              'fdc_id': found.pick.candidate.fdcId,
              'description': found.pick.candidate.description,
              'data_type': found.pick.candidate.dataType,
              'confidence': found.pick.confidence,
              'kcal_per_100g': _kcalPer100gOf(db, found.food),
            },
    };
    entries.add(entry);
    if (found != null) {
      byFood[found.pick.candidate.fdcId] = entry;
    }
  }
  return entries;
}

/// `GET .../nutrition/matches` body: one entry per ingredient line with the
/// stored decision and (for re-picking) the top-ranked candidates.
/// [forAdmin] gates `decision` (Run 095 U30) and all that is read of the typed
/// foods beside the row's own: a member's body has the rest, `eaten_part` and
/// `whole_grams` too.
Future<Map<String, Object?>> matchesBody(
  SaltDatabase db,
  NutritionProvider provider,
  Recipe recipe, {
  bool forAdmin = false,
}) async {
  final lines = nutritionLines(recipe);
  // Each line's row as the next layout pairs it (in memory: a GET writes
  // nothing), so an edit since the last compute never shows a line
  // another line's row.
  final matches = pairRowsToLines(
    db.ingredientMatchesFor(recipe.id),
    lines,
    laidOut: db.layoutOf(recipe.id).lines,
  );
  // The line each of this recipe's stored rows is paired to (by stored
  // position): the offer below counts this recipe's rows as laid out.
  final pairedTo = {
    for (final (at, row) in matches.indexed)
      if (row != null) row.position: at,
  };
  final items = <Map<String, Object?>>[];
  final typedFoods = forAdmin ? db.typedFoods() : const <TypedFoodRow>[];
  // Every line's reach reads the same rows: each reached recipe and line
  // once for the whole body (Run 054 S4: once per line, 1.1 s on 0491).
  final reads = ReachMemo();
  // The library's titles and sections, read at most once for the body
  // (v41, F14): every reference line's child, flag and candidates.
  final memo = ResolverMemo(db);
  // Run 095 U30: each key's decision and followers, read once a request.
  final follows =
      <
        String,
        ({IngredientDecisionRow decision, List<IngredientMatchRow> rows})?
      >{};
  for (final (position, line) in lines.indexed) {
    var row = matches[position];
    // A person's decision shows what it derives on the recipe as it is now
    // (RULE A, [derivedFor] — from the cache alone, a GET never fetches):
    // on its own line, its status and food with the hold, grams and note
    // the next compute writes ([withDerived]); carried by an amount edit
    // (Run 052, Opus critic 2: shown as no match while the totals and the
    // PUT acted on it), what that compute and a person's write make of it,
    // with `carried_from`: the line's previous text. A row of another text
    // that is the engine's is the next compute's to re-derive (none shown).
    String? carriedFrom;
    String? note;
    var derived = false;
    var unweighed = false;
    // What the line weighs, matches and queries: a sub-recipe's eaten
    // "plus" part (0711's oil), as every write path reads it.
    final weighed = weighedLine(recipe, line);
    // The row's food from the caches, resolved ONCE per row and request
    // (RULE C v28, Run 058 O5/S10: the derivation and this body each
    // resolved it — two or three reads per typed row): [derivedFor] reads
    // it, and the portions and nutrient record below show it.
    final onRow = row?.fdcId == null
        ? null
        : (food: knownFood(db, row!.fdcId!, line: weighed), id: row.fdcId);
    if (row != null && isDecidedRow(row)) {
      final decided = row;
      final carried = decided.raw != line.raw;
      carriedFrom = carried ? decided.raw : null;
      // A derivation that needs what no cache holds is RULE A's one
      // unhappy outcome ([derivedFor]'s `unavailable`): the stored row
      // shown as is — its derived fields as the last derivation left them,
      // what the totals count — carried rows under the line's text.
      final d = await derivedFor(
        db,
        cacheOnly,
        recipe,
        position,
        line,
        decided,
        resolved: (food: onRow?.food),
        // One M52 plan per request (v60 closer 3, verify3 D1): a GET
        // writes no row.
        m52Memo: memo,
        // v104 U10: and one child decode and scan per request (a decided
        // composite row's [derivedFor] child arm).
        references: memo,
      );
      unweighed = d.unavailable != null;
      row = carried ? d.row : withDerived(decided, d.row);
      note = d.note;
      derived = true;
    } else if (row != null && row.raw != line.raw) {
      row = null;
    }
    // Cache-only: a GET must never spend FDC budget or block on the rate
    // limiter (members can call this).
    final candidates = row == null
        ? const <RankedCandidate>[]
        : await candidatesForLine(
            db,
            provider,
            weighed,
            cacheOnly: true,
            // v72 (M74): ranked in this recipe, as the compute ranked the
            // row ([trimDepthRecord]'s step-printed trim).
            recipe: recipe,
          );
    final itemKey = lineKeyOf(line);
    // How far an apply-to-all from this line would reach: the undecided lines
    // of the same ingredient, in recipes and in lines — a sibling on another
    // food at any score, a sibling on THIS food only while it is still a
    // flagged guess (below `lowConfidence`); one already counted waits on
    // nothing this decision can give it, and neither does a line-held row or
    // a line naming a second food. The same rows the apply writes — this
    // recipe's own as the layout places them: never the row this line takes
    // (wherever it is stored), nor a row the layout would delete (Run 050:
    // after a save shifting the lines, a line was offered its own row).
    // v41 (F4): a reference line with no food reaches no food row (S18):
    // a routed one, the key's undecided routed rows a RECIPE decision on
    // its child lands on ([recipeReach]); any other (held — a LINE hold,
    // A2 — or not routed), none.
    final child = row == null
        ? null
        : referenceChildJson(db, recipe, position, line, row, memo);
    final decides = row == null || child != null
        ? null
        : decisionRecordOf(
            recipe,
            weighed,
            row.fdcId,
            db: db,
            description: row.description,
            gramSource: row.gramSource,
            food: onRow?.food,
          );
    final reach = itemKey.isEmpty
        ? const <IngredientMatchRow>[]
        : [
            for (final other
                in child == null
                    ? decisionReach(
                        db,
                        itemKey,
                        excluding: (recipeId: recipe.id, position: -1),
                        // v81 (Run 065/066 F5): the record the decision
                        // names, as the PUT's apply reaches with it
                        // ([decisionRecordOf]) — a canned bean the v49 twin
                        // move put on the solids-and-liquids record decides
                        // the can bought (chana-masala|11 offered 6, wrote 1).
                        fdcId: decides,
                        // v101 (U1): a decision kept as picked reaches as
                        // the PUT's apply does ([pickedMoveSource]).
                        asPicked:
                            row != null &&
                            pickedMoveSource(
                              db,
                              recipe,
                              weighed,
                              row.fdcId,
                              decides,
                            ),
                        memo: reads,
                      )
                    : child['state'] == 'routed'
                    ? recipeReach(
                        db,
                        itemKey,
                        childId: row!.childRecipeId!,
                        excluding: (recipeId: recipe.id, position: -1),
                        memo: memo,
                      )
                    : const <IngredientMatchRow>[])
              if (other.recipeId != recipe.id ||
                  (pairedTo[other.position] ?? position) != position)
                other,
          ];
    // The KEY (singular) joins decisions; the QUERY keeps the line's words —
    // reported as the words whose cached answer the line reads (a same-key
    // sibling's, or an "A or B" line's A), so a live search lands there.
    // The weighed line's key, as the compute reads it: a plus line's own
    // key ("crispy onion") would miss the answer its eaten plural item
    // reads through the sibling key ('onion' for "reserved onions") and
    // report "onions", uncached (Run 049). v139 (H): none for a line the
    // matcher never searches ([asksFdc]) — an old cached answer on it read
    // as a search a "Search live" could refresh, and the press did nothing.
    final normalized = normalizeItem(lineItemOf(weighed));
    final search = itemKey.isEmpty || !asksFdc(normalized)
        ? null
        : lineSearchFor(db, normalized, lineKeyOf(weighed), line: weighed);
    final query = search?.answer;
    // The picked record's USDA portions, from the cache alone (a search hit
    // stand-in has none): what the fix sheet's amount block offers. (`line:`
    // only orders the cached answers [knownFood] scans for the food — the
    // same hit either way, Run 048 P9; weighed like every path.)
    final food = row?.fdcId == null
        ? null
        : row!.fdcId == onRow?.id
        ? onRow!.food
        : knownFood(db, row.fdcId!, line: weighed);
    final whole = row == null || unweighed
        ? null
        : await _wholeOnCache(
            db,
            recipe,
            position,
            line,
            row,
            resolved: row.fdcId == onRow?.id ? (food: onRow?.food) : null,
            memo: memo,
          );
    // A held medium's line amount is what is poured away: no portion is
    // filled from it (Run 048: the sheet offered "Confirm · 36 g" of a
    // rinsed-off salt) — nor (v141, 2026-12-11) from a salt line counted at
    // its kept share ([lineKeptShareOf]): its line amount is the whole pot's.
    final held =
        heldMediumLine(recipe, weighed) ||
        lineKeptShareOf(recipe, weighed) != null;
    final choice = await _choiceOf(db, recipe, row, weighed);
    items.add({
      'position': position,
      'raw': line.raw,
      // The parsed ingredient item ("unsalted butter"), null when the line
      // has none — what an apply-to-all offer names, since `others` is
      // counted by item, not by line.
      'item': line.item,
      // The line's first unit amount as written ("4 stick"), else its bare
      // count ("8"); null when the line gives no amount.
      'line_amount': lineAmountText(weighed.amounts),
      // The picked record's ([_kcalPer100gOf]): the fix sheet says it where a
      // line has no amount yet.
      'kcal_per_100g': _kcalPer100gOf(db, food),
      // The picked record's cached portions, each with `fill`: the grams
      // the line's unit amount weighs on it when the portion names that
      // unit (4 × stick 113 g = 452), else null — always null on a held
      // medium's line. Empty when the record's detail was never fetched,
      // or nothing is picked. Never a fetch.
      'portions': [
        for (final portion in food?.portions ?? const <FdcPortion>[])
          {
            'amount': portion.amount,
            'unit': portion.unit,
            'description': portion.description,
            'grams': portion.gramWeight,
            'fill': held ? null : portionFill(portion, weighed.amounts),
          },
      ],
      // How many OTHER recipes hold an undecided line with this item — what
      // an apply-to-all from here would reach — and how many lines that is.
      // The own recipe only through a line its decision PUT could not
      // settle (v102, M98: a FOOD failure, or a decision unusable there).
      // RECIPES as the receipt counts them (v47 F3): a section is its
      // host's (Run 095 U25: "in 52 recipes", then "Applied to 50").
      'others': {for (final other in reach) hostOf(other.recipeId)}.length,
      'others_lines': reach.length,
      // Run 095 U30 (admin only): the key's FOOD decision while a line
      // follows it ([decisionFollowersOf]) — its food, the parsed item the
      // apply offer names, and the followers in lines and RECIPES (a section
      // is its host's, as `others`); absent with no decision or no follower.
      if (forAdmin && itemKey.isNotEmpty)
        if (follows.putIfAbsent(
              itemKey,
              () => decisionFollowersOf(db, itemKey),
            )
            case (:final decision, :final rows) when rows.isNotEmpty)
          'decision': {
            'fdc_id': decision.fdcId,
            'description': decision.description,
            'item': line.item,
            'lines': rows.length,
            'recipes': {for (final r in rows) hostOf(r.recipeId)}.length,
          },
      // The words FDC is asked for this line's candidates (after the
      // matcher's rewrites — "spices pepper black" for a pepper line), and
      // when it was last asked (the search cache never expires); null when
      // the line has nothing searchable / was never asked — since v139
      // (2026-12-10, H) also on a line the matcher never searches (water-
      // like, not a food), whatever an old cache entry holds; null all three.
      'candidates_query': query,
      // False when the answer holds no record of the food at all — a list
      // that is hopeless, not mis-ranked; null when never searched.
      'candidates_name_ingredient': search == null
          ? null
          : _answerNamesIngredient(db, search.query, search.answer),
      'candidates_cached_at': query == null
          ? null
          : db.fdcSearchCacheEntry(query)?.fetchedAt,
      'match': row == null
          ? null
          : {
              'fdc_id': row.fdcId,
              'description': row.description,
              'data_type': row.dataType,
              'confidence': row.confidence,
              'grams': row.grams,
              'gram_source': row.gramSource,
              // What the grams were computed against, so a reviewer can
              // sanity-check a volume/piece estimate. Cache-only.
              'gram_basis': gramBasisFor(
                db,
                line,
                row,
                recipe: recipe,
                memo: memo,
                whole: whole,
              ),
              // Each absent where there is none.
              'eaten_part': ?partCounted(row, whole),
              'whole_grams': ?whole?.grams,
              'status': row.status,
              // Why an `auto` row is held out of the totals although its
              // score passes (`no_nutrients` | `discarded_medium` |
              // `second_food`); null when nothing holds it.
              'hold': row.hold,
              // v110 X3: the record the hold waits on when it is not the
              // row's own food (a pair's juice); absent otherwise.
              if (_heldOnOther(row)) 'held_on': row.heldOn,
              // v127 (M110): a held line the engine reads as
              // `DiscardedMedium.fatKept` ([fatKeptLine]) — the card's own
              // wording; absent otherwise.
              if (row.hold == 'discarded_medium' &&
                  fatKeptLine(recipe, weighed))
                'fat_kept': true,
              // What a reviewer needs to judge the hold, in words: for a
              // `partial_pour_away` the part of the strained liquid a step
              // keeps ("1 cup defatted cooking liquid"), and a divided
              // line's part eaten outside the dredge or braise ([holdNoteOf]);
              // on a person's decision, what it resolved ("eaten part
              // counted after your pick", "poured away after your confirm")
              // or the hold a pick keeps ([derivedFor]); null otherwise.
              'hold_note': derived ? note : holdNoteOf(recipe, line, row.hold),
              // The line's previous text when this is a decision an amount
              // edit carried, not yet written for this line (its grams are
              // re-derived for this line until the next compute writes it);
              // null otherwise.
              'carried_from': carriedFrom,
              // v41: what a sub-recipe reference line is made from
              // ([referenceChildJson]); null on every other line.
              'child': child,
              // v41 (R2): a rendered row's two records ([partsJson]).
              'parts': partsJson(db, row),
              // v41 (S8): the composite row's flag on its own line
              // ([compositeFlagOf]); older flags stay `gram_basis` suffixes.
              'flag': compositeFlagOf(db, recipe, line, row, memo),
              // The figures as typed, for the form that edits them.
              for (final typed in typedFoods)
                if (typed.id == row.fdcId)
                  'typed': {
                    'id': typed.id,
                    'name': typed.name,
                    'serving': typed.serving,
                    'figures': typed.figures,
                  },
            },
      'candidates': [
        ...typedCandidates(typedFoods, lineItemOf(weighed)),
        for (final ranked in candidates)
          {
            'fdc_id': ranked.candidate.fdcId,
            'description': ranked.candidate.description,
            'data_type': ranked.candidate.dataType,
            'confidence': ranked.confidence,
            'kcal_per_100g': _kcalPer100gOf(
              db,
              knownFood(db, ranked.candidate.fdcId, line: weighed),
            ),
          },
      ],
      // Absent where there is nothing to offer.
      if (choice.isNotEmpty) 'choice': choice,
    });
  }
  return {'items': items};
}

/// What an `apply_to_all` reached: recipes and lines changed, recipes that
/// failed part-way (logged; their earlier lines stay as written), and the
/// reached recipes the apply completed (and their ids).
typedef AppliedToOthers = ({
  int recipes,
  int lines,
  int failed,
  int completed,
  List<String> completedRecipes,
  int moved,
  int decided,
  int gone,
  int failedLines,
  int unavailable,
});

/// The receipt's wire shape (`applied` on the `PUT …/matches/{pos}` body).
Map<String, Object?> appliedJson(AppliedToOthers applied) => {
  'recipes': applied.recipes,
  'lines': applied.lines,
  'failed': applied.failed,
  'completed': applied.completed,
  'completed_recipes': applied.completedRecipes,
  'moved': applied.moved,
  'decided': applied.decided,
  'gone': applied.gone,
  'failed_lines': applied.failedLines,
  'unavailable': applied.unavailable,
};

/// Applies a `PUT .../nutrition/matches/<pos>` override [body] and
/// recomputes the stored totals (no FDC searches; at most one cached food
/// fetch for a re-pick — since v142, 2026-12-11: except the un-skip FDC
/// could serve that leaves an automatic row on a food, at confidence 1 or
/// more, with no grams — a person's pick that cannot weigh the line, or an
/// engine row of that shape — or, since 2026-12-29, that gives the line back
/// to the app from a row skipped on the app's food or on no food — and "All"
/// on the app's food ([_givenBack]),
/// each of which runs one compute pass of the recipe, asking what that pass
/// asks). With `apply_to_all: true`, also
/// lands the decided food on every other recipe's undecided line of the same
/// item and returns what that reached; null otherwise.
Future<AppliedToOthers?> applyMatchOverride(
  SaltDatabase db,
  NutritionProvider fdc,
  Recipe given,
  int position,
  Map<String, Object?> body, {
  int? decidedBy,
}) async {
  // One request per FOOD for the write and its apply-to-all ([onePass]).
  final provider = onePass(fdc, recipe: given.id);
  // The STORED recipe, never the caller's copy: a save since the caller
  // read it (the route's body read, a client's stale screen) would lay the
  // rows out on lines that are no longer the recipe's.
  var recipe = nutritionRecipeOf(db, given.id)?.recipe ?? given;
  final version = db.contentHashOf(hostOf(recipe.id));
  // The inputs every derivation below reads (a save during the awaits is
  // refused below unless this line still stands; its derivation is then
  // of these inputs, and a stamp of the new ones reads it underived).
  final derivedOn = ingredientsHashOf(recipe, ResolverMemo(db));
  // The recipe [derivedOn] hashes ([recipe] is re-read below after a save).
  final hashedRecipe = recipe;
  final lines = nutritionLines(recipe);
  final line = _lineSeen(lines, position, body['raw']);
  // What the line weighs and matches: a sub-recipe's eaten "plus" part
  // (0711's oil), as the compute weighs it.
  final weighed = weighedLine(recipe, line);
  final itemKey = lineKeyOf(line);
  // A recipe saved since its last compute still has its rows where its old
  // lines stood: lay them out on the new lines first ([layoutMatchRows]),
  // so this write reads and replaces THIS line's row, never the row (or a
  // person's decision) another line left at this position.
  // Known limit (pairing panel): the layout runs before the body is
  // validated, so a refused request (a 422, the zero-row confirm) can still
  // move or drop rows as the next compute would — no decision's content
  // changes. A save during this request's own awaits (cachedFood,
  // gramsFor) is read again before the write (below).
  layoutMatchRows(db, recipe);
  // The layout this request reads its row under ([SaltDatabase.layoutOf]).
  var seq = db.layoutSeqOf(recipe.id);
  final existing = {
    for (final row in db.ingredientMatchesFor(recipe.id)) row.position: row,
  };
  final read = existing[position];
  var row = read;
  // A row the layout carried here from its line's old text (the same
  // ingredient, edited — the compute has not run since the save) is first
  // what that compute makes of it ([derivedFor]: its food and
  // status, the grams for the NEW amount), so a skip, confirm or un-skip
  // here never stamps the old amount's grams under the new text (Run 051
  // B2: a skip then an un-skip in that window counted 3 g typed for "½
  // cup" on "1 cup" of oil). With no row, start fresh.
  // A derivation that cannot run ([derivedFor]'s `unavailable`, RULE A's
  // one unhappy outcome) here or below: the decision is stored with the
  // derived fields as they were and NO `derived_seq` — underived, so the
  // recipe reads stale until a compute derives it (v27: the row's own
  // fact, which no concurrent compute's stamp can overwrite).
  var unavailable = false;
  final skipped = body['skipped'];
  final confirmed = body['confirmed'];
  final fdcId = body['fdc_id'];
  final grams = body['grams'];
  // v41: a library recipe for a reference line (slug or id), and its share.
  // v44: `section` — a section of that recipe (its exact title).
  final child = body['child'];
  final section = body['section'];
  final share = body['share'];
  // The eaten part (docs/API.md, the PUT's "The eaten part of a line"); 1 is
  // "All".
  final eatenPart = body['eaten_part'];
  if (eatenPart != null) {
    if (eatenPart is! num ||
        !(eatenPart == 1 || eatenParts.contains(eatenPart.toDouble()))) {
      throw ValidationException(
        "'eaten_part' must be one of ${[...eatenParts, 1].join(', ')}.",
      );
    }
    if (body.keys.any((key) => key != 'raw' && key != 'eaten_part')) {
      throw const ValidationException(
        "'eaten_part' goes with no other change of the line.",
      );
    }
  }
  // A flag of another type ("true", 1) matched no verb and answered 200
  // with nothing done (Run 095 U53).
  for (final flag in const ['confirmed', 'skipped', 'withdraw']) {
    final value = body[flag];
    if (value != null && value is! bool) {
      throw ValidationException("'$flag' must be true or false.");
    }
  }
  // The hold's ONE action table (RULE A v28, salt_shared `holdActions`;
  // Run 058 O7/S13, Opus critic 2): a decision the line's hold does not
  // accept is refused before anything is written — a confirm or typed
  // grams on a food with no record (`food_gone`, `food_unavailable`)
  // cannot count it, and must never reach the library-wide decision. The
  // table needs only the hold: the STORED row's is read first, so a
  // carried row (its line edited, not yet computed) is refused before its
  // derivation asks FDC anything (the v28 closer's D3); the derived row's
  // is read again below.
  // EVERY verb the body carries is judged (v29, Run 059 Opus critics 2/3:
  // `{skipped: true, grams}` passed as a skip and wrote typed grams on a
  // food with no record). A pick puts another food on the line, so the
  // confirm or grams with it are that food's, not the held one's.
  final verbs = {
    if (skipped == true) HoldDecision.skip,
    if (fdcId != null) HoldDecision.pick,
    if (confirmed == true) HoldDecision.confirm,
    if (grams != null) HoldDecision.typed,
    if (child != null) HoldDecision.recipe,
  };
  final judged = verbs.contains(HoldDecision.pick)
      ? const {HoldDecision.pick}
      : verbs;
  // One verb at a time with a skip: `skipped` together with a food verb
  // would let the status chain drop the food (skip wins) while the
  // decision below still fired on the request — recording the engine's own
  // guess as a person's decision, library-wide (review, 2026-09-07); with
  // typed grams, it wrote them on a held food's row (v29). Refused before
  // anything is read or written.
  if (skipped != null &&
      (fdcId != null || confirmed != null || grams != null || child != null)) {
    throw const ValidationException(oneDecisionMessage);
  }
  // v41 (api_app §2, A4): a recipe pick is ONE decision, on a line the
  // engine reads as made from a recipe ([subRecipeRowFor]), of a library
  // recipe with totals that is not this recipe; `share` only beside it.
  final madeFromRecipe = subRecipeRowFor(recipe, position, line) != null;
  if (child != null && (fdcId != null || confirmed != null || grams != null)) {
    throw const ValidationException(oneRecipeDecisionMessage);
  }
  if (share != null && child == null) {
    throw const ValidationException(shareWithoutChildMessage);
  }
  if (share != null && (share is! num || !validShare(share.toDouble()))) {
    throw const ValidationException(badShareMessage);
  }
  // v44 (P3 §4): one level is read — a section's own line is never made
  // from another recipe; a section is named only beside its recipe.
  if (child != null && hostOf(recipe.id) != recipe.id) {
    throw const ValidationException(sectionLineChildMessage);
  }
  if (section != null && child == null) {
    throw const ValidationException(_sectionWithoutChildMessage);
  }
  final Recipe? childRecipe;
  if (child != null) {
    // A section key never travels on the wire: `child` is a recipe's slug
    // or id, and `section` names its section.
    final host = child is String && !child.contains('#')
        ? nutritionRecipeOf(db, child)?.recipe
        : null;
    if (host == null) {
      throw const ValidationException(noSuchRecipeMessage);
    }
    if (section == null) {
      childRecipe = host;
    } else {
      childRecipe = section is String
          ? nutritionRecipeOf(db, sectionKeyOf(host.id, section))?.recipe
          : null;
      if (childRecipe == null) {
        throw const ValidationException(_noSuchSectionMessage);
      }
    }
    // An OWN section is the point of a section pick (its key is not this
    // recipe's id); only the recipe itself is refused.
    if (childRecipe.id == recipe.id) {
      throw const ValidationException(selfRecipeMessage);
    }
    if (!madeFromRecipe) {
      throw const ValidationException(notAReferenceMessage);
    }
    // v44 (S10 a): a marinade is poured away — the share eaten is a
    // person's (no figure exists), never the line's "1 recipe" read whole.
    if (share == null &&
        resolveReference(db, recipe, line, ResolverMemo(db)).kind ==
            ReferenceKind.marinade) {
      throw const ValidationException(_marinadeShareMessage);
    }
    if (section != null && nutritionLines(childRecipe).isEmpty) {
      throw const ValidationException(_sectionNoIngredientsMessage);
    }
    if (db.nutritionFor(childRecipe.id) == null) {
      throw ValidationException(
        section == null ? childUncomputedMessage : sectionUncomputedMessage,
      );
    }
    // A share neither sent nor read from the line and the child's yield
    // would store a counted row that counts nothing (v41 verify3 D1) — read
    // as the route reads it ([routeShareOf], v81 F15: an amount-less line
    // takes rule WB's whole batch, as the GET offers it).
    if (share == null && routeShareOf(recipe, line, childRecipe) == null) {
      throw const ValidationException(noShareMessage);
    }
  } else {
    childRecipe = null;
  }
  // The action table: a routed row (it carries a child) reads
  // [routedActions] (v41, F3), every refusal says what the line accepts.
  bool refuses(IngredientMatchRow row) => !judged.every(
    holdActionsOf(
      row.hold,
      routed: row.childRecipeId != null,
      section: hostOf(recipe.id) != recipe.id,
    ).accepts.contains,
  );
  void gate(IngredientMatchRow row) {
    if (refuses(row)) {
      throw ValidationException(
        _refusalOf(
          row.hold,
          routed: row.childRecipeId != null,
          reference: madeFromRecipe,
          heldOnOther: _heldOnOther(row),
        ),
      );
    }
  }

  // A stored hold is RE-READ before it is enforced (RULE A v29, Run 059
  // O6/S1/S6/S27): derived from the caches alone ([cacheOnly] — the GET's
  // reading, [knownFood]; no request), and the DERIVED hold judged: a cache
  // that holds the food again lets the confirm through, as the GET shows.
  // The re-read row is the row the decision lands on (its own line's).
  if (row != null && refuses(row)) {
    final reread = (await derivedFor(
      db,
      cacheOnly,
      recipe,
      position,
      line,
      row,
    )).row;
    gate(reread);
    if (row.raw == line.raw) {
      row = reread;
    }
  }
  if (row != null && row.raw != line.raw) {
    final d = await derivedFor(db, provider, recipe, position, line, row);
    row = d.row;
    unavailable = d.unavailable != null;
  }
  row ??= IngredientMatchRow(
    recipeId: recipe.id,
    position: position,
    raw: line.raw,
    fdcId: null,
    description: null,
    dataType: null,
    confidence: 0,
    grams: null,
    gramSource: null,
    status: 'unmatched',
    itemKey: itemKey,
  );

  final applyToAll = body['apply_to_all'];
  if (applyToAll != null && applyToAll is! bool) {
    throw const ValidationException("'apply_to_all' must be true or false.");
  }

  // The action table again, on the row as derived (a carried row's).
  gate(row);
  // A held reference line is a LINE hold (A2): its decision is never
  // applied to other recipes.
  final heldRecipeLine = recipeLineHolds.contains(row.hold);
  // Set only by the branches that PUT a food on the row in this request.
  var decidedFood = false;
  // A skip or an amount said on the app's row leaves it on the app's food; a
  // pick or a Confirm makes the food the person's ([IngredientMatchRow
  // .appsFood]).
  final appsFood =
      fdcId == null &&
      child == null &&
      confirmed != true &&
      (read?.status == 'auto' || (read?.appsFood ?? false));
  // v102 (M98 R2): an un-skip whose decided-key derivation FDC could not
  // serve — the totals below read it underived.
  var unskipFailed = false;
  if (skipped == true) {
    row = row.copyWith(status: 'skipped');
  } else if (skipped == false) {
    // Un-skip returns the line to automatic triage, as a compute writes it
    // ([unskippedRow]). It must NOT set 'confirmed': blessing whatever
    // low-confidence match the line had would hide it from the review queue
    // as resolved (review B7) — only grams a person typed come back as
    // their counted row.
    row = await unskippedRow(
      db,
      provider,
      recipe,
      position,
      row,
      onUnavailable: () => unskipFailed = true,
    );
  } else if (child != null) {
    // A person's recipe (v41): the child at the share typed, else the
    // line's own share of it; derived below ([derivedFor]'s child arm).
    // `overridden` — a "Save share" on a confirmed child keeps `confirmed`
    // (the typed-grams precedent, N1). Never an ingredient decision (A1 b).
    final picked = childRecipe!;
    final keepStatus =
        row.status == 'confirmed' && row.childRecipeId == picked.id;
    row = row
        .copyWith(clearChild: true)
        .copyWith(
          status: keepStatus ? 'confirmed' : 'overridden',
          childRecipeId: picked.id,
          childShare: share is num
              ? share.toDouble()
              : routeShareOf(recipe, line, picked),
          gramSource: GramSource.recipe.name,
          confidence: 1,
          clearHold: true,
          clearParts: true,
        );
  } else if (fdcId != null) {
    // A finite whole id in FDC's int range: 1e400 threw on toInt() (a
    // 500) and 170931.9 was truncated to 170931 (Run 095 U51).
    if (fdcId is! num || fdcId % 1 != 0 || fdcId <= 0 || fdcId > 0x7fffffff) {
      throw const ValidationException(
        "'fdc_id' must be a positive whole number.",
      );
    }
    // S14: a line made from a recipe takes no food — the sub-recipe gate
    // would derive a bare pick to 0 g, a silent no-op — unless its " or "
    // alternative carries an amount (A10 a: weighed there). Grams a person
    // types with the pick answer the line and stand ahead of the rule, as
    // shipped (Run 051 B3): not refused.
    if (madeFromRecipe && grams == null && foodAlternativeOf(line) == null) {
      throw ValidationException(
        _refusalOf(
          row.hold,
          routed: row.childRecipeId != null,
          reference: true,
        ),
      );
    }
    if (isTypedFoodId(fdcId.toInt()) && db.typedFood(fdcId.toInt()) == null) {
      throw const TypedFoodException('No typed food has that id.');
    }
    // A candidate the sheet showed is a cached hit: it stands in until the
    // grams need FDC's portions (gramsFor), so a pick lands with no provider
    // call while the hourly budget is spent.
    // (`line:` orders the answers scanned — equivalent, as in matchesBody.)
    final picked =
        knownFood(db, fdcId.toInt(), line: weighed) ??
        await cachedFood(db, provider, fdcId.toInt());
    if (picked == null) {
      throw const ValidationException(
        'FoodData Central has no food with that id.',
      );
    }
    // A part the line shows ([partCounted]) goes along, taken of the picked
    // food's whole; any other part, or none of that food's whole now, and it
    // goes with the typed grams.
    final part = row.eatenPart == null || grams != null
        ? null
        : partCounted(
            row,
            await _wholeOnCache(db, recipe, position, line, row),
          );
    // The decision: this food, by a person. What it weighs and holds is
    // derived below ([derivedFor], RULE A — the compute's rule).
    row = row.copyWith(
      fdcId: picked.fdcId,
      description: picked.description,
      dataType: picked.dataType,
      confidence: 1,
      clearGrams: true,
      clearGramSource: true,
      status: 'overridden',
      // The old food's `food_gone` / `food_unavailable` is answered by
      // picking another (v27, v28).
      clearHold: noRecordHolds.contains(row.hold),
    );
    if (part != null) {
      final whole = await _wholeOnCache(
        db,
        provider: provider,
        recipe,
        position,
        line,
        row.copyWith(grams: 1, gramSource: GramSource.override.name),
      );
      if (whole != null) {
        row = row.copyWith(
          raw: line.raw,
          grams: eatenGrams(whole.grams, part),
          gramSource: GramSource.override.name,
          eatenPart: part,
        );
      }
    }
    decidedFood = true;
  } else if (confirmed == true) {
    // A below-gate zero row (0 g, unmeasured or discarded) hides its food:
    // the weak guess is no food a person looked at (ruling 9), and the UI
    // offers no confirm-as-is on it. A bare confirm would still decide
    // that food library-wide — refused (Run 046). A pick, or typed grams,
    // is a real answer; so is a skip. A skipped zero row hides it too.
    // (The food term is equivalent, Run 048 P9: a row on no food at 0 g is
    // a rule row, written at confidence 1, over the gate — it stands for
    // what "hides its food" means.)
    if (grams == null &&
        (row.status == 'auto' || row.status == 'skipped') &&
        row.fdcId != null &&
        row.grams == 0 &&
        (row.gramSource == GramSource.unmeasured.name ||
            row.gramSource == GramSource.discarded.name) &&
        row.hold != 'unnamed_food' &&
        belowConfidenceGate(row.confidence)) {
      throw const ZeroRowException(
        'This line counts as zero on a guessed food: pick a food (with an '
        'amount) or skip it — it cannot be confirmed as it is.',
      );
    }
    row = row.copyWith(status: 'confirmed');
    decidedFood = row.fdcId != null;
    // Its grams and hold are derived below ([derivedFor]): the engine's
    // current weight on this food — a held medium's eaten part, else 0 g
    // poured away (B6, checkpoint 8) — and no hold.
  }

  if (eatenPart is num) {
    // A press types grams: this part of the line's whole, which then stand as
    // typed grams do. "All" of a line the app counts takes them off: the app's
    // own row again ([_givenBack]), or the person's food at the app's weight.
    // Weighed first, from the caches as the GET weighs it: a line with no whole
    // now, or an engine row of the line before an edit, takes no part.
    if (isDecidedRow(row)) {
      final d = await derivedFor(db, cacheOnly, recipe, position, line, row);
      unavailable = unavailable || d.unavailable != null;
      row = withDerived(row, d.row);
    }
    final edited = read != null && !isDecidedRow(read) && read.raw != line.raw;
    final whole = unavailable || edited
        ? null
        : await _wholeOnCache(db, recipe, position, line, row);
    if (whole == null) {
      throw LineMovedException(position);
    }
    if (eatenPart == 1 && !whole.pouredAway) {
      // The stored row too: an amount edit not computed yet has taken its
      // typed grams off [row] alone.
      if (![row, read].any((r) => r?.gramSource == GramSource.override.name)) {
        return null;
      }
      row = row.copyWith(
        raw: line.raw,
        status: 'confirmed',
        clearGrams: true,
        clearGramSource: true,
      );
      if (appsFood &&
          await _givenBack(db, provider, recipe, row, whole, layoutSeq: seq)) {
        await recomputeParentsOf(db, provider, recipe.id);
        return null;
      }
    } else {
      row = row.copyWith(
        raw: line.raw,
        grams: eatenGrams(whole.grams, eatenPart.toDouble()),
        gramSource: GramSource.override.name,
        eatenPart: eatenPart.toDouble(),
        status: pressedStatus(row.status),
      );
    }
  }

  if (grams != null) {
    if (grams is! num || grams <= 0 || grams > 100000) {
      throw const ValidationException(
        "'grams' must be a positive number (at most 100000).",
      );
    }
    if (row.fdcId == null) {
      // Grams without a matched food contribute nothing — a silent no-op
      // the user would mistake for success.
      throw const ValidationException(
        'Pick a matching food first, then set the grams.',
      );
    }
    // Typed for the line as it reads NOW: a decision an amount edit
    // carried whose derivation could not run still has its old text
    // ([derivedFor]'s `unavailable`), and these grams are not the old
    // amount's.
    // They end a part, also when they are the grams it counted.
    row = row
        .copyWith(clearGrams: true)
        .copyWith(
          raw: line.raw,
          grams: grams.toDouble(),
          gramSource: GramSource.override.name,
          // Run 095 U28: typed grams on a skipped row count again (the Fix
          // editor's Save on the Skipped group), as an un-skip then grams do.
          status: row.status == 'auto' || row.status == 'skipped'
              ? 'overridden'
              : row.status,
        );
  }

  if (skipped == null &&
      confirmed == null &&
      fdcId == null &&
      grams == null &&
      child == null &&
      eatenPart == null) {
    throw const ValidationException(
      "Provide at least one of 'fdc_id', 'grams', 'confirmed', 'skipped', "
      "'child', 'eaten_part'.",
    );
  }
  // RULE A: the decision set above (status, food, typed grams); the row
  // stores what it derives on the recipe as it is ([derivedFor] — the hold,
  // the grams unless typed, their source; the sub-recipe rule's gate), the
  // one rule every compute and the matches GET apply. An un-skip is the
  // engine's row again ([unskippedRow]). A derivation that cannot run
  // (FDC out of budget or down for a detail it needs, a food no cache and
  // no FDC answer holds) is RULE A's one unhappy outcome, as at every
  // compute (v26, Run 056 S2/S29): the decision is stored (200), its
  // derived fields as the last derivation left them — the hold kept, a
  // pick's grams none (it clears the old food's) — and the row left
  // UNDERIVED (no `derived_seq`; the totals' stamp stays current), so the
  // recipe reads stale (`stale_reason: underived`) and the next sweep
  // derives it (v27/v28). (v25 dropped the hold and kept
  // the stamp fresh: 0129's held liquid smoke confirmed in an outage sat
  // in `no_grams` for good.) A pick still needs its food above.
  var stored = row;
  FdcFood? storedFood;
  // An un-skip that gives typed grams back ([unskippedRow]) is a decision
  // again: derived like any (v29, Opus critic 3 — a row typed before its food
  // went is held, never counted unheld).
  if (skipped != false || isDecidedRow(row)) {
    final d = await derivedFor(db, provider, recipe, position, line, row);
    stored = d.row;
    storedFood = d.food;
    unavailable = unavailable || d.unavailable != null;
  }
  // A food this derivation found has no record (a confirm of a food FDC
  // no longer serves): the decision stands on the line, held, but is never
  // the ingredient's decision library-wide (Run 058 Opus critic 2: 0148's
  // confirm replaced the key's decision 173468 with the gone food).
  // A routed row's decision travels by the RECIPE twin (v41 F4 a: chosen
  // by the row — a Confirm and a pick alike — never by the request).
  final routedNow = stored.childRecipeId != null && stored.hold == null;
  if (applyToAll == true &&
      (heldRecipeLine || recipeLineHolds.contains(stored.hold))) {
    throw const ValidationException(lineHoldApplyMessage);
  }
  if (!holdActionsOf(stored.hold, routed: routedNow).decidesLibraryWide) {
    if (applyToAll == true) {
      throw ValidationException(
        _refusalOf(
          stored.hold,
          routed: routedNow,
          heldOnOther: _heldOnOther(stored),
        ),
      );
    }
    decidedFood = false;
  }
  // The food the decision names (v39, Y3): a row on a meat-only record
  // this line's skin trip puts it on decides the skin-on record bought
  // ([decisionRecordOf]) — the key's other lines move again only where
  // their own recipe discards the skin. This line's row keeps its food.
  // v83 (F3): only where the line's weigh is the forward move's own term —
  // the DERIVED row's gram source (a pick clears the edited row's); typed
  // grams read the line's own weigh on the derived food, without the
  // recipe's step readers (closer 1; closer 4, RULE C).
  final skinOnId = decidedFood
      ? decisionRecordOf(
          recipe,
          weighed,
          row.fdcId,
          db: db,
          description: row.description,
          gramSource: stored.gramSource,
          food: storedFood,
        )
      : row.fdcId;
  // v101 (Run 073/074 U1): a pick (or Confirm) of a record this line's
  // own moves move AWAY from, no inverse fired, is kept as picked.
  final asPicked =
      decidedFood && pickedMoveSource(db, recipe, weighed, row.fdcId, skinOnId);
  final skinOn = skinOnId == null || skinOnId == row.fdcId
      ? null
      : knownFood(db, skinOnId, line: weighed) ??
            await cachedFood(db, provider, skinOnId);
  final decidedId = skinOn?.fdcId ?? row.fdcId;
  // Everything apply_to_all needs is checked BEFORE the line is written, so
  // a refused request changes nothing — not the line, not the totals (the
  // layout above may still have moved rows; no decision's content changes).
  FdcFood? food;
  final recipeApply = applyToAll == true && routedNow;
  if (recipeApply) {
    // A recipe decision IN THIS REQUEST: a pick (`child`) or a confirm.
    if (child == null && confirmed != true) {
      throw const ValidationException(needsRecipeDecisionMessage);
    }
    if (itemKey.isEmpty) {
      throw const ValidationException(
        'Nothing searchable in this line to match other recipes on.',
      );
    }
  } else if (applyToAll == true) {
    // The decision must be made IN THIS REQUEST — a pick (`fdc_id`) or a
    // confirm. A grams-only edit promotes the engine's own guess to
    // `overridden` on this line, and broadcasting that guess as if a person
    // had chosen the food is exactly what the gate exists to refuse.
    if (!decidedFood) {
      throw const ValidationException(
        "'apply_to_all' needs a food decision in this request — pick a food "
        '(fdc_id) or confirm the current one.',
      );
    }
    if (itemKey.isEmpty) {
      throw const ValidationException(
        'Nothing searchable in this line to match other recipes on.',
      );
    }
    // The food this line was matched on, with no provider call when a
    // cache holds it: a lazy compute's stand-in lives only in a cached
    // search answer, and a decision must land while FDC is out of budget.
    food =
        skinOn ??
        knownFood(db, decidedId!, line: line) ??
        await cachedFood(db, provider, decidedId!);
    if (food == null) {
      throw const ValidationException(
        'FoodData Central has no food with that id.',
      );
    }
  }

  // A food decided IN THIS REQUEST — a pick, or a confirm of a food — is the
  // ingredient's decision from now on, in every recipe: it gets a row of its
  // own, so it outlives this recipe being edited or deleted (before, other
  // lines borrowed it from this row and lost it with it). A grams-only edit
  // decides the amount, not the food, and writes nothing; neither does a
  // skip. The same gate apply_to_all uses.
  // A save, or a layout, during the awaits above (Run 051 C1: a save and
  // its revert hash the same, so the content hash alone cannot tell — the
  // layout sequence can): the rows are laid out on the stored lines again,
  // and the write lands only while this line still stands at [position]
  // and the row the layout gives it is the one this request read (else 409
  // line_moved; this line's row is left as it was). A recipe deleted
  // meanwhile is a 404.
  if (db.contentHashOf(hostOf(recipe.id)) != version ||
      db.layoutSeqOf(recipe.id) != seq) {
    recipe =
        nutritionRecipeOf(db, recipe.id)?.recipe ??
        (throw const NotFoundException('Recipe not found.'));
    final now = nutritionLines(recipe);
    if (position >= now.length || now[position].raw != line.raw) {
      throw LineMovedException(_nearestLineOf(now, line.raw, position));
    }
    layoutMatchRows(db, recipe);
    final laid = db
        .ingredientMatchesFor(recipe.id)
        .where((row) => row.position == position)
        .firstOrNull;
    if (!sameMatchRow(laid, read)) {
      throw LineMovedException(position);
    }
    seq = db.layoutSeqOf(recipe.id);
  }
  if (decidedFood &&
      itemKey.isNotEmpty &&
      saltKeyTakes(itemKey, skinOn?.description ?? row.description)) {
    db.putDecision(
      itemKey: itemKey,
      item: decisionItemOf(line),
      fdcId: decidedId,
      description: skinOn?.description ?? row.description,
      dataType: skinOn?.dataType ?? row.dataType,
      decidedBy: decidedBy,
      asPicked: asPicked,
    );
  }
  // In progress until the totals below are written (v29, migration 017),
  // marked BEFORE the row: a restart between them, or during the totals'
  // await, leaves the recipe stale, never this decision marked derived
  // under totals that miss it (Opus critic 1). The mark is this write's
  // own ([SaltDatabase.markComputing]): its totals release it, never a
  // concurrent pass's.
  final marked = db.markComputing(recipe.id);
  var wrote = false;
  var ended = false;
  try {
    // Derived FOR the layout this write lands under and the inputs the
    // derivation read ([derivedKeyOf]); none when it could not run.
    wrote = db.upsertIngredientMatch(
      stored.copyWith(
        itemKey: itemKey,
        derivedSeq: derivedKeyOf(seq, derivedOn),
        clearDerivedSeq: unavailable,
        appsFood: appsFood && stored.status != 'auto',
      ),
      layoutSeq: seq,
    );
    if (!wrote) {
      throw LineMovedException(position);
    }
    // v102 (M98 R1): the decision settles this recipe's other undecided
    // lines of its key, as the compute writes them, before the one totals
    // write ([settleKeyInRecipe]; the stored recipe as re-read above).
    final settled = decidedFood && itemKey.isNotEmpty
        ? await settleKeyInRecipe(
            db,
            provider,
            recipe,
            position: position,
            itemKey: itemKey,
            seq: seq,
            derivedSeq: derivedKeyOf(seq, derivedOn),
          )
        : (foods: const <int>{}, unavailable: false);
    // A plain recompute: the stamp stays what it was; freshness reads the
    // row ([nutritionIsFresh]). Only THIS line's food and its nutrient
    // record — and the settled lines', which their derivation resolved —
    // are resolved if no cache holds them (v29, Run 059 S13: at most two
    // requests; since v142, 2026-12-11: the narrow un-skip below then runs
    // the recipe's compute); another row whose food no cache holds stays
    // underived. A settle or un-skip FDC could not serve stamps them
    // waiting on USDA.
    await recomputeTotalsResolving(
      db,
      provider,
      recipe,
      only: {...foodsOf(stored.fdcId), ...settled.foods},
      hashed: (recipe: hashedRecipe, hash: derivedOn),
      unavailable: settled.unavailable || unskipFailed,
      ending: marked,
    );
    ended = true;
  } finally {
    if (!ended) {
      db.releaseComputing(recipe.id, owned: marked, stale: wrote);
    }
  }
  // v142 (D1, KNOWN-GAPS v138 / v134 — the un-skip "is what a compute
  // writes"): an un-skip that leaves an `auto` row on a food, at
  // confidence 1 or more, that weighs nothing of the line (a person's pick
  // of a food that cannot weigh it, a line-local salt-and-pepper pick, or
  // an engine row of that shape) runs the recipe's compute now, so the row
  // is the compute's, never the picked food with no grams until the next
  // compute. Only such a row (no grams): an engine row the un-skip gives
  // back weighed is already the compute's. Not cache-only — a
  // cache-only pass would hold an uncached line `food_unavailable`; this
  // one pass asks what a compute pass of the recipe asks (none when its
  // searches and records are cached; a Recompute also computes a stale
  // section or library child first). Never an un-skip FDC could not serve
  // (`unskipFailed`, v102 R2 / v103 U4): its totals read `underived`
  // until a compute asks again — this one would only re-read the same
  // failure and stamp them fresh. An FDC failure that stops this compute
  // (any [NutritionProviderException]: an outage, no key, a rejected key,
  // the budget spent) is not the un-skip's failure: the un-skip is written
  // above, so the PUT answers it, and the label the compute left stale
  // (`interrupted`) waits for the next Recompute.
  // 2026-12-29 (KNOWN-GAPS v156, Run 109/110): so does every un-skip that
  // gives the line back to the app (not [isDecidedRow]: no typed grams came
  // back) from a row skipped on the app's food ([appsFood]) or on no food. A
  // skip keeps what the matcher of its day read, no compute reads a skipped
  // line, and a matcher change since reads the line otherwise
  // (eggplant-parmesan|14, skipped under matcher 131: part-skim 170847 at
  // 0.79 came back under 132, the label fresh, where a compute writes
  // whole-milk 170846) — "weighed is already the compute's" above held only
  // within one matcher. Never a row skipped on a person's food (a food, no
  // mark): it comes back as before.
  if (skipped == false &&
      !unskipFailed &&
      (!isDecidedRow(stored) && (appsFood || stored.fdcId == null) ||
          stored.status == 'auto' &&
              stored.fdcId != null &&
              stored.confidence >= 1 &&
              stored.grams == null)) {
    try {
      await matchAndCompute(db, provider, recipe);
    } on NutritionProviderException {
      // Stale, by the compute's own release ([matchAndCompute]).
    }
  }
  // v47 (F3, Run 062 O3 / Run 061 S5): a SECTION's decision re-reads the
  // parents routed to it in this request ([recomputeParentsOf]) — the
  // queue's `finishes` credits them. Its host is the decided line's own
  // recipe (as the queue's promise reads it): any other parent it
  // completed is in the apply's receipt. R132 (2026-12-04): a whole
  // RECIPE's decision re-reads the recipes reading it the same way.
  final host = hostOf(recipe.id);
  final parentsDone = [
    for (final id in await recomputeParentsOf(db, provider, recipe.id))
      if (id != host) id,
  ];

  if (recipeApply) {
    return applyRecipeToOthers(
      db,
      provider,
      itemKey: itemKey,
      childId: stored.childRecipeId!,
      excluding: (recipeId: recipe.id, position: position),
      alsoCompleted: parentsDone,
    );
  }
  if (food == null) {
    return null;
  }
  return applyDecisionToOthers(
    db,
    provider,
    itemKey: itemKey,
    decided: food,
    excluding: (recipeId: recipe.id, position: position),
    alsoCompleted: parentsDone,
    asPicked: asPicked,
  );
}

/// "All" on the app's food ([IngredientMatchRow.appsFood]): the line is the
/// app's own again. It is stored `auto` at [whole] and the recipe is computed,
/// so the row and the label are what one compute of this recipe gives now,
/// also where that holds the line on another food than [confirm]'s, or guesses
/// it below the gate. False where it does so on the SAME food: [confirm] is to
/// be written, that food counted whole (`409` if the recipe was saved
/// meanwhile, the row left as computed). Where a provider failure stops the
/// compute, the row stands as stored here, or as the compute had written it by
/// then (perhaps held, or on another food), and the label is stale
/// (`interrupted`).
Future<bool> _givenBack(
  SaltDatabase db,
  NutritionProvider provider,
  Recipe recipe,
  IngredientMatchRow confirm,
  WholeLine whole, {
  required int layoutSeq,
}) async {
  final own = confirm.copyWith(
    status: 'auto',
    grams: whole.grams,
    gramSource: whole.source,
    clearDerivedSeq: true,
    appsFood: false,
  );
  if (!db.upsertIngredientMatch(own, layoutSeq: layoutSeq)) {
    throw LineMovedException(own.position);
  }
  try {
    await matchAndCompute(db, provider, recipe);
  } on NutritionProviderException {
    recomputeTotals(db, recipe);
    db.releaseComputing(recipe.id, owned: false, stale: true);
    return true;
  }
  final now = db
      .ingredientMatchesFor(recipe.id)
      .where((row) => row.position == own.position)
      .firstOrNull;
  return now?.status != 'auto' ||
      now!.fdcId != confirm.fdcId ||
      now.hold == null && !belowConfidenceGate(now.confidence);
}

/// [wholeLineOf], or none where [provider] cannot serve what it reads. From the
/// caches alone by default: the matches GET sends that one and the PUT refuses
/// by it. A pick asks the request's own provider, for the picked food's whole.
Future<WholeLine?> _wholeOnCache(
  SaltDatabase db,
  Recipe recipe,
  int position,
  IngredientLine line,
  IngredientMatchRow row, {
  ({FdcFood? food})? resolved,
  ResolverMemo? memo,
  NutritionProvider provider = cacheOnly,
}) async {
  try {
    return await wholeLineOf(
      db,
      provider,
      recipe,
      position,
      line,
      row,
      resolved: resolved,
      references: memo,
      m52Memo: memo,
    );
  } on NutritionProviderException {
    return null;
  }
}

/// `PUT …/matches/<pos>` `{raw, typed_food: {name, serving, figures}}`: a
/// food typed from its package, stored and picked for the line as any food is
/// ([applyMatchOverride], its rules and refusals). The same form saved again
/// is the same food ([SaltDatabase.twinTypedFood]), so a save refused or cut
/// off after the insert leaves at most one unused food, taken up by the next.
/// With an `id`, the food the line stands on is changed instead, for every
/// line on it ([editTypedFood]): no pick, no decision; an edit made on an
/// older reading of the line or of the food is refused (docs/API.md, the
/// PUT's `typed_food.was`). Any other food whose name is taken
/// ([SaltDatabase.typedFoodNamed]) is refused, before any write.
Future<void> saveTypedFood(
  SaltDatabase db,
  NutritionProvider fdc,
  Recipe given,
  int position,
  Map<String, Object?> body, {
  int? decidedBy,
}) async {
  if (body.keys.any((key) => key != 'raw' && key != 'typed_food')) {
    throw const TypedFoodException(
      "'typed_food' goes with no other change of the line.",
    );
  }
  final (:food, :id, :was) = readTypedFood(body['typed_food']);
  final recipe = nutritionRecipeOf(db, given.id)?.recipe ?? given;
  final lines = nutritionLines(recipe);
  // Before the insert: a line that moved leaves no food behind.
  _lineSeen(lines, position, body['raw']);
  if (id != null) {
    bool stands(TypedFoodForm form) =>
        db.typedFoodReads(id, form.name, form.serving, form.figures);
    if (_rowAt(db, recipe, lines, position)?.fdcId != id ||
        was != null && !stands(was) && !stands(food)) {
      throw LineMovedException(position);
    }
    if ((db.typedFoodNamed(food.name)?.id ?? id) != id) {
      throw const TypedFoodNameTakenException();
    }
    return editTypedFood(
      db,
      fdc,
      id,
      name: food.name,
      serving: food.serving,
      figures: food.figures,
    );
  }
  final twin = db.twinTypedFood(food.name, food.serving, food.figures);
  if (twin == null && db.typedFoodNamed(food.name) != null) {
    throw const TypedFoodNameTakenException();
  }
  await applyMatchOverride(db, fdc, given, position, {
    'raw': body['raw'],
    'fdc_id': twin ?? db.insertTypedFood(food.name, food.serving, food.figures),
  }, decidedBy: decidedBy);
}

/// The stored row of [lines]' line at [position] of [recipe], as the matches
/// GET pairs it.
IngredientMatchRow? _rowAt(
  SaltDatabase db,
  Recipe recipe,
  List<IngredientLine> lines,
  int position,
) => pairRowsToLines(
  db.ingredientMatchesFor(recipe.id),
  lines,
  laidOut: db.layoutOf(recipe.id).lines,
)[position];

/// `GET /api/v1/nutrition/search?recipe=&position=&raw=&serving=`: what the
/// line at [position] of [recipe] would count on a food typed with [serving]
/// — [saveTypedFood]'s own derivation run dry ([derivedFor], [cacheOnly]), in
/// parts the form's sentence is made of. `silent` wherever that sentence
/// could be false: nothing is said, the save says it.
Future<Map<String, Object?>> servingPreviewBody(
  SaltDatabase db,
  Recipe recipe,
  int position, {
  required String? raw,
  required String serving,
}) async {
  const silent = {'state': 'silent'};
  final lines = nutritionLines(recipe);
  final line = _lineSeen(lines, position, raw);
  final read = parsePackageServing(serving);
  final stored = _rowAt(db, recipe, lines, position);
  if (read == null ||
      // An edit leaves a skip and typed grams as they are.
      isTypedFoodId(stored?.fdcId) &&
          (stored!.status == 'skipped' ||
              stored.gramSource == GramSource.override.name) ||
      // The save is refused ("1 recipe Green Curry Paste … or 2 tablespoons
      // store-bought green curry paste", routed to the recipe).
      !holdActionsOf(
        stored?.hold,
        routed: stored?.childRecipeId != null,
        section: hostOf(recipe.id) != recipe.id,
      ).accepts.contains(HoldDecision.pick)) {
    return silent;
  }
  // The base is no food's id.
  final draft = draftFood(typedFoodIdBase, '', read, const {});
  final weighed = weighedLine(recipe, line);
  final plain = lineGrams(db, weighed, draft, recipe: recipe);
  final amount = spokenLineAmount(weighed.amounts);
  // An amount the serving cannot read waits, whatever the recipe does with
  // the line. Not so a line held already: its hold may outlast a better
  // serving.
  final unread = plain == null && amount != null && stored?.hold == null;
  // The coat and fat plan reads its foods from the stored rows.
  if (!unread && m52LineAt(recipe, line, position)) return silent;
  // Read from the caches alone it cannot fail: the draft is at hand, and a
  // pick fetches no second record.
  final row = (await derivedFor(
    db,
    cacheOnly,
    recipe,
    position,
    line,
    IngredientMatchRow(
      recipeId: recipe.id,
      position: position,
      raw: line.raw,
      fdcId: draft.fdcId,
      description: draft.description,
      dataType: draft.dataType,
      confidence: 1,
      grams: null,
      gramSource: null,
      status: 'overridden',
      itemKey: lineKeyOf(line),
    ),
    resolved: (food: draft),
  )).row;
  final grams = row.grams;
  final twoFoods = namesSecondFood(weighed.read);
  // A medium's hold says a part of the line is eaten: not that it is two foods.
  if (row.hold != null &&
      (twoFoods || !(unread && mediumHolds.contains(row.hold)))) {
    return silent;
  }
  if (grams == null) {
    // A line that follows its ingredient's decision does not wait: the edit
    // sends it to its own USDA match.
    if (stored?.status == 'auto' && isTypedFoodId(stored?.fdcId)) {
      return silent;
    }
    if (twoFoods) {
      // It waits for naming two foods where the engine says so (docs/API.md,
      // the PUT's `typed_food`, W3), whether or not this serving reads the
      // first. Not "12 parsley stems, plus 3 tablespoons chopped fresh
      // parsley leaves", its stems thrown away: a spoon serving counts it.
      final outcome = engineOutcome(
        recipe,
        weighed,
        draft,
        plain,
        decided: true,
      );
      return outcome.hold == 'second_food' ? {'state': 'two_foods'} : silent;
    }
    // Waits for another reason (bought in the shell), or the draft's missing
    // name: a food named as a salt takes the salt the steps print
    // ([stepAmountGrams]), on "Table salt" or "Salt and pepper".
    final salt = draftFood(typedFoodIdBase, 'salt', read, const {});
    return plain != null || lineGrams(db, weighed, salt, recipe: recipe) != null
        ? silent
        : amount == null
        ? {'state': 'no_amount'}
        : {
            'state': 'unreadable',
            'line_amount': unreadAmountOf(db, weighed, draft),
          };
  }
  // Its eaten part is taken of what would be said here; thrown away, a share
  // of it, or an amount only the steps give.
  if (stored?.eatenPart != null ||
      plain == null ||
      row.gramSource != plain.source.name ||
      (plain.grams - grams).abs() > 0.05 ||
      amount == null) {
    return silent;
  }
  final servings = plain.servings;
  // "2½ cups (8¾ ounces) plus ⅓ cup sliced blanched almonds": the ⅓ cup is
  // read through the serving, so "from its printed weight" is half the truth.
  if (servings == null) {
    final unmeasured = PackageServing(read.text, read.weight, const []);
    final printed = lineGrams(
      db,
      weighed,
      draftFood(typedFoodIdBase, '', unmeasured, const {}),
      recipe: recipe,
    );
    if (printed?.grams != plain.grams) return silent;
  }
  return {
    'state': servings == null ? 'weight' : 'counts',
    'grams': grams,
    'line_amount': plain.said ?? 'printed weight',
    if (servings != null) ...{
      'servings': shareText(servings),
      'one': isOneServing(servings),
    },
    'ml_as_grams': read.mlAsGrams,
  };
}

/// [lines]' line at [position] as the client saw it — `raw`, the text it
/// read there: a save since moved it, 409 line_moved naming where it is now;
/// nothing is written. No line there: 404.
IngredientLine _lineSeen(
  List<IngredientLine> lines,
  int position,
  Object? seen,
) {
  if (seen != null && seen is! String) {
    throw const ValidationException("'raw' must be a string.");
  }
  if (seen is String &&
      (position < 0 ||
          position >= lines.length ||
          lines[position].raw != seen)) {
    throw LineMovedException(_nearestLineOf(lines, seen, position));
  }
  if (position < 0 || position >= lines.length) {
    throw NotFoundException('No ingredient line at position $position.');
  }
  return lines[position];
}

/// Run 095 U30: `PUT …/matches/<pos>` `{raw, withdraw: true}` — stops using
/// the FOOD decision of the line's ingredient on every line that follows it
/// ([withdrawDecision]; the key is read from the line, never sent). The
/// PUT's guards: `raw` ([_lineSeen]), one change per request; a compute
/// already running for a follower's recipe is left to it (`moved`).
Future<AppliedToOthers> withdrawLineDecision(
  SaltDatabase db,
  NutritionProvider fdc,
  Recipe given,
  int position,
  Map<String, Object?> body,
) async {
  final recipe = nutritionRecipeOf(db, given.id)?.recipe ?? given;
  final line = _lineSeen(nutritionLines(recipe), position, body['raw']);
  for (final other in const [
    'fdc_id',
    'grams',
    'confirmed',
    'skipped',
    'child',
    'section',
    'share',
    'apply_to_all',
    'eaten_part',
  ]) {
    if (body[other] != null) {
      throw const ValidationException(withdrawAloneMessage);
    }
  }
  return withdrawDecision(
    db,
    fdc,
    lineKeyOf(line),
    running: (id) => recipeComputeJobId(id) != null,
  );
}

/// The 422 for `withdraw` carried with another change (Run 095 U30).
const String withdrawAloneMessage =
    "'withdraw' cannot be combined with another change — one decision per "
    'request.';

/// The 422 for a decision a held line's action table refuses
/// ([holdActions]): only another food or a skip answers a food with no
/// USDA record.
const String noRecordMessage =
    'USDA has no record of this food to count — pick another food or skip '
    'the line.';

/// The 422 for a confirm or typed grams on a food USDA keeps failing on
/// (`food_unavailable`, v29 — Run 059 S3: it said "no record" of a food
/// USDA serves when it is up).
const String unavailableMessage =
    'USDA could not serve this food — pick another food or skip the line.';

/// The 422 for a skip carried with another verb.
const String oneDecisionMessage =
    "'skipped' cannot be combined with 'fdc_id', 'confirmed', 'grams' or "
    "'child' — one decision per request.";

/// The 422 for a recipe pick carried with a food verb (v41).
const String oneRecipeDecisionMessage =
    "'child' cannot be combined with 'fdc_id', 'confirmed' or 'grams' — "
    'one decision per request.';

/// The 422s of a recipe pick (v41, api_app §2 G7; the owner may reword).
const String noSuchRecipeMessage = 'No recipe with that id.';

/// The 404 of `?section=` naming no section of the recipe (v44, the
/// approved copy delta §6).
const String _noSectionRouteMessage = 'No section with that title.';

/// The 422s of a section pick (v44, P3 §4; the approved copy delta §6).
const String _sectionWithoutChildMessage =
    'Pick a recipe first, then its section.';

/// `section` not a string, or no section of `child` has that title.
const String _noSuchSectionMessage =
    'No section with that title in that recipe.';

/// A section with no ingredient lines (a prose variation).
const String _sectionNoIngredientsMessage =
    'That section lists no ingredients — it cannot be counted.';

/// A section with no stored totals (a child section not swept yet).
const String sectionUncomputedMessage =
    'That section has no totals yet — compute its recipe first.';

/// A recipe picked for a line of a section (`?section=` on the PUT): one
/// level is read.
const String sectionLineChildMessage =
    "Only one level is read — a section's line is not made from another "
    'recipe.';

/// A recipe picked for one of its own lines.
const String selfRecipeMessage = 'A recipe cannot be made from itself.';

/// A recipe picked for a line the engine reads as no reference.
const String notAReferenceMessage = 'This line is not made from a recipe.';

/// A recipe picked that has no stored totals.
const String childUncomputedMessage =
    'That recipe has no totals yet — compute it first.';

/// A share that is not a number in (0, 100].
const String badShareMessage =
    "'share' must be a positive number (at most 100).";

/// A recipe picked with no share sent, for a line whose share of it the
/// route cannot read ([routeShareOf] null): a person sets the share.
const String noShareMessage = 'No share the yield can read — set the share.';

/// A recipe picked for a marinade line with no share sent (v44, S10 a).
const String _marinadeShareMessage =
    'Set the share that is eaten — the rest is poured away.';

/// A share sent with no recipe.
const String shareWithoutChildMessage =
    'Pick a recipe first, then set the share.';

/// A food, a confirm or typed grams refused on a ROUTED reference row.
const String routedMessage =
    'This line is made from a recipe — confirm it, choose another recipe, '
    'or skip the line.';

/// A decision refused on a `choose_recipe` / `nested_recipe` line.
const String chooseRecipeMessage =
    'This line is made from a recipe — choose a recipe, or skip the line.';

/// A decision refused on a `discarded_recipe` line (A5 a).
const String marinadeMessage =
    'This marinade is poured away — confirm it, choose a recipe, or skip '
    'the line.';

/// A food or a recipe refused on a reference line the engine does not
/// route (R3's 0 g row: a section, a dish served with, no amount, no
/// share — A3 a: its one action is a skip).
const String notRoutedMessage =
    'This line is made from a recipe that is not counted yet — skip the '
    'line if the recipe is made without it.';

/// An `apply_to_all` on a held reference line (a LINE hold, A2).
const String lineHoldApplyMessage =
    'A held recipe line is decided in this recipe only.';

/// An `apply_to_all` on a routed row with no recipe decision in the
/// request (F4 a: the twin of "needs a food decision").
const String needsRecipeDecisionMessage =
    "'apply_to_all' needs a recipe decision in this request — choose a "
    'recipe (child) or confirm the current one.';

/// The 422 a line's action table refuses with, by [hold]: on a [routed]
/// row (it carries a child) and on a line made from a recipe the engine
/// does not route ([reference]), what the line accepts (v41, N2) — never
/// "no record of this food" on a line that takes no food. v110 X3: a hold
/// that waits on ANOTHER record than the row's food ([heldOnOther] — a
/// pair's juice) names "this line's second food".
String _refusalOf(
  String? hold, {
  bool routed = false,
  bool reference = false,
  bool heldOnOther = false,
}) {
  final message = switch (hold) {
    foodUnavailableHold => unavailableMessage,
    chooseRecipeHold || nestedRecipeHold => chooseRecipeMessage,
    discardedRecipeHold => marinadeMessage,
    null when routed => routedMessage,
    null when reference => notRoutedMessage,
    _ => noRecordMessage,
  };
  return heldOnOther
      ? message.replaceFirst('this food', "this line's second food")
      : message;
}

/// v110 X3: whether [row]'s hold waits on another record than its food
/// (`held_on`, a pair's juice) — the matches GET serves `held_on` then.
/// v111 Y2: ONLY a pair's second record — `held_on` is no stored part (the
/// pair's parts-less rows), or the part stored under it is the `juice`; a
/// rule B1 bacon row held on one of its own parts reads "this food" (v109).
/// (`partsOf` carries no role: the role is read here.)
/// v114 (M101): a two-part rule's SECOND role — the citrus `juice`, or an
/// egg pair's part word (its first part is the row's own record, false
/// above).
bool _heldOnOther(IngredientMatchRow row) {
  final on = row.heldOn;
  if (on == null || on == row.fdcId) {
    return false;
  }
  for (final part
      in row.parts == null
          ? const <dynamic>[]
          : jsonDecode(row.parts!) as List<dynamic>) {
    if ((part as Map<String, dynamic>)['fdc_id'] == on) {
      return const {'juice', 'egg', 'yolk', 'white'}.contains(part['role']);
    }
  }
  return true;
}

/// The position of the line of [lines] reading [raw] nearest [position]
/// (the earlier on a tie), or null when none does.
int? _nearestLineOf(List<IngredientLine> lines, String raw, int position) {
  int? best;
  for (final (at, line) in lines.indexed) {
    if (line.raw == raw &&
        (best == null || (at - position).abs() < (best - position).abs())) {
      best = at;
    }
  }
  return best;
}

/// Whether FDC's WHOLE cached answer (the row under [answerQuery]) names
/// the ingredient of [query] — the answer, not the eight candidates the body
/// shows (a carrier ranked ninth still means the search found the food).
/// Null when never searched; false for an empty answer.
bool? _answerNamesIngredient(
  SaltDatabase db,
  String query,
  String answerQuery,
) {
  final cached = db.fdcSearchCacheGet(answerQuery);
  if (cached == null) {
    return null;
  }
  final answer = [
    for (final entry in jsonDecode(cached) as List<dynamic>)
      FdcCandidate.fromJson(entry as Map<String, dynamic>),
  ];
  return answer.isNotEmpty && candidatesNameIngredient(query, answer);
}

/// Masks a stored API key for display: last four characters only.
String maskKey(String key) =>
    key.length <= 4 ? '****' : '****${key.substring(key.length - 4)}';
