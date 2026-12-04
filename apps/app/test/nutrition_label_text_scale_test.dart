// The nutrition label's % Daily Value figure must stay on one line at a
// larger text scale.
//
// Its cell was a fixed 44 px while the figure (Arimo bold 12.5) scales with
// the text: at text scale 1.5 every figure of three digits ('258%') broke
// over two lines ('258' / '%'), at 2 every two-digit one. The cell is now
// 44 px times the text scale, never under 44 px.
//
// MUST run with the app's real fonts: the default test font draws every
// glyph one em wide, wider than Arimo's.
//
// Every body is real: the v132 fixture's GET bodies and five contract
// goldens, the twenty `nutrition_label_narrow_test.dart` reads.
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
import 'package:salt_app/features/nutrition/nutrition_cubit.dart';
import 'package:salt_app/features/nutrition/nutrition_label.dart';

import 'support/contract_goldens.dart';

final Map<String, dynamic> _bodies = {
  ...jsonDecode(
        File('test/fixtures/nutrition_v132_bodies.json').readAsStringSync(),
      )
      as Map<String, dynamic>,
  for (final name in [
    'nutrition',
    'nutrition_choose_recipe',
    'nutrition_section_label',
    'nutrition_served_with',
    'nutrition_section_prose',
  ])
    'golden $name': golden(name),
};

class _Seeded extends NutritionCubit {
  _Seeded(NutritionState seeded)
    : super(NutritionRepository(Dio()), 'test-slug') {
    emit(seeded);
  }
}

Widget _app(Object? body, double scale) => MaterialApp(
  theme: buildMaterialTheme(buildForuiTheme()),
  builder: (context, child) => MediaQuery(
    data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)),
    child: child!,
  ),
  home: FTheme(
    data: buildForuiTheme(),
    child: BlocProvider<NutritionCubit>.value(
      value: _Seeded(
        NutritionState(
          loading: false,
          nutrition: RecipeNutrition.fromJson(body! as Map<String, dynamic>),
        ),
      ),
      child: const Scaffold(
        body: SingleChildScrollView(child: NutritionPanel(isAdmin: false)),
      ),
    ),
  ),
);

/// The drawn % Daily Value figures: each right-aligned text of the label
/// that ends in '%'.
Finder _figures() => find.descendant(
  of: find.byType(NutritionPanel),
  matching: find.byWidgetPredicate(
    (widget) =>
        widget is Text &&
        widget.textAlign == TextAlign.right &&
        (widget.data?.endsWith('%') ?? false),
  ),
);

/// Reads the frame: no error, and each % figure ONE line tall in a cell
/// 44 px times the text [scale], never under 44 px. Returns how many it read.
int _read(WidgetTester tester, double scale, String where) {
  expect(tester.takeException(), isNull, reason: where);
  final cell = 44 * (scale < 1 ? 1.0 : scale);
  var read = 0;
  for (final element in _figures().evaluate()) {
    final figure = element.widget as Text;
    final at = '$where, ${figure.data}';
    final paragraph = tester.renderObject<RenderParagraph>(
      find.descendant(
        of: find.byWidget(figure),
        matching: find.byType(RichText),
      ),
    );
    expect(
      paragraph.size.height,
      paragraph.getMaxIntrinsicHeight(double.infinity),
      reason: at,
    );
    expect(paragraph.size.width, moreOrLessEquals(cell), reason: at);
    read++;
  }
  return read;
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

    // The label's face (Arimo), the panel's (OpenSans) and Forui's.
    await load('Arimo', ['assets/fonts/Arimo-Variable.ttf']);
    await load('OpenSans', [
      'assets/fonts/OpenSans-Regular.ttf',
      'assets/fonts/OpenSans-SemiBold.ttf',
      'assets/fonts/OpenSans-Bold.ttf',
    ]);
    await load('packages/forui/Inter', [
      'packages/forui/assets/fonts/inter/Inter.ttf',
    ]);
  });

  testWidgets('each % Daily Value figure is one line at text scales 0.5 to 2, '
      'on every real body', (tester) async {
    tester.view
      ..physicalSize = const Size(800, 4000)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    var read = 0;
    for (final MapEntry(key: slug, value: body) in _bodies.entries) {
      for (final scale in [0.5, 1.0, 1.3, 1.5, 2.0]) {
        // An identical tree never remounts: clear it first.
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpWidget(_app(body, scale));
        read += _read(tester, scale, '$slug, text scale $scale');
      }
    }
    // 219 figures a text scale over the twenty bodies (counted on 4e17cff).
    expect(read, 219 * 5);
  });

  testWidgets('the cell follows a text scale that changes while the label '
      'is open', (tester) async {
    tester.view
      ..physicalSize = const Size(800, 4000)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    // The body with the widest figures of the twenty ('258%', '292%').
    final body = _bodies['classic-banana-bread'];
    expect(body, isNotNull);
    await tester.pumpWidget(_app(body, 1));
    final state = tester.state(
      find
          .ancestor(
            of: _figures().first,
            matching: find.byWidgetPredicate(
              (widget) => widget is StatefulWidget,
            ),
          )
          .first,
    );
    // No dispose between these: the SAME State is given each new text scale.
    for (final scale in [1.15, 2.0, 1.5, 0.5, 1.0]) {
      await tester.pumpWidget(_app(body, scale));
      expect(_read(tester, scale, 'text scale $scale'), greaterThan(0));
      expect(
        tester.state(
          find
              .ancestor(
                of: _figures().first,
                matching: find.byWidgetPredicate(
                  (widget) => widget is StatefulWidget,
                ),
              )
              .first,
        ),
        same(state),
        reason: 'text scale $scale',
      );
    }
  });
}
