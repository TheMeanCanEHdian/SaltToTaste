import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:forui/forui.dart';

import 'package:salt_app/core/api/nutrition_repository.dart';
import 'package:salt_app/core/widgets/salt_badge.dart';
import 'package:salt_app/core/theme/salt_theme.dart';
import 'package:salt_app/features/nutrition/nutrition_cubit.dart';
import 'package:salt_app/features/nutrition/recipe_fix_panel.dart';
import 'package:salt_app/features/nutrition/review_sheet.dart';

/// The nutrition panel for a recipe detail page (approved P6 design): a
/// classic black-on-white FDA facts label with the app-palette match badge
/// and empty/stale/error states around it. Admin-only actions (compute,
/// recompute) are hidden for members; the server enforces regardless.
class NutritionPanel extends StatelessWidget {
  const NutritionPanel({
    super.key,
    required this.isAdmin,
    this.badgeFirst = false,
    this.startExpanded = true,
    this.parent,
  });

  final bool isAdmin;

  /// The recipe, as its review sheet's recipe fix panel names it (v41).
  final ReviewParent? parent;

  /// Mobile layout: the match badge renders ABOVE the label so the
  /// transparency cue is seen before the numbers (approved P6 design);
  /// the wide right rail keeps it below.
  final bool badgeFirst;

  /// Whether the facts label opens expanded. Recipes with a hero image start
  /// collapsed (calories-and-above) so the image and the facts don't compete.
  final bool startExpanded;

  @override
  Widget build(BuildContext context) {
    final state = context.watch<NutritionCubit>().state;
    if (state.loading) {
      return const SizedBox.shrink();
    }
    final nutrition = state.nutrition;
    if (nutrition == null || !nutrition.exists) {
      // Members don't get an empty placeholder — only admins see the compute
      // box; for everyone else the panel takes no space at all.
      return isAdmin
          ? _EmptyState(isAdmin: isAdmin, state: state)
          : const SizedBox.shrink();
    }
    final nothing = nothingCounted(nutrition);
    final badge = _MatchBadge(
      nutrition: nutrition,
      isAdmin: isAdmin,
      fullWidth: badgeFirst,
      parent: parent,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (nutrition.status == 'stale')
          _StaleBanner(state: state, isAdmin: isAdmin),
        if (badgeFirst) ...[badge, const SizedBox(height: 10)],
        // A label that counted nothing (Run 095 U1) draws the note in the
        // label's place, faded the same way when stale.
        Opacity(
          opacity: nutrition.status == 'stale' ? 0.55 : 1,
          child: nothing
              ? _NothingToCount(isAdmin: isAdmin)
              : _FdaLabel(
                  nutrition: nutrition,
                  initiallyExpanded: startExpanded,
                ),
        ),
        const SizedBox(height: 10),
        if (!badgeFirst) ...[badge, const SizedBox(height: 4)],
        // Nothing was computed from USDA when nothing was counted.
        if (!nothing)
          Text(
            labelMarkStrings(nutrition).source,
            style: const TextStyle(fontSize: 11.5, color: SaltColors.muted),
          ),
        // The child recipes the totals read (v41), for members too.
        if (includesLine(nutrition) case final includes?)
          Text(
            includes,
            style: const TextStyle(fontSize: 11, color: SaltColors.muted),
          ),
        // What the dish is served with (v52, rule SW): not counted, and
        // never a Partial line — the recipe reads complete without it.
        for (final line in servedWithLines(nutrition))
          Text(
            line,
            style: const TextStyle(fontSize: 11, color: SaltColors.muted),
          ),
        if (state.error != null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              state.error!,
              style: const TextStyle(
                fontSize: 12.5,
                color: SaltColors.errInk,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
      ],
    );
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState({required this.isAdmin, required this.state});

  final bool isAdmin;
  final NutritionState state;

  @override
  Widget build(BuildContext context) {
    return _EmptyBox(
      children: [
        const Text(
          'No nutrition data yet',
          style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 6),
        Text(
          isAdmin
              ? 'Match ingredients against USDA FoodData Central to '
                    'build the label.'
              : 'Nutrition has not been computed for this recipe yet.',
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 13, color: SaltColors.muted),
        ),
        if (isAdmin) ...[
          const SizedBox(height: 12),
          FButton(
            mainAxisSize: MainAxisSize.min,
            onPress: state.computing
                ? null
                : () => context.read<NutritionCubit>().compute(),
            prefix: state.computing
                ? const SizedBox(
                    width: 14,
                    height: 14,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Colors.white,
                    ),
                  )
                : const Icon(FLucideIcons.zap, size: 17),
            child: Text(state.computing ? 'Computing…' : 'Compute'),
          ),
          const SizedBox(height: 8),
          const Text(
            "Uses the server's FDC key · cached ingredients are free",
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 11.5, color: SaltColors.muted),
          ),
        ],
        if (state.error != null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              state.error!,
              style: const TextStyle(
                fontSize: 12.5,
                color: SaltColors.errInk,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
      ],
    );
  }
}

/// The empty states' box: panel fill, hairline border, radius 12, a
/// centered column (the mockup's empty-panel; no extra heading — the narrow
/// layout already titles the section).
class _EmptyBox extends StatelessWidget {
  const _EmptyBox({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
      decoration: BoxDecoration(
        color: SaltColors.panel,
        border: Border.all(color: SaltColors.hairline),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: children,
      ),
    );
  }
}

/// Whether a computed label counted nothing (Run 095 U1): it exists, needs
/// no review (every line matched, none low-confidence), weighed exactly 0 g
/// and holds no per-serving value. Tacos Dorados (five toppings with no
/// amount), Thai-Style Grilled Chicken (one equipment line), Best Baked
/// Potatoes and Latin Flan (no ingredient lines). A label never computed
/// (`none`), one that counted something, and one that needs review (the
/// partial 0 g homemade-ricotta-cheese, cold-brew-coffee-concentrate and
/// sourdough-starter) are not.
bool nothingCounted(RecipeNutrition nutrition) =>
    nutrition.exists &&
    !nutrition.needsReview &&
    nutrition.totalGrams == 0 &&
    nutrition.perServing.isEmpty;

/// The note drawn in place of a label that counted nothing (Run 095 U1, the
/// approved mockup docs/mockups/u1-nothing-counted.html, option A): the
/// empty state's box, its heading and sentence; admins also read what to do,
/// under a hairline.
class _NothingToCount extends StatelessWidget {
  const _NothingToCount({required this.isAdmin});

