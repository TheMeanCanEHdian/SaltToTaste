// Matcher v142, lane A — salt mixtures (engine.dart `_seasoningMixesOf`):
//   A1 a seasoning mix the steps make and NAME ("salt mixture", "spice
//     rub") whose rest a sentence spreads on the food ("remaining … salt
//     mixture", no reserve / serve / pass) is used WHOLE: the amount-less
//     salt line counts the mix's making print once; a salt print in a
//     sentence naming the mix (a portion of it) is dropped and refuses
//     nothing (italian-style-grilled-chicken|7, easier-roast-turkey-and-
//     gravy|1). It reads a PRINTED total — never × a bird's breasts.
//   A2 guard (ii)'s "remaining" noun ends at " and ": in "combine the
//     remaining ingredients and salt" what remains is the ingredients
//     (american-potato-salad-with-hard-cooked-eggs-and-sweet-pickles|2).
//   A3 the owner's ruling 1 of 2026-12-11, "Count the part used": a mix
//     the steps put only part of on the food counts EVERY line of it at
//     used ÷ total (the printed portions × the printed pieces ÷ the sum of
//     the mix's printed volumes), flagged [mixShareFlag]; what the steps
//     reserve, serve or pass is not counted (barbecued-baby-back-ribs: 6 of
//     12 teaspoons; roast-rack-of-lamb-with-roasted-red-pepper-relish: 2
//     of 7). The same answer on every path: the engine row, a pick, a
//     Confirm, a pick + Confirm, a skip then un-skip, and the matches GET
//     (no portion fill: the line amount is the whole mix's part).
// Every valid input is a real corpus recipe; grams, labels and bases are
// the engine's on the recorded fixtures (173468 "Salt, table": table salt
// 6.0133 g a teaspoon, kosher 3.00 g). The one synthesized input is A2's
// negative path no library row has (a salt that remains before " and ").
// Corpus-backed: every corpus read
// sits inside a test body; the group skips without SALT_CORPUS_DIR.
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

const _ribs = '0616-barbecued-baby-back-ribs.yaml';
const _lamb = '0228-roast-rack-of-lamb-with-roasted-red-pepper-relish.yaml';
const _chicken = '0423-italian-style-grilled-chicken.yaml';
const _turkey = '0167-easier-roast-turkey-and-gravy.yaml';
const _potato =
    '0055-american-potato-salad-with-hard-cooked-eggs-and-sweet-pickles.yaml';

/// The engine's reading of [r]'s amount-less salt line at [position]:
/// `rule` (the 0 g seasoning rule row) or "<grams to 3> <basis> | <flag>".
String _reading(Recipe r, int position, FdcFood salt) {
  final line = nutritionLines(r)[position];
  final n = normalizeItem(lineItemOf(line));
  if (!measuredStepSalt(r, line, n)) {
    return 'rule';
  }
  final g = stepAmountGrams(r, line, salt, n)!;
  return '${g.grams.toStringAsFixed(3)} ${g.basis} | ${m50FlagOf(r, line)}';
}

Future<void> _expectCorpus(List<(String, int, String)> rows) async {
  final salt = (await _fx.food(173468))!;
  for (final (file, position, want) in rows) {
    expect(
      _reading(loadCorpusRecipe(file), position, salt),
      want,
      reason: '$file|$position',
    );
  }
}

/// "<status> <fdc> <grams to 3> <source> <hold> | <GET basis> | <label
/// sodium> | <the GET's portion fills>" of [r]'s line [k].
Future<String> _row(SaltDatabase db, Recipe r, int k) async {
  final body = await matchesBody(db, _fx, r);
  final item = (body['items']! as List)[k] as Map<String, Object?>;
  final row = d.rowOf(db, r, k);
  final n = jsonDecode(db.nutritionFor(r.id)!.nutrientsJson) as Map;
  return '${row.status} ${row.fdcId} ${row.grams?.toStringAsFixed(3)} '
      '${row.gramSource} ${row.hold} | '
      '${(item['match'] as Map?)?['gram_basis']} | '
      '${(n['sodium'] as Map)['amount']} | '
      '${[for (final p in item['portions']! as List) (p as Map)['fill']]}';
}

final _six = mixShareFlag(null, '6', '12');

