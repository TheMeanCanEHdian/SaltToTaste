import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:forui/forui.dart';

import 'package:salt_shared/salt_shared.dart'
    show
        HoldDecision,
        MatchBucket,
        belowConfidenceGate,
        eatenGrams,
        eatenParts,
        foodGoneHold,
        holdActionsOf,
        matchBucketFor,
        mediumHolds,
        noRecordHolds,
        sameGrams,
        shareText,
        typedFoodDataType,
        vulgarFractionChars;

import 'package:salt_app/core/api/nutrition_repository.dart';
import 'package:salt_app/core/api/recipe_repository.dart'
    show RepositoryException;
import 'package:salt_app/core/theme/salt_theme.dart';
import 'package:salt_app/core/util/relative_age.dart';
import 'package:salt_app/features/nutrition/apply_to_all_strip.dart'
    show DecisionNote;
import 'package:salt_app/features/nutrition/nutrition_cubit.dart';
import 'package:salt_app/features/nutrition/typed_food_form.dart';
import 'package:salt_app/features/settings/nutrition_tab.dart' show thousands;

export 'package:salt_shared/salt_shared.dart' show MatchBucket;

/// The combined "change the match & set the amount" panel and the small pieces
/// it is built from ([WhyLine], [CurrentMatch], [CandidateRow], [SearchRow],
/// [UnitToggle]) plus the bucketing helpers.
///
/// Extracted from the per-recipe review sheet so the cross-recipe admin
/// nutrition-match queue can reuse exactly the same fix UX. Both surfaces drive
/// the same [NutritionCubit.override], so a fix looks and behaves identically
/// whether you reach it from one recipe's sheet or the whole-library queue.

/// Buckets an app-model match row via the ONE shared rule (salt_shared's
/// [matchBucketFor]) — the server's queue SQL mirrors the same rule, so the
/// two admin surfaces can never disagree about what still needs attention
/// (review B7).
MatchBucket matchBucketOf(IngredientMatch m) => matchBucketFor(
  status: m.status,
  fdcId: m.fdcId,
  grams: m.grams,
  confidence: m.confidence,
  hold: m.hold,
  gramSource: m.gramSource,
);

/// A row the engine counts at 0 g on a food it named BELOW the gate — an
/// amount-less line or a discarded medium (ruling 9, 2026-09-28): it adds
/// nothing, and the weak food is often a wrong guess ("Gel food dye" on
/// "Fast foods, coleslaw"), so the row reads [zeroLabel] with the food
/// hidden, and its fix asks for a food AND an amount. At 0.5 and above the
/// food stays. A SKIPPED zero row keeps it: skipping is no food choice, so
/// the weak guess stays hidden; a person's confirm or pick shows its food.
bool countsAsZeroGuess({
  required String status,
  required int? fdcId,
  required double? grams,
  required double confidence,
  String? gramSource,
  String? hold,
}) =>
    (status == 'auto' || status == 'skipped') &&
    fdcId != null &&
    grams == 0 &&
    (gramSource == 'discarded' || gramSource == 'unmeasured') &&
    hold != 'unnamed_food' &&
    belowConfidenceGate(confidence);

/// [countsAsZeroGuess] for an app-model match row.
bool zeroGuessOf(IngredientMatch m) => countsAsZeroGuess(
  status: m.status,
  fdcId: m.fdcId,
  grams: m.grams,
  confidence: m.confidence,
  gramSource: m.gramSource,
  hold: m.hold,
);

/// What a [countsAsZeroGuess] row reads in place of its food. An
/// 'unmeasured' zero WITH a written amount (sprigs, a sub-recipe line) has
/// an amount the engine does not measure — not an amount-less line.
String zeroLabel(IngredientMatch m) => m.gramSource == 'discarded'
    ? 'Counts as zero (discarded in cooking)'
    : m.lineAmount == null
    ? 'Counts as zero (no amount)'
    : 'Counts as zero (not measured)';

/// Why a [countsAsZeroGuess] row adds nothing, after its [zeroLabel].
String zeroReason(IngredientMatch m) => m.gramSource == 'discarded'
    ? ': the recipe discards it in cooking, so it adds nothing to the label.'
    : m.lineAmount == null
    ? ': the line gives no amount, so it adds nothing to the label.'
    : ': ${m.lineAmount} — not measured, counts as 0 g.';

/// Whether the review sheet and the queue OFFER [decision] on [m]'s line —
/// salt_shared's ONE action table per hold family (`holdActions`, RULE A
/// v28; Run 058 O7/S13: the sheet offered Confirm and Confirm as-is on a
/// `food_gone` row the server then refused). Every button below reads it,
/// as the server's PUT gate and the queue's `finishes` SQL do.
///
/// [section]: [m] is a SECTION's own line (a section cubit) — its routed row
/// offers no `recipe` there (v103 U11: the PUT refuses every `child`).
bool offers(IngredientMatch m, HoldDecision decision, {bool section = false}) =>
    offeredOn(m, section: section).contains(decision);

/// The decisions offered on [m]'s line: its hold's table row — a routed
/// reference row's is [routedActions] (v41: confirm, another recipe, skip)
/// — and on a reference line the engine does not route, a skip alone (A3
/// a: the PUT refuses a food or a recipe on it).
Set<HoldDecision> offeredOn(IngredientMatch m, {bool section = false}) =>
    switch (m.child?.state) {
      'not_routed' => const {HoldDecision.skip},
      final state => holdActionsOf(
        m.hold,
        routed: state == 'routed',
        section: section,
      ).offers,
    };

/// Whether nothing on a line held [hold] can count its food — a food USDA
/// no longer serves or will not serve now (`food_gone`,
/// `food_unavailable`): the table's no-record family (`noRecordHolds`),
/// never a reference line's recipe hold, which takes no food at all (v41).
bool noRecordHold(String? hold) => noRecordHolds.contains(hold);

/// A line held as a poured-away medium or as shellfish bought in the shell
/// (ruling 5): its card leads with "Skip, poured away" / "Enter edible
/// grams", never a plain confirm of the whole weight. Keyed on the hold
/// whatever the status: a person's decision on a held line keeps the hold
/// (matcher v16), and the line is still poured away or in the shell.
/// The medium holds are salt_shared's `mediumHolds`, read from the ONE
/// action table (v29, Run 059 S8: the app's own copy is deleted).
bool isHeldLine(IngredientMatch m) =>
    mediumHolds.contains(m.hold) || m.hold == 'in_shell';

/// Which decisions finish a held medium line, by hold kind (RULE A; Run 056
/// Sonnet critic 3 / Opus critic 3: every hold read "Skip, poured away" and
/// the queue "Any decision finishes it", but a pick keeps an eaten-in-part
/// hold): Skip and a typed positive amount always finish it; Confirm —
/// offered when the line writes an eaten part, [eatenPart] its grams —
/// counts only that part; a pick of another food finishes a wholly
/// discarded medium (0 g, poured away) or a line whose eaten part is known,
/// and KEEPS any other hold whose table row a pick does not finish
/// (salt_shared `holdActions`, which the server's derivation reads too;
/// v28 deleted the app's and the server's own lists). An ambiguous oil asks its
/// own question first.
String heldFinishes(String hold, {double? eatenPart, bool second = false}) {
  final actions = holdActionsOf(hold);
  // A food with no record (`food_gone`, `food_unavailable`; RULE A): the
  // table finishes it by a pick or a skip only.
  if (!actions.finishes.contains(HoldDecision.confirm) &&
      !actions.finishes.contains(HoldDecision.typed)) {
    // v110 X3: [second] — the hold waits on the line's SECOND food (the
    // row's `held_on`), not the food shown.
    return 'Pick another food, or skip the line — a confirm or typed grams '
        'cannot count ${second ? "this line's second food, which" : 'a food'} '
        'USDA ${hold == foodGoneHold ? 'no longer serves' : 'cannot serve now'}';
  }
  final ambiguous = hold == 'ambiguous_medium';
  // A pick keeps the hold unless the table says it finishes it, or the
  // engine knows the eaten part (then the pick counts that part).
  final keeps =
      !actions.finishes.contains(HoldDecision.pick) && eatenPart == null;
  return '${ambiguous ? 'Two lines could be the frying medium — which? ' : ''}'
      '${eatenPart == null ? '' : 'Confirm counts only the eaten part (${fmtAmount(eatenPart)} g), '}'
      '${ambiguous ? 'Skip if this line is the frying oil (poured away)' : 'Skip if it is poured away'}'
      ', or enter the grams that are eaten'
      '${keeps ? '; picking another food keeps it held' : '; picking another food also finishes it'}';
}

/// The eaten part a held medium's Confirm counts ([hasEatenPlusPart]), or
/// null.
double? eatenPartOf(IngredientMatch m) => hasEatenPlusPart(m) ? m.grams : null;

/// Whether a held medium carries an eaten part: its engine grams are only
/// what is eaten ("… only \"plus 1 teaspoon table salt\" counted" — every
/// such row of snapshot 11 is a "plus" part), so a confirm counts that.
/// Never an in-shell line.
bool hasEatenPlusPart(IngredientMatch m) =>
    mediumHolds.contains(m.hold) &&
    m.gramSource == 'discarded' &&
    (m.grams ?? 0) > 0;

/// Whether the fix panel leads with the amount (C): a No grams line on a
/// plausible food, confirmed WITH its amount in one step. (A Check line with
/// no grams keeps the candidates first — its food is probably wrong — and
/// gets a plain Confirm whose server-side conversion needs no amount.) Not
/// a held line: a pick alone keeps a dredge's, a starter's or a braise's
/// hold with no grams (v23), and leading with the line's amount would
/// count the whole medium — it takes the held line's ways out instead.
bool confirmsWithAmount(IngredientMatch m) =>
    m.fdcId != null &&
    !isHeldLine(m) &&
    offers(m, HoldDecision.confirm) &&
    offers(m, HoldDecision.typed) &&
    matchBucketOf(m) == MatchBucket.noAmount;

/// Whether a line gets the plain "Confirm" (C · Check, no grams): an engine
/// pick below the gate stored without its food's detail, which the confirm
/// fetches to convert the line's own amount. Not a held line (ruling 5).
bool confirmsWithoutAmount(IngredientMatch m) =>
    m.fdcId != null &&
    m.grams == null &&
    !isHeldLine(m) &&
    offers(m, HoldDecision.confirm) &&
    matchBucketOf(m) == MatchBucket.check;

const Map<String, double> unitToGrams = {'g': 1, 'oz': 28.3495, 'lb': 453.592};

String fmtAmount(double v) =>
    v < 10 ? v.toStringAsFixed(1) : v.round().toString();

/// Calories with a thousands comma ("3,057").
String kcalText(double v) => thousands(v.round());

/// A food's calories per 100 g, on its row and beside a match with no amount.
String _kcalPer100gText(double kcal) => '${kcal.round()} kcal per 100 g';

