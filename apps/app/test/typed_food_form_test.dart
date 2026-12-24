// Typed-in nutrition: the fix panel's "Not in USDA?" row and the form under
// it, in its three hosts (the review sheet's list, Guided, the admin queue),
// driven through the real cubit and repository.
//
// The package's name, serving and figures are EXAMPLE INPUT, as a person
// types it; not a real package's. The lines and every server body are real:
// the committed contract goldens (Satay Glaze of Grilled Glazed Pork
// Tenderloin Roast, 0601; the library's 18 lines with no USDA food; Panang
// Beef Curry, 0551). SYNTHESIZED, each marked where it stands: a dropped
// connection, rows moved by a save, a row put in another state.

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' show PointerDeviceKind;

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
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
import 'package:salt_app/features/nutrition/nutrition_label.dart';
import 'package:salt_app/features/nutrition/review_sheet.dart';
import 'package:salt_app/features/nutrition/typed_food_form.dart';
import 'package:salt_shared/salt_shared.dart' show parsePackageServing;

import 'nutrition_u30_test.dart'
    show openU30Editor, tapU30, u30Dialog, u30Phone, u30TallPhone;
import 'support/contract_goldens.dart';
import 'support/drawn_whole.dart';
import 'support/typed_food_server.dart';

const _slug = 'grilled-glazed-pork-tenderloin-roast';
const _section = 'Satay Glaze';

/// Line 3 of the glaze, on USDA's ginger; line 1, on a typed food.
const _ginger = '½ teaspoon grated fresh ginger';
const _paste = '1 tablespoon red curry paste';

/// Panang Beef Curry's line 2.
const _curry = '2–4 tablespoons Thai red curry paste';

// The closed list of the form's words.
const _closed = 'Not in USDA? Type it from the package…';
const _open = 'Not in USDA? Type the figures its package prints';
const _hintServing = 'no extra words, e.g. ¼ tsp (0.6 g)';
const _cantRead =
    'Can’t read this serving size. Type it like ¼ tsp (0.6 g), 1 egg (50 g) or '
    '1 can (355 mL).';
const _unreadable =
    'The line’s 1 tablespoon can’t be read through this serving size. Add the '
    'measure the package prints before the weight, e.g. ¼ tsp (0.6 g) — or '
    'save, and the line waits for an amount.';
const _twoFoods =
    'This line names two foods. Save, and the line waits for an amount.';
const _amounts =
    'Type the amounts, not the % Daily Value. Leave a line empty if the '
    'package does not print it; type 0 if it says “Not a significant source”.';
const _save = 'Save package figures';
const _needs = 'Needs a serving size with its weight, and Calories.';
const _everyLine = 'Saving changes these figures on every line that uses them.';
const _chip = 'Typed from a package';
const _taken =
    'A food with this name was already typed. Pick it from the list or the '
    'search above, or give this one another name.';
const _source =
    'Computed from USDA FoodData Central and figures typed from package labels';

// Words the app had before.
const _saveMatch = 'Save match & amount';
const _noKey =
    'No FoodData Central API key is configured. Add one in Settings → '
    'Nutrition first (free at api.data.gov/signup).';

/// The boxes by their spoken names, down the first column, then the second.
const _boxes = [
  'Calories',
  'Total Fat, grams',
  'Saturated Fat, grams',
  'Trans Fat, grams',
  'Cholesterol, milligrams',
  'Sodium, milligrams',
  'Total Carbohydrate, grams',
  'Dietary Fiber, grams',
  'Total Sugars, grams',
  'Protein, grams',
  'Vitamin D, micrograms',
  'Calcium, milligrams',
  'Iron, milligrams',
  'Potassium, milligrams',
];

/// The text box that reads [label] to a screen reader.
Finder _field(String label) => find.descendant(
  of: find.byWidgetPredicate(
    (w) => w is Semantics && w.properties.label == label,
  ),
  matching: find.byType(EditableText),
);

String _text(WidgetTester tester, String label) =>
    tester.widget<EditableText>(_field(label)).controller.text;

Future<void> _type(WidgetTester tester, String label, String text) async {
  await tester.ensureVisible(_field(label));
  await tester.enterText(_field(label), text);
  await tester.pump();
}

/// Types the serving size and lets the pause and the answer pass.
Future<void> _serving(WidgetTester tester, String text) async {
  await _type(tester, 'Serving size', text);
  await tester.pump(const Duration(milliseconds: 300));
  await tester.pumpAndSettle();
}

/// Whether the row of the panel that reads [text] can be pressed.
bool _tappable(WidgetTester tester, String text) =>
    tester
        .widget<FTappable>(
          find
              .ancestor(
                of: find.text(text),
                matching: find.byWidgetPredicate((w) => w is FTappable),
              )
              .first,
        )
        .onPress !=
    null;

bool _on(WidgetTester tester, String button) =>
    tester
        .widget<FButton>(find.widgetWithText(FButton, button).first)
        .onPress !=
    null;

/// The live sentence, when it promises grams.
final _countsLine = find.textContaining(RegExp('^Counts '));

/// Where the cursor is: a box by its spoken name, one of the form's buttons, or
/// "outside" the form.
String _stop(WidgetTester tester) {
  for (final box in ['Name', 'Serving size', ..._boxes]) {
    if (tester.widget<EditableText>(_field(box)).focusNode.hasFocus) {
      return box;
    }
  }
  for (final button in [_save, 'Cancel']) {
    final text = find.descendant(
      of: find.byType(TypedFoodForm),
      matching: find.text(button),
    );
    if (Focus.of(tester.element(text)).hasPrimaryFocus) {
      return button;
    }
  }
  return 'outside';
}

/// The stops of [times] presses of Tab, with Shift when [back].
Future<List<String>> _tab(
  WidgetTester tester,
  int times, {
  bool back = false,
}) async {
  final stops = <String>[];
  if (back) {
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
  }
  for (var i = 0; i < times; i++) {
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pumpAndSettle();
    stops.add(_stop(tester));
  }
  if (back) {
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
  }
  return stops;
}

Widget _app(Widget home, {double scale = 1}) => MaterialApp(
  theme: buildMaterialTheme(buildForuiTheme()),
  builder: (context, child) => MediaQuery(
    data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)),
    child: FTheme(data: buildForuiTheme(), child: child!),
  ),
  home: home,
);

void _view(WidgetTester tester, Size size) {
  tester.view
    ..physicalSize = size
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

/// [matches] with the match (or the row) of line [position] changed.
Map<String, dynamic> _edited(
  Map<String, dynamic> matches,
  int position, {
  Map<String, dynamic> match = const {},
  Map<String, dynamic> row = const {},
}) => {
  ...matches,
  'items': [
    for (final item in (matches['items'] as List).cast<Map<String, dynamic>>())
      if (item['position'] == position)
        {
          ...item,
          ...row,
          'match': {...item['match'] as Map<String, dynamic>, ...match},
        }
      else
        item,
  ],
};

/// The glaze before anyone typed its paste: line 1 as the library's own
/// "no match" row.
Map<String, dynamic> _untyped() {
  final row = (golden('nutrition_serving_no_usda_food')['lines'] as List)
      .map((line) => (line as Map)['item'] as Map<String, dynamic>)
      .firstWhere((item) => item['raw'] == _paste);
  final rows = golden('nutrition_matches_typed_food');
  return {
    ...rows,
    'items': [
      for (final item in rows['items'] as List)
        (item as Map)['position'] == 1 ? row : item,
    ],
  };
}

/// The ginger's typed food as [figures] and [serving] make it, on the lines
/// [on] of the glaze (its own alone, or the paste's too). SYNTHESIZED: a
/// correction made elsewhere, and the paste on that food.
Map<String, dynamic> _onGinger({
  Map<String, Object> figures = const {},
  String? name,
  String? serving,
  List<int> on = const [3],
}) {
  var rows = golden('nutrition_typed_food_offer');
  final match =
      ((rows['items'] as List)[3] as Map)['match'] as Map<String, dynamic>;
  final typed = match['typed'] as Map<String, dynamic>;
  for (final line in on) {
    rows = _edited(
      rows,
      line,
      match: {
        'fdc_id': match['fdc_id'],
        'typed': {
          ...typed,
          'name': ?name,
          'serving': ?serving,
          'figures': {...typed['figures'] as Map, ...figures},
        },
      },
    );
  }
  return rows;
}

/// The ginger's typed food in [rows].
Map<String, dynamic> _rowOf(Map<String, dynamic> rows) =>
    (((rows['items'] as List)[3] as Map)['match'] as Map)['typed']
        as Map<String, dynamic>;

/// The label [body] with no amount borrowed from a similar food. SYNTHESIZED.
Map<String, dynamic> _unfilled(Map<String, dynamic> body) => {
  ...body,
  'per_serving': {
    for (final MapEntry(:key, :value)
        in (body['per_serving'] as Map<String, dynamic>).entries)
      key: {...value as Map<String, dynamic>}..remove('filled_share'),
  },
};

/// The paste's typed food on a held line. SYNTHESIZED: a pick alone keeps a
/// coating's hold, with no grams.
Map<String, dynamic> _held() => _edited(
  golden('nutrition_typed_food_no_amount'),
  1,
  match: {'hold': 'coating'},
);

/// A server that keeps the ginger's sodium and answers a correction of it as
/// the real one does (docs/API.md, `typed_food.was`): one made on another
/// figure than the stored one is refused, unless it says the stored one.
class _SodiumServer extends TypedFoodServer {
  int sodium = 100;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) {
    this.matches = _onGinger(figures: {'sodium': sodium});
    if (options.data case {'typed_food': final Map<String, dynamic> food}) {
      num figure(Object? of) => ((of! as Map)['figures'] as Map)['sodium']!;
      final taken = {figure(food), figure(food['was'])}.contains(sodium);
      if (taken) {
        sodium = figure(food).toInt();
      }
      putStatus = taken ? 200 : 409;
      put = taken
          ? _onGinger(figures: {'sodium': sodium})
          : golden('nutrition_typed_food_stale');
    }
    return super.fetch(options, requestStream, cancelFuture);
  }
}

