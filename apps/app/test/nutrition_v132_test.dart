// v132 (batch PB3 — the label-line marks the owner approved on 2026-11-23,
// docs/mockups/label-line-marks.html: 1A, 2A, 3A, 4A, 5A): the app's
// `labelMarkStrings` and the label drawing it. A line whose `unread_share`
// is at least a quarter is marked — "≥" before its printed amount, or "not
// known" with no % where that amount prints as zero; the footnote gains S3 /
// S4; the line under the label is S5 when any line borrows a similar food's
// figure (`filled_share` above 0), else today's S6 (since v140, 2026-12-11:
// only a line that prints a number counts, not a "not known" one, the
// owner's ruling); a "≥" line speaks
// "{name}, at least {amount} {unit word}". Every body is a real GET body the
// v132 server builds on the replay snapshot (SNAPW2): test/fixtures/
// nutrition_v132_bodies.json (the per_serving lines the label draws), the
// owner gate's test/fixtures/nutrition_v132_missing_line.json (six bodies:
// one for each of the five sets of label lines a body of the replayed
// library lacks — three stored, two after a person's decision in the
// gate's probe — and chraime#Tabil's stored body, which lacks a line
// beside a marked one; cut the same way — homemade-ricotta-cheese's keeps
// its three counts, 0 of 4 matched and 4 low-confidence, as the deployed
// library's GET gives them: since 2026-12-04, the approved mockup
// docs/mockups/u1-nothing-counted.html, a 0 g label that needs no review
// draws "Nothing to count", and a cut body read 0/0), or a contract golden.
// SYNTHESIZED, each stated: A2's body at exactly 0.25 (no
// share on disk is 0.2500), A3's 0-dp body (no marked 0-dp line on disk
// prints 0 above 0 mg) and the batch's A6's older server's body (the share
// keys removed).
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forui/forui.dart';

import 'package:salt_app/core/api/nutrition_repository.dart';
import 'package:salt_app/core/theme/salt_theme.dart';
import 'package:salt_app/features/nutrition/nutrition_cubit.dart';
import 'package:salt_app/features/nutrition/nutrition_label.dart';

// The page's strings, byte for byte, written here (never read from the lib).
const _ge =
    '≥ Some ingredients list no amount of this nutrient, so the real amount '
    'may be higher.';
const _nk =
    'not known: too many ingredients list no amount of this nutrient to give '
    'one.';
const _s5 =
    'Computed from USDA FoodData Central. Some amounts use a similar '
    'food’s figures.';
const _s6 = 'Computed from USDA FoodData Central';

// The page's line names in the label's order, written here (never read from
// the lib).
const _names = {
  'fat': 'Total Fat',
  'saturated': 'Saturated Fat',
  'trans': 'Trans Fat',
  'cholesterol': 'Cholesterol',
  'sodium': 'Sodium',
  'carbs': 'Total Carbohydrate',
  'fiber': 'Dietary Fiber',
  'sugars': 'Total Sugars',
  'protein': 'Protein',
  'vitamin_d': 'Vitamin D',
  'calcium': 'Calcium',
  'iron': 'Iron',
  'potassium': 'Potassium',
};

