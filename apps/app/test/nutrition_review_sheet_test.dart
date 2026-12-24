// _SeededCubit overrides a method literally named `override`, which shadows
// the `@override` annotation inside that class — so those two methods can't
// carry it.
// ignore_for_file: annotate_overrides
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forui/forui.dart';

import 'package:salt_app/core/api/nutrition_repository.dart';
import 'package:salt_app/core/theme/salt_theme.dart';
import 'package:salt_app/features/nutrition/apply_to_all_strip.dart';
import 'package:salt_app/features/nutrition/nutrition_cubit.dart';
import 'package:salt_app/features/nutrition/review_sheet.dart';

/// Every override names the line it was made on: `raw` is the text of the
/// row shown at [position], so the server can refuse a write whose line
/// moved (409 line_moved). Dropping `raw` at any call site fails here.
void expectRawSent(NutritionState state, int position, String? raw) => expect(
  raw,
  state.matches!.singleWhere((m) => m.position == position).raw,
  reason: 'override($position) must send the raw it was made on',
);

/// Seeds match state and never touches the network.
class _SeededCubit extends NutritionCubit {
  _SeededCubit(NutritionState s, {String? section})
    : super(NutritionRepository(Dio()), 'slug', section: section) {
    emit(s);
  }

  /// Records every override so tests can assert WHEN a write happens.
  final List<({int position, int? fdcId, double? grams})> overrides = [];

  Future<void> loadMatches({bool force = false}) async {}

  Future<void> override(
    int position, {
    String? raw,
    int? fdcId,
    double? grams,
    bool? confirmed,
    bool? skipped,
  }) async {
    expectRawSent(state, position, raw);
    overrides.add((position: position, fdcId: fdcId, grams: grams));
  }
}

/// Simulates the real cubit's override emissions offline: on success the row
/// is rewritten (skipped/confirmed/overridden) in a fresh match list — the
/// exact state sequence `NutritionCubit.override` emits; with [failWith] set
/// it emits the failure sequence (position cleared + error in one emit).
class _FlowCubit extends _SeededCubit {
  _FlowCubit(super.s, {this.failWith});

  final String? failWith;

  Future<void> override(
    int position, {
    String? raw,
    int? fdcId,
    double? grams,
    bool? confirmed,
    bool? skipped,
  }) async {
    expectRawSent(state, position, raw);
    overrides.add((position: position, fdcId: fdcId, grams: grams));
    emit(state.copyWith(overridingPosition: position, clearError: true));
    final error = failWith;
    if (error != null) {
      emit(state.copyWith(clearOverriding: true, error: error));
      return;
    }
    final status = skipped == true
        ? 'skipped'
        : confirmed == true
        ? 'confirmed'
        : 'overridden';
    final updated = [
      for (final m in state.matches!)
        if (m.position == position)
          IngredientMatch(
            position: m.position,
            raw: m.raw,
            fdcId: fdcId ?? m.fdcId,
            description: m.description,
            dataType: m.dataType,
            confidence: m.confidence,
            grams: grams ?? m.grams,
            gramSource: m.gramSource,
            gramBasis: m.gramBasis,
            status: status,
            candidates: m.candidates,
          )
        else
          m,
    ];
    emit(state.copyWith(matches: updated, clearOverriding: true));
  }
}

/// A repository whose only live behaviour is the hand search: records what
/// was asked and answers as a LIVE search would.
class _SearchRepo extends NutritionRepository {
  _SearchRepo() : super(Dio());

  final List<
    ({
      String query,
      bool fresh,
      ({String recipe, int position, String? section})? line,
    })
  >
  searches = [];

  @override
  Future<FoodSearch> searchFoods(
    String query, {
    bool fresh = false,
    ({String recipe, int position, String? section})? line,
  }) async {
    searches.add((query: query, fresh: fresh, line: line));
    return (
      items: const [
        MatchCandidate(
          fdcId: 170931,
          description: 'Spices, pepper, black',
          dataType: 'SR Legacy',
          confidence: 1,
        ),
      ],
      query: 'spices pepper black',
      cached: !fresh,
      cachedAt: fresh
          ? DateTime.now()
          : DateTime.now().subtract(const Duration(days: 40)),
      usdaError: null,
    );
  }
}

/// Answers a LINE search as the server answers a line the matcher never
/// asks FDC for (no item, water-like, not a food) whose words were once
/// searched: nothing asked, no items, the stored answer's age.
class _NoAskRepo extends _SearchRepo {
  _NoAskRepo(this.storedAt);

  final DateTime storedAt;

  @override
  Future<FoodSearch> searchFoods(
    String query, {
    bool fresh = false,
    ({String recipe, int position, String? section})? line,
  }) async {
    searches.add((query: query, fresh: fresh, line: line));
    return (
      items: const <MatchCandidate>[],
      query: query,
      cached: true,
      cachedAt: storedAt,
      usdaError: null,
    );
  }
}

