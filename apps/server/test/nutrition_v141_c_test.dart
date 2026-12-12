// Matcher v141, lane C (2026-12-11): "each <piece> with <amount> salt" on an
// amount-less seasoning salt line counts the amount × the PRINTED number of
// pieces — the owner's ruling 3 of that day, "Multiply when printed": "Count
// the amount × the printed number of pieces; keep counting nothing where the
// number is only implied (a bird's two breasts) or unclear." (engine.dart
// `_stepAmountsAt`, `_saltPiecesAt`, `_saltPieceCount`.)
//   C1 the count is PRINTED: (a) on the ingredient line of the piece the
//      clause names, when no step before the salt cuts, halves or divides
//      it; (b) "<n> (words) <pieces>" in a step sentence at or before the
//      salt (a number word counts); (c) the sentence prints the TOTAL —
//      counted once, never amount × n on top of it.
//   C2 nothing where the number is only implied or unclear: the whole line
//      stays the 0 g rule row. (since v142 lane P, 2026-12-11: the line's
//      plain prints count, flagged — the owner's ruling 2 of that day; a
//      count a cut prints counts — ruling 3 and P1;
//      nutrition_v142_p_test.dart.)
//   C3 a "salt mixture" portion is not new salt: never multiplied.
//   C4 the fate is the print's own (`_saltPrintFate`), on every path — the
//      engine row, a pick, a Confirm (the multiplier travels in the read).
// Every valid input is a real corpus recipe; the grams and basis are the
// engine's on 173468 "Salt, table" (the recorded fixture): table salt 6.0133
// g a teaspoon, kosher 3.00 g a teaspoon. The one synthesized input is C3's
// negative path (rack of lamb with its "remaining salt mixture" sentences
// removed: no corpus recipe prints a salt-mixture "each" alone). Corpus-
// backed: every corpus read sits inside a test body; the group skips without
// SALT_CORPUS_DIR.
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
import 'nutrition_v26_cost_test.dart' show capLines, capStep, capSteps, capped;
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

const _porkChops = '0201-pan-seared-thick-cut-pork-chops.yaml';
const _frenchChops =
    '0211-french-style-pork-chops-with-apples-and-calvados.yaml';
const _chickenBreasts =
    '0121-crispy-skinned-chicken-breasts-with-vinegar-pepper-pan-sauce.yaml';
const _fish =
    '0265-poached-fish-fillets-with-crispy-artichokes-and-sherry-tomato-vinaigrette.yaml';
const _porkBelly = '0248-crispy-slow-roasted-pork-belly.yaml';
const _focaccia = '0380-rosemary-focaccia.yaml';
const _brisket =
    '0224-braised-brisket-with-pomegranate-cumin-and-cilantro.yaml';
const _steaks = '0586-ultimate-charcoal-grilled-steaks.yaml';
const _lamb = '0228-roast-rack-of-lamb-with-roasted-red-pepper-relish.yaml';
const _porchetta = '0242-porchetta.yaml';

/// No amount on the line.
const _none = '(no amount on the line) | null';

