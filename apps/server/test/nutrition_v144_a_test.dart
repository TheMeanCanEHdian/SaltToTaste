// Matcher v144, lane A (2026-12-16): the other things mixed into a held
// coat's flour or crumbs — the owner's ruling of 2026-12-16, "Same share
// (Recommended)": butter, oil, baking powder, garlic powder, herbs mixed
// into a breading's flour or crumbs "count at the share of the flour or
// crumbs they are mixed into, under the note the coat already shows".
// (engine.dart `_stationAddInsOf`, `_addInNamedAt`, `_addInPrintsOf`,
// `_m52Plan`'s add-in arm, `_stationAddInRow` at `_m52RowOf`, `_m52Key`,
// `_m52KeysAlike`, `_m52OnConfirm`, `derivedFor`.)
//   (a) an add-in is a line with an amount, no medium of its own, no coat,
//       batter or dip line, that a mixing sentence naming no egg puts into
//       a coat's flour or crumbs before the first sentence that coats the
//       food (and never one a coating sentence names);
//   (b) its station part counts at the share the plan gave THAT station's
//       coat line (the `Flour,` parts' share, else the crumbs');
//   (c) only the part the steps put into the station counts at the share
//       (0149's buttermilk: ¼ cup of 1¼ cups), the rest in full;
//   (d) the row is the plan's: `discarded`, the coat's existing wording
//       and flag (no new string);
//   (e) no share, no change — no budget, a coat counted whole, a share of
//       1 — but a station whose only coat line a person skipped counts its
//       add-ins' station part 0 g.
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

