// "How much of this line is eaten?" in the fix panel: the six choices, what a
// press fills, says and sends, where the row stands and where it does not, in
// the review sheet and the admin queue, through the real cubit and repository.
//
// The lines and the server's bodies are real: the committed contract goldens
// (the rules sample; Shrimp Salad, 0286; Best Chicken Stew, 0096; the Satay
// Glaze of Grilled Glazed Pork Tenderloin Roast, 0601). Every press and typed
// amount is EXAMPLE INPUT, as a person makes it. SYNTHESIZED, each marked
// where it stands: a refused save, a lost answer, rows changed while the panel
// is open, the counts of an offer.

import 'dart:typed_data' show Uint32List;
import 'dart:ui' show Tristate;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show OffsetLayer;
import 'package:flutter/semantics.dart' show SemanticsNode;
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forui/forui.dart';
import 'package:salt_app/core/api/auth_repository.dart';
import 'package:salt_app/core/api/recipe_repository.dart';
import 'package:salt_app/core/theme/salt_theme.dart';
import 'package:salt_app/features/admin/nutrition_review_cubit.dart';
import 'package:salt_app/features/admin/nutrition_review_queue.dart';
import 'package:salt_app/features/admin/recipe_review_page.dart';
import 'package:salt_app/features/auth/auth_cubit.dart';
import 'package:salt_app/features/nutrition/apply_to_all_strip.dart';
import 'package:salt_app/features/nutrition/match_fix_panel.dart';
import 'package:salt_app/features/nutrition/nutrition_cubit.dart';
import 'package:salt_app/features/nutrition/review_sheet.dart';
import 'package:salt_app/features/nutrition/typed_food_form.dart';

import 'nutrition_u30_test.dart' show openU30Editor, tapU30, u30Row;
import 'support/contract_goldens.dart';
import 'support/drawn_whole.dart';
import 'support/typed_food_server.dart';

const _question = 'How much of this line is eaten?';
const _choices = ['All', '⅞', '¾', '½', '¼', '⅛'];
const _save = 'Save match & amount';
const _edible = 'Enter edible grams';
const _recalculated =
    'Leave this as-is and the amount is recalculated for the food you picked.';

// Lines of the rules sample, and Shrimp Salad's sugar, held as poured away.
const _butter = '4 sticks unsalted butter, cut into chunks and softened';
const _napa =
    '1 pound napa cabbage (1 small head), cored and cut into ½-inch strips';
const _sugar = '1 tablespoon sugar';

/// The sentence beside the choices.
final _ofThisLine = find.textContaining(' g of this line’s ');

Finder _choice(String text) => find.descendant(
  of: find.ancestor(of: find.text('⅞'), matching: find.byType(UnitToggle)),
  matching: find.text(text),
);

FTappable _tappable(WidgetTester tester, String text) =>
    tester.widget<FTappable>(
      find
          .ancestor(
            of: _choice(text),
            matching: find.byWidgetPredicate((w) => w is FTappable),
          )
          .first,
    );

/// The choices shown as chosen.
List<String> _chosen(WidgetTester tester) => [
  for (final text in _choices)
    if (_tappable(tester, text).selected) text,
];

Finder get _amount => find
    .descendant(of: find.byType(FixPanel), matching: find.byType(EditableText))
    .last;

String _box(WidgetTester tester) =>
    tester.widget<EditableText>(_amount).controller.text;

bool _awake(WidgetTester tester) =>
    tester.widget<FButton>(find.widgetWithText(FButton, _save)).onPress != null;

Future<void> _press(WidgetTester tester, String text) =>
    tapU30(tester, _choice(text));

Future<void> _pickFood(WidgetTester tester, String food) => tapU30(
  tester,
  // A line's own food may stand among the others too: the first is its own.
  find
      .descendant(of: find.byType(CandidateRow), matching: find.text(food))
      .first,
);

/// [matches] with the match of line [position] changed.
Map<String, dynamic> _edited(
  Map<String, dynamic> matches,
  int position,
  Map<String, dynamic> match,
) => {
  ...matches,
  'items': [
    for (final item in (matches['items'] as List).cast<Map<String, dynamic>>())
      if (item['position'] == position)
        {
          ...item,
          'match': {...item['match'] as Map<String, dynamic>, ...match},
        }
      else
        item,
  ],
};

Widget _app(Widget home, {double scale = 1}) => MaterialApp(
  theme: buildMaterialTheme(buildForuiTheme()),
  builder: (context, child) => MediaQuery(
    data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)),
    child: FTheme(data: buildForuiTheme(), child: child!),
  ),
  home: home,
);

