// Run 095 U1 (the approved mockup docs/mockups/u1-nothing-counted.html,
// option A; the owner's answers of 2026-12-04: members see the note, and
// "Nothing to count" joins Recipe review): a label that counted nothing —
// it exists, needs no review, weighed exactly 0 g and holds no per-serving
// value — draws a "Nothing to count" note in the empty state's box in place
// of the label frame and of the source line; its badge keeps its words and
// its tap, grey with an "i". Four library recipes: tacos-dorados-crispy-tacos
// (five toppings with no amount), the Thai chicken (one equipment line),
// best-baked-potatoes and latin-flan (`ingredients: []`). The three partial
// 0 g recipes and Ground Beef Tacos keep today's label.
//
// Every body is a REAL GET body (below). MUST run with the app's real fonts:
// the line counts read here are the words'.
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forui/forui.dart';
import 'package:go_router/go_router.dart';

import 'package:salt_app/core/api/auth_repository.dart';
import 'package:salt_app/core/api/nutrition_repository.dart';
import 'package:salt_app/core/api/recipe_repository.dart';
import 'package:salt_app/core/api/tags_repository.dart';
import 'package:salt_app/core/theme/salt_theme.dart';
import 'package:salt_app/core/widgets/salt_badge.dart';
import 'package:salt_app/core/widgets/stat_chip.dart';
import 'package:salt_app/features/admin/recipe_review_page.dart';
import 'package:salt_app/features/auth/auth_cubit.dart';
import 'package:salt_app/features/nutrition/nutrition_cubit.dart';
import 'package:salt_app/features/nutrition/nutrition_label.dart';

const _heading = 'Nothing to count';
const _sentence =
    'This recipe’s ingredient list has nothing the label can count, so there '
    'is no nutrition label.';
const _adminLine =
    'The list looks incomplete. Add the ingredients and their amounts with '
    'Edit, then Recompute.';

/// The four that counted nothing, with their badge's words.
const _four = {
  'tacos-dorados-crispy-tacos':
      '5/5 ingredients matched · 5\u00A0with\u00A0no\u00A0amount',
  'thai-style-grilled-chicken-with-spicy-sweet-and-sour-dipping-sauce':
      '1/1 ingredients matched',
  'best-baked-potatoes': '0/0 ingredients matched',
  'latin-flan': '0/0 ingredients matched',
};

/// The rail (464 px: the detail page's right column at 1100 px) with the
/// badge under the box, and the phone (335 px: a 375 px phone less its
/// 20 px margins) with the badge above it.
const _layouts = [(464.0, false), (335.0, true)];

RecipeNutrition _nutrition(String slug) => RecipeNutrition.fromJson(
  jsonDecode(_bodies[slug]!) as Map<String, dynamic>,
);

class _Seeded extends NutritionCubit {
  _Seeded(NutritionState seeded)
    : super(NutritionRepository(Dio()), 'test-slug') {
    emit(seeded);
  }
}