/// A reference row's share (v41, the copy sheet): "{n} recipe" when the line
/// counts in recipes, else "{share} of {title} ({line amount} of {yield
/// amount})"; null when no share is read.
String? shareLabel(IngredientMatch m) {
  final c = m.child;
  final n = c?.shareText;
  if (c == null || n == null) {
    return null;
  }
  final amount = m.lineAmount;
  final yieldText = c.yieldText;
  if (amount == null ||
      amount.endsWith('recipe') ||
      c.title == null ||
      yieldText == null) {
    return '$n recipe';
  }
  final made = yieldText.toLowerCase().replaceFirst(RegExp('^makes '), '');
  return '$n of ${c.title} ($amount of $made)';
}

String gramSourceLabel(String? source) => switch (source) {
  'weight' => 'from the weight you gave',
  'portion' => 'USDA household portion',
  'density' => 'volume estimate',
  'piece' => 'typical size',
  'package' => 'package serving size',
  'override' => 'set by hand',
  'discarded' => 'discarded in cooking',
  'unmeasured' => 'no amount on the line',
  _ => 'no amount',
};

Widget sourceChip(String? dataType) {
  if (dataType == null || dataType.isEmpty) {
    return const SizedBox.shrink();
  }
  // A row counted from a child recipe (v41) or from a food a person typed: no
  // USDA record, the brand tint.
  if (dataType == 'Recipe' || dataType == typedFoodDataType) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
      decoration: BoxDecoration(
        color: SaltColors.chip,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        dataType,
        style: const TextStyle(
          fontSize: 11,
          color: SaltColors.chipInk,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
  final foundation = dataType == 'Foundation';
  return Tooltip(
    message: foundation
        ? "Foundation — USDA's newest lab-analyzed data (preferred)."
        : "SR Legacy — USDA's classic reference tables (frozen 2019).",
    child: Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
      decoration: BoxDecoration(
        border: Border.all(color: SaltColors.hairline),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        dataType,
        style: const TextStyle(
          fontSize: 11,
          color: SaltColors.muted,
          fontWeight: FontWeight.w600,
        ),
      ),
    ),
  );
}

/// The plain-language reason the engine holds a line (the matches body's
/// `hold`), or null for none. A code this app does not know yet (a newer
/// server's hold) reads verbatim, so no hold ever renders blank. [note] is
/// the server's `hold_note` (a partial pour-away's kept part, a divided
/// line's part eaten outside the dredge or braise, and the sentence an
/// ambiguous oil shares).
String? holdReason(
  String? hold, {
  String? note,
  bool second = false,
  bool fatKept = false,
}) => switch (hold) {
  'no_nutrients' => 'USDA publishes no calories or macros for this food',
  // v127 (M110): a meat cooked in the pot and discarded (`fat_kept`).
  'discarded_medium' when fatKept =>
    'Cooked in the pot, then discarded — the fat and juices it leaves behind '
        'are eaten, and how much is not written',
  // A reference marinade, poured away (v41, A5 a): the medium's words.
  'discarded_medium' || 'discarded_recipe' =>
    'Looks like a cooking medium the recipe discards (frying oil, a brine, '
        'a soak, cheese-making milk, drained cooking water)',
  'starter_discard' =>
    'A starter feeding: the method keeps a little starter and discards the '
        'rest each time, so how much of this line is eaten is not written',
  'coating' =>
    'Part of a coating whose excess is discarded: some of the coat is shaken '
        'off or left in the dish, and how much the food keeps is not written'
        '${note == null ? '' : ' ($note)'}',
  'partial_pour_away' =>
    'Only part of the strained cooking liquid is kept'
        '${note == null ? '' : ' ($note)'}; the rest is poured away',
  'ambiguous_medium' =>
    'A frying, discard or pour-off step could be about this oil or another '
        'oil line, and the recipe does not say which'
        '${note == null ? '' : ' ($note)'}',
  'in_shell' =>
    'Bought in the shell — USDA has no edible share for this record',
  'second_food' =>
    'This line also calls for a second ingredient the match does not cover',
  'unnamed_food' =>
    'The line does not say which food this is (like "2 tablespoons '
        'juice")',
  'dried_for_fresh' =>
    'The line asks for a fresh herb, but this is a dried or ground spice',
  'cured_for_fresh' =>
    'This is a preserved record for a fresh ingredient: the line asks for '
        'fresh meat, the match is cured',
  'borderline' => 'The match score is borderline; please confirm the food',
  // v110 X3: [second] — held on the line's second food (`held_on`).
  'food_gone' =>
    'USDA no longer serves ${second ? "this line's second food" : 'this food'}'
        ' — pick again',
  'food_unavailable' =>
    'USDA kept failing to send '
        '${second ? "this line's second food" : 'this food'} (several syncs '
        'in a row) — pick again, or skip the line',
  // A reference line no recipe counts (v41): the sheet's own clauses — the
  // generic one for choose_recipe (its reason is the child's, not the
  // hold's), the nested one verbatim; the WhyLine words both whole
  // ([chooseRecipeWhy]).
  'choose_recipe' =>
    'Made from another recipe: the line names no single recipe',
  'nested_recipe' =>
    'Made from a recipe that is itself made from another recipe: only one '
        'level is read',
  null || '' => null,
  final other => 'Held by the engine: ${other.replaceAll('_', ' ')}',
};

/// The plain-language reason a line is where it is.
class WhyLine extends StatelessWidget {
  const WhyLine({
    super.key,
    required this.match,
    required this.bucket,
    this.recipeTitle,
  });

  final IngredientMatch match;
  final MatchBucket bucket;

  /// The recipe the line belongs to, when the host knows it: an own
  /// section's retitle note names it ([retitledNote]).
  final String? recipeTitle;

  @override
  Widget build(BuildContext context) {
    // Whatever the bucket: a pick alone on a held line keeps the hold with
    // no grams (No grams), and a person's decision can carry one too — the
    // reason always shows (Run 054 S5/O6).
    final held = holdReason(
      match.hold,
      note: match.holdNote,
      second: match.heldOn != null,
      fatKept: match.fatKept,
    );
    final (text, color) = switch (bucket) {
      // Ruling 5: a held medium or shell line says which way out it takes.
      MatchBucket.check ||
      MatchBucket.noAmount when held != null && match.hold == 'in_shell' => (
        '$held — held out of the totals: enter the edible grams (the shells '
            'are not eaten), or skip it',
        SaltColors.warnInk,
      ),
      MatchBucket.check ||
      MatchBucket.noAmount when held != null && isHeldLine(match) => (
        match.fatKept
            ? '$held. $fatKeptFinishes'
            : '$held — held out of the totals. '
                  '${heldFinishes(match.hold!, eatenPart: eatenPartOf(match))}',
        SaltColors.warnInk,
      ),
      // A person's food with no record (`food_gone`, `food_unavailable`):
      // how it finishes, from the action table.
      MatchBucket.check when held != null && noRecordHold(match.hold) => (
        '$held — held out of the totals. '
            '${heldFinishes(match.hold!, second: match.heldOn != null)}',
        SaltColors.warnInk,
      ),
      // A held line passes on its name: the reason is the engine's, not the
      // score's.
      MatchBucket.check when held != null => (
        '$held — held out of the totals until you confirm it',
        SaltColors.warnInk,
      ),
      // Below the holds, whose reasons are their own.
      MatchBucket.check when match.choice.isNotEmpty => (
        match.grams == null
            ? 'This line offers a choice, and no amount found — not counted'
            : 'This line offers a choice — held out of the totals until a '
                  'food is picked',
        SaltColors.warnInk,
      ),
      // A weak match counts only when it has an amount; without one it is a
      // wrong food AND an unfilled amount, and it contributes nothing.
      MatchBucket.check => (
        'Match looks off — ${(match.confidence * 100).round()}% name '
            'confidence, '
            '${match.grams == null ? 'and no amount found — not counted' : 'held out of the totals until you confirm it'}',
        SaltColors.warnInk,
      ),
      MatchBucket.noAmount => (
        'Matched, but no amount found — not counted yet'
            '${held == null ? '' : '. $held'}',
        SaltColors.infoInk,
      ),
      MatchBucket.noMatch => (
        'No USDA match found — not counted',
        SaltColors.errInk,
      ),
      // A reference line no recipe counts yet (v41, the copy sheet).
      MatchBucket.chooseRecipe => (
        retitledNote(match.child, recipeTitle) ??
            chooseRecipeWhy(match.child?.reason, match.child?.name ?? ''),
        SaltColors.warnInk,
      ),
      // A reference the yield gives no share of: counted as 0 g (R3).
      MatchBucket.counted
          when match.child?.state == 'not_routed' &&
              match.child?.reason == 'no_share' =>
        (
          'Made from ${match.child?.title ?? match.child?.name}, but there '
              'is no share the yield can read — not counted',
          SaltColors.muted,
        ),
      // A divided line's hold a pick resolved says so ("eaten part counted
      // after your pick", the server's hold_note with no hold; Run 054 H5a).
      MatchBucket.counted => (held ?? match.holdNote ?? '', SaltColors.muted),
      // No hold: a skip stores none (the server's derivedFor, RULE A) — the
      // v24 '. $held' suffix here was dead (Run 055 S14/O10).
      MatchBucket.skipped => ('Excluded from the totals', SaltColors.muted),
    };
    // A decision an amount edit carried: what it counts was weighed on
    // the line's previous text until the next compute writes it (a skip
    // weighs nothing).
    final carried = bucket == MatchBucket.skipped
        ? null
        : carriedNote(match.carriedFrom);
    if (text.isEmpty && carried == null) {
      return const SizedBox.shrink();
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: 2),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (text.isNotEmpty)
            Text(
              text,
              style: TextStyle(
                fontSize: 12,
                color: color,
                fontWeight: FontWeight.w600,
              ),
            ),
          if (carried != null)
            Text(
              carried,
              style: const TextStyle(
                fontSize: 12,
                color: SaltColors.infoInk,
                fontWeight: FontWeight.w600,
              ),
            ),
        ],
      ),
    );
  }
}

/// Why a reference line is held for a recipe (v41, the copy sheet), by the
/// child's `reason`: no library recipe has its title, it names no single
/// recipe, or its child is itself made from another recipe.
String chooseRecipeWhy(String? reason, String item) => reason == 'nested'
    ? 'Made from a recipe that is itself made from another recipe: only one '
          'level is read — held out of the totals. Pick another recipe, or '
          'skip the line'
    : reason == 'generic'
    ? 'Made from another recipe: the line names no single recipe ("$item") '
          '— held out of the totals. Pick the recipe it means, or skip the '
          'line'
    : 'Made from another recipe: no library recipe is titled "$item" — held '
          'out of the totals. Pick the recipe it means, or skip the line';

