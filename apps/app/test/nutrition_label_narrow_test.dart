// The nutrition panel on a narrow surface: no row of it may overflow, and
// each part that gives way does so in its own way.
// Observed 2026-11-28 (240 / 280 / 320 px), reproduced 2026-11-29. Before
// the fix, in this file's conditions (the test font, every glyph one em
// wide), four Rows overflowed:
//   - the Serving size row, a per-batch body ('1 loaf (1206g)'): 320, 240;
//   - the Calories row: 240;
//   - the fold bar, folded ('Full nutrition facts'): 240;
//   - the match badge, its intrinsic (rail) variant: 320, 240.
// Every body is real: the v132 fixture's GET bodies (cut to the lines the
// label draws, so their badge counts read 0/0) and contract goldens (whole
// bodies, so the badge draws a real count — on two of the five with a
// '— review').
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forui/forui.dart';

import 'package:salt_app/core/api/nutrition_repository.dart';
import 'package:salt_app/core/theme/salt_theme.dart';
import 'package:salt_app/core/widgets/salt_badge.dart';
import 'package:salt_app/features/nutrition/nutrition_cubit.dart';
import 'package:salt_app/features/nutrition/nutrition_label.dart';

import 'support/contract_goldens.dart';

final Map<String, dynamic> _bodies = {
  ...jsonDecode(
        File('test/fixtures/nutrition_v132_bodies.json').readAsStringSync(),
      )
      as Map<String, dynamic>,
  for (final name in [
    'nutrition', // 12/13 matched: the badge's '— review'
    'nutrition_choose_recipe', // a Partial line
    'nutrition_section_label', // per batch: '1 batch (302g)'
    'nutrition_served_with',
    'nutrition_section_prose', // the longest Includes line
  ])
    'golden $name': golden(name),
};

class _Seeded extends NutritionCubit {
  _Seeded(NutritionState seeded)
    : super(NutritionRepository(Dio()), 'test-slug') {
    emit(seeded);
  }
}

