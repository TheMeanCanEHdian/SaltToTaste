// Matcher v143, lane S (2026-12-15): the held coat's station salt — the
// owner's ruling of 2026-12-15, "The flour's share": "The salt goes where
// its flour or crumbs go: it counts at the share of them that sticks, under
// the coat's existing note (no new note)." (engine.dart `_saltPrintRead`'s
// arm (c), `_stationPrintsOf`, `_stationFlourOf`, `_m52Plan`'s station-salt
// arm, `_dipSaltGrams`, `_m52RowOf`, `_m52LineAt`, `derivedFor`.)
//   (a) a coat-station print of an amount-less seasoning salt line counts
//       at the share the plan gives that station's flour or crumbs (the one
//       f; under FNDDS 2706442 the flour's f_d or the crumbs' f_c, by the
//       station the sentence puts the amount in);
//   (b) the line's other counted prints count whole;
//   (c) a brine's, soak's or marinade's print stays as ruled (none);
//   (d) a station print is never the egg dip's (chicken-francese|8: the
//       flour's .1911, never the eggs' .1783).
// Every valid input is a real corpus recipe on the recorded fixtures
// (173468 "Salt, table": 6.0133 g a table-salt teaspoon). The one
// synthesized input is a step edit of a real recipe (the staleness proof).
// Corpus-backed: every corpus read sits inside a test body; the group skips
// without SALT_CORPUS_DIR.
// ignore_for_file: lines_longer_than_80_chars
import 'dart:convert';

import 'package:salt_server/src/db/salt_database.dart';
import 'package:salt_server/src/handlers/nutrition_handlers.dart';
import 'package:salt_server/src/nutrition/engine.dart';
import 'package:salt_server/src/nutrition/matcher.dart';
import 'package:salt_server/src/nutrition/provider.dart';
import 'package:salt_shared/salt_shared.dart';
import 'package:test/test.dart';

import 'nutrition_v25_decided_test.dart' as d;
import 'nutrition_writepath_test.dart' as wp;
import 'support/corpus.dart';
import 'support/fdc_fixtures.dart';

final _fx = FixtureProvider(pending: pendingSearches);

const _coat = 'discarded in cooking — only the coat on the food counted';
const _keptCoat =
    'discarded in cooking — only the part the recipe keeps and the coat on '
    'the food counted';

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

/// The flag a basis carries after its first ` · `.
String _flagOf(String basis) => basis.substring(basis.indexOf(' · ') + 3);

/// The engine's reading of [r]'s line at [position] on [salt]: `rule` (the
/// 0 g seasoning rule row) or its grams to 3.
String _reading(Recipe r, int position, FdcFood salt) {
  final line = nutritionLines(r)[position];
  final n = normalizeItem(lineItemOf(line));
  return measuredStepSalt(r, line, n)
      ? stepAmountGrams(r, line, salt, n)!.grams.toStringAsFixed(3)
      : 'rule';
}

