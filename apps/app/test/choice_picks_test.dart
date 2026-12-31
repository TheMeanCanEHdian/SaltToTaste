// The picks on a line that offers a choice (docs/mockups/choice-picks.html,
// approved 2026-12-30): the foods the line names stand first in the fix panel;
// a press marks one and Save sends it, through the real cubit and repository.
//
// The rows are the contract golden `nutrition_matches_choice`: five real lines
// (Peach Crisp 7; Pasta with Tomato, Bacon, and Onion 6; Risotto With Roasted
// Peppers and Pecorino 9; Stir-Fried Cumin Green Beans and Chicken 4; Roasted
// Radishes with Yogurt-Tahini Sauce 6). Where a test needs what the golden
// cannot give, it edits the body and says so, with EDITED. When the server
// sends `choice` is `_choiceOf`'s rule (nutrition_handlers.dart).

import 'dart:ui' show Tristate;

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forui/forui.dart';
import 'package:salt_app/core/api/nutrition_repository.dart';
import 'package:salt_app/core/theme/salt_theme.dart';
import 'package:salt_app/features/nutrition/match_fix_panel.dart';
import 'package:salt_app/features/nutrition/nutrition_cubit.dart';
import 'package:salt_app/features/nutrition/review_sheet.dart';

import 'nutrition_u30_test.dart' show openU30Editor, tapU30, u30Row;
import 'support/contract_goldens.dart';
import 'support/drawn_whole.dart';
import 'support/typed_food_server.dart';

const _peach =
    '¾ cup (about 4 ounces) coarsely chopped pecans, walnuts, or almonds';
const _bucatini = '1 pound bucatini, perciatelli, or linguine';
const _risotto = '1 ½ cups Carnaroli or Arborio rice';
const _chiles = '2 red or green chiles, seeded or not, thinly sliced';
const _radishes = '2 tablespoons chopped toasted pistachios or almonds';

const _held =
    'This line offers a choice — held out of the totals until a food is picked';
const _noAmount =
    'This line offers a choice, and no amount found — not counted';
const _offers = 'The recipe offers';
const _noneNames =
    'Nothing in the search names this ingredient — search by hand below.';
const _noOthers = 'No other cached matches for this line.';
const _save = 'Save match & amount';

// What the picks' rows read, by the golden.
const _pecanRow = [
  'coarsely chopped pecans',
  'Nuts, pecans, halves, raw · Foundation · 92% · 700 kcal per 100 g',
];
const _walnutRow = [
  'walnuts',
  'Nuts, walnuts, English, halves, raw · Foundation · 91% · '
      '679 kcal per 100 g',
];
const _almondRow = [
  'almonds',
  'Nuts, almonds · SR Legacy · 90% · 579 kcal per 100 g',
];
const _pistachioRow = [
  'chopped toasted pistachios',
  'Nuts, pistachio nuts, raw · current · 51% · 561 kcal per 100 g',
];
const _arborioRow = [
  'Arborio rice',
  'Rice, white, short-grain, raw, unenriched · SR Legacy · 95% · '
      '358 kcal per 100 g',
];

/// Peach Crisp's foods in the matcher's order, as `cases.md` lists them for
/// the stored search "pecans walnuts or almonds".
final _peachFoods = [
  for (final (id, name, type, score, kcal) in [
    (2707490, 'Almonds, flavored', 'Survey (FNDDS)', 0.2967, 599.0),
    (2706797, 'Almond chicken', 'Survey (FNDDS)', 0.2367, 195.0),
    (2707533, 'Almond butter', 'Survey (FNDDS)', 0.1067, 641.0),
    (2710181, 'Almond oil', 'Survey (FNDDS)', 0.1067, 884.0),
    (2707535, 'Almond paste', 'Survey (FNDDS)', 0.1067, 458.0),
    (2346395, 'Nuts, pecans, halves, raw', 'Foundation', 0.0867, 699.6),
    (
      2346394,
      'Nuts, walnuts, English, halves, raw',
      'Foundation',
      0.0767,
      678.7,
    ),
    (170182, 'Nuts, pecans', 'SR Legacy', 0.0667, 691.0),
  ])
    {
      'fdc_id': id,
      'description': name,
      'data_type': type,
      'confidence': score,
      'kcal_per_100g': kcal,
    },
];

