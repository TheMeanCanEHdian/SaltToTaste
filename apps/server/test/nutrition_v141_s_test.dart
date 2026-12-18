// Matcher v141, lane S (the owner's ruling 4 of 2026-12-11, "Brine: count
// none": "Treat a salted soak the food is lifted out of like a brine"):
// engine.dart `_soakedSalt`, read by `discardedMediumOf` (so a salt LINE and
// a step print — `_printedSaltMedium` asks the same function of the line as
// if it printed the amount — get one answer). A salt mention's sentence S
// whisks, combines or dissolves it into a liquid other than water
// (buttermilk, milk, wine, juice); a LATER sentence of S's step puts a food
// in and one at or after it leaves it there (refrigerate, let stand / sit /
// rest, set aside for, soak); a sentence after that lifts the food out (a
// dredge, "remove … from the buttermilk|milk|mixture|liquid|bag", "to
// drip"); and no step says "marina…" (a marinade's salt counts: the owner's
// ruling 2 of 2026-12-11, the shrimp). Then the salt is a brine: 0 g.
//
// Every valid input is a real corpus recipe; the grams and basis are the
// engine's on 173468 "Salt, table" (the recorded fixture). The library
// replay (rp43, cache-only, calls 0, on the v141 batch's lib.db replayed on
// lane M) moves exactly one row: easier-fried-chicken|1 back to the 0 g
// seasoning rule row (sodium 2,193.33 → 445.35 mg a serving). The one
// synthesized input is the stated exception no corpus recipe has: a salt
// LINE printing its own amount in such a soak (easier-fried-chicken's "Table
// salt" retyped "1 tablespoon table salt", as a person edits a line).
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
import 'support/corpus.dart';
import 'support/fdc_fixtures.dart';

final _fx = FixtureProvider(pending: pendingSearches);

const _fried = '0149-easier-fried-chicken.yaml';
const _shrimp = '0279-crispy-salt-and-pepper-shrimp.yaml';
const _fajitas = '0484-grilled-chicken-fajitas.yaml';
const _mojo = '0590-grilled-mojo-marinated-skirt-steak.yaml';
const _crispy = '0148-crispy-fried-chicken.yaml';
const _calamari = '1084-rhode-islandstyle-fried-calamari.yaml';

/// The engine's reading of [r]'s line at [position] on [salt]: `rule` (the
/// 0 g seasoning rule row) or "<grams to 3> <basis> | <flag>" — the basis
/// `stepAmountGrams` writes and the flag `m50FlagOf` joins to it.
String _reading(Recipe r, int position, FdcFood salt) {
  final line = nutritionLines(r)[position];
  final n = normalizeItem(lineItemOf(line));
  if (!measuredStepSalt(r, line, n)) {
    return 'rule';
  }
  final g = stepAmountGrams(r, line, salt, n)!;
  return '${g.grams.toStringAsFixed(3)} ${g.basis} | ${m50FlagOf(r, line)}';
}

/// The medium of [r]'s line at [position], as the compute asks it.
DiscardedMedium? _medium(Recipe r, int position) {
  final line = nutritionLines(r)[position];
  return discardedMediumOf(r, line, normalizeItem(lineItemOf(line)));
}

/// easier-fried-chicken with its "Table salt" line retyped "1 tablespoon
/// table salt" — the line printing the amount its step prints (the stated
/// exception: no corpus recipe has the shape).
Recipe _typed() {
  final r = loadCorpusRecipe(_fried);
  return r.copyWith(
    ingredients: [
      for (final g in r.ingredients)
        g.copyWith(
          items: [
            for (final it in g.items)
              if (it.raw == 'Table salt')
                IngredientLine(
                  raw: '1 tablespoon table salt',
                  item: 'table salt',
                  amounts: parseIngredientLine(
                    '1 tablespoon table salt',
                  ).amounts,
                )
              else
                it,
          ],
        ),
    ],
  );
}

/// The row as status|record|grams|source|hold.
String _row(SaltDatabase db, Recipe r, int position) {
  final m = d.rowOf(db, r, position);
  return [m.status, m.fdcId, m.grams, m.gramSource, m.hold].join('|');
}

/// The label's sodium a serving.
Object? _sodium(SaltDatabase db, Recipe r) =>
    ((jsonDecode(db.nutritionFor(r.id)!.nutrientsJson) as Map)['sodium']
        as Map)['amount'];

