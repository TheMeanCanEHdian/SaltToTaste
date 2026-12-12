// Matcher v142, lane P (2026-12-11): salt per piece on an amount-less
// seasoning salt line (engine.dart `_stepAmountsAt`, `_saltPieceReadOf`,
// `_saltCutCount`, `_unprintedSaltFlag`, `_perPieceSaltPrint`).
//   P1 a count printed in the cut sentence: "Cut roast in half with grain
//      into 2 equal pieces." under a line of 1 roast is 2 roasts — inside
//      v141's ruling 3, "the printed number of pieces" (porchetta|4).
//   P2 the owner's ruling 3 of 2026-12-11, "Yes, count 4": "a line's printed
//      count times a printed cut ("halve each", "cut each into 3 pieces") is
//      a printed number. An animal's anatomy (a bird's two breasts) stays not
//      counted" (perfect-pan-seared-pork-tenderloin-steaks|1).
//   P3 the owner's ruling 2 of 2026-12-11, "Count the plain salt": a salt
//      sentence refused for "each" with no printed count, or for an
//      uncounted "repeat", leaves out only its own per-piece prints; the
//      line's plain prints count, marked approximate
//      ([unprintedPieceSaltFlag], [unprintedRepeatSaltFlag]). A "per", a
//      "portion", a "remaining" salt and a "salt mixture" still refuse the
//      whole line.
// Every valid input is a real corpus recipe; the grams and basis are the
// engine's on 173468 "Salt, table" (the recorded fixture): table salt 6.0133
// g a teaspoon, kosher 3.00 g a teaspoon. The synthesized inputs are P2's
// negative paths (the tenderloin steps with a trimmed-away part or a second
// cut: no corpus recipe cuts each of a counted food twice before an "each"
// salt). Corpus-backed: every corpus read sits inside a test body; the group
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

/// The engine's reading of [r]'s line at [position] on [salt]: `rule` (the
/// 0 g seasoning rule row) or "<grams to 3> <basis> | <flag>".
String _reading(Recipe r, int position, FdcFood salt) {
  final line = nutritionLines(r)[position];
  final n = normalizeItem(lineItemOf(line));
  if (!measuredStepSalt(r, line, n)) {
    return 'rule';
  }
  final g = stepAmountGrams(r, line, salt, n)!;
  return '${g.grams.toStringAsFixed(3)} ${g.basis} | ${m50FlagOf(r, line)}';
}

/// Reads each (recipe, position, want).
Future<void> _expectReadings(List<(Recipe, int, String)> rows) async {
  final salt = (await _fx.food(173468))!;
  for (final (r, position, want) in rows) {
    expect(_reading(r, position, salt), want, reason: '${r.slug}|$position');
  }
}

/// Each (file, position, want) on its whole corpus recipe.
Future<void> _expectCorpus(List<(String, int, String)> rows) =>
    _expectReadings([
      for (final (file, position, want) in rows)
        (loadCorpusRecipe(file), position, want),
    ]);

/// The matches GET's `gram_basis` of [r]'s line at [position].
Future<Object?> _basisOf(SaltDatabase db, Recipe r, int position) async {
  final body = await matchesBody(db, _fx, r);
  return (((body['items']! as List)[position] as Map)['match']!
      as Map)['gram_basis'];
}

/// The label's sodium a serving.
Object? _sodium(SaltDatabase db, Recipe r) =>
    ((jsonDecode(db.nutritionFor(r.id)!.nutrientsJson) as Map)['sodium']
        as Map)['amount'];

/// [r] with step [i]'s text edited by [edit] (a synthesized negative path).
Recipe _editStep(Recipe r, int i, String Function(String) edit) => r.copyWith(
  steps: [
    for (final (k, s) in r.steps.indexed)
      if (k == i) s.copyWith(text: edit(s.text)) else s,
  ],
);

const _porchetta = '0242-porchetta.yaml';
const _porkBelly = '0248-crispy-slow-roasted-pork-belly.yaml';
const _sirloin = '0220-fennel-coriander-top-sirloin-roast.yaml';
const _tenderloin = '0232-perfect-pan-seared-pork-tenderloin-steaks.yaml';
const _steaks = '0586-ultimate-charcoal-grilled-steaks.yaml';
const _roastChicken = '0074-roast-chicken-with-warm-bread-salad.yaml';
const _turkeyBreast = '0162-roast-whole-turkey-breast-with-gravy.yaml';
const _grillTurkey = '0175-simple-grill-roasted-turkey.yaml';
const _pollo =
    '0126-pollo-en-pepitoria-spanish-braised-chicken-with-sherry-and-saffron.yaml';
const _pommesAnna = '0445-pommes-anna.yaml';
const _julia = '0159-julia-childs-stuffed-turkey-updated.yaml';
const _brinedTurkey = '0169-roasted-brined-turkey.yaml';

/// No amount on the line.
const _none = '(no amount on the line) | null';

