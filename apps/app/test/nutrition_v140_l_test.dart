// v140 lane L (the owner's ruling of 2026-12-11, "Drop it there"): the
// line under the label reads "… Some amounts use a similar food's figures."
// only when a line that PRINTS A NUMBER borrowed one — a plain line or a "≥"
// line, never a "not known" one. Every body is real:
// test/fixtures/nutrition_v140_l_bodies.json holds the GET's `per_serving`
// (the server's own `withLineShares` over the stored `nutrients` and
// `line_sums`) of the library as v140 computes it (the owner gate's replay
// of the merged tree, 2026-12-11), cut to the label's 13 lines and energy
// as nutrition_v132_bodies.json is: the seven labels whose ONLY borrowed
// line reads "not known" (all seven on that library; 0 sections),
// pan-seared-shrimp and oven-fried-chicken. pan-seared-shrimp was the
// eighth on the library as 4d16f2f computed it (Vitamin D "not known");
// v140's shrimp fill (the owner's ruling 5) gives that line a borrowed
// number, so it keeps the sentence. oven-fried-chicken's only borrowed
// line is a "≥" line. berry-granita (a plain line drawn zero) and
// peruvian-roast-chicken-with-garlic-and-lime come from
// nutrition_v132_bodies.json (their shares equal the 4d16f2f GET's).
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:salt_app/core/api/nutrition_repository.dart';
import 'package:salt_app/features/nutrition/nutrition_label.dart';

// The page's strings, byte for byte, written here (never read from the lib).
const _s5 =
    'Computed from USDA FoodData Central. Some amounts use a similar '
    'food’s figures.';
const _s6 = 'Computed from USDA FoodData Central';

Map<String, dynamic> _read(String file) =>
    jsonDecode(File('test/fixtures/$file').readAsStringSync())
        as Map<String, dynamic>;

final _v140 = _read('nutrition_v140_l_bodies.json');
final _v132 = _read('nutrition_v132_bodies.json');

RecipeNutrition _body(Map<String, dynamic> bodies, String slug) =>
    RecipeNutrition.fromJson(bodies[slug] as Map<String, dynamic>);

/// The borrowed lines (`filledShare` above 0) as the label draws them.
Map<String, String> _borrowed(RecipeNutrition n) {
  final lines = labelMarkStrings(n).lines;
  return {
    for (final v in n.perServing.values)
      if (v.filledShare > 0) v.key: lines[v.key]!.amount,
  };
}

void main() {
  test('R4 the seven labels whose only borrowed line reads "not known" '
      'read S6 (each S5 before v140)', () {
    const seven = {
      'salad-with-herbed-baked-goat-cheese-and-vinaigrette': 'trans',
      'chicken-katsu-crispy-pan-fried-chicken-cutlets': 'trans',
      'grown-up-stovetop-macaroni-and-cheese': 'trans',
      'southern-cornbread': 'trans',
      'popovers': 'trans',
      'baked-brie-en-croute': 'trans',
      'chocolate-cherry-pie-pops': 'trans',
    };
    expect(
      _v140.keys
          .where((k) => k != 'oven-fried-chicken' && k != 'pan-seared-shrimp')
          .toList(),
      seven.keys.toList(),
    );
    for (final MapEntry(key: slug, value: line) in seven.entries) {
      final n = _body(_v140, slug);
      expect(_borrowed(n), {line: 'not known'}, reason: slug);
      expect(labelMarkStrings(n).source, _s6, reason: slug);
    }
  });

  test('R4 neighbours keep S5: berry-granita (its borrowed lines drawn '
      'plain, at zero), oven-fried-chicken (its one borrowed line a "≥" '
      'line), peruvian-roast-chicken-with-garlic-and-lime (both kinds), '
      'pan-seared-shrimp (its one borrowed line a plain number since the '
      'shrimp fill)', () {
    final granita = _body(_v132, 'berry-granita');
    expect(_borrowed(granita), {'cholesterol': '0mg', 'vitamin_d': '0.0µg'});
    expect(labelMarkStrings(granita).source, _s5);

    final chicken = _body(_v140, 'oven-fried-chicken');
    expect(_borrowed(chicken), {'trans': '≥0.1g'});
    expect(labelMarkStrings(chicken).source, _s5);

    final peruvian = _body(
      _v132,
      'peruvian-roast-chicken-with-garlic-and-lime',
    );
    expect(_borrowed(peruvian)['trans'], '≥0.3g');
    expect(labelMarkStrings(peruvian).source, _s5);

    // The eighth "not known" label before the shrimp fill (ruling 5): its
    // Vitamin D now prints USDA's figure for the other raw-shrimp record.
    final shrimp = _body(_v140, 'pan-seared-shrimp');
    expect(_borrowed(shrimp), {'vitamin_d': '0.2µg'});
    expect(labelMarkStrings(shrimp).source, _s5);
  });
}
