// Matcher v145 (2026-12-16): an egg mixture counts at the part that sticks —
// the owner's go of 2026-12-16, "Yes, go ahead and build v145", to the
// question whether the app should count "only the part of the egg mixture that
// sticks to the food". (engine.dart
// `_dipsOf`'s rule, read through `_dipSentencesOf` by `_dipsOf`, `_leftInBowl`
// and `_stationAddInsOf`; `_dipNoExcess`.)
//   E1: a sentence that coats the food in an egg or buttermilk mixture with no
//       "excess" — "coat the chicken on both sides with the egg mixture"
//       (0150), "coat the fillet with the egg mixture" (0254), "coat 4
//       cutlets with egg mixture" (1133), "Place half of the chicken pieces
//       in the egg whites and turn to coat" (0525) — is a dip when the recipe
//       has a coat line and no dip sentence with "excess"; then the existing
//       dip arm: W = 1.17 × B, f = min(1, W / Σ the mixture's whole grams),
//       the existing dip note. No new string.
//   E2: flour whisked into that mixture ("whisk in the remaining 5
//       tablespoons flour", 0254; "add the remaining 6 tablespoons flour and
//       whisk", 0206) counts at the dip's share, never sharing W itself
//       (`_whiskedIntoDip`), under the coat's existing note.
//   E3: a line the mixing sentence calls by a word it shares with another
//       line ("salt", "pepper", "garlic powder", 0150) is the dip's when it
//       is the one line of the eggs' ingredient group the word can mean
//       (`_addInNamedAt`, `_bareHeadsOf`).
// Every valid input is a real corpus recipe on the recorded fixtures.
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
import 'nutrition_v26_cost_test.dart' show capped;
import 'nutrition_writepath_test.dart' as wp;
import 'support/corpus.dart';
import 'support/cost_bounds.dart';
import 'support/fdc_fixtures.dart';

final _fx = FixtureProvider(pending: pendingSearches);

const _said = 'discarded in cooking — only the dip on the food counted';
const _flag =
    "approximation (dip: 1.17 g per g of the coat's carbohydrate — USDA FNDDS 2710785 \"Breading or batter as ingredient in food\": 15 g egg and 120 g water in 287 g at 40.1 g carbohydrate per 100 g; the dip's excess not counted)";
const _dip = '$_said · $_flag';
const _coat = 'discarded in cooking — only the coat on the food counted';
const _dijon =
    '$_said · approximate (FDC holds no Dijon mustard — counted as prepared yellow mustard) · $_flag';

/// The row as (status, record, grams 2 dp, source, hold).
(String, int?, String?, String?, String?) _row(IngredientMatchRow m) =>
    (m.status, m.fdcId, m.grams?.toStringAsFixed(2), m.gramSource, m.hold);

/// The matches GET's match object of [r]'s line at [position].
Future<Map<String, Object?>> _match(
  SaltDatabase db,
  Recipe r,
  int position,
) async {
  final body = await matchesBody(db, _fx, r);
  return ((body['items']! as List)[position] as Map)['match']!
      as Map<String, Object?>;
}

/// The label's sodium a serving.
Object? _sodium(SaltDatabase db, Recipe r) =>
    ((jsonDecode(db.nutritionFor(r.id)!.nutrientsJson) as Map)['sodium']
        as Map)['amount'];