/// Mounts the panel [pane] px wide at text [scale]; returns the errors
/// Flutter reported (an overflow among them).
Future<List<FlutterErrorDetails>> _mount(
  WidgetTester tester,
  RecipeNutrition nutrition, {
  required bool isAdmin,
  required double pane,
  required bool badgeFirst,
  double scale = 1,
}) async {
  tester.view.physicalSize = const Size(800, 2000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final reportError = FlutterError.onError;
  final errors = <FlutterErrorDetails>[];
  FlutterError.onError = errors.add;
  // A fresh tree each time: an identical tree never remounts.
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pumpWidget(
    MaterialApp(
      theme: buildMaterialTheme(buildForuiTheme()),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(
          context,
        ).copyWith(textScaler: TextScaler.linear(scale)),
        child: FTheme(data: buildForuiTheme(), child: child!),
      ),
      home: BlocProvider<NutritionCubit>.value(
        value: _Seeded(NutritionState(loading: false, nutrition: nutrition)),
        child: Scaffold(
          body: SingleChildScrollView(
            child: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: pane,
                child: NutritionPanel(
                  isAdmin: isAdmin,
                  badgeFirst: badgeFirst,
                  startExpanded: true,
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pump();
  FlutterError.onError = reportError;
  return errors;
}

/// The lines [text] is drawn on, each as its words (a character's line is
/// the top of its box; a space at a break draws no box of its own line).
List<String> _drawnLines(WidgetTester tester, String text) {
  final paragraph = tester.renderObject<RenderParagraph>(
    find.descendant(of: find.text(text), matching: find.byType(RichText)),
  );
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

/// The box the note is drawn in: the empty state's (panel fill, hairline).
Finder get _box => find.ancestor(
  of: find.text(_heading),
  matching: find.byWidgetPredicate(
    (widget) =>
        widget is Container &&
        widget.decoration is BoxDecoration &&
        (widget.decoration! as BoxDecoration).color == SaltColors.panel,
  ),
);

void main() {
  setUpAll(() async {
    Future<void> load(String family, List<String> assets) async {
      final loader = FontLoader(family);
      for (final asset in assets) {
        loader.addFont(rootBundle.load(asset));
      }
      await loader.load();
    }

    // The app face (the note, the badge), the label's face and Forui's.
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

  test('the rule: the four and the stale Tacos Dorados count nothing; the '
      'three partial 0 g recipes (they need review), Ground Beef Tacos and a '
      'label never computed do not', () {
    expect(
      {for (final slug in _bodies.keys) slug: nothingCounted(_nutrition(slug))},
      {
        'tacos-dorados-crispy-tacos': true,
        'thai-style-grilled-chicken-with-spicy-sweet-and-sour-dipping-sauce':
            true,
        'best-baked-potatoes': true,
        'latin-flan': true,
        'homemade-ricotta-cheese': false,
        'cold-brew-coffee-concentrate': false,
        'sourdough-starter': false,
        'ground-beef-tacos': false,
        'tacos-dorados-crispy-tacos (stale)': true,
      },
    );
    // The server's `{"status": "none"}` body (no row).
    expect(
      nothingCounted(RecipeNutrition.fromJson({'status': 'none'})),
      isFalse,
    );
    // What the three partial ones hold: 0 g and no value, like the four.
    for (final slug in [
      'homemade-ricotta-cheese',
      'cold-brew-coffee-concentrate',
      'sourdough-starter',
    ]) {
      final n = _nutrition(slug);
      expect(
        (n.totalGrams, n.perServing.isEmpty, n.needsReview),
        (0, true, true),
      );
    }
  });

  testWidgets('the four, as member and as admin, rail and phone, at text '
      'scale 1, 1.5 and 2: the note in place of the label, the admin line '
      'for admins only, the grey badge where it stood, no source line; each '
      'sentence whole, on its line count, nothing overflowing', (tester) async {
    final counts = <String, List<int>>{};
    for (final MapEntry(key: slug, value: words) in _four.entries) {
      for (final isAdmin in [false, true]) {
        for (final (pane, phone) in _layouts) {
          for (final scale in [1.0, 1.5, 2.0]) {
            final who = isAdmin ? 'admin' : 'member';
            final at = '$slug $who $pane x$scale';
            final errors = await _mount(
              tester,
              _nutrition(slug),
              isAdmin: isAdmin,
              pane: pane,
              badgeFirst: phone,
              scale: scale,
            );
            expect(errors, isEmpty, reason: at);
            expect(find.text(_heading), findsOneWidget, reason: at);
            expect(find.text(_sentence), findsOneWidget, reason: at);
            expect(
              find.text(_adminLine),
              isAdmin ? findsOneWidget : findsNothing,
              reason: at,
            );
            // No label frame, no source line.
            expect(find.text('Nutrition Facts'), findsNothing, reason: at);
            expect(find.text('Serving size'), findsNothing, reason: at);
            expect(find.text('Calories'), findsNothing, reason: at);
            expect(
              find.textContaining('Computed from USDA FoodData Central'),
              findsNothing,
              reason: at,
            );
            // The badge: its words, grey, an "i", still a tap.
            final badge = tester.widget<SaltBadge>(find.byType(SaltBadge));
            expect(
              (badge.label, badge.tone, badge.icon, badge.onTap != null),
              (words, SaltBadgeTone.neutral, FLucideIcons.info, true),
              reason: at,
            );
            // Its place: above the box on a phone, 10 px under it in the
            // rail; the box spans the pane.
            final box = tester.getRect(_box);
            final pill = tester.getRect(find.byType(SaltBadge));
            expect((box.left, box.width), (0, pane), reason: at);
            expect(
              phone ? box.top - pill.bottom : pill.top - box.bottom,
              10,
              reason: at,
            );
            if (isAdmin) {
              _readAdminLine(tester, box, at);
            }
            // Drawn whole: every line breaks between words.
            final texts = [_heading, _sentence, if (isAdmin) _adminLine];
            final drawn = [for (final text in texts) _drawnLines(tester, text)];
            for (final (i, lines) in drawn.indexed) {
              expect(lines.join(' '), texts[i], reason: '$at: $lines');
            }
            final count = [for (final lines in drawn) lines.length];
            expect(counts['$who $pane x$scale'] ??= count, count, reason: at);
          }
        }
      }
    }
    // The line counts (heading, sentence, admin line) — one table for the
    // four (the note's words do not depend on the recipe).
    expect(counts, _lineCounts);
  });

  testWidgets('a stale label that counted nothing (Tacos Dorados saved, not '
      'recomputed): the yellow banner and, for admins, its Recompute above '
      'it, the note faded as the label is, the badge grey', (tester) async {
    const banner = 'Ingredients changed since this was computed.';
    for (final isAdmin in [false, true]) {
      for (final (pane, phone) in _layouts) {
        final at = '${isAdmin ? 'admin' : 'member'} $pane';
        final errors = await _mount(
          tester,
          _nutrition('tacos-dorados-crispy-tacos (stale)'),
          isAdmin: isAdmin,
          pane: pane,
          badgeFirst: phone,
        );
        expect(errors, isEmpty, reason: at);
        expect(find.text(banner), findsOneWidget, reason: at);
        expect(
          find.text('Recompute'),
          isAdmin ? findsOneWidget : findsNothing,
          reason: at,
        );
        expect(find.text(_heading), findsOneWidget, reason: at);
        expect(find.text(_sentence), findsOneWidget, reason: at);
        expect(
          find.text(_adminLine),
          isAdmin ? findsOneWidget : findsNothing,
          reason: at,
        );
        expect(find.text('Nutrition Facts'), findsNothing, reason: at);
        expect(
          find.textContaining('Computed from USDA FoodData Central'),
          findsNothing,
          reason: at,
        );
        final badge = tester.widget<SaltBadge>(find.byType(SaltBadge));
        expect(
          (badge.label, badge.tone, badge.icon),
          ('5/5 ingredients matched', SaltBadgeTone.neutral, FLucideIcons.info),
          reason: at,
        );
        // Faded as a stale label is.
        expect(
          tester
              .widget<Opacity>(
                find.ancestor(of: _box, matching: find.byType(Opacity)).first,
              )
              .opacity,
          0.55,
          reason: at,
        );
        // The banner above the badge and the box.
        final top = tester.getRect(find.text(banner)).bottom;
        expect(top, lessThan(tester.getRect(_box).top), reason: at);
        expect(
          top,
          lessThan(tester.getRect(find.byType(SaltBadge)).top),
          reason: at,
        );
      }
    }
  });

  testWidgets("Ground Beef Tacos (complete, 20/20) and the three partial 0 g "
      "recipes draw today's label, badge and source line, and no note", (
    tester,
  ) async {
    final today = {
      'ground-beef-tacos': (
        '20/20 ingredients matched · 5\u00A0with\u00A0no\u00A0amount',
        SaltBadgeTone.ok,
        FLucideIcons.circleCheck,
        '230g',
        '401',
        'Computed from USDA FoodData Central. Some amounts use a similar '
            'food’s figures.',
      ),
      'homemade-ricotta-cheese': (
        '0/4 ingredients matched — review',
        SaltBadgeTone.warn,
        FLucideIcons.triangleAlert,
        '1 pound (0g)',
        '—',
        'Computed from USDA FoodData Central',
      ),
      'cold-brew-coffee-concentrate': (
        '2/3 ingredients matched — review · 1\u00A0with\u00A0no\u00A0amount',
        SaltBadgeTone.warn,
        FLucideIcons.triangleAlert,
        '1 batch (0g)',
        '—',
        'Computed from USDA FoodData Central',
      ),
      'sourdough-starter': (
        '1/3 ingredients matched — review',
        SaltBadgeTone.warn,
        FLucideIcons.triangleAlert,
        '1 cup',
        '—',
        'Computed from USDA FoodData Central',
      ),
    };
    for (final MapEntry(key: slug, value: (words, tone, icon, size, kcal, src))
        in today.entries) {
      for (final isAdmin in [false, true]) {
        for (final (pane, phone) in _layouts) {
          final at = '$slug ${isAdmin ? 'admin' : 'member'} $pane';
          final errors = await _mount(
            tester,
            _nutrition(slug),
            isAdmin: isAdmin,
            pane: pane,
            badgeFirst: phone,
          );
          expect(errors, isEmpty, reason: at);
          expect(find.text('Nutrition Facts'), findsOneWidget, reason: at);
          expect(find.text('Serving size'), findsOneWidget, reason: at);
          expect(find.text(size), findsOneWidget, reason: at);
          expect(find.text(kcal), findsOneWidget, reason: at);
          expect(find.text(src), findsOneWidget, reason: at);
          expect(find.text(_heading), findsNothing, reason: at);
          expect(find.text(_sentence), findsNothing, reason: at);
          expect(find.text(_adminLine), findsNothing, reason: at);
          final badge = tester.widget<SaltBadge>(find.byType(SaltBadge));
          expect(
            (badge.label, badge.tone, badge.icon),
            (words, tone, icon),
            reason: at,
          );
        }
      }
    }
  });

  testWidgets('Recipe review on the real response: the new category draws '
      'with no app change — its chip and count, its explanation (neutral), '
      'and the four recipes under it, each with a grey "Nothing to count"', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final server = _ReviewServer();
    await tester.pumpWidget(_reviewApp(server));
    await _land(tester);
    // The unfiltered first page: the chip, its count, enabled.
    expect(find.text('Recipes · 314'), findsOneWidget);
    final chipFinder = find.widgetWithText(StatChip, 'Nothing to count');
    final statChip = tester.widget<StatChip>(chipFinder);
    expect((statChip.count, statChip.enabled), (4, true));
    // Best Baked Potatoes is on that page: its grey badge.
    final tile = find.ancestor(
      of: find.text('Best Baked Potatoes'),
      matching: find.byType(FTile),
    );
    expect(
      tester
          .widgetList<SaltBadge>(
            find.descendant(of: tile, matching: find.byType(SaltBadge)),
          )
          .map((b) => (b.label, b.tone)),
      [('Nothing to count', SaltBadgeTone.neutral)],
    );
    // Its explanation, from the server, on the neutral chip colours.
    await tester.tap(find.bySemanticsLabel('What each category means'));
    await _land(tester);
    expect(
      find.text(
        'Nutrition was computed, but the ingredient list has nothing the '
        'label can count, so the recipe shows no label.',
      ),
      findsOneWidget,
    );
    final helpLabel = find.descendant(
      of: find.byType(FDialog),
      matching: find.text('Nothing to count'),
    );
    final helpChip = tester.widget<Container>(
      find.ancestor(of: helpLabel, matching: find.byType(Container)).first,
    );
    expect(
      (
        (helpChip.decoration! as BoxDecoration).color,
        tester.widget<Text>(helpLabel).style!.color,
      ),
      (SaltColors.chipNeutral, SaltColors.muted),
    );
    await tester.tap(find.text('Got it'));
    await _land(tester);
    // The filter: the four recipes, each with a grey "Nothing to count".
    await tester.tap(chipFinder);
    await _land(tester);
    expect(server.queries.last, 'page=1&limit=50&issue=nothing_to_count');
    for (final title in [
      'Best Baked Potatoes',
      'Latin Flan',
      'Tacos Dorados (Crispy Tacos)',
      'Thai-Style Grilled Chicken with Spicy Sweet-and-Sour Dipping Sauce',
    ]) {
      expect(find.text(title), findsOneWidget, reason: title);
    }
    final badges = tester
        .widgetList<SaltBadge>(find.byType(SaltBadge))
        .where((b) => b.label == 'Nothing to count')
        .toList();
    expect(badges, hasLength(4));
    expect(badges.map((b) => b.tone).toSet(), {SaltBadgeTone.neutral});
  });
}

/// The admin line as the approved mockup draws it (`.empty .a`): 10 px under
/// the sentence a hairline across the box's inner width (the box's 1 px
/// border and 16 px padding inside each edge), 10 px under the hairline its
/// text, across that whole width, centred.
void _readAdminLine(WidgetTester tester, Rect box, String at) {
  final line = find.ancestor(
    of: find.text(_adminLine),
    matching: find.byWidgetPredicate(
      (w) =>
          w is Container &&
          w.decoration ==
              const BoxDecoration(
                border: Border(top: BorderSide(color: SaltColors.hairline)),
              ),
    ),
  );
  // The decorated box inside the container's margin: its top edge is the
  // hairline.
  final rule = tester.getRect(
    find.descendant(of: line, matching: find.byType(DecoratedBox)).first,
  );
  expect(
    rule.top - tester.getRect(find.text(_sentence)).bottom,
    10,
    reason: at,
  );
  expect((rule.left, rule.right), (box.left + 17, box.right - 17), reason: at);
  final text = tester.getRect(find.text(_adminLine));
  // The hairline's 1 px, then 10 px.
  expect(
    (text.top - rule.top, text.left, text.right),
    (11, rule.left, rule.right),
    reason: at,
  );
  expect(
    tester.widget<Text>(find.text(_adminLine)).textAlign,
    TextAlign.center,
    reason: at,
  );
}

/// Lines drawn (heading, sentence, admin line) by viewer, pane and text
/// scale, with the app's real fonts.
const _lineCounts = <String, List<int>>{
  'member 464.0 x1.0': [1, 2],
  'member 464.0 x1.5': [1, 2],
  'member 464.0 x2.0': [1, 3],
  'member 335.0 x1.0': [1, 2],
  'member 335.0 x1.5': [1, 3],
  'member 335.0 x2.0': [1, 4],
  'admin 464.0 x1.0': [1, 2, 2],
  'admin 464.0 x1.5': [1, 2, 2],
  'admin 464.0 x2.0': [1, 3, 3],
  'admin 335.0 x1.0': [1, 2, 2],
  'admin 335.0 x1.5': [1, 3, 4],
  'admin 335.0 x2.0': [1, 4, 5],
};

Future<void> _land(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

class _SignedIn extends AuthCubit {
  _SignedIn() : super(AuthRepository(Dio())) {
    emit(
      const AuthSignedIn(
        AuthUserInfo(
          id: 1,
          username: 'admin',
          role: 'admin',
          mustChangePassword: false,
        ),
      ),
    );
  }
}

/// The server's `GET /api/v1/admin/recipe_review`: the REAL responses of
/// the shipped handler (`recipeReviewHandler`) on a copy of the deployed
/// library with this change (test/fixtures/recipe_review_u1.json, by query:
/// the nav bar's count, the page's first load, the filter). Any other
/// request (the Nutrition matches tab's queue, the tag list) is answered
/// 503 — SYNTHESIZED, stated: a negative path, the other tab not read.
class _ReviewServer implements HttpClientAdapter {
  final Map<String, dynamic> _responses =
      jsonDecode(File('test/fixtures/recipe_review_u1.json').readAsStringSync())
          as Map<String, dynamic>;
  final queries = <String>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final uri = options.uri;
    if (uri.path == '/api/v1/admin/recipe_review') {
      queries.add(uri.query);
      return ResponseBody.fromString(
        jsonEncode(_responses[uri.query]),
        200,
        headers: {
          'content-type': ['application/json'],
        },
      );
    }
    return ResponseBody.fromString(
      jsonEncode({
        'error': {'code': 'unavailable', 'message': 'not in this test'},
      }),
      503,
      headers: {
        'content-type': ['application/json'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

Widget _reviewApp(_ReviewServer server) {
  Dio dio() =>
      Dio(BaseOptions(baseUrl: 'http://test.local'))
        ..httpClientAdapter = server;
  final router = GoRouter(
    routes: [GoRoute(path: '/', builder: (_, _) => const RecipeReviewPage())],
  );
  final forui = buildForuiTheme();
  return MultiRepositoryProvider(
    providers: [
      RepositoryProvider<RecipeRepository>.value(
        value: RecipeRepository(dio: dio()),
      ),
      RepositoryProvider<TagsRepository>.value(value: TagsRepository(dio())),
    ],
    child: BlocProvider<AuthCubit>(
      create: (_) => _SignedIn(),
      child: MaterialApp.router(
        theme: buildMaterialTheme(forui),
        routerConfig: router,
        builder: (context, child) => FTheme(
          data: forui,
          child: FToaster(child: child!),
        ),
      ),
    ),
  );
}

/// The real GET bodies (`nutritionBody`, the shipped handler) of the
/// deployed library as of 2026-12-04 (a copy of it), by slug; the stale one
/// is Tacos Dorados after a save of the ingredient lines of Ground Beef
/// Tacos (the same book page), not yet recomputed. An admin's body and a
/// member's differ only by `computing_job_id`, absent from all nine.
/// `no_amount_count` (2026-12-30) came later: three bodies were given the
/// number the server answers for the recipe now; it answers 0 for the stale
/// one, and that body and the other five stay without the key, as an older
/// server sends them.
const _bodies = <String, String>{
  'tacos-dorados-crispy-tacos':
      r'''{"status":"complete","serving_basis":4,"basis_kind":"per_serving","basis_unit":null,"yield_words":null,"calories_per_serving":null,"per_serving":{},"total_grams":0.0,"matched_count":5,"total_count":5,"low_confidence":0,"no_amount_count":5,"includes":[],"partial":[],"served_with":[],"computed_at":"2026-12-04T10:43:52.632750Z"}''',
  'thai-style-grilled-chicken-with-spicy-sweet-and-sour-dipping-sauce':
      r'''{"status":"complete","serving_basis":4,"basis_kind":"per_serving","basis_unit":null,"yield_words":null,"calories_per_serving":null,"per_serving":{},"total_grams":0.0,"matched_count":1,"total_count":1,"low_confidence":0,"includes":[],"partial":[],"served_with":[],"computed_at":"2026-12-04T10:43:53.681380Z"}''',
  'best-baked-potatoes':
      r'''{"status":"complete","serving_basis":4,"basis_kind":"per_serving","basis_unit":null,"yield_words":null,"calories_per_serving":null,"per_serving":{},"total_grams":0.0,"matched_count":0,"total_count":0,"low_confidence":0,"includes":[],"partial":[],"served_with":[],"computed_at":"2026-12-04T10:43:54.615411Z"}''',
  'latin-flan':
      r'''{"status":"complete","serving_basis":1,"basis_kind":"per_batch","basis_unit":"batch","yield_words":null,"calories_per_serving":null,"per_serving":{},"total_grams":0.0,"matched_count":0,"total_count":0,"low_confidence":0,"includes":[],"partial":[],"served_with":[],"computed_at":"2026-12-04T10:43:56.401782Z"}''',
  'homemade-ricotta-cheese':
      r'''{"status":"partial","serving_basis":2,"basis_kind":"per_serving","basis_unit":"pound","yield_words":"about 2 pounds (4 cups)","calories_per_serving":null,"per_serving":{},"total_grams":0.0,"matched_count":0,"total_count":4,"low_confidence":4,"includes":[],"partial":[],"served_with":[],"computed_at":"2026-12-04T10:43:51.662554Z"}''',
  'cold-brew-coffee-concentrate':
      r'''{"status":"partial","serving_basis":1,"basis_kind":"per_batch","basis_unit":"batch","yield_words":"about 1½ cups","calories_per_serving":null,"per_serving":{},"total_grams":0.0,"matched_count":2,"total_count":3,"low_confidence":1,"no_amount_count":1,"includes":[],"partial":[],"served_with":[],"computed_at":"2026-12-04T10:43:55.237061Z"}''',
  'sourdough-starter':
      r'''{"status":"partial","serving_basis":2,"basis_kind":"per_serving","basis_unit":"cup","yield_words":"about 2 cups","calories_per_serving":null,"per_serving":{},"total_grams":0.0,"matched_count":1,"total_count":3,"low_confidence":2,"includes":[],"partial":[],"served_with":[],"computed_at":"2026-12-04T10:43:55.374790Z"}''',
  'ground-beef-tacos':
      r'''{"status":"complete","serving_basis":4,"basis_kind":"per_serving","basis_unit":null,"yield_words":null,"calories_per_serving":400.52,"per_serving":{"energy":{"label":"Calories","amount":400.52,"unit":"kcal","dv_percent":20.0},"fat":{"label":"Total Fat","amount":23.55,"unit":"g","dv_percent":30.0},"saturated":{"label":"Saturated Fat","amount":8.05,"unit":"g","dv_percent":40.0,"filled_share":0.0006},"trans":{"label":"Trans Fat","amount":0.59,"unit":"g","unread_share":0.1131},"monounsaturated":{"label":"Monounsaturated Fat","amount":8.19,"unit":"g"},"polyunsaturated":{"label":"Polyunsaturated Fat","amount":3.13,"unit":"g"},"cholesterol":{"label":"Cholesterol","amount":74.73,"unit":"mg","dv_percent":25.0},"sodium":{"label":"Sodium","amount":426.17,"unit":"mg","dv_percent":19.0,"filled_share":0.0008},"carbs":{"label":"Total Carbohydrate","amount":24.16,"unit":"g","dv_percent":9.0},"fiber":{"label":"Dietary Fiber","amount":4.32,"unit":"g","dv_percent":15.0},"sugars":{"label":"Total Sugars","amount":3.89,"unit":"g","unread_share":0.0104,"filled_share":0.0054},"protein":{"label":"Protein","amount":24.21,"unit":"g","dv_percent":48.0},"vitamin_d":{"label":"Vitamin D","amount":0.11,"unit":"µg","dv_percent":1.0,"filled_share":1.0},"calcium":{"label":"Calcium","amount":70.56,"unit":"mg","dv_percent":5.0,"filled_share":0.0542},"iron":{"label":"Iron","amount":4.48,"unit":"mg","dv_percent":25.0,"filled_share":0.008},"potassium":{"label":"Potassium","amount":636.97,"unit":"mg","dv_percent":14.0,"filled_share":0.0133},"vitamin_a":{"label":"Vitamin A","amount":70.08,"unit":"µg","dv_percent":8.0},"vitamin_c":{"label":"Vitamin C","amount":4.04,"unit":"mg","dv_percent":4.0},"vitamin_e":{"label":"Vitamin E","amount":2.67,"unit":"mg","dv_percent":18.0},"vitamin_k":{"label":"Vitamin K","amount":10.53,"unit":"µg","dv_percent":9.0},"thiamin_b1":{"label":"Thiamin (B1)","amount":0.08,"unit":"mg","dv_percent":7.0},"riboflavin_b2":{"label":"Riboflavin (B2)","amount":0.09,"unit":"mg","dv_percent":7.0},"niacin_b3":{"label":"Niacin (B3)","amount":1.71,"unit":"mg","dv_percent":11.0},"vitamin_b6":{"label":"Vitamin B6","amount":0.18,"unit":"mg","dv_percent":10.0},"folate_equivalent":{"label":"Folate (DFE)","amount":26.3,"unit":"µg","dv_percent":7.0},"folate_food":{"label":"Folate (food)","amount":16.24,"unit":"µg"},"vitamin_b12":{"label":"Vitamin B12","amount":0.03,"unit":"µg","dv_percent":1.0},"magnesium":{"label":"Magnesium","amount":56.8,"unit":"mg","dv_percent":14.0},"phosphorus":{"label":"Phosphorus","amount":268.49,"unit":"mg","dv_percent":21.0}},"total_grams":920.3,"matched_count":20,"total_count":20,"low_confidence":0,"no_amount_count":5,"includes":[],"partial":[],"served_with":[],"computed_at":"2026-12-04T10:43:58.779702Z"}''',
  'tacos-dorados-crispy-tacos (stale)':
      r'''{"status":"stale","stale_reason":"inputs","serving_basis":4,"basis_kind":"per_serving","basis_unit":null,"yield_words":null,"calories_per_serving":null,"per_serving":{},"total_grams":0.0,"matched_count":5,"total_count":5,"low_confidence":0,"includes":[],"partial":[],"served_with":[],"computed_at":"2026-12-04T10:43:52.632750Z"}''',
};