void main() {
  group(
    'v141 lane C: "each … N teaspoon salt" × the printed pieces',
    skip: skipIfNoCorpus,
    () {
      test("C1 (a): the count on the piece's own ingredient line", () async {
        await _expectCorpus([
          // "4 (12-ounce) bone-in rib loin pork chops"; S1 "Sprinkle each chop
          // with ½ teaspoon salt." — ½ teaspoon table salt × 4.
          (_porkChops, 1, '12.027 from step 1: ½ teaspoon × 4 $_none'),
          // "4 (12- to 14-ounce) bone-in pork rib chops"; S1 "Evenly sprinkle
          // each chop with ¾ teaspoon salt." × 4, and S2's plain ¼ teaspoon
          // read once as lane M reads it.
          (
            _frenchChops,
            1,
            '9.750 from steps 1, 2: ¾ teaspoon × 4 + ¼ teaspoon $_none',
          ),
          // "2 (10- to 12-ounce) bone-in split chicken breasts"; S2 "Evenly
          // sprinkle each breast with ½ teaspoon kosher salt." — the breasts
          // are boned and pounded, never cut in pieces: × 2.
          (_chickenBreasts, 1, '3.000 from step 2: ½ teaspoon × 2 $_none'),
          // "4 (6-ounce) skinless white fish fillets"; S1 "season each fillet
          // with ¼ teaspoon salt." × 4.
          (_fish, 1, '3.000 from step 1: ¼ teaspoon × 4 $_none'),
        ]);
      });
      test('C1 (b): the count printed in a step at or before the salt — a '
          'number word counts', () async {
        await _expectCorpus([
          // S1 "slice pork belly lengthwise into 3 strips …"; "Season skin of
          // each strip evenly with ½ teaspoon salt." × 3, beside the same
          // step's dry-rub 2 tablespoons.
          (
            _porkBelly,
            1,
            '22.500 from step 1: 2 tablespoons + ½ teaspoon × 3 $_none',
          ),
          // S4 "Coat two 9-inch round cake pans …"; "Sprinkle each pan with ½
          // teaspoon kosher salt." × 2, beside S3's 2 teaspoons.
          (
            _focaccia,
            6,
            '9.000 from steps 3, 4: 2 teaspoons + ½ teaspoon × 2 $_none',
          ),
        ]);
      });
      test(
        'C1 (c): a printed TOTAL counts once — never amount × n on top',
        () async {
          await _expectCorpus([
            // "Sprinkle each roast evenly on all sides with 2½ teaspoons salt
            // (5 teaspoons salt total)." — 5 teaspoons once, not 5 + 2½ × 2.
            (_brisket, 1, '15.000 from step 2: 5 teaspoons $_none'),
            // "Sprinkle both sides of each steak with ½ teaspoon salt (2
            // teaspoons total)." — the total, though S1 also prints "four
            // 8-ounce steaks".
            (_steaks, 1, '6.000 from step 1: 2 teaspoons $_none'),
          ]);
        },
      );
      test('C2 / C3 neighbours: an implied or unclear count, a cut piece, a '
          'salt-mixture portion and a brine — the per-piece salt counts '
          'nothing', () async {
        // Re-pinned in v142 lane P (2026-12-11; each was 'rule'): the owner's
        // ruling 2 of that day ("Count the plain salt") counts the plain
        // prints beside an implied or unclear "each", flagged; ruling 3
        // ("Yes, count 4") counts a line's count × a printed cut; and a cut
        // printing "into 2 equal pieces" prints the pieces (P1).
        const piece = '(no amount on the line) | $unprintedPieceSaltFlag';
        await _expectCorpus([
          // A bird's breasts and legs ("each breast", "each leg"): left out;
          // the cavity's teaspoon, S4's and S5's ¼ count.
          (
            '0074-roast-chicken-with-warm-bread-salad.yaml',
            1,
            '4.500 from steps 2, 4, 5: 1 teaspoon + ¼ teaspoon + ¼ teaspoon $piece',
          ),
          // "each thigh" of one turkey: no plain eaten print — still 'rule'.
          ('0159-julia-childs-stuffed-turkey-updated.yaml', 2, 'rule'),
          // "each side of breast": left out; the cavity's and S3's teaspoon.
          (
            '0162-roast-whole-turkey-breast-with-gravy.yaml',
            1,
            '6.000 from steps 2, 3: 1 teaspoon + 1 teaspoon $piece',
          ),
          // "each side of breast, … each leg": left out; the cavity's 4.
          (
            '0175-simple-grill-roasted-turkey.yaml',
            1,
            '15.000 from steps 1, 2: 4 teaspoons + 1 teaspoon $piece',
          ),
          // "season both sides of each with 1 teaspoon salt" — × 1 or × 8:
          // left out; S3's ¼ teaspoon counts.
          (
            '0126-pollo-en-pepitoria-spanish-braised-chicken-with-sherry-and-saffron.yaml',
            1,
            '1.503 from step 3: ¼ teaspoon $piece',
          ),
          // 2 tenderloins halved: "each steak" × 4 (ruling 3).
          (
            '0232-perfect-pan-seared-pork-tenderloin-steaks.yaml',
            1,
            '6.000 from step 2: ½ teaspoon × 4 $_none',
          ),
          // "Cut roast in half … into 2 equal pieces" then "each roast": the
          // cut prints 2 of the line's 1 roast (P1).
          (
            _porchetta,
            4,
            '27.000 from steps 1, 4, 5: 2 teaspoons + 2 teaspoons × 2 + 1 tablespoon $_none',
          ),
          // C3: "4 teaspoons salt mixture under skin of each breast half".
          // RE-PIN (v142 lane A, 2026-12-11; was 'rule'): the mixture's rest
          // goes "into cavity", so it is used whole — its making print once,
          // never × the breasts (A1, nutrition_v142_a_test.dart).
          (
            '0167-easier-roast-turkey-and-gravy.yaml',
            1,
            '36.000 from step 1: 4 tablespoons (no amount on the line) | null',
          ),
          // C3: "¾ teaspoon salt mixture over … each rack" (2 racks).
          // RE-PIN (v142 lane A, 2026-12-11; was 'rule'): the owner's ruling
          // 1 — the mix's making print at 2 of 7 teaspoons (A3).
          (
            _lamb,
            1,
            '5.143 from step 1: 2 tablespoons (no amount on the line) | ${mixShareFlag('2 tablespoons', '2', '7')}',
          ),
          // A brine's "1 cup salt per gallon".
          ('0169-roasted-brined-turkey.yaml', 0, 'rule'),
        ]);
      });
      test('C3 (synthesized negative path): a salt-mixture "each" alone '
          'still refuses — never × the 2 racks', () async {
        // The rack of lamb with its two "remaining salt mixture" sentences
        // removed, so only S1's "Rub ¾ teaspoon salt mixture over entire
        // surface of each rack" can refuse the line.
        final r = loadCorpusRecipe(_lamb);
        final edited = r.copyWith(
          steps: [
            for (final (i, s) in r.steps.indexed)
              if (i == 0)
                s.copyWith(
                  text: s.text.replaceFirst(
                    ' Reserve remaining salt mixture for serving.',
                    '',
                  ),
                )
              else if (i == 2)
                s.copyWith(
                  text: s.text.replaceFirst(
                    ' Serve, passing relish and remaining salt mixture '
                        'separately.',
                    '',
                  ),
                )
              else
                s,
          ],
        );
        expect(edited.steps[0].text, isNot(contains('remaining')));
        expect(edited.steps[2].text, isNot(contains('remaining')));
        expect(
          edited.steps[0].text,
          contains('salt mixture over entire surface of each rack'),
        );
        // RE-PIN (v142 lane A, 2026-12-11; was 'rule'): the portions are
        // still never × the 2 racks as salt of their own (that would be 1½
        // teaspoons, 4.500 g); the owner's ruling 1 counts the mix's making
        // print at the part the portions use, 2 of 7 teaspoons (A3).
        await _expectReadings([
          (
            edited,
            1,
            '5.143 from step 1: 2 tablespoons (no amount on the line) | ${mixShareFlag('2 tablespoons', '2', '7')}',
          ),
        ]);
      });
      test('C4: through the compute, a pick of 173468 and a Confirm — the '
          'multiplier travels in the read', () async {
        const raw = 'Table salt and ground black pepper';
        const basis = 'from step 1: ½ teaspoon × 4 (no amount on the line)';
        final (db, _, r) = await d.computed(_porkChops);
        expect(nutritionLines(r)[1].raw, raw);
        var row = d.rowOf(db, r, 1);
        expect(
          (row.status, row.fdcId, row.gramSource, row.hold),
          ('auto', 173468, 'density', null),
        );
        expect(row.grams, closeTo(12.0265648, 1e-6));
        expect(await _basisOf(db, r, 1), basis);
        final j = jsonDecode(db.nutritionFor(r.id)!.nutrientsJson) as Map;
        expect((j['sodium'] as Map)['amount'], _porkChopsSodium);
        await applyMatchOverride(db, _fx, r, 1, {'raw': raw, 'fdc_id': 173468});
        expect(d.rowOf(db, r, 1).grams, closeTo(12.0265648, 1e-6));
        await applyMatchOverride(db, _fx, r, 1, {
          'raw': raw,
          'confirmed': true,
        });
        for (final at in ['confirmed', 'recomputed']) {
          if (at == 'recomputed') await matchAndCompute(db, _fx, r);
          row = d.rowOf(db, r, 1);
          expect(
            (row.status, row.fdcId, row.gramSource, row.hold),
            ('confirmed', 173468, 'density', null),
            reason: at,
          );
          expect(row.grams, closeTo(12.0265648, 1e-6), reason: at);
          expect(await _basisOf(db, r, 1), basis, reason: at);
        }
      });
      // RULE C: the editor's caps (400 lines, 120 steps of 10,000
      // characters), every sentence an "each chop" print with its count
      // ("Sprinkle 2 chops; sprinkle each chop with ½ teaspoon salt."): the
      // pieces are read once per noun (`_saltPieceReadOf`), each
      // multiplying sentence a look-up. Measured (scratch probe, 2026-12-11,
      // background QoS): 1,659 ms on this tree, 386 ms on base-m (which
      // refuses the line); the first form, a scan of every earlier sentence
      // per multiplying sentence, ran past 5 minutes and was stopped. The
      // count exact, the clock a backstop.
      test('RULE C: "each chop" at the caps — read once per noun', () {
        const sentence =
            'Sprinkle 2 chops; sprinkle each chop with ½ teaspoon salt. ';
        final r = capped(
          loadCorpusRecipe(
            '0713-almost-hands-free-risotto-with-parmesan-and-herbs.yaml',
          ),
          ['Table salt', ...List.filled(capLines - 1, 'Ground black pepper')],
          List.filled(
            capSteps,
            List.filled(capStep ~/ sentence.length, sentence).join().trim(),
          ),
        );
        final line = nutritionLines(r)[0];
        final sw = Stopwatch()..start();
        expect(
          measuredStepSalt(r, line, normalizeItem(lineItemOf(line))),
          isTrue,
        );
        final reads = stepAmountsOf(r, line);
        expect(reads, hasLength(20280));
        expect(sw.elapsedMilliseconds, lessThan(30000));
      });
    },
  );
}

/// pan-seared-thick-cut-pork-chops' sodium a serving through the compute on
/// the recorded fixtures (the replay of the library: 126.06 → 1,291.37).
const _porkChopsSodium = 1291.37;