/// The held-missing note of a section pick whose section was retitled or
/// removed since (v44, S15 (a)): the OLD title, and its host — another
/// host's title, else [recipeTitle] (an own section's child names no
/// host). Null for any other child, or with no host to name.
String? retitledNote(RecipeRef? child, String? recipeTitle) {
  final host = child?.hostTitle ?? recipeTitle;
  return child != null &&
          child.reason == 'missing' &&
          child.section != null &&
          host != null
      ? 'Made from another recipe: ${child.title ?? child.section} is no '
            'longer a section of $host — choose again'
      : null;
}

/// A carried decision's label: its grams in the totals come from the line's
/// previous amount ([IngredientMatch.carriedFrom]) until a recompute
/// re-weighs it; null when the row was not carried.
String? carriedNote(String? carriedFrom) => carriedFrom == null
    ? null
    : 'Decided on the line\'s previous amount ("$carriedFrom") — its grams '
          'in the totals come from that amount; recompute to re-weigh';

/// A held line's skip, as ruling 5 words it for a held medium AND an
/// in-shell row alike.
const String heldSkipLabel = 'Skip, poured away';

/// v127 (M110): what a `fatKept` held line's card says to do ([WhyLine]).
const String fatKeptFinishes =
    'Held out of the totals: skip it to count none of it, or enter the grams '
    'that are eaten; picking another food also finishes it';

/// v127 (M110): a `fatKept` held line's skip.
const String fatKeptSkipLabel = 'Skip, discarded';

/// [heldSkipLabel] for [hold]: an ambiguous oil's skip answers its own
/// question ([heldFinishes]); a `fatKept` line's is [fatKeptSkipLabel].
String heldSkipLabelFor(String? hold, {bool fatKept = false}) =>
    hold == 'ambiguous_medium'
    ? 'Skip, this is the frying oil'
    : fatKept
    ? fatKeptSkipLabel
    : heldSkipLabel;

/// A counted zero below the gate on the review sheet (ruling 9): what it
/// adds — nothing — with its weak food hidden. An admin can open the
/// engine's guess ("Engine guess — not used"); a member never sees it.
class ZeroRow extends StatefulWidget {
  const ZeroRow({super.key, required this.match, required this.isAdmin});

  final IngredientMatch match;
  final bool isAdmin;

  @override
  State<ZeroRow> createState() => _ZeroRowState();
}

class _ZeroRowState extends State<ZeroRow> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final m = widget.match;
    const muted = TextStyle(fontSize: 11.5, color: SaltColors.muted);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text.rich(
          TextSpan(
            children: [
              TextSpan(
                text: zeroLabel(m),
                style: const TextStyle(
                  fontWeight: FontWeight.w600,
                  color: SaltColors.ink,
                ),
              ),
              TextSpan(text: zeroReason(m)),
            ],
          ),
          style: const TextStyle(fontSize: 12.5, color: SaltColors.muted),
        ),
        // ZeroRow stands in for WhyLine, so it carries the engine's hold.
        if (holdReason(m.hold, note: m.holdNote, second: m.heldOn != null)
            case final held?)
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Text(
              held,
              style: const TextStyle(fontSize: 12, color: SaltColors.muted),
            ),
          ),
        if (widget.isAdmin) ...[
          const SizedBox(height: 4),
          SelectionContainer.disabled(
            child: FTappable(
              onPress: () => setState(() => _open = !_open),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    _open
                        ? FLucideIcons.chevronDown
                        : FLucideIcons.chevronRight,
                    size: 12,
                    color: SaltColors.muted,
                  ),
                  const SizedBox(width: 4),
                  const Text('Engine guess — not used', style: muted),
                ],
              ),
            ),
          ),
          if (_open)
            Container(
              margin: const EdgeInsets.only(left: 14, top: 4),
              padding: const EdgeInsets.fromLTRB(9, 6, 9, 6),
              decoration: const BoxDecoration(
                border: Border(
                  left: BorderSide(color: SaltColors.hairline, width: 2),
                ),
              ),
              child: Text(
                '${m.description ?? 'No food'} · '
                '${(m.confidence * 100).round()}% name. Too weak to show as '
                "this line's food, and it adds 0 g either way.",
                style: muted,
              ),
            ),
        ],
      ],
    );
  }
}

/// Always shows what the line is currently matched to (even for no-amount /
/// skipped lines) — never hides it behind a "looks fine".
class CurrentMatch extends StatelessWidget {
  const CurrentMatch({super.key, required this.match, required this.bucket});

  final IngredientMatch match;
  final MatchBucket bucket;

