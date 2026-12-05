// The Recipe review detail line (the approved mockup
// .claude/diag/2026-12-04/mockups/review-detail-line.html, option A; the
// owner's ruling of 2026-12-04, "all recommended"): each problem is its own
// row in the tile — the chip, then the server's `detail` in grey beside it,
// in the server's order; every category shows its detail; a long detail
// wraps under its own first word and is never cut.
//
// Every row is a REAL row of the shipped handler's report
// (`recipeReviewHandler`, a copy of the library, 2026-12-04), copied
// verbatim. The first page is COMPOSED — seven real rows in the report's
// order under the real `total` and `categories` of
// test/fixtures/recipe_review_u1.json; the server never sends this page.
// The nav bar's count and the "Nothing to count" filter are that fixture's
// real responses. No library recipe has a No nutrition data, Extraction
// warnings or Servings disagree row: none is drawn (a limit, not a
// fabricated row). MUST run with the app's real fonts: the line counts read
// here are the words'.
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
import 'package:salt_app/core/api/recipe_repository.dart';
import 'package:salt_app/core/api/tags_repository.dart';
import 'package:salt_app/core/theme/salt_theme.dart';
import 'package:salt_app/core/widgets/salt_badge.dart';
import 'package:salt_app/core/widgets/stat_chip.dart';
import 'package:salt_app/features/admin/recipe_review_page.dart';
import 'package:salt_app/features/auth/auth_cubit.dart';

/// The report's rows at its indexes 11, 15, 26, 163, 172, 285 and 295.
const _rows = [
  r'''{"id":"atk-tv-2023-0609-barbecued-pulled-pork","slug":"barbecued-pulled-pork","title":"Barbecued Pulled Pork","source":"the-complete-americas-test-kitchen-tv-show-cookbook-2001-2023","issues":[{"check":"incomplete_nutrition","label":"Incomplete nutrition","detail":"4 / 5 matched"}]}''',
  r'''{"id":"atk-tv-2023-0690-best-baked-potatoes","slug":"best-baked-potatoes","title":"Best Baked Potatoes","source":"the-complete-americas-test-kitchen-tv-show-cookbook-2001-2023","issues":[{"check":"nothing_to_count","label":"Nothing to count","detail":"no ingredient lines"}]}''',
  r'''{"id":"atk-tv-2023-0681-blanched-green-beans","slug":"blanched-green-beans","title":"Blanched Green Beans","source":"the-complete-americas-test-kitchen-tv-show-cookbook-2001-2023","issues":[{"check":"no_instructions","label":"No instructions","detail":"no method steps"}]}''',
  r'''{"id":"atk-tv-2023-0929-latin-flan","slug":"latin-flan","title":"Latin Flan","source":"the-complete-americas-test-kitchen-tv-show-cookbook-2001-2023","issues":[{"check":"no_instructions","label":"No instructions","detail":"no method steps"},{"check":"nothing_to_count","label":"Nothing to count","detail":"no ingredient lines"},{"check":"no_servings","label":"No servings","detail":"no serving count — per-serving nutrition can’t be computed"}]}''',
  r'''{"id":"atk-tv-2023-0661-mechouia-tunisian-style-grilled-vegetables","slug":"mechouia-tunisian-style-grilled-vegetables","title":"Mechouia (Tunisian-Style Grilled Vegetables)","source":"the-complete-americas-test-kitchen-tv-show-cookbook-2001-2023","issues":[{"check":"unparsed_ingredients","label":"Unparsed ingredients","detail":"“2 tablespoons juice”"},{"check":"incomplete_nutrition","label":"Incomplete nutrition","detail":"18 / 19 matched"}]}''',
  r'''{"id":"atk-tv-2023-0478-tacos-dorados-crispy-tacos","slug":"tacos-dorados-crispy-tacos","title":"Tacos Dorados (Crispy Tacos)","source":"the-complete-americas-test-kitchen-tv-show-cookbook-2001-2023","issues":[{"check":"nothing_to_count","label":"Nothing to count","detail":"5 lines, nothing counted"}]}''',
  r'''{"id":"atk-tv-2023-0385-thin-crust-whole-wheat-pizza-with-garlic-oil-three-cheeses-and-basil","slug":"thin-crust-whole-wheat-pizza-with-garlic-oil-three-cheeses-and-basil","title":"Thin-Crust Whole-Wheat Pizza with Garlic Oil, Three Cheeses, and Basil","source":"the-complete-americas-test-kitchen-tv-show-cookbook-2001-2023","issues":[{"check":"no_servings","label":"No servings","detail":"no serving count — per-serving nutrition can’t be computed"}]}''',
];

const _noServings =
    'no serving count — per-serving nutrition can’t be computed';
const _pizza =
    'Thin-Crust Whole-Wheat Pizza with Garlic Oil, Three Cheeses, and Basil';

