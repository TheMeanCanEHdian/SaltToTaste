// Matcher v152, lane h: two foods that lost most of their salt.
//   H1 unnamed "hot sauce" and Frank's RedHot on SR 174527 "Sauce,
//      ready-to-serve, pepper or hot" (2,643 mg sodium a 100 g), not FNDDS
//      2710093 "Hot pepper sauce" (633 mg) — where "Tabasco or other hot
//      sauce" and "hot pepper sauce" stay (matcher `_rankAs`).
//   H2 jarred banana peppers on FNDDS 2710095 "Peppers, hot, pickled",
//      flagged (`_rankAs`, `approximationRecords`); Cubanelle stays on raw
//      SR 169394.
// Every valid input is a real corpus recipe on the recorded fixtures (the
// detail of 174527 copied from the library's cache with
// tool/record_fdc_fixtures.dart --from-db).
// Corpus-backed: every corpus read sits inside a test body; the group skips
// without SALT_CORPUS_DIR.
// ignore_for_file: lines_longer_than_80_chars
import 'dart:convert';

import 'package:salt_server/src/db/salt_database.dart';
import 'package:salt_server/src/handlers/nutrition_handlers.dart';
import 'package:salt_server/src/nutrition/engine.dart';
import 'package:salt_shared/salt_shared.dart';
import 'package:test/test.dart';

import 'nutrition_v25_decided_test.dart' as d;
import 'support/corpus.dart';
import 'support/fdc_fixtures.dart';

final _fx = FixtureProvider(pending: pendingSearches);

/// Line [p]'s (raw, record, grams %.2f, gram source, the matches GET's
/// gram_basis).
Future<(String, int?, String?, String?, Object?)> _row(
  SaltDatabase db,
  Recipe r,
  int p,
) async {
  final row = d.rowOf(db, r, p);
  final body = await matchesBody(db, _fx, r);
  final m = ((body['items']! as List)[p] as Map)['match']! as Map;
  return (
    nutritionLines(r)[p].raw,
    row.fdcId,
    row.grams?.toStringAsFixed(2),
    row.gramSource,
    m['gram_basis'],
  );
}

/// The label's (status, kcal %.2f, sodium mg %.2f) a serving.
(String, String?, String) _label(SaltDatabase db, Recipe r) {
  final n = db.nutritionFor(r.id)!;
  final sodium =
      ((jsonDecode(n.nutrientsJson) as Map)['sodium'] as Map)['amount']! as num;
  return (
    n.status,
    n.caloriesPerServing?.toStringAsFixed(2),
    sodium.toStringAsFixed(2),
  );
}