  @override
  Widget build(BuildContext context) {
    final description = match.description;
    final child = match.child;
    if (child != null && child.state == 'routed') {
      return _routed(match, child);
    }
    if (child != null && child.state == 'held') {
      return Padding(
        padding: const EdgeInsets.only(top: 2),
        child: Text(
          [
            'no recipe chosen',
            ?shareLabel(match),
            // Held out of the totals: always 0 g (the copy sheet's "0 g").
            '0 g',
          ].join(' · '),
          style: const TextStyle(fontSize: 12.5, color: SaltColors.muted),
        ),
      );
    }
    if (match.parts.isNotEmpty) {
      return _twoParts(match);
    }
    if (match.fdcId == null) {
      // A deliberate no-match the engine explains — water, seasoning to
      // taste — says so; the badge alone read as "looks fine" for no reason.
      if (description == null || match.status != 'confirmed') {
        return const SizedBox.shrink();
      }
      return Padding(
        padding: const EdgeInsets.only(top: 2),
        child: Text(
          '$description · counts as zero',
          style: const TextStyle(fontSize: 12.5, color: SaltColors.muted),
        ),
      );
    }
    if (description == null) {
      return const SizedBox.shrink();
    }
    final grams = match.grams;
    final kcal = match.kcalPer100g;
    // With no amount yet, what the food weighs in at says more than "no
    // amount" (C): the record's calories per 100 g, when cached.
    final amount = grams != null
        ? '${fmtAmount(grams)} g · ${gramSourceLabel(match.gramSource)}'
        : kcal != null
        ? _kcalPer100gText(kcal)
        : 'no amount';
    return Padding(
      padding: const EdgeInsets.only(top: 2),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 6,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text.rich(
                TextSpan(
                  children: [
                    const TextSpan(
                      text: 'matched to ',
                      style: TextStyle(fontSize: 12.5, color: SaltColors.muted),
                    ),
                    TextSpan(
                      text: match.description!,
                      style: const TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
              sourceChip(match.dataType),
              Text(
                '· $amount',
                style: const TextStyle(fontSize: 12, color: SaltColors.muted),
              ),
            ],
          ),
          // What the amount was computed against, so a volume/piece estimate
          // can be sanity-checked against the line.
          if (match.gramBasis != null)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(
                'amount: ${match.gramBasis}',
                style: const TextStyle(
                  fontSize: 11.5,
                  color: SaltColors.muted,
                  fontStyle: FontStyle.italic,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

const _muted = TextStyle(fontSize: 12.5, color: SaltColors.muted);
const _basis = TextStyle(
  fontSize: 11.5,
  color: SaltColors.muted,
  fontStyle: FontStyle.italic,
);

/// A row counted from a child recipe (v41): the recipe, its Recipe chip,
/// the share, grams and calories; the basis with the per-serving gain;
/// the flag on its own line.
Widget _routed(IngredientMatch match, RecipeRef child) {
  final kcal = child.kcal;
  final perServing = child.kcalPerServing;
  return Padding(
    padding: const EdgeInsets.only(top: 2),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 6,
          runSpacing: 4,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text.rich(
              TextSpan(
                children: [
                  const TextSpan(text: 'made from the recipe ', style: _muted),
                  TextSpan(
                    text: child.title ?? child.slug ?? '',
                    style: const TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  // Another host's section (v44): the shipped candidate
                  // note, in a new place; an own section carries none.
                  if (child.hostTitle case final host?)
                    TextSpan(text: ' · a section of $host', style: _muted),
                ],
              ),
            ),
            sourceChip('Recipe'),
            Text(
              [
                '',
                ?shareLabel(match),
                '${fmtAmount(match.grams ?? 0)} g',
                if (kcal != null) '${kcalText(kcal)} kcal',
              ].join(' · ').trim(),
              style: const TextStyle(fontSize: 12, color: SaltColors.muted),
            ),
          ],
        ),
        if (match.gramBasis != null)
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Text(
              'amount: ${match.gramBasis}'
              '${perServing == null ? '' : ' · +${perServing.round()} kcal per serving'}',
              style: _basis,
            ),
          ),
        ?_flagLine(match.flag),
      ],
    ),
  );
}

/// The two-part row's header and each role's suffix, by the parts' roles
/// sorted (the approved docs/mockups/v49-two-part-rows-copy.html §3).
const Map<String, (String, Map<String, String>)> _twoPartCopy = {
  'cooked·kept_fat': (
    'matched to two records, cooked and drained:',
    {'kept_fat': '· kept in the pan'},
  ),
  'juice·zest': (
    'matched to two records, the zest and the juice:',
    {'zest': '· the zest', 'juice': '· the juice'},
  ),
  'drained·undrained': (
    'matched to two records, drained and with its liquid:',
    {'drained': '· drained', 'undrained': '· with its liquid'},
  ),
  // v114 (M101, the owner's answer 2026-11-16): an egg pair, each part on
  // its own record.
  'egg·yolk': (
    'matched to two records, the whole eggs and the yolks:',
    {'egg': '· the whole eggs', 'yolk': '· the yolks'},
  ),
  'egg·white': (
    'matched to two records, the whole eggs and the whites:',
    {'egg': '· the whole eggs', 'white': '· the whites'},
  ),
  'white·yolk': (
    'matched to two records, the yolks and the whites:',
    {'yolk': '· the yolks', 'white': '· the whites'},
  ),
};

/// A rendered row (v41, R2): one line, two records — each with its grams
/// and FDC chip — the basis, and the engine's flag. The header and each
/// part's suffix read the parts' `role` from the wire, never their
/// position (the approved docs/mockups/v49-two-part-rows-copy.html §3):
/// the bacon's cooked · kept_fat (a missing role reads as the bacon's, as
/// the server defaults it), a v49 zest · juice row, a half-drained can's
/// drained · undrained and a v114 egg pair's egg · yolk, egg · white or
/// white · yolk; any other pair the plain header, no suffix.
Widget _twoParts(IngredientMatch match) {
  final parts = match.parts;
  String roleOf(int at) => parts[at].role ?? (at == 0 ? 'cooked' : 'kept_fat');
  final pair = ([
    for (var at = 0; at < parts.length; at++) roleOf(at),
  ]..sort()).join('·');
  final (header, suffixes) =
      _twoPartCopy[pair] ??
      ('matched to two records:', const <String, String>{});
  return Padding(
    padding: const EdgeInsets.only(top: 2),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(header, style: _muted),
        for (final (i, part) in parts.indexed)
          Padding(
            padding: const EdgeInsets.only(top: 2, left: 10),
            child: Wrap(
              spacing: 6,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text.rich(
                  TextSpan(
                    children: [
                      TextSpan(
                        text:
                            '${i == 0 ? '' : '+ '}'
                            '${fmtAmount(part.grams)} g · ',
                        style: _muted,
                      ),
                      TextSpan(
                        text: part.description ?? '${part.fdcId}',
                        style: const TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
                sourceChip(part.dataType),
                if (suffixes[roleOf(i)] case final suffix?)
                  Text(
                    suffix,
                    style: const TextStyle(
                      fontSize: 12,
                      color: SaltColors.muted,
                    ),
                  ),
              ],
            ),
          ),
        if (match.gramBasis != null)
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Text('amount: ${match.gramBasis}', style: _basis),
          ),
        ?_flagLine(match.flag),
      ],
    ),
  );
}

/// The engine's flag on its own line (v41), so the name before it is never
/// cut off; null when the row carries none.
Widget? _flagLine(String? flag) => flag == null
    ? null
    : Padding(
        padding: const EdgeInsets.only(top: 3),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Padding(
              padding: EdgeInsets.only(top: 1, right: 5),
              child: Icon(
                FLucideIcons.flag,
                size: 12,
                color: SaltColors.warnInk,
              ),
            ),
            Expanded(
              child: Text(
                flag,
                style: const TextStyle(
                  fontSize: 11.5,
                  color: SaltColors.warnInk,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      );

/// What a failed action says, across the top of its host and outside what
/// scrolls there.
class ErrorStrip extends StatelessWidget {
  const ErrorStrip(this.message, {super.key});

  final String message;

  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    color: SaltColors.errBg,
    padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
    child: Text(
      message,
      style: const TextStyle(
        fontSize: 12.5,
        fontWeight: FontWeight.w600,
        color: SaltColors.errInk,
      ),
    ),
  );
}

/// The combined "change the match AND set the amount" panel. Picking a
/// candidate recomputes grams on the server (showing the real recommended
/// amount); the amount field converts g / oz / lb.
class FixPanel extends StatefulWidget {
  const FixPanel({
    super.key,
    required this.match,
    required this.busy,
    required this.onDone,
    this.showCancel = true,
    this.amountFocus,
    this.recipeTitle,
    this.onSkip,
    this.group,
  });

  final IngredientMatch match;
  final bool busy;

  /// Fired ONLY by the Cancel button — an explicit "close without saving".
  /// Save deliberately fires nothing: the override is async, so hosts must
  /// observe success from cubit state (bucket change / attention-list
  /// shrink / error) rather than assume it at press time (review B5/B6).
  final VoidCallback onDone;

  /// Whether to show the ghost "Cancel" button. The review sheet opens the
  /// panel inline and uses it to close; the master-detail queue keeps the panel
  /// always open (there is nothing to close), so it hides the button.
  final bool showCancel;

  /// The amount field's focus, when the host moves it there ("Enter edible
  /// grams" on a held line, ruling 5).
  final FocusNode? amountFocus;

  /// The line's recipe, when the host knows it: the amount-first block
  /// then says what the confirm leaves the recipe waiting on, or that it
  /// finishes it (C).
  final String? recipeTitle;

  /// A Skip beside the amount-first block's Confirm (the queue's pane,
  /// whose own Skip then steps aside); null for none.
  final VoidCallback? onSkip;

  /// The queue group the line stands for, when it has other lines: its
  /// label, how many other lines it holds, and whether a fix keeps the pane
  /// on it ([staysOn]). The amount-first block then says whether the
  /// confirm can travel, and where the pane goes next (C).
  final ({String item, int others, bool staysOn})? group;

  @override
  State<FixPanel> createState() => _FixPanelState();
}

class _FixPanelState extends State<FixPanel> {
  final TextEditingController _amt = TextEditingController();
  String _unit = 'g';

  /// A food picked in this panel but NOT yet saved. Nothing is written until
  /// Save, so picking a candidate can't silently change the label before you
  /// have had a chance to set the amount.
  int? _stagedFdcId;

  /// Whether the amount field was edited by hand (as opposed to being filled
  /// programmatically). On save, an untouched amount is omitted so the server
  /// recalculates it for the newly picked food instead of freezing the old one.
  bool _amountDirty = false;
  bool _settingText = false;

  /// The grams behind the box's text where the panel wrote it from the line's
  /// own or from a unit switch: exact, as the text rounds them. Null once the
  /// text was changed otherwise.
  double? _exact;

  /// The part pressed under "How much of this line is eaten?" and not yet
  /// saved, 1 for "All"; null when none was, or when the press put back what
  /// the line stands on ([_pressPart]).
  double? _pressed;

  /// The choices of that row: what each reads, and its part.
  static final Map<String, double> _eatenChoices = {
    'All': 1,
    for (final part in eatenParts) shareText(part): part,
  };

  /// The choice the line stands on as it is stored: its part ("All": 1) where
  /// that part of the whole line is the grams it counts, else none.
  double? get _storedPart {
    final IngredientMatch(:wholeGrams, :grams, :eatenPart) = widget.match;
    final part =
        eatenPart ?? (widget.match.gramSource == 'override' ? null : 1);
    return part != null &&
            wholeGrams != null &&
            grams != null &&
            sameGrams(eatenGrams(wholeGrams, part), grams)
        ? part
        : null;
  }

  /// The choice lit now; none once an amount is typed. While one is, the grams
  /// of the panel are that choice's ([_gramsFromField]).
  double? get _chosen => _pressed ?? (_amountDirty ? null : _storedPart);

  /// The stored food is only the app's guess: a press on it is a pick like any
  /// other. So on a zero row, and on a line whose choice offers that very food.
  bool get _openGuess =>
      zeroGuessOf(widget.match) ||
      widget.match.choice.any((c) => c.match?.fdcId == widget.match.fdcId);

  /// Another food than the stored one is picked and not saved; where that one
  /// is a guess ([_openGuess]), any food is.
  bool get _pickChanged =>
      _stagedFdcId != null &&
      (_openGuess || _stagedFdcId != widget.match.fdcId);

  /// Fills the box with what [part] of a line weighing [whole] grams counts. On
  /// the choice the line stands on there is nothing to save, and the box holds
  /// what the panel opened on; but not while the rows are known to be old: the
  /// server may count another part by now.
  void _pressPart(double whole, double part) {
    setState(() {
      _unit = 'g';
      _amountDirty = false;
      if (part == _storedPart && !context.read<NutritionCubit>().rowsStale) {
        _pressed = null;
        _resetAmount();
      } else {
        _pressed = part;
        _setText(fmtAmount(eatenGrams(whole, part)));
      }
    });
  }

  /// The amount-first block's "Wrong food? Change the match…" is open.
  bool _changeOpen = false;

  /// "Other foods found" is open, under the foods the recipe offers. Only a
  /// press opens it.
  bool _othersOpen = false;

  /// The search box, which "Search for …" brings into view.
  final GlobalKey _searchRow = GlobalKey();

  /// The typed-food form is open, in place of the amount and its Save: one
  /// thing to save at a time.
  bool _formOpen = false;

  /// The typed food the open form corrects; null while it types a new one.
  int? _formFood;

  /// The form's save has not come back. It ends after the row it answers with
  /// ([FixPanel.busy]), and the form is up until then.
  bool _saving = false;

  /// Opens the form on a line with something typed and not saved, and on a
  /// typed food: its figures are what "Adjust…" is for. Not where the line
  /// waits for an amount, which then leads: a typed food's without grams, and
  /// any held line's.
  void _startForm() {
    final m = widget.match;
    final draft = _aimForm();
    _formOpen =
        !isHeldLine(m) &&
        (draft != null || (m.typed != null && !confirmsWithAmount(m)));
    // On a USDA food that waits for an amount the form is in the fold; and a
    // name refused as taken is to be picked from the list or the search there.
    _changeOpen =
        _changeOpen ||
        (draft != null && (m.typed == null || draft.refused != null));
  }

  /// Points the form that opens now at its food: what was typed for the line,
  /// if anything, else the food it stands on.
  TypedDraft? _aimForm() {
    final draft = context.read<NutritionCubit>().typedDraft(widget.match);
    _formFood = (draft == null ? widget.match.typed : draft.editing)?.id;
    return draft;
  }

  void _toggleForm() {
    if (_formOpen) {
      context.read<NutritionCubit>().typedFormClosed();
    } else {
      _aimForm();
    }
    setState(() {
      _formOpen = !_formOpen;
      // The form saves its own food: no other stays picked beside it, nor the
      // amount typed for that one, nor a part pressed.
      if (_stagedFdcId != null || _pressed != null) {
        _stagedFdcId = null;
        _pressed = null;
        _amountDirty = false;
        _resetAmount();
      }
    });
  }

  Future<void> _saveTyped(TypedFood food) async {
    setState(() => _saving = true);
    final saved = await context.read<NutritionCubit>().saveTypedFood(
      widget.match.position,
      raw: widget.match.raw,
      food: food,
    );
    if (mounted) {
      if (saved) {
        // The answer's row may hold a correction made elsewhere since, and
        // the form its own figures over it: those are saved, not typed anew.
        context.read<NutritionCubit>().dropTypedDraft(widget.match);
      }
      setState(() {
        _saving = false;
        _formOpen = _formOpen && !saved;
      });
    }
  }

  /// The text last seen in the field. A [TextEditingController] notifies its
  /// listeners on caret/selection moves too, so [_onChanged] compares against
  /// this to tell a real text edit from merely clicking into the box — only the
  /// former is a hand edit.
  String _lastText = '';

  void _setText(String value) {
    _exact = null;
    _settingText = true;
    _amt.text = value;
    _settingText = false;
    _lastText = value;
  }

  // Manual USDA search: kept LOCAL to this panel (not in the cubit) so two
  // open rows never show each other's results.
  final TextEditingController _term = TextEditingController();
  List<MatchCandidate>? _results;

  /// The words [_results] answer: not the box's, which may say others by now,
  /// nor the answer's own [FoodSearch.query], which the server rewrites.
  String _searched = '';

  /// The last hand search's answer as a whole (its cache state and age).
  FoodSearch? _search;

  /// Whether [_search] asked for the line itself (`line: true`), not for words
  /// somebody typed.
  bool _searchedLine = false;

  /// That answer when it was the LINE's own (the "Search live" under the
  /// candidate list), so the line's cache line can reflect it. The words are
  /// compared too: the panel may stand on another line by now.
  FoodSearch? get _lineSearch {
    final search = _search;
    final query = widget.match.candidatesQuery;
    return search != null &&
            _searchedLine &&
            search.usdaError == null &&
            query != null &&
            search.query == query
        ? search
        : null;
  }

  /// The words a live search for this line shows in the box: the server's
  /// own query (the cache key the line reads), falling back to the item and
  /// then the raw line — capped at the search route's 120-character limit.
  /// The search itself sends the LINE (Run 095 U19 + U20: the term was
  /// re-keyed and ranked without the line's flags), so it refreshes the very
  /// answer the line reads.
  static String _lineTerm(IngredientMatch m) {
    final term = m.candidatesQuery ?? m.item ?? m.raw;
    return term.length > 120 ? term.substring(0, 120) : term;
  }

  bool _searching = false;
  String? _searchError;

  /// [line]: search the panel's own LINE ([NutritionCubit]'s recipe and
  /// section, the match's position — what its PUT names), not the box.
  Future<void> _runSearch({
    String? term,
    bool fresh = false,
    bool line = false,
  }) async {
    final query = (term ?? _term.text).trim();
    if (query.isEmpty || _searching) {
      return;
    }
    if (term != null) {
      _term.text = term;
    }
    setState(() {
      _searching = true;
      _searchError = null;
      // "No USDA foods matched that term." is not said of the next term.
      if (_results?.isEmpty ?? false) {
        _results = null;
      }
    });
    try {
      final cubit = context.read<NutritionCubit>();
      final found = await context.read<NutritionRepository>().searchFoods(
        query,
        fresh: fresh,
        line: line
            ? (
                recipe: cubit.idOrSlug,
                position: widget.match.position,
                section: cubit.section,
              )
            : null,
      );
      if (!mounted) {
        return;
      }
      setState(() {
        // A line the matcher never asks FDC for answers cached with no
        // items: nothing was searched, so no header claims a search.
        _results = line && found.cached && found.items.isEmpty
            ? null
            : found.items;
        _search = found;
        _searchedLine = line;
        _searched = query;
        // USDA could not be asked: what the answer lists is typed foods.
        _searchError = found.usdaError;
        _searching = false;
      });
    } on RepositoryException catch (exception) {
      if (!mounted) {
        return;
      }
      setState(() {
        _searchError = exception.message;
        _searching = false;
      });
    }
  }

  @override
  void initState() {
    super.initState();
    _resetAmount();
    _startForm();
    // Rebuild on every keystroke so the "≈ N g" readout and the Save-enabled
    // state track the field live (FTextField has no onChange callback).
    _amt.addListener(_onChanged);
  }

  void _onChanged() {
    final text = _amt.text;
    // Only an actual text change is a hand edit; clicking into the field (or
    // moving the caret) fires this listener too but must not mark the amount
    // dirty, or Save would freeze the displayed number instead of letting the
    // server recompute grams for a newly picked food.
    if (!_settingText && text != _lastText) {
      _amountDirty = true;
      _pressed = null;
      _exact = null;
    }
    _lastText = text;
    if (mounted) {
      setState(() {});
    }
  }

  @override
  void didUpdateWidget(FixPanel old) {
    super.didUpdateWidget(old);
    // The panel stands on another line, or its line on another food than the
    // open form corrects (one that types a new food stays, whatever the line
    // stands on): what was typed for the old one is not the new one's.
    if (old.match.raw != widget.match.raw ||
        (_formOpen &&
            _formFood != null &&
            _formFood != widget.match.typed?.id)) {
      _startForm();
    }
    if (old.match.raw != widget.match.raw) {
      _othersOpen = false;
    }
    // The line was skipped, included again or decided on the very food pressed
    // here: that press is spent. Beside the test below, not in it: a typed
    // amount stays.
    if (old.match.status != widget.match.status &&
        _stagedFdcId == widget.match.fdcId) {
      _stagedFdcId = null;
    }
    // A save landed and the server sent back the recomputed line — show its
    // amount and drop the staged pick, which is now the stored match. Or
    // the panel now stands on ANOTHER line (a reload after a save moved the
    // lines, Run 051 A3): what was staged and typed was for the old one.
    if (old.match.grams != widget.match.grams ||
        old.match.fdcId != widget.match.fdcId ||
        old.match.eatenPart != widget.match.eatenPart ||
        _pressed != null && old.match.wholeGrams != widget.match.wholeGrams ||
        old.match.raw != widget.match.raw) {
      _unit = 'g';
      _stagedFdcId = null;
      _pressed = null;
      _amountDirty = false;
      _resetAmount();
    } else if (old.match.portions.isEmpty &&
        !_amountDirty &&
        _pressed == null &&
        (_stagedFdcId == null || _stagedFdcId == widget.match.fdcId)) {
      // The record's portions may have arrived with grams and food
      // unchanged (a plain Confirm USDA could not convert caches the
      // detail): their one fill prefills now, as on a fresh mount. A typed
      // amount stays, as a pressed part's does; once portions are shown, a
      // tapped fill stays too. A staged pick of ANOTHER food keeps its field
      // empty: the fill is the stored record's, never the pick's.
      _resetAmount();
    }
    // A plain Confirm that USDA could not convert leaves the line in No
    // grams (C): the amount block takes over, and its field — remounted
    // there — takes the focus by its own autofocus.
  }

  void _resetAmount() {
    final m = widget.match;
    final g = m.grams;
    // A No grams line (grams null by its bucket) on a plausible food.
    if (confirmsWithAmount(m)) {
      // The line's unit names exactly one USDA portion: its fill is the
      // amount (4 × stick 113 g = 452 g), shown in the field and on the
      // button, never written until Confirm. Otherwise the field waits.
      final fills = [
        for (final p in m.portions)
          if (p.fill != null) p.fill!,
      ];
      _setText(fills.length == 1 ? portionGrams(fills.single) : '');
      return;
    }
    // A zero row's 0 g is no amount to start from (the server refuses 0).
    _setText(
      g == null || zeroGuessOf(m) ? '' : fmtAmount(g / unitToGrams[_unit]!),
    );
    _exact = zeroGuessOf(m) ? null : g;
  }

  /// Stages [fdcId] as the panel's pick. An untouched prefill is the STORED
  /// record's portion fill, which means nothing for another food: it is
  /// cleared on a new pick (and comes back on a re-pick of the stored one),
  /// so a Save without a typed amount lets the server recompute (A2). A part
  /// pressed and not saved was one of the stored food: it goes, on a new pick.
  void _stage(int fdcId) {
    context.read<NutritionCubit>().typedFormClosed();
    setState(() {
      _stagedFdcId = fdcId;
      _formOpen = false;
      if (_pressed != null && fdcId != widget.match.fdcId) {
        _pressed = null;
        _resetAmount();
      }
    });
    if (!_amountDirty && confirmsWithAmount(widget.match)) {
      if (fdcId == widget.match.fdcId) {
        _resetAmount();
      } else {
        _setText('');
      }
    }
  }

  @override
  void dispose() {
    _amt.removeListener(_onChanged);
    _amt.dispose();
    _term.dispose();
    super.dispose();
  }

  /// The grams the panel stands on: the lit choice's, exact, whatever the box
  /// rounds them to in its unit; else the box's.
  double? _gramsFromField() {
    final whole = _pickChanged ? null : widget.match.wholeGrams;
    final chosen = _chosen;
    if (whole != null && chosen != null) {
      return eatenGrams(whole, chosen);
    }
    if (_exact != null) {
      return _exact;
    }
    final v = double.tryParse(_amt.text.trim());
    return v == null ? null : v * unitToGrams[_unit]!;
  }

  void _changeUnit(String u) {
    if (u == _unit) {
      return;
    }
    final grams = _gramsFromField();
    if (grams != null) {
      // Keep the gram value under the new unit. Not a hand edit — switching
      // units must not count as setting the amount.
      _setText(fmtAmount(grams / unitToGrams[u]!));
      _exact = grams;
    }
    // Always rebuild for the unit change itself: the field listener only fires
    // when the *text* changes, so relying on it drops the toggle's highlight
    // whenever the converted value renders identically (e.g. an empty field, or
    // a value that rounds the same) — the "didn't activate" bug.
    setState(() => _unit = u);
  }

  @override
  Widget build(BuildContext context) {
    final cubit = context.read<NutritionCubit>();
    final m = widget.match;
    final busy = widget.busy || _saving;
    // Ruling 9: a zero below the gate offers its guess struck through and
    // unselected — only a food AND an amount count it.
    final zero = zeroGuessOf(m);
    // C: a plausible food with no grams leads with its amount.
    final confirmMode = confirmsWithAmount(m);

    // Current match first, then the API's ranked alternatives (deduped); the
    // foods typed by hand before USDA's.
    final listed = <MatchCandidate>[
      if (m.fdcId != null)
        MatchCandidate(
          fdcId: m.fdcId!,
          description: m.description ?? '(current match)',
          dataType: m.dataType ?? '',
          confidence: m.confidence,
          kcalPer100g: m.kcalPer100g,
        ),
      ...m.candidates.where((c) => c.fdcId != m.fdcId),
    ];
    final candidates = [
      ...listed.where((c) => c.isTyped),
      ...listed.where((c) => !c.isTyped),
    ];

    final grams = _gramsFromField();
    // What is selected in this panel right now (staged pick, else the stored
    // match — never a guess, [_openGuess]). Nothing is written until Save.
    final selectedId = _openGuess ? _stagedFdcId : (_stagedFdcId ?? m.fdcId);
    final pickChanged = _pickChanged;
    final canSave = zero
        ? !busy && pickChanged && grams != null
        : !busy &&
              (pickChanged ||
                  _pressed != null ||
                  (!confirmMode &&
                      _amountDirty &&
                      grams != null &&
                      // Typed grams on the line's own food: only where the
                      // action table offers them (never on a food with no
                      // record — the PUT refuses them, RULE A).
                      offers(m, HoldDecision.typed)));
    void save() => cubit.override(
      m.position,
      raw: m.raw,
      fdcId: pickChanged ? _stagedFdcId : null,
      // A zero row always sends the field: the line has no amount of its own
      // to recompute from. (Equivalent today, Run 048: a zero row's field
      // starts empty and shows no portion chips, so a number in it was
      // typed; kept so a future zero-row prefill is still sent.) Otherwise
      // only a typed amount goes out — the
      // amount-first block's prefill is the stored record's fill, cleared on
      // a new pick ([_stage]), so the server recomputes for the pick (A2).
      grams: zero || _amountDirty ? grams : null,
    );
    final pressed = _pressed;

    final saveButton = FButton(
      mainAxisSize: MainAxisSize.min,
      // One explicit write: the staged food and (only if you actually typed
      // one) the amount. An untouched amount is omitted so the server
      // recalculates it for the new food rather than freezing the previous
      // food's grams. No onDone here: the override is async, so success must
      // be OBSERVED from cubit state (the resolved line changes bucket /
      // leaves the attention list), never assumed at press time — a failed
      // save once advanced the guided flow and closed the panel as if it had
      // worked (review B5/B6).
      onPress: !canSave
          ? null
          : pressed == null
          ? save
          // The part alone, never with the grams it put in the box.
          : () => cubit.saveEaten(m.position, raw: m.raw, part: pressed),
      child: const Text('Save match & amount'),
    );
    final cancelButton = widget.showCancel
        ? FButton(
            variant: FButtonVariant.ghost,
            mainAxisSize: MainAxisSize.min,
            onPress: busy ? null : widget.onDone,
            child: const Text('Cancel'),
          )
        : null;

    // The foods the line names stand first; with one to pick among them, the
    // others wait behind a row.
    final hasPick = m.choice.any((c) => c.match != null);
    final others = [
      for (final food in candidates)
        if (!m.choice.any((c) => c.match?.fdcId == food.fdcId)) food,
    ];
    final change = <Widget>[
      if (m.choice.isNotEmpty) _offered(m, selectedId: selectedId, busy: busy),
      if (hasPick && others.isNotEmpty)
        _foldRow(
          text: 'Other foods found (${others.length})',
          expanded: _othersOpen,
          onPress: () => setState(() => _othersOpen = !_othersOpen),
        ),
      if (!hasPick &&
          m.candidatesNameIngredient == false &&
          !candidates.any((c) => c.isTyped))
        const Padding(
          padding: EdgeInsets.fromLTRB(12, 0, 12, 8),
          child: Text(
            'Nothing in the search names this ingredient — search by '
            'hand below.',
            style: TextStyle(fontSize: 12.5, color: SaltColors.muted),
          ),
        ),
      if (!hasPick && candidates.isEmpty)
        const Padding(
          padding: EdgeInsets.fromLTRB(12, 0, 12, 10),
          child: Text(
            'No other cached matches for this line.',
            style: TextStyle(fontSize: 12.5, color: SaltColors.muted),
          ),
        )
      else if (!hasPick || _othersOpen)
        // Without a pick these are all of [candidates].
        for (final c in others)
          CandidateRow(
            candidate: c,
            isCurrent: c.fdcId == m.fdcId,
            guess: zero && c.fdcId == m.fdcId,
            selected: c.fdcId == selectedId,
            busy: busy,
            onPick: busy ? null : () => _stage(c.fdcId),
          ),
      // Shown whenever FDC was asked — including a line it found NOTHING
      // for, which is the answer most worth refreshing. After a live search
      // for this line's own words, the line reflects that answer.
      if (m.candidatesCachedAt != null)
        CacheLine(
          query: m.candidatesQuery,
          cachedAt: _lineSearch?.cachedAt ?? m.candidatesCachedAt!,
          live: _lineSearch != null && !_lineSearch!.cached,
          onSearchLive: busy || _searching
              ? null
              : () => _runSearch(term: _lineTerm(m), fresh: true, line: true),
        ),
      SearchRow(
        key: _searchRow,
        controller: _term,
        searching: _searching,
        onSearch: busy ? null : _runSearch,
      ),
      if (_searchError != null)
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
          child: Text(
            _searchError!,
            style: const TextStyle(
              fontSize: 12,
              color: SaltColors.errInk,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      if (_results != null) ...[
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 2, 12, 6),
          child: Text(
            _results!.isEmpty
                ? 'No USDA foods matched that term.'
                : 'Results for "$_searched"',
            style: const TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w700,
              color: SaltColors.muted,
            ),
          ),
        ),
        for (final c in _results!)
          CandidateRow(
            candidate: c,
            isCurrent: c.fdcId == m.fdcId,
            selected: c.fdcId == selectedId,
            busy: busy,
            onPick: busy ? null : () => _stage(c.fdcId),
          ),
        // The line above already speaks for a search of the line's own
        // words; say it once.
        if (_search != null && _search!.cachedAt != null && _lineSearch == null)
          CacheLine(
            query: _search!.query,
            cachedAt: _search!.cachedAt!,
            live: !_search!.cached,
            // Refresh the search this line speaks for, not whatever the box
            // says now.
            onSearchLive: _search!.cached && !busy && !_searching
                ? () => _runSearch(term: _search!.query, fresh: true)
                : null,
          ),
      ],
    ];

    // The field + unit toggle + "≈ N g" readout: one field per panel, which
    // the amount-first block and the plain editor share.
    final amountRow = Row(
      children: [
        SizedBox(
          width: confirmMode ? 150 : 92,
          child: FTextField(
            control: FTextFieldControl.managed(controller: _amt),
            focusNode: widget.amountFocus,
            autofocus: confirmMode,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            hint: confirmMode && m.lineAmount != null
                ? 'grams for ${m.lineAmount}'
                : 'e.g. 250',
            onSubmit: confirmMode ? (_) => _confirm(cubit) : null,
          ),
        ),
        const SizedBox(width: 8),
        UnitToggle(unit: _unit, onChanged: _changeUnit),
        const SizedBox(width: 10),
        if (_unit != 'g' && grams != null)
          Expanded(
            child: Text(
              '≈ ${grams.round()} g',
              style: const TextStyle(
                fontSize: 12,
                color: SaltColors.muted,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
      ],
    );

    Widget caption(String text) => Text(
      text,
      style: const TextStyle(
        fontSize: 11.5,
        fontWeight: FontWeight.w700,
        color: SaltColors.muted,
      ),
    );

    // Not beside another food picked: that one is weighed anew.
    final whole = pickChanged ? null : m.wholeGrams;

    // The plain editor (and a zero row's): the amount, then Save.
    final editor = SelectionContainer.disabled(
      child: Container(
        padding: const EdgeInsets.fromLTRB(12, 11, 12, 12),
        decoration: const BoxDecoration(
          border: Border(top: BorderSide(color: SaltColors.hairline)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            caption('Amount'),
            // What the current grams were computed from, so a volume or piece
            // estimate can be sanity-checked before adjusting — or, on a zero
            // row, that there is none.
            if (zero && m.gramSource == 'unmeasured')
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Text(
                  m.lineAmount == null
                      ? 'The line gives no amount.'
                      : 'The line says ${m.lineAmount} — not measured, '
                            'counts as 0 g.',
                  style: const TextStyle(fontSize: 12, color: SaltColors.ink),
                ),
              )
            else if (!zero && m.gramBasis != null)
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Text(
                  'currently: ${m.gramBasis}',
                  style: const TextStyle(
                    fontSize: 11.5,
                    color: SaltColors.muted,
                    fontStyle: FontStyle.italic,
                  ),
                ),
              ),
            const SizedBox(height: 7),
            amountRow,
            if (!zero && pickChanged && !_amountDirty)
              const Padding(
                padding: EdgeInsets.only(top: 6),
                child: Text(
                  'Leave this as-is and the amount is recalculated for '
                  'the food you picked.',
                  style: TextStyle(fontSize: 11.5, color: SaltColors.muted),
                ),
              ),
            if (whole != null) _eatenRow(whole, caption),
            const SizedBox(height: 11),
            Row(
              children: [
                saveButton,
                if (cancelButton != null) ...[
                  const SizedBox(width: 8),
                  cancelButton,
                ],
              ],
            ),
          ],
        ),
      ),
    );

    // The way to the typed-food form, and the form under it.
    final package = <Widget>[
      _foldRow(
        icon: FLucideIcons.package,
        text: _formOpen
            ? 'Not in USDA? Type the figures its package prints'
            : 'Not in USDA? Type it from the package…',
        open: _formOpen,
        onPress: busy ? null : _toggleForm,
      ),
      if (_formOpen)
        TypedFoodForm(
          key: ValueKey((m.raw, _formFood)),
          match: m,
          busy: busy,
          // Asked of the cubit too: a form Guided opens during the save is
          // not the one that sent it.
          saving: _saving || cubit.state.overridingPosition == m.position,
          onSave: _saveTyped,
          onCancel: () {
            cubit.dropTypedDraft(m);
            _toggleForm();
          },
        ),
    ];

    final List<Widget> body;
    if (confirmMode) {
      // On a typed food the form is what mends the amount: it does not wait
      // in the fold with the other foods. It stands under them all the same,
      // as everywhere: a name refused there is to be picked from above.
      final typed = m.onTypedFood;
      body = [
        if (!_formOpen) _amountFirst(cubit, amountRow, caption),
        _foldRow(
          icon: FLucideIcons.search,
          // With the form open there is no amount above to save it with.
          text: _changeOpen && !_formOpen
              ? 'Wrong food? Pick one, then save it with the '
                    'amount above'
              : 'Wrong food? Change the match…',
          onPress: busy && _formOpen
              ? null
              : () {
                  // The form in the fold closes with it.
                  if (_changeOpen && _formOpen && !typed) {
                    _toggleForm();
                  }
                  setState(() => _changeOpen = !_changeOpen);
                },
        ),
        if (_changeOpen) ...change,
        // Also a form that was open before the line came to wait: nothing else
        // stands in the amount's place.
        if (_changeOpen || typed || _formOpen) ...package,
        if (_changeOpen && !_formOpen)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
            child: Row(
              children: [
                saveButton,
                if (cancelButton != null) ...[
                  const SizedBox(width: 8),
                  cancelButton,
                ],
              ],
            ),
          )
        else if (cancelButton != null && !_formOpen)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
            child: cancelButton,
          ),
      ];
    } else {
      body = [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 9, 12, 9),
          child: caption(
            zero
                ? 'Give it a food and an amount to count it'
                : 'Change the match & set the amount',
          ),
        ),
        ...change,
        ...package,
        if (!_formOpen) editor,
      ];
    }
    final decision = m.decision;
    final panel = Container(
      decoration: BoxDecoration(
        color: SaltColors.panel,
        border: Border.all(color: SaltColors.hairline),
        borderRadius: BorderRadius.circular(10),
      ),
      // The note's white fill stays inside the rounded corners.
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Run 095 U30 A1: lines follow a person's food decision on this
          // ingredient (the admin body's `decision`).
          if (decision != null)
            DecisionNote(
              decision: decision,
              raw: m.raw,
              busy: widget.busy,
              onStop: () => cubit.stopUsingDecision(
                m.position,
                raw: m.raw,
                lines: decision.lines,
              ),
            ),
          ...body,
        ],
      ),
    );
    // The name in this line's form is taken: the sentence under it says to
    // pick the food from the list or the search above, so they open. Heard
    // from the cubit, not where the form saved: Guided may have opened another
    // panel of the line meanwhile.
    return BlocListener<NutritionCubit, NutritionState>(
      listenWhen: (previous, current) =>
          !previous.nameTaken && current.nameTaken,
      listener: (context, _) {
        if (cubit.typedDraft(m)?.refused != null) {
          setState(() => _changeOpen = true);
        }
      },
      child: panel,
    );
  }

  /// The foods the line names, in its order and its words: each the food it
  /// would count as, picked like any other, or a search for it.
  Widget _offered(
    IngredientMatch m, {
    required int? selectedId,
    required bool busy,
  }) {
    const title = 'The recipe offers';
    return SelectionContainer.disabled(
      child: Semantics(
        container: true,
        explicitChildNodes: true,
        label: title,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const ExcludeSemantics(
              child: Padding(
                padding: EdgeInsets.fromLTRB(12, 8, 12, 6),
                child: Text(
                  title,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: SaltColors.muted,
                  ),
                ),
              ),
            ),
            for (final (:words, :match) in m.choice)
              if (match != null)
                CandidateRow(
                  candidate: match,
                  words: words,
                  isCurrent: match.fdcId == m.fdcId,
                  selected: match.fdcId == selectedId,
                  busy: busy,
                  onPick: busy ? null : () => _stage(match.fdcId),
                )
              else
                Container(
                  width: double.infinity,
                  alignment: Alignment.centerLeft,
                  decoration: const BoxDecoration(
                    border: Border(top: BorderSide(color: SaltColors.hairline)),
                  ),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 7,
                  ),
                  child: FButton(
                    variant: FButtonVariant.outline,
                    size: FButtonSizeVariant.sm,
                    mainAxisSize: MainAxisSize.min,
                    onPress: busy ? null : () => _searchFor(words),
                    prefix: const Icon(FLucideIcons.search, size: 14),
                    // Wraps: the words are the recipe's, of any length.
                    child: Flexible(child: Text('Search for $words')),
                  ),
                ),
          ],
        ),
      ),
    );
  }

  /// Searches for a food the line names, and brings the box and what will
  /// stand under it into view.
  void _searchFor(String words) {
    _runSearch(term: words);
    if (_searchRow.currentContext case final box?) {
      Scrollable.ensureVisible(box);
    }
  }

  /// How much of the line, [whole] grams, is eaten: one press, saved with "Save
  /// match & amount".
  Widget _eatenRow(double whole, Widget Function(String) caption) {
    const question = 'How much of this line is eaten?';
    final chosen = _chosen;
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Semantics(
        container: true,
        explicitChildNodes: true,
        label: question,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ExcludeSemantics(child: caption(question)),
            const SizedBox(height: 7),
            Wrap(
              spacing: 10,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                // At twice the text a small phone's panel is a little narrower
                // than the six choices.
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: UnitToggle(
                    units: [..._eatenChoices.keys],
                    unit: chosen == null
                        ? ''
                        : chosen == 1
                        ? 'All'
                        : shareText(chosen),
                    onChanged: (choice) =>
                        _pressPart(whole, _eatenChoices[choice]!),
                  ),
                ),
                if (chosen != null && chosen != 1)
                  Text(
                    '${fmtAmount(eatenGrams(whole, chosen))} g of this '
                    'line’s ${fmtAmount(whole)} g',
                    style: const TextStyle(
                      fontSize: 12,
                      height: 1.3,
                      color: SaltColors.muted,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  /// A line of the panel that opens what stands under it. [open]: the typed-
  /// food form's reads as its heading then. [expanded], where given, is drawn
  /// as a chevron in place of [icon] and said to a screen reader.
  Widget _foldRow({
    IconData? icon,
    required String text,
    required VoidCallback? onPress,
    bool open = false,
    bool? expanded,
  }) => SelectionContainer.disabled(
    child: FTappable(
      onPress: onPress,
      semanticsExpanded: expanded,
      child: Container(
        decoration: const BoxDecoration(
          border: Border(top: BorderSide(color: SaltColors.hairline)),
        ),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
        child: Row(
          children: [
            Icon(
              switch (expanded) {
                null => icon,
                true => FLucideIcons.chevronDown,
                false => FLucideIcons.chevronRight,
              },
              size: 14,
              color: SaltColors.muted,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                text,
                style: TextStyle(
                  fontSize: 12.5,
                  color: open ? SaltColors.ink : SaltColors.muted,
                  fontWeight: open ? FontWeight.w700 : null,
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );

  /// Confirms the food WITH the typed amount (C); nothing without one. A
  /// staged pick of another food is what the person chose: it is written
  /// with the amount (the "Save match & amount" write), never a confirm of
  /// the food they rejected (A1).
  void _confirm(NutritionCubit cubit) {
    final grams = _gramsFromField();
    final m = widget.match;
    if (widget.busy || grams == null) {
      return;
    }
    final staged = _stagedFdcId;
    if (staged != null && staged != m.fdcId) {
      cubit.override(m.position, raw: m.raw, fdcId: staged, grams: grams);
    } else {
      cubit.override(m.position, raw: m.raw, confirmed: true, grams: grams);
    }
  }

  static final _hasNumber = RegExp('[0-9$vulgarFractionChars]');

  /// The amount-first block (C): what the line says, the record's USDA
  /// portions — the ones naming the line's unit tap-to-fill, the rest for
  /// reference — the field, and a Confirm that follows the number.
  Widget _amountFirst(
    NutritionCubit cubit,
    Widget amountRow,
    Widget Function(String) caption,
  ) {
    final m = widget.match;
    final grams = _gramsFromField();
    // The portions are the STORED record's: after a pick of another food
    // they describe the rejected one, so they step aside (A2).
    final picked = _stagedFdcId != null && _stagedFdcId != m.fdcId;
    final fits = m.portions.any((p) => p.fill != null);
    // The unit is the last word when it holds no digit or fraction: a bare
    // count ("8", "1–16", the codec's mixed number "1 1/2–2") names no unit
    // a portion could miss; a one-word amount with no number in it is the
    // unit alone ("dash": the codec's quantity is empty).
    final last = m.lineAmount?.split(' ').last;
    final unit = last == null || _hasNumber.hasMatch(last) ? null : last;
    final size = leadingSize(m.raw);
    // A count shows on every chip once one portion is not "1" ("1 tsp"
    // beside "5 slices"); a list of ones shows none ("tbsp", "cup").
    final counts = m.portions.any((p) => p.amount != null && p.amount != 1);
    const says = TextStyle(fontSize: 12, color: SaltColors.ink);
    final title = widget.recipeTitle;
    final waiting = title == null
        ? null
        : openLinesBesides(
            context.read<NutritionCubit>().state.matches ?? const [],
            m.position,
          );
    return SelectionContainer.disabled(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 11, 12, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            caption('How much is it?'),
            const SizedBox(height: 3),
            if (m.lineAmount == null)
              const Text('The line gives no amount.', style: says)
            else
              Text.rich(
                TextSpan(
                  children: [
                    const TextSpan(text: 'The line says '),
                    TextSpan(
                      text: m.lineAmount,
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    if (size != null) TextSpan(text: ' $size'),
                    TextSpan(
                      text:
                          !picked &&
                              unit != null &&
                              m.portions.isNotEmpty &&
                              !fits
                          ? ". USDA's portions for this food don't include "
                                'a $unit, so the engine could not convert:'
                          : '.',
                    ),
                  ],
                ),
                style: says,
              ),
            if (picked)
              const Padding(
                padding: EdgeInsets.only(top: 3),
                child: Text(
                  "Type the picked food's grams, or save the pick without "
                  'an amount to have it recalculated.',
                  style: TextStyle(fontSize: 11.5, color: SaltColors.muted),
                ),
              )
            else if (m.onTypedFood)
              const SizedBox.shrink()
            else if (m.portions.isEmpty)
              const Padding(
                padding: EdgeInsets.only(top: 3),
                child: Text(
                  'USDA portions load after the first confirm.',
                  style: TextStyle(fontSize: 11.5, color: SaltColors.muted),
                ),
              )
            else
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final p in m.portions) _portionChip(p, counts: counts),
                  ],
                ),
              ),
            const SizedBox(height: 8),
            amountRow,
            const SizedBox(height: 11),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                FButton(
                  mainAxisSize: MainAxisSize.min,
                  onPress: widget.busy || grams == null
                      ? null
                      : () => _confirm(cubit),
                  prefix: const Icon(FLucideIcons.check, size: 14),
                  // Wraps on a phone at text scale 2.
                  child: Flexible(
                    child: Text(
                      grams != null
                          ? 'Confirm · ${portionGrams(grams)} g'
                          : 'Confirm with amount',
                    ),
                  ),
                ),
                if (widget.onSkip != null)
                  FButton(
                    variant: FButtonVariant.ghost,
                    mainAxisSize: MainAxisSize.min,
                    onPress: widget.busy ? null : widget.onSkip,
                    prefix: const Icon(FLucideIcons.ban, size: 14),
                    child: const Text('Skip'),
                  ),
              ],
            ),
            if (title != null && waiting != null)
              _Consequence(recipe: title, waiting: waiting),
            ..._groupNotes(m),
          ],
        ),
      ),
    );
  }

  /// What the confirm means for the rest of the queue group (C): no
  /// apply-to-all offer when no other line of it is a target (`others` 0:
  /// they are already on this food at or above the gate), and, for a No
  /// grams group, that the pane stays on the ingredient.
  ///
  /// The note's "at N%" is [m]'s confidence: the queue opens a group on its
  /// example, the member with the LOWEST confidence (API.md), so N is the
  /// group's minimum and every other line sits at N% or above (snapshot
  /// 11's ginger: all 14 at 0.887).
  List<Widget> _groupNotes(IngredientMatch m) {
    final group = widget.group;
    if (group == null) {
      return const [];
    }
    final n = group.others;
    const bold = TextStyle(fontWeight: FontWeight.w700);
    return [
      if (m.others == 0)
        _Note(
          icon: FLucideIcons.info,
          spans: [
            TextSpan(
              text:
                  'No apply-to-all offer. The $n other ${group.item} '
                  '${n == 1 ? 'line is' : 'lines are'} already on this food '
                  'at ${(m.confidence * 100).round()}%, so '
                  '${n == 1 ? 'it is not a target' : 'they are not targets'}'
                  ', and a typed amount never travels.',
            ),
          ],
        ),
      if (group.staysOn)
        _Note(
          icon: FLucideIcons.arrowRight,
          spans: [
            const TextSpan(text: 'After the confirm the pane stays on '),
            TextSpan(text: group.item, style: bold),
            TextSpan(
              text:
                  ' and opens its next line ($n left), because each line '
                  'needs its own amount.',
            ),
          ],
        ),
    ];
  }

  /// One USDA portion: tap-to-fill when it names the line's unit ("4 ×
  /// stick 113 g = 452 g"), else for reference only ("tbsp · 14.2 g") —
  /// tapping "5 slices = 11 g" into a field for "1 piece" would write the
  /// wrong quantity.
  Widget _portionChip(FoodPortion p, {required bool counts}) {
    final fill = p.fill;
    final label = portionLabel(p, showOne: counts);
    final Widget chip = Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border.all(
          color: fill == null ? SaltColors.hairline : SaltColors.maroon,
        ),
        borderRadius: BorderRadius.circular(7),
      ),
      child: Text(
        fill == null
            ? '$label · ${portionGrams(p.grams)} g'
            : '${portionGrams(fill / p.grams)} × $label '
                  '${portionGrams(p.grams)} g = ${portionGrams(fill)} g',
        style: TextStyle(
          fontSize: 11.5,
          color: fill == null ? SaltColors.muted : SaltColors.maroon,
          fontWeight: fill == null ? FontWeight.w400 : FontWeight.w700,
        ),
      ),
    );
    if (fill == null) {
      return chip;
    }
    return FTappable(
      onPress: widget.busy
          ? null
          : () => setState(() {
              _unit = 'g';
              _setText(portionGrams(fill));
            }),
      child: chip,
    );
  }
}