// (file, the coat line whose flag the rows carry, the label's kcal and
// sodium a serving on the fixtures, the moved rows: (line, record, grams,
// the basis's first part)) — the grams are the owner's oracle of
// 2026-12-16 (± 0.02) and the library replay's; base in the comments.
const _oracle = [
  // Butter, shallot, zest, thyme and cayenne cooked in the skillet the
  // crumbs then toast in: the crumbs' f_c .4675 (56.72, 30.00, 4.00, 0.80,
  // 0.23 g whole; 529.40 kcal, 451.26 mg).
  (
    '0117-nut-crusted-chicken-breasts-with-lemon-and-thyme.yaml',
    5,
    471.53,
    450.0,
    [
      (3, 173430, '26.52', _coat),
      (4, 170499, '14.02', _coat),
      (6, 167749, '1.87', _coat),
      (7, 173470, '0.37', _coat),
      (8, 170932, '0.11', _coat),
    ],
  ),
  // The oil the crumbs are toasted in: f_c .8128 (28.00 g).
  (
    '0122-chicken-kiev.yaml',
    7,
    674.77,
    930.42,
    [
      (9, 2710180, '22.76', _coat),
    ],
  ),
  // Step 2's flour: f .1699 on the station part — ¼ cup of the 1¼ cups
  // buttermilk, 2 of the 3 teaspoons pepper, ¾ of each teaspoon garlic
  // powder and paprika, the cayenne less step 1's pinch; the baking powder
  // whole in it (305.00, 6.95, 3.11, 2.32, 0.45, 9.07 g).
  (
    '0149-easier-fried-chicken.yaml',
    8,
    670.17,
    // RE-PIN (Matcher v152): 0149|2's dash of hot sauce on SR 174527, (0.30 ×
    // 26.43 − 0.33 × 6.33) ÷ 4 = +1.45 mg (measured): was 383.22.
    384.67,
    [
      (0, 2705393, '254.36', _keptCoat),
      (3, 170931, '3.11', _keptCoat),
      (4, 171325, '1.18', _keptCoat),
      (5, 171329, '0.88', _keptCoat),
      (6, 170932, '0.17', _keptCoat),
      (9, 172804, '1.54', _coat),
    ],
  ),
  // The oil tossed with the Melba crumbs: f .3026 (56.00 g).
  (
    '0150-oven-fried-chicken.yaml',
    8,
    // RE-PIN (v145, 2026-12-16): the egg dip counts at its share (was
    // 440.07 kcal, 830.85 mg).
    411.06,
    477.62,
    [
      (7, 2710180, '16.95', _coat),
    ],
  ),
  // Oil, shallot, garlic, Parmesan, parsley and thyme: the bread's f .4539
  // (28.00, 10.00, 8.45, 7.09, 7.50, 0.40 g).
  (
    '0206-crunchy-baked-pork-chops.yaml',
    2,
    // RE-PIN (v145, 2026-12-16): the flour whisked into the egg dip counts at
    // its share (was 447.53 kcal, 327.21 mg).
    420.07,
    326.9,
    [
      (3, 2710180, '12.71', _coat),
      (4, 170499, '4.54', _coat),
      (5, 1104647, '3.84', _coat),
      (7, 170848, '3.22', _coat),
      (8, 2709796, '3.40', _coat),
      (9, 173470, '0.18', _coat),
    ],
  ),
  // Pulsed with the bread: f .3634 (28.36, 7.50, 10.00 g).
  (
    '0254-crunchy-oven-fried-fish.yaml',
    0,
    // RE-PIN (v145, 2026-12-16): the egg dip and the flour whisked into it
    // count at its share (was 324.08 kcal, 667.94 mg).
    222.8,
    593.94,
    [
      (1, 173430, '10.31', _coat),
      (3, 2709796, '2.73', _coat),
      (4, 170499, '3.63', _coat),
    ],
  ),
  // A batter's dry line: the batter's f .4720 (0.29 g).
  (
    '0255-fish-and-chips.yaml',
    2,
    1011.14,
    1112.07,
    [
      (6, 170931, '0.14', _coat),
    ],
  ),
  // The flour's f .2402 (0.23 g).
  (
    '0304-chicken-fried-steaks.yaml',
    0,
    480.17,
    922.23,
    [
      (2, 170932, '0.05', _coat),
    ],
  ),
  // The oil toasted into the panko at f_c .6487; the garlic powder in the
  // flour at f_d .4364 (14.00, 4.66 g). The tomato-sauce section is not
  // computed here: no kcal.
  (
    '0416-lighter-chicken-parmesan.yaml',
    3,
    null,
    // RE-PIN (Matcher v148, 2026-12-17): its low-fat mozzarella |10 on the
    // part-skim SR 170847 (619 mg sodium a 100 g; the low-sodium 167735 has 16):
    // was 712.52.
    798.0,
    [
      (1, 2710186, '9.08', _coat),
      (4, 171325, '2.03', _coat),
    ],
  ),
  // Whisked into the cornstarch: f .4010 (2.29, 0.45 g).
  (
    '0525-orange-flavored-chicken.yaml',
    13,
    // RE-PIN (v145, 2026-12-16): the egg-white dip counts at its share (was
    // 573.84 kcal, 1175.63 mg).
    566.92,
    1154.75,
    [
      (14, 175040, '0.92', _coat),
      (15, 170932, '0.18', _coat),
    ],
  ),
  // A batter's dry line: f .7685 (3.01 g).
  (
    '1081-crispy-fish-sandwiches-with-tartar-sauce.yaml',
    6,
    1028.92,
    1332.76,
    [
      (8, 173468, '2.31', _coat),
    ],
  ),
  // Whisked into the flour: f .1087 (13.60, 1.15 g).
  (
    '1084-rhode-islandstyle-fried-calamari.yaml',
    2,
    // RE-PIN (Matcher v152): |6's banana peppers on FNDDS 2710095, (225 ×
    // 0.22 − 186 × 0.27) ÷ 4 kcal, (225 × 14.30 − 186 × 0.13) ÷ 4 mg
    // (measured): was 192.4, 85.27.
    192.22,
    883.6,
    [
      (3, 172804, '1.48', _coat),
      (4, 170931, '0.13', _coat),
    ],
  ),
];