  final bool isAdmin;

  @override
  Widget build(BuildContext context) {
    return _EmptyBox(
      children: [
        const Text(
          'Nothing to count',
          style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 6),
        const Text(
          'This recipe’s ingredient list has nothing the label can count, so '
          'there is no nutrition label.',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 13, color: SaltColors.muted),
        ),
        if (isAdmin)
          Container(
            width: double.infinity,
            margin: const EdgeInsets.only(top: 10),
            padding: const EdgeInsets.only(top: 10),
            decoration: const BoxDecoration(
              border: Border(top: BorderSide(color: SaltColors.hairline)),
            ),
            child: const Text(
              'The list looks incomplete. Add the ingredients and their '
              'amounts with Edit, then Recompute.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 13, color: SaltColors.muted),
            ),
          ),
      ],
    );
  }
}

/// The stale banner's words, by the server's `stale_reason` (v28, Run 058
/// S15): a decision waiting on USDA is not an ingredients change, and a
/// Recompute retries the request rather than re-reading the lines; a
/// compute that has not reached its totals (v29, `interrupted`: one still
/// running, or a restart mid-compute — the server reads both as one) is
/// neither.
String staleBannerText(String? reason) => switch (reason) {
  'underived' =>
    'A decision is waiting on USDA: these totals do not include it yet.',
  'interrupted' =>
    'A compute is in progress or was interrupted: these totals may not '
        'count every line.',
  _ => 'Ingredients changed since this was computed.',
};