/// The parts of the drawn panel that gave way in this frame — a part has
/// given way when its words are wider than the box they were laid out in —
/// each read for HOW it gives way:
///   - the calories figure and the words 'Serving size' never do;
///   - the serving size wraps, its last line against the right edge;
///   - the word 'Calories' stays on one line (its overflow is the ellipsis),
///     from the left edge of its box;
///   - the fold bar's words wrap, their last line centred;
///   - the match badge's label wraps; wrapped or not, each of its lines
///     starts at the left edge of the label's box.
/// A serving size or fold-bar text that has NOT given way is exactly as wide
/// as its words (so it sits where it sat before it could flex). The size, the
/// fold bar's words and the badge's label are drawn WHOLE, wrapped or not: no
/// line of theirs is cut off.
Set<String> _givesWay(WidgetTester tester, String where) {
  final panel = find.byType(NutritionPanel);
  Finder inPanel(Finder finder) => find.descendant(of: panel, matching: finder);
  RenderParagraph para(Finder finder) =>
      tester.renderObject<RenderParagraph>(finder);
  double words(RenderParagraph text) =>
      text.getMaxIntrinsicWidth(double.infinity);
  bool narrowed(RenderParagraph text) => words(text) > text.size.width + 0.01;
  // On ONE line: as tall as it is given all the room.
  bool oneLine(RenderParagraph text) =>
      (text.size.height - text.getMaxIntrinsicHeight(double.infinity)).abs() <
      0.01;
  // The boxes of a text's lines, and of its last line: where a wrapped
  // text's alignment shows.
  List<TextBox> lines(RenderParagraph text) => text.getBoxesForSelection(
    TextSelection(baseOffset: 0, extentOffset: text.text.toPlainText().length),
  );
  TextBox lastLine(RenderParagraph text) => lines(text).last;
  // WHOLE: the lines' widths add up to the words' width (no line cut off).
  bool whole(RenderParagraph text) =>
      (lines(text).fold(0.0, (sum, line) => sum + line.right - line.left) -
              words(text))
          .abs() <
      0.01;
  final gave = <String>{};

  final figure = para(
    inPanel(
      find.byWidgetPredicate(
        (widget) => widget is Text && widget.style?.fontSize == 30,
      ),
    ),
  );
  expect((narrowed(figure), oneLine(figure)), (false, true), reason: where);

  final word = para(inPanel(find.text('Calories')));
  expect(oneLine(word), isTrue, reason: where);
  expect(lines(word).first.left, 0.0, reason: where);
  if (narrowed(word)) {
    gave.add('Calories');
    expect(word.overflow, TextOverflow.ellipsis, reason: where);
  }

  final name = inPanel(find.text('Serving size'));
  if (name.evaluate().isNotEmpty) {
    expect(narrowed(para(name)), isFalse, reason: where);
    final row = find.ancestor(of: name, matching: find.byType(Row)).first;
    final size = para(
      find.descendant(of: row, matching: find.byType(Text)).last,
    );
    expect(whole(size), isTrue, reason: where);
    if (narrowed(size)) {
      gave.add('size');
      expect(oneLine(size), isFalse, reason: where);
      expect(
        lastLine(size).right,
        closeTo(size.size.width, 0.01),
        reason: where,
      );
    } else {
      expect(size.size.width, closeTo(words(size), 0.01), reason: where);
    }
  }

  for (final bar in ['Hide details', 'Full nutrition facts']) {
    final finder = inPanel(find.text(bar));
    if (finder.evaluate().isEmpty) continue;
    final text = para(finder);
    expect(whole(text), isTrue, reason: where);
    if (narrowed(text)) {
      gave.add('fold bar');
      expect(oneLine(text), isFalse, reason: where);
      final line = lastLine(text);
      expect(
        line.left,
        closeTo(text.size.width - line.right, 0.01),
        reason: where,
      );
    } else {
      expect(text.size.width, closeTo(words(text), 0.01), reason: where);
    }
  }

  final badge = para(
    find.descendant(
      of: inPanel(find.byType(SaltBadge)),
      matching: find.byType(Text),
    ),
  );
  expect({for (final line in lines(badge)) line.left}, {0.0}, reason: where);
  expect(whole(badge), isTrue, reason: where);
  if (narrowed(badge)) {
    gave.add('badge');
    expect(oneLine(badge), isFalse, reason: where);
  }
  return gave;
}

void main() {
  // The surface's width, and the parts that give way on it (over every body,
  // layout and fold state): none with room.
  for (final (width, gives) in [
    (800.0, <String>{}),
    (320.0, {'size', 'badge'}),
    (240.0, {'size', 'Calories', 'fold bar', 'badge'}),
  ]) {
    testWidgets('the panel fits a ${width.toInt()} px wide surface: every '
        'real body, the rail and the phone layout, open and folded — '
        '${gives.isEmpty ? 'nothing gives way' : 'what gives way: '
                  '${gives.join(', ')}'}', (tester) async {
      tester.view
        ..physicalSize = Size(width, 3000)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final gave = <String>{};
      for (final MapEntry(key: slug, value: body) in _bodies.entries) {
        for (final badgeFirst in [false, true]) {
          for (final expanded in [true, false]) {
            // An identical tree never remounts: clear it first.
            await tester.pumpWidget(const SizedBox.shrink());
            await tester.pumpWidget(
              MaterialApp(
                theme: buildMaterialTheme(buildForuiTheme()),
                home: FTheme(
                  data: buildForuiTheme(),
                  child: BlocProvider<NutritionCubit>.value(
                    value: _Seeded(
                      NutritionState(
                        loading: false,
                        nutrition: RecipeNutrition.fromJson(
                          body as Map<String, dynamic>,
                        ),
                      ),
                    ),
                    child: Scaffold(
                      body: SingleChildScrollView(
                        child: NutritionPanel(
                          isAdmin: false,
                          badgeFirst: badgeFirst,
                          startExpanded: expanded,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            );
            final where =
                '$slug at ${width.toInt()} px, '
                '${badgeFirst ? 'phone layout' : 'rail'}, '
                '${expanded ? 'open' : 'folded'}';
            expect(tester.takeException(), isNull, reason: where);
            gave.addAll(_givesWay(tester, where));
          }
        }
      }
      expect(gave, gives);
    });
  }
}