void _rows() {
  for (final (file, coat, kcal, sodium, rows) in _oracle) {
    test(
      '(a)–(d) $file: ${[for (final r in rows) '|${r.$1} ${r.$3} g'].join(', ')} '
      "at the station's share under the coat's own note — the engine row, "
      'the GET, the label; a Confirm, a pick of the own record then a '
      'Confirm, a skip then an un-skip of the first row agree',
      () async {
        final (db, _, r) = await d.computed(file);
        final flag = _flagOf(
          (await _match(db, r, coat))['gram_basis']! as String,
        );
        for (final (p, fdc, grams, said) in rows) {
          expect(_row(d.rowOf(db, r, p)), (
            'auto',
            fdc,
            grams,
            'discarded',
            null,
          ), reason: '$file|$p');
          final m = await _match(db, r, p);
          expect(m['grams'], double.parse(grams), reason: '$file|$p');
          expect(m['gram_basis'], '$said · $flag', reason: '$file|$p');
        }
        expect(db.nutritionFor(r.id)!.caloriesPerServing, kcal);
        expect(_sodium(db, r), sodium);
        final (p, fdc, grams, _) = rows.first;
        final raw = nutritionLines(r)[p].raw;
        final basis = (await _match(db, r, p))['gram_basis'];
        await applyMatchOverride(db, _fx, r, p, {
          'raw': raw,
          'confirmed': true,
        });
        expect(
          _row(d.rowOf(db, r, p)),
          ('confirmed', fdc, grams, 'discarded', null),
        );
        expect((await _match(db, r, p))['gram_basis'], basis);
        final (db2, _, r2) = await d.computed(file);
        await applyMatchOverride(db2, _fx, r2, p, {'raw': raw, 'fdc_id': fdc});
        expect(
          _row(d.rowOf(db2, r2, p)),
          ('overridden', fdc, grams, 'discarded', null),
        );
        await applyMatchOverride(db2, _fx, r2, p, {
          'raw': raw,
          'confirmed': true,
        });
        expect(
          _row(d.rowOf(db2, r2, p)),
          ('confirmed', fdc, grams, 'discarded', null),
        );
        final (db3, _, r3) = await d.computed(file);
        await applyMatchOverride(db3, _fx, r3, p, {
          'raw': raw,
          'skipped': true,
        });
        await applyMatchOverride(db3, _fx, r3, p, {
          'raw': raw,
          'skipped': false,
        });
        expect(_row(d.rowOf(db3, r3, p)), (
          'auto',
          fdc,
          grams,
          'discarded',
          null,
        ));
        expect((await _match(db3, r3, p))['gram_basis'], basis);
      },
    );
  }
}

void _paths() {
  test(
    "(e) a person skips the station's only coat line: the add-in keeps "
    'no share of it (0 g, the existing "counted as 0 g" note); the '
    "un-skip brings 16.95 g back — 0150's crumbs |8 and its oil |7",
    () async {
      const file = '0150-oven-fried-chicken.yaml';
      final (db, _, r) = await d.computed(file);
      final crumbs = nutritionLines(r)[8].raw;
      await applyMatchOverride(db, _fx, r, 8, {'raw': crumbs, 'skipped': true});
      expect(_row(d.rowOf(db, r, 7)), (
        'auto',
        2710180,
        '0.00',
        'discarded',
        null,
      ));
      expect(
        (await _match(db, r, 7))['gram_basis'],
        'discarded in cooking — counted as 0 g',
      );
      await applyMatchOverride(db, _fx, r, 8, {
        'raw': crumbs,
        'skipped': false,
      });
      expect(
        _row(d.rowOf(db, r, 7)),
        ('auto', 2710180, '16.95', 'discarded', null),
      );
    },
  );
  test('typed grams on an add-in stand as typed, through a compute', () async {
    const file = '0149-easier-fried-chicken.yaml';
    final (db, provider, r) = await d.computed(file);
    await applyMatchOverride(db, _fx, r, 0, {
      'raw': nutritionLines(r)[0].raw,
      'grams': 60,
    });
    expect(d.rowOf(db, r, 0).grams, 60);
    await matchAndCompute(db, provider, r);
    expect(d.rowOf(db, r, 0).grams, 60);
    expect((await _match(db, r, 0))['grams'], 60);
  });
}