class _StaleBanner extends StatelessWidget {
  const _StaleBanner({required this.state, required this.isAdmin});

  final NutritionState state;
  final bool isAdmin;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.fromLTRB(12, 9, 12, 9),
      decoration: BoxDecoration(
        color: SaltColors.warnBg,
        borderRadius: BorderRadius.circular(9),
      ),
      child: Row(
        children: [
          const Icon(
            FLucideIcons.triangleAlert,
            size: 16,
            color: SaltColors.warnInk,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              staleBannerText(state.nutrition?.staleReason),
              style: const TextStyle(
                fontSize: 12.5,
                color: SaltColors.warnInk,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          if (isAdmin)
            FButton(
              variant: FButtonVariant.ghost,
              mainAxisSize: MainAxisSize.min,
              onPress: state.computing
                  ? null
                  : () => context.read<NutritionCubit>().compute(),
              child: Text(state.computing ? 'Computing…' : 'Recompute'),
            ),
        ],
      ),
    );
  }
}

/// The label's provenance line (v41, the copy sheet): every child recipe
/// the totals read, with its flag; null when none. Another host's section
/// names its host (v44); an own section reads its bare title.
String? includesLine(RecipeNutrition nutrition) {
  final includes = nutrition.includes;
  if (includes.isEmpty) {
    return null;
  }
  final n = includes.length;
  final titles = [
    for (final child in includes)
      switch ((child.hostTitle, child.flag)) {
        (null, null) => child.title,
        (null, final flag?) => '${child.title} ($flag)',
        (final host?, null) => '${child.title} (a section of $host)',
        (final host?, final flag?) =>
          '${child.title} (a section of $host; $flag)',
      },
  ].join(', ');
  return 'Includes $n ${n == 1 ? 'recipe' : 'recipes'}: $titles';
}

/// The label's served-with lines (v52, rule SW; the approved copy
/// docs/mockups/v51-references-copy.html §4): one per reference the dish
/// is served with, never a [partialLines] line.
List<String> servedWithLines(RecipeNutrition nutrition) => [
  for (final served in nutrition.servedWith)
    'Served with ${served.name} — not counted.',
];

/// The label's partial lines (v41, the copy sheet; A4's reasons): each
/// reference line that keeps the totals from being whole, and why.
List<String> partialLines(RecipeNutrition nutrition) => [
  for (final line in nutrition.partial)
    switch (line.kind) {
      'child_partial' =>
        'Partial: ${line.title} is partial (${line.matched} of '
            '${line.total} lines).',
      'not_routed' =>
        'Partial: ${line.name} is not counted (${switch (line.reason) {
          'section' => 'its section has no totals yet',
          'served_with' => 'served with it, not made from it',
          // v103 U13: a section line naming its own host (v47).
          'self' => 'it names its own recipe',
          'no_amount' => 'no amount on the line',
          'no_share' => 'no share the yield can read',
          'no_ingredients' => 'its section lists no ingredients',
          final other => other ?? 'not counted',
        }}).',
      _ => 'Partial: ${line.name} is not counted (no recipe chosen).',
    },
];

class _MatchBadge extends StatelessWidget {
  const _MatchBadge({
    required this.nutrition,
    required this.isAdmin,
    this.fullWidth = false,
    this.parent,
  });

  final RecipeNutrition nutrition;
  final bool isAdmin;
  final ReviewParent? parent;

  /// Mobile: the badge stretches with the chevron pushed to the far edge
  /// (approved design); the rail keeps it intrinsic.
  final bool fullWidth;

