import 'package:dio/dio.dart';

import 'package:salt_app/core/api/recipe_repository.dart'
    show RepositoryException, apiGuard;
import 'package:salt_shared/salt_shared.dart' show typedFoodDataType;

/// One nutrient row of the computed label.
class NutrientValue {
  const NutrientValue({
    required this.key,
    required this.label,
    required this.amount,
    required this.unit,
    this.dvPercent,
    this.unreadShare = 0,
    this.filledShare = 0,
  });

  final String key;
  final String label;
  final double amount;
  final String unit;

  /// % Daily Value, or null when the FDA defines none (total sugars,
  /// trans fat, mono/poly).
  final double? dvPercent;

  /// v132 (batch PB3): the share of the line's base whose ingredients list
  /// no figure for it (`unread_share`; 0 when absent — an older server).
  final double unreadShare;

  /// v132 (PB3): the share of the line's amount borrowed from a similar
  /// food's record (`filled_share`; 0 when absent).
  final double filledShare;
}

/// The computed per-serving label for a recipe.
class RecipeNutrition {
  const RecipeNutrition({
    required this.status,
    this.servingBasis,
    this.basisKind = 'per_serving',
    this.basisUnit,
    this.yieldWords,
    this.caloriesPerServing,
    this.perServing = const {},
    this.totalGrams,
    this.matchedCount = 0,
    this.totalCount = 0,
    this.lowConfidence = 0,
    this.noAmountCount = 0,
    this.computedAt,
    this.computingJobId,
    this.staleReason,
    this.includes = const [],
    this.partial = const [],
    this.servedWith = const [],
    this.typedFigures = false,
  });

  factory RecipeNutrition.fromJson(Map<String, dynamic> json) {
    final perServing = <String, NutrientValue>{};
    final raw = json['per_serving'];
    if (raw is Map<String, dynamic>) {
      for (final entry in raw.entries) {
        final value = entry.value;
        if (value is Map<String, dynamic> && value['amount'] is num) {
          perServing[entry.key] = NutrientValue(
            key: entry.key,
            label: value['label'] as String? ?? entry.key,
            amount: (value['amount']! as num).toDouble(),
            unit: value['unit'] as String? ?? '',
            dvPercent: (value['dv_percent'] as num?)?.toDouble(),
            unreadShare: (value['unread_share'] as num?)?.toDouble() ?? 0,
            filledShare: (value['filled_share'] as num?)?.toDouble() ?? 0,
          );
        }
      }
    }
    return RecipeNutrition(
      status: json['status'] as String? ?? 'none',
      servingBasis: (json['serving_basis'] as num?)?.toInt(),
      basisKind: json['basis_kind'] as String? ?? 'per_serving',
      basisUnit: json['basis_unit'] as String?,
      yieldWords: json['yield_words'] as String?,
      caloriesPerServing: (json['calories_per_serving'] as num?)?.toDouble(),
      perServing: perServing,
      totalGrams: (json['total_grams'] as num?)?.toDouble(),
      matchedCount: (json['matched_count'] as num?)?.toInt() ?? 0,
      totalCount: (json['total_count'] as num?)?.toInt() ?? 0,
      lowConfidence: (json['low_confidence'] as num?)?.toInt() ?? 0,
      noAmountCount: (json['no_amount_count'] as num?)?.toInt() ?? 0,
      computedAt: json['computed_at'] as String?,
      computingJobId: (json['computing_job_id'] as num?)?.toInt(),
      staleReason: json['stale_reason'] as String?,
      includes: [
        for (final raw in _list(json['includes']))
          (
            slug: raw['slug'] as String?,
            title: raw['title'] as String? ?? '',
            section: raw['section'] as String?,
            hostTitle: raw['host_title'] as String?,
            flag: raw['flag'] as String?,
          ),
      ],
      partial: [
        for (final raw in _list(json['partial']))
          (
            position: (raw['position'] as num?)?.toInt() ?? 0,
            kind: raw['kind'] as String? ?? '',
            name: raw['name'] as String?,
            title: raw['title'] as String?,
            matched: (raw['matched'] as num?)?.toInt(),
            total: (raw['total'] as num?)?.toInt(),
            reason: raw['reason'] as String?,
          ),
      ],
      servedWith: [
        for (final raw in _list(json['served_with']))
          (
            position: (raw['position'] as num?)?.toInt() ?? 0,
            name: raw['name'] as String? ?? '',
          ),
      ],
      typedFigures: json['typed_figures'] == true,
    );
  }

  /// The child recipes the totals count (v41): their titles and a flag
  /// ("approximation") when the row carries one. Shown to members too.
  /// A section (v44) carries its [section] title, and [hostTitle] when its
  /// host is another recipe.
  final List<
    ({
      String? slug,
      String title,
      String? section,
      String? hostTitle,
      String? flag,
    })
  >
  includes;

  /// The reference lines that make the label partial (v41): `kind` `held` |
  /// `child_partial` | `not_routed`, with the line's reference [name], the
  /// child's [title] and its matched/total lines, and a not-routed `reason`.
  final List<
    ({
      int position,
      String kind,
      String? name,
      String? title,
      int? matched,
      int? total,
      String? reason,
    })
  >
  partial;

  /// The references served with the dish (matcher v52, rule SW): accounted,
  /// never [partial] — each its line [position] and the recipe's [name],
  /// the label's "Served with {name} — not counted." line.
  final List<({int position, String name})> servedWith;

  /// Whether the printed figures hold an amount a person typed from a
  /// package (`typed_figures`, sent only when true; members too).
  final bool typedFigures;

  /// Why a `stale` body is stale (v28, Run 058 S15): `inputs` — the
  /// ingredients or their layout changed since the totals were computed;
  /// `underived` — they did not, but a person's decision is waiting on USDA
  /// (a derivation that could not run). Null when not stale (or from an
  /// older server).
  final String? staleReason;

  /// `none` | `complete` | `partial` | `stale`.
  final String status;
  final int? servingBasis;