void main() {
  late TypedFoodServer server;
  late NutritionCubit cubit;

  setUp(() {
    server = TypedFoodServer()
      ..servings = {
        '1 tsp (4 g)': golden('nutrition_serving_counts'),
        '1 Tbsp (15 g)': golden('nutrition_serving_counts'),
        '1 tsp (5 mL)': golden('nutrition_serving_ml'),
        '3 oz (85 g)': golden('nutrition_serving_weight'),
        // SYNTHESIZED: the same answer to a serving that prints no grams.
        '2 oz (60 mL)': {
          ...golden('nutrition_serving_weight'),
          'ml_as_grams': true,
        },
        '½ can (200 g)': golden('nutrition_serving_can'),
        '100 g': golden('nutrition_serving_unreadable'),
        '2 oz (56 g)': golden('nutrition_serving_no_amount'),
        '1 bar (40 g)': golden('nutrition_serving_silent'),
        '1 egg (50 g)': golden('nutrition_serving_two_foods'),
      };
    cubit = NutritionCubit(server.repository, _slug, section: _section);
  });
  tearDown(() => cubit.close());

  /// The review sheet over [server]'s rows.
  Future<void> openSheet(
    WidgetTester tester, {
    Size view = const Size(900, 1600),
    double scale = 1,
    bool admin = true,
  }) async {
    _view(tester, view);
    // An identical tree never remounts: clear the last one first.
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpWidget(
      RepositoryProvider.value(
        value: server.repository,
        child: _app(
          BlocProvider.value(
            value: cubit,
            child: Builder(
              builder: (context) => Scaffold(
                body: FButton(
                  onPress: () => showReviewSheet(context, isAdmin: admin),
                  child: const Text('open'),
                ),
              ),
            ),
          ),
          scale: scale,
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  /// The sheet with the panel of the line [raw] open, and its form.
  Future<void> openForm(WidgetTester tester, [String raw = _ginger]) async {
    await openSheet(tester);
    await openU30Editor(tester, raw);
    if (find.byType(TypedFoodForm).evaluate().isEmpty) {
      await tapU30(tester, find.text(_closed));
    }
    expect(find.byType(TypedFoodForm), findsOneWidget);
  }

  /// The admin queue, on the paste's line; [tabs]: beside another tab, as on
  /// its page; [head]: under a button, as under the page's tab bar.
  Future<void> openQueue(
    WidgetTester tester, {
    Size view = const Size(1400, 1800),
    double scale = 1,
    PageController? tabs,
    bool head = false,
  }) async {
    _view(tester, view);
    await tester.pumpWidget(
      _app(
        MultiRepositoryProvider(
          providers: [
            RepositoryProvider.value(value: server.repository),
            RepositoryProvider(
              create: (_) => RecipeRepository(dio: server.dio),
            ),
          ],
          child: BlocProvider(
            create: (context) =>
                NutritionReviewCubit(context.read<RecipeRepository>())..load(),
            child: Scaffold(
              body: head
                  ? Column(
                      children: [
                        FButton(onPress: () {}, child: const Text('head')),
                        const Expanded(child: NutritionReviewQueue()),
                      ],
                    )
                  : tabs == null
                  ? const NutritionReviewQueue()
                  : PageView(
                      controller: tabs,
                      children: const [SizedBox(), NutritionReviewQueue()],
                    ),
            ),
          ),
        ),
        scale: scale,
      ),
    );
    await tester.pumpAndSettle();
    await tapU30(tester, find.text(_paste, skipOffstage: false).first);
  }

  /// The ginger's package, typed whole enough to save.
  Future<void> fill(WidgetTester tester) async {
    await _serving(tester, '1 tsp (4 g)');
    await _type(tester, 'Calories', '2');
    await _type(tester, 'Sodium, milligrams', '100');
  }

  /// The form's own Cancel.
  Future<void> cancel(WidgetTester tester) => tapU30(
    tester,
    find.descendant(
      of: find.byType(TypedFoodForm),
      matching: find.text('Cancel'),
    ),
  );

  group('the way in and the form', () {
    testWidgets('the row opens the form in place of the amount; the save '
        'sends what is filled, and closes the panel', (tester) async {
      await openSheet(tester);
      await openU30Editor(tester, _ginger);
      expect(find.byType(TypedFoodForm), findsNothing);
      expect(find.text(_saveMatch), findsOneWidget);
      await tapU30(tester, find.text(_closed));
      expect(find.text(_closed), findsNothing);
      expect(find.text(_open), findsOneWidget);
      expect(find.text(_saveMatch), findsNothing);
      expect(find.text('Amount'), findsNothing);
      // Controls, out of the sheet's selection: a drag in a box is its own.
      for (final text in [_open, _amounts]) {
        expect(
          SelectionContainer.maybeOf(tester.element(find.text(text))),
          isNull,
        );
      }
      // The search stays above.
      expect(find.byType(SearchRow), findsOneWidget);
      expect(_text(tester, 'Name'), 'grated fresh ginger');
      expect(find.text(_hintServing), findsOneWidget);
      expect(find.text(_amounts), findsOneWidget);
      expect(find.text(_needs), findsOneWidget);
      expect(find.text(_everyLine), findsNothing);
      expect(_on(tester, _save), isFalse);
      for (final box in _boxes) {
        expect(_text(tester, box), isEmpty, reason: box);
      }

      await _type(tester, 'Name', ' Ginger ');
      await _serving(tester, ' 1 tsp (4 g) ');
      expect(_on(tester, _save), isFalse, reason: 'no Calories');
      await _type(tester, 'Calories', '2');
      expect(_on(tester, _save), isTrue);
      expect(find.text(_needs), findsNothing);
      await _type(tester, 'Sodium, milligrams', '100');
      await _type(tester, 'Trans Fat, grams', '0');
      await _type(tester, 'Vitamin D, micrograms', '.');
      expect(_on(tester, _save), isFalse, reason: 'a lone point');
      expect(find.text(_needs), findsOneWidget);
      await _type(tester, 'Vitamin D, micrograms', '1.5');
      await tapU30(tester, find.text(_save));

      final put = server.puts.single;
      expect(put.uri.path, '/api/v1/recipes/$_slug/nutrition/matches/3');
      expect(put.uri.queryParameters, {'section': _section});
      expect(put.body, {
        'raw': _ginger,
        'typed_food': {
          'name': 'Ginger',
          'serving': '1 tsp (4 g)',
          'figures': {
            'energy': 2.0,
            'sodium': 100.0,
            'trans': 0.0,
            'vitamin_d': 1.5,
          },
        },
      });
      expect(find.byType(FixPanel), findsNothing);
      expect(cubit.state.offer, isNotNull);
    });

    testWidgets('a serving size with no weight, and a missing one, keep Save '
        'off', (tester) async {
      await openForm(tester);
      await _type(tester, 'Calories', '2');
      expect(_on(tester, _save), isFalse);
      await _serving(tester, '1 tsp');
      expect(_on(tester, _save), isFalse);
      expect(find.text(_needs), findsOneWidget);
      await _serving(tester, '1 tsp (4 g)');
      expect(_on(tester, _save), isTrue);
      expect(server.puts, isEmpty);
    });

    testWidgets('a name left blank is the one it opened with', (tester) async {
      await openForm(tester);
      await fill(tester);
      await _type(tester, 'Name', '  ');
      await tapU30(tester, find.text(_save));
      final food = server.puts.single.body!['typed_food'] as Map;
      expect(food['name'], 'grated fresh ginger');
    });

    testWidgets('the texts are held to what the server takes', (tester) async {
      await openForm(tester);
      await _type(tester, 'Name', 'x' * 250);
      await _type(tester, 'Serving size', 'x' * 250);
      expect(_text(tester, 'Name'), hasLength(200));
      expect(_text(tester, 'Serving size'), hasLength(120));
      // The server counts an emoji as two: 100 of them fit, 101 do not.
      await _type(tester, 'Name', '🫚' * 100);
      expect(_text(tester, 'Name'), '🫚' * 100);
      await _type(tester, 'Name', '🫚' * 101);
      expect(_text(tester, 'Name'), '🫚' * 100);
      await _type(tester, 'Name', 'Ginger');
      expect(_text(tester, 'Name'), 'Ginger');
    });

    testWidgets('Cancel, the heading and a pick close it; it opens anew, and '
        'a pick made before it is dropped', (tester) async {
      await openForm(tester);
      await _type(tester, 'Calories', '2');
      await cancel(tester);
      expect(find.byType(FixPanel), findsOneWidget, reason: 'the form alone');
      expect(find.text(_saveMatch), findsOneWidget);

      await tapU30(tester, find.text(_closed));
      expect(_text(tester, 'Calories'), isEmpty);
      await tapU30(tester, find.text(_open));
      expect(find.byType(TypedFoodForm), findsNothing);

      // A USDA food picked: the form lets it go when it opens, and closes
      // when one is picked under it.
      final row = find.byType(CandidateRow).at(1);
      await tapU30(tester, row);
      expect(_on(tester, _saveMatch), isTrue);
      await tapU30(tester, find.text(_closed));
      expect(tester.widget<CandidateRow>(row).selected, isFalse);
      await tapU30(tester, row);
      expect(find.byType(TypedFoodForm), findsNothing);
      expect(tester.widget<CandidateRow>(row).selected, isTrue);
      expect(_on(tester, _saveMatch), isTrue);
      expect(server.puts, isEmpty);
    });

    testWidgets('an amount typed for a pick goes with the pick', (
      tester,
    ) async {
      await openSheet(tester);
      await openU30Editor(tester, _ginger);
      String amount() => tester
          .widget<EditableText>(find.byType(EditableText).last)
          .controller
          .text;
      final stored = amount();
      await tapU30(tester, find.byType(CandidateRow).at(1));
      await tester.enterText(find.byType(EditableText).last, '50');
      await tester.pump();
      await tapU30(tester, find.text(_closed));
      await tapU30(tester, find.text(_open));
      expect(amount(), stored);
      expect(_on(tester, _saveMatch), isFalse, reason: 'no 50 g of ginger');
      // One typed for the line's own food stays.
      await tester.enterText(find.byType(EditableText).last, '50');
      await tester.pump();
      await tapU30(tester, find.text(_closed));
      await tapU30(tester, find.text(_open));
      expect(amount(), '50');
      expect(_on(tester, _saveMatch), isTrue);
    });

    testWidgets('Tab runs down a column, then down the next', (tester) async {
      await openForm(tester);
      await tester.tap(_field('Name'));
      await tester.pump();
      final order = <String>[];
      for (var i = 0; i < 16; i++) {
        order.add(
          ['Name', 'Serving size', ..._boxes].singleWhere(
            (label) =>
                tester.widget<EditableText>(_field(label)).focusNode.hasFocus,
          ),
        );
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
      }
      expect(order, ['Name', 'Serving size', ..._boxes]);
      expect(
        tester.getTopLeft(_field('Dietary Fiber, grams')).dx,
        greaterThan(tester.getTopLeft(_field('Calories')).dx),
        reason: 'two columns',
      );
    });
  });

  group('Tab and "Next" stay in the form', () {
    /// From the Name to the form's last stop and out, back to the first and
    /// out, and in again.
    Future<void> walk(WidgetTester tester) async {
      await fill(tester);
      final inside = ['Name', 'Serving size', ..._boxes, _save, 'Cancel'];
      await tapU30(tester, _field('Name'));
      expect(_stop(tester), inside.first);
      expect(await _tab(tester, inside.length), [...inside.skip(1), 'outside']);
      expect(await _tab(tester, inside.length + 1, back: true), [
        ...inside.reversed,
        'outside',
      ]);
      expect(await _tab(tester, 1), [inside.first]);
      await tapU30(tester, _field('Serving size'));
      await tester.testTextInput.receiveAction(TextInputAction.next);
      await tester.pumpAndSettle();
      expect(_stop(tester), 'Calories');
      await tester.pump(const Duration(milliseconds: 300));
    }

    for (final view in const [
      Size(900, 700),
      Size(1024, 768),
      Size(1440, 780),
    ]) {
      testWidgets('in the admin queue beside its list, ${view.width.toInt()} '
          'px', (tester) async {
        server.matches = _untyped();
        await openQueue(tester, view: view);
        await tapU30(tester, find.text(_closed));
        await walk(tester);
      });
    }

    // One column, then two: 390 px overflows other rows in the test font.
    for (final width in [600.0, 900.0]) {
      testWidgets('in the review sheet, ${width.toInt()} px', (tester) async {
        await openSheet(tester, view: Size(width, 700));
        await openU30Editor(tester, _ginger);
        await tapU30(tester, find.text(_closed));
        await walk(tester);
      });
    }
  });

  group('what the line counts', () {
    testWidgets('each answer as drawn', (tester) async {
      await openForm(tester, _paste);
      for (final (serving, sentence) in [
        (
          '1 Tbsp (15 g)',
          'Counts 15 g for this line (1 tablespoon = 1 serving).',
        ),
        (
          '1 tsp (5 mL)',
          'Counts 15 g for this line (1 tablespoon = 3 servings; mL read as '
              'grams).',
        ),
        ('3 oz (85 g)', 'Counts 283 g for this line (from its 10 ounces).'),
        (
          '½ can (200 g)',
          'Counts 425 g for this line (from its printed weight).',
        ),
        (
          '2 oz (60 mL)',
          'Counts 283 g for this line (from its 10 ounces; mL read as grams).',
        ),
        ('100 g', _unreadable),
        ('1 egg (50 g)', _twoFoods),
        ('2 oz (56 g)', 'The line gives no amount.'),
      ]) {
        await _serving(tester, serving);
        expect(find.text(sentence), findsOneWidget, reason: serving);
        expect(
          _countsLine,
          sentence.startsWith('Counts') ? findsOneWidget : findsNothing,
        );
        expect(_on(tester, _save), isTrue, reason: serving);
      }
      // Nothing to say: no line under the box, and Save is on.
      await _serving(tester, '1 bar (40 g)');
      expect(find.textContaining('The line'), findsNothing);
      expect(_on(tester, _save), isTrue);
    });

    testWidgets('the grams are bold; what cannot be read is a warning', (
      tester,
    ) async {
      await openForm(tester, _paste);
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();
      final spans = <InlineSpan>[];
      tester.widget<Text>(_countsLine).textSpan!.visitChildren((span) {
        spans.add(span);
        return true;
      });
      expect(
        [
          for (final span in spans)
            if (span.style?.fontWeight == FontWeight.w700) span.toPlainText(),
        ],
        ['15 g'],
      );
      for (final (serving, sentence) in [
        ('100 g', _unreadable),
        ('1 egg (50 g)', _twoFoods),
      ]) {
        await _serving(tester, serving);
        final warned = tester.widget<Text>(find.text(sentence)).style!;
        expect(
          (warned.color, warned.fontWeight),
          (SaltColors.warnInk, FontWeight.w600),
          reason: serving,
        );
      }
    });

    test('two foods: read from the server as the state alone; a state this '
        'app does not know, as nothing', () async {
      Future<ServingPreview?> read(Map<String, dynamic> body) =>
          NutritionRepository(
            goldenDio(body),
          ).servingPreview('pie', 3, raw: 'line', serving: '1 egg (50 g)');
      expect(await read(golden('nutrition_serving_two_foods')), (
        state: ServingState.twoFoods,
        grams: 0.0,
        lineAmount: '',
        servings: '',
        one: false,
        mlAsGrams: false,
      ));
      // SYNTHESIZED: a later server's.
      expect(await read({'state': 'three_foods'}), isNull);
    });

    testWidgets('goes at once when the text changes, and an answer for an '
        'older text never comes back', (tester) async {
      await openForm(tester, _paste);
      const counts = 'Counts 15 g for this line (1 tablespoon = 1 serving).';
      await _serving(tester, '1 Tbsp (15 g)');
      expect(find.text(counts), findsOneWidget);
      // The caret moving changes no text: the sentence stands, unasked.
      final asked = server.requests.length;
      tester.widget<EditableText>(_field('Serving size')).controller.selection =
          const TextSelection.collapsed(offset: 0);
      await tester.pump();
      expect(find.text(counts), findsOneWidget);
      expect(server.requests, hasLength(asked));
      await _type(tester, 'Serving size', '1 Tbsp (15 g');
      expect(find.text(counts), findsNothing);

      final slow = server.gates['1 Tbsp (15 g)'] = Completer();
      await _serving(tester, '1 Tbsp (15 g)');
      await _serving(tester, '100 g');
      slow.complete();
      await tester.pumpAndSettle();
      expect(find.text(counts), findsNothing);
      expect(find.text(_unreadable), findsOneWidget);
    });

    testWidgets('a question that fails says nothing and stops no save', (
      tester,
    ) async {
      await openForm(tester);
      // SYNTHESIZED: the connection drops on a serving no golden answers.
      await _serving(tester, '9 tsp (9 g)');
      await _type(tester, 'Calories', '2');
      expect(_countsLine, findsNothing);
      expect(cubit.state.error, isNull);
      expect(_on(tester, _save), isTrue);
    });
  });

  group('a serving size the form can’t read', () {
    // EXAMPLE INPUT, as a person types it; not a real package's.
    const refused = '1 English muffin (57 g)';
    const reads = '1 muffin (57 g)';

    final sentence = find.text(_cantRead);

    Future<void> leave(WidgetTester tester) =>
        tapU30(tester, _field('Calories'));

    bool cursorIn(WidgetTester tester) =>
        tester.widget<EditableText>(_field('Serving size')).focusNode.hasFocus;

    for (final (way, go) in <(String, Future<void> Function(WidgetTester))>[
      ('a tap in another box', leave),
      ('Tab', (t) => t.sendKeyEvent(LogicalKeyboardKey.tab)),
      (
        'a click on the faded Save',
        (t) => t.tap(find.text(_save), kind: PointerDeviceKind.mouse),
      ),
    ]) {
      testWidgets('is said once the box is left, by $way, not while it is '
          'typed; the line by the buttons stays', (tester) async {
        await openForm(tester);
        await _serving(tester, refused);
        expect(cursorIn(tester), isTrue);
        expect(sentence, findsNothing);
        await go(tester);
        await tester.pumpAndSettle();
        expect(cursorIn(tester), isFalse);
        expect(sentence, findsOneWidget);
        expect(find.text(_needs), findsOneWidget);
        expect(_on(tester, _save), isFalse);
        final said = tester.widget<Text>(sentence).style!;
        expect(
          (said.color, said.fontWeight),
          (SaltColors.warnInk, FontWeight.w600),
        );
        expect(
          find.ancestor(
            of: sentence,
            matching: find.byWidgetPredicate(
              (w) => w is Semantics && w.properties.liveRegion == true,
            ),
          ),
          findsOneWidget,
          reason: 'read out as it comes up',
        );
      });
    }

    testWidgets('stays while it is corrected, goes when it reads, and comes '
        'back only when the box is left again', (tester) async {
      await openForm(tester);
      await _serving(tester, refused);
      await leave(tester);
      await tapU30(tester, _field('Serving size'));
      expect(cursorIn(tester), isTrue);
      expect(sentence, findsOneWidget, reason: 'the cursor back');
      await _type(tester, 'Serving size', '1 muffin (57 g');
      expect(sentence, findsOneWidget, reason: 'another refused text');
      await _type(tester, 'Serving size', reads);
      expect(sentence, findsNothing, reason: 'it reads');
      await _serving(tester, refused);
      expect(cursorIn(tester), isTrue);
      expect(sentence, findsNothing, reason: 'refused again, not left');
      await leave(tester);
      expect(sentence, findsOneWidget, reason: 'left again');
    });

    for (final (name, empty) in [('emptied', ''), ('left blank', '  ')]) {
      testWidgets('goes when the box is $name, which is never said to be '
          'unread', (tester) async {
        await openForm(tester);
        await _serving(tester, empty);
        await leave(tester);
        expect(sentence, findsNothing, reason: 'never typed in');
        await _serving(tester, refused);
        await leave(tester);
        expect(sentence, findsOneWidget);
        await _type(tester, 'Serving size', empty);
        expect(sentence, findsNothing);
        await _serving(tester, refused);
        expect(sentence, findsNothing, reason: 'refused again, not left');
        await _serving(tester, empty);
        await leave(tester);
        expect(sentence, findsNothing);
      });
    }

    testWidgets(
      'is said at once in a form that opens on one kept from before',
      (tester) async {
        await openForm(tester);
        await _serving(tester, refused);
        expect(sentence, findsNothing);
        // The form's heading closes it, and the package row opens a new one.
        await tapU30(tester, find.text(_open));
        expect(find.byType(TypedFoodForm), findsNothing);
        await tester.tap(find.text(_closed));
        await tester.pump();
        expect(_text(tester, 'Serving size'), refused);
        expect(cursorIn(tester), isFalse);
        expect(sentence, findsOneWidget);
        await _serving(tester, reads);
        expect(sentence, findsNothing);
      },
    );

    testWidgets('never stands beside what the line counts', (tester) async {
      await openForm(tester, _paste);
      for (final (serving, counts) in [
        ('1 Tbsp (15 g)', _countsLine),
        ('100 g', find.text(_unreadable)),
      ]) {
        await _serving(tester, serving);
        await leave(tester);
        expect(counts, findsOneWidget, reason: serving);
        expect(sentence, findsNothing, reason: serving);
        await _serving(tester, refused);
        await leave(tester);
        expect(counts, findsNothing, reason: 'after $serving');
        expect(sentence, findsOneWidget, reason: 'after $serving');
      }
    });

    testWidgets('never comes up while a text that reads is typed', (
      tester,
    ) async {
      await openForm(tester);
      for (var end = 1; end <= reads.length; end++) {
        await _type(tester, 'Serving size', reads.substring(0, end));
        expect(sentence, findsNothing, reason: reads.substring(0, end));
      }
      await leave(tester);
      expect(sentence, findsNothing);
      await tester.pump(const Duration(milliseconds: 300));
    });

    testWidgets('is a spoken piece of its own in the sheet’s list, as "Counts '
        '…" is', (tester) async {
      final handle = tester.ensureSemantics();
      await openForm(tester, _paste);
      for (final (serving, said) in [
        (refused, _cantRead),
        (
          '1 Tbsp (15 g)',
          'Counts 15 g for this line (1 tablespoon = 1 serving).',
        ),
      ]) {
        await _serving(tester, serving);
        await leave(tester);
        final piece = tester.getSemantics(find.text(said));
        expect(piece.label, said);
        expect(piece.flagsCollection.isLiveRegion, isTrue);
      }
      handle.dispose();
    });

    testWidgets('stands with the name’s, which is above it', (tester) async {
      await openForm(tester);
      await fill(tester);
      server
        ..put = golden('nutrition_typed_food_name_taken')
        ..putStatus = 422;
      await tapU30(tester, find.text(_save));
      expect(find.text(_taken), findsOneWidget);
      await _serving(tester, refused);
      await leave(tester);
      expect(sentence, findsOneWidget);
      expect(find.text(_taken), findsOneWidget);
      expect(
        tester.getRect(find.text(_taken)).bottom,
        lessThan(tester.getRect(sentence).top),
      );
    });

    testWidgets('stays while the line is being saved', (tester) async {
      await openForm(tester);
      await _serving(tester, refused);
      await leave(tester);
      final gate = server.putGate = Completer();
      server.putDrops = true;
      unawaited(cubit.override(3, raw: _ginger, skipped: true));
      await tester.pump();
      await tester.pump();
      bool saving() =>
          tester.widget<TypedFoodForm>(find.byType(TypedFoodForm)).saving;
      expect(saving(), isTrue);
      expect(sentence, findsOneWidget);
      gate.complete();
      await tester.pumpAndSettle();
      expect(saving(), isFalse);
      expect(sentence, findsOneWidget);
    });

    testWidgets('its box’s focus node goes with the form', (tester) async {
      await openForm(tester);
      final box = tester.widget<EditableText>(_field('Serving size'));
      await cancel(tester);
      expect(find.byType(TypedFoodForm), findsNothing);
      // A disposed node takes no listener.
      expect(() => box.focusNode.addListener(() {}), throwsFlutterError);
    });

    test('the hint and the sentence show only what the form reads', () {
      List<String> examples(String text) => [
        for (final example in RegExp(
          r'\S+ \w+ \([\d.]+ \w+\)',
        ).allMatches(text))
          example[0]!,
      ];
      expect(examples(_hintServing), ['¼ tsp (0.6 g)']);
      expect(examples(_cantRead), [
        '¼ tsp (0.6 g)',
        '1 egg (50 g)',
        '1 can (355 mL)',
      ]);
      for (final example in [
        ...examples(_hintServing),
        ...examples(_cantRead),
      ]) {
        expect(parsePackageServing(example), isNotNull, reason: example);
      }
    });
  });

  group("the library's 18 lines with no USDA food", () {
    final lines = (golden('nutrition_serving_no_usda_food')['lines'] as List)
        .cast<Map<String, dynamic>>();

    testWidgets('each opens the form under its own name, and is told what it '
        'counts', (tester) async {
      _view(tester, const Size(700, 1600));
      final drawn = <String>[];
      for (final line in lines) {
        final match = IngredientMatch.fromJson(
          line['item'] as Map<String, dynamic>,
        );
        final serving = line['serving'] as String;
        server.servings = {serving: line['answer'] as Map<String, dynamic>};
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpWidget(
          _app(
            Scaffold(
              body: SingleChildScrollView(
                child: BlocProvider.value(
                  value: cubit,
                  child: FixPanel(match: match, busy: false, onDone: () {}),
                ),
              ),
            ),
          ),
        );
        await tapU30(tester, find.text(_closed));
        await _serving(tester, serving);
        await _type(tester, 'Calories', '0');
        expect(_on(tester, _save), isTrue, reason: match.raw);
        drawn.add(
          '${match.raw} | ${_text(tester, 'Name')} | '
          '${tester.widget<Text>(_countsLine).textSpan!.toPlainText()}',
        );
      }
      expect(drawn, [
        '2 teaspoons harissa | harissa | Counts 10 g for this line '
            '(2 teaspoons = 2 servings).',
        '1½ teaspoons Old Bay seasoning | Old Bay seasoning | Counts 3.6 g '
            'for this line (1½ teaspoons = 6 servings).',
        '½ teaspoon Old Bay seasoning | Old Bay seasoning | Counts 1.2 g for '
            'this line (½ teaspoon = 2 servings).',
        '2 teaspoons Thai red curry paste | Thai red curry paste | Counts '
            '10 g for this line (2 teaspoons = ⅔ serving).',
        '2–4 tablespoons Thai red curry paste | Thai red curry paste | '
            'Counts 45 g for this line (2–4 tablespoons (the midpoint) = 3 '
            'servings).',
        '1 tablespoon red curry paste | red curry paste | Counts 15 g for '
            'this line (1 tablespoon = 1 serving).',
        '1 tablespoon red curry paste | red curry paste | Counts 15 g for '
            'this line (1 tablespoon = 1 serving).',
        '1½ teaspoons Old Bay seasoning | Old Bay seasoning | Counts 3.6 g '
            'for this line (1½ teaspoons = 6 servings).',
        '1½ tablespoons finely ground espresso beans | finely ground '
            'espresso beans | Counts 7.5 g for this line (1½ tablespoons = '
            '1½ servings).',
        '1 teaspoon ground sumac | ground sumac | Counts 3.0 g for this line '
            '(1 teaspoon = 1 serving).',
        '2 tablespoons mild biber salçası | mild biber salçası | Counts 34 g '
            'for this line (2 tablespoons = 2 servings).',
        '1½ teaspoons amchoor | amchoor | Counts 3.0 g for this line '
            '(1½ teaspoons = 1½ servings).',
        '¼ teaspoon kalonji | kalonji | Counts 0.8 g for this line '
            '(¼ teaspoon = ¼ serving).',
        '8 candied cherries (optional) | candied cherries | Counts 40 g for '
            'this line (8 = 8 servings).',
        '2 tablespoons red curry paste | red curry paste | Counts 30 g for '
            'this line (2 tablespoons = 2 servings).',
        '2 teaspoons shrimp paste | shrimp paste | Counts 12 g for this line '
            '(2 teaspoons = 2 servings).',
        '2 tablespoons kecap manis | kecap manis | Counts 30 g for this line '
            '(2 tablespoons = 2 servings; mL read as grams).',
        '⅓ cup za’atar | za’atar | Counts 43 g for this line '
            '(⅓ cup = 5⅓ servings).',
      ]);
    });
  });

  group('a save that fails', () {
    testWidgets('leaves the form open and filled', (tester) async {
      await openForm(tester);
      await fill(tester);
      server.putDrops = true;
      await tapU30(tester, find.text(_save));
      expect(find.textContaining("Couldn't reach"), findsOneWidget);
      expect(_text(tester, 'Serving size'), '1 tsp (4 g)');
      expect(_text(tester, 'Sodium, milligrams'), '100');
      expect(_text(tester, 'Total Fat, grams'), isEmpty);
      expect(_on(tester, _save), isTrue);
      expect(find.text(_taken), findsNothing);
      server.putDrops = false;
      await tapU30(tester, find.text(_save));
      expect(find.byType(FixPanel), findsNothing);
      expect(server.puts, hasLength(2));
    });

    testWidgets('and what it sent is there when the panel opens again, until '
        'Cancel', (tester) async {
      await openForm(tester);
      await fill(tester);
      server.putDrops = true;
      await tapU30(tester, find.text(_save));
      await openForm(tester);
      expect(_text(tester, 'Sodium, milligrams'), '100');
      expect(_countsLine, findsNothing, reason: 'its pause');
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();
      expect(_countsLine, findsOneWidget);
      await cancel(tester);
      await tapU30(tester, find.text(_closed));
      expect(_text(tester, 'Sodium, milligrams'), isEmpty);
    });

    testWidgets('for a line that moved keeps the draft for the line where its '
        'text now stands', (tester) async {
      await openForm(tester);
      await fill(tester);
      // SYNTHESIZED: a save moved the ginger to the top; the refusal's words.
      final items = [...server.matches['items'] as List];
      items.insert(0, items.removeAt(3));
      server
        ..matches = {
          'items': [
            for (final (at, item) in items.indexed)
              {...item as Map<String, dynamic>, 'position': at},
          ],
        }
        ..put = {
          'error': {'code': 'line_moved', 'message': 'moved', 'position': 0},
        }
        ..putStatus = 409;
      await tapU30(tester, find.text(_save));
      expect(find.byType(TypedFoodForm), findsNothing);
      await openU30Editor(tester, _ginger);
      expect(_text(tester, 'Serving size'), '1 tsp (4 g)');
      expect(_text(tester, 'Sodium, milligrams'), '100');
      server
        ..put = golden('nutrition_typed_food_offer')
        ..putStatus = 200;
      await tapU30(tester, find.text(_save));
      expect(server.puts.last.uri.path, endsWith('/matches/0'));
      await tester.pump(const Duration(milliseconds: 300));
    });

    testWidgets('for its name says so under the Name until the name changes', (
      tester,
    ) async {
      await openForm(tester);
      await fill(tester);
      await _type(tester, 'Name', 'Red curry paste');
      server
        ..put = golden('nutrition_typed_food_name_taken')
        ..putStatus = 422;
      await tapU30(tester, find.text(_save));
      final said = tester.widget<Text>(find.text(_taken));
      expect(
        (said.style!.color, said.style!.fontWeight),
        (SaltColors.warnInk, FontWeight.w600),
      );
      expect(
        tester.getTopLeft(find.text(_taken)).dy,
        greaterThan(tester.getBottomLeft(_field('Name')).dy),
      );
      expect(
        tester.getTopLeft(find.text(_taken)).dy,
        lessThan(tester.getTopLeft(_field('Calories')).dy),
      );
      expect(cubit.state.error, isNull);
      expect(_text(tester, 'Sodium, milligrams'), '100');
      await _type(tester, 'Calories', '3');
      expect(find.text(_taken), findsOneWidget);
      await _type(tester, 'Name', 'Ginger');
      expect(find.text(_taken), findsNothing);
      server
        ..put = golden('nutrition_typed_food_offer')
        ..putStatus = 200;
      await tapU30(tester, find.text(_save));
      expect(find.byType(FixPanel), findsNothing);
    });
  });

  group('what was typed is kept', () {
    /// A package half typed, the serving size's bracket still open.
    const half = ('1 Tbsp (15 g', '20', '570');

    Future<void> typeHalf(WidgetTester tester) async {
      await _type(tester, 'Serving size', half.$1);
      await _type(tester, 'Calories', half.$2);
      await _type(tester, 'Sodium, milligrams', half.$3);
    }

    (String, String, String) standing(WidgetTester tester) => (
      _text(tester, 'Serving size'),
      _text(tester, 'Calories'),
      _text(tester, 'Sodium, milligrams'),
    );

    /// The form of the line [raw] again, whatever closed it: the panel's
    /// button and the package row where they are shut.
    Future<void> again(WidgetTester tester, String raw) async {
      if (find.byType(FixPanel).evaluate().isEmpty) {
        await openU30Editor(tester, raw);
      }
      if (find.byType(TypedFoodForm).evaluate().isEmpty) {
        await tapU30(tester, find.text(_closed));
      }
    }

    Future<void> tapTab(WidgetTester tester, Finder tab) async {
      await tester.tap(tab, kind: PointerDeviceKind.mouse);
      await tester.pumpAndSettle();
    }

    for (final (way, raw, leave)
        in <(String, String, Future<void> Function(WidgetTester))>[
          ('the form’s heading', _ginger, (t) => tapU30(t, find.text(_open))),
          (
            'a candidate tapped',
            _ginger,
            (t) => tapU30(t, find.byType(CandidateRow).at(1)),
          ),
          (
            'the Guided tab and back',
            _paste,
            (t) async {
              await tapTab(t, find.textContaining('Guided ('));
              await tapTab(t, find.text('List'));
            },
          ),
          (
            'Esc, and the sheet opened again',
            _paste,
            (t) async {
              await t.sendKeyEvent(LogicalKeyboardKey.escape);
              await t.pumpAndSettle();
              expect(find.text('Ingredient matches'), findsNothing);
              await tapU30(t, find.text('open'));
            },
          ),
          (
            'a click beside the sheet, and the sheet opened again',
            _paste,
            (t) async {
              await t.tapAt(const Offset(10, 800));
              await t.pumpAndSettle();
              expect(find.text('Ingredient matches'), findsNothing);
              await tapU30(t, find.text('open'));
            },
          ),
        ]) {
      testWidgets('through $way', (tester) async {
        server.matches = _untyped();
        await openForm(tester, raw);
        await typeHalf(tester);
        await leave(tester);
        await again(tester, raw);
        expect(standing(tester), half);
        expect(server.puts, isEmpty);
        await tester.pump(const Duration(milliseconds: 300));
      });
    }

    testWidgets('through a scroll that takes the form out of the list', (
      tester,
    ) async {
      server.matches = _untyped();
      await openSheet(tester, view: const Size(760, 700));
      await again(tester, _paste);
      await typeHalf(tester);
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      await tapU30(tester, find.text('Counted — looks good'));
      final list = find
          .ancestor(
            of: find.text('Counted — looks good'),
            matching: find.byType(Scrollable),
          )
          .first;
      Future<void> scroll(double by, {required bool until}) async {
        for (var i = 0; i < 20; i++) {
          final there = find
              .byType(TypedFoodForm, skipOffstage: false)
              .evaluate()
              .isNotEmpty;
          if (!until && !there) {
            return;
          }
          await tester.drag(list, Offset(0, by), warnIfMissed: false);
          await tester.pumpAndSettle();
        }
      }

      await scroll(-350, until: false);
      expect(find.byType(TypedFoodForm, skipOffstage: false), findsNothing);
      await scroll(350, until: true);
      await again(tester, _paste);
      expect(standing(tester), half);
      await tester.pump(const Duration(milliseconds: 300));
    });

    testWidgets('through the save of another line, one text per line', (
      tester,
    ) async {
      final saved = server.matches;
      server
        ..matches = _untyped()
        ..servings = {};
      await openForm(tester);
      await fill(tester);
      server.putDrops = true;
      await tapU30(tester, find.text(_save));
      // The paste, the last line that needs attention: its save fails too.
      await openForm(tester, _paste);
      await _serving(tester, '1 Tbsp (15 g)');
      await _type(tester, 'Calories', '20');
      await tapU30(tester, find.text(_save));
      await openForm(tester);
      expect(standing(tester), ('1 tsp (4 g)', '2', '100'));
      await openForm(tester, _paste);
      expect(standing(tester), ('1 Tbsp (15 g)', '20', ''));
      server
        ..putDrops = false
        ..put = saved;
      await tapU30(tester, find.text(_save));
      expect(find.byType(FixPanel), findsNothing);
      await again(tester, _ginger);
      expect(standing(tester), ('1 tsp (4 g)', '2', '100'));
      await tester.pump(const Duration(milliseconds: 300));
    });

    testWidgets('for its own line when two have the same text', (tester) async {
      // SYNTHESIZED: the lime juice reads as the ginger does.
      server
        ..matches = _edited(
          golden('nutrition_matches_typed_food'),
          7,
          row: {'raw': _ginger},
        )
        ..servings = {};

      /// The form of the line at [position], its button and row pressed.
      Future<void> openAt(int position) async {
        await openSheet(tester);
        await tapU30(
          tester,
          find.descendant(
            of: find.byWidgetPredicate(
              (w) =>
                  w.runtimeType.toString() == '_MatchRow' &&
                  w.key.toString().contains('ok-$position'),
            ),
            matching: find.text('Adjust…'),
          ),
        );
        if (find.byType(TypedFoodForm).evaluate().isEmpty) {
          await tapU30(tester, find.text(_closed));
        }
        final form = tester.widget<TypedFoodForm>(find.byType(TypedFoodForm));
        expect(form.match.position, position);
      }

      await openAt(3);
      await typeHalf(tester);
      await openAt(7);
      expect(standing(tester), ('', '', ''));
      await openAt(3);
      expect(standing(tester), half);
      await tester.pump(const Duration(milliseconds: 300));
    });

    for (final failed in [true, false]) {
      testWidgets('through another line of the admin queue, '
          '${failed ? 'its save dropped' : 'nothing sent'}', (tester) async {
        server
          ..matches = _untyped()
          ..servings = {};
        await openQueue(tester);
        await tapU30(tester, find.text(_closed));
        if (failed) {
          await _serving(tester, '1 Tbsp (15 g)');
          await _type(tester, 'Calories', '20');
          await _type(tester, 'Sodium, milligrams', '570');
          server.putDrops = true;
          await tapU30(tester, find.text(_save));
        } else {
          await typeHalf(tester);
        }
        await tapU30(tester, find.text('1 pound oysters, scrubbed').first);
        await tapU30(tester, find.text(_paste).first);
        expect(find.byType(TypedFoodForm), findsOneWidget);
        expect(standing(tester), (
          failed ? '1 Tbsp (15 g)' : half.$1,
          '20',
          '570',
        ));
        await tester.pump(const Duration(milliseconds: 300));
        await tester.pumpWidget(const SizedBox.shrink());
      });
    }

    testWidgets('when the page is left and opened again: another cubit, the '
        'app’s one repository', (tester) async {
      final repository = server.repository;
      Future<void> page() async {
        await cubit.close();
        cubit = NutritionCubit(repository, _slug, section: _section);
      }

      await page();
      await openForm(tester);
      await typeHalf(tester);
      await page();
      await openSheet(tester);
      await openU30Editor(tester, _ginger);
      expect(standing(tester), half);
      await tester.pump(const Duration(milliseconds: 300));
    });

    testWidgets('when a compute ends while the form is half filled: it stays '
        'up, or comes back where the line has gone', (tester) async {
      await openForm(tester);
      await typeHalf(tester);
      Future<void> compute() async {
        unawaited(cubit.compute());
        await tester.pump(const Duration(seconds: 2));
        await tester.pumpAndSettle();
      }

      await compute();
      expect(standing(tester), half);
      // SYNTHESIZED: the ginger lost its grams, and stands with the lines
      // that need attention.
      server.matches = _edited(
        server.matches,
        3,
        match: {'grams': null, 'gram_source': null, 'gram_basis': null},
      );
      await compute();
      await again(tester, _ginger);
      expect(standing(tester), half);
      await tester.pump(const Duration(milliseconds: 300));
    });

    testWidgets('until Cancel, or a decision on the line', (tester) async {
      await openForm(tester);
      await typeHalf(tester);
      await cancel(tester);
      await tapU30(tester, find.text(_closed));
      expect(standing(tester), ('', '', ''));
      await typeHalf(tester);
      await tapU30(tester, find.byType(CandidateRow).at(1));
      server.put = golden('nutrition_matches_typed_food');
      await tapU30(tester, find.text(_saveMatch));
      expect(find.byType(FixPanel), findsNothing);
      await again(tester, _ginger);
      expect(standing(tester), ('', '', ''));
    });

    testWidgets('as the food is saved, not as it was typed: nothing is left '
        'over where the panel stays up', (tester) async {
      server
        ..matches = golden('nutrition_typed_food_no_amount')
        ..put = golden('nutrition_typed_food_no_amount');
      await openQueue(tester);
      await tapU30(tester, find.text(_closed));
      await _type(tester, 'Name', ' Red curry paste ');
      await _type(tester, 'Calories', '133.0');
      final label = server.labelGate = Completer();
      await tester.ensureVisible(find.text(_save));
      await tester.pumpAndSettle();
      await tester.tap(find.text(_save));
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 10));
      }
      // A key more, while the label is on its way: not taken.
      expect(find.byType(TypedFoodForm), findsOneWidget);
      await tester.enterText(_field('Calories'), '1330');
      expect(_text(tester, 'Calories'), '133.0');
      label.complete();
      await tester.pumpAndSettle();
      expect(find.byType(TypedFoodForm), findsNothing);
      await tapU30(tester, find.text(_closed));
      expect(_text(tester, 'Name'), 'Red curry paste');
      expect(_text(tester, 'Calories'), '133');
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('as the food is saved, also where the answer already holds a '
        'correction made elsewhere since', (tester) async {
      Map<String, dynamic> now(num energy) {
        final rows = golden('nutrition_typed_food_no_amount');
        final match = ((rows['items'] as List)[1] as Map)['match'] as Map;
        final typed = match['typed'] as Map<String, dynamic>;
        return _edited(
          rows,
          1,
          match: {
            'typed': {
              ...typed,
              'figures': {...typed['figures'] as Map, 'energy': energy},
            },
          },
        );
      }

      server
        ..matches = golden('nutrition_typed_food_no_amount')
        // SYNTHESIZED: 150 was sent, and corrected to 160 before the answer.
        ..put = now(160);
      await openQueue(tester);
      await tapU30(tester, find.text(_closed));
      await _type(tester, 'Calories', '150');
      final label = server.labelGate = Completer();
      await tapU30(tester, find.text(_save));
      // The new rows are in, the form still up until the label is.
      expect(find.byType(TypedFoodForm), findsOneWidget);
      label.complete();
      await tester.pumpAndSettle();
      expect(find.byType(TypedFoodForm), findsNothing);
      await tapU30(tester, find.text(_closed));
      expect(_text(tester, 'Calories'), '160');
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('and nothing is typed into the line’s form while the save is '
        'on its way, also in the one Guided opens meanwhile', (tester) async {
      server
        ..matches = _untyped()
        ..putDrops = true;
      await openForm(tester, _paste);
      await _serving(tester, '1 Tbsp (15 g)');
      await _type(tester, 'Calories', '20');
      final gate = server.putGate = Completer();
      await tester.ensureVisible(find.text(_save));
      await tester.pumpAndSettle();
      await tester.tap(find.text(_save));
      await tester.pump();
      Future<void> refuses() async {
        for (final (box, typed, stands) in [
          ('Calories', '200', '20'),
          ('Serving size', '1 tsp (9 g)', '1 Tbsp (15 g)'),
        ]) {
          await _type(tester, box, typed);
          expect(_text(tester, box), stands);
        }
      }

      await refuses();
      await tapU30(tester, find.text('Guided (1)'));
      expect(find.byType(TypedFoodForm), findsOneWidget);
      await refuses();
      // The answer is lost: the boxes take text again.
      gate.complete();
      await tester.pumpAndSettle();
      await _type(tester, 'Calories', '200');
      expect(_text(tester, 'Calories'), '200');
      // Another line's save holds this one's boxes no more than it drops them.
      final other = server.putGate = Completer();
      unawaited(
        cubit.override(7, raw: '1 tablespoon lime juice', skipped: true),
      );
      await tester.pump();
      expect(_on(tester, _save), isFalse);
      await _type(tester, 'Calories', '210');
      expect(_text(tester, 'Calories'), '210');
      other.complete();
      await tester.pumpAndSettle();
      await tester.pump(const Duration(milliseconds: 300));
    });
  });

  testWidgets('a correction saved in the admin queue leaves nothing behind '
      'when the queue moves on before its label is read', (tester) async {
    server
      ..matches = golden('nutrition_typed_food_no_amount')
      ..put = golden('nutrition_matches_typed_food');
    await openQueue(tester);
    await tapU30(tester, find.text(_closed));
    await _type(tester, 'Name', ' Red curry paste ');
    await _serving(tester, ' 1 Tbsp (15 g) ');
    await _type(tester, 'Calories', '20.0');
    int reads() => server.requests
        .where((r) => r.uri.path.endsWith('/admin/nutrition_review'))
        .length;
    final before = reads();
    final label = server.labelGate = Completer();
    await tapU30(tester, find.text(_save));
    expect(reads(), before + 1, reason: 'moved on');
    server.matches = golden('nutrition_matches_typed_food');
    await tapU30(tester, find.text('1 pound oysters, scrubbed').first);
    label.complete();
    await tester.pumpAndSettle();
    await tapU30(tester, find.text(_paste).first);
    expect(_text(tester, 'Name'), 'Red curry paste');
    expect(_text(tester, 'Serving size'), '1 Tbsp (15 g)');
    expect(_text(tester, 'Calories'), '20');
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpWidget(const SizedBox.shrink());
  });

  group('a name already typed', () {
    /// Saves the open form, refused for its name.
    Future<void> refused(WidgetTester tester) async {
      server
        ..put = golden('nutrition_typed_food_name_taken')
        ..putStatus = 422;
      await tapU30(tester, find.text(_save));
      expect(find.text(_taken), findsOneWidget);
      expect(cubit.state.error, isNull);
    }

    testWidgets('is said on a line that got a typed food meanwhile, and the '
        'form stays a new food’s, also when it opens again', (tester) async {
      // SYNTHESIZED: the paste on a USDA food, then on its typed one.
      server.matches = _edited(
        golden('nutrition_matches_typed_food'),
        1,
        match: {'typed': null, 'fdc_id': 170931, 'data_type': 'SR Legacy'},
      );
      await openForm(tester, _paste);
      await _serving(tester, '2 tsp (10 g)');
      await _type(tester, 'Calories', '30');
      server.put = golden('nutrition_matches_typed_food');
      unawaited(cubit.override(3, raw: _ginger, skipped: true));
      await tester.pumpAndSettle();
      await refused(tester);
      expect(_text(tester, 'Calories'), '30');
      await openSheet(tester);
      await openU30Editor(tester, _paste);
      expect(find.text(_taken), findsOneWidget);
      expect(find.text(_everyLine), findsNothing);
      expect(_text(tester, 'Calories'), '30');
      await _type(tester, 'Name', 'Mae Ploy');
      expect(find.text(_taken), findsNothing);
      server
        ..put = golden('nutrition_matches_typed_food')
        ..putStatus = 200;
      await tapU30(tester, find.text(_save));
      expect(server.puts.last.body!['typed_food'], {
        'name': 'Mae Ploy',
        'serving': '2 tsp (10 g)',
        'figures': {'energy': 30.0},
      });
      expect(find.byType(FixPanel), findsNothing);
      await tester.pump(const Duration(milliseconds: 300));
    });

    testWidgets('has the list and the search beside it when the sheet is '
        'opened again', (tester) async {
      server.matches = golden('nutrition_typed_food_no_amount');
      await openForm(tester, _paste);
      await _type(tester, 'Name', 'Ginger');
      await refused(tester);
      await openSheet(tester);
      await openU30Editor(tester, _paste);
      expect(find.text(_taken), findsOneWidget);
      expect(find.byType(CandidateRow), findsWidgets);
      expect(find.byType(SearchRow), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 300));
    });

    /// The list and the search stand above the sentence that names them, on
    /// screen or a scroll away.
    void listAbove(WidgetTester tester) {
      double y(Finder finder) => tester.getTopLeft(finder).dy;
      expect(find.byType(CandidateRow), findsWidgets);
      final order = [
        y(find.textContaining('Wrong food?')),
        y(find.byType(CandidateRow).first),
        y(find.byType(SearchRow)),
        y(find.text(_open)),
        y(find.text(_taken)),
      ];
      expect(order, [...order]..sort());
    }

    testWidgets('on a line that waits for an amount, opens the list and the '
        'search above it', (tester) async {
      server.matches = golden('nutrition_typed_food_no_amount');
      await openForm(tester, _paste);
      expect(find.byType(SearchRow), findsNothing);
      await _type(tester, 'Name', 'Ginger');
      await refused(tester);
      listAbove(tester);
      // Opened once: shut by hand it stays shut, the form with its text up.
      await tapU30(tester, find.textContaining('Wrong food?'));
      expect(find.byType(SearchRow), findsNothing);
      await _type(tester, 'Calories', '30');
      expect(find.byType(SearchRow), findsNothing);
      expect(_text(tester, 'Name'), 'Ginger');
      unawaited(cubit.reread());
      await tester.pumpAndSettle();
      expect(cubit.state.nameTaken, isTrue);
      expect(find.byType(SearchRow), findsNothing);
      await openSheet(tester);
      await openU30Editor(tester, _paste);
      listAbove(tester);
      await tester.pump(const Duration(milliseconds: 300));
    });

    testWidgets('opens nothing on another line that waits for an amount', (
      tester,
    ) async {
      server.matches = golden('nutrition_typed_food_no_amount');
      await openSheet(tester, view: const Size(700, 3000));
      await openU30Editor(tester, _paste);
      await openU30Editor(tester, _ginger);
      expect(find.byType(FixPanel), findsNWidgets(2));
      expect(find.byType(TypedFoodForm), findsOneWidget);
      await _type(tester, 'Name', 'Red curry paste');
      await refused(tester);
      expect(find.byType(SearchRow), findsOneWidget, reason: 'the ginger’s');
      await tester.pump(const Duration(milliseconds: 300));
    });

    testWidgets('opens them also in Guided, opened while the save was on its '
        'way', (tester) async {
      server
        ..matches = golden('nutrition_typed_food_no_amount')
        ..put = golden('nutrition_typed_food_name_taken')
        ..putStatus = 422;
      await openForm(tester, _paste);
      await _type(tester, 'Name', 'Ginger');
      final gate = server.putGate = Completer();
      await tester.ensureVisible(find.text(_save));
      await tester.pumpAndSettle();
      await tester.tap(find.text(_save));
      await tester.pump();
      await tapU30(tester, find.text('Guided (1)'));
      expect(find.byType(TypedFoodForm), findsOneWidget);
      expect(find.byType(SearchRow), findsNothing);
      gate.complete();
      await tester.pumpAndSettle();
      listAbove(tester);
      await tester.pump(const Duration(milliseconds: 300));
    });

    testWidgets('holds the admin queue no more once "Enter edible grams" took '
        'the form’s place', (tester) async {
      server.matches = _held();
      await openQueue(tester);
      await tapU30(tester, find.text(_closed));
      await _type(tester, 'Name', 'Ginger');
      await refused(tester);
      bool holds() => tester
          .element(find.byType(FixPanel))
          .read<NutritionCubit>()
          .state
          .nameTaken;
      expect(holds(), isTrue);
      await tapU30(tester, find.text('Enter edible grams'));
      expect(holds(), isFalse);
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpWidget(const SizedBox.shrink());
    });

    for (final (how, close) in <(String, Finder)>[
      ('its heading', find.text(_open)),
      ('a candidate', find.byType(CandidateRow)),
    ]) {
      testWidgets('holds the admin queue no more once the form is closed by '
          '$how: "Not now" moves on', (tester) async {
        int reads() => server.requests
            .where((r) => r.uri.path.endsWith('/admin/nutrition_review'))
            .length;
        server.matches = _untyped();
        await openQueue(tester);
        // The paste saved, its offer standing. SYNTHESIZED: its count.
        await tapU30(tester, find.text(_closed));
        await _serving(tester, '1 Tbsp (15 g)');
        await _type(tester, 'Calories', '20');
        server.put = _edited(
          golden('nutrition_matches_typed_food'),
          1,
          row: {'others': 1, 'others_lines': 1},
        );
        await tapU30(tester, find.text(_save));
        expect(find.text('Not now'), findsOneWidget);
        if (find.byType(TypedFoodForm).evaluate().isEmpty) {
          await tapU30(tester, find.text(_closed));
        }
        await _type(tester, 'Name', 'Ginger');
        await refused(tester);
        await tapU30(tester, close.first);
        expect(find.byType(TypedFoodForm), findsNothing);
        final before = reads();
        await tapU30(tester, find.text('Not now'));
        expect(reads(), before + 1);
        await tester.pump(const Duration(milliseconds: 300));
        await tester.pumpWidget(const SizedBox.shrink());
      });
    }
  });

  group('a correction, when the food was corrected elsewhere', () {
    const moved =
        'This line moved since the list was loaded (the recipe was edited). '
        'The list is refreshed: check the line and try again.';

    /// The PUT refused as made on an older reading; the rows are [now].
    void stale(Map<String, dynamic> now) => server
      ..put = golden('nutrition_typed_food_stale')
      ..putStatus = 409
      ..matches = now;

    void lands() => server
      ..put = golden('nutrition_typed_food_saved_on_was')
      ..putStatus = 200;

    /// The last edit sent: its serving and sodium, and those it was made on.
    List<Object?> sent() {
      final food = server.puts.last.body!['typed_food'] as Map;
      final was = food['was'] as Map;
      expect(was.keys, ['name', 'serving', 'figures']);
      return [
        food['serving'],
        (food['figures'] as Map)['sodium'],
        was['serving'],
        (was['figures'] as Map)['sodium'],
      ];
    }

    (String, String) standing(WidgetTester tester) =>
        (_text(tester, 'Serving size'), _text(tester, 'Sodium, milligrams'));

    /// The rows are read again under the open form: another line's skip
    /// answers with [rows].
    Future<void> reread(WidgetTester tester, Map<String, dynamic> rows) async {
      server
        ..put = rows
        ..putStatus = 200;
      unawaited(
        cubit.override(7, raw: '1 tablespoon lime juice', skipped: true),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('is refused once: the form stays filled, takes the food as it '
        'is now, and lands at the second press', (tester) async {
      server.matches = golden('nutrition_typed_food_offer');
      await openForm(tester);
      await _type(tester, 'Sodium, milligrams', '180');
      stale(golden('nutrition_typed_food_edited'));
      await tapU30(tester, find.text(_save));
      expect(sent(), ['1 tsp (4 g)', 180, '1 tsp (4 g)', 100]);
      expect(find.text(moved), findsOneWidget);
      expect(standing(tester), ('1 tsp (6 g)', '180'));
      lands();
      await tapU30(tester, find.text(_save));
      expect(sent(), ['1 tsp (6 g)', 180, '1 tsp (6 g)', 100]);
      expect(find.byType(FixPanel), findsNothing);
      expect(cubit.state.error, isNull);
      await tester.pump(const Duration(milliseconds: 300));
    });

    testWidgets('is refused once also where the food as it is now moves the '
        'line to another group', (tester) async {
      server.matches = _onGinger();
      await openForm(tester);
      await _type(tester, 'Sodium, milligrams', '180');
      // SYNTHESIZED: a serving size the line cannot be read through.
      stale(
        _edited(
          _onGinger(serving: '100 g'),
          3,
          match: {'grams': null, 'gram_source': null, 'gram_basis': null},
        ),
      );
      await tapU30(tester, find.text(_save));
      expect(find.text(moved), findsOneWidget);
      expect(find.text('Needs your attention'), findsOneWidget);
      expect(standing(tester), ('100 g', '180'));
      // Once: the sheet opened again shows its rows closed, as always.
      await openSheet(tester);
      expect(find.byType(FixPanel), findsNothing);
      await tester.pump(const Duration(milliseconds: 300));
    });

    // The other way: the food as it is now can weigh the line, which goes to
    // the counted ones, a group that is shut while another line needs a look.
    for (final guided in [false, true]) {
      testWidgets('is refused once also where the line is counted now, '
          '${guided ? 'and Guided is left for the list' : 'in the list'}', (
        tester,
      ) async {
        // SYNTHESIZED: a second line with no amount.
        Map<String, dynamic> two(Map<String, dynamic> rows) => _edited(
          rows,
          0,
          match: {'grams': null, 'gram_source': null, 'gram_basis': null},
        );
        server.matches = two(golden('nutrition_typed_food_no_amount'));
        await openSheet(tester);
        if (guided) {
          await tapU30(tester, find.text('Guided (2)'));
          if (find.text(_paste).evaluate().isEmpty) {
            await tapU30(tester, find.text('Keep → next'));
          }
        } else {
          await openU30Editor(tester, _paste);
        }
        await tapU30(tester, find.text(_closed));
        await _type(tester, 'Total Sugars, grams', '7');
        stale(two(golden('nutrition_matches_typed_food')));
        await tapU30(tester, find.text(_save));
        expect(find.text(moved), findsOneWidget);
        if (guided) {
          expect(find.text('Guided (1)'), findsOneWidget);
          expect(find.byType(TypedFoodForm), findsNothing);
          await tapU30(tester, find.text('List'));
        }
        expect(find.byType(TypedFoodForm), findsOneWidget);
        expect(_text(tester, 'Name'), 'Red curry paste');
        expect(_text(tester, 'Serving size'), '1 Tbsp (15 g)');
        expect(_text(tester, 'Total Sugars, grams'), '7');
        lands();
        await tapU30(tester, find.text(_save));
        final food = server.puts.last.body!['typed_food'] as Map;
        expect((food['was'] as Map)['serving'], '1 Tbsp (15 g)');
        expect((food['figures'] as Map)['sugars'], 7);
        await tester.pump(const Duration(milliseconds: 300));
      });
    }

    testWidgets('is refused once also where the line is skipped now', (
      tester,
    ) async {
      server.matches = _onGinger();
      await openForm(tester);
      await _type(tester, 'Sodium, milligrams', '180');
      // SYNTHESIZED: skipped, and its food corrected, elsewhere.
      stale(
        _edited(_onGinger(serving: '100 g'), 3, match: {'status': 'skipped'}),
      );
      await tapU30(tester, find.text(_save));
      expect(find.text(moved), findsOneWidget);
      expect(find.text('Include again'), findsOneWidget);
      expect(standing(tester), ('100 g', '180'));
      await tester.pump(const Duration(milliseconds: 300));
    });

    // Under 720 px wide and tall, the shut heading stays built while a Save
    // under it is pressed: the group does not come back open by itself.
    testWidgets('is refused once also where the line waits for an amount now, '
        'in a group shut by hand', (tester) async {
      // SYNTHESIZED: the paste with no amount, so the group is there already.
      Map<String, dynamic> waits(Map<String, dynamic> rows, int line) =>
          _edited(
            rows,
            line,
            match: {'grams': null, 'gram_source': null, 'gram_basis': null},
          );
      server.matches = waits(_onGinger(), 1);
      await openSheet(tester, view: const Size(700, 3000));
      await tapU30(tester, find.text('Needs your attention'));
      await openU30Editor(tester, _ginger);
      await _type(tester, 'Sodium, milligrams', '180');
      stale(waits(waits(_onGinger(serving: '100 g'), 1), 3));
      await tapU30(tester, find.text(_save));
      expect(find.text(moved), findsOneWidget);
      expect(find.byType(TypedFoodForm), findsOneWidget);
      expect(standing(tester), ('100 g', '180'));
      await tester.pump(const Duration(milliseconds: 300));
    });

    testWidgets('is refused again where the first refusal came after its page '
        'was left: nobody was told', (tester) async {
      server.matches = golden('nutrition_matches_typed_food');
      await openQueue(tester);
      // One mistake, corrected here by the serving size, there (SYNTHESIZED)
      // by the figures.
      await _type(tester, 'Serving size', '1 Tbsp (30 g)');
      final paste =
          (((server.matches['items'] as List)[1] as Map)['match']
                  as Map)['typed']
              as Map<String, dynamic>;
      expect((paste['figures'] as Map)['sodium'], 570);
      final gate = server.putGate = Completer();
      stale(
        _edited(
          server.matches,
          1,
          match: {
            'typed': {
              ...paste,
              'figures': {'energy': 10, 'sodium': 285},
            },
          },
        ),
      );
      await tester.ensureVisible(find.text(_save));
      await tester.pump();
      await tester.tap(find.text(_save));
      await tester.pump();
      await tapU30(tester, find.text('1 pound oysters, scrubbed').first);
      gate.complete();
      await tester.pumpAndSettle();
      expect(find.text(moved), findsNothing);
      await tapU30(tester, find.text(_paste).first);
      expect(find.text(moved), findsNothing);
      expect(standing(tester), ('1 Tbsp (30 g)', '570'));
      await tapU30(tester, find.text(_save));
      expect(sent(), ['1 Tbsp (30 g)', 570, '1 Tbsp (15 g)', 570]);
      expect(find.text(moved), findsOneWidget);
      expect(standing(tester), ('1 Tbsp (30 g)', '285'));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('whose first answer was lost, put back to the old figure, '
        'lands as put back', (tester) async {
      server
        ..matches = _onGinger()
        ..putDrops = true;
      await openForm(tester);
      await _type(tester, 'Sodium, milligrams', '1000');
      await tapU30(tester, find.text(_save));
      // It had landed.
      server.putDrops = false;
      stale(_onGinger(figures: {'sodium': 1000}));
      await _type(tester, 'Sodium, milligrams', '100');
      await tapU30(tester, find.text(_save));
      expect(find.text(moved), findsOneWidget);
      expect(standing(tester), ('1 tsp (4 g)', '100'));
      lands();
      await tapU30(tester, find.text(_save));
      expect(sent(), ['1 tsp (4 g)', 100, '1 tsp (4 g)', 1000]);
      await tester.pump(const Duration(milliseconds: 300));
    });

    // One box, its figure changed on the server too: by this form's own Save,
    // whose answer was lost, or by a correction made elsewhere.
    for (final lost in [true, false]) {
      for (final read in ['never', 'before', 'after']) {
        for (final reopened in [false, true]) {
          testWidgets('of one box, ${lost ? 'its answer lost' : 'the same box '
                        'corrected elsewhere'}, '
              '${reopened ? 'the form opened anew, ' : ''}the rows read again '
              '${read == 'never' ? 'by no one' : '$read the last figure is '
                        'typed'}: that figure is stored, or a refusal shown '
              'first', (tester) async {
            for (final last in [100, 50, lost ? 1000 : 170]) {
              await cubit.close();
              final kept = server = _SodiumServer();
              cubit = NutritionCubit(
                server.repository,
                _slug,
                section: _section,
              );
              await openForm(tester);
              Future<void> rows() async {
                unawaited(cubit.reread());
                await tester.pumpAndSettle();
              }

              await _type(tester, 'Sodium, milligrams', lost ? '1000' : '170');
              if (lost) {
                server.putDrops = true;
                await tapU30(tester, find.text(_save));
                server.putDrops = false;
              } else {
                kept.sodium = 140;
              }
              if (reopened) {
                await tapU30(tester, find.text(_open));
                await tapU30(tester, find.text(_closed));
              }
              if (read == 'before') {
                await rows();
              }
              await _type(tester, 'Sodium, milligrams', '$last');
              if (read == 'after') {
                await rows();
              }
              await tapU30(tester, find.text(_save));
              // Put back, nothing was corrected here: the other side's stands.
              final stands = !lost && last == 100 ? 140 : last;
              final told = find.text(moved).evaluate().isNotEmpty;
              if (told) {
                expect(_text(tester, 'Sodium, milligrams'), '$stands');
                await tapU30(tester, find.text(_save));
              }
              final what = '$last typed last';
              expect(kept.sodium, stands, reason: what);
              // Theirs is never written over without a word.
              expect(told || lost || stands == 140, isTrue, reason: what);
              await tester.pump(const Duration(milliseconds: 300));
              await tester.pumpWidget(const SizedBox.shrink());
            }
          });
        }
      }
    }

    testWidgets('whose first answer was lost, put back over rows asked for '
        'before that save, lands as put back', (tester) async {
      final kept = server = _SodiumServer();
      await cubit.close();
      cubit = NutritionCubit(server.repository, _slug, section: _section);
      await openForm(tester);
      // The rows as they are now, on their way until the save has landed.
      final old = server.matchesGate = Completer();
      unawaited(cubit.reread());
      await tester.pumpAndSettle();
      await _type(tester, 'Sodium, milligrams', '1000');
      server.putDrops = true;
      await tapU30(tester, find.text(_save));
      server.putDrops = false;
      expect(kept.sodium, 1000);
      old.complete();
      await tester.pumpAndSettle();
      await _type(tester, 'Sodium, milligrams', '100');
      await tapU30(tester, find.text(_save));
      expect(find.text(moved), findsOneWidget);
      expect(_text(tester, 'Sodium, milligrams'), '100');
      await tapU30(tester, find.text(_save));
      expect(kept.sodium, 100);
      await tester.pump(const Duration(milliseconds: 300));
    });

    testWidgets('put back while its save was on its way from a page left since '
        'stays as put back', (tester) async {
      final repository = server.repository;
      NutritionCubit page() =>
          NutritionCubit(repository, _slug, section: _section);
      await cubit.close();
      cubit = page();
      server.matches = _onGinger();
      final landed = server.put = _onGinger(figures: {'sodium': 1000});
      await openForm(tester);
      await _type(tester, 'Sodium, milligrams', '1000');
      final gate = server.putGate = Completer();
      await tapU30(tester, find.text(_save));
      await tester.pumpWidget(const SizedBox.shrink());
      await cubit.close();
      cubit = page();
      await openForm(tester);
      expect(_text(tester, 'Sodium, milligrams'), '1000');
      await _type(tester, 'Sodium, milligrams', '100');
      gate.complete();
      await tester.pumpAndSettle();
      await reread(tester, landed);
      expect(_text(tester, 'Sodium, milligrams'), '100');
      await tester.pump(const Duration(milliseconds: 300));
    });

    testWidgets('that landed after one that did not, its box put back, leaves '
        'nothing kept where the panel stays up', (tester) async {
      server
        ..matches = golden('nutrition_matches_typed_food')
        ..putDrops = true;
      await openQueue(tester);
      await _type(tester, 'Sodium, milligrams', '170');
      await tapU30(tester, find.text(_save));
      await _type(tester, 'Sodium, milligrams', '570');
      await _type(tester, 'Calories', '3');
      final paste =
          (((server.matches['items'] as List)[1] as Map)['match']
                  as Map)['typed']
              as Map<String, dynamic>;
      server
        ..putDrops = false
        ..put = _edited(
          server.matches,
          1,
          match: {
            'typed': {
              ...paste,
              'figures': {...paste['figures'] as Map, 'energy': 3},
            },
          },
        );
      final repository = tester
          .element(find.byType(TypedFoodForm))
          .read<NutritionRepository>();
      final label = server.labelGate = Completer();
      await tester.ensureVisible(find.text(_save));
      await tester.pump();
      await tester.tap(find.text(_save));
      await tester.pump(const Duration(milliseconds: 50));
      await tester.pump(const Duration(milliseconds: 50));
      // Another line, before the label is read.
      await tapU30(tester, find.text('1 pound oysters, scrubbed').first);
      expect(server.puts, hasLength(2));
      expect(repository.typedDrafts, isEmpty);
      label.complete();
      await tester.pumpAndSettle();
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('whose first answer was lost, and the food corrected again '
        'elsewhere since, takes that', (tester) async {
      server
        ..matches = _onGinger()
        ..putDrops = true;
      await openForm(tester);
      await _type(tester, 'Sodium, milligrams', '180');
      await tapU30(tester, find.text(_save));
      // It had landed; the rows say so, then what was made of it since.
      server.putDrops = false;
      await reread(tester, _onGinger(figures: {'sodium': 180}));
      await reread(tester, _onGinger(figures: {'sodium': 190}));
      expect(standing(tester), ('1 tsp (4 g)', '190'));
      await _type(tester, 'Total Sugars, grams', '7');
      lands();
      await tapU30(tester, find.text(_save));
      expect(sent(), ['1 tsp (4 g)', 190, '1 tsp (4 g)', 190]);
      await tester.pump(const Duration(milliseconds: 300));
    });

    // One mistake, the figures of 8 g typed under 4 g, corrected two ways: by
    // the figure and by the serving size. The two together are half of it.
    for (final (order, box, typed, now, mine, both) in [
      (
        'the figure there, the serving size here',
        'Serving size',
        '1 tsp (8 g)',
        _onGinger(figures: {'sodium': 50}),
        ('1 tsp (8 g)', '100'),
        ('1 tsp (8 g)', '50'),
      ),
      (
        'the serving size there, the figure here',
        'Sodium, milligrams',
        '50',
        _onGinger(serving: '1 tsp (8 g)'),
        ('1 tsp (4 g)', '50'),
        ('1 tsp (8 g)', '50'),
      ),
    ]) {
      for (final seen in [false, true]) {
        testWidgets('two ways, $order: never both without a word, the rows '
            '${seen ? 'read again before' : 'not read since'}', (tester) async {
          server.matches = _onGinger();
          await openForm(tester);
          await _type(tester, box, typed);
          if (seen) {
            await reread(tester, now);
          }
          expect(standing(tester), mine);
          stale(now);
          await tapU30(tester, find.text(_save));
          expect(sent(), [mine.$1, num.parse(mine.$2), '1 tsp (4 g)', 100]);
          expect(find.text(moved), findsOneWidget);
          expect(standing(tester), both);
          lands();
          await tapU30(tester, find.text(_save));
          expect(sent(), [
            both.$1,
            num.parse(both.$2),
            _rowOf(now)['serving'],
            (_rowOf(now)['figures'] as Map)['sodium'],
          ]);
          await tester.pump(const Duration(milliseconds: 300));
        });
      }
    }

    testWidgets('of the name goes with any correction of the amounts: neither '
        'waits for the other', (tester) async {
      server.matches = _onGinger();
      await openForm(tester);
      await _type(tester, 'Name', 'Ginger root');
      await reread(
        tester,
        _onGinger(serving: '1 tsp (8 g)', figures: {'sodium': 50}),
      );
      expect(_text(tester, 'Name'), 'Ginger root');
      expect(standing(tester), ('1 tsp (8 g)', '50'));
      // The other way round; and a Name being typed anew is left blank.
      await _type(tester, 'Name', '');
      await _type(tester, 'Serving size', '1 tsp (9 g)');
      await reread(
        tester,
        _onGinger(
          name: 'Ginger, grated',
          serving: '1 tsp (8 g)',
          figures: {'sodium': 50},
        ),
      );
      expect(_text(tester, 'Name'), isEmpty);
      lands();
      await tapU30(tester, find.text(_save));
      expect(sent(), ['1 tsp (9 g)', 50, '1 tsp (8 g)', 50]);
      final food = server.puts.last.body!['typed_food'] as Map;
      expect((food['was'] as Map)['name'], 'Ginger, grated');
      expect(food['name'], 'Ginger, grated');
      await tester.pump(const Duration(milliseconds: 300));
    });

    testWidgets('that nobody touched takes the food whole', (tester) async {
      server.matches = _onGinger();
      await openForm(tester);
      await reread(
        tester,
        _onGinger(serving: '1 tsp (8 g)', figures: {'sodium': 50}),
      );
      expect(standing(tester), ('1 tsp (8 g)', '50'));
      await tester.pump(const Duration(milliseconds: 300));
    });

    testWidgets('of a serving size the form can’t read takes that sentence '
        'away, and one to such a text brings it', (tester) async {
      final sentence = find.text(_cantRead);
      // SYNTHESIZED: a stored serving size this app's reader refuses, which
      // the server would not have taken.
      final refused = _onGinger(serving: '1 heaping tsp (4 g)');
      server.matches = refused;
      await openForm(tester);
      expect(sentence, findsOneWidget);
      await reread(tester, _onGinger(serving: '1 tsp (8 g)'));
      expect(_text(tester, 'Serving size'), '1 tsp (8 g)');
      expect(sentence, findsNothing);
      await reread(tester, refused);
      expect(_text(tester, 'Serving size'), '1 heaping tsp (4 g)');
      expect(sentence, findsOneWidget);
      // With the cursor in the box it waits until the box is left.
      await reread(tester, _onGinger());
      await tapU30(tester, _field('Serving size'));
      await reread(tester, refused);
      expect(_text(tester, 'Serving size'), '1 heaping tsp (4 g)');
      expect(sentence, findsNothing);
      await tapU30(tester, _field('Calories'));
      expect(sentence, findsOneWidget);
      await tester.pump(const Duration(milliseconds: 300));
    });

    testWidgets('closed without Save comes back over the food as it reads '
        'now, and a save from it is made on that', (tester) async {
      server.matches = _onGinger();
      await openForm(tester);
      await _type(tester, 'Total Sugars, grams', '7');
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      await reread(tester, _onGinger(figures: {'sodium': 999}));
      await openSheet(tester);
      await openU30Editor(tester, _ginger);
      expect(_text(tester, 'Total Sugars, grams'), '7');
      expect(standing(tester), ('1 tsp (4 g)', '999'));
      lands();
      await tapU30(tester, find.text(_save));
      expect(sent(), ['1 tsp (4 g)', 999, '1 tsp (4 g)', 999]);
      await tester.pump(const Duration(milliseconds: 300));
    });

    testWidgets('is not carried to another food the line goes to', (
      tester,
    ) async {
      // The panel came up on USDA's ginger; the form opens on the typed one.
      await openForm(tester);
      await tapU30(tester, find.text(_open));
      await reread(tester, _onGinger());
      await tapU30(tester, find.text(_closed));
      expect(_text(tester, 'Name'), 'Ginger');
      await _type(tester, 'Sodium, milligrams', '777');
      // SYNTHESIZED: the line on another typed food.
      Map<String, dynamic> other() => _edited(
        _onGinger(),
        3,
        match: {
          'fdc_id': 2000000009,
          'typed': {
            'id': 2000000009,
            'name': 'Ginger paste',
            'serving': '1 tsp (5 g)',
            'figures': {'energy': 5, 'sodium': 10},
          },
        },
      );
      await reread(tester, other());
      expect(_text(tester, 'Name'), 'Ginger paste');
      expect(standing(tester), ('1 tsp (5 g)', '10'));
      lands();
      server.put = other();
      await tapU30(tester, find.text(_save));
      expect(sent(), ['1 tsp (5 g)', 10, '1 tsp (5 g)', 10]);
      await tester.pump(const Duration(milliseconds: 300));
    });

    for (final refused in [true, false]) {
      testWidgets('closes its form where the line has left the food: '
          '${refused ? 'the save refused' : 'the rows read again'}', (
        tester,
      ) async {
        server.matches = _onGinger();
        await openForm(tester);
        await _type(tester, 'Sodium, milligrams', '555');
        // USDA's ginger is on the line again.
        final usda = golden('nutrition_matches_typed_food');
        if (refused) {
          stale(usda);
          await tapU30(tester, find.text(_save));
          expect(find.text(moved), findsOneWidget);
        } else {
          await reread(tester, usda);
        }
        expect(find.byType(TypedFoodForm), findsNothing);
        expect(find.byType(FixPanel), findsOneWidget);
        expect(find.text('Amount'), findsOneWidget);
        await tapU30(tester, find.text(_closed));
        expect(standing(tester), ('', ''));
        await tester.pump(const Duration(milliseconds: 300));
      });
    }

    testWidgets('outlives grams typed on its line, which it is not about', (
      tester,
    ) async {
      server.matches = _onGinger();
      await openForm(tester);
      await _type(tester, 'Sodium, milligrams', '570');
      await tapU30(tester, find.text(_open));
      await tester.enterText(find.byType(EditableText).last, '12');
      await tester.pump();
      server.put = _onGinger();
      await tapU30(tester, find.text(_saveMatch));
      expect(server.puts.last.body, {'raw': _ginger, 'grams': 12.0});
      await openU30Editor(tester, _ginger);
      expect(standing(tester), ('1 tsp (4 g)', '570'));
      await tester.pump(const Duration(milliseconds: 300));
    });

    testWidgets('outlives "Enter edible grams" on a held line, whose amount '
        'leads the next time too', (tester) async {
      server.matches = _held();
      await openQueue(tester);
      await tapU30(tester, find.text(_closed));
      await _type(tester, 'Calories', '3');
      await tapU30(tester, find.text('Enter edible grams'));
      expect(find.byType(TypedFoodForm), findsNothing);
      await tester.enterText(find.byType(EditableText).last, '12');
      await tester.pump();
      server
        ..put = golden('nutrition_matches_typed_food')
        ..matches = _held();
      await tapU30(tester, find.text(_saveMatch));
      expect(server.puts.last.body!['grams'], 12);
      // The queue read again, on the line as it was.
      await tapU30(tester, find.text('1 pound oysters, scrubbed').first);
      await tapU30(tester, find.text(_paste).first);
      expect(find.text('Amount'), findsOneWidget);
      expect(find.byType(TypedFoodForm), findsNothing);
      await tapU30(tester, find.text(_closed));
      expect(_text(tester, 'Calories'), '3');
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpWidget(const SizedBox.shrink());
    });
  });

  group('a line on a typed food', () {
    testWidgets('opens the form filled; its save corrects the food, and '
        'offers nothing', (tester) async {
      server
        ..matches = golden('nutrition_typed_food_offer')
        ..put = golden('nutrition_typed_food_edited');
      await openSheet(tester);
      await openU30Editor(tester, _ginger);
      expect(find.text(_open), findsOneWidget);
      expect(find.text(_everyLine), findsOneWidget);
      expect(find.text(_saveMatch), findsNothing);
      expect(
        {
          for (final box in ['Name', 'Serving size', ..._boxes])
            if (_text(tester, box).isNotEmpty) box: _text(tester, box),
        },
        {
          'Name': 'Ginger',
          'Serving size': '1 tsp (4 g)',
          'Calories': '2',
          'Sodium, milligrams': '100',
        },
      );
      await _serving(tester, '1 tsp (6 g)');
      await _type(tester, 'Sodium, milligrams', '');
      await tapU30(tester, find.text(_save));
      final food = server.puts.single.body!['typed_food'] as Map;
      expect(food['id'], isA<int>());
      expect(food..remove('id'), {
        // What the form was filled from.
        'was': {
          'name': 'Ginger',
          'serving': '1 tsp (4 g)',
          'figures': {'energy': 2.0, 'sodium': 100.0},
        },
        'name': 'Ginger',
        'serving': '1 tsp (6 g)',
        'figures': {'energy': 2.0},
      });
      expect(find.byType(FixPanel), findsNothing);
      expect((cubit.state.offer, cubit.state.applied), (null, null));
    });

    testWidgets('a correction that did not land is there again, before what '
        'is stored', (tester) async {
      server
        ..matches = golden('nutrition_typed_food_offer')
        ..putDrops = true;
      await openSheet(tester);
      await openU30Editor(tester, _ginger);
      await _type(tester, 'Sodium, milligrams', '555');
      await tapU30(tester, find.text(_save));
      await openSheet(tester);
      await openU30Editor(tester, _ginger);
      expect(_text(tester, 'Sodium, milligrams'), '555');
      await tester.pump(const Duration(milliseconds: 300));
    });

    testWidgets('a correction made on another open line comes into the boxes '
        'nobody changed', (tester) async {
      final offer = golden('nutrition_typed_food_offer');
      final ginger = (offer['items'] as List)
          .cast<Map<String, dynamic>>()
          .singleWhere((item) => item['raw'] == _ginger);
      final match = ginger['match'] as Map<String, dynamic>;
      final typed = match['typed'] as Map<String, dynamic>;
      // SYNTHESIZED: the paste's line stands on the ginger's typed food too,
      // and what the server answers once its sodium and name are corrected.
      Map<String, dynamic> both(Map<String, dynamic> food) => _edited(
        _edited(offer, 1, match: {'fdc_id': match['fdc_id'], 'typed': food}),
        3,
        match: {'typed': food},
      );
      Map<String, dynamic> corrected(int sodium) => both({
        ...typed,
        'name': 'Ginger, grated',
        'figures': {...typed['figures'] as Map, 'sodium': sodium},
      });
      server
        ..matches = both(typed)
        ..put = corrected(999);
      await openSheet(tester, view: const Size(900, 4000));
      await openU30Editor(tester, _ginger);
      await openU30Editor(tester, _paste);
      expect(find.byType(TypedFoodForm), findsNWidgets(2));
      Finder on(String raw, String label) => find.descendant(
        of: find.byWidgetPredicate(
          (w) => w is TypedFoodForm && w.match.raw == raw,
        ),
        matching: _field(label),
      );
      String text(String label) =>
          tester.widget<EditableText>(on(_ginger, label)).controller.text;
      expect(text('Sodium, milligrams'), '100');
      await tester.enterText(on(_ginger, 'Total Sugars, grams'), '7');
      await tester.enterText(on(_paste, 'Sodium, milligrams'), '999');
      await tester.pump();
      Future<void> save(String raw) => tapU30(
        tester,
        find.descendant(
          of: find.byWidgetPredicate(
            (w) => w is TypedFoodForm && w.match.raw == raw,
          ),
          matching: find.text(_save),
        ),
      );
      await save(_paste);
      expect(find.byType(TypedFoodForm), findsOneWidget);
      expect(text('Name'), 'Ginger, grated');
      expect(text('Sodium, milligrams'), '999');
      expect(text('Total Sugars, grams'), '7');
      expect(text('Calories'), '2');
      // And the next one; a Name left blank is the name as it stands now.
      server.put = corrected(500);
      await openU30Editor(tester, _paste);
      await tester.enterText(on(_paste, 'Sodium, milligrams'), '500');
      await tester.pump();
      await save(_paste);
      expect(text('Sodium, milligrams'), '500');
      await tester.enterText(on(_ginger, 'Name'), '');
      await tester.pump();
      await save(_ginger);
      expect('${server.puts.last.body}', contains('name: Ginger, grated'));
      await tester.pump(const Duration(milliseconds: 300));
    });

    testWidgets('that is held opens on its amount, the form closed', (
      tester,
    ) async {
      server.matches = _held();
      await openSheet(tester);
      await tapU30(tester, find.text('Enter edible grams'));
      expect(find.byType(TypedFoodForm), findsNothing);
      expect(find.text(_closed), findsOneWidget);
      expect(find.text('Amount'), findsOneWidget);
    });

    testWidgets('while it is saved nothing closes the form', (tester) async {
      server
        ..matches = golden('nutrition_typed_food_no_amount')
        ..putDrops = true;
      await openSheet(tester);
      await openU30Editor(tester, _paste);
      await tapU30(tester, find.text(_closed));
      const fold = 'Wrong food? Change the match…';
      List<bool> ways() => [
        _tappable(tester, _open),
        _tappable(tester, fold),
        _on(tester, 'Cancel'),
        _on(tester, _save),
      ];
      expect(ways(), [true, true, true, true]);
      final gate = server.putGate = Completer();
      await tester.ensureVisible(find.text(_save));
      await tester.pumpAndSettle();
      await tester.tap(find.text(_save));
      await tester.pump();
      expect(ways(), [false, false, false, false]);
      gate.complete();
      await tester.pumpAndSettle();
      expect(ways(), [true, true, true, true]);
    });

    testWidgets('that waits for an amount leads with it: the form is closed, '
        'and takes its place when it opens', (tester) async {
      server.matches = golden('nutrition_typed_food_no_amount');
      await openSheet(tester);
      await openU30Editor(tester, _paste);
      expect(find.text('How much is it?'), findsOneWidget);
      expect(find.byType(TypedFoodForm), findsNothing);
      expect(find.text('Wrong food? Change the match…'), findsOneWidget);
      // Outside the fold, which is closed.
      expect(find.byType(CandidateRow), findsNothing);
      await tapU30(tester, find.text(_closed));
      expect(find.text('How much is it?'), findsNothing);
      expect(find.text('Confirm with amount'), findsNothing);
      expect(find.text('Cancel'), findsOneWidget, reason: 'the form’s own');
      expect(_text(tester, 'Serving size'), '100 g');
      // The fold still opens, and promises no amount above.
      await tapU30(tester, find.text('Wrong food? Change the match…'));
      expect(find.byType(CandidateRow), findsWidgets);
      expect(find.textContaining('the amount above'), findsNothing);
      expect(find.text(_saveMatch), findsNothing);
      expect(_text(tester, 'Serving size'), '100 g');
      await tapU30(tester, find.text(_open));
      expect(find.text('How much is it?'), findsOneWidget);
    });

    testWidgets('that other lines follow is named in the note about them', (
      tester,
    ) async {
      server.matches = golden('nutrition_typed_food_edited');
      await openSheet(tester);
      await openU30Editor(tester, _ginger);
      expect(
        find.text(
          "A person's decision: 3 grated fresh ginger lines in 2 recipes use "
          'Ginger.',
          findRichText: true,
        ),
        findsOneWidget,
      );
      await tester.pump(const Duration(milliseconds: 300));
    });

    testWidgets('names USDA in no state but in the way in and the search', (
      tester,
    ) async {
      final allowed = {_closed, _open, 'Search USDA for a better match…'};
      final counted = golden('nutrition_matches_typed_food');
      for (final (state, rows) in [
        ('counted', counted),
        ('no amount', golden('nutrition_typed_food_no_amount')),
        // SYNTHESIZED: the same row weighed by hand, and skipped.
        (
          'by hand',
          _edited(
            counted,
            1,
            match: {'gram_source': 'override', 'gram_basis': null},
          ),
        ),
        ('skipped', _edited(counted, 1, match: {'status': 'skipped'})),
      ]) {
        cubit = NutritionCubit(server.repository, _slug, section: _section);
        server.matches = rows;
        await openSheet(tester);
        if (state == 'skipped') {
          await tester.drag(find.byType(ListView), const Offset(0, -3000));
          await tester.pumpAndSettle();
        }
        if (find.text(_paste).evaluate().isEmpty) {
          await tapU30(
            tester,
            find.text(state == 'skipped' ? 'Skipped' : 'Counted — looks good'),
          );
        }
        final row = find.ancestor(
          of: find.text(_paste),
          matching: find.byWidgetPredicate(
            (w) => w.runtimeType.toString() == '_MatchRow',
          ),
        );
        Set<String> drawn() => {
          for (final text in tester.widgetList<RichText>(
            find.descendant(of: row, matching: find.byType(RichText)),
          ))
            text.text.toPlainText(),
        };
        final all = drawn();
        expect(all, contains(_chip), reason: state);
        if (state != 'skipped') {
          await openU30Editor(tester, _paste);
          all.addAll(drawn());
          await tapU30(
            tester,
            find.byWidgetPredicate(
              (w) => w is Text && (w.data == _open || w.data == _closed),
            ),
          );
          all.addAll(drawn());
        }
        expect(
          [
            for (final text in all)
              if (RegExp('USDA|SR Legacy|Foundation|2000000').hasMatch(text) &&
                  !allowed.contains(text))
                text,
          ],
          isEmpty,
          reason: state,
        );
      }
    });

    testWidgets('reads its chip and where its grams come from, with no '
        'tooltip', (tester) async {
      await openSheet(tester);
      if (find.text(_paste).evaluate().isEmpty) {
        await tapU30(tester, find.text('Counted — looks good'));
      }
      expect(find.text('· 15 g · package serving size'), findsOneWidget);
      expect(
        find.ancestor(of: find.text(_chip), matching: find.byType(Tooltip)),
        findsNothing,
      );
      final box = tester.widget<Container>(
        find
            .ancestor(of: find.text(_chip), matching: find.byType(Container))
            .first,
      );
      expect((box.decoration! as BoxDecoration).color, SaltColors.chip);
    });
  });

  group('foods typed before', () {
    testWidgets('stand first among the candidates with their chip, and the '
        'caption that nothing names the ingredient goes', (tester) async {
      const nothing =
          'Nothing in the search names this ingredient — search by hand below.';
      // Its line on USDA's vegetable oil, and what USDA answered for it.
      final offered = golden('nutrition_matches_typed_offered');
      final oil = (offered['items'] as List).cast<Map<String, dynamic>>()[1];
      // SYNTHESIZED: USDA's answer for the paste names nothing of it.
      server.matches = _edited(
        offered,
        2,
        row: {
          'candidates_name_ingredient': false,
          'candidates': [
            ...(oil['candidates'] as List).take(1),
            ...(offered['items'] as List)[2]['candidates'] as List,
          ],
        },
      );
      await openSheet(tester);
      await openU30Editor(tester, _curry);
      final rows = tester.widgetList<CandidateRow>(find.byType(CandidateRow));
      expect(
        [for (final row in rows) (row.candidate.isTyped, row.selected)],
        [(true, false), (false, false)],
      );
      expect(rows.first.candidate.description, 'Red curry paste');
      expect(
        find.descendant(
          of: find.byType(CandidateRow).first,
          matching: find.text(_chip),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byType(CandidateRow).first,
          matching: find.textContaining('%'),
        ),
        findsNothing,
      );
      expect(find.text(nothing), findsNothing);
      await tapU30(tester, find.byType(CandidateRow).first);
      await tapU30(tester, find.text(_saveMatch));
      expect(server.puts.single.body, {'raw': _curry, 'fdc_id': 2000000001});

      // The same answer with no typed food in it.
      server.matches = _edited(
        server.matches,
        2,
        row: {'candidates': (oil['candidates'] as List).take(1).toList()},
      );
      cubit = NutritionCubit(server.repository, 'panang-beef-curry');
      await openSheet(tester);
      await openU30Editor(tester, _curry);
      expect(find.text(nothing), findsOneWidget);
    });

    testWidgets('are found while USDA cannot be asked, which the search says '
        'too', (tester) async {
      // SYNTHESIZED: when USDA was last asked (the golden's is redacted).
      server.matches = _edited(
        server.matches,
        3,
        row: {'candidates_cached_at': '2026-12-01T12:00:00Z'},
      );
      await openSheet(tester);
      await openU30Editor(tester, _ginger);
      await tester.enterText(
        find.descendant(
          of: find.byType(SearchRow),
          matching: find.byType(EditableText),
        ),
        'red cur',
      );
      final before = find.byType(CandidateRow).evaluate().length;
      await tapU30(tester, find.text('Search'));
      expect(find.text(_noKey), findsOneWidget);
      expect(find.text('Results for "red cur"'), findsOneWidget);
      expect(find.byType(CandidateRow).evaluate(), hasLength(before + 1));
      expect(
        tester
            .widget<CandidateRow>(find.byType(CandidateRow).last)
            .candidate
            .isTyped,
        isTrue,
      );
      // A line's own live search that could not be made is not called live.
      final asked = find.textContaining('· cached ');
      expect(asked, findsOneWidget);
      await tapU30(tester, find.text('Search live'));
      expect(find.text(_noKey), findsOneWidget);
      expect(asked, findsOneWidget);
      expect(find.textContaining('· live'), findsNothing);
    });

    testWidgets('are listed under the words that were sent: not the server’s '
        'for them, nor what the box says since', (tester) async {
      final box = find.descendant(
        of: find.byType(SearchRow),
        matching: find.byType(EditableText),
      );
      const none = 'No USDA foods matched that term.';
      final heading = find.textContaining('Results for ');
      void headed(String words) =>
          expect(tester.widget<Text>(heading).data, 'Results for "$words"');
      await openSheet(tester);
      await openU30Editor(tester, _ginger);
      final before = find.byType(CandidateRow).evaluate().length;
      // SYNTHESIZED: the golden's food under the words the server's rewrite
      // makes of these.
      server.search = {
        ...golden('nutrition_search_usda_error'),
        'query': 'salt table',
      };
      await tester.enterText(box, ' kosher salt ');
      await tapU30(tester, find.text('Search'));
      headed('kosher salt');
      await tester.enterText(box, 'fish sauce');
      await tester.pump();
      headed('kosher salt');
      // The next search is not answered: the foods found before stay, under
      // their own words, and one of them can be picked.
      server.searchDrops = true;
      await tapU30(tester, find.text('Search'));
      headed('kosher salt');
      expect(find.byType(CandidateRow).evaluate(), hasLength(before + 1));
      // One that found nothing says so of itself alone.
      server
        ..searchDrops = false
        ..search = {'items': <Object>[], 'query': 'fish sauce'};
      await tapU30(tester, find.text('Search'));
      expect(find.text(none), findsOneWidget);
      expect(heading, findsNothing);
      server.searchDrops = true;
      await tester.enterText(box, 'red cur');
      await tapU30(tester, find.text('Search'));
      expect(find.text(none), findsNothing);
      expect(find.byType(CandidateRow).evaluate(), hasLength(before));
    });
  });

  group('the three hosts', () {
    /// Types the paste's package and saves it on the open form; the row's
    /// answer is back and the label's is not.
    Future<Completer<void>> saveOpen(
      WidgetTester tester,
      NutritionCubit cubit,
    ) async {
      await tapU30(tester, find.text(_closed));
      expect(_text(tester, 'Name'), 'red curry paste');
      await _type(tester, 'Name', 'Red curry paste');
      await _serving(tester, '100 g');
      expect(find.text(_unreadable), findsOneWidget);
      await _type(tester, 'Calories', '133');
      server.put = golden('nutrition_typed_food_no_amount');
      final put = server.putGate = Completer();
      await tester.ensureVisible(find.text(_save));
      await tester.pumpAndSettle();
      await tester.tap(find.text(_save));
      await tester.pump();
      expect(_on(tester, _save), isFalse, reason: 'being saved');
      final label = server.labelGate = Completer();
      put.complete();
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 10));
      }
      expect(cubit.state.overridingPosition, isNull);
      return label;
    }

    /// The form closed on the landed save, the amount block leading.
    void expectWaits() {
      expect(find.byType(TypedFoodForm), findsNothing);
      expect(find.text('How much is it?'), findsOneWidget);
      expect(find.text(_closed), findsOneWidget);
      expect(server.puts, hasLength(1));
    }

    testWidgets('Guided: no way to another line while one is saved, and one '
        'while a decision is withdrawn', (tester) async {
      // SYNTHESIZED: the ginger with no amount, a second line to look at.
      server.matches = _edited(
        _untyped(),
        3,
        match: {'grams': null, 'gram_source': null, 'gram_basis': null},
      );
      await openSheet(tester);
      await tapU30(tester, find.text('Guided (2)'));
      await tapU30(tester, find.text('Keep → next'));
      bool back() => _on(tester, 'Back');
      expect((back(), _on(tester, 'Finish')), (true, true));
      final gate = server.putGate = Completer();
      await tester.ensureVisible(find.text('Skip line'));
      await tester.tap(find.text('Skip line'));
      await tester.pump();
      expect((back(), _on(tester, 'Finish')), (false, false));
      server.putDrops = true;
      gate.complete();
      await tester.pumpAndSettle();
      expect((back(), _on(tester, 'Finish')), (true, true));
      // That saves no line, and may take half a minute.
      final withdrawal = server.putGate = Completer();
      final done = cubit.stopUsingDecision(3, raw: _ginger, lines: 3);
      await tester.pumpAndSettle();
      expect(_on(tester, 'Skip line'), isFalse);
      expect((back(), _on(tester, 'Finish')), (true, true));
      withdrawal.complete();
      await tester.pumpAndSettle();
      await done;
    });

    testWidgets('the admin queue: a Confirm that finds no grams leaves the '
        'open form as it is, and the amount comes when it closes', (
      tester,
    ) async {
      // SYNTHESIZED: the paste on a weak USDA match with no grams, as the
      // library has marrow bones (0092) and fennel fronds (0454).
      final weak =
          ((golden('nutrition_typed_food_offer')['items'] as List)[0]
                  as Map)['match']
              as Map<String, dynamic>;
      server.matches = _edited(
        _untyped(),
        1,
        match: {
          ...weak,
          'confidence': 0.21,
          'grams': null,
          'gram_source': null,
          'gram_basis': null,
          'status': 'auto',
          'hold': null,
        },
      );
      const amount = 'How much is it?';
      const fold = 'Wrong food? Change the match…';
      for (final listed in [false, true]) {
        await tester.pumpWidget(const SizedBox.shrink());
        server.put = _edited(
          server.matches,
          1,
          match: {'status': 'confirmed', 'confidence': 1.0},
        );
        await openQueue(tester);
        await tapU30(tester, find.text(_closed));
        await _type(tester, 'Calories', '20');
        await tapU30(tester, find.text('Confirm'));
        expect(find.text(fold), findsOneWidget);
        expect(_text(tester, 'Calories'), '20');
        expect(find.text(amount), findsNothing);
        if (listed) {
          // The other foods come above it, and it stays.
          await tapU30(tester, find.text(fold));
          expect(find.text('Search'), findsOneWidget);
          expect(_text(tester, 'Calories'), '20');
        }
        await cancel(tester);
        expect(find.byType(TypedFoodForm), findsNothing);
        expect(find.text(amount), findsOneWidget);
        await tester.pump(const Duration(milliseconds: 300));
      }
    });

    testWidgets('the admin queue: "Enter edible grams" goes to the amount, '
        'also from the open form', (tester) async {
      server.matches = _held();
      await openQueue(tester);
      bool focused() => tester
          .widget<EditableText>(find.byType(EditableText).last)
          .focusNode
          .hasFocus;
      await tapU30(tester, find.text('Enter edible grams'));
      expect(focused(), isTrue);
      await tapU30(tester, find.text(_closed));
      expect(find.text('Amount'), findsNothing);
      // Also after a save that did not land, whose words are kept.
      await _type(tester, 'Calories', '3');
      server.putDrops = true;
      await tapU30(tester, find.text(_save));
      expect(find.byType(TypedFoodForm), findsOneWidget);
      await tapU30(tester, find.text('Enter edible grams'));
      expect(find.byType(TypedFoodForm), findsNothing);
      expect(find.text('Amount'), findsOneWidget);
      expect(focused(), isTrue);
      // What was typed in the panel stays when nothing stood in the way.
      await tester.enterText(find.byType(EditableText).last, '12');
      await tapU30(tester, find.text('Enter edible grams'));
      expect(find.text('12'), findsOneWidget);
      await tapU30(tester, find.text(_closed));
      expect(_text(tester, 'Calories'), '3');
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('Guided: a save that weighs nothing closes the form on the '
        'line it stays on', (tester) async {
      server.matches = _untyped();
      await openSheet(tester);
      await tapU30(tester, find.textContaining('Guided ('));
      final label = await saveOpen(tester, cubit);
      // The food is on the line; the form is still up, and still a create.
      expect(find.byType(TypedFoodForm), findsOneWidget);
      expect(_on(tester, _save), isFalse, reason: 'its label is on its way');
      expect(find.text(_everyLine), findsNothing);
      label.complete();
      await tester.pumpAndSettle();
      expectWaits();
    });

    testWidgets('Guided opened while the new food was being saved: its form '
        'closes when it lands, and the next one corrects that food', (
      tester,
    ) async {
      server.matches = _untyped();
      await openForm(tester, _paste);
      await _serving(tester, '100 g');
      await _type(tester, 'Calories', '20');
      // The first answer is a lost one: that form stays, and saves by itself.
      server.putDrops = true;
      Future<void> saveUnderGuided() async {
        final gate = server.putGate = Completer();
        await tester.ensureVisible(find.text(_save));
        await tester.pumpAndSettle();
        await tester.tap(find.text(_save));
        await tester.pump();
        await tapU30(tester, find.text('List'));
        await tapU30(tester, find.textContaining('Guided ('));
        gate.complete();
        await tester.pumpAndSettle();
      }

      await saveUnderGuided();
      expect(_text(tester, 'Calories'), '20');
      server
        ..putDrops = false
        ..put = golden('nutrition_typed_food_no_amount');
      await saveUnderGuided();
      expect(find.byType(TypedFoodForm), findsNothing);
      expect(find.text('How much is it?'), findsOneWidget);
      await tapU30(tester, find.text(_closed));
      expect(find.text(_everyLine), findsOneWidget);
      await _serving(tester, '1 Tbsp (15 g)');
      await tapU30(tester, find.text(_save));
      final food = server.puts.last.body!['typed_food'] as Map;
      expect(food['id'], cubit.state.matches![1].typed!.id);
      await tester.pump(const Duration(milliseconds: 300));
    });

    testWidgets(
      'Guided opened during a Confirm of the line: the form of a food '
      'not saved yet stays as typed',
      (tester) async {
        // SYNTHESIZED: the paste on a weak USDA match with no grams, which a
        // Confirm leaves waiting.
        final weak =
            ((golden('nutrition_typed_food_offer')['items'] as List)[0]
                    as Map)['match']
                as Map<String, dynamic>;
        server.matches = _edited(
          _untyped(),
          1,
          match: {
            ...weak,
            'confidence': 0.21,
            'grams': null,
            'gram_source': null,
            'gram_basis': null,
            'status': 'auto',
            'hold': null,
          },
        );
        server.put = _edited(
          server.matches,
          1,
          match: {'status': 'confirmed', 'confidence': 1.0},
        );
        await openForm(tester, _paste);
        await _type(tester, 'Calories', '20');
        final gate = server.putGate = Completer();
        await tapU30(tester, find.text('Confirm').first);
        await tapU30(tester, find.textContaining('Guided ('));
        gate.complete();
        await tester.pumpAndSettle();
        expect(server.puts, hasLength(1));
        expect(_text(tester, 'Calories'), '20');
        await tester.pump(const Duration(milliseconds: 300));
      },
    );

    testWidgets('a correction kept under another save of its line stays when '
        'that lands', (tester) async {
      server.matches = server.put = golden('nutrition_typed_food_no_amount');
      await openForm(tester, _paste);
      await _type(tester, 'Calories', '33');
      final gate = server.putGate = Completer();
      unawaited(cubit.override(1, raw: _paste, confirmed: true));
      await tester.pump();
      await tapU30(tester, find.textContaining('Guided ('));
      gate.complete();
      await tester.pumpAndSettle();
      expect(_text(tester, 'Calories'), '33');
      await tester.pump(const Duration(milliseconds: 300));
    });

    testWidgets('the admin queue: the same, and its pane stays', (
      tester,
    ) async {
      server.matches = _untyped();
      await openQueue(tester);
      // The pane's own cubit; it closes with the pane.
      final pane = tester.element(find.byType(FixPanel)).read<NutritionCubit>();
      expect(pane.section, _section);
      final label = await saveOpen(tester, pane);
      label.complete();
      await tester.pumpAndSettle();
      expectWaits();
      expect(server.puts.single.uri.queryParameters, {'section': _section});
      // The form is there for the serving size, and Cancel closes it alone.
      await tapU30(tester, find.text(_closed));
      expect(find.text(_everyLine), findsOneWidget);
      await tapU30(tester, find.text('Cancel'));
      expectWaits();
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('a member gets none of it', (tester) async {
      await openSheet(tester, admin: false);
      if (find.text(_paste).evaluate().isEmpty) {
        await tapU30(tester, find.text('Counted — looks good'));
      }
      expect(find.text(_chip), findsOneWidget);
      expect(find.byType(FixPanel), findsNothing);
      expect(find.textContaining('Not in USDA'), findsNothing);
      expect(find.text('Adjust…'), findsNothing);
    });

    testWidgets('a USDA food that waits for an amount: the form is in the '
        'fold, one thing to save at a time', (tester) async {
      // SYNTHESIZED: the ginger with no amount.
      server.matches = _edited(
        golden('nutrition_matches_typed_food'),
        3,
        match: {'grams': null, 'gram_source': null, 'gram_basis': null},
      );
      await openSheet(tester);
      await openU30Editor(tester, _ginger);
      expect(find.text(_closed), findsNothing);
      await tapU30(tester, find.text('Wrong food? Change the match…'));
      await tapU30(tester, find.text(_closed));
      expect(find.byType(TypedFoodForm), findsOneWidget);
      expect(find.text('How much is it?'), findsNothing);
      expect(find.text(_saveMatch), findsNothing);
      // The fold takes the form with it, and gives the amount back.
      await tapU30(tester, find.text('Wrong food? Change the match…'));
      expect(find.byType(TypedFoodForm), findsNothing);
      expect(find.text('How much is it?'), findsOneWidget);
      // A save that did not land opens it again.
      await tapU30(tester, find.text('Wrong food? Change the match…'));
      await tapU30(tester, find.text(_closed));
      await fill(tester);
      server.putDrops = true;
      await tapU30(tester, find.text(_save));
      await openSheet(tester);
      await openU30Editor(tester, _ginger);
      expect(_text(tester, 'Sodium, milligrams'), '100');
      await tester.pump(const Duration(milliseconds: 300));
    });
  });

  group('a figure’s box', () {
    /// [keys] typed one after another into an empty box.
    String typed(String keys) {
      var value = TextEditingValue.empty;
      for (final key in keys.split('')) {
        final at = value.selection.isValid ? value.selection.end : 0;
        value = const FigureFormatter().formatEditUpdate(
          value,
          TextEditingValue(
            text: value.text.replaceRange(at, at, key),
            selection: TextSelection.collapsed(offset: at + 1),
          ),
        );
      }
      return value.text;
    }

    /// [text] pasted over a box that reads [over], all of it selected.
    String pasted(String text, {String over = ''}) => const FigureFormatter()
        .formatEditUpdate(
          TextEditingValue(
            text: over,
            selection: TextSelection(baseOffset: 0, extentOffset: over.length),
          ),
          TextEditingValue(
            text: text,
            selection: TextSelection.collapsed(offset: text.length),
          ),
        )
        .text;

    test('holds digits and one decimal mark; a comma before exactly three '
        'final digits is a thousands mark and goes, typed too', () {
      expect(typed('140'), '140');
      expect(typed('0.6'), '0.6');
      expect(typed('0,6'), '0,6');
      expect(typed('0,125'), '0,125');
      expect(typed('1,200'), '1200');
      expect(typed('1,200.5'), '1200.5');
      expect(typed('1.2.3'), '1.23');
      expect(typed('1,2,3'), '1,23');
      expect(typed('1.2,3'), '1.23');
      expect(typed('-5 mg'), '5');
      expect(typed('1234567'), '123456', reason: 'over the server’s limit');
      expect(typed('1000000'), '1000000');
      expect(typed('0.123456789'), hasLength(9));
      // Typed between digits that stand there already.
      const at = TextSelection.collapsed(offset: 1);
      const after = TextSelection.collapsed(offset: 2);
      expect(
        const FigureFormatter().formatEditUpdate(
          const TextEditingValue(text: '1200', selection: at),
          const TextEditingValue(text: '1,200', selection: after),
        ),
        const TextEditingValue(
          text: '1200',
          selection: TextSelection.collapsed(offset: 4),
        ),
      );
    });

    test('its comma is the decimal point', () {
      for (final (text, figure) in [
        ('0,6', 0.6),
        ('0.6', 0.6),
        ('1200', 1200.0),
        (',5', 0.5),
        ('', null),
        (',', null),
        ('.', null),
      ]) {
        expect(FigureFormatter.figureOf(text), figure, reason: '"$text"');
      }
    });

    test('a figure longer than the box takes can still be shortened', () {
      var value = const TextEditingValue(text: '0.8400000000000001');
      for (var press = 0; press < 3; press++) {
        final shorter = value.text.substring(0, value.text.length - 1);
        value = const FigureFormatter().formatEditUpdate(
          value,
          TextEditingValue(
            text: shorter,
            selection: TextSelection.collapsed(offset: shorter.length),
          ),
        );
      }
      expect(value.text, '0.8400000000000');
      // Not made longer, nor changed at its length.
      for (final text in ['0.84000000000001', '0.8400000000007']) {
        expect(
          const FigureFormatter().formatEditUpdate(
            value,
            TextEditingValue(text: text),
          ),
          value,
        );
      }
    });

    test('a comma in a paste is a thousands mark before exactly three final '
        'digits', () {
      expect(pasted('1,200'), '1200');
      expect(pasted(' 12,500 '), '12500');
      expect(pasted('1,200', over: '1200'), '1200');
      expect(pasted('1,200', over: '1234'), '1200');
      expect(pasted('1,5'), '1,5');
      expect(pasted('0,125'), '0,125');
      expect(pasted('1,2345'), '1,2345');
    });

    test('a paste that is no figure leaves the box as it was', () {
      for (final text in ['140 mg', '1,234,567', '1,234.5', 'x', '2000000']) {
        expect(pasted(text, over: '7'), '7', reason: text);
      }
    });

    testWidgets('the name and the serving size keep one line of a paste', (
      tester,
    ) async {
      await openSheet(tester);
      await openU30Editor(tester, _ginger);
      await tapU30(tester, find.text(_closed));
      await tester.enterText(_field('Name'), 'Red curry\npaste');
      await tester.enterText(_field('Serving size'), '1 Tbsp\n(15 g)');
      await tester.pumpAndSettle();
      expect(find.text('Red currypaste'), findsOneWidget);
      expect(find.text('1 Tbsp(15 g)'), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 300));
    });

    testWidgets('as the form wires it', (tester) async {
      await openForm(tester);
      await _type(tester, 'Sodium, milligrams', '1,200');
      expect(_text(tester, 'Sodium, milligrams'), '1200');
      final box = tester.widget<EditableText>(_field('Sodium, milligrams'));
      expect(
        box.keyboardType,
        const TextInputType.numberWithOptions(decimal: true),
      );
    });

    testWidgets('a decimal comma is sent as the number it is, and is no change '
        'of the same one', (tester) async {
      final repository = server.repository;
      cubit = NutritionCubit(repository, _slug, section: _section);
      server.matches = _onGinger(figures: {'sodium': 0.6});
      await openForm(tester);
      await _type(tester, 'Sodium, milligrams', '0,6');
      expect(_text(tester, 'Sodium, milligrams'), '0,6');
      expect(repository.typedDrafts, isEmpty);
      await _type(tester, 'Sodium, milligrams', '0,7');
      expect(repository.typedDrafts, hasLength(1));
      await tapU30(tester, find.text(_save));
      final sent = server.puts.single.body!['typed_food'] as Map;
      expect((sent['figures'] as Map)['sodium'], 0.7);
      await tester.pump(const Duration(milliseconds: 300));
    });
  });

  group('as drawn with the real fonts', () {
    setUpAll(() async {
      Future<void> load(String family, List<String> assets) async {
        final loader = FontLoader(family);
        for (final asset in assets) {
          loader.addFont(rootBundle.load(asset));
        }
        await loader.load();
      }

      await load('OpenSans', [
        'assets/fonts/OpenSans-Regular.ttf',
        'assets/fonts/OpenSans-SemiBold.ttf',
        'assets/fonts/OpenSans-Bold.ttf',
      ]);
      await load('packages/forui/Inter', [
        'packages/forui/assets/fonts/inter/Inter.ttf',
      ]);
    });

    /// [body], with the overflows of rows written in [files] let pass.
    Future<void> letting(
      Set<String> files,
      Future<void> Function() body,
    ) async {
      final report = FlutterError.onError!;
      FlutterError.onError = (details) {
        final site = RegExp(
          r'lib/features/(\S+?\.dart)',
        ).firstMatch('$details')?[1];
        if (!files.contains(site) ||
            !'${details.exception}'.startsWith('A RenderFlex overflowed')) {
          report(details);
        }
      };
      try {
        await body();
      } finally {
        FlutterError.onError = report;
      }
    }

    // The narrowest pane that stands beside the list. Let pass: the queue's
    // own rows and "Save match & amount", over at this scale before typed
    // foods.
    testWidgets('the admin queue, 760 px, text × 2: the form in its pane', (
      tester,
    ) async {
      server.matches = _held();
      await letting(
        const {
          'admin/nutrition_review_queue.dart',
          'nutrition/match_fix_panel.dart',
        },
        () async {
          await openQueue(tester, view: const Size(760, 3000), scale: 2);
          await expectWhole(tester, find.text(_closed));
          await tapU30(tester, find.text(_closed));
          for (final text in [
            _open,
            'Name',
            'Serving size',
            for (final line in _boxes) line.split(',').first,
            _amounts,
            _save,
            'Cancel',
            _everyLine,
          ]) {
            await expectWhole(tester, find.text(text));
          }
        },
      );
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpWidget(const SizedBox.shrink());
    });

    // Beside the list and under it. The rows let pass: the queue's own.
    for (final (view, scale) in [
      (const Size(1440, 780), 1.0),
      (const Size(1920, 1200), 1.0),
      (const Size(900, 700), 2.0),
      (const Size(390, 844), 1.0),
      (const Size(390, 844), 2.0),
    ]) {
      testWidgets('the admin queue, ${view.width.toInt()} × '
          '${view.height.toInt()}, text × $scale: a save that fails says so on '
          'screen, and Save stays there too', (tester) async {
        server
          ..matches = _untyped()
          ..putDrops = true; // SYNTHESIZED: the connection drops.
        await letting(
          scale > 1
              ? const {
                  'admin/nutrition_review_queue.dart',
                  'nutrition/match_fix_panel.dart',
                }
              : const {},
          () async {
            await openQueue(tester, view: view, scale: scale);
            await tapU30(tester, find.text(_closed, skipOffstage: false));
            await _serving(tester, '1 Tbsp (15 g)');
            await _type(tester, 'Calories', '20');
            final save = find.widgetWithText(FButton, _save);
            // Pressed as low on the screen as it is whole.
            await Scrollable.ensureVisible(tester.element(save), alignment: 1);
            await tester.pumpAndSettle();
            for (var time = 0; time < 2; time++) {
              await tester.tap(save);
              await tester.pumpAndSettle();
              final error = tester
                  .element(find.byType(FixPanel))
                  .read<NutritionCubit>()
                  .state
                  .error!;
              expect(find.text(error).hitTestable(), findsOneWidget);
              final said = tester.getRect(find.byType(ErrorStrip));
              expect(said.top, greaterThanOrEqualTo(0));
              final still = tester.getRect(save);
              expect(said.bottom, lessThan(still.top));
              expect(still.bottom, lessThanOrEqualTo(view.height));
              // Over a phone's keyboard it scrolls: the room is the form's.
              tester.view.viewInsets = const FakeViewPadding(bottom: 336);
              await tester.pumpAndSettle();
              expect(find.byType(ErrorStrip), findsNothing);
              expect(find.text(error, skipOffstage: false), findsOneWidget);
              tester.view.resetViewInsets();
              await tester.pumpAndSettle();
              await Scrollable.ensureVisible(
                tester.element(save),
                alignment: 1,
              );
              await tester.pumpAndSettle();
            }
          },
        );
        await tester.pump(const Duration(milliseconds: 300));
        await tester.pumpWidget(const SizedBox.shrink());
      });
    }

    for (final view in const [Size(1024, 768), Size(390, 844)]) {
      testWidgets('the admin queue, ${view.width.toInt()} px, in its tab: Save '
          'pressed again after it failed stays where it is, and so does the '
          'tab', (tester) async {
        server
          ..matches = _untyped()
          ..putDrops = true; // SYNTHESIZED: the connection drops.
        final tabs = PageController(initialPage: 1);
        addTearDown(tabs.dispose);
        await openQueue(tester, view: view, tabs: tabs);
        await tapU30(tester, find.text(_closed, skipOffstage: false));
        await _serving(tester, '1 Tbsp (15 g)');
        await _type(tester, 'Calories', '20');
        final save = find.widgetWithText(FButton, _save);
        await Scrollable.ensureVisible(tester.element(save), alignment: 1);
        await tester.pumpAndSettle();
        final at = tester.getRect(save);
        for (var time = 0; time < 2; time++) {
          final gate = server.putGate = Completer<void>();
          await tester.tap(save);
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 20));
          expect(find.byType(ErrorStrip), findsNothing);
          expect(tester.getRect(save), at, reason: 'while it is saved');
          expect(tabs.page, 1);
          server.putGate = null;
          gate.complete();
          await tester.pumpAndSettle();
          expect(find.byType(ErrorStrip), findsOneWidget);
          expect(tester.getRect(save), at, reason: 'refused');
        }
        await tester.pump(const Duration(milliseconds: 300));
        await tester.pumpWidget(const SizedBox.shrink());
      });
    }

    testWidgets('the admin queue on a phone: another line comes into the pane '
        'and the tab does not go back to its top', (tester) async {
      server.matches = _untyped();
      await openQueue(tester, view: const Size(390, 844));
      final tab = tester
          .stateList<ScrollableState>(find.byType(Scrollable))
          .firstWhere((s) => s.position.maxScrollExtent > 0);
      await tapU30(tester, find.textContaining(RegExp(r' · line \d+$')).last);
      expect(tab.mounted, isTrue);
      expect(tab.position.pixels, greaterThan(0));
    });

    /// The ginger's panel alone, [width] wide.
    Future<void> pumpPanel(
      WidgetTester tester,
      double width, {
      double scale = 1,
    }) async {
      final match = [
        for (final item in server.matches['items'] as List)
          IngredientMatch.fromJson(item as Map<String, dynamic>),
      ].singleWhere((m) => m.raw == _ginger);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpWidget(
        _app(
          Scaffold(
            body: SingleChildScrollView(
              child: BlocProvider.value(
                value: cubit,
                child: Center(
                  child: SizedBox(
                    width: width,
                    child: FixPanel(match: match, busy: false, onDone: () {}),
                  ),
                ),
              ),
            ),
          ),
          scale: scale,
        ),
      );
    }

    testWidgets('two columns come at 596 px, and the serving size’s hint is '
        'whole in its box on both sides of it', (tester) async {
      _view(tester, const Size(700, 1600));
      for (final (width, columns) in [(595.0, 1), (596.0, 2)]) {
        await pumpPanel(tester, width);
        await tapU30(tester, find.text(_closed));
        expect(
          await expectWhole(tester, find.text(_hintServing)),
          1,
          reason: '$width',
        );
        final boxes = {
          for (final box in _boxes) tester.getTopLeft(_field(box)).dx.round(),
        };
        expect(boxes, hasLength(columns), reason: '$width');
        expect(
          tester.getCenter(_field('Total Carbohydrate, grams')).dy,
          moreOrLessEquals(
            tester.getCenter(find.text('Total Carbohydrate')).dy,
            epsilon: 1,
          ),
        );
        expect(tester.takeException(), isNull);
      }
    });

    for (final (width, scale, columns, lines) in [
      (320.0, 1.0, 1, 2),
      (320.0, 1.5, 1, 3),
      (320.0, 2.0, 1, 4),
      (596.0, 1.0, 2, 1),
      (596.0, 1.5, 1, 2),
      (596.0, 2.0, 1, 2),
      // The narrowest with two columns at these scales.
      (881.0, 1.5, 2, 1),
      (1166.0, 2.0, 2, 1),
    ]) {
      testWidgets('${width.toInt()} px, text × $scale: a serving size the form '
          'can’t read is said whole, under its box and above the figures', (
        tester,
      ) async {
        _view(tester, const Size(1200, 3000));
        // Let pass: the row "Save match & amount", as in the sweeps below.
        await letting(
          width == 320 && scale > 1
              ? const {'nutrition/match_fix_panel.dart'}
              : const {},
          () => pumpPanel(tester, width, scale: scale),
        );
        await tapU30(tester, find.text(_closed));
        await _serving(tester, '1 English muffin (57 g)');
        await tapU30(tester, _field('Calories'));
        expect(await expectWhole(tester, find.text(_cantRead)), lines);
        Rect box(String label) => tester.getRect(
          find.ancestor(of: _field(label), matching: find.byType(FTextField)),
        );
        final said = tester.getRect(find.text(_cantRead));
        final serving = box('Serving size');
        expect(said.top, moreOrLessEquals(serving.bottom + 6, epsilon: 0.5));
        expect(said.bottom, lessThan(box('Calories').top));
        // From the left edge of the form: under the Name in two columns.
        expect(said.left, box('Name').left);
        expect(serving.left == said.left, columns == 1);
        expect(serving.top == box('Name').top, columns == 2);
      });
    }

    // The rows let pass: as in the sweeps below.
    for (final (view, keys, scale) in [
      (const Size(390, 844), 336.0, 1.0),
      (const Size(390, 844), 336.0, 1.5),
      (const Size(390, 844), 336.0, 2.0),
      (const Size(375, 667), 260.0, 1.0),
    ]) {
      testWidgets('a phone of ${view.width.toInt()} × ${view.height.toInt()}, '
          'text × $scale: each box "Next" goes to stands above the keyboard, '
          'and the sheet is whole again without it', (tester) async {
        await letting(
          scale > 1
              ? const {
                  'nutrition/review_sheet.dart',
                  'nutrition/match_fix_panel.dart',
                }
              : const {},
          () async {
            await openSheet(tester, view: view, scale: scale);
            final list = find
                .ancestor(
                  of: find.text(_ginger),
                  matching: find.byType(ListView),
                  matchRoot: true,
                )
                .first;
            await openU30Editor(tester, _ginger);
            await tapU30(tester, find.text(_closed));
            final whole = tester.getRect(list);
            expect(whole.bottom, view.height);
            await tapU30(tester, _field('Calories'));
            tester.view.viewInsets = FakeViewPadding(bottom: keys);
            await tester.pumpAndSettle();
            final room = tester.getRect(list);
            expect(room.top, whole.top, reason: 'the sheet does not move');
            expect(room.bottom, view.height - keys);
            for (final box in _boxes) {
              final field = find.ancestor(
                of: _field(box),
                matching: find.byType(FTextField),
              );
              expect(
                tester.widget<EditableText>(_field(box)).focusNode.hasFocus,
                isTrue,
                reason: box,
              );
              final drawn = tester.getRect(field);
              expect(room.expandToInclude(drawn), room, reason: box);
              await tester.testTextInput.receiveAction(
                box == _boxes.last
                    ? TextInputAction.done
                    : TextInputAction.next,
              );
              await tester.pumpAndSettle();
            }
            tester.view.resetViewInsets();
            await tester.pumpAndSettle();
            expect(tester.getRect(list), whole);
            // One tapped low on the screen is brought above the keys as they
            // come up.
            await Scrollable.ensureVisible(
              tester.element(_field('Sodium, milligrams')),
              alignment: 1,
            );
            await tester.pumpAndSettle();
            await tester.tap(_field('Sodium, milligrams'));
            await tester.pump();
            expect(
              tester.getRect(_field('Sodium, milligrams')).bottom,
              greaterThan(room.bottom),
            );
            tester.view.viewInsets = FakeViewPadding(bottom: keys);
            await tester.pumpAndSettle();
            final tapped = tester.getRect(_field('Sodium, milligrams'));
            expect(room.expandToInclude(tapped), room);
          },
        );
        await tester.pump(const Duration(milliseconds: 300));
      });
    }

    /// Types over the open line to the keyboard, as a person does: `enterText`
    /// on the box would put the cursor in it first.
    Future<void> keys(WidgetTester tester, String text) async {
      tester.testTextInput.enterText(text);
      await tester.pump();
    }

    for (final (from, to) in [(900.0, 390.0), (390.0, 900.0)]) {
      // EXAMPLE INPUT, as a person types it; not a real package's.
      const refused = '1 English muffin (57 g)';
      const reads = '1 muffin (57 g)';
      testWidgets(
        'the sheet: a window that goes from ${from.toInt()} to ${to.toInt()} px '
        'and back leaves the cursor in the box, which takes what is typed: '
        'that is not leaving it',
        (tester) async {
          double column() => tester.getTopLeft(_field('Protein, grams')).dx;
          Future<void> across(double width) async {
            final wide = column() > tester.getTopLeft(_field('Calories')).dx;
            expect(wide, width < 900);
            tester.view.physicalSize = Size(width, 1600);
            await tester.pumpAndSettle();
            expect(_stop(tester), 'Serving size', reason: '$width');
          }

          await openSheet(tester, view: Size(from, 1600));
          await openU30Editor(tester, _ginger);
          await tapU30(tester, find.text(_closed));
          await tapU30(tester, _field('Serving size'));
          await keys(tester, '1 English muf');
          await across(to);
          expect(find.text(_cantRead), findsNothing, reason: 'not left');
          await keys(tester, refused);
          expect(_text(tester, 'Serving size'), refused);
          expect(find.text(_cantRead), findsNothing, reason: 'still typed');
          await tapU30(tester, _field('Calories'));
          expect(find.text(_cantRead), findsOneWidget);
          // Back, with the sentence on.
          await tapU30(tester, _field('Serving size'));
          await across(from);
          expect(find.text(_cantRead), findsOneWidget, reason: 'still refused');
          await keys(tester, reads);
          expect(_text(tester, 'Serving size'), reads);
          expect(find.text(_cantRead), findsNothing);
          await tester.pump(const Duration(milliseconds: 300));
        },
      );
    }

    // The box that had the cursor before the figure's takes no digit of it.
    for (final (from, to) in [(900.0, 390.0), (390.0, 900.0)]) {
      for (final before in [
        ['Serving size', 'Name'],
        ['Name', 'Serving size'],
      ]) {
        testWidgets('the sheet: a window that goes from ${from.toInt()} to '
            '${to.toInt()} px and back leaves the cursor in a figure’s box, '
            'which takes what is typed, with the ${before.last} used before '
            'it', (tester) async {
          // EXAMPLE INPUT, as a person types it; not a real package's.
          const typed = {'Name': 'Ginger', 'Serving size': '1 muffin (57 g)'};
          await openSheet(tester, view: Size(from, 1600));
          await openU30Editor(tester, _ginger);
          await tapU30(tester, find.text(_closed));
          for (final box in before) {
            await tapU30(tester, _field(box));
            await keys(tester, typed[box]!);
          }
          // One of each column, and the last of all.
          for (final box in ['Calories', 'Protein, grams', _boxes.last]) {
            await tapU30(tester, _field(box));
            await keys(tester, '1');
            for (final (width, figure) in [(to, '13'), (from, '133')]) {
              tester.view.physicalSize = Size(width, 1600);
              await tester.pumpAndSettle();
              expect(_stop(tester), box, reason: '$width');
              await keys(tester, figure);
              expect(_text(tester, box), figure, reason: '$width');
            }
          }
          await tapU30(tester, _field('Calories'));
          tester.view.physicalSize = Size(to, 1600);
          await tester.pumpAndSettle();
          expect(await _tab(tester, 1), ['Total Fat, grams']);
          for (final MapEntry(key: box, value: text) in typed.entries) {
            expect(_text(tester, box), text);
          }
          await tester.pump(const Duration(milliseconds: 300));
        });
      }
    }

    testWidgets('two lines’ forms open at once each keep their own cursor '
        'where the columns change', (tester) async {
      server.matches = _untyped();
      await openSheet(tester, view: const Size(390, 3000));
      for (final line in [_paste, _ginger]) {
        await openU30Editor(tester, line);
        await tapU30(tester, find.text(_closed));
      }
      expect(find.byType(TypedFoodForm), findsNWidgets(2));
      final calories = [
        for (final box in tester.widgetList<EditableText>(_field('Calories')))
          (cursor: box.focusNode, text: box.controller),
      ];
      for (final (mine, other) in [(0, 1), (1, 0)]) {
        calories[mine].cursor.requestFocus();
        await tester.pumpAndSettle();
        final before = calories[other].text.text;
        for (final (width, figure) in [(900.0, '13'), (390.0, '133')]) {
          tester.view.physicalSize = Size(width, 3000);
          await tester.pumpAndSettle();
          expect(calories[mine].cursor.hasPrimaryFocus, isTrue);
          await keys(tester, figure);
          expect(calories[mine].text.text, figure);
          expect(calories[other].text.text, before);
        }
      }
      await tester.pump(const Duration(milliseconds: 300));
    });

    /// Opens the line's form and walks it with Tab: each stop beside it is one
    /// press away, in and out, at its head and at its foot ([under]: what
    /// stands there).
    Future<void> oneHop(WidgetTester tester, {String? under}) async {
      // Save is off, and no stop.
      const inside = ['Name', 'Serving size', ..._boxes, 'Cancel'];
      await tapU30(tester, find.text(_closed, skipOffstage: false));
      FocusNode at(String text) =>
          Focus.of(tester.element(find.text(text, skipOffstage: false)));
      at(_open).requestFocus();
      await tester.pumpAndSettle();
      expect(await _tab(tester, inside.length), inside);
      expect(await _tab(tester, 1), ['outside']);
      expect(under == null || at(under).hasPrimaryFocus, isTrue);
      expect(await _tab(tester, inside.length + 1, back: true), [
        ...inside.reversed,
        'outside',
      ]);
      expect(at(_open).hasPrimaryFocus, isTrue);
      // The same at the foot from where a tap, or the stop below it, stands.
      await tapU30(tester, _field(_boxes.last));
      expect(await _tab(tester, 2), ['Cancel', 'outside']);
      if (under != null) {
        expect(at(under).hasPrimaryFocus, isTrue);
        await tester.ensureVisible(find.text(under));
        await tester.pumpAndSettle();
      }
      expect(await _tab(tester, 1, back: true), ['Cancel']);
      await tester.pump(const Duration(milliseconds: 300));
    }

    for (final (view, head) in [
      (const Size(900, 700), false),
      (const Size(1024, 768), false),
      (const Size(1440, 780), false),
      // The queue over the pane.
      (const Size(390, 844), false),
      (const Size(390, 844), true),
    ]) {
      for (final long in [false, true]) {
        testWidgets('the admin queue, ${view.width.toInt()} px, '
            '${long ? 55 : 5} rows${head ? ', under its page’s head' : ''}: '
            'Tab goes into the form and out of it in one press', (
          tester,
        ) async {
          server.matches = _untyped();
          if (long) {
            // The real queue's first page, after the golden's five rows.
            final pages = jsonDecode(
              File(
                'test/fixtures/nutrition_review_worst_pages.json',
              ).readAsStringSync(),
            );
            server.queue = {
              ...server.queue,
              'items': [
                ...server.queue['items'] as List,
                ...pages['page1']['items'] as List,
              ],
            };
          }
          await openQueue(tester, view: view, head: head);
          await oneHop(tester, under: head ? 'head' : null);
        });
      }
    }

    for (final view in const [
      Size(390, 844),
      Size(900, 700),
      Size(1280, 600),
    ]) {
      for (final (tab, under) in [
        ('List', 'Counted — looks good'),
        ('Guided (1)', 'Skip line'),
      ]) {
        testWidgets('the sheet, $tab, ${view.width.toInt()} × '
            '${view.height.toInt()}: Tab goes into the form and out of it in '
            'one press', (tester) async {
          server.matches = _untyped();
          await openSheet(tester, view: view);
          if (tab == 'List') {
            await openU30Editor(tester, _paste);
          } else {
            await tapU30(tester, find.text(tab));
          }
          await oneHop(tester, under: under);
        });
      }
    }

    // A person fills the whole form with "Next", also where the list has room
    // for little more than a line.
    testWidgets('a phone of 320 × 568, text × 2: "Next" runs through the form '
        'under the sentence of a serving size it can’t read', (tester) async {
      server.matches = _untyped();
      await letting(
        const {'nutrition/review_sheet.dart', 'nutrition/match_fix_panel.dart'},
        () async {
          await openSheet(tester, view: const Size(320, 568), scale: 2);
          await openU30Editor(tester, _paste);
          await tapU30(tester, find.text(_closed));
          await tapU30(tester, _field('Serving size'));
          tester.view.viewInsets = const FakeViewPadding(bottom: 253);
          await tester.pumpAndSettle();
          // EXAMPLE INPUT, as a person types it; not a real package's.
          await keys(tester, '1 English muffin (57 g)');
          await tester.pumpAndSettle();
          for (final box in _boxes) {
            await tester.testTextInput.receiveAction(TextInputAction.next);
            await tester.pumpAndSettle();
            expect(_stop(tester), box);
          }
          expect(find.text(_cantRead), findsOneWidget);
        },
      );
    });

    // A recipe's own sheet has its serving basis above the list; a section's,
    // as above, has none.
    for (final (view, keys, scale) in [
      (const Size(390, 844), 336.0, 2.0),
      (const Size(360, 780), 300.0, 1.8),
      (const Size(360, 640), 280.0, 1.5),
      (const Size(390, 844), 336.0, 1.0),
    ]) {
      testWidgets("a recipe's own sheet on a phone of ${view.width.toInt()} × "
          '${view.height.toInt()}, text × $scale: the same, the serving basis '
          'away while the keyboard is up', (tester) async {
        server.matches = _untyped();
        await cubit.close();
        cubit = NutritionCubit(server.repository, _slug);
        await tester.runAsync(cubit.load);
        await letting(
          scale > 1
              ? const {
                  'nutrition/review_sheet.dart',
                  'nutrition/match_fix_panel.dart',
                }
              : const {},
          () async {
            await openSheet(tester, view: view, scale: scale);
            await openU30Editor(tester, _paste);
            await tapU30(tester, find.text(_closed));
            await tapU30(tester, _field('Calories'));
            expect(find.text('Per-serving basis'), findsOneWidget);
            tester.view.viewInsets = FakeViewPadding(bottom: keys);
            await tester.pumpAndSettle();
            expect(find.text('Per-serving basis'), findsNothing);
            expect(find.text('Ingredient matches'), findsOneWidget);
            final room = tester.getRect(find.byType(ListView).first);
            expect(room.bottom, view.height - keys);
            for (final box in _boxes) {
              final field = find.ancestor(
                of: _field(box),
                matching: find.byType(FTextField),
              );
              expect(
                tester.widget<EditableText>(_field(box)).focusNode.hasFocus,
                isTrue,
                reason: box,
              );
              final drawn = tester.getRect(field);
              expect(room.expandToInclude(drawn), room, reason: box);
              await tester.testTextInput.receiveAction(TextInputAction.next);
              await tester.pumpAndSettle();
            }
            tester.view.resetViewInsets();
            await tester.pumpAndSettle();
            expect(find.text('Per-serving basis'), findsOneWidget);
          },
        );
        await tester.pump(const Duration(milliseconds: 300));
        await tester.pumpWidget(const SizedBox.shrink());
      });
    }

    // Save stands under all the boxes, the sentence under the first one.
    for (final (view, scale, keys) in [
      (const Size(390, 844), 1.0, 0.0),
      (const Size(390, 844), 1.0, 336.0),
      (const Size(390, 844), 2.0, 0.0),
      (const Size(900, 700), 1.0, 0.0),
      (const Size(900, 700), 2.0, 0.0),
    ]) {
      for (final (what, raw, foods) in [
        ('a line of a USDA food', _ginger, 0),
        ('one that waits, over a short list', _paste, 1),
        ('one that waits, over a long list', _paste, 0),
      ]) {
        testWidgets('${view.width.toInt()} × ${view.height.toInt()}, text × '
            '$scale, $keys px of keyboard, $what: a name refused is said on '
            'screen, under its box', (tester) async {
          final waiting = golden('nutrition_typed_food_no_amount');
          server
            ..matches = raw == _ginger
                ? golden('nutrition_matches_typed_food')
                // SYNTHESIZED: over the long list, the foods of line [foods].
                : _edited(
                    waiting,
                    1,
                    row: {
                      'candidates':
                          ((waiting['items'] as List)[foods]
                              as Map)['candidates'],
                    },
                  )
            ..put = golden('nutrition_typed_food_name_taken')
            ..putStatus = 422;
          await letting(
            scale > 1
                ? const {
                    'nutrition/review_sheet.dart',
                    'nutrition/match_fix_panel.dart',
                  }
                : const {},
            () async {
              await openSheet(tester, view: view, scale: scale);
              await openU30Editor(tester, raw);
              if (find.byType(TypedFoodForm).evaluate().isEmpty) {
                await tapU30(tester, find.text(_closed));
              }
              await _serving(tester, '1 tsp (4 g)');
              await _type(tester, 'Calories', '2');
              await _type(tester, 'Name', 'Mae Ploy');
              tester.view.viewInsets = FakeViewPadding(bottom: keys);
              await tester.pumpAndSettle();
              // Pressed low on the screen, as it is come upon.
              await Scrollable.ensureVisible(
                tester.element(find.widgetWithText(FButton, _save)),
                alignment: 1,
              );
              await tester.pumpAndSettle();
              await tester.tap(find.text(_save));
              await tester.pumpAndSettle();
              final list = tester.getRect(
                find
                    .ancestor(
                      of: find.byType(TypedFoodForm),
                      matching: find.byType(ListView),
                    )
                    .first,
              );
              for (final said in [_field('Name'), find.text(_taken)]) {
                final drawn = tester.getRect(said);
                expect(list.expandToInclude(drawn), list);
              }
            },
          );
          await tester.pump(const Duration(milliseconds: 300));
        });
      }
    }

    testWidgets('a name refused brings up its own form, not another line’s '
        'that was refused before, and moves nothing that is on screen', (
      tester,
    ) async {
      server
        ..put = golden('nutrition_typed_food_name_taken')
        ..putStatus = 422;
      await openSheet(tester, view: const Size(700, 900));
      Finder inRow(String raw, Finder finder) => find.descendant(
        of: find.ancestor(
          of: find.text(raw),
          matching: find.byWidgetPredicate(
            (w) => w.runtimeType.toString() == '_MatchRow',
          ),
        ),
        matching: finder,
      );
      Future<Rect> refused(String raw, {required double at}) async {
        final save = inRow(raw, find.widgetWithText(FButton, _save));
        await Scrollable.ensureVisible(tester.element(save), alignment: at);
        await tester.pumpAndSettle();
        await tester.tap(save);
        await tester.pumpAndSettle();
        final list = tester.getRect(find.byType(ListView).first);
        final said = tester.getRect(inRow(raw, find.text(_taken)));
        expect(list.expandToInclude(said), list, reason: raw);
        return said;
      }

      for (final raw in [_paste, _ginger]) {
        await openU30Editor(tester, raw);
        if (inRow(raw, find.byType(TypedFoodForm)).evaluate().isEmpty) {
          await tapU30(tester, inRow(raw, find.text(_closed)));
        }
        for (final (box, text) in [
          ('Serving size', '1 tsp (4 g)'),
          ('Calories', '2'),
          ('Name', 'Mae Ploy'),
        ]) {
          await tester.ensureVisible(inRow(raw, _field(box)));
          await tester.enterText(inRow(raw, _field(box)), text);
          await tester.pump(const Duration(milliseconds: 300));
        }
        await refused(raw, at: 0);
      }
      await refused(_paste, at: 0);
      final said = await refused(_paste, at: 1);
      await tester.tap(inRow(_paste, find.widgetWithText(FButton, _save)));
      await tester.pumpAndSettle();
      expect(tester.getRect(inRow(_paste, find.text(_taken))), said);
      await tester.pump(const Duration(milliseconds: 300));
    });

    for (final (scale, lines) in [(1.0, 2), (2.0, 3)]) {
      testWidgets('390 px, text × $scale: the sentence of two foods wraps '
          'whole, and Save is on', (tester) async {
        await letting(
          scale > 1
              ? const {
                  'nutrition/review_sheet.dart',
                  'nutrition/match_fix_panel.dart',
                }
              : const {},
          () async {
            await openSheet(tester, view: const Size(390, 1400), scale: scale);
            await openU30Editor(tester, _paste);
            await _serving(tester, '1 egg (50 g)');
            expect(await expectWhole(tester, find.text(_twoFoods)), lines);
            expect(_on(tester, _save), isTrue);
          },
        );
      });
    }

    for (final (view, scale, twoColumns) in [
      (u30Dialog, 1.0, true),
      (u30Dialog, 1.5, false),
      (u30Dialog, 2.0, false),
      (u30Phone, 1.0, false),
      (u30Phone, 1.5, false),
      (u30TallPhone, 2.0, false),
      (const Size(360, 1400), 2.0, false),
    ]) {
      final width = view == u30Dialog ? 760 : view.width.toInt();
      final at = '$width px, text × $scale';

      /// [body], with nothing running over but rows of the sheet that did on
      /// a phone at a large text scale before typed foods
      /// (nutrition_u30_test.dart): a group's header, and "Save match &
      /// amount" beside its Cancel.
      void sweep(String name, Future<void> Function(WidgetTester) body) =>
          testWidgets('$at: $name', (tester) async {
            await letting(
              view != u30Dialog && scale > 1
                  ? const {
                      'nutrition/review_sheet.dart',
                      'nutrition/match_fix_panel.dart',
                    }
                  : const {},
              () => body(tester),
            );
          });

      /// The panel of the curry's paste, which USDA has no food for, with the
      /// typed food offered on it.
      Future<void> openCurry(WidgetTester tester) async {
        server.matches = golden('nutrition_matches_typed_offered');
        await openSheet(tester, view: view, scale: scale);
        await openU30Editor(tester, _curry);
      }

      sweep('the row, the earlier food, and a search USDA did not answer', (
        tester,
      ) async {
        await openCurry(tester);
        await expectWhole(tester, find.text(_closed));
        final typed = find.byType(CandidateRow).first;
        Future<void> offered(Finder row) async {
          for (final text in ['Red curry paste', _chip]) {
            await expectWhole(
              tester,
              find.descendant(of: row, matching: find.text(text)),
            );
          }
        }

        await offered(typed);
        await tapU30(tester, typed);
        await offered(typed);
        await tester.enterText(
          find.descendant(
            of: find.byType(SearchRow),
            matching: find.byType(EditableText),
          ),
          'red cur',
        );
        await tapU30(tester, find.text('Search'));
        await expectWhole(tester, find.text(_noKey));
        await expectWhole(tester, find.text('Results for "red cur"'));
        expect(find.byType(CandidateRow), findsNWidgets(2));
        await offered(find.byType(CandidateRow).last);
      });

      sweep('the form, empty, with each sentence, and its name taken', (
        tester,
      ) async {
        await openCurry(tester);
        await tapU30(tester, find.text(_closed));
        for (final text in [
          _open,
          'Name',
          'Serving size',
          _hintServing,
          for (final line in _boxes) line.split(',').first,
          _amounts,
          _save,
          'Cancel',
          _needs,
        ]) {
          await expectWhole(tester, find.text(text));
        }
        expect(
          tester.getTopLeft(_field('Protein, grams')).dx >
              tester.getTopLeft(_field('Total Fat, grams')).dx + 100,
          twoColumns,
        );
        if (scale == 1) {
          for (final line in _boxes) {
            expect(
              tester.getCenter(_field(line)).dy,
              moreOrLessEquals(
                tester.getCenter(find.text(line.split(',').first)).dy,
                epsilon: 1,
              ),
              reason: '$line: its box beside it',
            );
          }
        }
        // A box holds the largest figure whole.
        await _type(tester, 'Calories', '1000000');
        final figure = tester.renderObject<RenderEditable>(
          find.descendant(
            of: _field('Calories'),
            matching: find.byWidgetPredicate(
              (w) => w.runtimeType.toString() == '_Editable',
            ),
          ),
        );
        expect(
          figure.getMaxIntrinsicWidth(double.infinity),
          lessThanOrEqualTo(figure.size.width),
        );
        expect(find.text(_needs), findsOneWidget);

        final line = (golden('nutrition_serving_no_usda_food')['lines'] as List)
            .cast<Map<String, dynamic>>()
            .firstWhere((line) => (line['item'] as Map)['raw'] == _curry);
        server.servings['1 Tbsp (15 g)'] =
            line['answer'] as Map<String, dynamic>;
        for (final (serving, sentence) in [
          (
            '1 Tbsp (15 g)',
            'Counts 45 g for this line (2–4 tablespoons (the midpoint) = 3 '
                'servings).',
          ),
          (
            '1 tsp (5 mL)',
            'Counts 15 g for this line (1 tablespoon = 3 servings; mL read '
                'as grams).',
          ),
          ('3 oz (85 g)', 'Counts 283 g for this line (from its 10 ounces).'),
          (
            '½ can (200 g)',
            'Counts 425 g for this line (from its printed weight).',
          ),
          ('2 oz (56 g)', 'The line gives no amount.'),
          ('1 egg (50 g)', _twoFoods),
          ('100 g', _unreadable),
        ]) {
          await _serving(tester, serving);
          await expectWhole(tester, find.text(sentence));
        }

        server
          ..put = golden('nutrition_typed_food_name_taken')
          ..putStatus = 422;
        await tapU30(tester, find.text(_save));
        await expectWhole(tester, find.text(_taken));
        await expectWhole(tester, find.text(_unreadable));
      });

      sweep('a line on a typed food, its form, and its waiting for an amount', (
        tester,
      ) async {
        // The saved words of a volume-only serving as the owner approved them
        // (T1 b). SYNTHESIZED: on this line, beside the server's own.
        const basis =
            '2 tablespoon = 2 servings of 1 Tbsp (15 mL); mL read as grams';
        for (final (rows, note) in [
          (server.matches, '1 tablespoon = 1 serving of 1 Tbsp (15 g)'),
          (_edited(server.matches, 1, match: {'gram_basis': basis}), basis),
        ]) {
          server.matches = rows;
          cubit = NutritionCubit(server.repository, _slug, section: _section);
          await openSheet(tester, view: view, scale: scale);
          await openU30Editor(tester, _paste);
          for (final text in [
            '· 15 g · package serving size',
            'amount: $note',
            _open,
            _everyLine,
          ]) {
            await expectWhole(tester, find.text(text));
          }
          for (var chip = 0; chip < 2; chip++) {
            await expectWhole(tester, find.text(_chip).at(chip));
          }
          await tester.pump(const Duration(milliseconds: 300));
        }
        server.matches = golden('nutrition_typed_food_no_amount');
        cubit = NutritionCubit(server.repository, _slug, section: _section);
        await openSheet(tester, view: view, scale: scale);
        await openU30Editor(tester, _paste);
        for (final text in [_closed, _chip, 'Confirm with amount']) {
          await expectWhole(tester, find.text(text));
        }
        await tapU30(tester, find.text(_closed));
        await expectWhole(tester, find.text(_everyLine));
        await tester.pump(const Duration(milliseconds: 300));
      });

      sweep('the label', (tester) async {
        _view(tester, const Size(800, 4000));
        final label = golden('nutrition_typed_food');
        for (final (body, source) in [
          (label, '$_source. Some amounts use a similar food’s figures.'),
          (_unfilled(label), _source),
        ]) {
          server.label = body;
          final cubit = NutritionCubit(server.repository, _slug)..load();
          addTearDown(cubit.close);
          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pumpWidget(
            _app(
              Scaffold(
                body: Align(
                  alignment: Alignment.topLeft,
                  child: SizedBox(
                    width: width.toDouble(),
                    child: BlocProvider.value(
                      value: cubit,
                      child: const NutritionPanel(isAdmin: false),
                    ),
                  ),
                ),
              ),
              scale: scale,
            ),
          );
          await tester.pumpAndSettle();
          await expectWhole(tester, find.text(source));
        }
      });
    }
  });

  group('the admin queue beside its list: a line chosen', () {
    /// The library's own queue page after the golden's five rows.
    void long() {
      final pages = jsonDecode(
        File(
          'test/fixtures/nutrition_review_worst_pages.json',
        ).readAsStringSync(),
      );
      server.queue = {
        ...server.queue,
        'items': [
          ...server.queue['items'] as List,
          ...pages['page1']['items'] as List,
        ],
      };
    }

    setUp(
      () => server
        ..matches = _untyped()
        ..matchesOf['sourdough-starter'] = golden(
          'nutrition_matches_held_pick',
        ),
    );

    const wide = Size(1024, 1400);
    const oysters = '1 pound oysters, scrubbed';

    /// SYNTHESIZED: the paste's queue after its fix, without its row.
    Map<String, dynamic> without(Map<String, dynamic> queue) => {
      ...queue,
      'items': [
        for (final row in queue['items'] as List)
          if ((row as Map)['raw'] != _paste) row,
      ],
    };

    Finder rowOf(String raw) => find.textContaining(raw, findRichText: true);

    bool inPane(WidgetTester tester) =>
        FocusManager.instance.primaryFocus!.rect.left >=
        tester.getRect(find.byType(VerticalDivider)).right;

    bool on(WidgetTester tester, String button) =>
        Focus.of(tester.element(find.text(button))).hasPrimaryFocus;

    Finder inList(String raw, {bool skipOffstage = true}) => find.descendant(
      of: find.byType(ListView).first,
      matching: find.textContaining(
        raw,
        findRichText: true,
        skipOffstage: skipOffstage,
      ),
      skipOffstage: skipOffstage,
    );

    bool onRow(WidgetTester tester, String raw) =>
        Focus.of(tester.element(inList(raw).first)).hasPrimaryFocus;

    /// The amount box has the cursor, and the keyboard is up.
    void inAmount(WidgetTester tester) {
      expect(find.text('How much is it?'), findsOneWidget);
      expect(
        tester
            .widget<EditableText>(find.byType(EditableText).first)
            .focusNode
            .hasPrimaryFocus,
        isTrue,
      );
      expect(tester.testTextInput.isVisible, isTrue);
    }

    Future<void> press(
      WidgetTester tester,
      LogicalKeyboardKey key, {
      bool shift = false,
    }) async {
      if (shift) {
        await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      }
      await tester.sendKeyEvent(key);
      if (shift) {
        await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      }
      await tester.pump();
      await tester.pump();
    }

    final ways = <String, Future<void> Function(WidgetTester, String)>{
      for (final (name, key) in [
        ('Enter', LogicalKeyboardKey.enter),
        ('Space', LogicalKeyboardKey.space),
      ])
        name: (tester, raw) async {
          Focus.of(tester.element(rowOf(raw).first)).requestFocus();
          await tester.pump();
          await press(tester, key);
        },
      'a click': (tester, raw) async {
        await tester.tap(rowOf(raw).first, kind: PointerDeviceKind.mouse);
        await tester.pump();
        await tester.pump();
      },
      'a touch': (tester, raw) async {
        await tester.tap(rowOf(raw).first);
        await tester.pump();
        await tester.pump();
      },
    };

    for (final MapEntry(key: way, value: choose) in ways.entries) {
      testWidgets('with $way: the first stop of its pane is one Tab away, also '
          'while it loads, and chosen again', (tester) async {
        long();
        await openQueue(tester, view: wide);
        await tester.drag(find.byType(ListView).first, const Offset(0, 900));
        await tester.pumpAndSettle();
        await choose(tester, oysters);
        await tester.pumpAndSettle();
        final gate = server.matchesGate = Completer();
        await choose(tester, _paste);
        expect(inPane(tester), isTrue);
        gate.complete();
        server.matchesGate = null;
        await tester.pumpAndSettle();
        expect(tester.testTextInput.isVisible, isFalse);
        await press(tester, LogicalKeyboardKey.tab);
        expect(on(tester, 'Skip'), isTrue);
        await choose(tester, _paste);
        if (!way.startsWith('a ')) {
          // By keys the cursor was on the row; else Skip still has it.
          await press(tester, LogicalKeyboardKey.tab);
        }
        expect(on(tester, 'Skip'), isTrue);
        // No trap: back is its row, from the first stop and from the pane.
        for (final from in ['the first stop', 'the pane itself']) {
          await press(tester, LogicalKeyboardKey.tab, shift: true);
          expect(onRow(tester, _paste), isTrue, reason: from);
          await choose(tester, _paste);
        }
        await tester.pump(const Duration(milliseconds: 300));
      });

      testWidgets('with $way: where it can’t be loaded, Tab is on Retry, and '
          'after it on the pane’s first stop', (tester) async {
        await openQueue(tester, view: wide);
        await choose(tester, oysters);
        await tester.pumpAndSettle();
        server.matchesDrop = true;
        await choose(tester, _paste);
        await tester.pumpAndSettle();
        await press(tester, LogicalKeyboardKey.tab);
        expect(on(tester, 'Retry'), isTrue);
        server.matchesDrop = false;
        await press(tester, LogicalKeyboardKey.enter);
        await tester.pumpAndSettle();
        await press(tester, LogicalKeyboardKey.tab);
        expect(on(tester, 'Skip'), isTrue);
      });

      testWidgets('with $way: a cursor moved while it loads stays', (
        tester,
      ) async {
        await openQueue(tester, view: wide, head: true);
        await choose(tester, oysters);
        await tester.pumpAndSettle();
        final gate = server.matchesGate = Completer();
        await choose(tester, _paste);
        await press(tester, LogicalKeyboardKey.tab, shift: true);
        final moved = FocusManager.instance.primaryFocus;
        expect(inPane(tester), isFalse);
        gate.complete();
        await tester.pumpAndSettle();
        expect(FocusManager.instance.primaryFocus, same(moved));
      });
    }

    /// A line that waits for its amount came up [by] a click or a touch: the
    /// cursor is in its box. By keys it is on the pane itself, the box further on
    /// (`_boxUp` in the queue says why).
    Future<void> inAmountOrOnPane(WidgetTester tester, String by) async {
      if (!by.startsWith('a ')) {
        expect(tester.testTextInput.isVisible, isFalse);
        expect(inPane(tester), isTrue);
        // USDA's portions, where there are any, stand before the box.
        for (var i = 0; i < 4 && !tester.testTextInput.isVisible; i++) {
          await press(tester, LogicalKeyboardKey.tab);
        }
      }
      inAmount(tester);
    }

    /// To [stop] of the pane past the pane's own place, as Tab comes in from the
    /// list.
    Future<void> comeTo(WidgetTester tester, String stop) async {
      for (final at in [rowOf(oysters).first, find.text(stop)]) {
        Focus.of(tester.element(at)).requestFocus();
        await tester.pump();
      }
    }

    for (final MapEntry(key: way, value: choose) in ways.entries) {
      testWidgets('with $way: a line that waits for its amount has the cursor '
          '${way.startsWith('a ') ? 'in its box' : 'on its pane'}, not one the '
          'person moved meanwhile', (tester) async {
        server.matches = golden('nutrition_typed_food_no_amount');
        await openQueue(tester, view: wide);
        await choose(tester, oysters);
        await tester.pumpAndSettle();
        await choose(tester, _paste);
        await tester.pumpAndSettle();
        await inAmountOrOnPane(tester, way);
        await ways['Enter']!(tester, oysters);
        await tester.pumpAndSettle();
        final gate = server.matchesGate = Completer();
        await choose(tester, _paste);
        await press(tester, LogicalKeyboardKey.tab, shift: true);
        gate.complete();
        await tester.pumpAndSettle();
        expect(onRow(tester, _paste), isTrue);
        expect(tester.testTextInput.isVisible, isFalse);
      });
    }

    for (final by in ['Enter', 'a click']) {
      testWidgets('and fixed with $by, the next line waiting for its amount: '
          'the cursor is in its box, or by keys on the pane', (tester) async {
        final first = (server.queue['items'] as List).first as Map;
        // SYNTHESIZED: the oysters' recipe holds that line alone, as the queue
        // has it.
        server
          ..matches = golden('nutrition_typed_food_no_amount')
          ..matchesOf[(first['recipe'] as Map)['slug'] as String] = {
            'items': [
              {...first, 'candidates': <Object>[], 'portions': <Object>[]},
            ],
          };
        await openQueue(tester, view: wide);
        await ways[by]!(tester, oysters);
        await tester.pumpAndSettle();
        final skip = find.text(heldSkipLabel);
        if (by == 'Enter') {
          Focus.of(tester.element(skip)).requestFocus();
          await tester.pump();
        }
        server
          ..put = server.matchesOf.values.last
          ..queue = {
            ...server.queue,
            'items': (server.queue['items'] as List).sublist(1),
          };
        if (by == 'Enter') {
          await press(tester, LogicalKeyboardKey.enter);
        } else {
          await tester.tap(skip, kind: PointerDeviceKind.mouse);
        }
        await tester.pumpAndSettle();
        expect(server.puts, hasLength(1));
        await inAmountOrOnPane(tester, by);
      });

      testWidgets('and confirmed with $by, which finds no grams: the cursor is '
          'in the amount box, or by keys on the pane', (tester) async {
        // SYNTHESIZED: the paste on a weak USDA match with no grams.
        final weak =
            ((golden('nutrition_typed_food_offer')['items'] as List)[0]
                    as Map)['match']
                as Map<String, dynamic>;
        server.matches = _edited(
          _untyped(),
          1,
          match: {
            ...weak,
            'confidence': 0.21,
            'grams': null,
            'gram_source': null,
            'gram_basis': null,
            'status': 'auto',
            'hold': null,
          },
        );
        server.put = _edited(
          server.matches,
          1,
          match: {'status': 'confirmed', 'confidence': 1.0},
        );
        await openQueue(tester, view: wide);
        if (by == 'Enter') {
          await comeTo(tester, 'Confirm');
          await press(tester, LogicalKeyboardKey.enter);
        } else {
          await ways[by]!(tester, _paste);
          await tester.pumpAndSettle();
          await tester.tap(find.text('Confirm'), kind: PointerDeviceKind.mouse);
        }
        await tester.pumpAndSettle();
        await inAmountOrOnPane(tester, by);
      });
    }

    /// The butter line in the queue's row [at]: it waits for its amount, and the
    /// 452 g of its four sticks stand in the box.
    void butterAt(int at) {
      final item = (golden('nutrition_matches_rules')['items'] as List)
          .cast<Map<String, dynamic>>()
          .singleWhere((m) => m['position'] == 12);
      // SYNTHESIZED: with no grams, as nutrition_c1_widgets_test.dart has it, and
      // in the queue.
      final butter = {
        ...item,
        'match': {
          ...item['match'] as Map<String, dynamic>,
          'grams': null,
          'gram_source': null,
          'gram_basis': null,
        },
      };
      const slug = 'classic-yellow-layer-cake';
      server
        ..matchesOf[slug] = {
          'items': [butter],
        }
        ..queue = {
          ...server.queue,
          'items': [...server.queue['items'] as List]
            ..insert(at, {
              ...butter,
              'recipe': {
                'id': slug,
                'slug': slug,
                'title': 'Classic Yellow Layer Cake',
              },
              'bucket': 'no_grams',
              'item_key': 'butter',
            }),
        };
    }

    /// Enter: in a text box a browser sends it as the box's own action.
    Future<void> enter(WidgetTester tester) async {
      if (tester.testTextInput.isVisible) {
        await tester.testTextInput.receiveAction(TextInputAction.done);
      } else {
        await press(tester, LogicalKeyboardKey.enter);
      }
      await tester.pumpAndSettle();
    }

    for (final from in [
      'a row',
      'the amount box beside it',
      'a box of the form that went',
    ]) {
      testWidgets('Enter twice on Skip, come to from $from, decides nothing on '
          'the next line', (tester) async {
        butterAt(2);
        if (from == 'the amount box beside it') {
          server.matches = golden('nutrition_typed_food_no_amount');
        }
        await openQueue(tester, view: wide);
        if (from == 'a row') {
          await comeTo(tester, 'Skip');
        } else if (from == 'a box of the form that went') {
          await tapU30(tester, find.text(_closed));
          Focus.of(tester.element(find.text('Skip'))).requestFocus();
          await tester.pump();
          await tapU30(tester, _field('Name'));
          await cancel(tester);
          expect(on(tester, 'Skip'), isTrue);
        } else {
          inAmount(tester);
          // As it fades, the framework gives the cursor back to the box.
          Focus.of(tester.element(find.text('Skip'))).requestFocus();
          await tester.pump();
        }
        // SYNTHESIZED: the glaze as it was, for the answer to a Skip.
        server
          ..put = _untyped()
          ..queue = without(server.queue);
        await enter(tester);
        expect(find.text('452'), findsOneWidget);
        await enter(tester);
        expect(server.puts, hasLength(1));
      });
    }

    testWidgets('a count chip clicked puts the cursor in no text box', (
      tester,
    ) async {
      await openQueue(tester, view: wide);
      await comeTo(tester, 'Skip');
      butterAt(0);
      await tester.tap(find.text('No grams').first);
      await tester.pumpAndSettle();
      expect(find.text('452'), findsOneWidget);
      expect(tester.testTextInput.isVisible, isFalse);
    });

    for (final from in ['another row', 'a button outside']) {
      testWidgets(
        'with a click, $from having the cursor: a line that waits for '
        'its amount has it on its pane',
        (tester) async {
          butterAt(2);
          await openQueue(tester, view: wide, head: true);
          final had = from == 'another row'
              ? rowOf(oysters).first
              : find.text('head');
          Focus.of(tester.element(had)).requestFocus();
          await tester.pump();
          if (from != 'another row') {
            // As the page's tab, chosen by keys: the queue comes up after it.
            final gate = Completer<void>();
            server.dio.interceptors.add(
              InterceptorsWrapper(
                onRequest: (options, handler) =>
                    gate.future.then((_) => handler.next(options)),
              ),
            );
            unawaited(
              tester
                  .element(find.byType(NutritionReviewQueue))
                  .read<NutritionReviewCubit>()
                  .load(),
            );
            await tester.pump();
            await tester.pump();
            expect(rowOf(oysters), findsNothing);
            gate.complete();
            await tester.pumpAndSettle();
          }
          await ways['a click']!(tester, '4 sticks unsalted butter');
          await tester.pumpAndSettle();
          expect(find.text('452'), findsOneWidget);
          await inAmountOrOnPane(tester, 'keys');
        },
      );
    }

    for (final (last, by) in [
      ('come to by keys', 'Enter'),
      ('back from the form', 'Enter'),
      ('there since the queue opened', 'a touch on Skip'),
      ('come to from the list', 'a touch on Skip'),
    ]) {
      // The box that goes gives the cursor back to the row it had come from.
      final row = last == 'come to from the list';
      testWidgets('and fixed with $by, the cursor in its amount box, $last: it '
          'is ${row ? 'on the pane' : 'in the next line’s'}', (tester) async {
        butterAt(2);
        server.matches = golden('nutrition_typed_food_no_amount');
        if (last == 'there since the queue opened') {
          // The paste first: it is chosen as the queue opens.
          server.queue = {
            ...server.queue,
            'items': (server.queue['items'] as List).sublist(1),
          };
        }
        await openQueue(tester, view: wide);
        switch (last) {
          case 'come to by keys':
            await ways['Enter']!(tester, oysters);
            await tester.pumpAndSettle();
            await ways['Enter']!(tester, _paste);
            await tester.pumpAndSettle();
            await inAmountOrOnPane(tester, 'keys');
          case 'back from the form':
            await tapU30(tester, find.text(_closed));
            await tapU30(tester, _field('Name'));
            await cancel(tester);
          case 'come to from the list':
            Focus.of(tester.element(rowOf(oysters).first)).requestFocus();
            await tester.pump();
            tester
                .widget<EditableText>(find.byType(EditableText).first)
                .focusNode
                .requestFocus();
            await tester.pump();
        }
        inAmount(tester);
        // SYNTHESIZED: the line with the grams sent, for the answer.
        server
          ..put = _edited(server.matches, 1, match: {'grams': 20})
          ..queue = without(server.queue);
        if (by == 'Enter') {
          // EXAMPLE INPUT, as a person types it.
          tester.testTextInput.enterText('20');
          await tester.pump();
          await enter(tester);
        } else {
          await tester.tap(find.text('Skip'));
          await tester.pumpAndSettle();
        }
        expect(server.puts, hasLength(1));
        expect(find.text('452'), findsOneWidget);
        await inAmountOrOnPane(tester, row ? 'keys' : 'a touch');
      });
    }

    for (final by in ['its box', 'Confirm']) {
      testWidgets(
        'its amount sent with Enter from $by and not saved: the cursor '
        'is ${by == 'Confirm' ? 'in its box again' : 'on its pane'}',
        (tester) async {
          server
            ..matches = golden('nutrition_typed_food_no_amount')
            ..putDrops = true;
          await openQueue(tester, view: wide);
          inAmount(tester);
          // EXAMPLE INPUT, as a person types it.
          tester.testTextInput.enterText('20');
          await tester.pump();
          if (by == 'Confirm') {
            final confirm = find.textContaining('Confirm').last;
            Focus.of(tester.element(confirm)).requestFocus();
            await tester.pump();
          }
          await enter(tester);
          expect(server.puts, hasLength(1));
          if (by == 'Confirm') {
            inAmount(tester);
          } else {
            expect(inPane(tester), isTrue);
            expect(tester.testTextInput.isVisible, isFalse);
          }
        },
      );
    }

    for (final by in ['Enter', 'a click', 'Enter, come to from a row']) {
      testWidgets('and fixed with $by: the next line’s first stop is one Tab '
          'away', (tester) async {
        await openQueue(tester, view: wide);
        if (by.endsWith('row')) {
          await comeTo(tester, 'Skip');
        } else {
          await ways['Enter']!(tester, _paste);
          await tester.pumpAndSettle();
          await press(tester, LogicalKeyboardKey.tab);
        }
        // SYNTHESIZED: the glaze as it was, for the answer to a Skip.
        server
          ..put = _untyped()
          ..queue = without(server.queue);
        if (by != 'a click') {
          await press(tester, LogicalKeyboardKey.enter);
        } else {
          await tester.tap(find.text('Skip'), kind: PointerDeviceKind.mouse);
        }
        await tester.pumpAndSettle();
        expect(server.puts, hasLength(1));
        expect(rowOf(_paste), findsNothing);
        expect(inPane(tester), isTrue);
        await press(tester, LogicalKeyboardKey.tab);
        expect(inPane(tester), isTrue);
        await press(tester, LogicalKeyboardKey.tab, shift: true);
        expect(inPane(tester), isFalse, reason: 'it was the first');
        expect(onRow(tester, '5 cups (25 ounces) all-purpose flour'), isTrue);
      });
    }

    testWidgets('again, its pane scrolled: Tab is on the first stop above', (
      tester,
    ) async {
      await openQueue(tester, view: const Size(1024, 600));
      await tapU30(tester, find.text(_closed));
      final skip = tester.getTopLeft(find.text('Skip')).dy;
      await tester.ensureVisible(find.text(_save));
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(find.text('Skip')).dy, lessThan(skip - 200));
      await ways['Enter']!(tester, _paste);
      await tester.pumpAndSettle();
      await press(tester, LogicalKeyboardKey.tab);
      expect(on(tester, 'Skip'), isTrue);
    });

    testWidgets('a box of the pane that lets the cursor go leaves it to the '
        'pane', (tester) async {
      await openQueue(tester, view: wide);
      await tester.tap(find.byType(EditableText).first);
      await tester.pumpAndSettle();
      expect(tester.testTextInput.isVisible, isTrue);
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(tester.testTextInput.isVisible, isFalse);
      await press(tester, LogicalKeyboardKey.tab);
      expect(on(tester, 'Skip'), isTrue);
    });

    testWidgets('and Retry, come to from a row: the cursor stays in the pane', (
      tester,
    ) async {
      server.matchesDrop = true;
      await openQueue(tester, view: wide);
      await comeTo(tester, 'Retry');
      server.matchesDrop = false;
      await press(tester, LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      await press(tester, LogicalKeyboardKey.tab);
      expect(on(tester, 'Skip'), isTrue);
    });

    testWidgets('the pane has the cursor again when the window has', (
      tester,
    ) async {
      FocusManager.instance.listenToApplicationLifecycleChangesIfSupported();
      await openQueue(tester, view: wide);
      await ways['Enter']!(tester, _paste);
      for (final state in [
        AppLifecycleState.inactive,
        AppLifecycleState.resumed,
      ]) {
        tester.binding.handleAppLifecycleStateChanged(state);
        await tester.pumpAndSettle();
      }
      await press(tester, LogicalKeyboardKey.tab);
      expect(on(tester, 'Skip'), isTrue);
    }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));

    testWidgets('a pane that went under the list has not the cursor when it is '
        'beside it again', (tester) async {
      await openQueue(tester, view: wide);
      await ways['Enter']!(tester, _paste);
      expect(inPane(tester), isTrue);
      for (final width in [700.0, 1024.0]) {
        tester.view.physicalSize = Size(width, 1400);
        await tester.pumpAndSettle();
      }
      expect(inPane(tester), isFalse);
      // The cursor is nowhere: that it came from a row before is over.
      server.matches = golden('nutrition_typed_food_no_amount');
      await ways['a click']!(tester, oysters);
      await tester.pumpAndSettle();
      await ways['a click']!(tester, _paste);
      await tester.pumpAndSettle();
      inAmount(tester);
    });

    testWidgets('a screen reader has no more to stop on than before', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await openQueue(tester, view: wide);
      Focus.of(tester.element(rowOf(_paste).first)).requestFocus();
      await tester.pumpAndSettle();
      final focused = <String>[];
      List<String> spoken() {
        final said = <String>[];
        focused.clear();
        bool visit(SemanticsNode node) {
          said.add('${node.id} ${node.label}');
          if (node.flagsCollection.isFocused.toBoolOrNull() ?? false) {
            focused.add(node.label);
          }
          node.visitChildren(visit);
          return true;
        }

        visit(tester.getSemantics(find.byType(NutritionReviewQueue)));
        return said;
      }

      final before = spoken();
      expect(before.length, greaterThan(20));
      expect(focused.single, contains(_paste));
      await press(tester, LogicalKeyboardKey.enter);
      expect(onRow(tester, _paste), isFalse);
      expect(spoken(), before);
      expect(focused, isEmpty, reason: 'none without a name');
      handle.dispose();
    });

    for (final at in ['above', 'below']) {
      testWidgets('Shift+Tab out of the pane brings its row in from $at', (
        tester,
      ) async {
        long();
        await openQueue(tester, view: const Size(1024, 500));
        const raw = '1 (18- to 20-inch) baguette, sliced in half horizontally';
        final list = find.byType(ListView).first;
        await tester.scrollUntilVisible(
          inList(raw),
          100,
          scrollable: find
              .descendant(of: list, matching: find.byType(Scrollable))
              .first,
        );
        await ways['Enter']!(tester, raw);
        await tester.pumpAndSettle();
        // Just out of what shows, and built.
        final shown = tester.element(inList(raw).first);
        final place = Focus.of(shown).rect;
        final position = Scrollable.of(shown).position;
        position.jumpTo(
          position.pixels +
              (at == 'above'
                  ? place.bottom - tester.getRect(list).top
                  : place.top - tester.getRect(list).bottom),
        );
        await tester.pumpAndSettle();
        expect(inList(raw).hitTestable(), findsNothing);
        expect(inList(raw, skipOffstage: false), findsWidgets);
        await press(tester, LogicalKeyboardKey.tab, shift: true);
        await tester.pumpAndSettle();
        expect(onRow(tester, raw), isTrue);
        final shows = tester.getRect(list);
        final row = FocusManager.instance.primaryFocus!.rect;
        expect(row.top, greaterThanOrEqualTo(shows.top));
        expect(row.bottom, lessThanOrEqualTo(shows.bottom));
      });
    }

    testWidgets('Shift+Tab out of the pane is in the list where its row is not '
        'built', (tester) async {
      long();
      await openQueue(tester, view: const Size(1024, 700));
      await ways['Enter']!(tester, _paste);
      await tester.pumpAndSettle();
      await press(tester, LogicalKeyboardKey.tab);
      expect(on(tester, 'Skip'), isTrue);
      await tester.drag(find.byType(ListView).first, const Offset(0, -2000));
      await tester.pumpAndSettle();
      expect(inList(_paste, skipOffstage: false), findsNothing);
      await press(tester, LogicalKeyboardKey.tab, shift: true);
      expect(inPane(tester), isFalse);
    });

    for (final built in [true, false]) {
      testWidgets('Shift+Tab out of the pane is the app’s own key, its row '
          '${built ? '' : 'not '}built: not left to the browser', (
        tester,
      ) async {
        long();
        await openQueue(tester, view: const Size(1024, 700));
        await ways['Enter']!(tester, _paste);
        await tester.pumpAndSettle();
        await press(tester, LogicalKeyboardKey.tab);
        // Inside the pane first: from its second stop to its first.
        await press(tester, LogicalKeyboardKey.tab);
        if (!built) {
          await tester.drag(
            find.byType(ListView).first,
            const Offset(0, -2000),
          );
          await tester.pumpAndSettle();
        }
        await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
        for (final inside in [true, false]) {
          expect(await tester.sendKeyDownEvent(LogicalKeyboardKey.tab), isTrue);
          await tester.sendKeyUpEvent(LogicalKeyboardKey.tab);
          await tester.pump();
          await tester.pump();
          expect(inPane(tester), inside);
        }
        await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      });
    }

    testWidgets('nothing else takes the cursor into the pane', (tester) async {
      long();
      // SYNTHESIZED: 1019 groups, where the library's page has 620.
      server.queue = {...server.queue, 'total': 1019, 'groups': 1019};
      await openQueue(tester, view: wide);
      Future<void> stays(String what) async {
        await tester.pumpAndSettle();
        expect(inPane(tester), isFalse, reason: what);
      }

      // Chosen, and left by the person.
      await ways['Enter']!(tester, _paste);
      await tester.pumpAndSettle();
      await press(tester, LogicalKeyboardKey.tab, shift: true);
      await stays('Shift+Tab');
      for (final text in ['Load more', 'Worst match', 'Lines', 'No match']) {
        final button = find.text(text);
        if (text == 'Load more') {
          await tester.scrollUntilVisible(
            button,
            300,
            scrollable: find
                .descendant(
                  of: find.byType(ListView).first,
                  matching: find.byType(Scrollable),
                )
                .first,
          );
        }
        Focus.of(tester.element(button)).requestFocus();
        await tester.pump();
        final reads = server.requests.length;
        await press(tester, LogicalKeyboardKey.enter);
        await stays(text);
        expect(server.requests.length, greaterThan(reads), reason: text);
      }
      for (final width in [1400.0, 700.0, 1024.0]) {
        tester.view.physicalSize = Size(width, 1400);
        await tester.pumpAndSettle();
      }
      await stays('the window’s width');
    });

    testWidgets('a line chosen over the pane, the window widened: the cursor '
        'is not in the pane', (tester) async {
      await openQueue(tester, view: const Size(700, 1400));
      await ways['Enter']!(tester, _paste);
      tester.view.physicalSize = wide;
      await tester.pumpAndSettle();
      expect(FocusManager.instance.primaryFocus, isA<FocusScopeNode>());
    });

    testWidgets('over the pane, the cursor stays on the row', (tester) async {
      await openQueue(tester, view: const Size(700, 844));
      expect(find.byType(VerticalDivider), findsNothing);
      await ways['Enter']!(tester, _paste);
      await tester.pumpAndSettle();
      expect(
        Focus.of(tester.element(rowOf(_paste).first)).hasPrimaryFocus,
        isTrue,
      );
    });

    testWidgets('over the pane, the cursor goes back to the row, not to the '
        'amount box, when the form closes', (tester) async {
      server.matches = golden('nutrition_typed_food_no_amount');
      await openQueue(tester, view: const Size(700, 1800));
      await tapU30(tester, find.text(_closed));
      Focus.of(tester.element(rowOf(oysters).first)).requestFocus();
      await tester.pump();
      await tapU30(tester, _field('Name'));
      await cancel(tester);
      expect(
        Focus.of(tester.element(rowOf(oysters).first)).hasPrimaryFocus,
        isTrue,
      );
    });

    testWidgets('Shift+Tab up the list meets its head once', (tester) async {
      long();
      await openQueue(tester, view: const Size(1024, 500));
      await tester.drag(find.byType(ListView).first, const Offset(0, -900));
      await tester.pumpAndSettle();
      final row = find
          .descendant(
            of: find.byType(ListView).first,
            matching: find.byWidgetPredicate((w) => w is FTappable),
          )
          .hitTestable()
          .last;
      Focus.of(
        tester.element(
          find.descendant(of: row, matching: find.byType(Row)).first,
        ),
      ).requestFocus();
      await tester.pump();
      var head = 0;
      for (var i = 0; i < 25; i++) {
        await press(tester, LogicalKeyboardKey.tab, shift: true);
        await tester.pumpAndSettle();
        head += on(tester, 'Lines') ? 1 : 0;
      }
      expect(head, 1);
    });
  });

  group('the form’s two text boxes', () {
    Future<void> next(WidgetTester tester) async {
      expect(
        (tester.testTextInput.setClientArgs!['inputAction']),
        'TextInputAction.next',
      );
      await tester.testTextInput.receiveAction(TextInputAction.next);
      await tester.pumpAndSettle();
    }

    for (final host in ['List', 'Guided', 'queue', 'queue over the pane']) {
      testWidgets('ask the keyboard for "Next", down to Calories: $host', (
        tester,
      ) async {
        server.matches = _untyped();
        switch (host) {
          case 'List':
            await openSheet(tester);
            await openU30Editor(tester, _paste);
          case 'Guided':
            await openSheet(tester);
            await tapU30(tester, find.text('Guided (1)'));
          case 'queue':
            await openQueue(tester);
          default:
            await openQueue(tester, view: const Size(700, 844));
        }
        await tapU30(tester, find.text(_closed, skipOffstage: false));
        await tapU30(tester, _field('Name'));
        await next(tester);
        expect(_stop(tester), 'Serving size');
        // EXAMPLE INPUT, as a person types it; not a real package's.
        tester.testTextInput.enterText('1 English muffin (57 g)');
        await tester.pumpAndSettle();
        expect(find.text(_cantRead), findsNothing);
        await next(tester);
        expect(_stop(tester), 'Calories');
        expect(find.text(_cantRead), findsOneWidget);
        await tapU30(tester, _field(_boxes.last));
        expect(
          tester.testTextInput.setClientArgs!['inputAction'],
          'TextInputAction.done',
        );
      });
    }

    testWidgets('the sentence under one is the same piece where the columns '
        'change', (tester) async {
      final handle = tester.ensureSemantics();
      server.matches = _untyped();
      await openSheet(tester);
      await openU30Editor(tester, _paste);
      await tapU30(tester, find.text(_closed));
      // EXAMPLE INPUT, as a person types it; not a real package's.
      await _serving(tester, '1 English muffin (57 g)');
      await tapU30(tester, _field('Calories'));
      int piece(String said) => tester.getSemantics(find.text(said)).id;
      final refused = piece(_cantRead);
      for (final width in [600.0, 900.0]) {
        tester.view.physicalSize = Size(width, 1600);
        await tester.pumpAndSettle();
        expect(piece(_cantRead), refused, reason: '$width px');
      }
      handle.dispose();
    });
  });
}
