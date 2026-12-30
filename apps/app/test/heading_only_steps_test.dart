/// A step may be only a heading (docs/mockups/heading-only-steps.html): the
/// editor keeps it, the recipe page and the PDF draw it. The documents are
/// real recipes cut down to a few keys (the file is named above each), read
/// through the door, so no corpus is needed.
library;

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forui/forui.dart';
import 'package:salt_shared/salt_shared.dart';

import 'package:salt_app/core/api/auth_repository.dart';
import 'package:salt_app/core/api/nutrition_repository.dart';
import 'package:salt_app/core/api/recipe_repository.dart';
import 'package:salt_app/core/theme/salt_theme.dart';
import 'package:salt_app/features/auth/auth_cubit.dart';
import 'package:salt_app/features/editor/editor_cubit.dart';
import 'package:salt_app/features/recipes/detail/recipe_detail_page.dart';
import 'package:salt_app/features/recipes/pdf/recipe_pdf.dart';

/// chefsteps/recipes/french-country-bread-in-one-day.yaml, entries 25, 27, 29
/// and 32 (the last one's text cut to its first line).
final _bread = RecipeYamlCodec.decode('''
id: chefsteps-french-country-bread-in-one-day
kind: recipe
title: French Country Bread in One Day
slug: french-country-bread-in-one-day
source: {name: ChefSteps, type: website}
servings: null
ingredients:
- group: null
  items:
  - {raw: 400 gram Bread flour, amounts: [], item: Bread flour, prep: null}
steps:
- number: 1
  kind: step
  label: Time to transfer the dough!
  text: All this is much easier if you make a makeshift pizza peel. Cut some cardboard and some baking paper into large enough squares to hold the base of your dough.
- {number: 2, kind: unnumbered, label: Add the cardboard, text: ''}
- {number: 3, kind: unnumbered, label: 'Then, flip it over', text: ''}
- number: 4
  kind: unnumbered
  label: Baking the bread—phase one
  text: Lower the preheat temperature and set the oven to 230 °C.
''').recipe;

/// nyt/recipes/1025933-mushroom-and-tofu-sticky-rice.yaml, step 3: a text of
/// one line and no heading.
const _rice = RecipeStep(number: 5, text: 'Drain the rice.');

class _Repo extends RecipeRepository {
  _Repo(this.recipe) : super(dio: Dio());

  final Recipe recipe;
  Map<String, Object?>? sent;

  RecipeDetail get _detail =>
      RecipeDetail(recipe: recipe, sourceSlug: 'chefsteps');

  @override
  Future<RecipeDetail> getRecipe(String idOrSlug) async => _detail;

  @override
  Future<RecipeDetail> updateRecipe(
    String id,
    Map<String, Object?> fields, {
    String? baseHash,
  }) async {
    sent = fields;
    return _detail;
  }
}

class _NoNutrition extends NutritionRepository {
  _NoNutrition() : super(Dio());

  @override
  Future<RecipeNutrition> nutrition(String idOrSlug, {String? section}) async =>
      throw const RepositoryException('offline');
}

Future<void> loadRealFonts() async {
  final sans = FontLoader('OpenSans');
  for (final face in ['Regular', 'SemiBold', 'Bold']) {
    sans.addFont(rootBundle.load('assets/fonts/OpenSans-$face.ttf'));
  }
  await sans.load();
  // The buttons above the steps.
  await (FontLoader('packages/forui/Inter')..addFont(
        rootBundle.load('packages/forui/assets/fonts/inter/Inter.ttf'),
      ))
      .load();
}