// (file, kcal and sodium a serving on the fixtures, the moved rows: (line,
// record, grams, basis)). Base (7dd87f4): each dip line whole — 0150 |9
// 100.00 `piece`, |10 15.53, |11 0.99, |12 4.51, |13 1.16, |14 0.49, |15 0.78
// `density`, |16 0.45 `portion`, 440.07 kcal, 830.85 mg; 0254 |6 100.00
// `piece`, |7 41.40, |8 10.00 `portion`, |9 1.16 `density`, |10 0.45
// `portion`, 324.08 kcal, 667.94 mg; 0525 |12 99.00 `piece`, 573.84 kcal,
// 1175.63 mg; 1133 |6 150.00 `piece`, 386.76 kcal; and the whisked-in flour
// whole: 0254|5 57.17, 0206|10 69.24.
const _oracle = [
  // f = 38.55 / 123.90, the eight lines of the mixing sentence.
  (
    '0150-oven-fried-chicken.yaml',
    411.06,
    477.62,
    [
      (9, 748967, '31.11', _dip),
      (10, 326698, '4.83', _dijon),
      (11, 170938, '0.31', _dip),
      (12, 173468, '1.40', _dip),
      (13, 170931, '0.36', _dip),
      (14, 171328, '0.15', _dip),
      (15, 171325, '0.24', _dip),
      (16, 170932, '0.14', _dip),
    ],
  ),
  // f = 49.28 / 153.01: the flour never shares it. |5 = .3634 × 35.44 g
  // dredged + f × 44.30 g whisked in.
  (
    '0254-crunchy-oven-fried-fish.yaml',
    222.8,
    593.94,
    [
      (6, 748967, '32.21', _dip),
      (5, 789951, '27.15', _coat),
      (7, 2710204, '13.33', _dip),
      (8, 173472, '3.22', _dip),
      (9, 171329, '0.37', _dip),
      (10, 170932, '0.14', _dip),
    ],
  ),
  // |10 = .4539 × 35.44 g dredged + .4228 × 53.16 g whisked in; the egg
  // whites |11 stay 41.86 g (below).
  (
    '0206-crunchy-baked-pork-chops.yaml',
    420.07,
    326.9,
    [(10, 789951, '38.56', _coat)],
  ),
  (
    '0525-orange-flavored-chicken.yaml',
    566.92,
    1154.75,
    [(12, 747997, '48.68', _dip)],
  ),
  ('1133-chicken-francese.yaml', 362.92, 1097.83, [(6, 748967, '53.35', _dip)]),
];

void _rows() {
  for (final (file, kcal, sodium, rows) in _oracle) {
    test('$file: ${[for (final r in rows) '|${r.$1} ${r.$3} g'].join(', ')} '
        "at the dip's share under the dip's note (the flour: the coat's) — the engine row, the GET, "
        'the label; a Confirm, a pick of the own record then a Confirm, a skip '
        'then an un-skip of the first row agree', () async {
      final (db, _, r) = await d.computed(file);
      for (final (p, fdc, grams, basis) in rows) {
        expect(_row(d.rowOf(db, r, p)), (
          'auto',
          fdc,
          grams,
          'discarded',
          null,
        ), reason: '$file|$p');
        final m = await _match(db, r, p);
        expect(m['grams'], double.parse(grams), reason: '$file|$p');
        expect(m['gram_basis'], startsWith(basis), reason: '$file|$p');
      }
      expect(db.nutritionFor(r.id)!.caloriesPerServing, kcal);
      expect(_sodium(db, r), sodium);
      final (p, fdc, grams, basis) = rows.first;
      final raw = nutritionLines(r)[p].raw;
      await applyMatchOverride(db, _fx, r, p, {'raw': raw, 'confirmed': true});
      expect(_row(d.rowOf(db, r, p)), (
        'confirmed',
        fdc,
        grams,
        'discarded',
        null,
      ));
      expect((await _match(db, r, p))['gram_basis'], startsWith(basis));
      expect(db.nutritionFor(r.id)!.caloriesPerServing, kcal);
      final (db2, _, r2) = await d.computed(file);
      await applyMatchOverride(db2, _fx, r2, p, {'raw': raw, 'fdc_id': fdc});
      await applyMatchOverride(db2, _fx, r2, p, {
        'raw': raw,
        'confirmed': true,
      });
      expect(_row(d.rowOf(db2, r2, p)), (
        'confirmed',
        fdc,
        grams,
        'discarded',
        null,
      ));
      expect((await _match(db2, r2, p))['gram_basis'], startsWith(basis));
      final (db3, _, r3) = await d.computed(file);
      await applyMatchOverride(db3, _fx, r3, p, {'raw': raw, 'skipped': true});
      await applyMatchOverride(db3, _fx, r3, p, {'raw': raw, 'skipped': false});
      expect(_row(d.rowOf(db3, r3, p)), (
        'auto',
        fdc,
        grams,
        'discarded',
        null,
      ));
      expect((await _match(db3, r3, p))['gram_basis'], startsWith(basis));
      expect(db3.nutritionFor(r3.id)!.caloriesPerServing, kcal);
    });
  }
}