void main() {
  group('v142 lane A: salt mixtures', skip: skipIfNoCorpus, () {
    test(
      'A1: a salt mixture the steps use whole counts its making print '
      'once — its portions are not counted again and refuse nothing',
      () async {
        await _expectCorpus([
          (
            _chicken,
            7,
            '9.020 from step 3: 1½ teaspoons (no amount on the line) | null',
          ),
          (
            _turkey,
            1,
            '36.000 from step 1: 4 tablespoons (no amount on the line) | null',
          ),
        ]);
        for (final (file, sodium) in [
          (_chicken, 1056.76),
          (_turkey, 1867.41),
        ]) {
          final (db, _, r) = await d.computed(file);
          final n = jsonDecode(db.nutritionFor(r.id)!.nutrientsJson) as Map;
          expect((n['sodium'] as Map)['amount'], sodium, reason: file);
        }
      },
    );
    test('A1 neighbours: a mixture read already, a mix whose salt line '
        'carries its own amount, a portion of a reserved mixture', () async {
      await _expectCorpus([
        // Its "salt–baking powder mixture" is no mix name: as before.
        (
          '0147-roasted-cornish-game-hens.yaml',
          1,
          '18.000 from step 3: 1 tablespoon + 1 tablespoon (no amount on the line) | null',
        ),
        // "½ teaspoon salt mixture" on the chops: a portion of |1's mix.
        (_lamb, 9, 'rule'),
      ]);
      // "repeat with remaining salt mixture": used whole, its line's own
      // amount counted as written — no share.
      final flank = loadCorpusRecipe(
        '0193-pan-seared-flank-steak-with-mustard-chive-butter.yaml',
      );
      expect(nutritionLines(flank)[1].raw, '2 teaspoons kosher salt');
      expect(lineKeptShareOf(flank, nutritionLines(flank)[1]), isNull);
    });
    test('A2: "the remaining ingredients and salt" — what remains is the '
        'ingredients', () async {
      await _expectCorpus([
        (
          _potato,
          2,
          '3.007 from step 3: ½ teaspoon (no amount on the line) | null',
        ),
      ]);
    });
    test('A2 neighbours: "remaining … salt" before " and " still '
        'refuses', () async {
      await _expectCorpus([
        // "add the remaining 1½ teaspoons salt and the macaroni".
        ('0301-stovetop-macaroni-and-cheese.yaml', 2, 'rule'),
        // "add the mushrooms and the remaining ¼ teaspoon salt".
        ('0457-beef-burgundy.yaml', 10, 'rule'),
      ]);
      // SYNTHESIZED (no library row's refusal rests on a "remaining … salt"
      // noun — measured by a replay with that check dropped: 0 rows move):
      // the salt BEFORE " and " remains, so the line is still refused.
      final r = loadCorpusRecipe(_potato);
      const said = 'the remaining ingredients and salt';
      expect(r.steps[3].text.toLowerCase(), contains(said));
      final edited = r.copyWith(
        steps: [
          for (final (i, s) in r.steps.indexed)
            if (i == 3)
              s.copyWith(
                text: s.text.replaceFirst(
                  RegExp(said, caseSensitive: false),
                  'the remaining salt and the ingredients',
                ),
              )
            else
              s,
        ],
      );
      final salt = (await _fx.food(173468))!;
      expect(_reading(edited, 2, salt), 'rule');
    });
    test('A3 (ruling 1): the ribs count every line of the rub at 6 of 12 '
        'teaspoons', () async {
      final (db, _, r) = await d.computed(_ribs);
      final want = [
        (
          0,
          'auto 173468 2.255 density null | from step 2: ¾ teaspoon (no amount on the line) · not counted: ½ cup the steps leave out of the food · ${mixShareFlag('¾ teaspoon', '6', '12')}',
        ),
        (
          3,
          'auto 171329 4.054 density null | 1 tablespoon ≈ 15 mL + ½ teaspoon paprika · $_six',
        ),
        (4, 'auto 170923 1.855 density null | 1 3/4 teaspoon ≈ 9 mL · $_six'),
        (5, 'auto 171319 2.033 density null | 1 1/2 teaspoon ≈ 7 mL · $_six'),
        (
          6,
          'auto 168833 3.101 density null | 1 1/2 teaspoon ≈ 7 mL · approximate (ATK: 1 cup packed brown sugar = 7 ounces) · $_six',
        ),
        (7, 'auto 170933 1.208 density null | 1 teaspoon ≈ 5 mL · $_six'),
        (8, 'auto 171328 0.370 density null | 3/4 teaspoon ≈ 4 mL · $_six'),
        (
          9,
          'auto 170932 0.450 portion null | 1/2 teaspoon · USDA portion · $_six',
        ),
      ];
      for (final (k, row) in want) {
        final got = await _row(db, r, k);
        expect(got.split(' | ').take(2).join(' | '), row, reason: '|$k');
      }
      expect((await _row(db, r, 0)).split(' | ')[2], '492.54');
      expect(
        mixShareFlag(null, '6', '12'),
        'approximate (counted at 6 of 12 teaspoons, the part of the seasoning mix the steps use)',
      );
    });
    test('A3 (ruling 1): the lamb counts 2 of 7 teaspoons of its salt and '
        'cumin mix; the rest passed at the table is not counted', () async {
      final (db, _, r) = await d.computed(_lamb);
      expect(
        await _row(db, r, 1),
        'auto 173468 5.143 density null | from step 1: 2 tablespoons (no amount on the line) · ${mixShareFlag('2 tablespoons', '2', '7')} | 683.1 | [null, null, null, null]',
      );
      expect(
        await _row(db, r, 2),
        'auto 170923 0.606 density null | 1 teaspoon ≈ 5 mL · ${mixShareFlag(null, '2', '7')} | 683.1 | [null, null]',
      );
      // The relish beside it: as before.
      expect(
        await _row(db, r, 6),
        'auto 748608 53.646 portion null | 1/4 cup · USDA portion · nutrients of "Oil, olive, salad or cooking" | 683.1 | [null]',
      );
    });
    test('A3 neighbours: a mix whose rest the steps also put on the food, a '
        'portion reserved for another use — counted whole, as before', () {
      for (final (file, position, raw) in [
        // "Reserve ½ teaspoon spice mixture. Rub remaining spice mixture
        // evenly over surface of both tenderloins."
        (
          '0602-grilled-pork-tenderloin-with-grilled-pineapplered-onion-salsa.yaml',
          0,
          '1½ teaspoons kosher salt',
        ),
        // "Measure 2 teaspoons of the mixture … set aside for the sauce.
        // Transfer the remaining spice rub to a large plate."
        ('0203-skillet-barbecued-pork-chops.yaml', 3, '1 tablespoon paprika'),
      ]) {
        final r = loadCorpusRecipe(file);
        final line = nutritionLines(r)[position];
        expect(line.raw, raw, reason: file);
        expect(lineKeptShareOf(r, line), isNull, reason: file);
      }
    });
    // THE PERSON PATH through the real PUT: a ribs rub line (a line with
    // its own amount) and the lamb's amount-less salt line (a step print).
    for (final (file, k, raw, fdc, counted, skipped) in [
      (
        _ribs,
        5,
        '1½ teaspoons chili powder',
        171319,
        'density null | 1 1/2 teaspoon ≈ 7 mL · $_six | 492.54 | [null, null]',
        '1 1/2 teaspoon ≈ 7 mL | 477.97 | [null, null]',
      ),
      (
        _lamb,
        1,
        'Kosher salt and pepper',
        173468,
        'density null | from step 1: 2 tablespoons (no amount on the line) · ${mixShareFlag('2 tablespoons', '2', '7')} | 683.1 | [null, null, null, null]',
        'from step 1: 2 tablespoons (no amount on the line) | 184.79 | [null, null, null, null]',
      ),
    ]) {
      final grams = k == 5 ? '2.033' : '5.143';
      for (final (name, writes, want) in [
        (
          'a pick',
          [
            {'fdc_id': fdc},
          ],
          'overridden $fdc $grams $counted',
        ),
        (
          'a Confirm',
          [
            {'confirmed': true},
          ],
          'confirmed $fdc $grams $counted',
        ),
        (
          'a pick then a Confirm',
          [
            {'fdc_id': fdc},
            {'confirmed': true},
          ],
          'confirmed $fdc $grams $counted',
        ),
        (
          'a skip',
          [
            {'skipped': true},
          ],
          'skipped $fdc $grams density null | $skipped',
        ),
        (
          'a skip then an un-skip',
          [
            {'skipped': true},
            {'skipped': false},
          ],
          'auto $fdc $grams $counted',
        ),
      ]) {
        test('A3: THE PERSON PATH on $file|$k: $name', () async {
          final (db, _, r) = await d.computed(file);
          for (final body in writes) {
            await applyMatchOverride(db, _fx, r, k, {'raw': raw, ...body});
          }
          for (final at in ['written', 'recomputed']) {
            if (at == 'recomputed') await matchAndCompute(db, _fx, r);
            expect(await _row(db, r, k), want, reason: at);
          }
        });
      }
    }
  });
}