// (file, the salt line, the coat line whose flag it carries, its grams, its
// basis's first part, the label's sodium a serving on the fixtures — the
// grams are the figures the owner ruled on (the replay of 2026-12-15); the
// fixtures' label reads its own records (0416's tomato-sauce section is not
// computed here: 712.8, the library 879.99)).
const _oracle = [
  // "combine the flour, garlic powder, 1 tablespoon salt" (18.04 g) at the
  // flour's f_d .4364.
  // RE-PIN (since v144, 2026-12-16, lane A, the owner's ruling "Same share"):
  // the label's sodium moves with the station's other add-ins, now at the
  // station's share (this test's compute): was 712.8.
  // RE-PIN (Matcher v148, 2026-12-17): its low-fat mozzarella |10 on the
  // part-skim SR 170847 (619 mg sodium a 100 g; the low-sodium 167735 has 16):
  // was 712.52.
  ('0416-lighter-chicken-parmesan.yaml', 5, 3, '7.87', _coat, 798.0),
  // "Mix the flour, 5 teaspoons salt" (30.07 g) at the flour's f .2402.
  // RE-PIN (since v144, 2026-12-16, lane A, the owner's ruling "Same share"):
  // as above: was 922.24.
  ('0304-chicken-fried-steaks.yaml', 1, 0, '7.22', _coat, 922.23),
  // Step 2's ⅛ and step 4's ½ teaspoon in the crumbs (f_c .8128), step
  // 4's ¼ teaspoon in the flour (f_d .2910).
  ('0122-chicken-kiev.yaml', 8, 7, '3.49', _coat, 930.42),
  // "Process the cornflakes, ½ teaspoon salt, … cornstarch" at the plan's
  // one f. RE-PIN (lane M, v147): the cornflakes count on 2708453 and
  // share the budget with the cornstarch — f .3236 (3 g × .3236 = 0.97): was
  // 1.98 g at .6591 (the cornstarch's alone) and 315.42 mg.
  ('0198-crispy-pan-fried-pork-chops.yaml', 5, 0, '0.97', _coat, 268.18),
  // Step 2's teaspoon in the flour (f .1699); step 1's tablespoon is the
  // buttermilk brine's: none (c).
  // RE-PIN (since v144, 2026-12-16, lane A, the owner's ruling "Same share"):
  // as above (the buttermilk's ¼ cup mixed into the flour): was 544.18.
  // RE-PIN (Matcher v152): 0149|2's dash of hot sauce on SR 174527, (0.30 ×
  // 26.43 − 0.33 × 6.33) ÷ 4 = +1.45 mg (measured): was 383.22.
  ('0149-easier-fried-chicken.yaml', 1, 8, '1.02', _coat, 384.67),
  // Step 1's ½ teaspoon on the chicken whole (b) + step 2's ½ teaspoon
  // cooked into the crust at the crumbs' f_c .4675.
  (
    '0117-nut-crusted-chicken-breasts-with-lemon-and-thyme.yaml',
    1,
    5,
    '2.20',
    _keptCoat,
    // RE-PIN (since v144, 2026-12-16, lane A, the owner's ruling "Same share"):
    // as above: was 451.36.
    450.0,
  ),
  // "Pulse the bread, butter, ¼ teaspoon salt" at the bread's f .3634.
  // RE-PIN (since v144, 2026-12-16, lane A, the owner's ruling "Same share"):
  // as above: was 669.3.
  // RE-PIN (since v145, 2026-12-16, the owner's go to count only the part
  // of the egg mixture that sticks): the egg dip |6–|10 at its share — the
  // mayonnaise's sodium: was 667.94.
  ('0254-crunchy-oven-fried-fish.yaml', 2, 0, '0.55', _coat, 593.94),
  // "Combine the flour, 1 teaspoon salt … and whisk the eggs and milk
  // together": the flour's .1911 (d), never the eggs' .1783.
  ('0420-chicken-francese.yaml', 8, 9, '1.15', _coat, 266.08),
];