/// A1: the approved page's eight labels as the v131 tip prints them — each
/// line's amount and %, then the footnote lines and the source line (S3 /
/// S4 as _ge / _nk, S5 / S6 as _s5 / _s6). our-favorite-chili's Sodium
/// reads '928mg' '40%' where the page prints '346mg' '15%': P9b's salt row
/// (our-favorite-chili|0, 9.0199236 g on 173468) moved that cell since the
/// page was measured — the DATA, accepted by the kit's page_moved.tsv.
const Map<String, (Map<String, (String, String)>, List<String>, String)> _page =
    {
      'best-beef-stew': (
        {
          'fat': ('42.2g', '54%'),
          'saturated': ('16.3g', '81%'),
          'trans': ('2.1g', ''),
          'cholesterol': ('205mg', '68%'),
          'sodium': ('435mg', '19%'),
          'carbs': ('31.9g', '12%'),
          'fiber': ('4.8g', '17%'),
          'sugars': ('7.0g', ''),
          'protein': ('65.5g', '131%'),
          'vitamin_d': ('0.3µg', '2%'),
          'calcium': ('107mg', '8%'),
          'iron': ('8.3mg', '46%'),
          'potassium': ('1728mg', '37%'),
        },
        [],
        _s5,
      ),
      'vietnamese-beef-pho': (
        {
          'fat': ('14.3g', '18%'),
          'saturated': ('6.2g', '31%'),
          'trans': ('0.8g', ''),
          'cholesterol': ('65mg', '22%'),
          'sodium': ('3236mg', '141%'),
          'carbs': ('99.4g', '36%'),
          'fiber': ('3.1g', '11%'),
          'sugars': ('11.9g', ''),
          'protein': ('40.2g', '80%'),
          'vitamin_d': ('0.1µg', '1%'),
          'calcium': ('72mg', '6%'),
          'iron': ('3.4mg', '19%'),
          'potassium': ('731mg', '16%'),
        },
        [],
        _s5,
      ),
      'best-ground-beef-chili': (
        {
          'fat': ('21.6g', '28%'),
          'saturated': ('7.1g', '35%'),
          'trans': ('1.0g', ''),
          'cholesterol': ('77mg', '26%'),
          'sodium': ('877mg', '38%'),
          'carbs': ('24.6g', '9%'),
          'fiber': ('7.2g', '26%'),
          'sugars': ('≥4.1g', ''),
          'protein': ('26.7g', '53%'),
          'vitamin_d': ('0.1µg', '1%'),
          'calcium': ('96mg', '7%'),
          'iron': ('6.8mg', '38%'),
          'potassium': ('1010mg', '22%'),
        },
        [_ge],
        _s5,
      ),
      'paella': (
        {
          'fat': ('23.9g', '31%'),
          'saturated': ('6.1g', '31%'),
          'trans': ('not known', ''),
          'cholesterol': ('242mg', '81%'),
          'sodium': ('1006mg', '44%'),
          'carbs': ('65.1g', '24%'),
          'fiber': ('4.1g', '15%'),
          'sugars': ('≥4.1g', ''),
          'protein': ('49.5g', '99%'),
          'vitamin_d': ('0.6µg', '3%'),
          'calcium': ('115mg', '9%'),
          'iron': ('4.8mg', '27%'),
          'potassium': ('1057mg', '23%'),
        },
        [_ge, _nk],
        _s5,
      ),
      'classic-chicken-noodle-soup': (
        {
          'fat': ('7.4g', '10%'),
          'saturated': ('2.0g', '10%'),
          'trans': ('not known', ''),
          'cholesterol': ('53mg', '18%'),
          'sodium': ('839mg', '37%'),
          'carbs': ('13.3g', '5%'),
          'fiber': ('1.4g', '5%'),
          'sugars': ('2.0g', ''),
          'protein': ('13.7g', '28%'),
          'vitamin_d': ('0.3µg', '2%'),
          'calcium': ('26mg', '2%'),
          'iron': ('1.4mg', '8%'),
          'potassium': ('255mg', '5%'),
        },
        [_nk],
        _s5,
      ),
      'our-favorite-chili': (
        {
          'fat': ('31.4g', '40%'),
          'saturated': ('10.6g', '53%'),
          'trans': ('≥0.9g', ''),
          'cholesterol': ('180mg', '60%'),
          'sodium': ('928mg', '40%'),
          'carbs': ('47.4g', '17%'),
          'fiber': ('12.5g', '45%'),
          'sugars': ('7.9g', ''),
          'protein': ('67.6g', '135%'),
          'vitamin_d': ('0.3µg', '1%'),
          'calcium': ('152mg', '12%'),
          'iron': ('12.3mg', '68%'),
          'potassium': ('2146mg', '46%'),
        },
        [_ge],
        _s5,
      ),
      'classic-banana-bread': (
        {
          'fat': ('200.8g', '258%'),
          'saturated': ('58.4g', '292%'),
          'trans': ('≥2.8g', ''),
          'cholesterol': ('603mg', '201%'),
          'sodium': ('2283mg', '99%'),
          'carbs': ('459.9g', '167%'),
          'fiber': ('22.1g', '79%'),
          'sugars': ('212.8g', ''),
          'protein': ('78.9g', '158%'),
          'vitamin_d': ('2.9µg', '15%'),
          'calcium': ('369mg', '28%'),
          'iron': ('20.8mg', '115%'),
          'potassium': ('2487mg', '53%'),
        },
        [_ge],
        _s5,
      ),
      'peruvian-roast-chicken-with-garlic-and-lime': (
        {
          'fat': ('142.6g', '183%'),
          'saturated': ('27.4g', '137%'),
          'trans': ('≥0.3g', ''),
          'cholesterol': ('327mg', '109%'),
          'sodium': ('2837mg', '123%'),
          'carbs': ('12.9g', '5%'),
          'fiber': ('2.3g', '8%'),
          'sugars': ('5.3g', ''),
          'protein': ('67.9g', '136%'),
          'vitamin_d': ('1.1µg', '6%'),
          'calcium': ('115mg', '9%'),
          'iron': ('6.3mg', '35%'),
          'potassium': ('873mg', '19%'),
        },
        [_ge],
        _s5,
      ),
    };