/// Grams as a portion chip and the confirm write them: whole numbers bare
/// (113, 452), else one decimal (14.2).
String portionGrams(double v) =>
    v == v.roundToDouble() ? '${v.toInt()}' : v.toStringAsFixed(1);

/// A portion's name with its count when it is not one ("¼ cup slices (1\"
/// dia)", "5 slices (1\" dia)", "stick") — or when [showOne], one too
/// ("1 tsp" among counted chips).
String portionLabel(FoodPortion p, {bool showOne = false}) {
  final name = p.description ?? p.unit ?? '';
  final amount = p.amount;
  if (amount == null || (amount == 1 && !showOne)) {
    return name;
  }
  final count = amount == amount.roundToDouble()
      ? '${amount.toInt()}'
      : switch (amount) {
          0.25 => '¼',
          0.5 => '½',
          0.75 => '¾',
          _ => '$amount',
        };
  return '$count $name';
}

/// The size in parentheses right after a line's leading count — "(1½-inch)"
/// of "1 (1½-inch) piece ginger" — which the amount text drops; null when
/// the line has none.
String? leadingSize(String raw) =>
    RegExp(r'^[^(A-Za-z]*(\([^)]*\))').firstMatch(raw)?.group(1);

/// The OTHER lines of a recipe still open (No match, Check or No grams)
/// besides the one at [position], in line order: what a decision on that
/// line leaves its recipe waiting on.
List<IngredientMatch> openLinesBesides(
  List<IngredientMatch> matches,
  int position,
) => [
  for (final m in matches)
    if (m.position != position &&
        switch (matchBucketOf(m)) {
          MatchBucket.noMatch ||
          MatchBucket.check ||
          MatchBucket.noAmount ||
          MatchBucket.chooseRecipe => true,
          MatchBucket.counted || MatchBucket.skipped => false,
        })
      m,
];

