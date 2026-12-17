// Matcher v141, lane B (the owner's ruling 2 of 2026-12-11, "Count the
// share": "Same rule as v140: count kept ÷ pot of the salt, marked
// approximate, and stop asking"): a salt LINE with its own amount whose
// whole amount goes into drained cooking water the steps keep a STATED part
// of counts that part, unheld — the same answer v140's `_keptShareAt` gives
// a step print of the line's amount in its sentence (engine.dart
// `lineKeptShareOf`).
//   B1: the six lines of the library (fresh-pasta-without-a-machine|3,
//     pasta-allamatriciana|8, classic-spaghetti-and-meatballs-for-a-crowd|26,
//     foolproof-spaghetti-carbonara|7, french-potato-salad|1,
//     boiled-potatoes-with-black-olive-tapenade|1) count kept ÷ pot of the
//     line, flagged [keptShareFlag], `auto` on 173468, no hold.
//   B2: carbonara's "Pour 1 cup cooking water into liquid measuring cup and
//     discard remainder" keeps 1 cup (`_saltKeptAmount`'s pour arm, narrowed
//     to the act of keeping: "into … measuring cup").
//   B3: such a line is no longer [heldMediumLine] (the review queue, the
//     apply-to-all reach), but the matches GET fills no portion from its
//     line amount (the poured-away whole); a pick, a Confirm, a pick then a
//     Confirm keep the share and its flag; a skip drops it; typed grams stay.
// Every valid input is a real corpus recipe; grams and sodium are the
// engine's on the recorded fixtures (173468 "Salt, table"). The one
// synthesized input is a negative path no corpus recipe has: carbonara's
// kept sentence turned into a pour INTO a pan. Corpus-backed: every corpus
// read sits inside a test body; the group skips without SALT_CORPUS_DIR.
// ignore_for_file: lines_longer_than_80_chars
import 'dart:convert';

import 'package:salt_server/src/db/salt_database.dart';
import 'package:salt_server/src/handlers/nutrition_handlers.dart';
import 'package:salt_server/src/nutrition/engine.dart';
import 'package:salt_shared/salt_shared.dart';
import 'package:test/test.dart';

import 'nutrition_v25_decided_test.dart' as d;
import 'nutrition_writepath_test.dart' as wp;
import 'support/corpus.dart';
import 'support/fdc_fixtures.dart';

final _fx = FixtureProvider(pending: pendingSearches);

const _freshPasta = '0324-fresh-pasta-without-a-machine.yaml';
const _amatriciana = '0332-pasta-allamatriciana.yaml';
const _meatballs = '0358-classic-spaghetti-and-meatballs-for-a-crowd.yaml';
const _carbonara = '0362-foolproof-spaghetti-carbonara.yaml';
const _frenchPotato = '0434-french-potato-salad.yaml';
const _tapenade = '0703-boiled-potatoes-with-black-olive-tapenade.yaml';

/// B1: (file, position, raw, grams, the GET basis, label sodium a serving,
/// label status) — the engine's on the fixtures. Fresh pasta stays partial
/// on its other lines (as in the library); the tapenade reads partial here
/// because this database never computes its "Black Olive Tapenade" section
/// (the library's label turns complete).
final _six = [
  (
    _freshPasta,
    3,
    '1 tablespoon salt',
    1.1274923085909803,
    '1 tablespoon ≈ 15 mL · ${keptShareFlag('1 tablespoon', '1 cup', '4 quarts')}',
    155.3,
    'partial',
  ),
  (
    _amatriciana,
    8,
    '1 tablespoon salt',
    1.1274923085909803,
    '1 tablespoon ≈ 15 mL · ${keptShareFlag('1 tablespoon', '1 cup', '4 quarts')}',
    2091.97,
    'complete',
  ),
  (
    _meatballs,
    26,
    '2 tablespoons table salt',
    0.45099692343639214,
    '2 tablespoon ≈ 30 mL · ${keptShareFlag('2 tablespoons', '½ cup', '10 quarts')}',
    // RE-PIN (Matcher v142, lane B2, 2026-12-11): this pot line is no
    // longer "another salt line" for guard (i), so the SAUCE's "Table salt
    // and ground black pepper" (|21) counts step 4's 1½ teaspoons (9.02 g)
    // on the same label; |26 itself is unchanged (was 1547.82).
    1839.15,
    'complete',
  ),
  // B2: kept by "Pour 1 cup cooking water into liquid measuring cup".
  (
    _carbonara,
    7,
    '1 teaspoon salt',
    0.7516595057294688,
    '1 teaspoon ≈ 5 mL · ${keptShareFlag('1 teaspoon', '1 cup', '2 quarts')}',
    // RE-PIN (Matcher v149, lane F4): the bacon |0 is rule B1's — 224 g raw
    // (1,682.24 mg) → 73.92 g cooked (1,241.86) + 12.90 g grease (19.35):
    // −421.03 mg ÷ 4 = −105.26 (was 804.48).
    699.22,
    'complete',
  ),
  (
    _frenchPotato,
    1,
    '2 tablespoons table salt',
    1.5033246666666664,
    '2 tablespoon ≈ 30 mL · ${keptShareFlag('2 tablespoons', '¼ cup', '6 cups')}',
    182.37,
    'complete',
  ),
  (
    _tapenade,
    1,
    '1 tablespoon salt',
    0.7516623333333332,
    '1 tablespoon ≈ 15 mL · ${keptShareFlag('1 tablespoon', '¼ cup', '6 cups')}',
    79.88,
    'partial',
  ),
];