/// A10: the owner gate's six bodies that lack label lines, as the label
/// prints them — each HELD line's amount and %, then the footnote lines and
/// the source line — written here from the page's rule (never read from the
/// lib). A line a body does not hold is not in its map.
const Map<String, (Map<String, (String, String)>, List<String>, String)>
_lacking = {
  'pan-seared-salmon-steaks': (
    {
      'fat': ('35.5g', '46%'),
      'saturated': ('7.3g', '37%'),
      'cholesterol': ('135mg', '45%'),
      'sodium': ('161mg', '7%'),
      'carbs': ('0.0g', '0%'),
      'fiber': ('0.0g', '0%'),
      'sugars': ('0.0g', ''),
      'protein': ('52.1g', '104%'),
      'vitamin_d': ('28.1µg', '140%'),
      'calcium': ('20mg', '2%'),
      'iron': ('0.9mg', '5%'),
      'potassium': ('929mg', '20%'),
    },
    [],
    _s6,
  ),
  'grilled-steak-tips': (
    {
      'fat': ('21.6g', '28%'),
      'saturated': ('7.9g', '40%'),
      'cholesterol': ('154mg', '51%'),
      'sodium': ('116mg', '5%'),
      'carbs': ('0.0g', '0%'),
      'fiber': ('0.0g', '0%'),
      'sugars': ('0.0g', ''),
      'protein': ('46.7g', '93%'),
      'calcium': ('57mg', '4%'),
      'iron': ('3.3mg', '19%'),
      'potassium': ('710mg', '15%'),
    },
    [],
    _s6,
  ),
  'creamy-mushroom-soup#Sautéed Wild Mushrooms|0|skip': (
    {
      'fat': ('0.4g', '1%'),
      'trans': ('0.0g', ''),
      'sodium': ('2mg', '0%'),
      'carbs': ('18.5g', '7%'),
      'fiber': ('9.4g', '34%'),
      'sugars': ('5.4g', ''),
      'protein': ('5.5g', '11%'),
      'vitamin_d': ('0.1µg', '1%'),
      'calcium': ('2mg', '0%'),
      'iron': ('0.3mg', '2%'),
      'potassium': ('551mg', '12%'),
    },
    [],
    _s5,
  ),
  'cold-brew-coffee-concentrate|0|confirm': (
    {
      'fat': ('2.6g', '3%'),
      'fiber': ('11.0g', '39%'),
      'protein': ('65.1g', '130%'),
      'calcium': ('492mg', '38%'),
      'iron': ('16.0mg', '89%'),
      'potassium': ('3802mg', '81%'),
    },
    [],
    _s6,
  ),
  'homemade-ricotta-cheese': ({}, [], _s6),
  'chraime#Tabil': (
    {
      'fat': ('8.0g', '10%'),
      'saturated': ('0.4g', '2%'),
      'cholesterol': ('0mg', '0%'),
      'sodium': ('26mg', '1%'),
      'carbs': ('22.9g', '8%'),
      'fiber': ('15.1g', '54%'),
      'sugars': ('≥0.3g', ''),
      'protein': ('7.5g', '15%'),
      'vitamin_d': ('0.0µg', '0%'),
      'calcium': ('340mg', '26%'),
      'iron': ('12.5mg', '69%'),
      'potassium': ('642mg', '14%'),
    },
    [_ge],
    _s6,
  ),
};

/// A10: the one sentence those six bodies speak.
const _lackingSpoken = {
  'chraime#Tabil': {'sugars': 'Total Sugars, at least 0.3 grams'},
};