  /// `per_serving`, or `per_batch` when the basis is 1 — the figure is the
  /// whole batch (a loaf, a pie); the label says so.
  final String basisKind;
  bool get perBatch => basisKind == 'per_batch';

  /// The unit the basis counts (v128, rule U): `loaf`, `pizza`, `baguette`,
  /// `cup`, `jar`, `pound` or `batch`; null for a serving (an older server
  /// sends none: the plain serving label).
  final String? basisUnit;

  /// The cookbook's yield words ("one 9-inch loaf"), null without a MAKES
  /// yield.
  final String? yieldWords;
  final double? caloriesPerServing;

  /// Nutrient key → value, in the server's (label) order.
  final Map<String, NutrientValue> perServing;
  final double? totalGrams;

  /// Lines contributing nutrients vs total ingredient lines.
  final int matchedCount;
  final int totalCount;

  /// Auto matches below 0.5 confidence that nobody has reviewed yet.
  final int lowConfidence;

  /// The server's `no_amount_count` (docs/API.md), said by the match badge
  /// and the ingredient list alike; 0 from an older server.
  final int noAmountCount;
  final String? computedAt;

  /// A background compute in flight for this recipe (the client polls this
  /// job and re-attaches to it after navigating away and back). Null when
  /// nothing is running.
  final int? computingJobId;

  bool get exists => status != 'none';

  /// The badge stays amber while anything needs a human look: an
  /// unmatched line, or an unreviewed low-confidence match.
  bool get needsReview => matchedCount < totalCount || lowConfidence > 0;
}

/// One ingredient line's match state on the review sheet.
/// A hand search's answer: the ranked foods, the words FDC was actually
/// asked (after the matcher's normalization and rewrites), whether the
/// answer came from the search cache, and when FDC was last asked.
/// [usdaError]: why USDA gave nothing, in the server's words, when the foods
/// typed before are answered all the same (`usda_error`); null otherwise.
typedef FoodSearch = ({
  List<MatchCandidate> items,
  String query,
  bool cached,
  DateTime? cachedAt,
  String? usdaError,
});

/// A food typed from its package: what the form holds, the PUT's
/// `typed_food` and a row's `match.typed`. [id] null: not saved yet.
class TypedFood {
  const TypedFood({
    this.id,
    this.was,
    required this.name,
    required this.serving,
    required this.figures,
  });

  factory TypedFood.fromJson(Map<String, dynamic> json) => TypedFood(
    id: (json['id'] as num?)?.toInt(),
    name: json['name'] as String? ?? '',
    serving: json['serving'] as String? ?? '',
    figures: {
      if (json['figures'] case final Map<String, dynamic> figures)
        for (final MapEntry(:key, :value) in figures.entries)
          if (value is num) key: value.toDouble(),
    },
  );

  final int? id;

  /// On an edit, the food its form was filled from: the server refuses the
  /// edit when the stored food is another by now, or an old form would undo a
  /// newer correction on every line that uses it (docs/API.md,
  /// `typed_food.was`).
  final TypedFood? was;
  final String name;

  /// The serving size as printed: "¼ tsp (0.6 g)".
  final String serving;

  /// The amounts in one serving by label key (`energy` is Calories). A line
  /// the package does not print is absent: not known, never 0.
  final Map<String, double> figures;

  Map<String, dynamic> toJson() => {
    if (id != null) 'id': id,
    // Without its id: the server takes no other key in it.
    if (was != null) 'was': was!._printed,
    ..._printed,
  };

  Map<String, dynamic> get _printed => {
    'name': name,
    'serving': serving,
    'figures': figures,
  };
}

/// What a person typed in the typed-food form of one line, kept as typed
/// until the form's Cancel, a decision that landed on the line or, for a
/// correction, the line's leaving the food (`NutritionCubit.keepTypedDraft`).
/// The line is [raw], last seen at
/// [position] of [recipe]'s [section].
class TypedDraft {
  TypedDraft({
    required this.recipe,
    required this.section,
    required this.raw,
    required this.position,
    required this.editing,
    required this.boxes,
    this.sent = const {},
    this.refused,
    this.stale = false,
  });

  final String recipe;
  final String? section;
  final String raw;
  final int position;

  /// The food being corrected, as the form last read it (what the edit sends
  /// as [TypedFood.was]); null for a new food.
  final TypedFood? editing;

  /// The text of each box, by label key, `name` and `serving`: "0.50", a lone
  /// point and a half-typed serving size come back as they were.
  final Map<String, String> boxes;

  /// The boxes a save of this correction changed that no reading of the food
  /// has shown changed since: its answer may be lost and the save not.
  final Set<String> sent;

  /// The name the server refused this food for (`typed_food_name_taken`).
  String? refused;

  /// The server refused this correction as made on an older reading of the
  /// food (`line_moved`), and the person was told.
  bool stale;
}

/// What a line would do on a food with the serving size being typed.
enum ServingState {
  /// Weighed through the serving's measure or count.
  counts('counts'),

  /// Weighed by the weight the line itself prints.
  weight('weight'),

  /// Its amount cannot be read through this serving size: saved, it waits.
  unreadable('unreadable'),

  /// The line names two foods: saved, it waits, whatever the serving size.
  twoFoods('two_foods'),

  /// The line gives no amount.
  noAmount('no_amount');

  const ServingState(this.wireName);

  final String wireName;
}

/// The server's answer to a serving size being typed, in the parts the form's
/// sentence is made of. `counts` has all of them; `weight` no [servings];
/// `unreadable` the [lineAmount] alone; `twoFoods` and `noAmount` none.
typedef ServingPreview = ({
  ServingState state,
  double grams,
  // "1½ teaspoons", "2–4 tablespoons (the midpoint)", "printed weight".
  String lineAmount,
  // "6", "⅔"; [one]: read "serving", not "servings".
  String servings,
  bool one,
  bool mlAsGrams,
});