/// The neighbours that must stay held: (file, position, raw, hold) — a salt
/// pot kept with no stated volume (goi-cuon "reserving water", the shrimp
/// stock "for another use"), and a braise the owner ruled held by name
/// (enchiladas-verdes, R4 2026-10-03).
const _held = [
  (
    '0510-goi-cuo-n-vietnamese-summer-rolls.yaml',
    10,
    '2 teaspoons kosher salt',
    'discarded_medium',
  ),
  ('0285-shrimp-cocktail.yaml', 1, '1 teaspoon table salt', 'discarded_medium'),
  (
    '0488-enchiladas-verdes.yaml',
    4,
    '1½ cups low-sodium chicken broth',
    'partial_pour_away',
  ),
];

/// [d.computed]'s database, the deli ham computed first for carbonara —
/// v149 (lane F4): its bacon is rule B1's, whose cooked part 168322 only a
/// cached search answer holds (as nutrition_v59_test).
Future<(SaltDatabase, FixtureProvider, Recipe)> _computed(String file) async {
  if (file != _carbonara) {
    return d.computed(file);
  }
  final db = wp.tempDb();
  final provider = FixtureProvider(pending: pendingSearches);
  for (final f in [
    '0118-stuffed-chicken-cutlets-with-ham-and-cheddar.yaml',
    file,
  ]) {
    final r = loadCorpusRecipe(f);
    wp.saveRecipe(db, r);
    await matchAndCompute(db, provider, r);
  }
  return (db, provider, loadCorpusRecipe(file));
}

/// The matches GET's item of [r]'s line at [position].
Future<Map<String, Object?>> _item(
  SaltDatabase db,
  Recipe r,
  int position,
) async {
  final body = await matchesBody(db, _fx, r);
  return (body['items']! as List)[position] as Map<String, Object?>;
}

/// The matches GET's `gram_basis` of [r]'s line at [position].
Future<Object?> _basisOf(SaltDatabase db, Recipe r, int position) async =>
    ((await _item(db, r, position))['match']! as Map)['gram_basis'];

/// The label's sodium a serving.
Object? _sodium(SaltDatabase db, Recipe r) =>
    ((jsonDecode(db.nutritionFor(r.id)!.nutrientsJson) as Map)['sodium']
        as Map)['amount'];