void _neighbours() {
  test('(e) must not move: no budget, a coat counted whole, a share of 1, '
      'a line with no amount', () async {
    for (final (file, position, want) in [
      // No budget: the cornstarch's sugar, salt and pepper stay held.
      (
        '0235-maple-glazed-pork-tenderloin.yaml',
        7,
        ('auto', 746784, null, null, 'coating'),
      ),
      (
        '0235-maple-glazed-pork-tenderloin.yaml',
        9,
        ('auto', 170931, null, null, 'coating'),
      ),
      // A pressed crust counted whole keeps its add-ins whole.
      (
        '0215-horseradish-crusted-beef-tenderloin.yaml',
        5,
        ('auto', 170499, '10.00', 'portion', null),
      ),
      (
        '0215-horseradish-crusted-beef-tenderloin.yaml',
        8,
        ('auto', 2709796, '7.50', 'portion', null),
      ),
      // A dip's add-ins at the dip's share, as before.
      (
        '0315-oven-fried-onion-rings.yaml',
        5,
        ('auto', 170932, '0.45', 'discarded', null),
      ),
      // Tossed with ALL the cornstarch (share 1) and the coated food itself.
      (
        '0279-crispy-salt-and-pepper-shrimp.yaml',
        3,
        ('auto', 170931, '7.27', 'density', null),
      ),
      (
        '0279-crispy-salt-and-pepper-shrimp.yaml',
        6,
        ('auto', 170932, '0.45', 'portion', null),
      ),
      (
        '0279-crispy-salt-and-pepper-shrimp.yaml',
        0,
        ('auto', 175179, '680.39', 'weight', null),
      ),
      // No amount: stays the 0 g rule row.
      (
        '0206-crunchy-baked-pork-chops.yaml',
        6,
        ('confirmed', null, null, null, null),
      ),
      ('0407-eggplant-parmesan.yaml', 4, ('confirmed', null, null, null, null)),
      (
        '0421-chicken-saltimbocca.yaml',
        2,
        ('confirmed', null, null, null, null),
      ),
      // Coated in the flour mixture, never mixed into it.
      // RE-PIN (Matcher v152): on FNDDS 2710095 by its 150 g cup, the
      // fate unchanged (the v152 replay's row): was 169394, 186.00 g.
      (
        '1084-rhode-islandstyle-fried-calamari.yaml',
        6,
        ('auto', 2710095, '225.00', 'portion', null),
      ),
    ]) {
      final (db, _, r) = await d.computed(file);
      expect(_row(d.rowOf(db, r, position)), want, reason: '$file|$position');
    }
  });
  test('(f) must not move: the egg dips, a filling, a pan fat', () async {
    // RE-PIN (v145, 2026-12-16, the owner's go to count only the part of
    // the egg mixture that sticks): the egg dips with no "excess" are their
    // coat's dips now — each at the dip's share, `discarded` (was the whole
    // line: 0150|9 100.00 piece, |10 15.53 density, |12 4.51 density, 0254|6
    // 100.00 piece, |7 41.40 portion, 0525|12 99.00 piece, 1133|6 150.00
    // piece); still no add-in.
    for (final (file, position, want) in [
      (
        '0150-oven-fried-chicken.yaml',
        9,
        ('auto', 748967, '31.11', 'discarded', null),
      ),
      (
        '0150-oven-fried-chicken.yaml',
        10,
        ('auto', 326698, '4.83', 'discarded', null),
      ),
      (
        '0150-oven-fried-chicken.yaml',
        12,
        ('auto', 173468, '1.40', 'discarded', null),
      ),
      (
        '0254-crunchy-oven-fried-fish.yaml',
        6,
        ('auto', 748967, '32.21', 'discarded', null),
      ),
      (
        '0254-crunchy-oven-fried-fish.yaml',
        7,
        ('auto', 2710204, '13.33', 'discarded', null),
      ),
      (
        '0525-orange-flavored-chicken.yaml',
        12,
        ('auto', 747997, '48.68', 'discarded', null),
      ),
      (
        '1133-chicken-francese.yaml',
        6,
        ('auto', 748967, '53.35', 'discarded', null),
      ),
      (
        '0122-chicken-kiev.yaml',
        0,
        ('auto', 173430, '113.44', 'density', null),
      ),
      ('0122-chicken-kiev.yaml', 2, ('auto', 170499, '10.00', 'portion', null)),
      ('0122-chicken-kiev.yaml', 3, ('auto', 2709796, '3.75', 'portion', null)),
      (
        '0420-chicken-francese.yaml',
        12,
        ('auto', 173430, '12.87', 'discarded', null),
      ),
    ]) {
      final (db, _, r) = await d.computed(file);
      expect(_row(d.rowOf(db, r, position)), want, reason: '$file|$position');
    }
  });
}

void main() {
  group(
    "v144 lane A: a held coat station's other add-ins",
    skip: skipIfNoCorpus,
    () {
      _rows();
      _paths();
      _neighbours();
    },
  );
}