/// (title, [(label, detail)]) of each row, in the report's order.
List<(String, List<(String, String)>)> _expected(List<Object?> items) => [
  for (final item in items.cast<Map<String, dynamic>>())
    (
      item['title'] as String,
      [
        for (final issue in item['issues'] as List)
          ((issue as Map)['label'] as String, issue['detail'] as String),
      ],
    ),
];

void main() {
  setUpAll(() async {
    Future<void> load(String family, List<String> assets) async {
      final loader = FontLoader(family);
      for (final asset in assets) {
        loader.addFont(rootBundle.load(asset));
      }
      await loader.load();
    }

    // The app face, its fallback, and Forui's (the tile's title, subtitle).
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

  testWidgets('each problem is its own row: its chip, then its own detail '
      '8 px to the chip\'s right, its first line level with the chip, the '
      'rows in the server\'s order (1200 and 375 px)', (tester) async {
    for (final width in [1200.0, 375.0]) {
      await _pump(tester, width: width);
      final expected = _expected(_rows.map(jsonDecode).toList());
      expect(expected, hasLength(7));
      for (final (title, issues) in expected) {
        final rows = _readRows(tester, title);
        final at = '$width · $title';
        expect([for (final r in rows) (r.label, r.detail)], issues, reason: at);
        for (final r in rows) {
          final tile = find.ancestor(
            of: find.text(title),
            matching: find.byType(FTile),
          );
          final chipLabel = _baseline(
            tester,
            find.descendant(
              of: find.descendant(of: tile, matching: find.byType(SaltBadge)),
              matching: find.text(r.label),
            ),
          );
          final detail = _baseline(
            tester,
            find.descendant(of: tile, matching: find.text(r.detail!)),
          );
          expect(
            (r.text!.left - r.chip.right, detail - chipLabel),
            (8, 0),
            reason: '$at · ${r.label}',
          );
        }
      }
    }
  });

  testWidgets('the 58-character "No servings" detail wraps at 375 px — '
      'whole, its second line under its own first word — and is one line '
      'at 1200 px', (tester) async {
    for (final (width, wraps) in [(375.0, true), (1200.0, false)]) {
      await _pump(tester, width: width);
      for (final title in ['Latin Flan', _pizza]) {
        final at = '$width · $title';
        final lines = _layout(tester, title, _noServings);
        final chip = _readRows(tester, title).last;
        expect(chip.label, 'No servings', reason: at);
        expect(
          (lines.tops.length > 1, lines.lastWord, lines.exceeded),
          (wraps, true, false),
          reason: at,
        );
        // Every line starts where the first does: 8 px right of the chip.
        expect(lines.lefts.toSet(), {chip.chip.right + 8}, reason: at);
      }
    }
  });

  testWidgets('real fonts, text scale 1 / 1.5 / 2 / 3 at 320, 375 and 1200 '
      'px: no overflow in a tile, no exception, every detail whole and '
      'beside its own chip (no word broken up to x1.5), every chip label '
      'whole', (tester) async {
    final expected = _expected(_rows.map(jsonDecode).toList());
    for (final width in [320.0, 375.0, 1200.0]) {
      for (final scale in [1.0, 1.5, 2.0, 3.0]) {
        await _pump(tester, width: width, scale: scale);
        final at = '$width x$scale';
        // The one overflow on the page in these frames is TODAY's heading
        // ("Recipe review" and its help button, not a tile) at phone width
        // from x2 (3e758bd draws it too); no row inside a tile overflows,
        // and nothing else throws.
        final error = tester.takeException();
        expect(
          (
            error?.toString().contains('A RenderFlex overflowed'),
            _overflows(tester).join(', '),
          ),
          width < 1200 && scale >= 2 ? (true, 'outside a tile') : (null, ''),
          reason: at,
        );
        for (final (title, issues) in expected) {
          final rows = _readRows(tester, title);
          expect(
            [for (final r in rows) (r.label, r.detail)],
            issues,
            reason: '$at · $title',
          );
          // A chip is never cut: its label's last word is painted. At x1 it
          // is one line, as in the chip strip it replaced; a chip that
          // wraps keeps at least half its row beside the gap.
          for (final r in rows) {
            final lines = _layout(tester, title, r.label);
            expect(
              (
                lines.lastWord,
                lines.exceeded,
                scale == 1 && lines.tops.length > 1,
                lines.tops.length > 1 &&
                    r.chip.width < (r.rowWidth - 8) / 2 - 0.01,
              ),
              (true, false, false, false),
              reason: '$at · $title · chip ${r.label}',
            );
          }
          for (final (_, detail) in issues) {
            final lines = _layout(tester, title, detail);
            expect(
              (lines.lastWord, lines.exceeded, lines.lefts.toSet().length),
              (true, false, 1),
              reason: '$at · $title · $detail',
            );
            // A chip that needs the room wraps so its detail's words stay
            // whole. (From x2 at phone width a word can be wider than half
            // the row and breaks: docs/KNOWN-GAPS.md.)
            if (scale <= 1.5) {
              expect(
                _brokenWords(tester, title, detail),
                0,
                reason: '$at · $title · $detail',
              );
            }
          }
        }
      }
    }
  });

  testWidgets('a press on the tile — its title or a detail — still opens the '
      'recipe', (tester) async {
    for (final (tap, slug) in [
      ('Latin Flan', 'latin-flan'),
      (_noServings, 'latin-flan'),
      ('18 / 19 matched', 'mechouia-tunisian-style-grilled-vegetables'),
    ]) {
      await _pump(tester, width: 1200);
      await tester.tap(find.text(tap).first);
      await _land(tester);
      await _land(tester);
      expect(find.text('opened $slug'), findsOneWidget, reason: tap);
    }
  });

  testWidgets('the "Nothing to count" filter: its four recipes, each with '
      'its own details, at 1200 and 375 px', (tester) async {
    const filter = 'page=1&limit=50&issue=nothing_to_count';
    for (final width in [1200.0, 375.0]) {
      final server = await _pump(tester, width: width);
      await tester.tap(find.widgetWithText(StatChip, 'Nothing to count'));
      await _land(tester);
      expect(server.queries.last, filter);
      final expected = _expected(server.body(filter)['items'] as List);
      // The four, and the words their "Nothing to count" chip carries.
      expect(
        [
          for (final (title, issues) in expected)
            for (final (label, detail) in issues)
              if (label == 'Nothing to count') (title, detail),
        ],
        [
          ('Best Baked Potatoes', 'no ingredient lines'),
          ('Latin Flan', 'no ingredient lines'),
          ('Tacos Dorados (Crispy Tacos)', '5 lines, nothing counted'),
          (
            'Thai-Style Grilled Chicken with Spicy Sweet-and-Sour Dipping '
                'Sauce',
            '1 line, nothing counted',
          ),
        ],
      );
      expect(find.byType(FTile), findsNWidgets(4), reason: '$width');
      for (final (title, issues) in expected) {
        expect(
          [for (final r in _readRows(tester, title)) (r.label, r.detail)],
          issues,
          reason: '$width · $title',
        );
      }
    }
  });
}

/// One drawn problem row of a tile: its chip, its detail (null = none
/// drawn in the chip's row) and where each sits.
typedef _Row = ({
  String label,
  String? detail,
  Rect chip,
  Rect? text,
  double rowWidth,
});

/// The tile titled [title]: one entry per chip, top to bottom, with the
/// text drawn in the chip's own Row beside it.
List<_Row> _readRows(WidgetTester tester, String title) {
  final tile = find.ancestor(
    of: find.text(title),
    matching: find.byType(FTile),
  );
  final rows = <_Row>[];
  for (final badge in tester.widgetList<SaltBadge>(
    find.descendant(of: tile, matching: find.byType(SaltBadge)),
  )) {
    final chip = find.byWidget(badge);
    final row = find.ancestor(of: chip, matching: find.byType(Row)).first;
    final inChip = find
        .descendant(of: chip, matching: find.byType(Text))
        .evaluate()
        .toSet();
    final texts = find
        .descendant(of: row, matching: find.byType(Text))
        .evaluate()
        .where((e) => !inChip.contains(e))
        .toList();
    expect(texts.length, lessThan(2), reason: '$title · ${badge.label}');
    final text = texts.isEmpty ? null : texts.single;
    rows.add((
      label: badge.label,
      rowWidth: tester.getSize(row).width,
      detail: text == null ? null : (text.widget as Text).data,
      chip: tester.getRect(chip),
      text: text == null
          ? null
          : tester.getRect(find.byElementPredicate((e) => identical(e, text))),
    ));
  }
  return rows..sort((a, b) => a.chip.top.compareTo(b.chip.top));
}

/// How [detail] (a detail or a chip label inside the tile titled [title])
/// is laid out: its lines' global left edges and tops, whether its last
/// word has a painted box, and whether the paragraph ran out of lines.
({List<double> lefts, List<double> tops, bool lastWord, bool exceeded}) _layout(
  WidgetTester tester,
  String title,
  String detail,
) {
  final finder = find.descendant(
    of: find.ancestor(of: find.text(title), matching: find.byType(FTile)),
    matching: find.text(detail),
  );
  final paragraph = tester.renderObject<RenderParagraph>(finder);
  final origin = tester.getTopLeft(finder);
  final boxes = paragraph.getBoxesForSelection(
    TextSelection(baseOffset: 0, extentOffset: detail.length),
  );
  // A line = the boxes that share a top.
  final byTop = <double, double>{};
  for (final box in boxes) {
    final top = box.top.roundToDouble();
    byTop[top] = byTop.containsKey(top)
        ? (byTop[top]! < box.left ? byTop[top]! : box.left)
        : box.left;
  }
  final tops = byTop.keys.toList()..sort();
  final lastWord = paragraph.getBoxesForSelection(
    TextSelection(
      baseOffset: detail.lastIndexOf(' ') + 1,
      extentOffset: detail.length,
    ),
  );
  return (
    lefts: [for (final top in tops) origin.dx + byTop[top]!],
    tops: [for (final top in tops) origin.dy + top],
    lastWord: lastWord.isNotEmpty && lastWord.last.right > lastWord.last.left,
    exceeded: paragraph.didExceedMaxLines,
  );
}

/// How many of [detail]'s line breaks fall inside a word (not after a
/// space, a hyphen "-" or an em dash "—", nor before a space).
int _brokenWords(WidgetTester tester, String title, String detail) {
  final paragraph = tester.renderObject<RenderParagraph>(
    find.descendant(
      of: find.ancestor(of: find.text(title), matching: find.byType(FTile)),
      matching: find.text(detail),
    ),
  );
  double? topOf(int i) => paragraph
      .getBoxesForSelection(TextSelection(baseOffset: i, extentOffset: i + 1))
      .firstOrNull
      ?.top
      .roundToDouble();
  var broken = 0;
  for (var i = 1; i < detail.length; i++) {
    final before = topOf(i - 1), here = topOf(i);
    if (before != null &&
        here != null &&
        here != before &&
        !' -—'.contains(detail[i - 1]) &&
        detail[i] != ' ') {
      broken++;
    }
  }
  return broken;
}

/// Every horizontal flex whose children are wider than it, by where it is:
/// inside a tile or outside one.
List<String> _overflows(WidgetTester tester) {
  final found = <String>[];
  void walk(RenderObject object) {
    if (object is RenderFlex && object.direction == Axis.horizontal) {
      var children = 0.0;
      object.visitChildren((c) => children += (c as RenderBox).size.width);
      if (children > object.size.width + 0.01) {
        final element = (object.debugCreator! as DebugCreator).element;
        found.add(
          element.findAncestorWidgetOfExactType<FTile>() == null
              ? 'outside a tile'
              : 'inside a tile',
        );
      }
    }
    object.visitChildren(walk);
  }

  tester.binding.renderViews.forEach(walk);
  return found;
}

/// The global y of the first line's alphabetic baseline of the Text
/// [finder] finds.
double _baseline(WidgetTester tester, Finder finder) {
  final paragraph = tester.renderObject<RenderParagraph>(
    find.descendant(of: finder, matching: find.byType(RichText)),
  );
  return tester.getTopLeft(finder).dy +
      paragraph.getDryBaseline(paragraph.constraints, TextBaseline.alphabetic)!;
}

Future<void> _land(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

Future<_ReviewServer> _pump(
  WidgetTester tester, {
  required double width,
  double scale = 1,
}) async {
  tester.view.physicalSize = Size(width, 2400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final server = _ReviewServer();
  // A fresh tree per frame: an identical tree would not remount.
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pumpWidget(_reviewApp(server, scale));
  await _land(tester);
  return server;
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

/// The server's `GET /api/v1/admin/recipe_review`: the fixture's real
/// responses (the nav bar's count, the filter), and for the first page the
/// fixture's real `total` and `categories` over the seven rows above
/// (COMPOSED, stated). Any other request (the Nutrition matches tab's
/// queue, the tag list) is answered 503 — SYNTHESIZED, stated: a negative
/// path, the other tab not read.
class _ReviewServer implements HttpClientAdapter {
  final Map<String, dynamic> _responses =
      jsonDecode(File('test/fixtures/recipe_review_u1.json').readAsStringSync())
          as Map<String, dynamic>;
  final queries = <String>[];

  Map<String, dynamic> body(String query) => query == 'page=1&limit=50'
      ? {
          ...(_responses[query] as Map<String, dynamic>),
          'items': [for (final row in _rows) jsonDecode(row)],
        }
      : _responses[query] as Map<String, dynamic>;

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
        jsonEncode(body(uri.query)),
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

Widget _reviewApp(_ReviewServer server, double scale) {
  Dio dio() =>
      Dio(BaseOptions(baseUrl: 'http://test.local'))
        ..httpClientAdapter = server;
  final router = GoRouter(
    routes: [
      GoRoute(path: '/', builder: (_, _) => const RecipeReviewPage()),
      GoRoute(
        path: '/r/:slug',
        builder: (_, state) => Text('opened ${state.pathParameters['slug']}'),
      ),
    ],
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
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(scale)),
          child: FTheme(
            data: forui,
            child: FToaster(child: child!),
          ),
        ),
      ),
    ),
  );
}