void main() {
  group(
    'v141 lane B: a salt LINE in a pot the steps keep a part of',
    skip: skipIfNoCorpus,
    () {
      for (final (file, position, raw, grams, basis, sodium, status) in _six) {
        test('B1: $file|$position counts kept ÷ pot of the line, unheld, '
            'flagged', () async {
          final (db, _, r) = await _computed(file);
          expect(nutritionLines(r)[position].raw, raw);
          final row = d.rowOf(db, r, position);
          expect(
            (row.status, row.fdcId, row.gramSource, row.hold),
            ('auto', 173468, 'density', null),
          );
          expect(row.grams, closeTo(grams, 1e-9));
          expect(await _basisOf(db, r, position), basis);
          expect(_sodium(db, r), sodium);
          expect(db.nutritionFor(r.id)!.status, status);
        });
      }
      test('B4: the neighbours stay held — a pot kept with no stated volume, '
          'a braise the owner held by name', () async {
        for (final (file, position, raw, hold) in _held) {
          final (db, _, r) = await _computed(file);
          final line = nutritionLines(r)[position];
          expect(line.raw, raw);
          final row = d.rowOf(db, r, position);
          expect((row.hold, row.grams), (hold, null), reason: file);
          expect(lineKeptShareOf(r, line), isNull, reason: file);
          expect(heldMediumLine(r, line), isTrue, reason: file);
        }
      });
      test('B2: the pour arm reads the act of keeping, never water poured '
          "over the food (synthesized: no corpus sentence pours a salted pot's "
          'cooking water over the food at a stated volume)', () {
        final r = loadCorpusRecipe(_carbonara);
        final line = nutritionLines(r)[7];
        expect(lineKeptShareOf(r, line)?.share, closeTo(0.125, 1e-6));
        const kept =
            'Pour 1 cup cooking water into liquid measuring cup and discard '
            'remainder.';
        expect(r.steps[1].text, contains(kept));
        final poured = r.copyWith(
          steps: [
            for (final (i, s) in r.steps.indexed)
              if (i == 1)
                s.copyWith(
                  text: s.text.replaceFirst(
                    kept,
                    'Pour 1 cup cooking water over spaghetti and discard '
                    'remainder.',
                  ),
                )
              else
                s,
          ],
        );
        final pouredLine = nutritionLines(poured)[7];
        expect(lineKeptShareOf(poured, pouredLine), isNull);
        expect(heldMediumLine(poured, pouredLine), isTrue);
      });
      test('B3: no longer a held medium, but the matches GET fills no portion '
          'from the line amount (the poured-away whole)', () async {
        for (final (file, position, _, _, _, _, _) in _six) {
          final (db, _, r) = await _computed(file);
          expect(heldMediumLine(r, nutritionLines(r)[position]), isFalse);
          final portions = (await _item(db, r, position))['portions']! as List;
          expect(portions, isNotEmpty, reason: file);
          expect(
            [for (final p in portions) (p as Map)['fill']],
            everyElement(isNull),
            reason: file,
          );
        }
      });
      // THE PERSON PATH on amatriciana|8 through the real PUT handler: each
      // write, then a recompute. The share's row is "<status> <fdc> <grams to
      // 3> <source> <hold> | <GET basis> | <label sodium>".
      final share = _six[1].$4.toStringAsFixed(3);
      final basis = _six[1].$5;
      final counted = _six[1].$6;
      for (final (name, writes, want) in [
        (
          'a pick of 173468',
          [
            {'fdc_id': 173468},
          ],
          'overridden 173468 $share density null | $basis | $counted',
        ),
        (
          'a Confirm',
          [
            {'confirmed': true},
          ],
          'confirmed 173468 $share density null | $basis | $counted',
        ),
        (
          'a pick then a Confirm',
          [
            {'fdc_id': 173468},
            {'confirmed': true},
          ],
          'confirmed 173468 $share density null | $basis | $counted',
        ),
        (
          'a skip',
          [
            {'skipped': true},
          ],
          // The line off the label: the sodium of the line held (base).
          'skipped 173468 $share density null | 1 tablespoon ≈ 15 mL | 1982.72',
        ),
        (
          'a skip then an un-skip',
          [
            {'skipped': true},
            {'skipped': false},
          ],
          'auto 173468 $share density null | $basis | $counted',
        ),
        (
          'typed 2 g',
          [
            {'grams': 2},
          ],
          'overridden 173468 2.000 override null | entered by hand | 2176.51',
        ),
      ]) {
        test('B3: THE PERSON PATH on pasta-allamatriciana|8: $name', () async {
          final (db, _, r) = await d.computed(_amatriciana);
          for (final body in writes) {
            await applyMatchOverride(db, _fx, r, 8, {
              'raw': '1 tablespoon salt',
              ...body,
            });
          }
          for (final at in ['written', 'recomputed']) {
            if (at == 'recomputed') await matchAndCompute(db, _fx, r);
            final row = d.rowOf(db, r, 8);
            expect(
              '${row.status} ${row.fdcId} ${row.grams?.toStringAsFixed(3)} '
              '${row.gramSource} ${row.hold} | ${await _basisOf(db, r, 8)} | '
              '${_sodium(db, r)}',
              want,
              reason: at,
            );
          }
        });
      }
      test('B3: a decision applied to all reaches the line as any line — it '
          'takes the food at the share, unheld', () async {
        final db = wp.tempDb();
        final pasta = loadCorpusRecipe(_freshPasta);
        final r = loadCorpusRecipe(_amatriciana);
        for (final recipe in [pasta, r]) {
          wp.saveRecipe(db, recipe);
          await matchAndCompute(db, _fx, recipe);
        }
        await cachedFood(db, _fx, 746775);
        final applied = await applyMatchOverride(db, _fx, pasta, 3, {
          'raw': '1 tablespoon salt',
          'fdc_id': 746775,
          'apply_to_all': true,
        });
        expect((applied!.lines, applied.recipes), (1, 1));
        final row = d.rowOf(db, r, 8);
        expect(
          '${row.status} ${row.fdcId} ${row.grams?.toStringAsFixed(3)} '
              '${row.gramSource} ${row.hold}',
          'auto 746775 $share density null',
        );
      });
    },
  );
}
