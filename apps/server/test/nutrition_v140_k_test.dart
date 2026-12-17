// Matcher v140, lane K (the owner's ruling 1 of 2026-12-11, "kept share",
// and its three follow-ups: "apply everywhere", "count in full", "full
// notes"): a seasoning salt step print dropped to cooking water — by the
// `cookingWater` medium or a `_lostSaltPrint` arm other than a coat
// station — whose liquid the steps keep a STATED part of counts at that
// part (engine.dart `_saltPrintFate` → `_keptShareAt`).
//   K1: share = min(1, kept ÷ pot), both volumes as the recipe prints them
//     ([keptShareFlag]); the pot is S's own printed volumes plus the liquid
//     lines S names, else the last pot volume earlier in S's step, else —
//     S pointing back at "the … water" — the ONLY pot volume the earlier
//     steps print (two such are two pots: none is read).
//   K2: the kept sentence (or the next one) tops the liquid up with water
//     ("add water to equal 2½ cups"): the print counts in full
//     ([toppedUpFlag]).
//   K0: lane S's stopped wording — a flagged amount another counted print
//     shares is named with its step ([stepNamedPrint]: "step 2's ½
//     teaspoon").
// A brine, a salt bath, a partialPourAway braise and a coat station keep
// their medium; a print with no printed pot or kept volume stays dropped.
//
// Every valid input is a real corpus recipe; grams and bases are the
// engine's on 173468 "Salt, table" (the recorded fixture). The library
// replay (rp43, cache-only, calls 0, on a copy of the v140 batch's lib.db,
// lane S applied) moves exactly the 35 rows of this ruling (and the
// dumplings' basis, K0). The one synthesized input is a negative path no
// corpus recipe has: a second pot printed before a cross-step print.
// Corpus-backed: every corpus read sits inside a test body; the group
// skips without SALT_CORPUS_DIR.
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
import 'support/corpus.dart';
import 'support/fdc_fixtures.dart';

final _fx = FixtureProvider(pending: pendingSearches);

const _tostadas = '0491-spicy-mexican-shredded-pork-tostadas.yaml';
const _biryani = '0566-chicken-biryani.yaml';
const _pecorino = '0323-spaghetti-with-pecorino-romano-and-black-pepper.yaml';
const _cuban = '0103-cuban-style-black-beans-and-rice.yaml';
const _austrian = '0056-austrian-style-potato-salad.yaml';
const _carbonara = '0363-classic-spaghetti-alla-carbonara.yaml';
const _bacon = '0332-pasta-with-tomato-bacon-and-onion.yaml';
const _farfalle = '0335-farfalle-with-pesto.yaml';
const _limone =
    '0322-spaghetti-al-limone-spaghetti-with-lemon-and-olive-oil.yaml';
const _orecchiette = '1132-orecchiette-with-broccoli-rabe-and-sausage.yaml';
const _bolognese = '0355-pasta-with-streamlined-bolognese-sauce.yaml';
const _dumplings = '0506-chinese-pork-dumplings.yaml';
const _french = '0454-french-style-chicken-and-stuffing-in-a-pot.yaml';

/// The basis's v121 clause for a print the steps drain off.
const _drained = 'the steps drain off or discard';

/// The engine's reading of [r]'s line at [position] on [salt]: `rule` (the
/// 0 g seasoning rule row) or "<grams to 3> <basis> | <flag>" — the basis
/// `stepAmountGrams` writes (what a Confirm stores) and the flag
/// `m50FlagOf` joins to it.
String _reading(Recipe r, int position, FdcFood salt) {
  final line = nutritionLines(r)[position];
  final n = normalizeItem(lineItemOf(line));
  if (!measuredStepSalt(r, line, n)) {
    return 'rule';
  }
  final g = stepAmountGrams(r, line, salt, n)!;
  return '${g.grams.toStringAsFixed(3)} ${g.basis} | ${m50FlagOf(r, line)}';
}

/// Reads each (file, position, want) on its whole corpus recipe.
Future<void> _expectReadings(List<(String, int, String)> rows) async {
  final salt = (await _fx.food(173468))!;
  for (final (file, position, want) in rows) {
    expect(
      _reading(loadCorpusRecipe(file), position, salt),
      want,
      reason: '$file|$position',
    );
  }
}

/// [file]'s corpus recipe with step [step] (0-based) edited by [edit] — a
/// synthesized negative path.
Recipe _editStep(String file, int step, String Function(String) edit) {
  final r = loadCorpusRecipe(file);
  return r.copyWith(
    steps: [
      for (final (i, s) in r.steps.indexed)
        if (i == step) s.copyWith(text: edit(s.text)) else s,
    ],
  );
}