/// The recipe page itself, over [recipe].
Future<void> pumpRecipePage(
  WidgetTester tester,
  Recipe recipe, {
  required Size size,
  double scale = 1,
}) async {
  tester.view
    ..physicalSize = size
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final forui = buildForuiTheme();
  await tester.pumpWidget(
    MultiRepositoryProvider(
      key: UniqueKey(),
      providers: [
        RepositoryProvider<RecipeRepository>.value(value: _Repo(recipe)),
        RepositoryProvider<NutritionRepository>.value(value: _NoNutrition()),
      ],
      child: BlocProvider(
        create: (_) => AuthCubit(AuthRepository(Dio())),
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: buildMaterialTheme(forui),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(scale)),
            child: FTheme(
              data: forui,
              child: FToaster(child: child!),
            ),
          ),
          home: RecipeDetailPage(slug: recipe.slug),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

/// The step card the text [said] stands in, as drawn.
Rect cardOf(WidgetTester tester, String said) => tester.getRect(
  find.ancestor(of: find.text(said), matching: find.byType(DecoratedBox)).first,
);

void main() {
  group('the editor', () {
    Future<List<Map<String, Object?>>> saved(
      Recipe recipe, {
      void Function(EditorCubit cubit)? edit,
      bool sub = false,
    }) async {
      final repo = _Repo(recipe);
      final cubit = EditorCubit(repo);
      await cubit.load(recipe.slug);
      edit?.call(cubit);
      await cubit.save();
      final from = sub
          ? (repo.sent!['subsections']! as List).single as Map
          : repo.sent!;
      return (from['steps'] as List).cast();
    }

    final asLoaded = [
      for (final step in _bread.steps)
        {'number': step.number, 'label': step.label, 'text': step.text},
    ];

    test('a save sends the steps that are only a heading', () async {
      expect(asLoaded.map((step) => step['text']), contains(''));
      expect(await saved(_bread), asLoaded);
    });

    test('a step whose text a person empties stays as its heading; one with '
        'neither is left out', () async {
      final sent = await saved(
        _bread,
        edit: (cubit) {
          cubit.setStep(cubit.state.steps.first.key, text: ' ');
          cubit.addStep();
        },
      );
      expect(sent, [
        {...asLoaded.first, 'text': ''},
        ...asLoaded.skip(1),
      ]);
    });

    // No file has steps in a sub-recipe that are only a heading: the bread's
    // are moved into one.
    test('a sub-recipe keeps them, also one that holds nothing else', () async {
      final headings = [
        for (final step in _bread.steps)
          if (step.text.isEmpty) step,
      ];
      for (final (steps, title) in [
        (_bread.steps, 'Baking'),
        ([headings.first.copyWith(number: 1)], null),
      ]) {
        final sent = await saved(
          _bread.copyWith(
            subsections: [
              Subsection(title: title, kind: 'component', steps: steps),
            ],
          ),
          sub: true,
        );
        expect(sent.map((step) => step['label']), [
          for (final step in steps) step.label,
        ]);
      }
    });
  });

  group('the recipe page, as drawn with the real fonts', () {
    setUpAll(loadRealFonts);

    const headings = ['Add the cardboard', 'Then, flip it over'];
    const both = 'Baking the bread—phase one';

    // A step with a heading and a text, and one with a text only: the heights
    // of their cards before a step could be only a heading (measured on the
    // code of 4b1cfb3).
    for (final (layout, size, left, right, heights) in [
      (
        'phone',
        const Size(360, 800),
        20.0,
        340.0,
        {1.0: 86, 1.5: 161, 2.0: 248},
      ),
      (
        'wide',
        const Size(1200, 800),
        424.0,
        1130.0,
        {1.0: 65, 1.5: 81, 2.0: 140},
      ),
    ]) {
      for (final MapEntry(key: scale, value: height) in heights.entries) {
        testWidgets('$layout, text at $scale', (tester) async {
          await pumpRecipePage(
            tester,
            _bread.copyWith(steps: [..._bread.steps, _rice]),
            size: size,
            scale: scale,
          );
          Rect inCard(String text, String said) => tester
              .getRect(find.text(text))
              .shift(-cardOf(tester, said).topLeft);

          // Every card fills the list.
          for (final said in [_bread.steps.first.label!, ...headings, both]) {
            expect(cardOf(tester, said).left, left, reason: said);
            expect(cardOf(tester, said).right, right, reason: said);
          }
          final oneLine = cardOf(tester, _rice.text);
          expect((oneLine.left, oneLine.right), (left, right));

          // Only a heading: as high as one line of text, and level with it.
          final line = inCard(_rice.text, _rice.text);
          for (final (i, said) in headings.indexed) {
            expect(cardOf(tester, said).height, oneLine.height, reason: said);
            final heading = inCard(said, said);
            expect((heading.top, heading.bottom), (line.top, line.bottom));
            expect(inCard('${i + 2}', said).center, const Offset(26, 25));
            expect(
              find.descendant(
                of: find
                    .ancestor(of: find.text(said), matching: find.byType(Stack))
                    .first,
                matching: find.byType(Text),
              ),
              findsNWidgets(2),
              reason: 'the number and the heading, no empty text',
            );
          }
          if (scale == 1) {
            expect(line.center.dy, closeTo(25, 1), reason: "the number's");
          }

          // The steps with a text, as before.
          expect(oneLine.height, {1.0: 49, 1.5: 59, 2.0: 70}[scale]);
          expect(line.topLeft, const Offset(49, 14));
          expect(cardOf(tester, both).height, height);
          final heading = inCard(both, both);
          expect(heading.topLeft, const Offset(49, 14));
          expect(
            inCard(_bread.steps.last.text, both).topLeft,
            Offset(49, heading.bottom + 4),
          );
        });
      }
    }

    testWidgets('a sub-recipe draws them the same', (tester) async {
      await pumpRecipePage(
        tester,
        _bread.copyWith(
          steps: [],
          subsections: [
            Subsection(
              title: 'Baking',
              kind: 'component',
              steps: [..._bread.steps, _rice],
            ),
          ],
        ),
        size: const Size(360, 800),
      );
      final oneLine = cardOf(tester, _rice.text);
      expect((oneLine.left, oneLine.right), (39, 321));
      for (final said in headings) {
        expect(cardOf(tester, said).size, oneLine.size, reason: said);
      }
    });
  });

  group('the PDF', () {
    // The fonts come from the bundle, also when this group runs alone.
    setUpAll(TestWidgetsFlutterBinding.ensureInitialized);

    /// What the pages draw: every word with its font, size, colour and place.
    Future<List<String>> drawn(Recipe recipe) async {
      final bytes = await buildRecipePdf(recipe: recipe, compress: false);
      return [
        for (final match in RegExp(
          r'stream\r?\n(.*?)endstream',
          dotAll: true,
        ).allMatches(String.fromCharCodes(bytes)))
          if (match[1]!.contains('BT /F')) match[1]!,
      ];
    }

    // The last step takes the heading of the step before it, which no file
    // has: a heading beside a number is not the one above the next step.
    final steps = [
      ..._bread.steps.take(3),
      _bread.steps.last.copyWith(label: _bread.steps[2].label),
    ];

    for (final (where, build) in [
      ('a recipe', (List<RecipeStep> steps) => _bread.copyWith(steps: steps)),
      (
        'a sub-recipe',
        (List<RecipeStep> steps) => _bread.copyWith(
          steps: [],
          subsections: [
            Subsection(title: 'Baking', kind: 'component', steps: steps),
          ],
        ),
      ),
    ]) {
      test('$where: a step that is only a heading prints as a step whose text '
          'it is, with no line above', () async {
        final pages = await drawn(build(steps));
        expect(pages, isNotEmpty);
        expect(
          pages,
          await drawn(
            build([
              for (final step in steps)
                step.text.isEmpty
                    ? RecipeStep(number: step.number, text: step.label!)
                    : step,
            ]),
          ),
        );
      });
    }
  });
}