void _rows() {
  for (final (file, salt, coat, grams, said, sodium) in _oracle) {
    test("(a)–(d) $file|$salt: $grams g under the coat's own note — the "
        'engine row, a Confirm, a pick then a Confirm, a skip then un-skip '
        'and the GET agree', () async {
      final (db, _, r) = await d.computed(file);
      final raw = nutritionLines(r)[salt].raw;
      final engine = ('auto', 173468, grams, 'discarded', null);
      expect(_row(d.rowOf(db, r, salt)), engine);
      expect(_sodium(db, r), sodium);
      final m = await _match(db, r, salt);
      final c = await _match(db, r, coat);
      expect(m['grams'], double.parse(grams));
      expect(m['hold_note'], isNull);
      expect(
        m['gram_basis'],
        '$said · ${_flagOf(c['gram_basis']! as String)}',
      );
      await applyMatchOverride(db, _fx, r, salt, {
        'raw': raw,
        'confirmed': true,
      });
      expect(
        _row(d.rowOf(db, r, salt)),
        ('confirmed', 173468, grams, 'discarded', null),
      );
      expect((await _match(db, r, salt))['gram_basis'], m['gram_basis']);
      final (db2, _, r2) = await d.computed(file);
      await applyMatchOverride(db2, _fx, r2, salt, {
        'raw': raw,
        'fdc_id': 173468,
      });
      expect(
        _row(d.rowOf(db2, r2, salt)),
        ('overridden', 173468, grams, 'discarded', null),
      );
      await applyMatchOverride(db2, _fx, r2, salt, {
        'raw': raw,
        'confirmed': true,
      });
      expect(
        _row(d.rowOf(db2, r2, salt)),
        ('confirmed', 173468, grams, 'discarded', null),
      );
      final (db3, _, r3) = await d.computed(file);
      await applyMatchOverride(db3, _fx, r3, salt, {
        'raw': raw,
        'skipped': true,
      });
      await applyMatchOverride(db3, _fx, r3, salt, {
        'raw': raw,
        'skipped': false,
      });
      expect(_row(d.rowOf(db3, r3, salt)), engine);
      expect((await _match(db3, r3, salt))['gram_basis'], m['gram_basis']);
    });
  }
}

void _paths() {
  test("a person skips the station's flour: the salt keeps no share of it "
      '(0 g, the existing "counted as 0 g" note); the un-skip brings 7.87 g '
      'back', () async {
    const file = '0416-lighter-chicken-parmesan.yaml';
    final (db, _, r) = await d.computed(file);
    final flour = nutritionLines(r)[3].raw;
    await applyMatchOverride(db, _fx, r, 3, {'raw': flour, 'skipped': true});
    expect(_row(d.rowOf(db, r, 5)), (
      'auto',
      173468,
      '0.00',
      'discarded',
      null,
    ));
    expect(
      (await _match(db, r, 5))['gram_basis'],
      'discarded in cooking — counted as 0 g',
    );
    await applyMatchOverride(db, _fx, r, 3, {'raw': flour, 'skipped': false});
    expect(_row(d.rowOf(db, r, 5)), (
      'auto',
      173468,
      '7.87',
      'discarded',
      null,
    ));
  });
  test("staleness: an edit of the station's printed amount stales the label "
      'and recomputes to the new share (synthesized edit of 0304 step 1: '
      '"5 teaspoons salt" → "2 teaspoons salt", 12.03 g × .2402)', () async {
    const file = '0304-chicken-fried-steaks.yaml';
    final (db, provider, r) = await d.computed(file);
    expect(nutritionIsFresh(db, r), isTrue);
    final edited = r.copyWith(
      steps: [
        for (final s in r.steps)
          s.copyWith(
            text: s.text.replaceFirst('5 teaspoons salt', '2 teaspoons salt'),
          ),
      ],
    );
    expect(
      edited.steps.map((s) => s.text).join(),
      contains('2 teaspoons salt'),
    );
    wp.saveRecipe(db, edited);
    expect(nutritionIsFresh(db, edited), isFalse);
    await matchAndCompute(db, provider, edited);
    expect(nutritionIsFresh(db, edited), isTrue);
    expect(
      _row(d.rowOf(db, edited, 1)),
      ('auto', 173468, '2.89', 'discarded', null),
    );
  });
}

