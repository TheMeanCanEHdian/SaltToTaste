// Matcher v127 (batch M110): the review card of a meat the recipe cooks and
// then discards — the server's `fat_kept` key read for the owner's three
// app strings (approved 2026-11-21, the v3 card): the reason, what to do,
// and the skip button. Real rows: Best Chicken Stew's wings (position 3 of
// the golden nutrition_matches_fat_kept) and Shrimp Salad's lemon juice
// (position 1 of nutrition_matches_held_liquid, a held liquid with an eaten
// part; until v130 Classic Macaroni and Cheese's pasta-water salt, position
// 10 of nutrition_matches_rules). The queue body around the pane's row is the shape
// nutrition_review_c1_test.dart builds (STATED: no golden holds a queue row
// of this line); two synthesized inputs of (a) are STATED at their asserts.
// _Cubit overrides a method literally named `override`.
// ignore_for_file: annotate_overrides
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forui/forui.dart';
import 'package:salt_app/core/api/nutrition_repository.dart';
import 'package:salt_app/core/api/recipe_repository.dart';
import 'package:salt_app/core/theme/salt_theme.dart';
import 'package:salt_app/features/admin/nutrition_review_cubit.dart';
import 'package:salt_app/features/admin/nutrition_review_queue.dart';
import 'package:salt_app/features/nutrition/match_fix_panel.dart';
import 'package:salt_app/features/nutrition/nutrition_cubit.dart';
import 'package:salt_app/features/nutrition/review_sheet.dart';

import 'support/contract_goldens.dart';

class _Cubit extends NutritionCubit {
  _Cubit(NutritionState s) : super(NutritionRepository(Dio()), 'slug') {
    emit(s);
  }
  Future<void> loadMatches({bool force = false}) async {}
}

IngredientMatch line(String g, int position) => [
  for (final item in golden(g)['items'] as List)
    IngredientMatch.fromJson(item as Map<String, dynamic>),
].singleWhere((m) => m.position == position);

Map<String, dynamic> itemOf(String g, int position) =>
    (golden(g)['items'] as List).cast<Map<String, dynamic>>().singleWhere(
      (m) => m['position'] == position,
    );

