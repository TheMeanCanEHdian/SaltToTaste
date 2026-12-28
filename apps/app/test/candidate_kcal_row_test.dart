// Option A (docs/mockups/similar-foods.html, approved 2026-12-27): a USDA
// food's row in the fix panel says its calories per 100 g, after its source
// and its score, in the review sheet, through the real cubit and repository.
//
// The rows are real server bodies: the committed contract goldens (the rules
// sample; Rich Chocolate Bundt Cake, 0857; the Satay Glaze of Grilled Glazed
// Pork Tenderloin Roast, 0601), and two that this build's handlers gave on a
// snapshot of the library: Tortilla Soup's epazote line (0473), and the search
// "corn syrup". The words typed into the search box are EXAMPLE INPUT.

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forui/forui.dart';
import 'package:salt_app/core/api/nutrition_repository.dart';
import 'package:salt_app/core/theme/salt_theme.dart';
import 'package:salt_app/features/nutrition/match_fix_panel.dart';
import 'package:salt_app/features/nutrition/nutrition_cubit.dart';
import 'package:salt_app/features/nutrition/review_sheet.dart';

import 'nutrition_u30_test.dart' show openU30Editor, tapU30;
import 'support/contract_goldens.dart';
import 'support/drawn_whole.dart';
import 'support/typed_food_server.dart';

const _butter = '4 sticks unsalted butter, cut into chunks and softened';
const _salt = '1 tablespoon plus 1 teaspoon table salt';
const _epazote =
    '2 sprigs fresh epazote or 8 to 10 sprigs fresh cilantro plus 1 sprig '
    'fresh oregano';

Map<String, dynamic> _food(
  int id,
  String description,
  double confidence,
  double kcal, [
  String dataType = 'SR Legacy',
]) => {
  'fdc_id': id,
  'description': description,
  'data_type': dataType,
  'confidence': confidence,
  'kcal_per_100g': kcal,
};

/// Tortilla Soup's line 7: a guess below the gate, counted as zero.
final Map<String, dynamic> _guessLine = {
  'position': 7,
  'raw': _epazote,
  'item':
      'fresh epazote or 8 to 10 sprigs fresh cilantro plus 1 sprig fresh '
      'oregano',
  'line_amount': '2 sprig',
  'kcal_per_100g': 265.0,
  'portions': <Object>[],
  'others': 0,
  'others_lines': 0,
  'candidates_query': 'epazote or 8 to 10 sprigs cilantro 1 sprig oregano',
  'candidates_name_ingredient': true,
  'candidates_cached_at': '2026-09-26T20:30:41Z',
  'match': {
    'fdc_id': 171328,
    'description': 'Spices, oregano, dried',
    'data_type': 'SR Legacy',
    'confidence': 0.18666666666666665,
    'grams': 0.0,
    'gram_source': 'unmeasured',
    'gram_basis': '2 sprig — a sprig is not measured, counted as 0 g',
    'status': 'auto',
    'hold': 'second_food',
  },
  'candidates': [
    _food(171328, 'Spices, oregano, dried', 0.18666666666666665, 265),
    _food(
      169512,
      'Beef, rib, small end (ribs 10-12), separable lean and fat, trimmed to '
      '1/8" fat, choice, raw',
      0.0607692307692308,
      263,
    ),
  ],
};

/// The search "corn syrup" (the mockup's A3).
final Map<String, dynamic> _cornSyrup = {
  'items': [
    _food(2710274, 'Corn syrup', 0.99, 283, 'Survey (FNDDS)'),
    _food(168836, 'Syrups, corn, dark', 0.9333333333333333, 286),
    _food(169659, 'Syrups, corn, high-fructose', 0.9, 281),
    _food(168837, 'Syrups, corn, light', 0.8733333333333333, 283),
    _food(
      168839,
      'Syrups, table blends, corn, refiner, and sugar',
      0.8666666666666667,
      319,
    ),
    _food(
      174821,
      'Beverages, Energy Drink with carbonated water and high fructose corn '
      'syrup',
      0.48,
      62,
    ),
    _food(
      171940,
      'Water, with corn syrup and/or sugar and low calorie sweetener, fruit '
      'flavored',
      0.42,
      18,
    ),
  ],
  'query': 'corn syrup',
  'cached': true,
  'cached_at': '2026-09-26T21:29:17Z',
};

Finder get _rows => find.byType(CandidateRow);