/// The regulation label's row styles, written here: a line's indent (steps of
/// 14 px) and whether its name is bold (its amount never is). Only the word
/// "Trans" is italic.
const _rowStyle = {
  'fat': (0, true),
  'saturated': (1, false),
  'trans': (1, false),
  'cholesterol': (0, true),
  'sodium': (0, true),
  'carbs': (0, true),
  'fiber': (1, false),
  'sugars': (1, false),
  'protein': (0, true),
  'vitamin_d': (0, false),
  'calcium': (0, false),
  'iron': (0, false),
  'potassium': (0, false),
};

// The label's two fixed lines around its rows, written here.
const _dvHeading = '% Daily Value*';
const _dvNote =
    '* The % Daily Value tells you how much a nutrient in a serving '
    'contributes to a daily diet. 2,000 calories a day is used for general '
    'nutrition advice.';

final Map<String, dynamic> _bodies =
    jsonDecode(
          File('test/fixtures/nutrition_v132_bodies.json').readAsStringSync(),
        )
        as Map<String, dynamic>;

RecipeNutrition _nutrition(String slug) =>
    RecipeNutrition.fromJson(_bodies[slug] as Map<String, dynamic>);

/// [slug]'s body with [key]'s per_serving entry replaced by [entry].
RecipeNutrition _with(String slug, String key, Map<String, Object?> entry) {
  final body = jsonDecode(jsonEncode(_bodies[slug])) as Map<String, dynamic>;
  (body['per_serving'] as Map<String, dynamic>)[key] = entry;
  return RecipeNutrition.fromJson(body);
}

class _Seeded extends NutritionCubit {
  _Seeded(NutritionState seeded)
    : super(NutritionRepository(Dio()), 'test-slug') {
    emit(seeded);
  }
}

Future<void> _pump(
  WidgetTester tester,
  RecipeNutrition nutrition, {
  bool startExpanded = true,
}) => tester.pumpWidget(
  MaterialApp(
    theme: buildMaterialTheme(buildForuiTheme()),
    home: FTheme(
      data: buildForuiTheme(),
      child: BlocProvider<NutritionCubit>.value(
        value: _Seeded(NutritionState(loading: false, nutrition: nutrition)),
        child: Scaffold(
          body: SingleChildScrollView(
            child: NutritionPanel(isAdmin: false, startExpanded: startExpanded),
          ),
        ),
      ),
    ),
  ),
);

String _plain(Text text) => text.data ?? text.textSpan!.toPlainText();

/// Every text the panel draws, in the order it draws them.
List<String> _texts(WidgetTester tester) => [
  for (final text in tester.widgetList<Text>(
    find.descendant(
      of: find.byType(NutritionPanel),
      matching: find.byType(Text),
    ),
  ))
    _plain(text),
];

/// The label row that draws [line] (`<name> <amount>`), AS DRAWN: its texts
/// (the line, then its % cell), its indent in px, and the parts of the line
/// drawn bold and drawn italic — every piece of the line's span read with
/// its own style merged over its parents'.
({List<String> texts, double indent, String bold, String italic}) _rowOf(
  WidgetTester tester,
  String line,
) {
  final row = find
      .ancestor(
        of: find.text(line, findRichText: true),
        matching: find.byType(Row),
      )
      .first;
  final texts = tester
      .widgetList<Text>(find.descendant(of: row, matching: find.byType(Text)))
      .toList();
  final shell = tester.widget<Container>(
    find.ancestor(of: row, matching: find.byType(Container)).first,
  );
  final pieces = <(String, TextStyle)>[];
  void walk(InlineSpan span, TextStyle inherited) {
    if (span is! TextSpan) return;
    final style = inherited.merge(span.style);
    if (span.text case final text?) pieces.add((text, style));
    for (final child in span.children ?? const <InlineSpan>[]) {
      walk(child, style);
    }
  }

  walk(texts.first.textSpan!, const TextStyle());
  String drawn(bool Function(TextStyle) test) =>
      pieces.where((piece) => test(piece.$2)).map((piece) => piece.$1).join();
  return (
    texts: texts.map(_plain).toList(),
    indent: (shell.padding! as EdgeInsets).left,
    bold: drawn((style) => style.fontWeight == FontWeight.w700),
    italic: drawn((style) => style.fontStyle == FontStyle.italic),
  );
}