DateTime? _timestamp(Object? value) =>
    value is String ? DateTime.tryParse(value) : null;

/// What an `apply_to_all` reached: recipes and lines written, recipes that
/// failed part-way (their lines are set; their labels wait for the next
/// compute), the reached recipes it completed (and their ids), and the
/// targets it left because their recipe was laid out anew while it waited
/// (`moved`: left for their next compute). The rest of the offered lines:
/// `decided` (a person decided it meanwhile), `gone` (another ingredient
/// now, or its line or recipe is gone), `failedLines` (its recipe failed)
/// and `unavailable` (USDA could not serve what weighing it needs: left as
/// it was, for its recipe's next compute — server RULE A, v27) — with
/// `lines` and `moved`, every line the offer counted.
typedef MatchApplied = ({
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

/// A match override's answer: the refreshed match list, and the apply-to-all
/// receipt when one was asked for.
typedef MatchOverrideResult = ({
  List<IngredientMatch> matches,
  MatchApplied? applied,
});

/// Run 095 U30: a person's FOOD decision on the line's ingredient while
/// lines follow it (the matches body's `decision`, admin only): the food,
/// the parsed item the apply offer names, and the followers — the engine's
/// own lines on that food, or on the sibling record the decision put them
/// on (a cut's own trim) — in lines and recipes.
typedef MatchDecision = ({
  int fdcId,
  String description,
  String? item,
  int lines,
  int recipes,
});

/// [MatchApplied] from its wire shape (`applied`, and U30's `withdrawn`).
MatchApplied _receipt(Map<String, dynamic> applied) => (
  recipes: (applied['recipes'] as num?)?.toInt() ?? 0,
  lines: (applied['lines'] as num?)?.toInt() ?? 0,
  failed: (applied['failed'] as num?)?.toInt() ?? 0,
  completed: (applied['completed'] as num?)?.toInt() ?? 0,
  completedRecipes: [
    if (applied['completed_recipes'] is List)
      for (final id in applied['completed_recipes'] as List) '$id',
  ],
  moved: (applied['moved'] as num?)?.toInt() ?? 0,
  decided: (applied['decided'] as num?)?.toInt() ?? 0,
  gone: (applied['gone'] as num?)?.toInt() ?? 0,
  failedLines: (applied['failed_lines'] as num?)?.toInt() ?? 0,
  unavailable: (applied['unavailable'] as num?)?.toInt() ?? 0,
);

MatchDecision? _decision(Object? json) => json is Map<String, dynamic>
    ? (
        fdcId: (json['fdc_id'] as num?)?.toInt() ?? 0,
        description: json['description'] as String? ?? '',
        item: json['item'] as String?,
        lines: (json['lines'] as num?)?.toInt() ?? 0,
        recipes: (json['recipes'] as num?)?.toInt() ?? 0,
      )
    : null;

class IngredientMatch {
  const IngredientMatch({
    required this.position,
    required this.raw,
    this.item,
    this.others = 0,
    this.othersLines = 0,
    this.candidatesQuery,
    this.candidatesNameIngredient,
    this.candidatesCachedAt,
    this.fdcId,
    this.description,
    this.dataType,
    this.confidence = 0,
    this.grams,
    this.gramSource,
    this.gramBasis,
    this.status = 'unmatched',
    this.hold,
    this.holdNote,
    this.heldOn,
    this.fatKept = false,
    this.eatenPart,
    this.wholeGrams,
    this.candidates = const [],
    this.choice = const [],
    this.lineAmount,
    this.portions = const [],
    this.kcalPer100g,
    this.carriedFrom,
    this.child,
    this.parts = const [],
    this.flag,
    this.decision,
    this.typed,
  });

  factory IngredientMatch.fromJson(Map<String, dynamic> json) {
    final match = json['match'];
    final candidates = <MatchCandidate>[
      if (json['candidates'] is List)
        for (final raw in json['candidates'] as List<dynamic>)
          MatchCandidate.fromJson(raw as Map<String, dynamic>),
    ];
    final choice = [
      for (final raw in _list(json['choice']))
        (
          words: raw['words'] as String? ?? '',
          match: raw['match'] is Map<String, dynamic>
              ? MatchCandidate.fromJson(raw['match'] as Map<String, dynamic>)
              : null,
        ),
    ];
    final lineAmount = json['line_amount'] as String?;
    final kcalPer100g = (json['kcal_per_100g'] as num?)?.toDouble();
    final portions = <FoodPortion>[
      if (json['portions'] is List)
        for (final raw in json['portions'] as List<dynamic>)
          FoodPortion.fromJson(raw as Map<String, dynamic>),
    ];
    if (match is! Map<String, dynamic>) {
      return IngredientMatch(
        position: (json['position']! as num).toInt(),
        raw: json['raw'] as String? ?? '',
        item: json['item'] as String?,
        others: (json['others'] as num?)?.toInt() ?? 0,
        othersLines: (json['others_lines'] as num?)?.toInt() ?? 0,
        candidatesQuery: json['candidates_query'] as String?,
        candidatesNameIngredient: json['candidates_name_ingredient'] as bool?,
        candidatesCachedAt: _timestamp(json['candidates_cached_at']),
        candidates: candidates,
        choice: choice,
        lineAmount: lineAmount,
        portions: portions,
        kcalPer100g: kcalPer100g,
        decision: _decision(json['decision']),
      );
    }
    return IngredientMatch(
      position: (json['position']! as num).toInt(),
      raw: json['raw'] as String? ?? '',
      item: json['item'] as String?,
      others: (json['others'] as num?)?.toInt() ?? 0,
      othersLines: (json['others_lines'] as num?)?.toInt() ?? 0,
      candidatesQuery: json['candidates_query'] as String?,
      candidatesNameIngredient: json['candidates_name_ingredient'] as bool?,
      candidatesCachedAt: _timestamp(json['candidates_cached_at']),
      fdcId: (match['fdc_id'] as num?)?.toInt(),
      description: match['description'] as String?,
      dataType: match['data_type'] as String?,
      confidence: (match['confidence'] as num?)?.toDouble() ?? 0,
      grams: (match['grams'] as num?)?.toDouble(),
      gramSource: match['gram_source'] as String?,
      gramBasis: match['gram_basis'] as String?,
      status: match['status'] as String? ?? 'unmatched',
      hold: match['hold'] as String?,
      holdNote: match['hold_note'] as String?,
      heldOn: (match['held_on'] as num?)?.toInt(),
      fatKept: match['fat_kept'] == true,
      eatenPart: (match['eaten_part'] as num?)?.toDouble(),
      wholeGrams: (match['whole_grams'] as num?)?.toDouble(),
      carriedFrom: match['carried_from'] as String?,
      child: match['child'] is Map<String, dynamic>
          ? RecipeRef.fromJson(match['child'] as Map<String, dynamic>)
          : null,
      parts: [for (final raw in _list(match['parts'])) MatchPart.fromJson(raw)],
      flag: match['flag'] as String?,
      candidates: candidates,
      choice: choice,
      lineAmount: lineAmount,
      portions: portions,
      kcalPer100g: kcalPer100g,
      decision: _decision(json['decision']),
      typed: match['typed'] is Map<String, dynamic>
          ? TypedFood.fromJson(match['typed'] as Map<String, dynamic>)
          : null,
    );
  }

  final int position;
  final String raw;

  /// The parsed ingredient item ("unsalted butter"), null when the line has
  /// none — what an apply-to-all offer names.
  final String? item;

  /// Other recipes holding an undecided line with this same ingredient item
  /// — the same kind of it ("unbleached" flour apart from plain, server
  /// matcher v116) — what an apply-to-all from this line would reach.
  final int others;

  /// The same undecided lines counted as LINES — two lines of one ingredient
  /// in one recipe are 1 recipe but 2 lines.
  final int othersLines;

  /// The words FDC is asked for this line's candidates, after the matcher's
  /// normalization and rewrites; null when the line has nothing searchable.
  final String? candidatesQuery;

  /// False when FDC's answer holds no record that names this ingredient at
  /// all — the candidate list is hopeless, not mis-ranked, so the sheet says
  /// so instead of offering its top record. Null when never searched.
  final bool? candidatesNameIngredient;

  /// When FDC was last asked for this line's candidates (the search cache
  /// never expires on its own); null when it never was.
  final DateTime? candidatesCachedAt;
  final int? fdcId;
  final String? description;

  /// `Foundation` | `SR Legacy` | [typedFoodDataType].
  final String? dataType;

  /// Whether the line stands on a food typed from its package (members see
  /// it too; [typed] is the admin's).
  bool get onTypedFood => dataType == typedFoodDataType;
  final double confidence;
  final double? grams;

  /// `weight` | `portion` | `density` | `piece` | `override` | `discarded` |
  /// `unmeasured` | `package` (a typed food's serving size).
  final String? gramSource;

  /// What the grams were computed against, for sanity-checking an estimate —
  /// e.g. `½ cup ≈ 118 mL`, `8¾ ounces`, `entered by hand`. Null when there
  /// is no amount.
  final String? gramBasis;

  /// `auto` | `confirmed` | `overridden` | `skipped` | `unmatched`.
  final String status;

  /// Why the engine holds an `auto` line out of the totals although its name
  /// confidence passes: `no_nutrients` | `discarded_medium` | `second_food`
  /// | `in_shell` | `unnamed_food` | `dried_for_fresh` | `cured_for_fresh` |
  /// `borderline` | `starter_discard` | `coating` | `partial_pour_away` |
  /// `ambiguous_medium`; null when nothing holds it.
  final String? hold;

  /// The hold in the server's words where the code alone does not say it:
  /// a `partial_pour_away`'s kept part ("1 cup defatted cooking liquid"),
  /// an `ambiguous_medium`'s sentence.
  final String? holdNote;

  /// v110 X3: the record a `food_gone` / `food_unavailable` hold waits on
  /// when it is NOT the row's own food (a pair's juice); null otherwise.
  final int? heldOn;

  /// v127 (M110): a held line the engine reads as `DiscardedMedium.fatKept`
  /// (the matches GET's `fat_kept`; absent → false, the liquid copy).
  final bool fatKept;

  /// The part of the line a person said is eaten, while the line's grams are
  /// that part of [wholeGrams] (docs/API.md, the match PUT's "The eaten part of
  /// a line"); else null.
  final double? eatenPart;

  /// What the whole line weighs. Null where the server takes no part of it: the
  /// app never works that out.
  final double? wholeGrams;

  /// The line's previous text when this is a person's decision an amount
  /// edit carried onto the line, not yet written for it: the totals still
  /// weigh the previous amount until the next compute. Null otherwise.
  final String? carriedFrom;
  final List<MatchCandidate> candidates;

  /// The foods the line names, in its order, each with the food it would count
  /// as, or null where only a search may find one. Empty on every line the
  /// server's rule does not let in (docs/API.md, the matches GET's `choice`).
  final List<({String words, MatchCandidate? match})> choice;

  /// The line's first unit amount as written ("4 stick"), null when none.
  final String? lineAmount;

  /// The picked record's cached USDA portions (empty when never fetched).
  final List<FoodPortion> portions;

  /// The picked record's calories per 100 g, from the cache (null when
  /// uncached): said where the line has no amount yet.
  final double? kcalPer100g;

  /// What a sub-recipe reference line is made from (v41), or null when the
  /// line is no reference (or stands on a food).
  final RecipeRef? child;

  /// A rendered row's two records (v41, R2): the cooked bacon, then the fat
  /// kept in the pan; v49 a zest-and-juice or half-drained can row's two;
  /// empty on every other row.
  final List<MatchPart> parts;

  /// The engine's flag on the row ("approximation (…)", "approximate
  /// (rendered and drained; …)"), or null.
  final String? flag;

  /// Run 095 U30: the ingredient's food decision while lines follow it
  /// (admin bodies only); null otherwise — no note in the Fix editor.
  final MatchDecision? decision;

  /// The typed food the line stands on, as it was typed: what the form
  /// edits (admin bodies only); null otherwise.
  final TypedFood? typed;
}

/// The JSON objects of [value] when it is a list, else none.
List<Map<String, dynamic>> _list(Object? value) => [
  if (value is List)
    for (final item in value)
      if (item is Map<String, dynamic>) item,
];

/// The child recipe of a reference line (v41, the matches GET's `child`;
/// the review queue carries a SLIM one: state, reason, name, slug, title,
/// share_text, default, why).
class RecipeRef {
  const RecipeRef({
    required this.state,
    this.reason,
    this.name,
    this.slug,
    this.title,
    this.section,
    this.hostTitle,
    this.shareText,
    this.isDefault = false,
    this.why,
    this.yieldText,
    this.share,
    this.yieldUnits = const [],
    this.grams,
    this.kcal,
    this.kcalPerServing,
    this.kind,
    this.parentKind,
    this.candidates = const [],
  });

  factory RecipeRef.fromJson(Map<String, dynamic> json) => RecipeRef(
    state: json['state'] as String? ?? '',
    reason: json['reason'] as String?,
    name: json['name'] as String?,
    slug: json['slug'] as String?,
    title: json['title'] as String?,
    section: json['section'] as String?,
    hostTitle: json['host_title'] as String?,
    shareText: json['share_text'] as String?,
    isDefault: json['default'] == true,
    why: json['why'] as String?,
    yieldText: json['yield_text'] as String?,
    share: (json['share'] as num?)?.toDouble(),
    yieldUnits: [
      for (final raw in _list(json['yield_units']))
        (
          unit: raw['unit'] as String? ?? '',
          perRecipe: (raw['per_recipe'] as num?)?.toDouble() ?? 1,
        ),
    ],
    grams: (json['grams'] as num?)?.toDouble(),
    kcal: (json['kcal'] as num?)?.toDouble(),
    kcalPerServing: (json['kcal_per_serving'] as num?)?.toDouble(),
    kind: json['kind'] as String?,
    parentKind: json['parent_kind'] as String?,
    candidates: [
      for (final raw in _list(json['candidates']))
        RecipeCandidate.fromJson(raw),
    ],
  );

  /// `routed` (counted from [slug]) | `held` | `not_routed`.
  final String state;

  /// held: `missing` | `generic` | `nested` | `marinade`; not_routed:
  /// `section` | `served_with` | `no_amount` | `no_share` |
  /// `no_ingredients` (v44) | `self` (v47: a section line naming its own
  /// host); routed: null.
  final String? reason;

  /// The line's reference as written ("double-crust pie dough").
  final String? name;

  /// The child's slug — a section's HOST's (v44).
  final String? slug;
  final String? title;

  /// A section child's title (v44; after a retitle, the OLD title), null
  /// for a library recipe.
  final String? section;

  /// The host's title when the section is ANOTHER recipe's (v44).
  final String? hostTitle;

  /// The selection key: the slug, plus the section for a section (two own
  /// sections share their host's slug).
  String? get key => section == null ? slug : '$slug\u0000$section';

  /// The share as a number only ("1", "⅔").
  final String? shareText;

  /// The engine's flagged default (the note's first title).
  final bool isDefault;

  /// The fix sheet's why line: `default` | `none`.
  final String? why;

  /// The child's servings text ("MAKES ENOUGH FOR ONE 9-INCH PIE").
  final String? yieldText;
  final double? share;

  /// The units the share field offers: `recipe`, and the MAKES measure.
  final List<({String unit, double perRecipe})> yieldUnits;
  final double? grams;
  final double? kcal;
  final double? kcalPerServing;

  /// The item's last word ("dough") and the parent's dish word (pie, tart,
  /// quiche, else recipe).
  final String? kind;
  final String? parentKind;
  final List<RecipeCandidate> candidates;
}

/// One recipe the fix sheet offers for a reference line (v41).
class RecipeCandidate {
  const RecipeCandidate({
    required this.group,
    required this.title,
    this.slug,
    this.note,
    this.yieldText,
    this.kcal,
    this.kcalPerServing,
    this.shareText,
    this.current = false,
    this.isDefault = false,
    this.pickable = false,
    this.hostTitle,
    this.section,
    this.state,
  });

  factory RecipeCandidate.fromJson(Map<String, dynamic> json) =>
      RecipeCandidate(
        group: json['group'] as String? ?? '',
        title: json['title'] as String? ?? '',
        slug: json['slug'] as String?,
        note: json['note'] as String?,
        yieldText: json['yield_text'] as String?,
        kcal: (json['kcal'] as num?)?.toDouble(),
        kcalPerServing: (json['kcal_per_serving'] as num?)?.toDouble(),
        shareText: json['share_text'] as String?,
        current: json['current'] == true,
        isDefault: json['default'] == true,
        pickable: json['pickable'] == true,
        hostTitle: json['host_title'] as String?,
        section: json['section'] as String?,
        state: json['state'] as String?,
      );

  /// `own_section` | `note_named` | `library` | `similar` | `other_section`.
  final String group;
  final String title;

  /// A section's HOST's slug (v44).
  final String? slug;
  final String? note;
  final String? yieldText;
  final double? kcal;
  final double? kcalPerServing;

  /// The share of this candidate the line counts when picked with no typed
  /// share (v103 U12) — what the server will store.
  final String? shareText;
  final bool current;
  final bool isDefault;
  final bool pickable;
  final String? hostTitle;

  /// A section's title (v44), null on a library recipe.
  final String? section;

  /// A section's state (v44): `ready` | `no_totals` | `no_ingredients` |
  /// `nested`; null on a library recipe.
  final String? state;

  /// The selection key: the slug, plus the section for a section (two own
  /// sections share their host's slug).
  String? get key => section == null ? slug : '$slug\u0000$section';
}

/// One record of a rendered row (v41, R2).
class MatchPart {
  const MatchPart({
    required this.fdcId,
    required this.grams,
    this.description,
    this.dataType,
    this.role,
  });

  factory MatchPart.fromJson(Map<String, dynamic> json) => MatchPart(
    fdcId: (json['fdc_id'] as num?)?.toInt() ?? 0,
    grams: (json['grams'] as num?)?.toDouble() ?? 0,
    description: json['description'] as String?,
    dataType: json['data_type'] as String?,
    role: json['role'] as String?,
  );

  final int fdcId;
  final double grams;
  final String? description;
  final String? dataType;

  /// `cooked` | `kept_fat` (the bacon); v49 `zest` | `juice`, `drained` |
  /// `undrained`.
  final String? role;
}

/// One USDA household portion of a line's record, and the grams the line's
/// own amount weighs on it when the portion names the line's unit.
class FoodPortion {
  const FoodPortion({
    required this.grams,
    this.amount,
    this.unit,
    this.description,
    this.fill,
  });

  factory FoodPortion.fromJson(Map<String, dynamic> json) => FoodPortion(
    grams: (json['grams'] as num?)?.toDouble() ?? 0,
    amount: (json['amount'] as num?)?.toDouble(),
    unit: json['unit'] as String?,
    description: json['description'] as String?,
    fill: (json['fill'] as num?)?.toDouble(),
  );

  /// The whole portion's weight.
  final double grams;
  final double? amount;
  final String? unit;
  final String? description;

  /// The line's amount on this portion (4 × stick 113 g = 452), or null when
  /// the portion is another unit — then it is for reference only.
  final double? fill;
}

/// A re-pick option on the review sheet.
class MatchCandidate {
  const MatchCandidate({
    required this.fdcId,
    required this.description,
    required this.dataType,
    required this.confidence,
    this.kcalPer100g,
  });

  factory MatchCandidate.fromJson(Map<String, dynamic> json) => MatchCandidate(
    fdcId: (json['fdc_id']! as num).toInt(),
    description: json['description'] as String? ?? '',
    dataType: json['data_type'] as String? ?? '',
    confidence: (json['confidence'] as num?)?.toDouble() ?? 0,
    kcalPer100g: (json['kcal_per_100g'] as num?)?.toDouble(),
  );

  final int fdcId;
  final String description;
  final String dataType;
  final double confidence;

  /// The food's calories per 100 g (docs/API.md, the matches GET's
  /// `kcal_per_100g`); null when the server knows none, and on a typed food.
  final double? kcalPer100g;

  /// A food typed from its package, offered again.
  bool get isTyped => dataType == typedFoodDataType;
}

/// Bulk-compute job progress.
class NutritionJob {
  const NutritionJob({
    required this.id,
    required this.status,
    required this.total,
    required this.done,
    required this.failed,
    this.log = const [],
  });

  factory NutritionJob.fromJson(Map<String, dynamic> json) => NutritionJob(
    id: (json['id']! as num).toInt(),
    status: json['status'] as String? ?? '',
    total: (json['total'] as num?)?.toInt() ?? 0,
    done: (json['done'] as num?)?.toInt() ?? 0,
    failed: (json['failed'] as num?)?.toInt() ?? 0,
    log: [
      if (json['log'] is List)
        for (final entry in json['log'] as List<dynamic>) '$entry',
    ],
  );

  final int id;

  /// `running` | `done` | `failed`.
  final String status;
  final int total;
  final int done;
  final int failed;
  final List<String> log;
}

/// Which recipes a bulk compute covers (`POST /api/v1/nutrition/bulk`).
enum BulkScope {
  missing('missing'),
  stale('stale'),
  all('all');

  const BulkScope(this.wireName);

  /// The value sent on the wire and echoed back on the 202.
  final String wireName;

  static BulkScope fromWire(Object? name) => values.firstWhere(
    (scope) => scope.wireName == name,
    orElse: () => throw RepositoryException(
      'The server returned an unknown bulk scope "$name".',
    ),
  );
}

/// How many recipes each [BulkScope] would select right now
/// (`GET /api/v1/nutrition/bulk/counts`).
class BulkCounts {
  const BulkCounts({
    required this.missing,
    required this.stale,
    required this.all,
  });

  /// Fails CLOSED: a missing or non-numeric count is an error, never 0 — a
  /// 0 here disables the compute button.
  factory BulkCounts.fromJson(Map<String, dynamic> json) => BulkCounts(
    missing: _count(json, BulkScope.missing),
    stale: _count(json, BulkScope.stale),
    all: _count(json, BulkScope.all),
  );

  static int _count(Map<String, dynamic> json, BulkScope scope) {
    final value = json[scope.wireName];
    if (value is! num) {
      throw RepositoryException(
        'The server returned no "${scope.wireName}" count.',
      );
    }
    return value.toInt();
  }

  final int missing;
  final int stale;
  final int all;

  int of(BulkScope scope) => switch (scope) {
    BulkScope.missing => missing,
    BulkScope.stale => stale,
    BulkScope.all => all,
  };
}

/// Access to the nutrition API.
class NutritionRepository {
  NutritionRepository(this._dio);

  final Dio _dio;

  /// The typed-food forms with something typed and not saved, one per line of
  /// a recipe. Here because nothing nearer lives long enough: the admin queue
  /// makes a cubit per line, and a sheet's goes with its page.
  final List<TypedDraft> typedDrafts = [];

  /// The computed label for a recipe (`status: none` before any compute);
  /// with [section], that section's own totals, per batch (v44).
  Future<RecipeNutrition> nutrition(String idOrSlug, {String? section}) {
    return apiGuard(() async {
      final response = await _dio.get<dynamic>(
        '/api/v1/recipes/${_seg(idOrSlug)}/nutrition${_section(section)}',
      );
      return RecipeNutrition.fromJson(_asMap(response.data));
    }, notFoundMessage: 'Recipe not found.');
  }

  /// Starts a background match+compute for a recipe (admin) and returns the
  /// job id to poll via [job]. Returns immediately — the label lands via
  /// [nutrition] once the job finishes. Single-flight per recipe server-side.
  Future<int> startCompute(String idOrSlug) {
    return apiGuard(() async {
      final data = _asMap(
        (await _dio.post<dynamic>(
          '/api/v1/recipes/${_seg(idOrSlug)}/nutrition/compute',
        )).data,
      );
      return (data['job_id']! as num).toInt();
    }, notFoundMessage: 'Recipe not found.');
  }

  /// Changes the per-serving divisor (instant, no FDC calls).
  Future<RecipeNutrition> setServingBasis(String idOrSlug, int basis) {
    return apiGuard(() async {
      final response = await _dio.put<dynamic>(
        '/api/v1/recipes/${_seg(idOrSlug)}/nutrition',
        data: {'serving_basis': basis},
      );
      return RecipeNutrition.fromJson(_asMap(response.data));
    }, notFoundMessage: 'Recipe not found.');
  }

  /// Per-line match transparency for the review sheet; with [section],
  /// that section's own lines (v44).
  Future<List<IngredientMatch>> matches(String idOrSlug, {String? section}) {
    return apiGuard(() async {
      final response = await _dio.get<dynamic>(
        '/api/v1/recipes/${_seg(idOrSlug)}/nutrition/matches'
        '${_section(section)}',
      );
      final data = _asMap(response.data);
      return [
        if (data['items'] is List)
          for (final item in data['items'] as List<dynamic>)
            IngredientMatch.fromJson(item as Map<String, dynamic>),
      ];
    }, notFoundMessage: 'Recipe not found.');
  }

  /// Ranked USDA foods for an admin-typed term (admin, full scope) — the
  /// manual escape hatch for when none of a line's cached candidates fit,
  /// because the matcher searched the wrong words. Feed the chosen
  /// [MatchCandidate.fdcId] back through [overrideMatch].
  /// Searches FDC for [query] through the server's search cache; [fresh]
  /// bypasses the cache and replaces its row (one FDC request).
  /// Run 095 U19 + U20: with [line] — a recipe's (or its [section]'s) line
  /// at [position] — the LINE's own search is sent instead (its cache key,
  /// ranked as the line) and [query] is not: the "Search live" under a
  /// line's candidates.
  Future<FoodSearch> searchFoods(
    String query, {
    bool fresh = false,
    ({String recipe, int position, String? section})? line,
  }) {
    return apiGuard(() async {
      final response = await _dio.get<dynamic>(
        '/api/v1/nutrition/search',
        queryParameters: {
          if (line == null)
            'q': query
          else ...{
            'recipe': line.recipe,
            'position': '${line.position}',
            if (line.section != null) 'section': line.section,
          },
          if (fresh) 'fresh': 'true',
        },
      );
      final data = _asMap(response.data);
      return (
        items: [
          if (data['items'] is List)
            for (final item in data['items'] as List<dynamic>)
              MatchCandidate.fromJson(item as Map<String, dynamic>),
        ],
        query: data['query'] as String? ?? query,
        cached: data['cached'] == true,
        cachedAt: _timestamp(data['cached_at']),
        usdaError: switch (data['usda_error']) {
          {'message': final String message} => message,
          _ => null,
        },
      );
    });
  }

  /// Overrides one line (re-pick / set grams / confirm / skip) and returns
  /// the refreshed match list — plus, when [applyToAll] was asked for, what
  /// the apply reached. [raw] is the line's text as shown: a save since
  /// then that moved it fails with code `line_moved` (nothing written).
  /// [section] decides a line OF that section; [childSection] picks a
  /// section of [child] (v44). [eatenPart]: the part that is eaten, 1 for the
  /// whole line; the server takes nothing else beside it.
  Future<MatchOverrideResult> overrideMatch(
    String idOrSlug,
    int position, {
    String? raw,
    int? fdcId,
    double? grams,
    bool? confirmed,
    bool? skipped,
    bool? applyToAll,
    String? child,
    String? childSection,
    double? share,
    double? eatenPart,
    String? section,
  }) {
    return apiGuard(() async {
      final response = await _dio.put<dynamic>(
        '/api/v1/recipes/${_seg(idOrSlug)}/nutrition/matches/$position'
        '${_section(section)}',
        data: {
          if (raw != null) 'raw': raw,
          if (fdcId != null) 'fdc_id': fdcId,
          if (grams != null) 'grams': grams,
          if (confirmed != null) 'confirmed': confirmed,
          if (skipped != null) 'skipped': skipped,
          if (child != null) 'child': child,
          if (childSection != null) 'section': childSection,
          if (share != null) 'share': share,
          if (eatenPart != null) 'eaten_part': eatenPart,
          if (applyToAll != null) 'apply_to_all': applyToAll,
        },
      );
      final data = _asMap(response.data);
      final applied = data['applied'];
      return (
        matches: _items(data),
        applied: applied is Map<String, dynamic> ? _receipt(applied) : null,
      );
    }, notFoundMessage: 'Recipe not found.');
  }

  /// Saves [food] as typed from its package: new, it is stored and picked for
  /// the line; with an id, that food — the one the line stands on — is
  /// changed on every line that uses it, and nothing is picked. The refreshed
  /// rows, never a receipt. Refused with code `typed_food` or
  /// `typed_food_name_taken`; [raw] is guarded as every override is, and an
  /// edit by its [TypedFood.was] too, both with `line_moved`. Waits as
  /// long as [withdrawDecision] does, for the same reason: an edit computes
  /// every label it moves before it answers.
  Future<List<IngredientMatch>> saveTypedFood(
    String idOrSlug,
    int position, {
    required String raw,
    required TypedFood food,
    String? section,
  }) {
    return apiGuard(() async {
      final response = await _dio.put<dynamic>(
        '/api/v1/recipes/${_seg(idOrSlug)}/nutrition/matches/$position'
        '${_section(section)}',
        data: {'raw': raw, 'typed_food': food.toJson()},
        options: Options(receiveTimeout: const Duration(minutes: 5)),
      );
      return _items(_asMap(response.data));
    }, notFoundMessage: 'Recipe not found.');
  }

  /// What line [position] would count on a food typed with the serving size
  /// [serving] (nothing is written, USDA is not asked). Null when the server
  /// promises nothing: `silent`, or a state this app does not know.
  Future<ServingPreview?> servingPreview(
    String idOrSlug,
    int position, {
    required String raw,
    required String serving,
    String? section,
  }) {
    return apiGuard(() async {
      final response = await _dio.get<dynamic>(
        '/api/v1/nutrition/search',
        queryParameters: {
          'recipe': idOrSlug,
          'position': '$position',
          if (section != null) 'section': section,
          'raw': raw,
          'serving': serving,
        },
      );
      final data = _asMap(response.data);
      final state = ServingState.values
          .where((state) => state.wireName == data['state'])
          .firstOrNull;
      if (state == null) {
        return null;
      }
      // A state without its parts throws here: no half sentence is said.
      final weighed =
          state == ServingState.counts || state == ServingState.weight;
      final amount = weighed || state == ServingState.unreadable;
      return (
        state: state,
        grams: weighed ? (data['grams']! as num).toDouble() : 0.0,
        lineAmount: amount ? data['line_amount']! as String : '',
        servings: state == ServingState.counts
            ? data['servings']! as String
            : '',
        one: data['one'] == true,
        mlAsGrams: data['ml_as_grams'] == true,
      );
    }, notFoundMessage: 'Recipe not found.');
  }

  /// Run 095 U30: stops using the food decision of line [position]'s
  /// ingredient for every line that follows it (`{raw, withdraw: true}`;
  /// the server reads the ingredient from the line). The refreshed rows and
  /// the receipt (`withdrawn`, the apply's shape). [raw] is guarded as
  /// every override is (`line_moved`). The request waits five minutes, not
  /// the client's 20 s: the server recomputes the recipe of every line that
  /// follows the decision before it answers (the owner gate, measured on
  /// the library's copy at background priority: 17.2 s for onion's 252
  /// recipes, 26.4 s for butter's 471 — past 20 s the app said the server
  /// took too long while the server finished).
  Future<({List<IngredientMatch> matches, MatchApplied withdrawn})>
  withdrawDecision(
    String idOrSlug,
    int position, {
    required String raw,
    String? section,
  }) {
    return apiGuard(() async {
      final response = await _dio.put<dynamic>(
        '/api/v1/recipes/${_seg(idOrSlug)}/nutrition/matches/$position'
        '${_section(section)}',
        data: {'raw': raw, 'withdraw': true},
        options: Options(receiveTimeout: const Duration(minutes: 5)),
      );
      final data = _asMap(response.data);
      final withdrawn = data['withdrawn'];
      return (
        matches: _items(data),
        withdrawn: _receipt(
          withdrawn is Map<String, dynamic> ? withdrawn : const {},
        ),
      );
    }, notFoundMessage: 'Recipe not found.');
  }

  static List<IngredientMatch> _items(Map<String, dynamic> data) => [
    if (data['items'] is List)
      for (final item in data['items'] as List<dynamic>)
        IngredientMatch.fromJson(item as Map<String, dynamic>),
  ];

  /// The FDC key state (never the key itself).
  Future<({bool configured, String? masked})> fdcKeyStatus() {
    return apiGuard(() async {
      final data = _asMap(
        (await _dio.get<dynamic>('/api/v1/settings/fdc_key')).data,
      );
      return (
        configured: data['configured'] == true,
        masked: data['masked'] as String?,
      );
    });
  }

  /// Stores/replaces the FDC key (empty clears).
  Future<({bool configured, String? masked})> setFdcKey(String key) {
    return apiGuard(() async {
      final data = _asMap(
        (await _dio.put<dynamic>(
          '/api/v1/settings/fdc_key',
          data: {'api_key': key},
        )).data,
      );
      return (
        configured: data['configured'] == true,
        masked: data['masked'] as String?,
      );
    });
  }

  /// How many recipes each bulk scope would select right now — the preview
  /// the Settings → Nutrition scope control shows before the click.
  Future<BulkCounts> bulkCounts() {
    return apiGuard(() async {
      final response = await _dio.get<dynamic>('/api/v1/nutrition/bulk/counts');
      return BulkCounts.fromJson(_asMap(response.data));
    });
  }

  /// Starts a bulk compute over [scope]; returns the job id to poll via
  /// [job] plus the echoed scope and the number of recipes it selected
  /// (0 means there was nothing to do — the job is already finished).
  Future<({int jobId, BulkScope scope, int total})> startBulk(BulkScope scope) {
    return apiGuard(() async {
      final data = _asMap(
        (await _dio.post<dynamic>(
          '/api/v1/nutrition/bulk',
          data: {'scope': scope.wireName},
        )).data,
      );
      return (
        jobId: (data['job_id']! as num).toInt(),
        scope: BulkScope.fromWire(data['scope']),
        total: (data['total']! as num).toInt(),
      );
    });
  }

  /// Bulk-job progress.
  Future<NutritionJob> job(int id) {
    return apiGuard(() async {
      final response = await _dio.get<dynamic>('/api/v1/nutrition/jobs/$id');
      return NutritionJob.fromJson(_asMap(response.data));
    });
  }

  static String _seg(String idOrSlug) => Uri.encodeComponent(idOrSlug);

  /// The `?section=` of a section's own reads and writes (v44), else none.
  static String _section(String? section) =>
      section == null ? '' : '?section=${_seg(section)}';

  Map<String, dynamic> _asMap(dynamic data) {
    if (data is! Map<String, dynamic>) {
      throw const RepositoryException(
        'The server returned an unexpected response. Please try again.',
      );
    }
    return data;
  }
}
