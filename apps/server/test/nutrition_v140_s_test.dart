// Matcher v140, lane S (the owner's rulings 2 and 3 of 2026-12-11, the step
// salt the reader dropped although it is eaten): `_lostSaltPrint`'s arms
// change in three ways (engine.dart `_saltPrintRead`).
//   S1 (ruling 2, "Count the salt"): (a'') arm (a) asks for a POT — the
//     print's sentence names water or a brine (`_saltPot`); a marinade's
//     wine the food is drained out of is neither, so its salt counts in
//     full, UNFLAGGED, like the wine (crispy-salt-and-pepper-shrimp|2).
//   S2 (ruling 3b, "Count both"): (d) no longer drops — salt on chicken
//     whose skin the steps discard counts in full, FLAGGED
//     ([stepSaltSkinFlag]).
//   S3 (ruling 3a, "Count both"): (b''') a DRY draw — arm (b) fires but no
//     sentence of the print's step names water, broth, a brine or a soak
//     and nothing rinses the food after it — counts in full, FLAGGED
//     ([stepSaltDrawFlag]).
// A pot of water, a soak, a brine and a rinsed draw stay dropped. A line
// whose counted prints are not all flagged names the flagged amount before
// the flag, as `_notCounted` names amounts ("½ teaspoon approximate (…)").
//
// Every valid input is a real corpus recipe; the grams and basis are the
// engine's on 173468 "Salt, table" (the recorded fixture): table salt 1.22
// g/mL = 6.0133 g a teaspoon, kosher 3.00 g a teaspoon. The library replay
// (rp43, cache-only, calls 0, on a copy of the v140 batch's lib.db) moves
// exactly the six rows pinned here. The synthesized inputs are negative
// paths no corpus recipe has (a rinse after a dry draw; `chicken` alone).
// Corpus-backed: every corpus read sits inside a test body; the group
// skips without SALT_CORPUS_DIR.
// ignore_for_file: lines_longer_than_80_chars
import 'dart:convert';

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

const _shrimp = '0279-crispy-salt-and-pepper-shrimp.yaml';
const _lighter = '0095-lighter-chicken-and-dumplings.yaml';
const _french = '0454-french-style-chicken-and-stuffing-in-a-pot.yaml';
const _salad = '0044-mediterranean-chopped-salad.yaml';
const _latkes = '0689-crispy-potato-latkes.yaml';
const _dumplings = '0506-chinese-pork-dumplings.yaml';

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

/// Through the compute on the fixtures, one row per item (the other three
/// recipes — lighter-chicken-and-dumplings, mediterranean-chopped-salad,
/// chinese-pork-dumplings — hold searches the fixtures never recorded:
/// `unrecorded fixture`; their readings are pinned above): file, position,
/// the row's grams, sodium a serving (the fixtures' records — the
/// library's label after the replay reads 1643.99 and 621.68), the gram
/// basis the matches GET serves.
const _computedRows = [
  (
    _shrimp,
    2,
    4.499980737,
    646.22,
    'from steps 1, 6: 1 teaspoon + ½ teaspoon (no amount on the line)',
  ),
  (
    _french,
    17,
    4.5099618,
    // RE-PIN (Matcher v148, 2026-12-17): the bundle takes the whole
    // sprigs of its "sprigs plus minced" line, the minced part still counts: was
    // 1643.98.
    1642.86,
    'from steps 3, 4: ½ teaspoon + ¼ teaspoon (no amount on the line) · ½ teaspoon $stepSaltSkinFlag',
  ),
  (
    _latkes,
    2,
    6.0132824,
    621.67,
    'from step 1: 1 teaspoon (no amount on the line) · $stepSaltDrawFlag',
  ),
];