void _neighbours() {
  test("must not move: a coat counted whole, a dip's salt; the station's "
      "other add-ins at the station's share (since v144)", () async {
    for (final (file, position, want) in [
      // v142 B3: a pressed-on crust counted whole keeps its salt whole.
      (
        '0215-horseradish-crusted-beef-tenderloin.yaml',
        1,
        ('auto', 173468, '9.75', 'density', null),
      ),
      // v142 ruling 4: a dip's salt at the eggs' share.
      (
        '0115-chicken-katsu-crispy-pan-fried-chicken-cutlets.yaml',
        2,
        ('auto', 173468, '3.21', 'discarded', null),
      ),
      (
        '0042-almond-crusted-chicken-with-wilted-spinach-salad.yaml',
        1,
        ('auto', 173468, '2.68', 'discarded', null),
      ),
      (
        '0315-oven-fried-onion-rings.yaml',
        3,
        ('auto', 173468, '3.01', 'discarded', null),
      ),
      // RE-PIN (since v144, 2026-12-16, lane A, the owner's ruling "Same
      // share"): they count at the station's share under the coat's note —
      // nutrition_v144_a_test.dart (were 4.66 g and 9.07 g `density`; at
      // v143 the other add-ins of a station counted whole, not asked).
      (
        '0416-lighter-chicken-parmesan.yaml',
        4,
        ('auto', 171325, '2.03', 'discarded', null),
      ),
      (
        '0149-easier-fried-chicken.yaml',
        9,
        ('auto', 172804, '1.54', 'discarded', null),
      ),
    ]) {
      final (db, _, r) = await d.computed(file);
      expect(_row(d.rowOf(db, r, position)), want, reason: '$file|$position');
    }
  });
  test('must not move: a coat with no budget holds its salt line; a guard '
      "(i) refusal stays the 0 g rule row (since v143, lane X: the batter's "
      "line and the brine's line are read)", () async {
    final (db, _, r) = await d.computed(
      '0235-maple-glazed-pork-tenderloin.yaml',
    );
    expect(
      _row(d.rowOf(db, r, 8)),
      ('auto', 173468, null, null, 'coating'),
    );
    final salt = (await _fx.food(173468))!;
    // RE-PIN (since v143, 2026-12-15, lane X, the same ruling): the batter
    // left in the bowl (fish-and-chips|7) and the brine's line
    // (crunchy-baked-pork-chops|0) no longer keep their coat-station print
    // out — each line reads it (the plan then counts it at the batter's or
    // the crumbs' share: nutrition_v143_x_test.dart) (was 'rule' for both).
    for (final (file, position, want) in [
      ('0407-eggplant-parmesan.yaml', 4, 'rule'),
      ('0255-fish-and-chips.yaml', 7, '12.027'),
      ('0206-crunchy-baked-pork-chops.yaml', 0, '1.503'),
    ]) {
      expect(
        _reading(loadCorpusRecipe(file), position, salt),
        want,
        reason: '$file|$position',
      );
    }
  });
  // RE-PIN (since v143, 2026-12-15, lane X, the same ruling): lane X builds
  // both lines — each weighs its station print and a pick of 173468 stores
  // the plan's share, 5.68 and 0.68 g `discarded` (was: nothing weighed, no
  // grams).
  test(
    "lane X's: fish-and-chips|7's batter and crunchy-baked-pork-chops|0's "
    'brine line weigh their station print, and a pick of 173468 stores '
    "the plan's share",
    () async {
      final salt = (await _fx.food(173468))!;
      for (final (file, position, weighed, stored) in [
        ('0255-fish-and-chips.yaml', 7, '12.027', '5.68'),
        ('0206-crunchy-baked-pork-chops.yaml', 0, '1.503', '0.68'),
      ]) {
        final r = loadCorpusRecipe(file);
        final line = nutritionLines(r)[position];
        expect(
          stepAmountGrams(
            r,
            line,
            salt,
            normalizeItem(lineItemOf(line)),
          )?.grams.toStringAsFixed(3),
          weighed,
          reason: '$file|$position',
        );
        final (db, _, c) = await d.computed(file);
        await applyMatchOverride(db, _fx, c, position, {
          'raw': line.raw,
          'fdc_id': 173468,
        });
        expect(
          _row(d.rowOf(db, c, position)),
          ('overridden', 173468, stored, 'discarded', null),
          reason: '$file|$position',
        );
      }
    },
  );
}

void main() {
  group("v143 lane S: the held coat's station salt", skip: skipIfNoCorpus, () {
    _rows();
    _paths();
    _neighbours();
  });
}