/// Records every request's URI and answers each as a live search would
/// (the shape the server sends) — the wire the panel's searches go out on.
class _WireAdapter implements HttpClientAdapter {
  final List<Uri> requests = [];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options.uri);
    return ResponseBody.fromString(
      jsonEncode({
        'items': [
          {
            'fdc_id': 170931,
            'description': 'Spices, pepper, black',
            'data_type': 'SR Legacy',
            'confidence': 1.0,
          },
        ],
        'query': 'spices pepper black',
        'cached': false,
        'cached_at': DateTime.now().toUtc().toIso8601String(),
      }),
      200,
      headers: {
        'content-type': ['application/json'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

/// Answers the apply-to-all offer offline: records the tap and emits the
/// receipt the real cubit would emit from the server's `applied` counts.
class _ApplyCubit extends _SeededCubit {
  _ApplyCubit(super.s, {super.section});

  int applies = 0;
  int dismissals = 0;

  Future<void> applyToAll() async {
    final offer = state.offer!;
    applies += 1;
    emit(state.copyWith(applying: true));
    emit(
      state.copyWith(
        applying: false,
        clearOffer: true,
        applied: (
          position: offer.position,
          recipes: offer.others,
          lines: offer.others + 3,
          failed: 0,
          completed: 0,
          completedRecipes: const [],
          raw: offer.raw,
          moved: 0,
          decided: 0,
          gone: 0,
          failedLines: 0,
          unavailable: 0,
        ),
      ),
    );
  }

  void dismissReceipt() {
    dismissals += 1;
    emit(state.copyWith(clearApplied: true));
  }
}

// Match rows shaped like the real stored ingredient_matches for Acquacotta
// (nutrition is DB-only — never in the YAML corpus).
const _matches = <IngredientMatch>[
  IngredientMatch(
    position: 0,
    raw: '1 large onion, chopped coarse',
    fdcId: 1,
    description: 'Onions, red, raw',
    dataType: 'Foundation',
    confidence: 0.51,
    grams: 110,
    gramSource: 'piece',
    status: 'auto',
  ),
  IngredientMatch(
    position: 7,
    raw: '8 cups chicken broth',
    fdcId: 4,
    description: 'Soup, chicken broth cubes, dry',
    dataType: 'SR Legacy',
    confidence: 0.88,
    grams: 1893,
    gramSource: 'density',
    status: 'auto',
  ),
  IngredientMatch(
    position: 8,
    raw: '1 fennel bulb, cut into 1/2-inch pieces',
    fdcId: 3,
    description: 'Fennel, bulb, raw',
    dataType: 'Foundation',
    confidence: 1,
    status: 'auto',
  ),
  IngredientMatch(
    position: 10,
    raw: '1 small head escarole (10 oz), cut up',
    fdcId: 2,
    description: 'Cottage cheese, full fat, curd',
    dataType: 'Foundation',
    confidence: 0.34,
    grams: 283,
    gramSource: 'weight',
    gramBasis: 'from 10 oz',
    status: 'auto',
    candidates: [
      MatchCandidate(
        fdcId: 99,
        description: 'Escarole, cooked, boiled, drained',
        dataType: 'Foundation',
        confidence: 0.74,
      ),
    ],
  ),
  IngredientMatch(
    position: 5,
    raw: 'Salt and pepper',
    fdcId: 5,
    description: 'Peppers, sweet, green, cooked, boiled',
    dataType: 'SR Legacy',
    confidence: 0.47,
    status: 'skipped',
  ),
];

NutritionState _state() => NutritionState(
  loading: false,
  nutrition: RecipeNutrition.fromJson(const {
    'status': 'partial',
    'serving_basis': 8,
    'matched_count': 3,
    'total_count': 5,
    'low_confidence': 1,
    'per_serving': {
      'energy': {'label': 'Calories', 'amount': 100, 'unit': 'kcal'},
    },
  }),
  matches: _matches,
);

void main() {
  Future<_SeededCubit> open(
    WidgetTester tester, {
    bool isAdmin = true,
    _SeededCubit? seeded,
  }) async {
    tester.view.physicalSize = const Size(1000, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final cubit = seeded ?? _SeededCubit(_state());
    await tester.pumpWidget(
      MaterialApp(
        theme: buildMaterialTheme(buildForuiTheme()),
        // FTheme must wrap the Navigator so pushed dialogs/sheets inherit the
        // Forui accessibility scope too.
        builder: (context, child) =>
            FTheme(data: buildForuiTheme(), child: child!),
        home: BlocProvider<NutritionCubit>.value(
          value: cubit,
          child: Builder(
            builder: (ctx) => Scaffold(
              body: Center(
                child: FButton(
                  onPress: () => showReviewSheet(ctx, isAdmin: isAdmin),
                  child: const Text('open'),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    return cubit;
  }

  testWidgets("v144: the header's compute date is the viewer's local day", (
    tester,
  ) async {
    // Half an hour after and half an hour before midnight UTC: in every zone
    // but UTC's own, one of the two is another day than the wire's.
    for (final wire in const [
      '2026-12-12T00:30:00.000000Z',
      '2026-12-12T23:30:00.000000Z',
    ]) {
      final local = DateTime.parse(wire).toLocal();
      String two(int v) => v.toString().padLeft(2, '0');
      await tester.pumpWidget(const SizedBox.shrink());
      await open(
        tester,
        seeded: _SeededCubit(
          _state().copyWith(
            nutrition: RecipeNutrition.fromJson({
              'status': 'partial',
              'serving_basis': 8,
              'matched_count': 3,
              'total_count': 5,
              'computed_at': wire,
            }),
          ),
        ),
      );
      expect(
        find.textContaining(
          'computed ${local.year}-${two(local.month)}-${two(local.day)}',
        ),
        findsOneWidget,
        reason: wire,
      );
    }
  });

  testWidgets('list groups lines by their real bucket', (tester) async {
    await open(tester);
    expect(find.text('Ingredient matches'), findsOneWidget);
    expect(find.text('Needs your attention'), findsOneWidget);
    expect(find.text('Counted — looks good'), findsOneWidget);
    expect(find.text('Skipped'), findsOneWidget);
    // The attention group is open by default; its badges show.
    expect(find.text('check match'), findsOneWidget); // escarole
    expect(find.text('no amount'), findsOneWidget); // fennel
    // The gram basis is surfaced so an estimate can be sanity-checked.
    expect(find.textContaining('amount: from 10 oz'), findsOneWidget);
    // Counted collapses when there is attention — nothing counted showing yet.
    expect(find.text('counted'), findsNothing);
    // Expanding it reveals the counted rows.
    await tester.tap(find.text('Counted — looks good'));
    await tester.pumpAndSettle();
    expect(find.text('counted'), findsNWidgets(2)); // onion + broth
    expect(find.text('1 large onion, chopped coarse'), findsOneWidget);
  });

  testWidgets('fix panel shows current match, a real alternative, and a '
      'unit-converting amount', (tester) async {
    await open(tester);
    // Escarole is the only "check" line, so this label is unique.
    await tester.tap(find.text('Fix match & amount'));
    await tester.pumpAndSettle();

    expect(find.text('Change the match & set the amount'), findsOneWidget);
    // The current match is always shown (the bug fix), as a candidate.
    expect(find.text('Cottage cheese, full fat, curd'), findsOneWidget);
    // The real API alternative is offered.
    expect(find.text('Escarole, cooked, boiled, drained'), findsOneWidget);
    // Amount field + the manual USDA search field.
    expect(find.byType(FTextField), findsNWidgets(2));
    expect(find.text('Search'), findsOneWidget);
    expect(find.text('Save match & amount'), findsOneWidget);

    // Switching to oz surfaces a live gram conversion. Scroll the tall panel
    // so the toggle sits inside the dialog's viewport before tapping.
    await tester.ensureVisible(find.text('Save match & amount'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('oz'));
    await tester.pumpAndSettle();
    expect(find.textContaining('≈'), findsOneWidget);
  });

  testWidgets('picking a candidate stages it — nothing is written until Save', (
    tester,
  ) async {
    final cubit = await open(tester);
    await tester.tap(find.text('Fix match & amount'));
    await tester.pumpAndSettle();

    // Picking the alternative must NOT write — it only stages.
    final pick = find.text('Escarole, cooked, boiled, drained');
    await tester.ensureVisible(pick);
    await tester.tap(pick);
    await tester.pumpAndSettle();
    expect(cubit.overrides, isEmpty, reason: 'a pick alone is not a write');
    // The staged pick is reflected in the UI (not yet committed).
    expect(
      find.textContaining('recalculated for the food you picked'),
      findsOneWidget,
    );

    // Save commits the staged food (amount untouched → omitted so the server
    // recalculates it for the new food).
    final save = find.text('Save match & amount');
    await tester.ensureVisible(save);
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(cubit.overrides, hasLength(1));
    expect(cubit.overrides.single.fdcId, 99); // the escarole candidate
    expect(cubit.overrides.single.grams, isNull);
  });

  testWidgets('clicking into the amount field is not a hand edit — a re-pick '
      'still lets the server recalculate', (tester) async {
    final cubit = await open(tester);
    await tester.tap(find.text('Fix match & amount'));
    await tester.pumpAndSettle();

    // Stage a different food…
    final pick = find.text('Escarole, cooked, boiled, drained');
    await tester.ensureVisible(pick);
    await tester.tap(pick);
    await tester.pumpAndSettle();

    // …then merely click into the amount box (moving the caret, no typing).
    // A TextEditingController fires its listener on selection moves too, so this
    // used to flip the "edited by hand" flag and freeze the displayed grams.
    final amountField = find.byType(FTextField).last;
    await tester.ensureVisible(amountField);
    await tester.tap(amountField);
    await tester.pumpAndSettle();

    final save = find.text('Save match & amount');
    await tester.ensureVisible(save);
    await tester.tap(save);
    await tester.pumpAndSettle();

    expect(cubit.overrides, hasLength(1));
    expect(cubit.overrides.single.fdcId, 99);
    // The key assertion: grams stays omitted so the server recomputes for the
    // newly picked food, instead of freezing the old food's displayed weight.
    expect(
      cubit.overrides.single.grams,
      isNull,
      reason: 'a bare click must not turn into a hand-set amount',
    );
  });

  testWidgets('guided mode steps worst-match-first with Back disabled at the '
      'start', (tester) async {
    await open(tester);
    expect(find.text('Guided (2)'), findsOneWidget);
    await tester.tap(find.text('Guided (2)'));
    await tester.pumpAndSettle();

    expect(find.text('Line 1 of 2'), findsOneWidget);
    // Worst confidence first → escarole (34%) leads.
    expect(find.text('1 small head escarole (10 oz), cut up'), findsOneWidget);

    final back = tester.widget<FButton>(
      find.ancestor(of: find.text('Back'), matching: find.byType(FButton)),
    );
    expect(back.onPress, isNull);
  });

  testWidgets('members get a read-only view (no actions)', (tester) async {
    await open(tester, isAdmin: false);
    expect(find.text('Needs your attention'), findsOneWidget);
    expect(find.text('Fix match & amount'), findsNothing);
    expect(find.text('Skip'), findsNothing);
  });

  testWidgets('guided skip advances by the list shrink alone (review B6)', (
    tester,
  ) async {
    // A third flagged line between escarole (0.34) and fennel (1.0): the
    // old code advanced the index AND let the list shrink, so this middle
    // line was silently jumped over on every fix/skip.
    const celery = IngredientMatch(
      position: 12,
      raw: '2 celery ribs, chopped',
      fdcId: 6,
      description: 'Celery, raw',
      dataType: 'Foundation',
      confidence: 0.42,
      grams: 80,
      gramSource: 'piece',
      status: 'auto',
    );
    final cubit = _FlowCubit(_state().copyWith(matches: [..._matches, celery]));
    await open(tester, seeded: cubit);
    await tester.tap(find.text('Guided (3)'));
    await tester.pumpAndSettle();
    expect(find.text('Line 1 of 3'), findsOneWidget);
    expect(find.text('1 small head escarole (10 oz), cut up'), findsOneWidget);

    await tester.ensureVisible(find.text('Skip line'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Skip line'));
    await tester.pumpAndSettle();

    expect(find.text('Line 1 of 2'), findsOneWidget);
    expect(find.text('2 celery ribs, chopped'), findsOneWidget);
  });

  testWidgets('a failed guided skip keeps the line and shows the error '
      '(review B5)', (tester) async {
    final cubit = _FlowCubit(_state(), failWith: "Couldn't reach the server.");
    await open(tester, seeded: cubit);
    await tester.tap(find.text('Guided (2)'));
    await tester.pumpAndSettle();
    expect(find.text('Line 1 of 2'), findsOneWidget);

    await tester.ensureVisible(find.text('Skip line'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Skip line'));
    await tester.pumpAndSettle();

    // The failure is on screen, and the flow did NOT move on as if the
    // skip had landed.
    expect(find.text("Couldn't reach the server."), findsOneWidget);
    expect(find.text('Line 1 of 2'), findsOneWidget);
    expect(find.text('1 small head escarole (10 oz), cut up'), findsOneWidget);
  });
  testWidgets('the apply-to-all offer sits under its row, applies in one '
      'tap, and turns into the receipt', (tester) async {
    final cubit = _ApplyCubit(
      _state().copyWith(
        offer: (
          position: 10,
          raw: '1 small head escarole (10 oz), cut up',
          label: 'escarole',
          fdcId: 99,
          confirmed: false,
          grams: null,
          others: 41,
          lines: 41,
          child: null,
          share: null,
          childSection: null,
          recipe: false,
        ),
      ),
    );
    await open(tester, seeded: cubit);
    expect(find.text('Apply to 41 lines'), findsOneWidget);
    expect(
      find.textContaining('still waiting on this decision.'),
      findsOneWidget,
    );
    expect(find.text('Not now'), findsOneWidget);
    // A food offer keeps the food footer (v41 O6: only a recipe offer
    // reads the recipe wording).
    expect(
      find.text(
        'Sets this food on their unreviewed escarole lines, each with its '
        'own amount, and recomputes their labels. Lines someone already '
        'decided are left alone. Reversible: pick a different food here and '
        'apply again.',
      ),
      findsOneWidget,
    );

    await tester.tap(find.text('Apply to 41 lines'));
    await tester.pumpAndSettle();

    expect(cubit.applies, 1);
    expect(find.text('Apply to 41 lines'), findsNothing);
    expect(find.textContaining('Applied to '), findsOneWidget);
    expect(find.textContaining('41 recipes'), findsOneWidget);
    expect(find.textContaining('44 lines'), findsOneWidget);

    await tester.tap(find.text('Dismiss'));
    await tester.pumpAndSettle();
    expect(cubit.dismissals, 1);
    expect(find.textContaining('Applied to '), findsNothing);
  });

  // Run 055 S13: the sheet row's "Not now" is the OFFER's (dismissOffer),
  // never the receipt's.
  testWidgets('S13: "Not now" under a sheet row drops the offer only', (
    tester,
  ) async {
    final cubit = _ApplyCubit(
      _state().copyWith(
        offer: (
          position: 10,
          raw: '1 small head escarole (10 oz), cut up',
          label: 'escarole',
          fdcId: 99,
          confirmed: false,
          grams: null,
          others: 41,
          lines: 41,
          child: null,
          share: null,
          childSection: null,
          recipe: false,
        ),
      ),
    );
    await open(tester, seeded: cubit);
    await tester.tap(find.text('Not now'));
    await tester.pumpAndSettle();
    expect(cubit.state.offer, isNull);
    expect(cubit.dismissals, 0);
    expect(find.text('Apply to 41 lines'), findsNothing);
  });

  testWidgets('the strip is on screen even when its row just moved into the '
      'collapsed Counted group', (tester) async {
    // Position 7 (chicken broth) is counted; with attention lines present
    // that group starts collapsed — and a decision moves the decided row
    // there. The offer must not vanish with it.
    final cubit = _ApplyCubit(
      _state().copyWith(
        offer: (
          position: 7,
          raw: '8 cups chicken broth',
          label: 'chicken broth',
          fdcId: 4,
          confirmed: true,
          grams: null,
          others: 3,
          // A recipe can hold several lines of one ingredient.
          lines: 4,
          child: null,
          share: null,
          childSection: null,
          recipe: false,
        ),
      ),
    );
    await open(tester, seeded: cubit);
    expect(find.text('Apply to 4 lines'), findsOneWidget);
  });

  testWidgets('A1: the strip shows under no row when the row at its '
      'position reads another text (a save moved the lines)', (tester) async {
    // The offer was raised on the escarole line; the row now at its
    // position is the chicken broth. Neither row is the offer's: by position
    // alone the strip sat under the broth, by text alone under the escarole
    // row at another position. (Synthesized pairing of two real lines — a
    // stated exception: the state a stale offer would leave.)
    final cubit = _ApplyCubit(
      _state().copyWith(
        offer: (
          position: 7,
          raw: '1 small head escarole (10 oz), cut up',
          label: 'escarole',
          fdcId: 99,
          confirmed: false,
          grams: null,
          others: 41,
          lines: 41,
          child: null,
          share: null,
          childSection: null,
          recipe: false,
        ),
      ),
    );
    await open(tester, seeded: cubit);
    expect(find.text('8 cups chicken broth'), findsOneWidget);
    expect(find.text('1 small head escarole (10 oz), cut up'), findsOneWidget);
    expect(find.text('Apply to 41 lines'), findsNothing);
  });

  testWidgets('Run 052 O7/S6: a receipt shows under no row when the row at '
      'its position reads another text; under its own row it shows', (
    tester,
  ) async {
    // Synthesized pairing of two real lines (a stated exception), as above.
    ApplyReceipt receipt(String raw) => (
      position: 7,
      raw: raw,
      recipes: 41,
      lines: 44,
      failed: 0,
      completed: 0,
      completedRecipes: const [],
      moved: 0,
      decided: 0,
      gone: 0,
      failedLines: 0,
      unavailable: 0,
    );
    final elsewhere = _ApplyCubit(
      _state().copyWith(
        applied: receipt('1 small head escarole (10 oz), cut up'),
      ),
    );
    await open(tester, seeded: elsewhere);
    expect(find.textContaining('Applied to', findRichText: true), findsNothing);
    final own = _state().matches!.singleWhere((m) => m.position == 7).raw;
    final here = _ApplyCubit(_state().copyWith(applied: receipt(own)));
    // An identical tree never remounts: dispose the first sheet.
    await tester.pumpWidget(const SizedBox.shrink());
    await open(tester, seeded: here);
    expect(
      find.textContaining('Applied to', findRichText: true),
      findsOneWidget,
    ); // Anchored: no "has since changed" note.
    expect(
      find.textContaining(ApplyToAllStrip.lineChangedNote, findRichText: true),
      findsNothing,
    );
  });

  // Run 053 O17: a receipt whose line a save since edited or removed
  // (position null — receiptOnReload keeps it) stands under no row; the
  // sheet shows it ONCE, above the list, saying why, and its Dismiss clears
  // it. The raw is the real escarole line; the vanished line is the
  // synthesized part (a stated exception).
  testWidgets('O17: an unanchored receipt shows once, above the rows, with '
      'its counts and why it is not under its line', (tester) async {
    final cubit = _ApplyCubit(
      _state().copyWith(
        applied: (
          position: null,
          raw: '1 small head escarole (10 oz), cut up',
          recipes: 41,
          lines: 44,
          failed: 0,
          completed: 0,
          completedRecipes: const [],
          moved: 2,
          decided: 0,
          gone: 0,
          failedLines: 0,
          unavailable: 0,
        ),
      ),
    );
    await open(tester, seeded: cubit);
    expect(
      find.textContaining('Applied to 41 recipes', findRichText: true),
      findsOneWidget,
    );
    expect(
      find.textContaining(ApplyToAllStrip.lineChangedNote, findRichText: true),
      findsOneWidget,
    );
    expect(
      find.textContaining('2 lines changed meanwhile', findRichText: true),
      findsOneWidget,
    );
    await tester.tap(find.text('Dismiss'));
    await tester.pumpAndSettle();
    expect(cubit.dismissals, 1);
    expect(find.textContaining('Applied to', findRichText: true), findsNothing);
  });

  testWidgets('the fix panel says how old its candidates are and offers a '
      'live search', (tester) async {
    final matches = [
      for (final m in _matches)
        if (m.position == 10)
          IngredientMatch(
            position: m.position,
            raw: m.raw,
            item: 'escarole',
            fdcId: m.fdcId,
            description: m.description,
            dataType: m.dataType,
            confidence: m.confidence,
            grams: m.grams,
            gramSource: m.gramSource,
            gramBasis: m.gramBasis,
            status: m.status,
            candidates: m.candidates,
            candidatesQuery: 'escarole',
            candidatesCachedAt: DateTime.now().subtract(
              const Duration(days: 21),
            ),
          )
        else
          m,
    ];
    await open(
      tester,
      seeded: _ApplyCubit(_state().copyWith(matches: matches)),
    );
    await tester.tap(find.text('Fix match & amount'));
    await tester.pumpAndSettle();
    expect(find.text('Change the match & set the amount'), findsOneWidget);
    expect(find.textContaining('cached 3 wk ago'), findsOneWidget);
    expect(find.text('Search live'), findsOneWidget);
  });

  testWidgets('every action on a row sends the raw it was made on: Confirm '
      'as-is, Skip and Include again (the fake asserts it)', (tester) async {
    final cubit = await open(tester);
    await tester.tap(find.text('Confirm as-is'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Skip').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Skipped'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Include again'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Include again'));
    await tester.pumpAndSettle();
    expect(cubit.overrides, hasLength(3));
  });

  testWidgets('"Confirm as-is" is offered only for a weak match that has an '
      'amount to count', (tester) async {
    // Position 10 (escarole, 0.34 with 283 g) is check WITH grams: offered.
    // Position 8 turned into a check row WITHOUT grams: not offered — a
    // blessing would resolve a line that contributes nothing.
    final matches = [
      for (final m in _matches)
        if (m.position == 8)
          IngredientMatch(
            position: 8,
            raw: m.raw,
            fdcId: m.fdcId,
            description: m.description,
            dataType: m.dataType,
            confidence: 0.4,
            status: 'auto',
          )
        else
          m,
    ];
    await open(
      tester,
      seeded: _ApplyCubit(_state().copyWith(matches: matches)),
    );
    final confirms = find.text('Confirm as-is');
    expect(confirms, findsOneWidget, reason: 'the escarole row only');
    expect(
      find.textContaining('no amount found — not counted'),
      findsOneWidget,
    );
  });

  testWidgets('a line FDC found nothing for still shows its age and offers '
      'a live search, which sends fresh=true and then reads live', (
    tester,
  ) async {
    // The unmatched line: no candidates at all — the answer most worth
    // refreshing, and the one the first cut hid the line for.
    final matches = [
      for (final m in _matches)
        if (m.position == 10)
          IngredientMatch(
            position: 10,
            raw: m.raw,
            item: 'escarole',
            description: 'No FoodData Central match',
            status: 'unmatched',
            candidatesQuery: 'spices pepper black',
            candidatesCachedAt: DateTime.now().subtract(
              const Duration(days: 21),
            ),
          )
        else
          m,
    ];
    final repo = _SearchRepo();
    final cubit = _ApplyCubit(_state().copyWith(matches: matches));
    tester.view.physicalSize = const Size(1000, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      RepositoryProvider<NutritionRepository>.value(
        value: repo,
        child: MaterialApp(
          theme: buildMaterialTheme(buildForuiTheme()),
          builder: (context, child) =>
              FTheme(data: buildForuiTheme(), child: child!),
          home: BlocProvider<NutritionCubit>.value(
            value: cubit,
            child: Builder(
              builder: (ctx) => Scaffold(
                body: Center(
                  child: FButton(
                    onPress: () => showReviewSheet(ctx, isAdmin: true),
                    child: const Text('open'),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Find a match'));
    await tester.pumpAndSettle();
    expect(find.textContaining('“spices pepper black”'), findsOneWidget);
    expect(find.textContaining('cached 3 wk ago'), findsOneWidget);
    expect(find.text('Search live'), findsOneWidget);

    await tester.tap(find.text('Search live'));
    await tester.pumpAndSettle();
    // Run 095 U19 + U20: the LINE is sent (the cubit's recipe, the row's
    // position), the box shows its query.
    expect(repo.searches, [
      (
        query: 'spices pepper black',
        fresh: true,
        line: (recipe: 'slug', position: 10, section: null),
      ),
    ]);
    expect(find.textContaining('live, just now'), findsOneWidget);
    expect(
      find.text('Search live'),
      findsNothing,
      reason: 'nothing to refresh',
    );
    expect(find.text('Spices, pepper, black'), findsOneWidget);
  });

  testWidgets("a no-ask line's Search live claims no search: the server "
      'asked nothing (cached, no items), so no "No USDA foods matched" header '
      'and the line keeps its stored age (Run 095 U19 + U20, F2)', (
    tester,
  ) async {
    // Library: 60 lines like "6 cups wood chips, soaked …" (0174|3) show
    // "Search live" over a stored answer with hits the line never reads.
    final storedAt = DateTime.now().subtract(const Duration(days: 21));
    final matches = [
      for (final m in _matches)
        if (m.position == 10)
          IngredientMatch(
            position: 10,
            raw: m.raw,
            item: 'wood chips',
            description: 'No FoodData Central match',
            status: 'unmatched',
            candidatesQuery: 'wood chips',
            candidatesCachedAt: storedAt,
          )
        else
          m,
    ];
    final repo = _NoAskRepo(storedAt);
    final cubit = _ApplyCubit(_state().copyWith(matches: matches));
    tester.view.physicalSize = const Size(1000, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      RepositoryProvider<NutritionRepository>.value(
        value: repo,
        child: MaterialApp(
          theme: buildMaterialTheme(buildForuiTheme()),
          builder: (context, child) =>
              FTheme(data: buildForuiTheme(), child: child!),
          home: BlocProvider<NutritionCubit>.value(
            value: cubit,
            child: Builder(
              builder: (ctx) => Scaffold(
                body: Center(
                  child: FButton(
                    onPress: () => showReviewSheet(ctx, isAdmin: true),
                    child: const Text('open'),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Find a match'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Search live'));
    await tester.pumpAndSettle();
    expect(repo.searches, [
      (
        query: 'wood chips',
        fresh: true,
        line: (recipe: 'slug', position: 10, section: null),
      ),
    ]);
    expect(find.text('No USDA foods matched that term.'), findsNothing);
    expect(find.textContaining('cached 3 wk ago'), findsOneWidget);
    expect(find.textContaining('live, just now'), findsNothing);

    // A TYPED term's cached empty answer still says so (the library holds
    // 'mirin' as a cached answer with no hits).
    await tester.enterText(find.byType(FTextField).first, 'mirin');
    await tester.tap(find.text('Search'));
    await tester.pumpAndSettle();
    expect(repo.searches.last.line, isNull);
    expect(find.text('No USDA foods matched that term.'), findsOneWidget);
  });

  testWidgets("a line's Search live sends the LINE on the wire — recipe, "
      'position, section — and no q; a typed search sends q and no line '
      '(Run 095 U19 + U20)', (tester) async {
    // A section's line: both hosts (the review sheet and Recipe review's
    // pane) give the panel a NutritionCubit of the line's recipe and
    // section, which the match PUT names too.
    final matches = [
      for (final m in _matches)
        if (m.position == 10)
          IngredientMatch(
            position: 10,
            raw: m.raw,
            item: 'escarole',
            description: 'No FoodData Central match',
            status: 'unmatched',
            candidatesQuery: 'spices pepper black',
            candidatesCachedAt: DateTime.now().subtract(
              const Duration(days: 21),
            ),
          )
        else
          m,
    ];
    final adapter = _WireAdapter();
    final repo = NutritionRepository(
      Dio(BaseOptions(baseUrl: 'http://test.local'))
        ..httpClientAdapter = adapter,
    );
    final cubit = _ApplyCubit(
      _state().copyWith(matches: matches),
      section: 'Soy-Mustard Glaze',
    );
    tester.view.physicalSize = const Size(1000, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      RepositoryProvider<NutritionRepository>.value(
        value: repo,
        child: MaterialApp(
          theme: buildMaterialTheme(buildForuiTheme()),
          builder: (context, child) =>
              FTheme(data: buildForuiTheme(), child: child!),
          home: BlocProvider<NutritionCubit>.value(
            value: cubit,
            child: Builder(
              builder: (ctx) => Scaffold(
                body: Center(
                  child: FButton(
                    onPress: () => showReviewSheet(ctx, isAdmin: true),
                    child: const Text('open'),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Find a match'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Search live'));
    await tester.pumpAndSettle();
    expect(adapter.requests.single.path, '/api/v1/nutrition/search');
    expect(adapter.requests.single.queryParameters, {
      'recipe': 'slug',
      'position': '10',
      'section': 'Soy-Mustard Glaze',
      'fresh': 'true',
    });
    // The box and the header read as they did: the line's query.
    expect(find.text('Results for "spices pepper black"'), findsOneWidget);
    expect(find.textContaining('live, just now'), findsOneWidget);

    await tester.enterText(find.byType(FTextField).first, 'pepper');
    await tester.tap(find.text('Search'));
    await tester.pumpAndSettle();
    expect(adapter.requests.last.queryParameters, {'q': 'pepper'});
  });

  testWidgets("the results line's Search live re-asks the search it names, "
      'not whatever the box says now', (tester) async {
    final matches = [
      for (final m in _matches)
        if (m.position == 10)
          IngredientMatch(
            position: 10,
            raw: m.raw,
            item: 'escarole',
            description: 'No FoodData Central match',
            status: 'unmatched',
            candidatesQuery: 'escarole',
            candidatesCachedAt: DateTime.now().subtract(
              const Duration(days: 21),
            ),
          )
        else
          m,
    ];
    final repo = _SearchRepo();
    final cubit = _ApplyCubit(_state().copyWith(matches: matches));
    tester.view.physicalSize = const Size(1000, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      RepositoryProvider<NutritionRepository>.value(
        value: repo,
        child: MaterialApp(
          theme: buildMaterialTheme(buildForuiTheme()),
          builder: (context, child) =>
              FTheme(data: buildForuiTheme(), child: child!),
          home: BlocProvider<NutritionCubit>.value(
            value: cubit,
            child: Builder(
              builder: (ctx) => Scaffold(
                body: Center(
                  child: FButton(
                    onPress: () => showReviewSheet(ctx, isAdmin: true),
                    child: const Text('open'),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Find a match'));
    await tester.pumpAndSettle();

    // A hand search, answered from the cache: its line offers Search live.
    await tester.enterText(find.byType(FTextField).first, 'pepper');
    await tester.tap(find.text('Search'));
    await tester.pumpAndSettle();
    expect(repo.searches, [(query: 'pepper', fresh: false, line: null)]);
    expect(find.textContaining('“spices pepper black”'), findsOneWidget);
    expect(find.textContaining('cached 1 mo ago'), findsOneWidget);
    // The box drifts; the line still speaks for the search that made it.
    await tester.enterText(find.byType(FTextField).first, 'zucchini');
    await tester.tap(find.text('Search live').last);
    await tester.pumpAndSettle();
    expect(repo.searches.last, (
      query: 'spices pepper black',
      fresh: true,
      line: null,
    ), reason: "the typed search's own term, never the line");
    expect(find.textContaining('live, just now'), findsOneWidget);
  });

  testWidgets('a line whose search names nothing of the ingredient says so '
      'above its candidates', (tester) async {
    final matches = [
      for (final m in _matches)
        if (m.position == 10)
          IngredientMatch(
            position: 10,
            raw: m.raw,
            item: 'dry sherry',
            fdcId: 172420,
            description: 'Lentils, dry',
            status: 'auto',
            confidence: 0.22,
            candidatesQuery: 'dry sherry',
            candidatesNameIngredient: false,
            candidates: const [
              MatchCandidate(
                fdcId: 172420,
                description: 'Lentils, dry',
                dataType: 'Foundation',
                confidence: 0.22,
              ),
            ],
          )
        else
          m,
    ];
    await open(
      tester,
      seeded: _ApplyCubit(_state().copyWith(matches: matches)),
    );
    await tester.tap(find.text('Fix match & amount'));
    await tester.pumpAndSettle();
    expect(
      find.textContaining('Nothing in the search names this ingredient'),
      findsOneWidget,
    );
  });

  testWidgets('no offer, no strip; a member never sees one', (tester) async {
    await open(tester, seeded: _ApplyCubit(_state()));
    expect(
      find.textContaining('still waiting on this decision.'),
      findsNothing,
    );
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    await open(
      tester,
      isAdmin: false,
      seeded: _ApplyCubit(
        _state().copyWith(
          offer: (
            position: 10,
            raw: '1 small head escarole (10 oz), cut up',
            label: 'escarole',
            fdcId: 99,
            confirmed: false,
            grams: null,
            others: 41,
            lines: 41,
            child: null,
            share: null,
            childSection: null,
            recipe: false,
          ),
        ),
      ),
    );
    expect(find.text('Apply to 41 lines'), findsNothing);
  });
}