/// What a confirm on the amount-first block does for its recipe (C): the
/// lines it still waits on, or — the recipe's only open line — that this
/// confirm finishes it.
class _Consequence extends StatelessWidget {
  const _Consequence({required this.recipe, required this.waiting});

  final String recipe;
  final List<IngredientMatch> waiting;

  @override
  Widget build(BuildContext context) {
    final n = waiting.length;
    if (waiting.isEmpty) {
      return _Note(
        icon: FLucideIcons.flag,
        color: SaltColors.okInk,
        spans: [
          const TextSpan(
            text: "This is the recipe's only open line, so this confirm ",
          ),
          TextSpan(
            text: 'finishes $recipe',
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
          const TextSpan(text: '.'),
        ],
      );
    }
    return _Note(
      icon: FLucideIcons.info,
      spans: [
        TextSpan(
          text:
              '$recipe still waits on '
              '${n == 1 ? '1 more line' : '$n more lines'} after this: ',
        ),
        TextSpan(
          text: [for (final m in waiting) m.raw].join('; '),
          style: const TextStyle(fontStyle: FontStyle.italic),
        ),
        const TextSpan(text: '.'),
      ],
    );
  }
}

/// One consequence line under the amount-first block: an icon and a
/// sentence, muted unless it names an outcome.
class _Note extends StatelessWidget {
  const _Note({
    required this.icon,
    required this.spans,
    this.color = SaltColors.muted,
  });