/// The golden's rows with [edit] laid over the line [raw]; a null takes the
/// key away.
Map<String, dynamic> _body([
  String? raw,
  Map<String, Object?> edit = const {},
]) {
  final items = (golden('nutrition_matches_choice')['items'] as List)
      .cast<Map<String, dynamic>>();
  expect(raw == null || items.any((row) => row['raw'] == raw), isTrue);
  return {
    'items': [
      for (final row in items)
        row['raw'] == raw
            ? ({...row, ...edit}
                ..removeWhere((k, v) => k == 'choice' && v == null))
            : row,
    ],
  };
}

Map<String, dynamic> _row(String raw) =>
    (golden('nutrition_matches_choice')['items'] as List)
        .cast<Map<String, dynamic>>()
        .singleWhere((row) => row['raw'] == raw);

Finder get _rows => find.descendant(
  of: find.byType(FixPanel),
  matching: find.byType(CandidateRow),
);

/// The two texts of each listed food, in the order drawn.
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

/// The names of the rows drawn as chosen.
List<String> _marked(WidgetTester tester) => [
  for (final (i, texts) in _said(tester).indexed)
    if (find
        .descendant(of: _rows.at(i), matching: find.byIcon(FLucideIcons.check))
        .evaluate()
        .isNotEmpty)
      texts.first,
];

Finder _others(int n) => find.text('Other foods found ($n)');
Finder get _anyOthers => find.textContaining('Other foods found');

Finder _button(String text) => find.widgetWithText(FButton, text);

bool _awake(WidgetTester tester) =>
    tester.widget<FButton>(_button(_save)).onPress != null;

Finder get _amount => find
    .descendant(of: find.byType(FixPanel), matching: find.byType(EditableText))
    .last;

Finder get _box => find.descendant(
  of: find.byType(SearchRow),
  matching: find.byType(EditableText),
);

String _text(WidgetTester tester, Finder box) =>
    tester.widget<EditableText>(box).controller.text;