void _paths() {
  test(
    "E1, E3 typed grams on 0150's eggs |9 (16.41 g of 100): every other line "
    'of the mixture follows at their share, unflagged; another egg record '
    'picked (171287) keeps the dip at 31.11 g',
    () async {
      const file = '0150-oven-fried-chicken.yaml';
      final (db, _, r) = await d.computed(file);
      final raw = nutritionLines(r)[9].raw;
      await applyMatchOverride(db, _fx, r, 9, {'raw': raw, 'grams': 16.41});
      expect(
        {
          for (var p = 9; p <= 16; p++)
            p: d.rowOf(db, r, p).grams?.toStringAsFixed(2),
        },
        {
          9: '16.41',
          10: '2.55',
          11: '0.16',
          12: '0.74',
          13: '0.19',
          14: '0.08',
          15: '0.13',
          16: '0.07',
        },
      );
      expect((await _match(db, r, 11))['gram_basis'], _said);
      expect((await _match(db, r, 11))['grams'], 0.16);
      final (db2, _, r2) = await d.computed(file);
      await applyMatchOverride(db2, _fx, r2, 9, {'raw': raw, 'fdc_id': 171287});
      expect(_row(d.rowOf(db2, r2, 9)), (
        'overridden',
        171287,
        '31.11',
        'discarded',
        null,
      ));
      expect((await _match(db2, r2, 9))['grams'], 31.11);
      expect((await _match(db2, r2, 9))['gram_basis'], startsWith(_said));
    },
  );
  test("E2 0254's flour |5: 50 g typed on the eggs of 100 sets its whisked-in "
      'part too (.3634 × 35.44 + .5 × 44.30 = 35.03 g); with every line of the '
      "mixture skipped that part stays at the dip's share; 20 g typed on the "
      'flour stand, the eggs unmoved', () async {
    const file = '0254-crunchy-oven-fried-fish.yaml';
    Future<void> put(SaltDatabase db, Recipe r, int p, Map<String, Object> b) =>
        applyMatchOverride(db, _fx, r, p, {
          'raw': nutritionLines(r)[p].raw,
          ...b,
        });
    final (db, _, r) = await d.computed(file);
    await put(db, r, 6, {'grams': 50});
    expect(_row(d.rowOf(db, r, 5)), (
      'auto',
      789951,
      '35.03',
      'discarded',
      null,
    ));
    final (db2, _, r2) = await d.computed(file);
    for (var p = 6; p <= 10; p++) {
      await put(db2, r2, p, {'skipped': true});
    }
    // RE-PIN (v146, 2026-12-16): a skip removes only its own line, so the
    // flour part whisked into the eggs stays at the dip's share (was 57.17).
    expect(_row(d.rowOf(db2, r2, 5)), (
      'auto',
      789951,
      '27.15',
      'discarded',
      null,
    ));
    final (db3, _, r3) = await d.computed(file);
    await put(db3, r3, 5, {'grams': 20});
    expect(d.rowOf(db3, r3, 5).grams, 20);
    expect(d.rowOf(db3, r3, 6).grams, 32.21);
  });
  test(
    'E1 the two wordings are one rule: "; let the excess drip off." written '
    "after 0254's and 0525's dip sentences moves no row and no label",
    () async {
      for (final (file, sentence) in [
        (
          '0254-crunchy-oven-fried-fish.yaml',
          'coat the fillet with the egg mixture.',
        ),
        (
          '0525-orange-flavored-chicken.yaml',
          'in the egg whites and turn to coat.',
        ),
      ]) {
        final (db, _, r) = await d.computed(file);
        final before = [for (final m in db.ingredientMatchesFor(r.id)) _row(m)];
        final kcal = db.nutritionFor(r.id)!.caloriesPerServing;
        final edited = r.copyWith(
          steps: [
            for (final s in r.steps)
              s.copyWith(
                text: s.text.replaceFirst(
                  sentence,
                  '${sentence.substring(0, sentence.length - 1)}; let the '
                  'excess drip off.',
                ),
              ),
          ],
        );
        expect(
          edited.steps.where((s) => s.text.contains('excess drip off')),
          hasLength(1),
          reason: file,
        );
        await d.editAndCompute(db, _fx, edited);
        expect(
          [for (final m in db.ingredientMatchesFor(r.id)) _row(m)],
          before,
          reason: file,
        );
        expect(db.nutritionFor(r.id)!.caloriesPerServing, kcal, reason: file);
      }
    },
  );
}