void main() {
  group('v140 lane S: step salt the food keeps', skip: skipIfNoCorpus, () {
    test('S1 (ruling 2): crispy-salt-and-pepper-shrimp|2 — the rice-wine '
        "marinade's 1 teaspoon counts in full, unflagged", () async {
      await _expectReadings([
        (
          _shrimp,
          2,
          '4.500 from steps 1, 6: 1 teaspoon + ½ teaspoon (no amount on the line) | null',
        ),
      ]);
    });
    test('S1 neighbours: pots of water stay dropped', () async {
      await _expectReadings([
        // "the boiling water" — the pasta pot's 1 tablespoon.
        (
          '0366-creamy-baked-four-cheese-pasta.yaml',
          2,
          '3.007 from steps 1, 4: ¼ teaspoon + ¼ teaspoon (no amount on the line) · not counted: 1 tablespoon the steps drain off or discard | null',
        ),
        // The skillet of water the eggs poach in.
        ('0728-poached-eggs.yaml', 0, 'rule'),
        // The spice-bundle water the rice boils in.
        // RE-PIN (v140 batch, 2026-12-11, lane K, the owner's ruling 1 —
        // kept share): "reserving ¾ cup cooking liquid" of the 3 quarts
        // its sentence points back at — 1½ teaspoons × ¾ cup / 3 quarts
        // (measured; was 'rule').
        (
          '0566-chicken-biryani.yaml',
          10,
          '0.564 from step 2: 1½ teaspoons (no amount on the line) | approximate (1½ teaspoons counted at ¾ cup of 3 quarts, the part of its cooking liquid the steps keep)',
        ),
      ]);
    });
    test(
      'S2 (ruling 3b): salt on chicken whose skin is discarded counts in '
      'full, flagged — the flagged amount named beside an unflagged one',
      () async {
        await _expectReadings([
          (
            _lighter,
            1,
            '6.013 from step 1: 1 teaspoon (no amount on the line) | $stepSaltSkinFlag',
          ),
          (
            _french,
            17,
            '4.510 from steps 3, 4: ½ teaspoon + ¼ teaspoon (no amount on the line) | ½ teaspoon $stepSaltSkinFlag',
          ),
        ]);
      },
    );
    test('S2 neighbours: chicken whose skin stays on (or comes off before '
        'the salt) keeps its row, unflagged', () async {
      await _expectReadings([
        // "Add chicken, skin side down" — the skin is eaten.
        (
          '0124-chicken-marbella.yaml',
          11,
          '4.500 from step 2: 1½ teaspoons (no amount on the line) | null',
        ),
        // "Remove skin from chicken … and set aside. Sprinkle … with 1¼
        // teaspoons salt" — no skin is discarded after the salt.
        (
          '0127-coq-au-riesling.yaml',
          1,
          '9.020 from steps 1, 4: 1¼ teaspoons + ¼ teaspoon (no amount on the line) | null',
        ),
      ]);
    });
    test('S3 (ruling 3a): a dry draw never rinsed counts in full, flagged', () async {
      await _expectReadings([
        (
          _salad,
          2,
          '6.013 from step 1: 1 teaspoon (no amount on the line) | $stepSaltDrawFlag',
        ),
        (
          _latkes,
          2,
          '6.013 from step 1: 1 teaspoon (no amount on the line) | $stepSaltDrawFlag',
        ),
        // The cabbage's ½ teaspoon (step 2) beside the filling's (step 3).
        // RE-PIN (v140 batch, 2026-12-11, lane K, K0 — S's stopped wording
        // item): the flagged ½ teaspoon is named by its step, since the
        // unflagged one is also ½ teaspoon (was '| ½ teaspoon …').
        (
          _dumplings,
          3,
          '6.013 from steps 2, 3: ½ teaspoon + ½ teaspoon (no amount on the line) | ${stepNamedPrint(2, '½ teaspoon')} $stepSaltDrawFlag',
        ),
      ]);
    });
    test('S3 neighbours: a pot of water, a soak and a used juice do not '
        'move', () async {
      await _expectReadings([
        // A pot of salted water, drained (arm (b)'s pin): the ⅓ cup stays
        // dropped — "Bring 10 cups water to boil" earlier in the step.
        (
          '0700-duck-fatroasted-potatoes.yaml',
          1,
          '3.000 from step 2: 1 teaspoon (no amount on the line) · not counted: ⅓ cup the steps drain off or discard | null',
        ),
        // A brine soak, drained and rinsed; a pot liquid partly kept.
        // RE-PIN (v140 batch, 2026-12-11, lane K, the owner's ruling 1's
        // follow-up "Count in full"): the pot's 1 teaspoon counts in full —
        // its 2½ cups kept and "add water to equal 2½ cups" (measured; was
        // '3.007 from step 5: ½ teaspoon … · not counted: 1½ tablespoons +
        // 1 teaspoon … | null').
        (
          '0103-cuban-style-black-beans-and-rice.yaml',
          0,
          '9.020 from steps 2, 5: 1 teaspoon + ½ teaspoon (no amount on the line) · not counted: 1½ tablespoons the steps drain off or discard | ${toppedUpFlag('1 teaspoon')}',
        ),
        // v139 (b''): its juices are used — counted WITHOUT a flag.
        (
          '0047-panzanella-italian-bread-salad.yaml',
          2,
          '4.510 from steps 1, 2: ¼ teaspoon + ½ teaspoon (no amount on the line) | null',
        ),
      ]);
    });
    test('S3: a RINSED draw stays dropped — in the rest of its step, or a '
        'later sentence naming its food (synthesized negative paths: no '
        'corpus dry draw on an amount-less salt line is rinsed)', () async {
      final salt = (await _fx.food(173468))!;
      final inStep = _editStep(
        _salad,
        0,
        (t) => '$t Rinse and pat dry with paper towels.',
      );
      expect(_reading(inStep, 2, salt), 'rule');
      final later = _editStep(
        _salad,
        1,
        (t) => 'Rinse the drained cucumber and tomatoes. $t',
      );
      expect(_reading(later, 2, salt), 'rule');
      // The control: a later rinse of ANOTHER food leaves the draw counted.
      final other = _editStep(_salad, 1, (t) => 'Rinse the parsley. $t');
      expect(
        _reading(other, 2, salt),
        '6.013 from step 1: 1 teaspoon (no amount on the line) | $stepSaltDrawFlag',
      );
    });
    for (final (file, position, grams, sodium, basis) in _computedRows) {
      test('through the compute: $file|$position on 173468', () async {
        final (db, _, r) = await d.computed(file);
        final row = d.rowOf(db, r, position);
        expect(
          (row.status, row.fdcId, row.gramSource, row.hold),
          ('auto', 173468, 'density', null),
        );
        expect(row.grams, closeTo(grams, 1e-9));
        final n = db.nutritionFor(r.id)!;
        final j = jsonDecode(n.nutrientsJson) as Map;
        expect((j['sodium'] as Map)['amount'], sodium);
        final body = await matchesBody(db, _fx, r);
        final m = ((body['items']! as List)[position] as Map)['match']! as Map;
        expect(m['gram_basis'], basis);
      });
      test(
        'THE PERSON PATH: $file|$position — a pick of 173468 then a '
        "Confirm through the real PUT stores the engine row's grams",
        () async {
          final (db, _, r) = await d.computed(file);
          final raw = nutritionLines(r)[position].raw;
          final engine = d.rowOf(db, r, position).grams!;
          await applyMatchOverride(db, _fx, r, position, {
            'raw': raw,
            'fdc_id': 173468,
          });
          expect(d.rowOf(db, r, position).grams, closeTo(engine, 1e-9));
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
            final body = await matchesBody(db, _fx, r);
            final m =
                ((body['items']! as List)[position] as Map)['match']! as Map;
            expect((m['hold'], m['gram_basis']), (null, basis), reason: at);
          }
        },
      );
    }
  });
}