void main() {
  late TypedFoodServer server;
  late NutritionCubit cubit;

  setUp(() {
    server = TypedFoodServer()..matches = golden('nutrition_matches_rules');
    cubit = NutritionCubit(server.repository, 'slug');
  });
  tearDown(() => cubit.close());

  /// The review sheet over [server]'s rows.
  Future<void> openSheet(
    WidgetTester tester, {
    Size view = const Size(900, 1600),
    double scale = 1,
  }) async {
    tester.view
      ..physicalSize = view
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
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
                  onPress: () => showReviewSheet(context, isAdmin: true),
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

  /// The sheet with the panel of the line [raw] open; [by]: the button of its
  /// row that opens it, where that is not a counted line's "Adjust…".
  Future<void> open(WidgetTester tester, String raw, {String? by}) async {
    await openSheet(tester);
    if (by != null) {
      if (find.text(raw).evaluate().isEmpty) {
        await tapU30(tester, find.text('Counted — looks good'));
      }
      await tapU30(
        tester,
        find.descendant(of: u30Row(raw), matching: find.text(by)),
      );
    } else {
      await openU30Editor(tester, raw);
    }
    expect(find.byType(FixPanel), findsOneWidget);
  }

  Map<String, dynamic>? sent() => server.puts.single.body;

  group('a line that counts whole', () {
    testWidgets('opens on "All" with Save asleep; a part fills the box, says '
        'both weights and is sent alone', (tester) async {
      // SYNTHESIZED: the line's row as the server answers ¾ of it.
      server.put = _edited(server.matches, 12, {
        'grams': 339.0,
        'gram_source': 'override',
        'gram_basis':
            '4 stick · USDA portion · about ¾ eaten — only that part counted',
        'eaten_part': 0.75,
        'status': 'confirmed',
      });
      await open(tester, _butter);
      expect(find.text(_question), findsOneWidget);
      expect(_chosen(tester), ['All']);
      expect(_box(tester), '452');
      expect(_ofThisLine, findsNothing);
      expect(_awake(tester), isFalse);

      await _press(tester, '¾');
      expect(_chosen(tester), ['¾']);
      expect(_box(tester), '339');
      expect(find.text('339 g of this line’s 452 g'), findsOneWidget);
      expect(_awake(tester), isTrue);
      expect(server.puts, isEmpty);

      // The choice it opened on puts the box back.
      await _press(tester, 'All');
      expect(_chosen(tester), ['All']);
      expect(_box(tester), '452');
      expect(_ofThisLine, findsNothing);
      expect(_awake(tester), isFalse);

      await _press(tester, '¾');
      await tapU30(tester, find.text(_save));
      expect(sent(), {'raw': _butter, 'eaten_part': 0.75});

      // Saved: the row says it, and the panel opens on it.
      const basis =
          '4 stick · USDA portion · about ¾ eaten — only that part counted';
      expect(find.text('amount: $basis'), findsOneWidget);
      expect(find.byType(FixPanel), findsNothing);
      server.matches = server.put;
      await openU30Editor(tester, _butter);
      expect(_chosen(tester), ['¾']);
      expect(_box(tester), '339');
      expect(find.text('339 g of this line’s 452 g'), findsOneWidget);
      expect(find.text('currently: $basis'), findsOneWidget);
      expect(_awake(tester), isFalse);
      await _press(tester, 'All');
      expect(_box(tester), '452');
      expect(_ofThisLine, findsNothing);
      server.requests.clear();
      server.put = golden('nutrition_matches_rules');
      await tapU30(tester, find.text(_save));
      expect(sent(), {'raw': _butter, 'eaten_part': 1});
    });

    testWidgets('an amount typed after a press is typed grams', (tester) async {
      await open(tester, _butter);
      await _press(tester, '¾');
      await tester.enterText(_amount, '100');
      await tester.pumpAndSettle();
      expect(_chosen(tester), isEmpty);
      expect(_ofThisLine, findsNothing);
      // A press again, and typing again: the last one is what is saved.
      await _press(tester, '½');
      expect(_box(tester), '226');
      expect(_chosen(tester), ['½']);
      await tester.enterText(_amount, '100');
      await tester.pumpAndSettle();
      await tapU30(tester, find.text(_save));
      expect(sent(), {'raw': _butter, 'grams': 100.0});
    });

    testWidgets('"All" after typing puts the box back', (tester) async {
      await open(tester, _butter);
      await tester.enterText(_amount, '100');
      await tester.pumpAndSettle();
      expect(_chosen(tester), isEmpty);
      await _press(tester, 'All');
      expect(_box(tester), '452');
      expect(_awake(tester), isFalse);
    });

    testWidgets('another unit keeps the press, and the part is sent', (
      tester,
    ) async {
      await open(tester, _butter);
      await _press(tester, '½');
      await tapU30(tester, find.text('lb'));
      expect(_box(tester), '0.5');
      expect(_chosen(tester), ['½']);
      expect(find.text('226 g of this line’s 452 g'), findsOneWidget);
      // A part is always said in grams.
      await _press(tester, '¼');
      expect(_box(tester), '113');
      expect(
        tester
            .widgetList<UnitToggle>(find.byType(UnitToggle))
            .singleWhere((t) => t.units.contains('lb'))
            .unit,
        'g',
      );
      await tapU30(tester, find.text(_save));
      expect(sent(), {'raw': _butter, 'eaten_part': 0.25});
    });

    testWidgets('another food picked drops the press, and is sent alone; back '
        'on its own food the row is there on "All"', (tester) async {
      await open(tester, _butter);
      await _press(tester, '¾');
      await _pickFood(tester, 'Peanut butter, smooth style, without salt');
      expect(find.text(_question), findsNothing);
      expect(find.text(_recalculated), findsOneWidget);
      expect(_box(tester), '452');
      await _pickFood(tester, 'Butter, without salt');
      expect(_chosen(tester), ['All']);
      expect(_box(tester), '452');
      expect(_awake(tester), isFalse);
      // The line's own food picked again is no other food: the press stays.
      await _press(tester, '¾');
      await _pickFood(tester, 'Butter, without salt');
      expect(_chosen(tester), ['¾']);
      await _pickFood(tester, 'Peanut butter, smooth style, without salt');
      await tapU30(tester, find.text(_save));
      expect(sent(), {'raw': _butter, 'fdc_id': 172470});
    });

    testWidgets(
      'the package form opened drops the press; the row is not beside '
      'it',
      (tester) async {
        await open(tester, _butter);
        await _press(tester, '¾');
        await tapU30(
          tester,
          find.text('Not in USDA? Type it from the package…'),
        );
        expect(find.byType(TypedFoodForm), findsOneWidget);
        expect(find.text(_question), findsNothing);
        await tapU30(
          tester,
          find.descendant(
            of: find.byType(TypedFoodForm),
            matching: find.text('Cancel'),
          ),
        );
        expect(_chosen(tester), ['All']);
        expect(_box(tester), '452');
        expect(_awake(tester), isFalse);
      },
    );

    testWidgets('a save that is refused keeps the press, on a food with no '
        'USDA portions too', (tester) async {
      const cabbage =
          '12 ounces napa cabbage (½ medium head), cored and minced';
      // SYNTHESIZED: the server refuses the write.
      server
        ..putStatus = 422
        ..put = {
          'error': {
            'code': 'validation',
            'message': 'refused',
            'requestId': 'r',
          },
        };
      await open(tester, cabbage);
      expect(_box(tester), '316');
      await _press(tester, '½');
      await tapU30(tester, find.text(_save));
      expect(find.text('refused'), findsOneWidget);
      expect(_chosen(tester), ['½']);
      expect(_box(tester), '158');
      expect(find.text('158 g of this line’s 316 g'), findsOneWidget);
      expect(_awake(tester), isTrue);
    });

    testWidgets(
      'its row says "0.0 g" of a spice, and the part is what is sent',
      (tester) async {
        const cayenne = 'Pinch cayenne pepper';
        await open(tester, cayenne);
        expect(_chosen(tester), ['All']);
        await _press(tester, '⅛');
        expect(find.text('0.0 g of this line’s 0.1 g'), findsOneWidget);
        expect(_chosen(tester), ['⅛']);
        await tapU30(tester, find.text(_save));
        expect(sent(), {'raw': cayenne, 'eaten_part': 0.125});
      },
    );
  });

  group('the open panel starts over when its line changes under it', () {
    for (final (name, change) in [
      // SYNTHESIZED: a part saved elsewhere, the grams the same number.
      ('in its part', {'eaten_part': 0.875}),
      // SYNTHESIZED: the whole line weighed anew.
      ('in its whole', {'whole_grams': 600.0}),
    ]) {
      testWidgets(name, (tester) async {
        await open(tester, _butter);
        final panel = tester.state(find.byType(FixPanel));
        await _press(tester, '¼');
        expect(_box(tester), '113');
        server.matches = _edited(server.matches, 12, change);
        await tester.runAsync(cubit.reread);
        await tester.pumpAndSettle();
        expect(tester.state(find.byType(FixPanel)), same(panel));
        // Neither part of the whole is the 452 g it counts.
        expect(_chosen(tester), isEmpty);
        expect(_ofThisLine, findsNothing);
        expect(_box(tester), '452');
        expect(_awake(tester), isFalse);
      });
    }
  });

  testWidgets('an amount typed and not saved stays when only the whole of its '
      'line is weighed anew: another line’s save', (tester) async {
    await open(tester, _butter);
    await tester.enterText(_amount, '100');
    await tester.pumpAndSettle();
    // SYNTHESIZED: the whole line weighed anew.
    server.matches = _edited(server.matches, 12, {'whole_grams': 600.0});
    await tester.runAsync(cubit.reread);
    await tester.pumpAndSettle();
    expect(_box(tester), '100');
    expect(_awake(tester), isTrue);
    await tapU30(tester, find.text(_save));
    expect(sent(), {'raw': _butter, 'grams': 100.0});
  });

  group('a line held as poured away', () {
    setUp(() => server.matches = golden('nutrition_matches_held_liquid'));

    testWidgets('opens on no choice, its box empty; ½ is saved, and opened '
        'again it is there', (tester) async {
      server.put = golden('nutrition_eaten_part');
      await open(tester, _sugar, by: _edible);
      expect(find.text(_question), findsOneWidget);
      expect(_chosen(tester), isEmpty);
      expect(_box(tester), isEmpty);
      expect(_awake(tester), isFalse);
      await _press(tester, '½');
      expect(_box(tester), '6.2');
      expect(find.text('6.2 g of this line’s 12 g'), findsOneWidget);
      await tapU30(tester, find.text(_save));
      expect(sent(), {'raw': _sugar, 'eaten_part': 0.5});

      expect(find.byType(FixPanel), findsNothing);
      await openU30Editor(tester, _sugar);
      expect(_chosen(tester), ['½']);
      expect(_box(tester), '6.2');
      expect(find.text('6.2 g of this line’s 12 g'), findsOneWidget);
      expect(_awake(tester), isFalse);
    });

    testWidgets('"All" counts the whole line', (tester) async {
      await open(tester, _sugar, by: _edible);
      await _press(tester, 'All');
      expect(_chosen(tester), ['All']);
      expect(_box(tester), '12');
      expect(_ofThisLine, findsNothing);
      await tapU30(tester, find.text(_save));
      expect(sent(), {'raw': _sugar, 'eaten_part': 1});
    });
  });

  testWidgets('typed grams stand on no choice; "All" is sent as 1', (
    tester,
  ) async {
    await open(tester, _napa);
    expect(_box(tester), '400');
    expect(_chosen(tester), isEmpty);
    expect(_ofThisLine, findsNothing);
    expect(_awake(tester), isFalse);
    await _press(tester, 'All');
    expect(_box(tester), '422');
    expect(_awake(tester), isTrue);
    await tapU30(tester, find.text(_save));
    expect(sent(), {'raw': _napa, 'eaten_part': 1});
  });

  testWidgets('typed grams that are the half or the whole of the line light no '
      'choice; "All" gives the line back to the app', (tester) async {
    for (final (grams, box) in [(226.0, '226'), (452.0, '452')]) {
      // EXAMPLE INPUT: the grams a person typed.
      server.matches = _edited(golden('nutrition_matches_rules'), 12, {
        'grams': grams,
        'gram_source': 'override',
        'gram_basis': 'entered by hand',
        'status': 'overridden',
      });
      await tester.runAsync(cubit.reread);
      await open(tester, _butter);
      expect(_box(tester), box);
      expect(_chosen(tester), isEmpty);
      expect(_ofThisLine, findsNothing);
      expect(_awake(tester), isFalse);
    }
    await _press(tester, 'All');
    expect(_chosen(tester), ['All']);
    expect(_awake(tester), isTrue);
    server.put = golden('nutrition_matches_rules');
    await tapU30(tester, find.text(_save));
    expect(sent(), {'raw': _butter, 'eaten_part': 1});
    expect(find.text('amount: 4 stick · USDA portion'), findsOneWidget);
  });

  testWidgets('a saved part whose line a step edit weighs anew reads as typed '
      'grams; the same choice takes it of the new whole', (tester) async {
    // SYNTHESIZED: ¼ of the butter's 452 g, and the whole line 226 g since.
    // The server then sends no part.
    server.matches = _edited(server.matches, 12, {
      'grams': 113.0,
      'whole_grams': 226.0,
      'gram_source': 'override',
      'gram_basis': 'entered by hand',
      'status': 'confirmed',
    });
    await open(tester, _butter);
    expect(find.text('currently: entered by hand'), findsOneWidget);
    expect(_box(tester), '113');
    expect(_chosen(tester), isEmpty);
    expect(_awake(tester), isFalse);
    await _press(tester, '¼');
    expect(_box(tester), '57');
    expect(find.text('57 g of this line’s 226 g'), findsOneWidget);
    await tapU30(tester, find.text(_save));
    expect(sent(), {'raw': _butter, 'eaten_part': 0.25});
  });

  for (final (name, whole) in [
    ('moved', 600.0),
    // The whole is now what the part of the old one was.
    ('come to the saved grams', 6.201474094628637),
  ]) {
    testWidgets('a saved part whose whole line has $name shows no choice and '
        'no sentence', (tester) async {
      // SYNTHESIZED: the one number.
      server.matches = _edited(golden('nutrition_eaten_part'), 5, {
        'whole_grams': whole,
      });
      await open(tester, _sugar);
      expect(find.text(_question), findsOneWidget);
      expect(_chosen(tester), isEmpty);
      expect(_ofThisLine, findsNothing);
      expect(_box(tester), '6.2');
      expect(_awake(tester), isFalse);
      // "All" ends the part.
      await _press(tester, 'All');
      await tapU30(tester, find.text(_save));
      expect(sent(), {'raw': _sugar, 'eaten_part': 1});
    });
  }

  group('no row', () {
    for (final (name, body, raw, by) in [
      (
        'in the shell',
        'nutrition_matches_rules',
        '1 pound oysters, scrubbed',
        _edible,
      ),
      (
        'on a kept part of a salt',
        'nutrition_matches_rules',
        '1 tablespoon plus 1 teaspoon table salt',
        null,
      ),
      (
        'on two foods, pancetta',
        'nutrition_matches_rules',
        '2 ounces pancetta, cut into ½-inch pieces',
        'Change',
      ),
      (
        'on two foods, eggs',
        'nutrition_matches_rules',
        '1 large egg, separated, plus 2 large yolks',
        'Change',
      ),
      (
        'where the fat is what is kept',
        'nutrition_matches_fat_kept',
        '1 pound chicken wings, halved at joint',
        _edible,
      ),
      (
        'where the app knows the eaten part',
        'nutrition_matches_held_liquid',
        '¼ cup plus 1 tablespoon juice from 2 to 3 lemons, spent halves reserved',
        _edible,
      ),
      (
        'where the line waits for its amount',
        'nutrition_matches',
        'Confectioners’ sugar, for dusting',
        null,
      ),
    ]) {
      testWidgets(name, (tester) async {
        server.matches = golden(body);
        await open(tester, raw, by: by);
        expect(find.text(_question), findsNothing);
        expect(find.text('⅞'), findsNothing);
      });
    }

    testWidgets('beside the package form a line on a typed food opens with; '
        'closed, the row is there', (tester) async {
      server.matches = golden('nutrition_matches_typed_food');
      await open(tester, '1 tablespoon red curry paste');
      expect(find.byType(TypedFoodForm), findsOneWidget);
      expect(find.text(_question), findsNothing);
      await tapU30(
        tester,
        find.text('Not in USDA? Type the figures its package prints'),
      );
      expect(_chosen(tester), ['All']);
      await _press(tester, '½');
      expect(find.text('7.5 g of this line’s 15 g'), findsOneWidget);
    });
  });

  /// What the control with the cursor reads; a text box's is "box".
  String at() {
    final focused = FocusManager.instance.primaryFocus!.context! as Element;
    if (focused.findAncestorWidgetOfExactType<EditableText>() != null) {
      return 'box';
    }
    final texts = <String>[];
    void visit(Element e) {
      if (e.widget case Text(:final data?)) {
        texts.add(data);
      }
      e.visitChildren(visit);
    }

    visit(focused);
    return texts.join(' ');
  }

  Future<String> key(WidgetTester tester, LogicalKeyboardKey key) async {
    await tester.sendKeyEvent(key);
    await tester.pumpAndSettle();
    return at();
  }

  testWidgets('by keys: a stop for each choice, between the units and Save; '
      'Enter and Space choose, and never save or take it back', (tester) async {
    await open(tester, _butter);
    await tapU30(tester, _amount);
    const tab = LogicalKeyboardKey.tab;
    final stops = [for (var i = 0; i < 6; i++) await key(tester, tab)];
    expect(stops, ['g', 'oz', 'lb', 'All', '⅞', '¾']);
    for (final press in [
      LogicalKeyboardKey.enter,
      LogicalKeyboardKey.enter,
      LogicalKeyboardKey.space,
    ]) {
      // The cursor stays on the choice.
      expect(await key(tester, press), '¾');
      expect(_chosen(tester), ['¾']);
      expect(_box(tester), '339');
    }
    expect(server.puts, isEmpty);
    expect(
      [for (var i = 0; i < 5; i++) await key(tester, tab)],
      ['½', '¼', '⅛', _save, 'Cancel'],
    );
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    expect(await key(tester, tab), _save);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await key(tester, LogicalKeyboardKey.enter);
    expect(sent(), {'raw': _butter, 'eaten_part': 0.75});
  });

  testWidgets('a screen reader finds one group named by the question, six '
      'buttons in it, and which one is chosen', (tester) async {
    final handle = tester.ensureSemantics();
    await open(tester, _butter);
    await _press(tester, '¾');
    // The question is the group's name, and no text beside it.
    final group = find.semantics.byLabel(_question);
    expect(group, findsOne);
    final read = <(String, Tristate, bool)>[];
    bool visit(SemanticsNode node) {
      final flags = node.flagsCollection;
      if (node.label.isNotEmpty) {
        read.add((node.label, flags.isSelected, flags.isButton));
      }
      node.visitChildren(visit);
      return true;
    }

    group.evaluate().single.visitChildren(visit);
    expect(read, [
      for (final text in _choices)
        (text, text == '¾' ? Tristate.isTrue : Tristate.isFalse, true),
      ('339 g of this line’s 452 g', Tristate.none, false),
    ]);
    // The unit beside the box says it too.
    for (final (unit, chosen) in [('g', true), ('oz', false)]) {
      expect(
        tester.getSemantics(find.text(unit)).flagsCollection.isSelected,
        chosen ? Tristate.isTrue : Tristate.isFalse,
      );
    }
    handle.dispose();
  });

  group('the grams of the panel are the lit choice’s', () {
    /// The box after each of [units] in turn.
    Future<List<String>> through(
      WidgetTester tester,
      List<String> units,
    ) async {
      final boxes = <String>[];
      for (final unit in units) {
        await tapU30(tester, find.text(unit));
        boxes.add(_box(tester));
      }
      return boxes;
    }

    testWidgets('a pressed part, through lb and oz and back', (tester) async {
      const cabbage =
          '12 ounces napa cabbage (½ medium head), cored and minced';
      await open(tester, cabbage);
      // Nothing pressed: "All" is lit, and the whole line's 316 g stay.
      expect(await through(tester, ['lb', 'g']), ['0.7', '316']);
      expect(_awake(tester), isFalse);
      await _press(tester, '½');
      expect(_box(tester), '158');
      expect(await through(tester, ['lb']), ['0.3']);
      expect(find.text('≈ 158 g'), findsOneWidget);
      expect(await through(tester, ['oz', 'lb', 'g']), ['5.6', '0.3', '158']);
      expect(find.text('158 g of this line’s 316 g'), findsOneWidget);
      expect(_chosen(tester), ['½']);
      await tapU30(tester, find.text(_save));
      expect(sent(), {'raw': cabbage, 'eaten_part': 0.5});
    });

    testWidgets('a stored part too; an amount typed is the box’s own', (
      tester,
    ) async {
      server.matches = golden('nutrition_eaten_part');
      await open(tester, _sugar);
      expect(_chosen(tester), ['½']);
      expect(await through(tester, ['lb']), ['0.0']);
      expect(find.text('≈ 6 g'), findsOneWidget);
      expect(await through(tester, ['g']), ['6.2']);
      expect(_chosen(tester), ['½']);
      expect(_awake(tester), isFalse);
      await tester.enterText(_amount, '100');
      await tester.pumpAndSettle();
      expect(await through(tester, ['lb']), ['0.2']);
      expect(find.text('≈ 100 g'), findsOneWidget);
      await tapU30(tester, find.text(_save));
      expect(sent(), {'raw': _sugar, 'grams': 100.0});
    });

    testWidgets('the whole line’s again after another unit, another food and '
        'its own', (tester) async {
      const cabbage =
          '12 ounces napa cabbage (½ medium head), cored and minced';
      await open(tester, cabbage);
      final [own, other, ...] = [
        for (final row in tester.widgetList<CandidateRow>(
          find.byType(CandidateRow),
        ))
          row.candidate.description,
      ];
      await _press(tester, '½');
      expect(await through(tester, ['oz']), ['5.6']);
      await _pickFood(tester, other);
      expect(await through(tester, ['g']), ['316']);
      await _pickFood(tester, own);
      expect(_box(tester), '316');
      expect(_chosen(tester), ['All']);
      expect(_awake(tester), isFalse);
    });
  });

  testWidgets('a stored "All" is lit, with nothing to save', (tester) async {
    // SYNTHESIZED: the poured-away sugar as the server keeps "All" of it.
    server.matches = _edited(golden('nutrition_eaten_part'), 5, {
      'grams': 12.402948189257273,
      'eaten_part': 1,
    });
    await open(tester, _sugar);
    expect(_chosen(tester), ['All']);
    expect(_box(tester), '12');
    expect(_ofThisLine, findsNothing);
    expect(_awake(tester), isFalse);
    await _press(tester, '½');
    expect(_awake(tester), isTrue);
    await _press(tester, 'All');
    expect(_chosen(tester), ['All']);
    expect(_awake(tester), isFalse);
  });

  testWidgets('after a save whose answer was lost "All" is sent; once the rows '
      'are read again it is nothing to save', (tester) async {
    await open(tester, _butter);
    server.putDrops = true;
    await _press(tester, '½');
    await tapU30(tester, find.text(_save));
    expect(cubit.state.error, isNotNull);
    server
      ..putDrops = false
      ..requests.clear();
    // The panel still stands on the old rows, where the line counts whole.
    await _press(tester, 'All');
    expect(_chosen(tester), ['All']);
    expect(_box(tester), '452');
    expect(_awake(tester), isTrue);
    server.put = server.matches;
    await tapU30(tester, find.text(_save));
    expect(sent(), {'raw': _butter, 'eaten_part': 1});

    await openU30Editor(tester, _butter);
    await _press(tester, '½');
    await _press(tester, 'All');
    expect(_awake(tester), isFalse);
  });

  group('an "Apply to the others" offer that waits', () {
    const peanut = 'Peanut butter, smooth style, without salt';

    /// SYNTHESIZED: the butter on the food picked for it, with the number of
    /// recipes and lines that wait for the same.
    Map<String, dynamic> picked({int others = 5, int lines = 7}) {
      final rows = _edited(golden('nutrition_matches_rules'), 12, {
        'fdc_id': 172470,
        'description': peanut,
        'grams': 40.0,
        'gram_source': 'override',
        'status': 'overridden',
      });
      return {
        ...rows,
        'items': [
          for (final item
              in (rows['items'] as List).cast<Map<String, dynamic>>())
            item['position'] == 12
                ? {...item, 'others': others, 'others_lines': lines}
                : item,
        ],
      };
    }

    /// The food picked with 40 g and saved: its offer stands.
    Future<void> pick(WidgetTester tester) async {
      server.put = picked();
      await open(tester, _butter);
      await _pickFood(tester, peanut);
      await tester.enterText(_amount, '40');
      await tester.pumpAndSettle();
      await tapU30(tester, find.text(_save));
      expect(sent(), {'raw': _butter, 'fdc_id': 172470, 'grams': 40.0});
      expect(cubit.state.offer!.grams, 40);
      expect(find.byType(ApplyToAllStrip), findsOneWidget);
    }

    testWidgets('stays up when a part of its line is saved, with the fresh '
        'count, and is sent without the typed grams', (tester) async {
      await pick(tester);
      await openU30Editor(tester, _butter);
      await _press(tester, '½');
      // SYNTHESIZED: ½ of the line, and one line fewer that waits.
      server
        ..requests.clear()
        ..put = _edited(picked(lines: 6), 12, {
          'grams': 226.0,
          'eaten_part': 0.5,
        });
      await tapU30(tester, find.text(_save));
      expect(sent(), {'raw': _butter, 'eaten_part': 0.5});
      expect(find.byType(ApplyToAllStrip), findsOneWidget);
      final offer = cubit.state.offer!;
      expect((offer.fdcId, offer.others, offer.lines), (172470, 5, 6));
      server.requests.clear();
      await tester.runAsync(cubit.applyToAll);
      await tester.pumpAndSettle();
      expect(sent(), {'raw': _butter, 'fdc_id': 172470, 'apply_to_all': true});
    });

    testWidgets('keeps its grams when the part is another line’s', (
      tester,
    ) async {
      await pick(tester);
      // SYNTHESIZED: ½ of the cabbage, as the server answers it.
      server
        ..requests.clear()
        ..put = _edited(picked(), 8, {'grams': 158.190205, 'eaten_part': 0.5});
      await tester.runAsync(
        () => cubit.saveEaten(
          8,
          raw: '12 ounces napa cabbage (½ medium head), cored and minced',
          part: 0.5,
        ),
      );
      await tester.pumpAndSettle();
      expect(server.puts, hasLength(1));
      expect(find.byType(ApplyToAllStrip), findsOneWidget);
      server.requests.clear();
      await tester.runAsync(cubit.applyToAll);
      await tester.pumpAndSettle();
      expect(sent(), {
        'raw': _butter,
        'fdc_id': 172470,
        'grams': 40.0,
        'apply_to_all': true,
      });
    });

    testWidgets('goes when nothing waits any more', (tester) async {
      await pick(tester);
      server.put = picked(others: 0, lines: 0);
      await tester.runAsync(() => cubit.saveEaten(12, raw: _butter, part: 0.5));
      await tester.pumpAndSettle();
      expect(cubit.state.offer, isNull);
      expect(find.byType(ApplyToAllStrip), findsNothing);
    });
  });

  group('keyboard focus shows on the toggle', () {
    /// What is drawn now, one number a pixel.
    Future<Uint32List> shot(WidgetTester tester) async =>
        (await tester.runAsync(() async {
          final view = tester.binding.renderViews.first;
          final image = await (view.debugLayer! as OffsetLayer).toImage(
            Offset.zero & tester.view.physicalSize,
          );
          final bytes = await image.toByteData();
          image.dispose();
          return bytes!.buffer.asUint32List();
        }))!;

    /// Where [a] and [b] differ: how many pixels do plainly (a colour of theirs
    /// by 100 of 255), and the box round all that do at all; null for none.
    (int, Rect?) differ(WidgetTester tester, Uint32List a, Uint32List b) {
      final width = tester.view.physicalSize.width.toInt();
      var plain = 0;
      Rect? box;
      for (var i = 0; i < a.length; i++) {
        if (a[i] != b[i]) {
          final pixel = Rect.fromLTWH(
            (i % width).toDouble(),
            (i ~/ width).toDouble(),
            1,
            1,
          );
          box = box?.expandToInclude(pixel) ?? pixel;
          if ([0, 8, 16].any(
            (at) => ((a[i] >> at & 255) - (b[i] >> at & 255)).abs() > 100,
          )) {
            plain++;
          }
        }
      }
      return (plain, box);
    }

    Finder segment(Finder text) => find
        .ancestor(
          of: text,
          matching: find.byWidgetPredicate((w) => w is FTappable),
        )
        .first;

    /// Tab [stops] in turn: each shows inside its own segment, and nowhere
    /// else. Then with no focus the picture is the first one again.
    Future<void> check(WidgetTester tester, Map<String, Finder> stops) async {
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pumpAndSettle();
      final none = await shot(tester);
      for (final MapEntry(key: name, value: text) in stops.entries) {
        Focus.of(tester.element(text)).requestFocus();
        await tester.pumpAndSettle();
        expect(at(), name);
        final (plain, box) = differ(tester, none, await shot(tester));
        final room = tester.getRect(segment(text)).inflate(0.5);
        expect(plain, greaterThan(40), reason: name);
        expect(room.expandToInclude(box!), room, reason: name);
      }
      FocusManager.instance.primaryFocus!.unfocus();
      await tester.pumpAndSettle();
      expect(differ(tester, none, await shot(tester)).$2, isNull);
    }

    setUp(
      () => FocusManager.instance.highlightStrategy =
          FocusHighlightStrategy.alwaysTraditional,
    );
    tearDown(
      () => FocusManager.instance.highlightStrategy =
          FocusHighlightStrategy.automatic,
    );

    for (final press in [null, '¾']) {
      testWidgets('g, oz, lb and the six choices, ${press ?? 'All'} chosen', (
        tester,
      ) async {
        await open(tester, _butter);
        if (press != null) {
          await _press(tester, press);
        }
        await tester.ensureVisible(find.text(_save));
        await tester.pumpAndSettle();
        await check(tester, {
          for (final unit in ['g', 'oz', 'lb']) unit: find.text(unit),
          for (final text in _choices) text: _choice(text),
        });
      });
    }

    testWidgets('the recipe panel’s units', (tester) async {
      server.matches = golden('nutrition_matches_wb');
      await openSheet(tester);
      const coulis = 'Raspberry Coulis (recipe follows)';
      if (find.text(coulis).evaluate().isEmpty) {
        await tapU30(tester, find.text('Counted — looks good'));
      }
      await tapU30(
        tester,
        find.descendant(of: u30Row(coulis), matching: find.text('Change')),
      );
      final toggle = find.byType(UnitToggle);
      final units = tester.widget<UnitToggle>(toggle).units;
      expect(units, ['recipe', 'cup']);
      await tester.ensureVisible(toggle);
      await tester.pumpAndSettle();
      await check(tester, {
        for (final unit in units)
          unit: find.descendant(of: toggle, matching: find.text(unit)),
      });
    });

    testWidgets('with none the row is drawn as before it had an outline', (
      tester,
    ) async {
      tester.view
        ..physicalSize = const Size(400, 200)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      /// The toggle as it was: 3c658b2's, which had no outline.
      Widget before(List<String> units, String unit) => ClipRRect(
        borderRadius: BorderRadius.circular(8),
        child: Container(
          decoration: BoxDecoration(
            border: Border.all(color: SaltColors.hairline),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final u in units)
                FTappable(
                  selected: unit == u,
                  onPress: () {},
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 7,
                    ),
                    color: unit == u ? SaltColors.maroon : Colors.transparent,
                    child: Text(
                      u,
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: unit == u ? Colors.white : SaltColors.muted,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      );
      Future<Uint32List> drawn(Widget toggle) async {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpWidget(
          _app(
            Scaffold(
              body: Center(child: RepaintBoundary(child: toggle)),
            ),
          ),
        );
        await tester.pumpAndSettle();
        return shot(tester);
      }

      for (final (units, chosen) in [
        (['g', 'oz', 'lb'], ['g', 'oz', 'lb']),
        (_choices, ['', ..._choices]),
      ]) {
        for (final unit in chosen) {
          final now = await drawn(
            UnitToggle(units: units, unit: unit, onChanged: (_) {}),
          );
          expect(
            differ(tester, await drawn(before(units, unit)), now).$2,
            isNull,
            reason: '"$unit" of $units',
          );
        }
      }
    });
  });

  group('out of the sheet’s reach', () {
    /// The sheet with the held sugar's panel open, over the counted lines.
    Future<void> openHeld(WidgetTester tester) async {
      server.matches = golden('nutrition_matches_held_liquid');
      await openSheet(tester, view: const Size(1000, 800));
      await tapU30(
        tester,
        find.descendant(of: u30Row(_sugar), matching: find.text(_edible)),
      );
      // A box with the cursor is kept by itself.
      FocusManager.instance.primaryFocus!.unfocus();
      await tester.pumpAndSettle();
    }

    /// Scrolls the panel out, to the end of the counted lines.
    Future<void> toEnd(WidgetTester tester) async {
      final list = tester.state<ScrollableState>(
        find
            .descendant(
              of: find.byType(ListView),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      for (var i = 0; i < 3; i++) {
        list.position.jumpTo(list.position.maxScrollExtent);
        await tester.pumpAndSettle();
        // The counted lines, once they are there to open.
        if (find.text('¼ cup mayonnaise').evaluate().isEmpty) {
          await tester.tap(find.text('Counted — looks good'));
          await tester.pumpAndSettle();
        }
      }
      expect(find.byType(FixPanel), findsNothing);
    }

    testWidgets('a panel that left the list sends nothing: the keys pressed '
        'where its button had the cursor are nobody’s', (tester) async {
      Future<void> cursorOn(Finder control) async {
        Focus.of(tester.element(control)).requestFocus();
        await tester.pumpAndSettle();
      }

      Future<void> noKeySends(String where) async {
        for (final press in [
          LogicalKeyboardKey.enter,
          LogicalKeyboardKey.space,
        ]) {
          await key(tester, press);
          expect(server.puts, isEmpty, reason: where);
        }
      }

      final panel = find.byType(FixPanel);
      for (final (text, of) in [
        (_save, panel),
        ('Cancel', panel),
        ('Sugar, turbinado', panel),
        ('Skip, poured away', u30Row(_sugar)),
      ]) {
        await openHeld(tester);
        await _press(tester, '½');
        await cursorOn(
          find.descendant(of: of, matching: find.text(text)).first,
        );
        await toEnd(tester);
        expect(find.byType(FixPanel, skipOffstage: false), findsNothing);
        await noKeySends('"$text" scrolled away');
      }

      // The list's Save, once Guided has gone on to the next line; and Guided's
      // own button, once the list is shown.
      await openHeld(tester);
      await _press(tester, '½');
      await cursorOn(find.text(_save));
      await tapU30(tester, find.text('Guided (2)'));
      await tapU30(tester, find.text('Keep → next'));
      await noKeySends('Guided, on its second line');
      await openHeld(tester);
      await tapU30(tester, find.text('Guided (2)'));
      await _press(tester, '½');
      await cursorOn(find.text('Skip line'));
      await tapU30(tester, find.text('List'));
      await noKeySends('Guided left for the list');
    });

    testWidgets('Tab goes on, to what is drawn, from a box of the package form '
        'left there', (tester) async {
      /// Whether the control with the cursor has a place on the screen.
      bool drawn() => FocusManager.instance.primaryFocus!.rect.isFinite;

      await openHeld(tester);
      await tapU30(tester, find.text('Not in USDA? Type it from the package…'));
      // A box with the cursor keeps the panel; this one stands in a group of
      // the form's own.
      await tapU30(
        tester,
        find
            .descendant(
              of: find.byType(TypedFoodForm),
              matching: find.byType(EditableText),
            )
            .last,
      );
      await toEnd(tester);
      expect(drawn(), isFalse);
      await key(tester, LogicalKeyboardKey.tab);
      expect(drawn(), isTrue);
    });
  });

  /// The admin queue: the held sugar, then the paste of the Satay Glaze,
  /// which waits for its amount. [page]: in its tab of the page it stands on,
  /// whose other tab is a SYNTHESIZED negative path: its list cannot be read.
  Future<void> openQueue(
    WidgetTester tester, {
    Size view = const Size(1024, 1400),
    double scale = 1,
    bool page = false,
  }) async {
    final queue = golden('nutrition_review_section');
    final held = golden('nutrition_matches_held_liquid');
    final [oysters as Map, paste, ...] = queue['items'] as List;
    final sugar = (held['items'] as List)[5] as Map;
    // SYNTHESIZED: the queue's row of the sugar, from its recipe's own row.
    final row = {
      ...oysters.cast<String, dynamic>(),
      'recipe': {
        'id': 'shrimp-salad',
        'slug': 'shrimp-salad',
        'title': 'Shrimp Salad',
      },
      'position': 5,
      'raw': _sugar,
      'match': sugar['match'],
      'item': 'sugar',
      'item_key': 'sugar',
      'grams': {'min': null, 'max': null, 'missing': 1},
      'finishes_recipes': <Object>[],
    };
    server
      ..queue = {
        ...queue,
        'items': [row, paste],
      }
      ..matchesOf['shrimp-salad'] = held
      ..matches = golden('nutrition_typed_food_no_amount')
      ..put = golden('nutrition_eaten_part');
    tester.view
      ..physicalSize = view
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpWidget(
      _app(
        MultiRepositoryProvider(
          providers: [
            RepositoryProvider.value(value: server.repository),
            RepositoryProvider(
              create: (_) => RecipeRepository(dio: server.dio),
            ),
          ],
          child: page
              ? BlocProvider(
                  create: (_) => AuthCubit(AuthRepository(server.dio)),
                  child: const RecipeReviewPage(),
                )
              : BlocProvider(
                  create: (context) =>
                      NutritionReviewCubit(context.read<RecipeRepository>())
                        ..load(),
                  child: const Scaffold(body: NutritionReviewQueue()),
                ),
        ),
        scale: scale,
      ),
    );
    await tester.pumpAndSettle();
    if (page) {
      await tester.tap(find.textContaining('Nutrition matches'));
      await tester.pumpAndSettle();
    }
  }

  group('the admin queue', () {
    testWidgets('by keys: a part saved goes on to the next line, the cursor in '
        'the pane and not in its amount box', (tester) async {
      await openQueue(tester);
      expect(find.text(_question), findsOneWidget);
      Focus.of(tester.element(_choice('½'))).requestFocus();
      await tester.pumpAndSettle();
      await key(tester, LogicalKeyboardKey.enter);
      expect(_chosen(tester), ['½']);
      for (var i = 0; i < 3; i++) {
        await key(tester, LogicalKeyboardKey.tab);
      }
      expect(at(), _save);
      server.queue = {
        ...server.queue,
        'items': [(server.queue['items'] as List).last],
      };
      await key(tester, LogicalKeyboardKey.enter);
      expect(sent(), {'raw': _sugar, 'eaten_part': 0.5});
      expect(find.text('How much is it?'), findsOneWidget);
      expect(find.text(_question), findsNothing);
      expect(tester.widget<EditableText>(_amount).focusNode.hasFocus, isFalse);
      expect(FocusManager.instance.primaryFocus!.debugLabel, 'fix pane');
      // The same key again decides nothing on the next line.
      await key(tester, LogicalKeyboardKey.enter);
      expect(server.puts, hasLength(1));
    });

    testWidgets('a part pressed keeps nothing once the page shows its other '
        'tab: Tab stays on what is shown', (tester) async {
      await openQueue(tester, page: true);
      await _press(tester, '½');
      expect(_chosen(tester), ['½']);
      await tester.tap(find.text('Recipes'));
      await tester.pumpAndSettle();
      expect(find.byType(FixPanel, skipOffstage: false), findsNothing);
      final stops = <String>[];
      for (var i = 0; i < 20; i++) {
        stops.add(await key(tester, LogicalKeyboardKey.tab));
        expect(
          FocusManager.instance.primaryFocus!.rect.isFinite,
          isTrue,
          reason: '$stops',
        );
        expect(find.text('Retry').hitTestable(), findsOneWidget);
      }
      expect(stops, contains('Retry'));
    });
  });

  // The row's own room, with the fonts the app is drawn in.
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

    /// Runs [body] with the overflows of rows older than this one let pass:
    /// what stands in the row is checked by itself.
    Future<void> letting(Future<void> Function() body) async {
      final report = FlutterError.onError!;
      FlutterError.onError = (details) {
        if (!'${details.exception}'.startsWith('A RenderFlex overflowed')) {
          report(details);
        }
      };
      try {
        await body();
      } finally {
        FlutterError.onError = report;
      }
    }

    /// The row in the open panel, [press]ed: every text of it whole, the
    /// choices on one line, the sentence beside them or under them.
    Future<void> check(
      WidgetTester tester, {
      required String press,
      required String sentence,
      bool under = true,
    }) async {
      await _press(tester, press);
      await expectWhole(tester, find.text(_question));
      for (final text in _choices) {
        expect(await expectWhole(tester, _choice(text)), 1, reason: text);
      }
      await expectWhole(tester, find.text(sentence));
      final toggle = tester.getRect(
        find.ancestor(of: _choice('All'), matching: find.byType(UnitToggle)),
      );
      final said = tester.getRect(find.text(sentence));
      final panel = tester.getRect(find.byType(FixPanel));
      // Room for it beside the choices is in the dialog alone.
      expect(said.top >= toggle.bottom, under);
      expect(toggle.right, lessThanOrEqualTo(panel.right - 12));
      final last = find.ancestor(
        of: _choice('⅛'),
        matching: find.byWidgetPredicate((w) => w is FTappable),
      );
      expect(tester.getRect(last.first).right, lessThan(toggle.right + 0.1));
    }

    for (final scale in [1.0, 1.5, 2.0]) {
      testWidgets('the queue beside its list at its narrowest, text × $scale', (
        tester,
      ) async {
        await letting(() async {
          await openQueue(tester, view: const Size(760, 3000), scale: scale);
          await check(
            tester,
            press: '½',
            sentence: '6.2 g of this line’s 12 g',
          );
        });
      });

      for (final (name, view) in [
        ('a dialog', const Size(800, 1400)),
        ('a phone', const Size(375, 1400)),
        ('a small phone', const Size(320, 1400)),
      ]) {
        testWidgets('the sheet on $name, text × $scale', (tester) async {
          await letting(() async {
            await openSheet(tester, view: view, scale: scale);
            await openU30Editor(tester, _butter);
            await check(
              tester,
              press: '¾',
              sentence: '339 g of this line’s 452 g',
              under: name != 'a dialog',
            );
          });
        });
      }

      testWidgets('Guided on a small phone, text × $scale', (tester) async {
        await letting(() async {
          // SYNTHESIZED: the sugar alone needs attention.
          final held = golden('nutrition_matches_held_liquid');
          server.matches = {
            ...held,
            'items': [(held['items'] as List)[5]],
          };
          await openSheet(tester, view: const Size(320, 1400), scale: scale);
          await tapU30(tester, find.text('Guided (1)'));
          await check(
            tester,
            press: '½',
            sentence: '6.2 g of this line’s 12 g',
          );
        });
      });
    }
  });
}