/// No amount on the line, the per-piece salt left out.
const _piece = '(no amount on the line) | $unprintedPieceSaltFlag';

/// The tenderloin's line and reading (P2).
const _tenderloinRaw = 'Kosher salt and pepper';
const _tenderloinBasis = 'from step 2: ½ teaspoon × 4 (no amount on the line)';

void main() {
  group('v142 lane P: salt per piece', skip: skipIfNoCorpus, () {
    test('P1: a cut sentence printing "into 2 equal pieces" of the one '
        'roast its line counts makes 2 roasts', () async {
      // S1 "2 teaspoons salt" (the paste); S2 "Cut roast in half with grain
      // into 2 equal pieces."; S4 "Rub sides and bottom of each roast with 2
      // teaspoons salt" × 2; S5 "Combine 1 tablespoon salt" — kosher:
      // (2 + 4 + 3) × 3.00 g.
      await _expectCorpus([
        (
          _porchetta,
          4,
          '27.000 from steps 1, 4, 5: 2 teaspoons + 2 teaspoons × 2 + 1 tablespoon $_none',
        ),
      ]);
    });
    test('P1 neighbours: a count printed as "<n> strips" reads as before; a '
        'line with its own amount is never read from the steps', () async {
      await _expectCorpus([
        // "slice pork belly lengthwise into 3 strips": v141's (b), unchanged.
        (
          _porkBelly,
          1,
          '22.500 from step 1: 2 tablespoons + ½ teaspoon × 3 $_none',
        ),
      ]);
      // "Cut roast lengthwise along grain into 2 equal pieces." then "Rub 1
      // tablespoon kosher salt over each piece." — the salt is its own line,
      // "2 tablespoons kosher salt": the steps never weigh it.
      final r = loadCorpusRecipe(_sirloin);
      final line = nutritionLines(r)[1];
      expect(line.raw, '2 tablespoons kosher salt');
      expect(stepAmountsOf(r, line), isEmpty);
      final (db, _, computed) = await d.computed(_sirloin);
      final row = d.rowOf(db, computed, 1);
      expect((row.fdcId, row.gramSource), (173468, 'density'));
      expect(row.grams, closeTo(18.0, 1e-4));
    });
    test(
      "P2 (ruling 3): a line's printed count × a printed cut — 2 "
      'tenderloins, "Halve each tenderloin crosswise", "each steak" × 4',
      () async {
        await _expectCorpus([
          (_tenderloin, 1, '6.000 $_tenderloinBasis | null'),
        ]);
      },
    );
    test('P2 neighbours: the cut food salted by its own name reads its '
        "printed total once; a bird's two breasts stay uncounted", () async {
      await _expectCorpus([
        // "cut each steak in half crosswise to create four 8-ounce steaks";
        // "(2 teaspoons total)": v141's (c), once.
        (_steaks, 1, '6.000 from step 1: 2 teaspoons $_none'),
        // Anatomy, no cut: "½ teaspoon salt under skin of each breast" is
        // still left out (P3 counts the plain prints beside it).
        (
          _roastChicken,
          1,
          '4.500 from steps 2, 4, 5: 1 teaspoon + ¼ teaspoon + ¼ teaspoon $_piece',
        ),
      ]);
    });
    test('P2 (synthesized negative paths): a trimmed-away part or a second '
        'cut before the salt leaves the number unclear — nothing', () async {
      final r = loadCorpusRecipe(_tenderloin);
      const halve = 'Halve each tenderloin crosswise.';
      expect(r.steps[1].text, contains(halve));
      await _expectReadings([
        (
          _editStep(
            r,
            1,
            (t) => t.replaceFirst(
              halve,
              'Halve each tenderloin crosswise, discarding the thin tail.',
            ),
          ),
          1,
          'rule',
        ),
        (
          _editStep(
            r,
            1,
            (t) => t.replaceFirst(halve, '$halve Cut each steak in half.'),
          ),
          1,
          'rule',
        ),
      ]);
    });
    test('P3 (ruling 2): the plain salt beside per-piece salt whose number '
        'is not printed counts, flagged', () async {
      await _expectCorpus([
        // S2 "Rub ½ teaspoon salt under skin of each breast, ½ teaspoon under
        // skin of each leg, and 1 teaspoon salt onto bird's cavity." — the
        // cavity's teaspoon (its own place, no "each"); S4 ¼; S5 ¼ (kosher).
        (
          _roastChicken,
          1,
          '4.500 from steps 2, 4, 5: 1 teaspoon + ¼ teaspoon + ¼ teaspoon $_piece',
        ),
        // S2 "Rub 1 teaspoon salt onto each side of breast" left out; "Rub 1
        // teaspoon salt onto underside of breast cavity."; S3 1 teaspoon.
        (
          _turkeyBreast,
          1,
          '6.000 from steps 2, 3: 1 teaspoon + 1 teaspoon $_piece',
        ),
        // S1 "Rub 4 teaspoons salt evenly inside cavity of turkey, 1
        // tablespoon salt under skin of each side of breast, and 1 teaspoon
        // salt under skin of each leg." — the cavity's 4; S2 1 teaspoon.
        (
          _grillTurkey,
          1,
          '15.000 from steps 1, 2: 4 teaspoons + 1 teaspoon $_piece',
        ),
        // S2 "season both sides of each with 1 teaspoon salt" (8 thighs or
        // 1: unclear) left out; S3 "add onion and ¼ teaspoon salt" (table).
        (_pollo, 1, '1.503 from step 3: ¼ teaspoon $_piece'),
        // S2's two printed layers of ¼ teaspoon; "Repeat, … seasoning with ¼
        // teaspoon salt …, until no slices remain" is not counted.
        (
          _pommesAnna,
          3,
          '3.007 from step 2: ¼ teaspoon + ¼ teaspoon (no amount on the line) | $unprintedRepeatSaltFlag',
        ),
      ]);
    });
    test('P3 neighbours: no plain eaten print, or a "per" brine — the 0 g '
        'rule row as before', () async {
      await _expectCorpus([
        // "Rub interior of each thigh with ½ teaspoon sage, ½ teaspoon salt,
        // and ¼ teaspoon pepper." — the salt is an item of the "each" list;
        // its other print is S3's brine (¾ cup in 6 quarts, never eaten).
        (_julia, 2, 'rule'),
        // "Dissolve 1 cup salt per gallon cold water …".
        (_brinedTurkey, 0, 'rule'),
      ]);
    });
    // THE PERSON PATH through the real PUT handler (rule 9: one answer on
    // every path): the compute, a pick of 173468, a Confirm, a pick then a
    // Confirm, a skip, a skip then an un-skip — each written, then
    // recomputed. A row reads "<status> <fdc> <grams to 3> <source> <hold> |
    // <GET basis> | <label sodium>"; the multiplier (P2) and the note (P3)
    // travel in the read.
    for (final (file, position, raw, grams, basis, counted, skipped) in [
      (
        _tenderloin,
        1,
        _tenderloinRaw,
        '6.000',
        _tenderloinBasis,
        _tenderloinSodium,
        _tenderloinSkipped,
      ),
      (
        _roastChicken,
        1,
        'Kosher salt and pepper',
        '4.500',
        'from steps 2, 4, 5: 1 teaspoon + ¼ teaspoon + ¼ teaspoon (no amount '
            'on the line) · $unprintedPieceSaltFlag',
        _roastChickenSodium,
        _roastChickenSkipped,
      ),
    ]) {
      final skipBasis = basis.split(' · ').first;
      for (final (name, writes, want) in [
        ('the compute', <Map<String, Object?>>[], 'auto'),
        (
          'a pick of 173468',
          [
            {'fdc_id': 173468},
          ],
          'overridden',
        ),
        (
          'a Confirm',
          [
            {'confirmed': true},
          ],
          'confirmed',
        ),
        (
          'a pick then a Confirm',
          [
            {'fdc_id': 173468},
            {'confirmed': true},
          ],
          'confirmed',
        ),
        (
          'a skip',
          [
            {'skipped': true},
          ],
          'skipped',
        ),
        (
          'a skip then an un-skip',
          [
            {'skipped': true},
            {'skipped': false},
          ],
          'auto',
        ),
      ]) {
        test('THE PERSON PATH on $file|$position: $name', () async {
          final (db, _, r) = await d.computed(file);
          expect(nutritionLines(r)[position].raw, raw);
          for (final body in writes) {
            await applyMatchOverride(db, _fx, r, position, {
              'raw': raw,
              ...body,
            });
          }
          for (final at in ['written', 'recomputed']) {
            if (at == 'recomputed') await matchAndCompute(db, _fx, r);
            final row = d.rowOf(db, r, position);
            expect(
              '${row.status} ${row.fdcId} ${row.grams?.toStringAsFixed(3)} '
              '${row.gramSource} ${row.hold} | '
              '${await _basisOf(db, r, position)} | ${_sodium(db, r)}',
              want == 'skipped'
                  ? 'skipped 173468 $grams density null | $skipBasis | $skipped'
                  : '$want 173468 $grams density null | $basis | $counted',
              reason: at,
            );
          }
        });
      }
    }
  });
}

/// The labels' sodium a serving through the compute on the recorded
/// fixtures, with the line counted and with it skipped (measured on this
/// tree, 2026-12-11; the skipped figure is the base's label, the line
/// counted nothing there; the library's replay: 117.93 → 699.30 and 648.27
/// → 1,084.29, the fixtures' other records a hundredth apart).
const _tenderloinSodium = 699.3;
const _tenderloinSkipped = 117.93;
const _roastChickenSodium = 1084.28;
const _roastChickenSkipped = 648.26;