class _Adapter implements HttpClientAdapter {
  _Adapter(this.queue, this.slug, this.matches);
  final Map<String, dynamic> queue;
  final String slug;
  final Map<String, dynamic> matches;
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    Object body = {'items': <Object>[]};
    if (options.path.contains('/$slug/nutrition/')) {
      body = {
        'items': [matches],
      };
    } else if (options.path.contains('nutrition_review')) {
      body = queue;
    }
    return ResponseBody.fromString(
      jsonEncode(body),
      200,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

List<String> texts(Finder f) => [
  for (final e in f.evaluate())
    if (e.widget is Text) (e.widget as Text).data ?? '',
];

const _s1 =
    'Cooked in the pot, then discarded — the fat and juices it leaves behind '
    'are eaten, and how much is not written';
const _s2 =
    'Held out of the totals: skip it to count none of it, or enter the grams '
    'that are eaten; picking another food also finishes it';
const _liquid =
    'Looks like a cooking medium the recipe discards (frying oil, a brine, a '
    'soak, cheese-making milk, drained cooking water)';

/// The WhyLine texts on screen.
List<String> whys() => [
  for (final w in find.byType(WhyLine).evaluate())
    ...texts(
      find.descendant(of: find.byWidget(w.widget), matching: find.byType(Text)),
    ),
];

/// The labels of the button row holding "Enter edible grams" (the sheet's
/// bar, the pane's Wrap) — scoped, so another surface's buttons never count.
List<String> bar() => texts(
  find.descendant(
    of: find
        .ancestor(
          of: find.text('Enter edible grams'),
          matching: find.byType(Wrap),
        )
        .first,
    matching: find.byType(Text),
  ),
);

Future<void> openSheet(WidgetTester tester, IngredientMatch m) async {
  tester.view.physicalSize = const Size(1000, 1400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final cubit = _Cubit(NutritionState(loading: false, matches: [m]));
  await tester.pumpWidget(
    MaterialApp(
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
  );
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
}

Future<void> pumpPane(
  WidgetTester tester,
  String g,
  int position,
  String slug,
  String id,
  String title,
) async {
  tester.view.physicalSize = const Size(1200, 1000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final item = itemOf(g, position);
  final match = item['match'] as Map<String, dynamic>;
  final queue = {
    'total': 1,
    'groups': 1,
    'finishable': 1,
    'open_recipes': 1,
    'buckets': [
      {'id': 'no_match', 'label': 'No match', 'count': 0, 'groups': 0},
      {'id': 'no_grams', 'label': 'No grams', 'count': 0, 'groups': 0},
      {'id': 'check', 'label': 'Low confidence', 'count': 1, 'groups': 1},
      {'id': 'skipped', 'label': 'Skipped', 'count': 0, 'groups': 0},
    ],
    'items': [
      {
        'recipe': {'id': id, 'slug': slug, 'title': title},
        'position': position,
        'raw': item['raw'],
        'bucket': 'check',
        'match': match,
        'item_key': '',
        'lines': 1,
        'recipes': 1,
        'decided': false,
        'grams': {'min': match['grams'], 'max': match['grams'], 'missing': 0},
      },
    ],
    'page': 1,
    'limit': 50,
  };
  final dio = Dio(BaseOptions(baseUrl: 'http://test'))
    ..httpClientAdapter = _Adapter(queue, slug, item);
  final recipeRepo = RecipeRepository(dio: dio);
  await tester.pumpWidget(
    MultiRepositoryProvider(
      providers: [
        RepositoryProvider.value(value: recipeRepo),
        RepositoryProvider.value(value: NutritionRepository(dio)),
      ],
      child: MaterialApp(
        theme: buildMaterialTheme(buildForuiTheme()),
        builder: (context, child) =>
            FTheme(data: buildForuiTheme(), child: child!),
        home: BlocProvider(
          create: (_) => NutritionReviewCubit(recipeRepo)..load(),
          child: const Scaffold(body: NutritionReviewQueue()),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

const _stew = (
  'nutrition_matches_fat_kept',
  3,
  'best-chicken-stew',
  'atk-tv-2023-0096-best-chicken-stew',
  'Best Chicken Stew',
);
// RE-PIN (M112 batch, v130): the held liquid with an eaten part is the
// held-liquid golden's lemon juice (Q10, RULED (a)) — was the rules golden's
// position 10, 0300's pasta-water salt, counted unheld since v130.
const _mac = (
  'nutrition_matches_held_liquid',
  1,
  'shrimp-salad',
  'atk-tv-2023-0286-shrimp-salad',
  'Shrimp Salad',
);

/// The held liquid's card line: a held liquid with an eaten part
/// (fmtAmount(15.230404) "15", measured; the mac salt read "6.0 g" until
/// v130).
const _macWhy =
    '$_liquid — held out of the totals. Confirm counts only the eaten part '
    '(15 g), Skip if it is poured away, or enter the grams that are eaten; '
    'picking another food also finishes it';

void main() {
  group('P5 (a): the strings', () {
    test('holdReason', () {
      expect(holdReason('discarded_medium', fatKept: true), _s1);
      expect(holdReason('discarded_medium'), _liquid);
      // SYNTHESIZED: the server never sends the key on a marinade.
      expect(holdReason('discarded_recipe', fatKept: true), _liquid);
    });
    test('the consts and the skip label', () {
      expect(fatKeptFinishes, _s2);
      expect(fatKeptSkipLabel, 'Skip, discarded');
      expect(
        heldSkipLabelFor('discarded_medium', fatKept: true),
        'Skip, discarded',
      );
      expect(heldSkipLabelFor('discarded_medium'), 'Skip, poured away');
      // SYNTHESIZED: the key never rides an ambiguous oil.
      expect(
        heldSkipLabelFor('ambiguous_medium', fatKept: true),
        'Skip, this is the frying oil',
      );
    });
  });

  group('P5 (b): the parse', () {
    test('nutrition_matches_fat_kept: position 3 alone', () {
      final all = [
        for (final item
            in golden('nutrition_matches_fat_kept')['items'] as List)
          IngredientMatch.fromJson(item as Map<String, dynamic>),
      ];
      expect(all, hasLength(17));
      expect(
        [
          for (final m in all)
            if (m.fatKept) m.position,
        ],
        [3],
      );
    });
    test('nutrition_matches_rules: false on every row', () {
      final all = [
        for (final item in golden('nutrition_matches_rules')['items'] as List)
          IngredientMatch.fromJson(item as Map<String, dynamic>),
      ];
      expect(all.where((m) => m.fatKept), isEmpty);
      expect(all, isNotEmpty);
    });
  });

  group('P5 (c): the stew wings card', () {
    testWidgets('the review sheet list row and its bar', (tester) async {
      await openSheet(tester, line(_stew.$1, _stew.$2));
      expect(whys(), ['$_s1. $_s2']);
      expect(bar(), ['Enter edible grams', 'Skip, discarded']);
      expect(find.text('Skip, poured away'), findsNothing);
    });
    testWidgets('the guided flow', (tester) async {
      await openSheet(tester, line(_stew.$1, _stew.$2));
      await tester.tap(find.textContaining('Guided ('));
      await tester.pumpAndSettle();
      expect(whys(), ['$_s1. $_s2']);
    });
    testWidgets('the queue pane and its Wrap', (tester) async {
      await pumpPane(tester, _stew.$1, _stew.$2, _stew.$3, _stew.$4, _stew.$5);
      expect(whys(), ['$_s1. $_s2']);
      expect(bar(), ['Enter edible grams', 'Skip, discarded']);
      expect(find.text('Skip, poured away'), findsNothing);
    });
  });

  group('P5 (d): the held liquid keeps its card', () {
    testWidgets('the review sheet list row and its bar', (tester) async {
      await openSheet(tester, line(_mac.$1, _mac.$2));
      expect(whys(), [_macWhy]);
      expect(bar(), ['Enter edible grams', 'Confirm', 'Skip, poured away']);
    });
    testWidgets('the guided flow', (tester) async {
      await openSheet(tester, line(_mac.$1, _mac.$2));
      await tester.tap(find.textContaining('Guided ('));
      await tester.pumpAndSettle();
      expect(whys(), [_macWhy]);
    });
    testWidgets('the queue pane and its Wrap', (tester) async {
      await pumpPane(tester, _mac.$1, _mac.$2, _mac.$3, _mac.$4, _mac.$5);
      expect(whys(), [_macWhy]);
      expect(bar(), ['Enter edible grams', 'Confirm', 'Skip, poured away']);
    });
  });

  test('an older server: a body without the key reads the liquid copy', () {
    final item = itemOf(_stew.$1, _stew.$2);
    final match = Map<String, dynamic>.of(item['match'] as Map<String, dynamic>)
      ..remove('fat_kept');
    final m = IngredientMatch.fromJson({...item, 'match': match});
    expect(m.fatKept, isFalse);
    expect(holdReason(m.hold, fatKept: m.fatKept), _liquid);
    expect(heldSkipLabelFor(m.hold, fatKept: m.fatKept), 'Skip, poured away');
  });
}