void main() {
  group('Matcher v152 lane h', skip: skipIfNoCorpus, () {
    test('H1: 0672 "½ cup hot sauce" and the coat\'s "1 tablespoon" on '
        '174527 by its teaspoon (4.75 g, the mean of its 4.7 g and 4 × 1.2 g '
        'portions): 24 × 4.75 = 114 g, 3 × 4.75 = 14.25 g; sodium '
        '(114 + 14.25) × 26.43 − (128 + 16) × 6.33 = 2,478.13 mg, ÷ 4 = '
        '+619.53 a serving', () async {
      final (db, _, r) = await d.computed(
        '0672-buffalo-cauliflower-bites.yaml',
      );
      expect(await _row(db, r, 1), (
        '½ cup hot sauce',
        174527,
        '114.00',
        'portion',
        '1/2 cup · USDA portion',
      ));
      expect(await _row(db, r, 9), (
        '1 tablespoon hot sauce',
        174527,
        '14.25',
        'portion',
        '1 tablespoon · USDA portion',
      ));
      // The fixtures' label (the Ranch Dressing waits, no kcal): 553.17 →
      // 1,172.71 mg, the library's +619.53 (± 0.01, rounding).
      expect(_label(db, r), ('partial', null, '1172.71'));
    });

    test("H1: Frank's (0151|1) on 174527, 114 g; the Tabasco line beside "
        'it (0151|2) stays on 2710093: (114 × 26.43 − 128 × 6.33) ÷ 6 = '
        '+367.13 mg a serving', () async {
      final (db, _, r) = await d.computed('0151-buffalo-wings.yaml');
      expect(await _row(db, r, 1), (
        '½ cup Frank’s RedHot Original Sauce',
        174527,
        '114.00',
        'portion',
        '1/2 cup · USDA portion',
      ));
      expect(await _row(db, r, 2), (
        '2 tablespoons Tabasco or other hot sauce, plus more to taste',
        2710093,
        '32.00',
        'portion',
        '2 tablespoon · USDA portion',
      ));
      // The fixtures' label: 371.35 → 370.88 kcal (−0.47), 698.33 → 1,065.46 mg.
      expect(_label(db, r), ('partial', '370.88', '1065.46'));
    });

    test("H1: a dash (0149|2, in the brine) reads 174527's teaspoon ÷ 16 "
        '(0.30 g); "3 tablespoons hot sauce, divided" (1185|3) keeps its '
        "dip note; 0031's \"hot pepper sauce\" stays on 2710093", () async {
      final (db, _, r) = await d.computed('0149-easier-fried-chicken.yaml');
      expect(await _row(db, r, 2), (
        'Dash of hot sauce',
        174527,
        '0.30',
        'piece',
        'dash ≈ 1/16 tsp (USDA tsp portion)',
      ));
      // 383.22 → 384.67 mg: (0.30 × 26.43 − 0.33 × 6.33) ÷ 4.
      expect(_label(db, r), ('complete', '670.17', '384.67'));
      // A pick of 2710093 (no teaspoon portion) still reads its tablespoon:
      // 16 g ÷ 3 ÷ 16 (grams.dart's dash fallback, which no library line
      // reaches since this change).
      await applyMatchOverride(db, _fx, r, 2, {
        'raw': nutritionLines(r)[2].raw,
        'fdc_id': 2710093,
      });
      expect(await _row(db, r, 2), (
        'Dash of hot sauce',
        2710093,
        '0.33',
        'piece',
        'dash ≈ 1/16 tsp (USDA tbsp portion)',
      ));
      final (db2, _, sandwich) = await d.computed(
        '1185-spicy-fried-chicken-sandwiches.yaml',
      );
      expect(await _row(db2, sandwich, 3), (
        '3 tablespoons hot sauce, divided',
        174527,
        '42.75',
        'portion',
        '3 tablespoon · USDA portion · approximate (the steps leave an '
            'excess of it in the bowl — how much is eaten is not written)',
      ));
      // The fixtures' label: 765.31 → 971.83 mg, (42.75 × 26.43 − 48 × 6.33) ÷ 4.
      expect(_label(db2, sandwich), ('complete', '520.16', '971.83'));
      final (db3, _, gazpacho) = await d.computed('0031-classic-gazpacho.yaml');
      final kept = await _row(db3, gazpacho, 9);
      expect(
        (kept.$1, kept.$2, kept.$3),
        (
          '1 teaspoon hot pepper sauce (optional)',
          2710093,
          '5.33',
        ),
      );
    });

    test('H2: "1½ cups jarred sliced banana peppers" (1084|6) on 2710095 by '
        "its '1 cup' 150 g = 225 g, flagged: (225 × 14.30 − 186 × 0.13) ÷ 4 "
        '= +798.33 mg a serving; Cubanelle (0726|9) stays on 169394', () async {
      final (db, _, r) = await d.computed(
        '1084-rhode-islandstyle-fried-calamari.yaml',
      );
      expect(await _row(db, r, 6), (
        '1½ cups jarred sliced banana peppers',
        2710095,
        '225.00',
        'portion',
        '1 1/2 cup · USDA portion · approximation (counted as Peppers, hot, '
            'pickled)',
      ));
      // 85.27 → 883.60 mg, 192.40 → 192.22 kcal ((225 × 0.22 − 186 × 0.27) ÷ 4).
      expect(_label(db, r), ('partial', '192.22', '883.60'));
      final (db2, _, piperade) = await d.computed('0726-eggs-piperade.yaml');
      expect(d.rowOf(db2, piperade, 9).fdcId, 169394);
    });
  });
}
