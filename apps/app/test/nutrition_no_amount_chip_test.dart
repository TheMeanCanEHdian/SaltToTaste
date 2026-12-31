// The match badge ("the chip") says how many ingredients have no amount, and
// the ingredient list it opens says the same number in its top line (the
// owner's answers of 2026-12-30). What is counted is the server's rule:
// `no_amount_count`, docs/API.md.
//
// The bodies are REAL GET bodies (`nutritionBody` on five library recipes,
// members' form, 2026-12-30). Two states are synthesized and say so: no
// library recipe has low-confidence lines with every line matched, and a stale
// body is a computed one with the two keys a save changes.
//
// MUST run with the app's real fonts: the line counts read here are the
// words'.
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forui/forui.dart';

import 'package:salt_app/core/api/nutrition_repository.dart';
import 'package:salt_app/core/theme/salt_theme.dart';
import 'package:salt_app/core/widgets/salt_badge.dart';
import 'package:salt_app/features/nutrition/nutrition_cubit.dart';
import 'package:salt_app/features/nutrition/nutrition_label.dart';

const _paella = 'paella-on-the-grill';
const _tortillaSoup = 'tortilla-soup';
const _burgers = 'smashed-burgers';
const _noodleSoup = 'pressure-cooker-chicken-noodle-soup';
const _potatoes = 'garlic-and-olive-oil-mashed-potatoes';

final Map<String, dynamic> _bodies =
    jsonDecode(
          File(
            'test/fixtures/nutrition_no_amount_bodies.json',
          ).readAsStringSync(),
        )
        as Map<String, dynamic>;

Map<String, dynamic> _body(String slug) =>
    Map.of(_bodies[slug]! as Map<String, dynamic>);

/// The body of [slug] after a save that moves lines, not computed again.
Map<String, dynamic> _stale(String slug) =>
    _body(slug)..addAll({'status': 'stale', 'stale_reason': 'inputs'});

/// The new words, as drawn: no-break spaces hold them together.
String _words(int n) => '$n\u00A0with\u00A0no\u00A0amount';

class _Seeded extends NutritionCubit {
  _Seeded(NutritionState seeded)
    : super(NutritionRepository(Dio()), 'test-slug') {
    emit(seeded);
  }

  /// The list opens on the state it was given: any request would fail.
  @override
  Future<void> loadMatches({bool force = false}) async {}
}