void main() {
  test(
    'A1 the eight page labels: every line amount and %, the footnote '
    'lines and the source line (our-favorite-chili Sodium the v131 DATA)',
    () {
      expect(_page, hasLength(8));
      for (final MapEntry(key: slug, value: (lines, footnotes, source))
          in _page.entries) {
        final marks = labelMarkStrings(_nutrition(slug));
        expect(
          {
            for (final MapEntry(:key, :value) in marks.lines.entries)
              key: (value.amount, value.dv),
          },
          lines,
          reason: slug,
        );
        expect(marks.footnotes, footnotes, reason: slug);
        expect(marks.source, source, reason: slug);
      }
    },
  );

  test('A2 the cutoff: our-favorite-chili trans 0.2547 "≥0.9g" (unmarked at '
      '0.26), roasted-bone-in-chicken-breasts trans 0.2410 "0.1g" (marked at '
      '0.24); a SYNTHESIZED body at exactly 0.25 reads "≥" (>= not >)', () {
    expect(labelMarkCutoff, 0.25);
    final chili = _nutrition('our-favorite-chili');
    expect(chili.perServing['trans']!.unreadShare, 0.2547);
    expect(labelMarkStrings(chili).lines['trans']!.amount, '≥0.9g');
    final breasts = _nutrition('roasted-bone-in-chicken-breasts');
    expect(breasts.perServing['trans']!.unreadShare, 0.2410);
    expect(labelMarkStrings(breasts).lines['trans']!.amount, '0.1g');
    final at = _with('our-favorite-chili', 'trans', {
      'label': 'Trans Fat',
      'amount': 0.92,
      'unit': 'g',
      'unread_share': 0.25,
    });
    expect(labelMarkStrings(at).lines['trans']!.amount, '≥0.9g');
  });

  test('A3 "not known" on the PRINTED amount: zucchini-bread trans 0.04 g '
      'prints "0.0" → "not known"; a SYNTHESIZED 0-dp body, cholesterol 0.4 '
      'mg marked → "not known"; barbecued-pulled-chicken trans 0.05 prints '
      '"0.1" → "≥0.1g"', () {
    final zucchini = _nutrition('zucchini-bread');
    expect(zucchini.perServing['trans']!.amount, 0.04);
    expect(labelMarkStrings(zucchini).lines['trans']!.amount, 'not known');
    final chol = _with('best-beef-stew', 'cholesterol', {
      'label': 'Cholesterol',
      'amount': 0.4,
      'unit': 'mg',
      'dv_percent': 0.1,
      'unread_share': 0.5,
    });
    expect(labelMarkStrings(chol).lines['cholesterol']!.amount, 'not known');
    final pulled = _nutrition('barbecued-pulled-chicken');
    expect(pulled.perServing['trans']!.amount, 0.05);
    expect(labelMarkStrings(pulled).lines['trans']!.amount, '≥0.1g');
  });

  test('A4 the % blank on "not known": alcatra-portuguese-style-beef-stew '
      'vitamin D (today "0%"); a "≥" line keeps it (mushroom-and-leek-galette-'
      'with-gorgonzola "≥101mg" "34%")', () {
    final alcatra = _nutrition('alcatra-portuguese-style-beef-stew');
    expect(alcatra.perServing['vitamin_d']!.dvPercent, isNotNull);
    final d = labelMarkStrings(alcatra).lines['vitamin_d']!;
    expect((d.amount, d.dv, d.spoken), ('not known', '', null));
    final galette = labelMarkStrings(
      _nutrition('mushroom-and-leek-galette-with-gorgonzola'),
    ).lines['cholesterol']!;
    expect((galette.amount, galette.dv), ('≥101mg', '34%'));
  });

  test('A5 footnotes: paella both (S3 then S4), classic-chicken-noodle-soup '
      'S4 alone, best-ground-beef-chili S3 alone, best-beef-stew none', () {
    for (final (slug, want) in [
      ('paella', [_ge, _nk]),
      ('classic-chicken-noodle-soup', [_nk]),
      ('best-ground-beef-chili', [_ge]),
      ('best-beef-stew', <String>[]),
    ]) {
      expect(labelMarkStrings(_nutrition(slug)).footnotes, want, reason: slug);
    }
  });

  test('A6 the sentence: berry-granita S5 (only a zero line borrows — the '
      'zero-line fallback); pan-seared-salmon (the served-with golden: an '
      'unread_share, no filled_share) S6; an OLDER SERVER\'s body (the share '
      'keys removed, SYNTHESIZED) reads the whole label as today, S6', () {
    final granita = _nutrition('berry-granita');
    expect(granita.perServing['cholesterol']!.filledShare, 0.1544);
    expect(labelMarkStrings(granita).source, _s5);
    final salmon = RecipeNutrition.fromJson(
      jsonDecode(
            File(
              '../../packages/salt_shared/test/fixtures/contract/'
              'nutrition_served_with.json',
            ).readAsStringSync(),
          )
          as Map<String, dynamic>,
    );
    expect(salmon.perServing['trans']!.unreadShare, 0.9544);
    expect(salmon.perServing.values.every((v) => v.filledShare == 0), isTrue);
    final s = labelMarkStrings(salmon);
    expect(s.lines['trans']!.amount, 'not known');
    expect(s.footnotes, [_nk]);
    expect(s.source, _s6);
    final body = jsonDecode(jsonEncode(_bodies['paella'])) as Map;
    for (final entry in (body['per_serving'] as Map).values) {
      (entry as Map)
        ..remove('unread_share')
        ..remove('filled_share');
    }
    final older = labelMarkStrings(
      RecipeNutrition.fromJson(body as Map<String, dynamic>),
    );
    expect(older.footnotes, isEmpty);
    expect(older.source, _s6);
    expect(older.lines['trans']!.amount, '0.0g');
    expect(older.lines['sugars']!.amount, '4.1g');
    expect(older.lines.values.every((l) => l.spoken == null), isTrue);
  });

  test('A7 the spoken label (Q1 RULED A): "Cholesterol, at least 101 '
      'milligrams" (mushroom-and-leek-galette-with-gorgonzola), "Vitamin D, '
      'at least 0.3 micrograms" (baked-brie-en-croute)', () {
    expect(
      labelMarkStrings(
        _nutrition('mushroom-and-leek-galette-with-gorgonzola'),
      ).lines['cholesterol']!.spoken,
      'Cholesterol, at least 101 milligrams',
    );
    final brie = labelMarkStrings(
      _nutrition('baked-brie-en-croute'),
    ).lines['vitamin_d']!;
    expect(
      (brie.amount, brie.spoken),
      ('≥0.3µg', 'Vitamin D, at least 0.3 micrograms'),
    );
  });

  testWidgets('A7 on the widget: best-ground-beef-chili speaks "Total Sugars, '
      'at least 4.1 grams" over the printed "Total Sugars ≥4.1g"; its S3 '
      'footnote and the S5 source line are drawn; paella\'s "not known" Trans '
      'Fat line has no spoken label and no %', (tester) async {
    final handle = tester.ensureSemantics();
    await _pump(tester, _nutrition('best-ground-beef-chili'));
    expect(
      find.bySemanticsLabel('Total Sugars, at least 4.1 grams'),
      findsOneWidget,
    );
    expect(find.text('Total Sugars ≥4.1g', findRichText: true), findsOneWidget);
    expect(find.text(_ge), findsOneWidget);
    expect(find.text(_nk), findsNothing);
    expect(find.text(_s5), findsOneWidget);
    // The % cell is the line's own (Total Fat 28%, Saturated Fat 35%).
    expect(find.text('28%'), findsOneWidget);
    expect(find.text('35%'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    await _pump(tester, _nutrition('paella'));
    expect(
      find.text('Trans Fat not known', findRichText: true),
      findsOneWidget,
    );
    expect(find.bySemanticsLabel(RegExp('^Trans Fat, at least')), findsNothing);
    expect(find.text(_ge), findsOneWidget);
    expect(find.text(_nk), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    handle.dispose();
  });

  testWidgets('A8 the folded label (5A): peruvian-roast-chicken-with-garlic-'
      'and-lime collapsed draws no footnote and no mark above the fold; the '
      'source line stays under the label', (tester) async {
    await _pump(
      tester,
      _nutrition('peruvian-roast-chicken-with-garlic-and-lime'),
      startExpanded: false,
    );
    // Folded: the region holding the footnotes and the marked lines is 0 px
    // tall, and every "≥" the label prints sits inside it.
    final fold = find.byType(FCollapsible);
    expect(tester.getSize(fold).height, 0);
    expect(find.descendant(of: fold, matching: find.text(_ge)), findsOneWidget);
    expect(find.text(_ge), findsOneWidget);
    final marks = find.textContaining('≥', findRichText: true);
    expect(marks, findsWidgets);
    expect(
      find
          .descendant(
            of: fold,
            matching: find.textContaining('≥', findRichText: true),
          )
          .evaluate()
          .length,
      marks.evaluate().length,
    );
    expect(find.text(_s5), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    await _pump(
      tester,
      _nutrition('peruvian-roast-chicken-with-garlic-and-lime'),
    );
    expect(find.text(_ge), findsOneWidget);
    expect(find.text('Trans Fat ≥0.3g', findRichText: true), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  // THE OWNER GATE'S PINS (2026-11-28), each a mutant the batch's tests let
  // live.
  test('A6 (owner gate) the sentence where every borrowed line is marked: '
      "baked-brie-en-croute's one borrowed line is its Trans Fat, which "
      'reads "not known" (unread 0.9681, filled 1.0) — RE-PINNED v140 '
      '(2026-12-11, the owner\'s ruling "Drop it there": only a line that '
      'prints a number counts) from S5 to S6', () {
    final brie = _nutrition('baked-brie-en-croute');
    expect(
      {
        for (final v in brie.perServing.values)
          if (v.filledShare > 0) v.key: (v.unreadShare, v.filledShare),
      },
      {'trans': (0.9681, 1.0)},
    );
    final s = labelMarkStrings(brie);
    expect(s.lines['trans']!.amount, 'not known');
    // Was _s5 (2A as built: every drawn line counted, marked or not); the
    // owner ruled on 2026-12-11 that a "not known" line does not.
    expect(s.source, _s6);
  });

  testWidgets('A9 (owner gate) the 13 lines as DRAWN: best-beef-stew — each '
      "line's name before its amount, as the approved page prints the label "
      '(the names live in `labelLines` since this batch), its % in its own '
      'cell, and the regulation styles: Saturated Fat, Trans Fat, Dietary '
      'Fiber and Total Sugars indented, the five main lines bold, "Trans" '
      'alone italic', (tester) async {
    final (lines, _, _) = _page['best-beef-stew']!;
    expect(lines.keys.toList(), _names.keys.toList());
    expect(_rowStyle.keys.toList(), _names.keys.toList());
    await _pump(tester, _nutrition('best-beef-stew'));
    for (final MapEntry(:key, value: name) in _names.entries) {
      final (amount, dv) = lines[key]!;
      final (indent, bold) = _rowStyle[key]!;
      expect(
        find.text('$name $amount', findRichText: true),
        findsOneWidget,
        reason: key,
      );
      final row = _rowOf(tester, '$name $amount');
      expect(row.texts, ['$name $amount', dv], reason: key);
      expect(
        (row.indent, row.bold, row.italic),
        (indent * 14.0, bold ? name : '', key == 'trans' ? 'Trans' : ''),
        reason: key,
      );
    }
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('A7 (owner gate) every "≥" line as DRAWN speaks exactly its '
      'sentence, its % cell not in it: mushroom-and-leek-galette-with-'
      'gorgonzola "Cholesterol, at least 101 milligrams" beside its own '
      '"34%"; over the 15 bodies nine "≥" lines, each sentence drawn once', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    var spoken = 0;
    for (final slug in _bodies.keys) {
      final nutrition = _nutrition(slug);
      await _pump(tester, nutrition);
      for (final line in labelMarkStrings(nutrition).lines.values) {
        if (line.spoken case final sentence?) {
          expect(
            find.bySemanticsLabel(sentence),
            findsOneWidget,
            reason: '$slug: $sentence',
          );
          spoken += 1;
        }
      }
      if (slug == 'mushroom-and-leek-galette-with-gorgonzola') {
        expect(
          find.bySemanticsLabel('Cholesterol, at least 101 milligrams'),
          findsOneWidget,
        );
        expect(find.text('34%'), findsOneWidget);
      }
      await tester.pumpWidget(const SizedBox.shrink());
    }
    expect(spoken, 9);
    handle.dispose();
  });

  testWidgets('A10 (owner gate) a line the body does not hold skips ITSELF '
      'only and sets no footnote and no sentence: on a real body of EACH of '
      'the five sets of lines a body of the replayed library lacks (Trans '
      'Fat — pan-seared-salmon-steaks; Trans Fat and Vitamin D; Saturated Fat '
      'and Cholesterol; seven lines, five of them in a row; all 13) and on '
      "chraime#Tabil, which lacks Trans Fat beside a \"≥\" line — the held "
      "lines in the label's order with their amounts and %, the footnote "
      'lines, the line under the label and the spoken sentence, as the '
      'strings give them and as DRAWN, and no absent line', (tester) async {
    final missing =
        jsonDecode(
              File(
                'test/fixtures/nutrition_v132_missing_line.json',
              ).readAsStringSync(),
            )
            as Map<String, dynamic>;
    expect(missing.keys.toList(), _lacking.keys.toList());
    final handle = tester.ensureSemantics();
    for (final MapEntry(key: id, value: (lines, footnotes, source))
        in _lacking.entries) {
      final body = missing[id] as Map<String, dynamic>;
      final spoken = _lackingSpoken[id] ?? const <String, String>{};
      // The fixture body holds exactly the lines written above.
      expect(
        _names.keys.where((body['per_serving'] as Map).containsKey).toList(),
        lines.keys.toList(),
        reason: id,
      );
      final nutrition = RecipeNutrition.fromJson(body);
      final marks = labelMarkStrings(nutrition);
      expect(marks.lines.keys.toList(), lines.keys.toList(), reason: id);
      expect(
        {
          for (final MapEntry(:key, :value) in marks.lines.entries)
            key: (value.amount, value.dv),
        },
        lines,
        reason: id,
      );
      expect(
        {
          for (final MapEntry(:key, :value) in marks.lines.entries)
            if (value.spoken case final sentence?) key: sentence,
        },
        spoken,
        reason: id,
      );
      expect(marks.footnotes, footnotes, reason: id);
      expect(marks.source, source, reason: id);

      await _pump(tester, nutrition);
      for (final MapEntry(:key, value: (amount, dv)) in lines.entries) {
        final (indent, bold) = _rowStyle[key]!;
        expect(
          find.text('${_names[key]} $amount', findRichText: true),
          findsOneWidget,
          reason: '$id: $key',
        );
        final row = _rowOf(tester, '${_names[key]} $amount');
        expect(row.texts, ['${_names[key]} $amount', dv], reason: '$id: $key');
        expect(
          (row.indent, row.bold, row.italic),
          (
            indent * 14.0,
            bold ? _names[key]! : '',
            key == 'trans' ? 'Trans' : '',
          ),
          reason: '$id: $key',
        );
      }
      // The label's block of texts, whole and in order: the heading, each
      // held line and its % cell, the note, the footnote lines — or, for a
      // body that holds no label line, no block at all.
      final texts = _texts(tester);
      final block = [
        _dvHeading,
        for (final MapEntry(:key, value: (amount, dv)) in lines.entries) ...[
          '${_names[key]} $amount',
          dv,
        ],
        _dvNote,
        ...footnotes,
      ];
      expect(
        texts.skipWhile((text) => text != _dvHeading).take(block.length),
        lines.isEmpty ? isEmpty : block,
        reason: id,
      );
      expect(texts.contains(_dvNote), lines.isNotEmpty, reason: id);
      for (final key in _names.keys.where((k) => !lines.containsKey(k))) {
        expect(
          find.textContaining(_names[key]!, findRichText: true),
          findsNothing,
          reason: '$id: $key',
        );
      }
      for (final note in const [_ge, _nk]) {
        expect(
          find.text(note),
          footnotes.contains(note) ? findsOneWidget : findsNothing,
          reason: '$id: $note',
        );
      }
      // The line under the label is drawn on every body, one that holds no
      // label line among them.
      expect(find.text(source), findsOneWidget, reason: '$id: $source');
      expect(
        find.text(source == _s5 ? _s6 : _s5),
        findsNothing,
        reason: '$id: the other source line',
      );
      for (final sentence in spoken.values) {
        expect(find.bySemanticsLabel(sentence), findsOneWidget, reason: id);
      }
      await tester.pumpWidget(const SizedBox.shrink());
    }
    handle.dispose();
  });
}