/// K1, group A (the owner's six; cuban and austrian are K2's, al pastor
/// stays): the print counted at kept ÷ pot.
final _a = [
  // "6 cups water" in S; "Drain the pork, reserving 1 cup cooking liquid."
  (
    _tostadas,
    4,
    '1.002 from step 1: 1 teaspoon (no amount on the line) | ${keptShareFlag('1 teaspoon', '1 cup', '6 cups')}',
  ),
  // S names "water" — the "3 quarts water" line; step 5 reserves ¾ cup.
  (
    _biryani,
    10,
    '0.564 from step 2: 1½ teaspoons (no amount on the line) | ${keptShareFlag('1½ teaspoons', '¾ cup', '3 quarts')}',
  ),
  // "Bring 2 quarts water to a boil" earlier in S's step; "Pour 1½ cups of
  // the cooking water into a liquid measuring cup and discard the
  // remainder".
  (
    _pecorino,
    2,
    '1.691 from step 2: 1½ teaspoons (no amount on the line) | ${keptShareFlag('1½ teaspoons', '1½ cups', '2 quarts')}',
  ),
];

/// K1, group B (pasta and vegetable pots — "apply everywhere"), with the
/// three whose pot is printed in ANOTHER step (property 3) and a two-pot
/// recipe that must take its own pot.
final _b = [
  // Pot in step 1; "When the water comes to a boil, add 1 tablespoon salt
  // and the pasta" in step 3.
  (
    _carbonara,
    8,
    '0.564 from step 3: 1 tablespoon (no amount on the line) | ${keptShareFlag('1 tablespoon', '½ cup', '4 quarts')}',
  ),
  (
    _bacon,
    5,
    '0.564 from step 3: 1 tablespoon (no amount on the line) | ${keptShareFlag('1 tablespoon', '½ cup', '4 quarts')}',
  ),
  (
    _farfalle,
    5,
    '3.570 from steps 3, 4: ½ teaspoon + 1 tablespoon (no amount on the line) | ${keptShareFlag('1 tablespoon', '½ cup', '4 quarts')}',
  ),
  (
    _limone,
    0,
    '4.980 from steps 1, 2: 1 tablespoon + ½ teaspoon (no amount on the line) | ${keptShareFlag('1 tablespoon', '1¾ cups', '4 quarts')}',
  ),
  // The broccoli rabe, then the pasta, in one pot; "reserve 1 cup cooking
  // water" in the next step.
  (
    _orecchiette,
    5,
    '1.127 from step 2: 1 tablespoon (no amount on the line) | ${keptShareFlag('1 tablespoon', '1 cup', '4 quarts')}',
  ),
  // TWO POTS: step 1's "½ cup water" (the sauce's) and step 5's "4 quarts
  // water" (the pasta's) — the print takes its own step's pot.
  (
    _bolognese,
    12,
    '2.067 from steps 4, 5: ¼ teaspoon + 1 tablespoon (no amount on the line) | ${keptShareFlag('1 tablespoon', '½ cup', '4 quarts')}',
  ),
];

/// K2 (follow-up 2, "count in full"): the steps top the kept liquid up.
final _k2 = [
  // "reserving 2½ cups bean cooking liquid. (If you don't have enough bean
  // cooking liquid, add water to equal 2½ cups.)" — step 1's brine stays
  // not counted.
  (
    _cuban,
    0,
    '9.020 from steps 2, 5: 1 teaspoon + ½ teaspoon (no amount on the line) · not counted: 1½ tablespoons $_drained | ${toppedUpFlag('1 teaspoon')}',
  ),
  // "Pour off all but ½ cup cooking liquid (if ½ cup liquid does not
  // remain, add water to make this amount)."
  (
    _austrian,
    4,
    '6.013 from step 1: 1 teaspoon (no amount on the line) | ${toppedUpFlag('1 teaspoon')}',
  ),
];