  @override
  Widget build(BuildContext context) {
    final complete = !nutrition.needsReview;
    var label =
        '${nutrition.matchedCount}/${nutrition.totalCount} '
        'ingredients matched';
    if (nutrition.matchedCount >= nutrition.totalCount &&
        nutrition.lowConfidence > 0) {
      label = '$label — ${nutrition.lowConfidence} low-confidence — review';
    } else if (!complete) {
      label = '$label — review';
    }
    if (nutrition.noAmountCount > 0) {
      // No-break spaces: these words stay together where the label wraps.
      label =
          '$label · ${nutrition.noAmountCount}\u00A0with\u00A0no\u00A0amount';
    }
    // Run 095 U1: a label that counted nothing is not a green result — the
    // same words, grey with an "i".
    final nothing = nothingCounted(nutrition);
    final badge = SaltBadge(
      label,
      tone: nothing
          ? SaltBadgeTone.neutral
          : complete
          ? SaltBadgeTone.ok
          : SaltBadgeTone.warn,
      icon: nothing
          ? FLucideIcons.info
          : complete
          ? FLucideIcons.circleCheck
          : FLucideIcons.triangleAlert,
      onTap: () => showReviewSheet(context, isAdmin: isAdmin, parent: parent),
      semanticHint: 'Opens ingredient review',
      expand: fullWidth,
    );
    // The parent Column stretches; the intrinsic (rail) pill must be left-
    // aligned so it hugs its label instead of spanning the whole column. The
    // fullWidth variant fills by design.
    return fullWidth
        ? badge
        : Align(alignment: Alignment.centerLeft, child: badge);
  }
}

/// The classic FDA facts panel. Deliberately black-on-white regardless of
/// app theme — the regulation label IS the design (approved mockup).
///
/// Collapsible: everything below the big Calories row (the %DV heading, the
/// nutrient rows, the vitamin block, and the footnote) folds behind an
/// in-label toggle bar so the panel can shrink to "calories and above". It
/// starts expanded and the choice is per-view only (not persisted).
class _FdaLabel extends StatefulWidget {
  const _FdaLabel({required this.nutrition, this.initiallyExpanded = true});

  final RecipeNutrition nutrition;

  /// Whether the fold starts open. Driven by the caller (collapsed when the
  /// recipe has a hero image).
  final bool initiallyExpanded;

  @override
  State<_FdaLabel> createState() => _FdaLabelState();
}