void _neighbours() {
  test(
    'must not move: the egg whites beside the whisked-in flour, a dip with '
    '"excess", a flour part used outside the dip, and the lines of another '
    'ingredient group (or another word) the mixing sentence never means',
    () async {
      for (final (file, position, want) in [
        // E2: the flour never shares W.
        (
          '0206-crunchy-baked-pork-chops.yaml',
          12,
          ('auto', 326698, '19.69', 'discarded', null),
        ),
        // E2: "Sprinkle cubes with 1 teaspoon flour" is no part of the dip.
        (
          '1133-chicken-francese.yaml',
          5,
          ('auto', 789890, '61.79', 'discarded', null),
        ),
        // E3: the salad's oranges ("1 teaspoon of the orange zest"), the
        // garnish's hard-cooked egg, the sauce's flour ("Combine the flour,
        // … and whisk the eggs"), the crumbs' cayenne ("black pepper").
        (
          '0042-almond-crusted-chicken-with-wilted-spinach-salad.yaml',
          9,
          ('auto', 746771, '262.00', 'piece', null),
        ),
        (
          '0233-pork-schnitzel-breaded-pork-cutlets.yaml',
          9,
          ('auto', 173424, '50.00', 'piece', null),
        ),
        (
          '0420-chicken-francese.yaml',
          2,
          ('auto', 789951, '8.86', 'density', null),
        ),
        (
          '0117-nut-crusted-chicken-breasts-with-lemon-and-thyme.yaml',
          8,
          ('auto', 170932, '0.11', 'discarded', null),
        ),
        // A dip sentence with "excess": its own dip, unchanged.
        (
          '0206-crunchy-baked-pork-chops.yaml',
          11,
          ('auto', 747997, '41.86', 'discarded', null),
        ),
        (
          '0420-chicken-francese.yaml',
          10,
          ('auto', 748967, '17.83', 'discarded', null),
        ),
        (
          '0315-oven-fried-onion-rings.yaml',
          1,
          ('auto', 748967, '50.00', 'discarded', null),
        ),
      ]) {
        final (db, _, r) = await d.computed(file);
        expect(_row(d.rowOf(db, r, position)), want, reason: '$file|$position');
      }
    },
  );
  test('E1 the dip sentence each egg line is read into, text only (the H '
      "row's hold note, holdNoteOf): the four new dips; a dip with \"excess\" "
      'keeps its own; none where no line is held as a coat (matzo-brei), for '
      'a transfer (0041), for a brush (1179)', () {
    for (final (file, position, sentence) in [
      (
        '0150-oven-fried-chicken.yaml',
        9,
        'Working with one piece at a time, coat the chicken on both sides with the egg mixture.',
      ),
      (
        '0254-crunchy-oven-fried-fish.yaml',
        6,
        'Using tongs, coat the fillet with the egg mixture.',
      ),
      (
        '0525-orange-flavored-chicken.yaml',
        12,
        'Place half of the chicken pieces in the egg whites and turn to coat.',
      ),
      (
        '1133-chicken-francese.yaml',
        6,
        'Working with 1 cutlet at a time, coat 4 cutlets with egg mixture and gently place in skillet.',
      ),
      (
        '0206-crunchy-baked-pork-chops.yaml',
        11,
        'Using tongs, coat with the egg mixture; let the excess drip off.',
      ),
      (
        '1185-spicy-fried-chicken-sandwiches.yaml',
        2,
        'Working with 1 piece of chicken at a time, dredge in egg mixture, letting excess drip off, then coat with panko mixture, pressing gently to adhere.',
      ),
      // "Stir and fold until matzo is thoroughly coated with egg": no line
      // of it is held as a coat.
      ('1149-matzo-brei.yaml', 4, null),
      // "Transfer 6 pieces to the egg mixture and turn each piece to coat".
      (
        '0041-salad-with-herbed-baked-goat-cheese-and-vinaigrette.yaml',
        2,
        null,
      ),
      // "Brush pastry with egg and sprinkle with salt."
      ('1179-chicken-pot-pie-with-spring-vegetables.yaml', 13, null),
    ]) {
      final r = loadCorpusRecipe(file);
      expect(
        holdNoteOf(r, nutritionLines(r)[position], 'coating'),
        sentence,
        reason: '$file|$position',
      );
    }
  });
}