void main() {
  late TypedFoodServer server;
  late NutritionCubit cubit;

  // The app's own fonts: a layout is not proven without them.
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
      ('packages/forui/Inter', ['packages/forui/assets/fonts/inter/Inter.ttf']),
    ]) {
      final loader = FontLoader(family);
      for (final asset in assets) {
        loader.addFont(rootBundle.load(asset));
      }
      await loader.load();
    }
  });

  setUp(() {
    server = TypedFoodServer()..matches = _body();
    cubit = NutritionCubit(server.repository, 'slug');
  });
  tearDown(() => cubit.close());

  Future<void> pump(
    WidgetTester tester,
    Widget home, {
    required Size view,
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
          home: BlocProvider.value(value: cubit, child: home),
        ),
      ),
    );
  }

  /// The review sheet over [server]'s rows; with [raw], that line's panel open.
  Future<void> open(
    WidgetTester tester,
    String? raw, {
    Size view = const Size(1280, 1600),
    double scale = 1,
    bool admin = true,
  }) async {
    await pump(
      tester,
      Builder(
        builder: (context) => Scaffold(
          body: FButton(
            onPress: () => showReviewSheet(context, isAdmin: admin),
            child: const Text('open'),
          ),
        ),
      ),
      view: view,
      scale: scale,
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    if (raw != null) {
      await openU30Editor(tester, raw);
      expect(find.byType(FixPanel), findsOneWidget);
    }
  }

  /// One panel that stays up while its line changes, as in the review queue's
  /// pane: the sheet's own closes with the row it stands under.
  Future<ValueNotifier<Map<String, dynamic>>> openPane(
    WidgetTester tester,
    Map<String, dynamic> row,
  ) async {
    final shown = ValueNotifier(row);
    addTearDown(shown.dispose);
    await pump(
      tester,
      Scaffold(
        body: SingleChildScrollView(
          child: ValueListenableBuilder(
            valueListenable: shown,
            builder: (context, row, _) => FixPanel(
              match: IngredientMatch.fromJson(row),
              busy: false,
              onDone: () {},
              showCancel: false,
            ),
          ),
        ),
      ),
      view: const Size(700, 1600),
    );
    await tester.pumpAndSettle();
    return shown;
  }

  Iterable<SentRequest> searches() =>
      server.requests.where((r) => r.uri.path.endsWith('/nutrition/search'));

  for (final admin in [true, false]) {
    testWidgets('1. the reason: a choice, with and without an amount; with no '
        'match, the old one (${admin ? 'admin' : 'member'})', (tester) async {
      await open(tester, null, admin: admin);
      Finder inRow(String raw, String text) =>
          find.descendant(of: u30Row(raw), matching: find.text(text));
      for (final raw in [_peach, _risotto, _radishes]) {
        expect(inRow(raw, _held), findsOneWidget);
      }
      expect(inRow(_chiles, _noAmount), findsOneWidget);
      expect(
        inRow(_bucatini, 'No USDA match found — not counted'),
        findsOneWidget,
      );
      expect(
        find.textContaining('This line offers a choice'),
        findsNWidgets(4),
      );
      expect(find.textContaining('Match looks off'), findsNothing);
      expect(
        find.text('Fix match & amount'),
        admin ? findsNWidgets(4) : findsNothing,
      );
      expect(find.byType(FixPanel), findsNothing);
      expect(find.text(_offers), findsNothing);
    });
  }

  testWidgets('2. every named food has a record: three picks, the others '
      'behind a row that says how many', (tester) async {
    // EDITED: the line's own foods are those of cases.md, so that the count
    // does not lean on what the capture happens to list.
    server.matches = _body(_peach, {
      'candidates': _peachFoods,
      'candidates_query': 'pecans walnuts or almonds',
    });
    await open(tester, _peach);
    expect(find.text(_offers), findsOneWidget);
    expect(_said(tester), [_pecanRow, _walnutRow, _almondRow]);
    expect(find.textContaining('Search for '), findsNothing);
    expect(_marked(tester), isEmpty);
    expect(_awake(tester), isFalse);
    expect(_others(6), findsOneWidget);
    // Between the picks and the search box.
    expect(
      tester.getTopLeft(_others(6)).dy,
      inExclusiveRange(
        tester.getBottomLeft(_rows.last).dy,
        tester.getTopLeft(find.byType(SearchRow)).dy,
      ),
    );

    await tapU30(tester, _others(6));
    expect(_said(tester), [
      _pecanRow,
      _walnutRow,
      _almondRow,
      ['Almonds, flavored', 'current · 30% · 599 kcal per 100 g'],
      ['Almond chicken', 'Survey (FNDDS) · 24% · 195 kcal per 100 g'],
      ['Almond butter', 'Survey (FNDDS) · 11% · 641 kcal per 100 g'],
      ['Almond oil', 'Survey (FNDDS) · 11% · 884 kcal per 100 g'],
      ['Almond paste', 'Survey (FNDDS) · 11% · 458 kcal per 100 g'],
      ['Nuts, pecans', 'SR Legacy · 7% · 691 kcal per 100 g'],
    ]);
    // The line's own food is marked there, as today.
    expect(_marked(tester), ['Almonds, flavored']);
    await tapU30(tester, _others(6));
    expect(_rows, findsNWidgets(3));
  });

  testWidgets('3. two foods on one record are one row; the third is a search; '
      'the old sentences and the row of others are not drawn', (tester) async {
    // EDITED (to what the golden holds today), for the reason of test 2.
    server.matches = _body(_bucatini, {
      'candidates': <Object>[],
      'candidates_name_ingredient': false,
    });
    await open(tester, _bucatini);
    expect(_said(tester), [
      [
        'bucatini, linguine',
        'Pasta, dry, enriched · SR Legacy · 100% · 371 kcal per 100 g',
      ],
    ]);
    expect(_button('Search for perciatelli'), findsOneWidget);
    expect(
      tester.getTopLeft(_button('Search for perciatelli')).dy,
      greaterThan(tester.getTopLeft(_rows).dy),
    );
    expect(find.text(_noneNames), findsNothing);
    expect(find.text(_noOthers), findsNothing);
    expect(_anyOthers, findsNothing);
    expect(_awake(tester), isFalse);
    await tapU30(tester, find.text('bucatini, linguine'));
    expect(_marked(tester), ['bucatini, linguine']);
    await tapU30(tester, _button(_save));
    expect(server.puts.single.body, {'raw': _bucatini, 'fdc_id': 169736});
  });

  group('4. no named food has a record:', () {
    testWidgets('two searches, and the list open as before', (tester) async {
      await open(tester, _chiles);
      expect(find.text(_offers), findsOneWidget);
      expect(_button('Search for red chiles'), findsOneWidget);
      expect(_button('Search for green chiles'), findsOneWidget);
      expect(_anyOthers, findsNothing);
      expect(_said(tester).map((row) => row.first), [
        for (final food in _row(_chiles)['candidates'] as List)
          (food as Map)['description'],
      ]);
      expect(_said(tester).first.last, 'current · 25% · 324 kcal per 100 g');
      expect(_marked(tester), ['Peppers, hot chile, sun-dried']);
      expect(find.text(_noneNames), findsNothing);
    });

    testWidgets('and the old sentences under their conditions', (tester) async {
      // EDITED: a line whose search found nothing, as the golden's bucatini
      // line, but with no pick.
      final none = _row(_bucatini);
      server.matches = _body(_chiles, {
        'match': none['match'],
        'candidates': none['candidates'],
        'candidates_name_ingredient': none['candidates_name_ingredient'],
      });
      await open(tester, _chiles);
      expect(_button('Search for red chiles'), findsOneWidget);
      expect(find.text(_noneNames), findsOneWidget);
      expect(find.text(_noOthers), findsOneWidget);
      expect(_anyOthers, findsNothing);
    });
  });

  testWidgets('5. a pick is marked, then saved: the food alone goes out, and '
      'the line that counts shows no picks', (tester) async {
    final almonds =
        ((_row(_peach)['choice'] as List).last as Map)['match']
            as Map<String, dynamic>;
    // EDITED: the PUT's answer, the line now standing on the pick. A row a
    // person decided has no `choice`.
    server.put = _body(_peach, {
      'match': {
        ..._row(_peach)['match'] as Map<String, dynamic>,
        'fdc_id': almonds['fdc_id'],
        'description': almonds['description'],
        'data_type': almonds['data_type'],
        'confidence': 1.0,
        'status': 'overridden',
      },
      'kcal_per_100g': almonds['kcal_per_100g'],
      'choice': null,
    });
    await open(tester, _peach);
    expect(_awake(tester), isFalse);
    await tapU30(tester, find.text('almonds'));
    expect(_marked(tester), ['almonds']);
    expect(_awake(tester), isTrue);
    expect(server.puts, isEmpty);

    server.matches = server.put;
    await tapU30(tester, _button(_save));
    expect(server.puts.single.body, {'raw': _peach, 'fdc_id': 170567});
    expect(find.byType(FixPanel), findsNothing);
    await openU30Editor(tester, _peach);
    expect(find.text(_offers), findsNothing);
    expect(_anyOthers, findsNothing);
    expect(_said(tester).first, [
      'Nuts, almonds',
      'current · 100% · 579 kcal per 100 g',
    ]);
    expect(_marked(tester), ['Nuts, almonds']);
    expect(_awake(tester), isFalse);
  });

  group('6. the food the app had found is itself a pick:', () {
    testWidgets('not marked before it is pressed; then Save sends it', (
      tester,
    ) async {
      await open(tester, _radishes);
      expect(_said(tester), [_pistachioRow, _almondRow]);
      // The list without that food: it stands above.
      final listed = (_row(_radishes)['candidates'] as List).cast<Map>();
      expect(listed.first['fdc_id'], 2515379);
      expect(_others(listed.length - 1), findsOneWidget);
      expect(_marked(tester), isEmpty);
      expect(_awake(tester), isFalse);
      await tapU30(tester, find.text(_pistachioRow.first));
      expect(_marked(tester), [_pistachioRow.first]);
      expect(_awake(tester), isTrue);
      await tapU30(tester, _button(_save));
      expect(server.puts.single.body, {'raw': _radishes, 'fdc_id': 2515379});
    });

    testWidgets('another pick is marked alone', (tester) async {
      await open(tester, _radishes);
      await tapU30(tester, find.text('almonds'));
      expect(_marked(tester), ['almonds']);
      await tapU30(tester, _button(_save));
      expect(server.puts.single.body, {'raw': _radishes, 'fdc_id': 170567});
    });

    for (final pressed in [true, false]) {
      testWidgets('typed grams go out ${pressed ? 'with it' : 'alone'}', (
        tester,
      ) async {
        await open(tester, _radishes);
        // EXAMPLE INPUT.
        await tester.enterText(_amount, '20');
        await tester.pumpAndSettle();
        expect(_marked(tester), isEmpty);
        if (pressed) {
          await tapU30(tester, find.text(_pistachioRow.first));
        }
        await tapU30(tester, _button(_save));
        expect(server.puts.single.body, {
          'raw': _radishes,
          if (pressed) 'fdc_id': 2515379,
          'grams': 20.0,
        });
      });
    }
  });

  group('7. the line skipped and included again under an open panel:', () {
    // EDITED: the same row skipped, which has no `choice`.
    final skipped = {
      ..._row(_radishes),
      'match': {
        ..._row(_radishes)['match'] as Map<String, dynamic>,
        'status': 'skipped',
      },
    }..remove('choice');

    testWidgets('a press on its own food is spent', (tester) async {
      final line = await openPane(tester, _row(_radishes));
      await tapU30(tester, find.text(_pistachioRow.first));
      expect(_awake(tester), isTrue);
      line.value = skipped;
      await tester.pumpAndSettle();
      expect(find.text(_offers), findsNothing);
      expect(_awake(tester), isFalse);
      line.value = _row(_radishes);
      await tester.pumpAndSettle();
      expect(_said(tester), [_pistachioRow, _almondRow]);
      expect(_marked(tester), isEmpty);
      expect(_awake(tester), isFalse);
    });

    testWidgets('an amount typed stays, with its unit', (tester) async {
      final line = await openPane(tester, _row(_radishes));
      await tapU30(tester, find.text('oz'));
      // EXAMPLE INPUT.
      await tester.enterText(_amount, '2');
      await tester.pumpAndSettle();
      line.value = skipped;
      await tester.pumpAndSettle();
      expect(_text(tester, _amount), '2');
      line.value = _row(_radishes);
      await tester.pumpAndSettle();
      expect(_text(tester, _amount), '2');
      expect(find.text('≈ 57 g'), findsOneWidget);
      expect(_awake(tester), isTrue);
    });
  });

  group('8. "Search for …":', () {
    // Rice crackers is the best stored answer to these words (cases.md).
    final rice = {
      'items': [
        {
          'fdc_id': 173161,
          'description': 'Rice crackers',
          'data_type': 'SR Legacy',
          'confidence': 0.475,
          'kcal_per_100g': 416.0,
        },
      ],
      'query': 'carnaroli rice',
      'cached': true,
      'cached_at': '2026-12-29T20:00:00Z',
    };

    testWidgets('asks for the words, and lists the answer under the box', (
      tester,
    ) async {
      server.search = rice;
      await open(tester, _risotto);
      final button = _button('Search for Carnaroli rice');
      expect(_said(tester), [_arborioRow]);
      expect(
        tester.getTopLeft(button).dy,
        lessThan(tester.getTopLeft(_rows).dy),
      );
      await tester.ensureVisible(button);
      await tester.pumpAndSettle();
      // Two presses, the second before the first is answered: one request.
      await tester.tap(button);
      await tester.tap(button);
      await tester.pumpAndSettle();
      expect(searches().single.uri.queryParameters, {'q': 'Carnaroli rice'});
      expect(_text(tester, _box), 'Carnaroli rice');
      expect(find.text('Results for "Carnaroli rice"'), findsOneWidget);
      expect(_said(tester), [
        _arborioRow,
        ['Rice crackers', 'current · 48% · 416 kcal per 100 g'],
      ]);
      expect(button, findsOneWidget);
      expect(server.puts, isEmpty);
      // The answered one can be asked again.
      await tapU30(tester, button);
      expect(searches(), hasLength(2));
    });

    testWidgets('on a phone, the list between: the box comes into view', (
      tester,
    ) async {
      server.search = rice;
      await open(tester, _chiles, view: const Size(375, 667));
      final button = _button('Search for red chiles');
      await tester.ensureVisible(button);
      await tester.pumpAndSettle();
      expect(_box.hitTestable(), findsNothing);
      await tester.tap(button);
      await tester.pumpAndSettle();
      expect(_box.hitTestable(), findsOneWidget);
      expect(_text(tester, _box), 'red chiles');
      expect(find.text('Results for "red chiles"').hitTestable(), findsOne);
    });
  });

  testWidgets('9. the panel on another line: the others are folded again', (
    tester,
  ) async {
    final line = await openPane(tester, _row(_peach));
    await tapU30(tester, _others(6));
    expect(_rows, findsNWidgets(9));
    line.value = _row(_risotto);
    await tester.pumpAndSettle();
    expect(_others(8), findsOneWidget);
    expect(_said(tester), [_arborioRow]);
  });

  group('10.', () {
    /// EDITED: the golden's date is a placeholder, read as none; a date draws
    /// "FDC asked for…" and its "Search live".
    Future<void> openDated(WidgetTester tester) async {
      server.matches = _body(_risotto, {
        'candidates_cached_at': '2026-12-28T20:00:00Z',
      });
      await open(tester, _risotto);
    }

    testWidgets('by keys: the foods in order, the others, the box', (
      tester,
    ) async {
      /// What the control with the cursor reads; a text box's is "box".
      String at() {
        final focused = FocusManager.instance.primaryFocus!.context! as Element;
        if (focused.findAncestorWidgetOfExactType<EditableText>() != null) {
          return 'box';
        }
        String? first;
        void visit(Element e) {
          if (e.widget case Text(:final data?)) {
            first ??= data;
          }
          e.visitChildren(visit);
        }

        visit(focused);
        return first ?? '';
      }

      Future<String> key(LogicalKeyboardKey key) async {
        await tester.sendKeyEvent(key);
        await tester.pumpAndSettle();
        return at();
      }

      const tab = LogicalKeyboardKey.tab;
      await openDated(tester);
      const search = 'Search for Carnaroli rice';
      for (var i = 0; i < 40 && await key(tab) != search; i++) {}
      expect(at(), search);
      const fold = 'Other foods found (8)';
      expect(
        [for (var i = 0; i < 6; i++) await key(tab)],
        [
          'Arborio rice',
          fold,
          'Search live',
          'box',
          'Search',
          'Not in USDA? Type it from the package…',
        ],
      );
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      for (var i = 0; i < 4; i++) {
        await key(tab);
      }
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      expect(at(), fold);
      // Open, its foods come next; the cursor stays on it.
      expect(await key(LogicalKeyboardKey.enter), fold);
      expect(
        [for (var i = 0; i < 9; i++) await key(tab)],
        [
          for (final food in _row(_risotto)['candidates'] as List)
            (food as Map)['description'],
          'Search live',
        ],
      );
    });

    testWidgets('a screen reader finds the group by its name, once, and '
        'whether the others are open', (tester) async {
      final handle = tester.ensureSemantics();
      await openDated(tester);
      final group = find.semantics.byLabel(_offers);
      expect(group, findsOne);
      final read = <(String, bool)>[];
      bool visit(SemanticsNode node) {
        if (node.label.isNotEmpty) {
          read.add((node.label, node.flagsCollection.isButton));
        }
        node.visitChildren(visit);
        return true;
      }

      group.evaluate().single.visitChildren(visit);
      expect(read, [
        ('Search for Carnaroli rice', true),
        (_arborioRow.join('\n'), true),
      ]);
      Tristate expanded() =>
          tester.getSemantics(_others(8)).flagsCollection.isExpanded;
      Finder chevron(IconData icon) => find.descendant(
        of: find.ancestor(of: _others(8), matching: find.byType(Row)).first,
        matching: find.byIcon(icon),
      );
      expect(expanded(), Tristate.isFalse);
      expect(chevron(FLucideIcons.chevronRight), findsOneWidget);
      await tapU30(tester, _others(8));
      expect(expanded(), Tristate.isTrue);
      expect(chevron(FLucideIcons.chevronDown), findsOneWidget);
      // The rows that are no fold say nothing of the kind.
      expect(
        tester
            .getSemantics(find.text('Not in USDA? Type it from the package…'))
            .flagsCollection
            .isExpanded,
        Tristate.none,
      );
      handle.dispose();
    });
  });

  group('11. drawn whole with the real fonts:', () {
    /// Runs [body] with the overflows of rows older than the picks let pass
    /// (the dialog's buttons, the amount row at a large text). A search button's
    /// overflow is let pass too: Flutter's report names the Row's file, not the
    /// button's words. That a button is drawn whole is [expectWhole]'s to say.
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

    // The longest name cases.md cuts from a line for a search (Crunchy
    // Oven-Fried Fish 11). [lines]: how many it is drawn on.
    const longest = 'Search for haddock whitefish fillets';
    for (final (width, scale, lines) in [
      (375.0, 1.0, 1),
      (375.0, 1.5, 2),
      (375.0, 2.0, 2),
      (1280.0, 1.0, 1),
      (1280.0, 1.5, 1),
      (1280.0, 2.0, 1),
    ]) {
      testWidgets('${width.toInt()} px, text × $scale', (tester) async {
        // EDITED: Peach Crisp's three picks, and the three searches of
        // Crunchy Oven-Fried Fish 11 in the same group.
        server.matches = _body(_peach, {
          'choice': [
            ..._row(_peach)['choice'] as List,
            for (final fish in ['cod', 'haddock', 'thick'])
              {'words': '$fish whitefish fillets', 'match': null},
          ],
        });
        await letting(() async {
          await open(tester, _peach, view: Size(width, 3000), scale: scale);
          await expectWhole(tester, find.text(_held).first);
          await expectWhole(tester, find.text(_offers));
          final panel = tester.getRect(find.byType(FixPanel));
          for (final texts in [_pecanRow, _walnutRow, _almondRow]) {
            for (final text in texts) {
              await expectWhole(tester, find.text(text));
            }
          }
          for (final fish in ['cod', 'haddock', 'thick']) {
            final text = 'Search for $fish whitefish fillets';
            final drawn = await expectWhole(tester, find.text(text));
            if (text == longest) {
              expect(drawn, lines);
            }
            final button = tester.getRect(_button(text));
            expect(button.left, closeTo(panel.left + 13, 1));
            expect(button.right, lessThanOrEqualTo(panel.right - 12));
          }
          await expectWhole(tester, _others(6));
          await tapU30(tester, _others(6));
          expect(_rows, findsNWidgets(9));
          for (var i = 0; i < 9; i++) {
            for (final text in _said(tester)[i]) {
              await expectWhole(
                tester,
                find.descendant(of: _rows.at(i), matching: find.text(text)),
              );
            }
          }
        });
      });
    }
  });

  group('12. the date of the line’s own answer:', () {
    const own = '2026-12-28T20:00:00Z';
    const other = '2026-12-30T20:00:00Z';
    const query = 'carnaroli or arborio rice';

    /// The dates beside "FDC asked for…", in the order drawn.
    List<DateTime> dates(WidgetTester tester) => [
      for (final line in tester.widgetList<CacheLine>(find.byType(CacheLine)))
        line.cachedAt,
    ];

    // EDITED: a date (see test 10), and the answer to the line's own words.
    final risotto = {..._row(_risotto), 'candidates_cached_at': own};
    setUp(() {
      expect(risotto['candidates_query'], query);
      server.search = {
        'items': risotto['candidates'],
        'query': query,
        'cached': true,
        'cached_at': other,
      };
    });

    testWidgets('those words typed into the box leave it, and draw their own', (
      tester,
    ) async {
      await openPane(tester, risotto);
      expect(dates(tester), [DateTime.parse(own)]);
      await tester.enterText(_box, query);
      await tapU30(tester, _button('Search'));
      expect(searches().single.uri.queryParameters, {'q': query});
      expect(dates(tester), [DateTime.parse(own), DateTime.parse(other)]);
    });

    testWidgets('"Search live" renews it, on its own line alone', (
      tester,
    ) async {
      final line = await openPane(tester, risotto);
      await tapU30(tester, _button('Search live'));
      expect(searches().single.uri.queryParameters, {
        'recipe': 'slug',
        'position': '${risotto['position']}',
        'fresh': 'true',
      });
      expect(dates(tester), [DateTime.parse(other)]);
      // EDITED: the next line, with the same date.
      line.value = {..._row(_peach), 'candidates_cached_at': own};
      await tester.pumpAndSettle();
      expect(dates(tester).first, DateTime.parse(own));
    });
  });
}