class _FdaLabelState extends State<_FdaLabel>
    with SingleTickerProviderStateMixin {
  late bool _expanded = widget.initiallyExpanded;

  // Drives the FCollapsible fold: 1 = fully open, 0 = clipped to nothing.
  // Built in initState, not lazily: a label with no detail nutrient never
  // reads them, and a first read in dispose would look up the deactivated
  // context for its ticker (a debug-mode throw).
  late final AnimationController _foldController;
  late final CurvedAnimation _fold;

  @override
  void initState() {
    super.initState();
    _foldController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 200),
      value: _expanded ? 1 : 0,
    );
    _fold = CurvedAnimation(parent: _foldController, curve: Curves.easeInOut);
  }

  @override
  void dispose() {
    _fold.dispose();
    _foldController.dispose();
    super.dispose();
  }

  void _toggle() {
    setState(() => _expanded = !_expanded);
    if (_expanded) {
      _foldController.forward();
    } else {
      _foldController.reverse();
    }
  }

  RecipeNutrition get nutrition => widget.nutrition;

  // The nutrients that live in the collapsible region; when the recipe has
  // none of them there is nothing to fold, so the toggle bar is omitted.
  static const List<String> _detailKeys = [
    'fat',
    'saturated',
    'trans',
    'cholesterol',
    'sodium',
    'carbs',
    'fiber',
    'sugars',
    'sugars_added',
    'protein',
    'vitamin_d',
    'calcium',
    'iron',
    'potassium',
  ];

  bool get _hasDetails =>
      _detailKeys.any((k) => nutrition.perServing[k] != null);

  // Arimo: metric-compatible Arial/Helvetica for the regulation label
  // look (bundled so it renders in the offline build).
  static const TextStyle _base = TextStyle(
    color: Colors.black,
    fontSize: 12.5,
    height: 1.35,
    fontFamily: 'Arimo',
  );

  NutrientValue? _n(String key) => nutrition.perServing[key];

  String _amount(NutrientValue? value, {int decimals = 0}) {
    if (value == null) {
      return '—';
    }
    final rounded = decimals == 0
        ? value.amount.round().toString()
        : value.amount.toStringAsFixed(decimals);
    return '$rounded${value.unit == 'kcal' ? '' : value.unit}';
  }

  String _dv(NutrientValue? value) =>
      value?.dvPercent == null ? '' : '${value!.dvPercent!.round()}%';

  @override
  Widget build(BuildContext context) {
    final calories = _n('energy');
    final top = yieldLabelStrings(nutrition);
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border.all(color: Colors.black, width: 1.5),
      ),
      child: DefaultTextStyle(
        style: _base,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Semantics(
              header: true,
              child: const Text(
                'Nutrition Facts',
                style: TextStyle(
                  color: Colors.black,
                  fontSize: 26,
                  fontWeight: FontWeight.w900,
                  height: 1.05,
                  fontFamily: 'Arimo',
                ),
              ),
            ),
            if (top.header case final header?) Text(header, style: _base),
            if (top.grey case final grey?)
              Padding(
                padding: const EdgeInsets.only(top: 2, bottom: 3),
                child: Text(
                  grey,
                  style: const TextStyle(
                    color: Color(0xFF333333),
                    fontSize: 11,
                  ),
                ),
              ),
            if (top.size case final size?)
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text(
                    'Serving size',
                    style: TextStyle(
                      color: Colors.black,
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  // Flexible: a size too wide for the row ('1 loaf (1206g)'
                  // on a narrow label, or at a large text scale) wraps
                  // against the right edge instead of overflowing.
                  Flexible(
                    child: Text(
                      size,
                      textAlign: TextAlign.right,
                      style: const TextStyle(
                        color: Colors.black,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
            const _Rule(8),
            Text(
              top.amount,
              style: const TextStyle(
                color: Colors.black,
                fontSize: 10.5,
                fontWeight: FontWeight.w700,
              ),
            ),
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                // Flexible: with no room for both, the word gives way (an
                // ellipsis) and the figure stays whole.
                const Flexible(
                  child: Text(
                    'Calories',
                    maxLines: 1,
                    softWrap: false,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: Colors.black,
                      fontSize: 21,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                ),
                Text(
                  calories == null ? '—' : '${calories.amount.round()}',
                  style: const TextStyle(
                    color: Colors.black,
                    fontSize: 30,
                    fontWeight: FontWeight.w900,
                    height: 1,
                  ),
                ),
              ],
            ),
            // Which part the number leaves out (v41), above the fold so a
            // collapsed label still says it.
            for (final line in partialLines(widget.nutrition))
              Container(
                margin: const EdgeInsets.only(top: 4),
                padding: const EdgeInsets.only(top: 3),
                decoration: const BoxDecoration(
                  border: Border(top: BorderSide(color: Colors.black)),
                ),
                child: Text(
                  line,
                  style: const TextStyle(color: Colors.black, fontSize: 11),
                ),
              ),
            if (_hasDetails) ...[
              // FCollapsible clips the detail region as its value lerps 0→1;
              // at 0 it also drops the hidden rows from semantics and focus.
              AnimatedBuilder(
                animation: _fold,
                builder: (context, child) =>
                    FCollapsible(value: _fold.value, child: child!),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: _details(),
                ),
              ),
              const SizedBox(height: 8),
              _ToggleBar(expanded: _expanded, onTap: _toggle),
            ],
          ],
        ),
      ),
    );
  }

  /// The collapsible region: the %DV heading down through the footnote. Kept
  /// out of [build] so the calories-and-above header stays readable at a
  /// glance and the fold point is unambiguous.
  List<Widget> _details() {
    // v132 (batch PB3): the line strings, marks and footnotes, once a build.
    final marks = labelMarkStrings(nutrition);
    return [
      const _Rule(4),
      const Align(
        alignment: Alignment.centerRight,
        child: Text(
          '% Daily Value*',
          style: TextStyle(
            color: Colors.black,
            fontSize: 10.5,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
      _row(marks.lines, 'fat', bold: true),
      _row(marks.lines, 'saturated', indent: 1),
      _row(marks.lines, 'trans', indent: 1, italicName: true),
      _row(marks.lines, 'cholesterol', bold: true),
      _row(marks.lines, 'sodium', bold: true),
      _row(marks.lines, 'carbs', bold: true),
      _row(marks.lines, 'fiber', indent: 1),
      _row(marks.lines, 'sugars', indent: 1),
      _includesRow(_n('sugars_added')),
      _row(marks.lines, 'protein', bold: true),
      const _Rule(8),
      _row(marks.lines, 'vitamin_d'),
      _row(marks.lines, 'calcium'),
      _row(marks.lines, 'iron'),
      _row(marks.lines, 'potassium'),
      const _Rule(4),
      const Padding(
        padding: EdgeInsets.only(top: 4),
        child: Text(
          '* The % Daily Value tells you how much a nutrient in a '
          'serving contributes to a daily diet. 2,000 calories a day '
          'is used for general nutrition advice.',
          style: TextStyle(color: Colors.black, fontSize: 9.5),
        ),
      ),
      // v132 (batch PB3): the marks' footnote lines (4A), in the fold (5A).
      for (final line in marks.footnotes)
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Text(
            line,
            style: const TextStyle(color: Colors.black, fontSize: 9.5),
          ),
        ),
    ];
  }

  Widget _row(
    Map<String, ({String amount, String dv, String? spoken})> marks,
    String key, {
    bool bold = false,
    bool italicName = false,
    int indent = 0,
  }) {
    final mark = marks[key];
    if (mark == null) {
      return const SizedBox.shrink();
    }
    final name = labelLines.firstWhere((line) => line.key == key).name;
    // The regulation label italicizes only the word "Trans".
    final TextSpan nameSpan;
    if (italicName && name.startsWith('Trans ')) {
      nameSpan = TextSpan(
        text: 'Trans',
        style: const TextStyle(fontStyle: FontStyle.italic),
        children: [
          TextSpan(
            text: name.substring('Trans'.length),
            style: const TextStyle(fontStyle: FontStyle.normal),
          ),
        ],
      );
    } else {
      nameSpan = TextSpan(
        text: name,
        style: TextStyle(
          fontStyle: italicName ? FontStyle.italic : FontStyle.normal,
        ),
      );
    }
    return _rowShell(
      indent: indent,
      name: TextSpan(
        style: TextStyle(
          color: Colors.black,
          fontSize: 12.5,
          fontWeight: bold ? FontWeight.w700 : FontWeight.w400,
        ),
        children: [
          nameSpan,
          TextSpan(
            text: ' ${mark.amount}',
            style: const TextStyle(
              fontWeight: FontWeight.w400,
              fontStyle: FontStyle.normal,
            ),
          ),
        ],
      ),
      dv: mark.dv,
      spoken: mark.spoken,
    );
  }

  /// The FDA's "Includes Xg Added Sugars" phrasing.
  Widget _includesRow(NutrientValue? value) {
    if (value == null) {
      return const SizedBox.shrink();
    }
    return _rowShell(
      indent: 2,
      name: TextSpan(
        text: 'Includes ${_amount(value, decimals: 1)} Added Sugars',
        style: const TextStyle(color: Colors.black, fontSize: 12.5),
      ),
      dv: _dv(value),
    );
  }

  Widget _rowShell({
    required int indent,
    required TextSpan name,
    required String dv,
    String? spoken,
  }) {
    return Container(
      padding: EdgeInsets.only(left: indent * 14.0, top: 2, bottom: 2),
      decoration: const BoxDecoration(
        border: Border(top: BorderSide(color: Colors.black)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // v132 (PB3, 4A): a "≥" line speaks "{name}, at least {amount}
          // {unit word}" — the name and the amount, one label.
          Expanded(
            child: spoken == null
                ? Text.rich(name)
                : Semantics(
                    label: spoken,
                    excludeSemantics: true,
                    child: Text.rich(name),
                  ),
          ),
          const SizedBox(width: 8),
          // Fixed right-aligned column so every %DV lines up flush under the
          // "% Daily Value*" heading (the FDA label convention). 44 px at
          // text scale 1, growing with a larger one (never under 44 px): the
          // figure scales with the text, and in a fixed 44 px cell it broke
          // over two lines ("258" / "%") from text scale 1.5, every two-digit
          // figure at 2. The name cell beside it gives up the width.
          SizedBox(
            width:
                44 * math.max(1.0, MediaQuery.textScalerOf(context).scale(1)),
            child: Text(
              dv,
              textAlign: TextAlign.right,
              style: const TextStyle(
                color: Colors.black,
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// The in-label collapse control: a full-width bar with a top rule (matching
/// the regulation row dividers) that folds the label to calories-and-above.
///
/// Built on [FTappable] (the Forui primitive [FButton] itself is built on)
/// rather than a themed button, so it carries Forui's focus/hover/keyboard
/// behaviour and button+expanded semantics while the child keeps the strict
/// black-on-white facts styling — the regulation label IS the design.
class _ToggleBar extends StatelessWidget {
  const _ToggleBar({required this.expanded, required this.onTap});

  final bool expanded;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    // The label sits inside the detail page's SelectionArea; the bar is a
    // control, not selectable prose, so opt it out (matches the page's other
    // buttons and stops the I-beam cursor / text selection over its label).
    return SelectionContainer.disabled(
      child: FTappable(
        onPress: onTap,
        semanticsExpanded: expanded,
        builder: (context, states, child) => DecoratedBox(
          decoration: BoxDecoration(
            // Monochrome hover tint keeps the black-on-white aesthetic intact.
            color: states.contains(FTappableVariant.hovered)
                ? const Color(0x0A000000)
                : null,
            border: const Border(top: BorderSide(color: Colors.black)),
          ),
          child: child,
        ),
        child: MouseRegion(
          // FTappable defers the cursor by default; a control should show the
          // pointer like the app's FButtons do.
          cursor: SystemMouseCursors.click,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                // Flexible: a bar narrower than its words wraps them.
                Flexible(
                  child: Text(
                    expanded ? 'Hide details' : 'Full nutrition facts',
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      color: Colors.black,
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      fontFamily: 'Arimo',
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                Icon(
                  expanded ? FLucideIcons.chevronUp : FLucideIcons.chevronDown,
                  size: 15,
                  color: Colors.black,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Rule extends StatelessWidget {
  const _Rule(this.thickness);

  final double thickness;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: thickness,
      color: Colors.black,
      margin: const EdgeInsets.symmetric(vertical: 4),
    );
  }
}

/// The label's top block (v128, rule W of the approved per-loaf label),
/// from the nutrition body alone: the header (null without a basis), the
/// grey line naming the yield of a per-batch label, the serving size (null
/// exactly when the label draws no row: no grams or no basis), and the
/// amount heading. b = the basis, u = `basis_unit`, w = `yield_words`.
/// A volume container — a cup or a jar — prints the unit alone, no grams
/// (Run 095 U3, the owner's "Unit only" of 2026-12-04): the grams are the
/// summed raw ingredient weights before any cook-down, which read as a
/// wrong density beside a volume.
({String? header, String? grey, String? size, String amount}) yieldLabelStrings(
  RecipeNutrition nutrition,
) {
  final b = nutrition.servingBasis;
  final u = nutrition.basisUnit;
  final w = nutrition.yieldWords;
  final g = nutrition.totalGrams;
  return (
    header: b == null
        ? null
        : u == null
        ? 'Per serving · serves $b'
        : nutrition.perBatch
        ? 'Per $u'
        : 'Per $u · makes $w',
    grey: nutrition.perBatch && w != null ? 'The recipe makes $w.' : null,
    size: g == null || b == null || b <= 0
        ? null
        : u == null
        ? '${(g / b).round()}g'
        : u == 'cup' || u == 'jar'
        ? '1 $u'
        : '1 $u (${(g / b).round()}g)',
    amount: 'Amount per ${u ?? 'serving'}',
  );
}

/// The label's 13 nutrient lines in its order (v132, batch PB3): the name
/// each draws and the places its amount prints to.
const labelLines = <({String key, String name, int decimals})>[
  (key: 'fat', name: 'Total Fat', decimals: 1),
  (key: 'saturated', name: 'Saturated Fat', decimals: 1),
  (key: 'trans', name: 'Trans Fat', decimals: 1),
  (key: 'cholesterol', name: 'Cholesterol', decimals: 0),
  (key: 'sodium', name: 'Sodium', decimals: 0),
  (key: 'carbs', name: 'Total Carbohydrate', decimals: 1),
  (key: 'fiber', name: 'Dietary Fiber', decimals: 1),
  (key: 'sugars', name: 'Total Sugars', decimals: 1),
  (key: 'protein', name: 'Protein', decimals: 1),
  (key: 'vitamin_d', name: 'Vitamin D', decimals: 1),
  (key: 'calcium', name: 'Calcium', decimals: 0),
  (key: 'iron', name: 'Iron', decimals: 1),
  (key: 'potassium', name: 'Potassium', decimals: 0),
];

/// The approved page's cutoff (v132, PB3, 1A: "The cutoff (a quarter) is one
/// constant"): a line is marked when ingredients that list no amount make up
/// at least this share of its base (`unread_share`).
const labelMarkCutoff = 0.25;

/// The spoken unit word of a marked line (4A's "at least 4.1 grams"; mg and
/// µg as ruled, Q1), and of the typed-food form's boxes.
const spokenUnits = {'g': 'grams', 'mg': 'milligrams', 'µg': 'micrograms'};

/// The label-line marks the owner approved on 2026-11-23 (v132, batch PB3;
/// docs/mockups/label-line-marks.html), from the nutrition body alone: per
/// drawn line its amount text, % text and spoken label (a "≥" line only) —
/// a marked line that prints zero reads "not known" with no % (3A), another
/// "≥" before its amount (4A); the footnote lines below the label's own; and
/// the source line under the label (2A: one sentence when any line borrows a
/// similar food's figure; since v140, 2026-12-11, the owner's ruling: only a
/// line that prints a number counts — a "not known" line that borrowed one
/// does not; since 2026-12-22 it names the package labels too when the
/// figures hold an amount typed from one).
({
  Map<String, ({String amount, String dv, String? spoken})> lines,
  List<String> footnotes,
  String source,
})
labelMarkStrings(RecipeNutrition nutrition) {
  final lines = <String, ({String amount, String dv, String? spoken})>{};
  var ge = false;
  var notKnown = false;
  var filled = false;
  for (final (:key, :name, :decimals) in labelLines) {
    final value = nutrition.perServing[key];
    if (value == null) continue;
    final printed = decimals == 0
        ? value.amount.round().toString()
        : value.amount.toStringAsFixed(decimals);
    final unit = value.unit == 'kcal' ? '' : value.unit;
    final dv = value.dvPercent == null ? '' : '${value.dvPercent!.round()}%';
    if (value.unreadShare < labelMarkCutoff) {
      filled = filled || value.filledShare > 0;
      lines[key] = (amount: '$printed$unit', dv: dv, spoken: null);
    } else if (double.parse(printed) == 0) {
      notKnown = true;
      lines[key] = (amount: 'not known', dv: '', spoken: null);
    } else {
      filled = filled || value.filledShare > 0;
      ge = true;
      lines[key] = (
        amount: '≥$printed$unit',
        dv: dv,
        spoken: '$name, at least $printed ${spokenUnits[value.unit] ?? unit}',
      );
    }
  }
  final source = nutrition.typedFigures
      ? 'Computed from USDA FoodData Central and figures typed from package '
            'labels'
      : 'Computed from USDA FoodData Central';
  return (
    lines: lines,
    footnotes: [
      if (ge)
        '≥ Some ingredients list no amount of this nutrient, so the real '
            'amount may be higher.',
      if (notKnown)
        'not known: too many ingredients list no amount of this nutrient '
            'to give one.',
    ],
    source: filled
        ? '$source. Some amounts use a similar food’s figures.'
        : source,
  );
}