void main() {
  group(
    'v141 lane S: a salted soak the food is lifted out of',
    skip: skipIfNoCorpus,
    () {
      test("S2 (ruling 4): easier-fried-chicken|1's tablespoon whisked into "
          'the buttermilk the chicken is lifted out of to dredge is a brine, '
          "named \"not counted\"; step 2's coat teaspoon is read (since "
          'v143, 2026-12-15 — before it every print was dropped: the 0 g '
          'rule row)', () async {
        final salt = (await _fx.food(173468))!;
        final r = loadCorpusRecipe(_fried);
        // Both prints are READ (the reader keeps them); the soak drops one,
        // the coat station the other.
        expect(stepAmountsOf(r, nutritionLines(r)[1]), [
          (step: 0, amount: '1 tablespoon'),
          (step: 1, amount: '1 teaspoon'),
        ]);
        // RE-PIN (since v143, 2026-12-15, lane S, the owner's ruling "The
        // flour's share"): step 2's coat-station teaspoon is no longer lost
        // — the engine reads it, and the coat plan counts it at the flour's
        // share (1.02 g, S4); the soak's tablespoon stays the brine ruling 4
        // made it, named "not counted" (was 'rule').
        expect(
          _reading(r, 1, salt),
          '6.013 from step 2: 1 teaspoon (no amount on the line) · not counted: 1 tablespoon the steps leave out of the food | null',
        );
        // S4: the same soak with the amount on the LINE is the same brine.
        expect(_medium(_typed(), 1), DiscardedMedium.brine);
      });

      test('S4: one answer on every path — the engine row, a Confirm, a pick '
          'of 173468 + Confirm and a recompute (since v143: the coat '
          "station's teaspoon at the flour's share, 1.02 g, sodium 544.18 mg "
          'a serving; was no salt, 445.35), and the typed line', () async {
        // RE-PIN (since v143, 2026-12-15, lane S, the owner's ruling "The
        // flour's share"): step 2's coat-station teaspoon counts at the
        // flour's share under the coat's note — one answer on the engine
        // row, a Confirm, a pick of 173468 + Confirm and a recompute: 1.02 g
        // `discarded`, sodium 544.18 mg a serving (was the rule row, no
        // salt, 445.35; a pick alone was 'overridden|173468|null|null|null',
        // the pick + Confirm 'confirmed|173468|0.0|unmeasured|null'). The
        // typed line (the soak's tablespoon on the line, no step print of
        // its own) is ruling 4's brine as before.
        final (db, _, r) = await d.computed(_fried);
        const engine = '173468|1.02|discarded|null';
        expect(_row(db, r, 1), 'auto|$engine');
        // RE-PIN (since v144, 2026-12-16, lane A, the owner's ruling "Same
        // share"): the buttermilk, black pepper, garlic powder, paprika,
        // cayenne and baking powder mixed into the flour count at its share
        // .1699 — the buttermilk's ¼ cup mixed in (its sodium among them), the
        // rest of it the soak's (this test's compute): was 544.18.
        // RE-PIN (Matcher v152): 0149|2's dash of hot sauce on SR 174527, (0.30
        // × 26.43 − 0.33 × 6.33) ÷ 4 = +1.45 mg (measured):
        // was 383.22.
        expect(_sodium(db, r), 384.67);
        final raw = nutritionLines(r)[1].raw;
        await applyMatchOverride(db, _fx, r, 1, {
          'raw': raw,
          'confirmed': true,
        });
        expect(_row(db, r, 1), 'confirmed|$engine');
        final (picked, _, p) = await d.computed(_fried);
        await applyMatchOverride(picked, _fx, p, 1, {
          'raw': raw,
          'fdc_id': 173468,
        });
        expect(_row(picked, p, 1), 'overridden|$engine');
        await applyMatchOverride(picked, _fx, p, 1, {
          'raw': raw,
          'confirmed': true,
        });
        for (final at in ['confirmed', 'recomputed']) {
          if (at == 'recomputed') await matchAndCompute(picked, _fx, p);
          expect(_row(picked, p, 1), 'confirmed|$engine', reason: at);
          expect(_sodium(picked, p), 384.67, reason: at);
        }
        final (typed, _, _) = await d.computed(_fried);
        final t = _typed();
        await d.editAndCompute(typed, _fx, t);
        expect(_row(typed, t, 1), 'auto|173468|0.0|discarded|null');
        // RE-PIN (since v144, 2026-12-16, lane A, the owner's ruling "Same
        // share"): the flour's add-ins at its share, as on the untyped
        // recipe (544.18 → 383.22; measured): was 445.35.
        // RE-PIN (Matcher v152): |2's dash of hot sauce on SR 174527, +1.45
        // mg (measured): was 284.39.
        expect(_sodium(typed, t), 285.84);
      });

      test('NEIGHBOURS: a marinade keeps its salt — the shrimp (tossed WITH '
          'its wine, drained: the owner ruling 2), the fajitas (a '
          '"marinade" the chicken drips off), the mojo (lifted out, the '
          'marinade boiled into the sauce)', () async {
        final salt = (await _fx.food(173468))!;
        final rows = [
          (
            _shrimp,
            2,
            '4.500 from steps 1, 6: 1 teaspoon + ½ teaspoon (no amount on the line) | null',
          ),
          // RE-PIN (v141 owner gate, 2026-12-11): the two prints went into
          // the marinade the chicken is lifted out of ("Whisk … 1 teaspoon
          // salt …", "Add 1 teaspoon salt to remaining marinade") and carry
          // the note the recipe's seven marinade lines carry (was `| null`).
          // The shrimp (drained, no lift) and the mojo (boiled into the
          // sauce) keep none.
          (
            _fajitas,
            7,
            '12.027 from step 1: 1 teaspoon + 1 teaspoon (no amount on the line) | approximate (lifted out of its marinade — how much clings is not written)',
          ),
          (
            _mojo,
            5,
            '4.510 from step 1: ¾ teaspoon (no amount on the line) | null',
          ),
        ];
        for (final (file, position, want) in rows) {
          expect(
            _reading(loadCorpusRecipe(file), position, salt),
            want,
            reason: '$file|$position',
          );
        }
      });

      test('NEIGHBOURS: salt LINES in a dairy soak keep the medium the older '
          'arms give — crispy-fried-chicken|0 a brine by its volume, '
          'rhode-island calamari|1 a salt bath (the milk drips back)', () {
        expect(_medium(loadCorpusRecipe(_crispy), 0), DiscardedMedium.brine);
        expect(
          _medium(loadCorpusRecipe(_calamari), 1),
          DiscardedMedium.saltBath,
        );
      });
    },
  );
}