  final IconData icon;
  final List<InlineSpan> spans;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 1, right: 5),
            child: Icon(icon, size: 13, color: color),
          ),
          Expanded(
            child: Text.rich(
              TextSpan(children: spans),
              style: TextStyle(fontSize: 11.5, color: color),
            ),
          ),
        ],
      ),
    );
  }
}

/// Manual USDA search — the escape hatch when the matcher searched the wrong
/// words and every cached candidate is wrong.
/// Where a candidate list came from and how old it is — one quiet line
/// with the age (the exact instant is the tooltip) and, for a cached
/// answer, the one action past the cache: a live search, which spends one
/// FDC request and replaces the stored answer for everyone.
class CacheLine extends StatelessWidget {
  const CacheLine({
    required this.cachedAt,
    required this.live,
    required this.onSearchLive,
    this.query,
    super.key,
  });

  /// When FDC was asked (UTC).
  final DateTime cachedAt;

  /// True when this answer was just fetched — nothing to refresh.
  final bool live;

  /// The words FDC was asked, when known (a hand search says; a line's
  /// candidate list does not).
  final String? query;
  final VoidCallback? onSearchLive;

  @override
  Widget build(BuildContext context) {
    final age = relativeAge(cachedAt);
    final asked = query == null ? 'FDC' : 'FDC asked for “$query”';
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 5, 8, 6),
      decoration: const BoxDecoration(
        border: Border(top: BorderSide(color: SaltColors.hairline)),
      ),
      child: Row(
        children: [
          Icon(
            live ? FLucideIcons.zap : FLucideIcons.clock,
            size: 12,
            color: live ? SaltColors.okInk : SaltColors.muted,
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Tooltip(
              message: cachedAt.toLocal().toString(),
              child: Text(
                live ? '$asked · live, $age' : '$asked · cached $age',
                style: TextStyle(
                  fontSize: 11.5,
                  color: live ? SaltColors.okInk : SaltColors.muted,
                ),
              ),
            ),
          ),
          if (!live)
            FButton(
              variant: FButtonVariant.ghost,
              mainAxisSize: MainAxisSize.min,
              onPress: onSearchLive,
              prefix: const Icon(FLucideIcons.refreshCw, size: 12),
              child: const Text('Search live'),
            ),
        ],
      ),
    );
  }
}