/// RULE C (the second round's MED-1): which sentences are a dip is read once
/// per index ([stepIndexCounts]' `memo:dipSentences`), at the editor's caps —
/// 400 lines, 115 synthesized steps of "dip"s that never reach an egg. Was
/// 8,901 ms a compute with no memo; 3,827 ms measured with it, 2,118 ms
/// before v145.
void _cost() {
  test(
    'RULE C: 0206 at 400 lines and 120 steps of "egg … dip … with …" '
    'reads its dip sentences once a compute, a GET and a recompute',
    () async {
      final base = loadCorpusRecipe('0206-crunchy-baked-pork-chops.yaml');
      final lines = nutritionLines(base);
      final step = ('egg ${'dip ' * 120}${'with ' * 79}. ' * 12).substring(
        0,
        9990,
      );
      final r = capped(
        base,
        [
          for (final l in lines) l.raw,
          for (var i = lines.length; i < 400; i++) lines[10].raw,
        ],
        [
          for (var i = base.steps.length; i < 120; i++) step,
          for (final s in base.steps) s.text,
        ],
      );
      final db = wp.tempDb();
      wp.saveRecipe(db, r);
      Recipe stored() => db.recipeByIdOrSlug(r.id)!.recipe;
      for (final (name, run) in <(String, Future<void> Function())>[
        ('compute', () => matchAndCompute(db, _fx, stored())),
        ('GET', () => matchesBody(db, _fx, stored())),
        ('recompute', () async => recomputeTotals(db, stored())),
      ]) {
        stepIndexCounts.clear();
        final sw = Stopwatch()..start();
        await run();
        final ms = sw.elapsedMilliseconds;
        final counts = Map.of(stepIndexCounts);
        expectBounded(r, counts, name);
        expect(counts['memo:dipSentences'], 1, reason: name);
        expect(ms, lessThan(backstopMs), reason: '$name: $counts');
      }
    },
  );
}

void main() {
  group(
    'v145: an egg mixture counts at the part that sticks',
    skip: skipIfNoCorpus,
    () {
      _rows();
      _paths();
      _neighbours();
      _cost();
    },
  );
}
