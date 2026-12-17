// Matcher v150, lane R: wrong records the third label audit found.
//   R2 unnamed "boneless beef steaks" on strip 2727572, the prep note's
//      first cut, flagged (matcher `_rankAs`, `approximationRecords`).
//   R3 "50 percent light cheddar cheese" on reduced-fat 2705710 (`_rankAs`).
//   R4 "channa dal (yellow split peas)" on dry split peas 172428, by its
//      cup, flagged (`_rankAs`, `approximationRecords`).
//   R5 'mozzarella cheese' on whole-milk 170845 — since v151 a "fresh" one
//      alone, the others on the low-moisture 170846; the low-fat line stays
//      on part-skim 170847 (`_rankAs`).
//   R6 the home-fried taco shells on unsalted 175067, by its own medium
//      shell (`_rankAs`).
// Every valid input is a real corpus recipe on the recorded fixtures (the
// details of 172428 and 175067 and the '50 percent light cheddar cheese'
// and '2 percent reduced-fat evaporated milk' answers copied from the
// library's cache with tool/record_fdc_fixtures.dart --from-db).
// Corpus-backed: every corpus read sits inside a test body; the group skips
// without SALT_CORPUS_DIR.
// ignore_for_file: lines_longer_than_80_chars
import 'package:salt_server/src/db/salt_database.dart';
import 'package:salt_server/src/handlers/nutrition_handlers.dart';
import 'package:salt_server/src/nutrition/engine.dart';
import 'package:salt_shared/salt_shared.dart';
import 'package:test/test.dart';

import 'nutrition_v25_decided_test.dart' as d;
import 'support/corpus.dart';
import 'support/fdc_fixtures.dart';

final _fx = FixtureProvider(pending: pendingSearches);

/// Line [p]'s (raw, record, grams %.2f, gram source) and the matches GET's
/// (description, gram_basis).
Future<(String, int?, String?, String?, Object?, Object?)> _row(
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
    m['description'],
    m['gram_basis'],
  );
}

(String?, String?, int, int) _label(SaltDatabase db, Recipe r) {
  final n = db.nutritionFor(r.id)!;
  return (
    n.status,
    n.caloriesPerServing?.toStringAsFixed(2),
    n.matchedCount,
    n.totalCount,
  );
}

void main() {
  group('Matcher v150 lane R', skip: skipIfNoCorpus, () {
    test('R2: "2 pounds boneless beef steaks" (0186|0) on strip 2727572 '
        '(196.00 kcal a 100 g by 958), flagged; was flank 2646175 '
        '(169.56): + 9.0718 × 26.44 / 4 = + 59.97 kcal a serving', () async {
      final (db, _, r) = await d.computed(
        '0186-sous-vide-perfect-seared-steaks.yaml',
      );
      expect(await _row(db, r, 0), (
        '2 pounds boneless beef steaks, 1 to 1½ inches thick, trimmed',
        2727572,
        '907.18',
        'weight',
        'Beef, short loin (NY strip steak), raw',
        'from 2 pound · approximation (counted as Beef, short loin (NY '
            'strip steak), raw)',
      ));
      expect(_label(db, r), ('complete', '665.02', 3, 3));
    });

    test('R3: "8 ounces 50 percent light cheddar cheese" (0302|8) on '
        'reduced-fat 2705710 (316 kcal a 100 g), not full-fat 328637 '
        '(408): 2.268 × −92 / 4 = −52.16 kcal a serving', () async {
      final (db, _, r) = await d.computed(
        '0302-light-macaroni-and-cheese.yaml',
      );
      expect(await _row(db, r, 8), (
        '8 ounces 50 percent light cheddar cheese, shredded (about 2 cups)',
        2705710,
        '226.80',
        'weight',
        'Cheese, Cheddar, reduced fat',
        'from 8 ounce',
      ));
      expect(_label(db, r), ('complete', '495.64', 9, 9));
    });

    test('R4: "½ cup channa dal (yellow split peas)" (0567|18) on dry '
        'split peas 172428, ½ × its cup 196 g = 98 g, flagged; was FNDDS '
        '"Dal" 2707427 at 120 g', () async {
      final (db, _, r) = await d.computed('0567-indian-curry.yaml');
      expect(await _row(db, r, 18), (
        '½ cup channa dal (yellow split peas)',
        172428,
        '98.00',
        'portion',
        'Peas, green, split, mature seeds, raw',
        '1/2 cup · USDA portion · approximation (counted as Peas, green, '
            'split, mature seeds, raw)',
      ));
      expect(_label(db, r), ('complete', '614.05', 20, 20));
    });

    test("R5: \"fresh\" mozzarella (0327|6) on whole-milk 170845, plain "
        '(0068|10) since v151 on the low-moisture 170846, and the low-fat '
        'line (0416|10) stays on part-skim 170847', () async {
      final (db, _, caprese) = await d.computed('0327-pasta-caprese.yaml');
      expect(await _row(db, caprese, 6), (
        '12 ounces fresh mozzarella cheese, cut into ½-inch cubes',
        170845,
        '340.19',
        'weight',
        'Cheese, mozzarella, whole milk',
        'from 12 ounce',
      ));
      expect(_label(db, caprese), ('complete', '828.10', 10, 10));
      final (db2, _, ziti) = await d.computed(
        '0068-cast-iron-baked-ziti-with-charred-tomatoes.yaml',
      );
      final plain = await _row(db2, ziti, 10);
      expect(
        (plain.$1, plain.$2, plain.$3),
        (
          '4 ounces mozzarella cheese, shredded (1 cup)',
          170846,
          '113.40',
        ),
      );
      // RE-PIN (Matcher v151): 113.40 g × 0.19 ÷ 4 (measured; was 512.25).
      expect(_label(db2, ziti), ('complete', '517.63', 11, 11));
      final (db3, _, parm) = await d.computed(
        '0416-lighter-chicken-parmesan.yaml',
      );
      final low = await _row(db3, parm, 10);
      expect((low.$2, low.$5), (170847, 'Cheese, mozzarella, part skim milk'));
    });

    test('R6: "8 Home-Fried Taco Shells" (0478|15) on unsalted 175067 '
        "(15 mg sodium a 100 g, was salted 172800's 324), each by its own "
        "'medium (approx 5\" dia)' 13 g: 104.00 g", () async {
      final (db, _, r) = await d.computed('0478-ground-beef-tacos.yaml');
      expect(await _row(db, r, 15), (
        '8 Home-Fried Taco Shells (recipe follows)',
        175067,
        '104.00',
        'piece',
        'Taco shells, baked, without added salt',
        '8 · USDA per-item weight',
      ));
      expect(_label(db, r), ('complete', '399.24', 20, 20));
    });
  });
}