class SearchRow extends StatelessWidget {
  const SearchRow({
    super.key,
    required this.controller,
    required this.searching,
    required this.onSearch,
    this.hint = 'Search USDA for a better match…',
  });

  /// The field's placeholder (the recipe panel searches the library).
  final String hint;
  final TextEditingController controller;
  final bool searching;
  final VoidCallback? onSearch;

  @override
  Widget build(BuildContext context) {
    // A control row (a text field owns its own selection) — opt it out of the
    // sheet's SelectionArea so it doesn't fight the field or show an I-beam.
    return SelectionContainer.disabled(
      child: Container(
        decoration: const BoxDecoration(
          border: Border(top: BorderSide(color: SaltColors.hairline)),
        ),
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
        child: Row(
          children: [
            Expanded(
              child: FTextField(
                control: FTextFieldControl.managed(controller: controller),
                hint: hint,
                onSubmit: (_) => onSearch?.call(),
              ),
            ),
            const SizedBox(width: 8),
            FButton(
              variant: FButtonVariant.outline,
              mainAxisSize: MainAxisSize.min,
              onPress: searching ? null : onSearch,
              prefix: searching
                  ? const SizedBox(
                      width: 13,
                      height: 13,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(FLucideIcons.search, size: 15),
              child: Text(searching ? 'Searching…' : 'Search'),
            ),
          ],
        ),
      ),
    );
  }
}

class CandidateRow extends StatelessWidget {
  const CandidateRow({
    super.key,
    required this.candidate,
    required this.isCurrent,
    required this.selected,
    required this.busy,
    required this.onPick,
    this.guess = false,
    this.words,
  });

  final MatchCandidate candidate;

  /// The engine's guess on a zero row below the gate (ruling 9): struck
  /// through and marked "not used" — pickable, never pre-selected.
  final bool guess;

  /// How the recipe names the food, on a row under "The recipe offers": it
  /// stands for the food's own name, which then opens the grey text.
  final String? words;

  /// The stored match — what the line uses today.
  final bool isCurrent;

  /// Chosen in this panel (staged, or the stored match when nothing is
  /// staged). Not written until Save.
  final bool selected;
  final bool busy;
  final VoidCallback? onPick;

  @override
  Widget build(BuildContext context) {
    final name = Text(
      words ?? candidate.description,
      style: TextStyle(
        fontSize: 12.5,
        fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
        color: guess && !selected ? SaltColors.muted : SaltColors.ink,
        decoration: guess && !selected ? TextDecoration.lineThrough : null,
      ),
    );
    // A pick control, not prose — tapping it selects the food, so keep the
    // sheet's SelectionArea from swallowing the tap or showing an I-beam.
    return SelectionContainer.disabled(
      child: FTappable(
        onPress: onPick,
        child: Container(
          decoration: BoxDecoration(
            color: selected ? SaltColors.chip : null,
            border: const Border(top: BorderSide(color: SaltColors.hairline)),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
          child: Row(
            children: [
              SizedBox(
                width: 20,
                child: selected
                    ? const Icon(
                        FLucideIcons.check,
                        size: 15,
                        color: SaltColors.maroon,
                      )
                    : null,
              ),
              // The source, the rank and the calories stand beside the name,
              // under one too long to share a line. A typed food is no USDA
              // answer: its chip stands there instead.
              Expanded(
                child: Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 8,
                  runSpacing: 4,
                  children: [
                    name,
                    if (candidate.isTyped)
                      sourceChip(candidate.dataType)
                    else
                      Text(
                        [
                          if (words != null) candidate.description,
                          if (guess)
                            'engine guess'
                          else if (isCurrent)
                            'current'
                          else
                            candidate.dataType,
                          '${(candidate.confidence * 100).round()}%',
                          if (guess) 'not used',
                          if (candidate.kcalPer100g case final kcal?)
                            _kcalPer100gText(kcal),
                        ].join(' · '),
                        style: const TextStyle(
                          fontSize: 11,
                          color: SaltColors.muted,
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class UnitToggle extends StatelessWidget {
  const UnitToggle({
    super.key,
    required this.unit,
    required this.onChanged,
    this.units = const ['g', 'oz', 'lb'],
  });

  /// The segments, in order (a share offers the child's yield units).
  final List<String> units;
  final String unit;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    Widget seg(String u) {
      final selected = unit == u;
      return FTappable(
        selected: selected,
        // Inside the segment, which the row clips, in the row's own colours.
        focusedOutlineStyle: .delta(
          color: selected ? Colors.white : SaltColors.maroon,
          spacing: -3,
        ),
        onPress: () => onChanged(u),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
          color: selected ? SaltColors.maroon : Colors.transparent,
          child: Text(
            u,
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
              color: selected ? Colors.white : SaltColors.muted,
            ),
          ),
        ),
      );
    }

    return ClipRRect(
      borderRadius: BorderRadius.circular(8),
      child: Container(
        decoration: BoxDecoration(
          border: Border.all(color: SaltColors.hairline),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [for (final u in units) seg(u)],
        ),
      ),
    );
  }
}