/// Mounts the panel as the recipe page's phone layout does: the chip above
/// the label, 20 px from each side of a [screen] px wide phone.
Future<void> _mount(
  WidgetTester tester,
  Map<String, dynamic> body, {
  double screen = 375,
}) async {
  tester.view
    ..physicalSize = Size(screen, 1600)
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  // An identical tree never remounts: clear it first.
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pumpWidget(
    MaterialApp(
      theme: buildMaterialTheme(buildForuiTheme()),
      builder: (context, child) =>
          FTheme(data: buildForuiTheme(), child: child!),
      home: BlocProvider<NutritionCubit>.value(
        value: _Seeded(
          NutritionState(
            loading: false,
            nutrition: RecipeNutrition.fromJson(body),
            matches: const [],
          ),
        ),
        child: const Scaffold(
          body: SingleChildScrollView(
            padding: EdgeInsets.symmetric(horizontal: 20),
            child: NutritionPanel(
              isAdmin: false,
              badgeFirst: true,
              startExpanded: false,
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pump();
}

SaltBadge _chip(WidgetTester tester) =>
    tester.widget<SaltBadge>(find.byType(SaltBadge));

RenderParagraph _paragraph(WidgetTester tester) =>
    tester.renderObject<RenderParagraph>(
      find.descendant(
        of: find.byType(SaltBadge),
        matching: find.text(_chip(tester).label, findRichText: true),
      ),
    );

/// The chip's lines, each as the characters drawn on it.
List<String> _lines(WidgetTester tester) {
  final paragraph = _paragraph(tester);
  final text = paragraph.text.toPlainText();
  final byTop = <double, StringBuffer>{};
  for (var i = 0; i < text.length; i++) {
    final boxes = paragraph.getBoxesForSelection(
      TextSelection(baseOffset: i, extentOffset: i + 1),
    );
    if (boxes.isEmpty) continue;
    (byTop[boxes.first.top] ??= StringBuffer()).write(text[i]);
  }
  final tops = byTop.keys.toList()..sort();
  return [for (final top in tops) byTop[top].toString().trim()];
}

void main() {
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
    await load('Arimo', ['assets/fonts/Arimo-Variable.ttf']);
    await load('packages/forui/Inter', [
      'packages/forui/assets/fonts/inter/Inter.ttf',
    ]);
  });

  group('the chip adds the words after its whole text, in every state, and '
      'keeps its colour and icon', () {
    // The grey chip (nothing counted) is Tacos Dorados', in
    // nutrition_nothing_counted_test.dart.
    for (final (name, body, label, tone, icon) in [
      (
        'complete',
        _body(_paella),
        '18/18 ingredients matched · ${_words(1)}',
        SaltBadgeTone.ok,
        FLucideIcons.circleCheck,
      ),
      (
        'many',
        _body(_tortillaSoup),
        '19/19 ingredients matched · ${_words(7)}',
        SaltBadgeTone.ok,
        FLucideIcons.circleCheck,
      ),
      (
        'review',
        _body(_burgers),
        '12/13 ingredients matched — review · ${_words(2)}',
        SaltBadgeTone.warn,
        FLucideIcons.triangleAlert,
      ),
      (
        'low-confidence, SYNTHESIZED: the paella with low_confidence 2',
        _body(_paella)..['low_confidence'] = 2,
        '18/18 ingredients matched — 2 low-confidence — review · ${_words(1)}',
        SaltBadgeTone.warn,
        FLucideIcons.triangleAlert,
      ),
      // Mutant: the words hidden on a stale label.
      (
        'stale, SYNTHESIZED',
        _stale(_paella),
        '18/18 ingredients matched · ${_words(1)}',
        SaltBadgeTone.ok,
        FLucideIcons.circleCheck,
      ),
      (
        'none: nothing is added',
        _body(_potatoes),
        '6/6 ingredients matched',
        SaltBadgeTone.ok,
        FLucideIcons.circleCheck,
      ),
      (
        'an older server, no key: nothing is added',
        _body(_paella)..remove('no_amount_count'),
        '18/18 ingredients matched',
        SaltBadgeTone.ok,
        FLucideIcons.circleCheck,
      ),
    ]) {
      testWidgets(name, (tester) async {
        await _mount(tester, body);
        final chip = _chip(tester);
        expect(
          (chip.label, chip.tone, chip.icon, chip.onTap != null),
          (label, tone, icon, true),
        );
      });
    }
  });

  for (final (slug, screen, lines) in [
    // 264.0 px of words in 273 px of room: one line, 9 px to spare.
    (_paella, 375.0, ['18/18 ingredients matched · ${_words(1)}']),
    (_paella, 360.0, ['18/18 ingredients matched ·', _words(1)]),
    (_burgers, 375.0, ['12/13 ingredients matched — review ·', _words(2)]),
    (_noodleSoup, 375.0, ['11/12 ingredients matched — review ·', _words(1)]),
  ]) {
    testWidgets('$slug on a ${screen.toInt()} px wide phone is drawn on '
        '${lines.length} line(s), the new words whole on one', (tester) async {
      await _mount(tester, _body(slug), screen: screen);
      expect(tester.takeException(), isNull);
      expect(_paragraph(tester).size.width, screen - 102);
      expect(_lines(tester), lines);
    });
  }

  // Mutants on the stale and the review one: the top line's words hidden when
  // the label is not complete, when a line waits for review, and unless every
  // line is matched.
  for (final (name, body, top) in [
    (
      _tortillaSoup,
      _body(_tortillaSoup),
      '19 lines · 19 counting, 7 of them with no amount · ',
    ),
    (
      _paella,
      _body(_paella),
      '18 lines · 18 counting, 1 of them with no amount · ',
    ),
    (
      '$_paella, stale',
      _stale(_paella),
      '18 lines · 18 counting, 1 of them with no amount · ',
    ),
    (
      '$_burgers, one line to review',
      _body(_burgers),
      '13 lines · 12 counting, 2 of them with no amount (1 to review) · ',
    ),
    (_potatoes, _body(_potatoes), '6 lines · 6 counting · '),
  ]) {
    testWidgets("$name: a press opens the list, its top line starting "
        "'$top'", (tester) async {
      await _mount(tester, body);
      await tester.tap(find.byType(SaltBadge));
      await tester.pumpAndSettle();
      expect(find.text('Ingredient matches'), findsOneWidget);
      expect(
        find.textContaining(RegExp('^${RegExp.escape(top)}')),
        findsOneWidget,
      );
    });
  }
}