/// The neighbours that must not move.
final _neighbours = [
  // A pasta pot that reserves NO stated amount: its 1 tablespoon stays
  // drained.
  (
    '0366-creamy-baked-four-cheese-pasta.yaml',
    2,
    '3.007 from steps 1, 4: ¼ teaspoon + ¼ teaspoon (no amount on the line) · not counted: 1 tablespoon $_drained | null',
  ),
  // A partialPourAway braise keeps its medium (the 0 g rule row).
  ('0129-indoor-pulled-chicken.yaml', 5, 'rule'),
  // Counted WHOLE since v138 (never dropped): unchanged.
  (
    '0046-cherry-tomato-salad-with-feta-and-olives.yaml',
    2,
    '1.503 from step 1: ¼ teaspoon (no amount on the line) | null',
  ),
  // The kept thing is a SAUCE (a puree of the pot with its tomatoes): no
  // volume of it is printed — stays (the owner's ruling).
  ('0490-spicy-pork-tacos-al-pastor.yaml', 5, 'rule'),
  // "add cold water to cover by 1 inch": no pot volume — stays.
  // RE-PIN (v141 batch, 2026-12-11, lane M, M2): step 2's ½ teaspoon is
  // read — its sentence's "(if using)" is the chives' — while the pot's 1
  // teaspoon (no pot volume) stays dropped, as this row pins (was 'rule').
  (
    '0692-smashed-potatoes.yaml',
    1,
    '3.007 from step 2: ½ teaspoon (no amount on the line) · not counted: 1 teaspoon $_drained | null',
  ),
  // The first drain after step 2's print is step 3's green beans (another
  // pot); the gemelli's kept amount is stated only at its use — stays.
  // RE-PIN (v142 batch, 2026-12-11, lane C1, KNOWN-GAPS G16): step 2 says
  // "(Do not discard water.)", so its pot ends at the gemelli's drain that
  // reserves the water, and the kept part is the "1¼ cups reserved cooking
  // water" printed at its use: step 2's tablespoon counts at 1¼ cups of 3
  // quarts (measured; was '3.007 from step 4: ½ teaspoon (no amount on the
  // line) · not counted: 1 tablespoon + ¼ teaspoon $_drained | null').
  (
    '0336-pasta-with-pesto-potatoes-and-green-beans.yaml',
    3,
    '4.886 from steps 2, 4: 1 tablespoon + ½ teaspoon (no amount on the line) · not counted: ¼ teaspoon $_drained | ${keptShareFlag('1 tablespoon', '1¼ cups', '3 quarts')}',
  ),
];

/// Through the compute on the fixtures (the recorded rows of the class):
/// file, position, the row's grams on 173468, sodium a serving (the
/// fixtures' records — not the library's: tostadas 759.43 both, cuban
/// 1,373.10 here and 1,374.23 on the library).
const _computedRows = [
  (_tostadas, 4, 1.0022137333333332, 759.43),
  // RE-PIN (v149 lane P1): |0's "plus 2 ounces … for serving" counts, 56.70
  // g × 14.30 mg (the search hit's 171249) ÷ 4 = +202.70 — was 577.83.
  (_pecorino, 2, 1.6912338878913045, 780.53),
  (_cuban, 0, 9.019923599999998, 1373.1),
  (_austrian, 4, 6.0132824, 687.2),
  (_carbonara, 8, 0.5637461542954901, 713.75),
  (_farfalle, 5, 3.57038735429549, 396.78),
  (_limone, 0, 4.979752740034216, 577.4),
  (_orecchiette, 5, 1.1274923085909803, 450.88),
  (_bolognese, 12, 2.06706675429549, 725.35),
];

/// The matches GET's `gram_basis` of [r]'s line at [position].
Future<Object?> _basisOf(SaltDatabase db, Recipe r, int position) async {
  final body = await matchesBody(db, _fx, r);
  return (((body['items']! as List)[position] as Map)['match']!
      as Map)['gram_basis'];
}