/// The texts of each listed food's row, in the order drawn.
List<List<String>> _said(WidgetTester tester) => [
  for (final row in _rows.evaluate())
    [
      for (final text
          in find
              .descendant(
                of: find.byWidget(row.widget),
                matching: find.byType(Text),
              )
              .evaluate())
        (text.widget as Text).data!,
    ],
];

void main() {
  late TypedFoodServer server;
  late NutritionCubit cubit;

  setUp(() {
    server = TypedFoodServer()..matches = golden('nutrition_matches_rules');
    cubit = NutritionCubit(server.repository, 'slug');
  });
  tearDown(() => cubit.close());

  /// The review sheet over [server]'s rows, the panel of the line [raw] open.
  Future<void> open(
    WidgetTester tester,
    String raw, {
    Size view = const Size(1280, 1600),
    double scale = 1,
  }) async {
    tester.view
      ..physicalSize = view
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      RepositoryProvider.value(
        value: server.repository,
        child: MaterialApp(
          theme: buildMaterialTheme(buildForuiTheme()),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(scale)),
            child: FTheme(data: buildForuiTheme(), child: child!),
          ),
          home: BlocProvider.value(
            value: cubit,
            child: Builder(
              builder: (context) => Scaffold(
                body: FButton(
                  onPress: () => showReviewSheet(context, isAdmin: true),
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
    await openU30Editor(tester, raw);
    expect(find.byType(FixPanel), findsOneWidget);
  }

  Future<void> search(WidgetTester tester, String term) async {
    final box = find.descendant(
      of: find.byType(SearchRow),
      matching: find.byType(EditableText),
    );
    await tester.ensureVisible(box);
    await tester.enterText(box, term);
    await tapU30(
      tester,
      find.descendant(
        of: find.byType(SearchRow),
        matching: find.text('Search'),
      ),
    );
  }

  test('a candidate reads its figure; a missing key and a null are none', () {
    final corn = (_cornSyrup['items'] as List).first as Map<String, dynamic>;
    expect(MatchCandidate.fromJson(corn).kcalPer100g, 283);
    expect(
      MatchCandidate.fromJson({...corn, 'kcal_per_100g': null}).kcalPer100g,
      isNull,
    );
    expect(
      MatchCandidate.fromJson({...corn}..remove('kcal_per_100g')).kcalPer100g,
      isNull,
    );
  });

  group('what a row says', () {
    testWidgets("a line's foods: its own first, each with its figure", (
      tester,
    ) async {
      await open(tester, _butter);
      final said = _said(tester);
      expect(said, hasLength(8));
      expect(said.first, [
        'Butter, without salt',
        'current · 100% · 717 kcal per 100 g',
      ]);
      final foods =
          ((server.matches['items'] as List)[12] as Map)['candidates'] as List;
      expect(said.skip(1), [
        for (final food in foods.skip(1).cast<Map<String, dynamic>>())
          [
            food['description'],
            '${food['data_type']} · '
                '${((food['confidence'] as num) * 100).round()}% · '
                '${(food['kcal_per_100g'] as num).round()} kcal per 100 g',
          ],
      ]);
    });

    testWidgets('a published 0 is said; a food with nothing known says '
        'nothing', (tester) async {
      await open(tester, _salt);
      final [own, other] = _said(tester);
      expect(own, ['Salt, table', 'current · 100% · 0 kcal per 100 g']);
      expect(other.first, 'Salt, table, iodized');
      expect(other.last, matches(RegExp(r'^Foundation · \d+%$')));
    });

    testWidgets('a figure is rounded', (tester) async {
      server.matches = golden('nutrition_matches');
      final line = (server.matches['items'] as List)[5] as Map;
      expect(line['kcal_per_100g'], 192.7437716);
      await open(tester, line['raw'] as String);
      expect(_said(tester).first, [
        'Cream, sour, full fat',
        'current · 95% · 193 kcal per 100 g',
      ]);
    });

    testWidgets('a guess that is not used says it last', (tester) async {
      server.matches = {
        'items': [_guessLine],
      };
      await open(tester, _epazote);
      expect(_said(tester).map((row) => row.last), [
        'engine guess · 19% · not used · 265 kcal per 100 g',
        'SR Legacy · 6% · 263 kcal per 100 g',
      ]);
    });

    testWidgets('a search by hand: the foods found', (tester) async {
      server.search = _cornSyrup;
      await open(tester, _salt);
      await search(tester, 'corn syrup');
      expect(_said(tester).skip(2).map((row) => row.last), [
        'Survey (FNDDS) · 99% · 283 kcal per 100 g',
        'SR Legacy · 93% · 286 kcal per 100 g',
        'SR Legacy · 90% · 281 kcal per 100 g',
        'SR Legacy · 87% · 283 kcal per 100 g',
        'SR Legacy · 87% · 319 kcal per 100 g',
        'SR Legacy · 48% · 62 kcal per 100 g',
        'SR Legacy · 42% · 18 kcal per 100 g',
      ]);
    });

    testWidgets("a typed food's row stays its name and its chip, also where "
        'its line has a figure', (tester) async {
      server.matches = golden('nutrition_matches_typed_food');
      final line = (server.matches['items'] as List)[1] as Map;
      expect(line['kcal_per_100g'], isNotNull);
      await open(tester, line['raw'] as String);
      expect(_said(tester), [
        [(line['match'] as Map)['description'], 'Typed from a package'],
      ]);
      // The form's own wait, let run out.
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 1));
    });
  });

  group('drawn whole with the real fonts', () {
    setUpAll(() async {
      for (final (family, assets) in [
        (
          'OpenSans',
          [
            'assets/fonts/OpenSans-Regular.ttf',
            'assets/fonts/OpenSans-SemiBold.ttf',
            'assets/fonts/OpenSans-Bold.ttf',
          ],
        ),
        (
          'packages/forui/Inter',
          ['packages/forui/assets/fonts/inter/Inter.ttf'],
        ),
      ]) {
        final loader = FontLoader(family);
        for (final asset in assets) {
          loader.addFont(rootBundle.load(asset));
        }
        await loader.load();
      }
    });

    /// Runs [body] with the overflows of rows older than this figure let pass
    /// (the dialog's buttons, the amount row at a large text), never one of a
    /// food's row.
    Future<void> letting(Future<void> Function() body) async {
      final report = FlutterError.onError!;
      FlutterError.onError = (details) {
        if (!'${details.exception}'.startsWith('A RenderFlex overflowed') ||
            '$details'.contains('CandidateRow')) {
          report(details);
        }
      };
      try {
        await body();
      } finally {
        FlutterError.onError = report;
      }
    }

    /// Each row's two texts whole, and beside each other or one under the
    /// other; how many stand beside.
    Future<int> check(WidgetTester tester) async {
      var beside = 0;
      for (var i = 0; i < _rows.evaluate().length; i++) {
        final texts = find.descendant(
          of: _rows.at(i),
          matching: find.byType(Text),
        );
        expect(texts, findsNWidgets(2));
        await expectWhole(tester, texts.first);
        await expectWhole(tester, texts.last);
        final row = tester.getRect(_rows.at(i));
        final name = tester.getRect(texts.first);
        final grey = tester.getRect(texts.last);
        expect(name.left, row.left + 32);
        expect(grey.right, lessThanOrEqualTo(row.right - 12 + 0.1));
        if (grey.top >= name.bottom) {
          expect(grey.left, name.left);
        } else {
          beside++;
          expect(grey.left, greaterThanOrEqualTo(name.right + 8));
          expect(grey.right, closeTo(row.right - 12, 0.1));
          expect(grey.center.dy, closeTo(name.center.dy, 0.6));
        }
      }
      return beside;
    }

    // Of the guess line's two foods and six of the search: how many have room
    // for both texts side by side. Left out: "Syrups, corn, high-fructose",
    // whose name may break at its hyphen, a break [expectWhole] does not know.
    for (final (width, scale, beside) in [
      (375.0, 1.0, 0),
      (375.0, 1.5, 0),
      (375.0, 2.0, 0),
      (1280.0, 1.0, 7),
      (1280.0, 1.5, 4),
      (1280.0, 2.0, 3),
    ]) {
      testWidgets('${width.toInt()} px, text × $scale', (tester) async {
        server
          ..matches = {
            'items': [_guessLine],
          }
          ..search = {
            ..._cornSyrup,
            'items': [
              for (final food in _cornSyrup['items'] as List)
                if ((food as Map)['fdc_id'] != 169659) food,
            ],
          };
        await letting(() async {
          await open(tester, _epazote, view: Size(width, 3000), scale: scale);
          await search(tester, 'corn syrup');
          expect(_rows, findsNWidgets(8));
          expect(await check(tester), beside);
        });
      });
    }

    testWidgets('375 px: a short name keeps its line', (tester) async {
      await open(tester, _salt, view: const Size(375, 1600));
      expect(await check(tester), 2);
    });
  });
}