void main() {
  group('v140 lane K: a salted cooking liquid kept in part', skip: skipIfNoCorpus, () {
    test('K1 (ruling 1), group A: the print counts at the part of its '
        'cooking liquid the steps keep', () async {
      await _expectReadings(_a);
    });
    test(
      'K1 ("apply everywhere"), group B: pasta and vegetable pots, the '
      'pot read in its own step or — the only one — an earlier step',
      () async {
        await _expectReadings(_b);
      },
    );
    test('K2 ("count in full"): a kept liquid the steps top up with water '
        'counts in full', () async {
      await _expectReadings(_k2);
    });
    test('K0: a flagged amount another counted print shares is named by '
        'its step; one the amount alone names is not', () async {
      await _expectReadings([
        // The cabbage's ½ teaspoon (step 2, a dry draw) beside the
        // filling's ½ teaspoon (step 3, unflagged).
        (
          _dumplings,
          3,
          '6.013 from steps 2, 3: ½ teaspoon + ½ teaspoon (no amount on the line) | ${stepNamedPrint(2, '½ teaspoon')} $stepSaltDrawFlag',
        ),
        // "½ teaspoon" beside a "¼ teaspoon": the amount alone names it.
        (
          _french,
          17,
          '4.510 from steps 3, 4: ½ teaspoon + ¼ teaspoon (no amount on the line) | ½ teaspoon $stepSaltSkinFlag',
        ),
      ]);
    });
    test('the neighbours that must not move', () async {
      await _expectReadings(_neighbours);
    });
    test('the pot reader: a second pot printed before a cross-step print '
        'makes the earlier steps two pots — none is read (synthesized: no '
        'corpus cross-step print has two)', () async {
      final salt = (await _fx.food(173468))!;
      // classic-spaghetti-alla-carbonara: step 2 gains a second pot.
      final twoPots = _editStep(
        _carbonara,
        1,
        (t) => 'Bring 2 cups water to a simmer in a small saucepan. $t',
      );
      expect(_reading(twoPots, 8, salt), 'rule');
      // The control: the same sentence AFTER the print reads step 1's pot.
      final after = _editStep(
        _carbonara,
        2,
        (t) => '$t Bring 2 cups water to a simmer in a small saucepan.',
      );
      expect(_reading(after, 8, salt), _b.first.$3);
    });
    for (final (file, position, grams, sodium) in _computedRows) {
      test('through the compute: $file|$position on 173468', () async {
        final (db, _, r) = await d.computed(file);
        final row = d.rowOf(db, r, position);
        expect(
          (row.status, row.fdcId, row.gramSource, row.hold),
          ('auto', 173468, 'density', null),
        );
        expect(row.grams, closeTo(grams, 1e-9));
        final j = jsonDecode(db.nutritionFor(r.id)!.nutrientsJson) as Map;
        expect((j['sodium'] as Map)['amount'], sodium);
      });
    }
    // THE PERSON PATH on an A row (K1), a B row (K1, the pot in another
    // step) and a K2 row: a pick of 173468 then a Confirm through the real
    // PUT handler keep the share and its flag, and a recompute keeps them.
    for (final (file, position, raw, basis) in [
      (
        _tostadas,
        4,
        'Table salt',
        'from step 1: 1 teaspoon (no amount on the line) · ${keptShareFlag('1 teaspoon', '1 cup', '6 cups')}',
      ),
      (
        _carbonara,
        8,
        'Table salt and ground black pepper',
        'from step 3: 1 tablespoon (no amount on the line) · ${keptShareFlag('1 tablespoon', '½ cup', '4 quarts')}',
      ),
      (
        _cuban,
        0,
        'Table salt',
        'from steps 2, 5: 1 teaspoon + ½ teaspoon (no amount on the line) · not counted: 1½ tablespoons $_drained · ${toppedUpFlag('1 teaspoon')}',
      ),
    ]) {
      test('THE PERSON PATH: $file|$position, a pick of 173468 then a '
          'Confirm', () async {
        final grams = _computedRows.firstWhere((c) => c.$1 == file).$3;
        final (db, _, r) = await d.computed(file);
        expect(nutritionLines(r)[position].raw, raw);
        expect(await _basisOf(db, r, position), basis);
        await applyMatchOverride(db, _fx, r, position, {
          'raw': raw,
          'fdc_id': 173468,
        });
        expect(d.rowOf(db, r, position).grams, closeTo(grams, 1e-9));
        await applyMatchOverride(db, _fx, r, position, {
          'raw': raw,
          'confirmed': true,
        });
        for (final at in ['confirmed', 'recomputed']) {
          if (at == 'recomputed') await matchAndCompute(db, _fx, r);
          final row = d.rowOf(db, r, position);
          expect(
            (row.status, row.fdcId, row.gramSource, row.hold),
            ('confirmed', 173468, 'density', null),
            reason: at,
          );
          expect(row.grams, closeTo(grams, 1e-9), reason: at);
          expect(await _basisOf(db, r, position), basis, reason: at);
        }
      });
    }
  });

  // The owner gate (2026-12-11): the five note wordings the owner approved
  // that day (the dialog's "Full notes"), letter for letter, written here —
  // never read from the lib. No corpus: this runs wherever the suite does.
  test('the owner-approved wordings of the v140 notes, letter for letter', () {
    expect(
      stepSaltSkinFlag,
      'approximate (the skin it seasons is discarded — how much salt goes '
      'with it is not written)',
    );
    expect(
      stepSaltDrawFlag,
      'approximate (salted, then drained without a rinse — how much salt '
      'drains off is not written)',
    );
    expect(
      keptShareFlag('1½ teaspoons', '1½ cups', '2 quarts'),
      'approximate (1½ teaspoons counted at 1½ cups of 2 quarts, the part '
      'of its cooking liquid the steps keep)',
    );
    expect(
      toppedUpFlag('1 teaspoon'),
      'approximate (1 teaspoon counted in full: the steps keep its cooking '
      'liquid and add water if it runs short)',
    );
    expect(
      '${stepNamedPrint(2, '½ teaspoon')} $stepSaltDrawFlag',
      "step 2's ½ teaspoon approximate (salted, then drained without a "
          'rinse — how much salt drains off is not written)',
    );
  });
}
