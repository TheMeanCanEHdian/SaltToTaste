// Matcher v139, lane S (docs/KNOWN-GAPS.md section 1, the "v131" line "One
// salt amount that is eaten but that the step reader thinks is lost …"; the
// orchestrator's ruling of 2026-12-10 under the owner's standing matcher
// authorization): `_lostSaltPrint`'s arm (b) — the rest of the print's step
// drains — is also off when the drain's liquid is CAUGHT and then USED (b''):
// the step drains over a bowl ("a colander set over a bowl") AND a later
// sentence uses the juices of a food the print's sentence names ("into the
// tomato juices"). Both halves are needed.
//
// Every valid input is a real corpus recipe; the grams and basis are the
// engine's on 173468 "Salt, table" (the recorded fixture): table salt 1.22
// g/mL = 6.0133 g a teaspoon. The library replay (rp43, cache-only, calls 0,
// on a copy of the v139 batch's lib.db) moves exactly this one row:
// panzanella|2 1.5033206 → 4.5099618 g. The one synthesized input is a
// negative path no corpus recipe has (panzanella with its bowl removed).
// Corpus-backed: every corpus read sits inside a test body; the group skips
// without SALT_CORPUS_DIR.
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

const _panzanella = '0047-panzanella-italian-bread-salad.yaml';

/// The engine's reading of [r]'s line at [position] on [salt]: `rule` (the
/// 0 g seasoning rule row) or "<grams to 3> <basis>".
String _reading(Recipe r, int position, FdcFood salt) {
  final line = nutritionLines(r)[position];
  final n = normalizeItem(lineItemOf(line));
  if (!measuredStepSalt(r, line, n)) {
    return 'rule';
  }
  final g = stepAmountGrams(r, line, salt, n)!;
  return '${g.grams.toStringAsFixed(3)} ${g.basis}';
}

/// Panzanella's line 2 "Table salt and ground black pepper": step 1's ¼
/// teaspoon (the bread) and step 2's ½ teaspoon — "Gently toss the tomatoes
/// and ½ teaspoon salt in a large bowl. Transfer to a colander set over a
/// bowl; set aside to drain …", step 3 "Whisk … into the tomato juices".
const _eaten =
    '4.510 from steps 1, 2: ¼ teaspoon + ½ teaspoon (no amount on the line)';

/// The real neighbours (measured on the library: none moves).
const _neighbours = [
  // Caught but never USED: "in a colander set over a bowl and drain"; no
  // later sentence names the juices — the 1 teaspoon stays dropped (the
  // owner's pending ruling on unrinsed salt draws).
  // RE-PIN (v140 batch, 2026-12-11, lane S, the owner's ruling 3a): a dry
  // draw never rinsed counts in full, flagged in the basis (b''') (was
  // 'rule').
  (
    '0044-mediterranean-chopped-salad.yaml',
    2,
    '6.013 from step 1: 1 teaspoon (no amount on the line)',
  ),
  // Caught ("drain the beans in a colander set over a large bowl,
  // reserving 2½ cups bean cooking liquid") and a PART used — "liquid",
  // not juices: step 2's 1 teaspoon stays dropped (the partly-kept ruling,
  // pending).
  // RE-PIN (v140 batch, 2026-12-11, lane K, the owner's ruling 1's
  // follow-up "Count in full"): the ruling came — step 2's 1 teaspoon
  // counts in full, its liquid kept and topped up ("add water to equal 2½
  // cups"); the basis's flag is `m50FlagOf`'s, not read here (measured; was
  // '3.007 from step 5: ½ teaspoon … · not counted: 1½ tablespoons + 1
  // teaspoon …').
  (
    '0103-cuban-style-black-beans-and-rice.yaml',
    0,
    '9.020 from steps 2, 5: 1 teaspoon + ½ teaspoon (no amount on the line) · not counted: 1½ tablespoons the steps drain off or discard',
  ),
  // v138 (e'): counted, no bowl in its steps — unchanged.
  (
    '0046-cherry-tomato-salad-with-feta-and-olives.yaml',
    2,
    '1.503 from step 1: ¼ teaspoon (no amount on the line)',
  ),
];

void main() {
  group(
    "v139 lane S (b''): a drain's liquid caught and used",
    skip: skipIfNoCorpus,
    () {
      test('panzanella|2: the ½ teaspoon drained over a bowl into the juices '
          'the dressing uses is counted', () async {
        final salt = (await _fx.food(173468))!;
        expect(_reading(loadCorpusRecipe(_panzanella), 2, salt), _eaten);
      });
      test('the neighbours that must not move', () async {
        final salt = (await _fx.food(173468))!;
        for (final (file, position, want) in _neighbours) {
          expect(
            _reading(loadCorpusRecipe(file), position, salt),
            want,
            reason: '$file|$position',
          );
        }
      });
      // RE-PIN (v140 batch, 2026-12-11, lane S): the name said "keeps the
      // ½ teaspoon dropped" — since v140 the dry draw counts it, flagged
      // (was 'both halves: panzanella with no bowl under the colander keeps
      // the ½ teaspoon dropped (synthesized negative path)').
      test(
        'both halves: panzanella with no bowl under the colander counts '
        'the ½ teaspoon FLAGGED as a dry draw (synthesized negative path)',
        () async {
          final salt = (await _fx.food(173468))!;
          final r = loadCorpusRecipe(_panzanella);
          const caught = 'Transfer to a colander set over a bowl;';
          expect(r.steps[1].text, contains(caught));
          final open = r.copyWith(
            steps: [
              for (final s in r.steps)
                s.copyWith(
                  text: s.text.replaceFirst(caught, 'Transfer to a colander;'),
                ),
            ],
          );
          // RE-PIN (v140 batch, 2026-12-11, lane S, (b''')): with no bowl the
          // draw is a DRY one never rinsed — counted since v140, its amount
          // FLAGGED, where (b'') counts it unflagged: the halves now show in
          // the flag (was '1.503 from step 1: ¼ teaspoon (no amount on the
          // line) · not counted: ½ teaspoon the steps drain off or discard').
          expect(_reading(open, 2, salt), _eaten);
          expect(
            m50FlagOf(open, nutritionLines(open)[2]),
            '½ teaspoon $stepSaltDrawFlag',
          );
          expect(m50FlagOf(r, nutritionLines(r)[2]), isNull);
        },
      );
      test('through the compute: panzanella|2 on 173468', () async {
        final (db, _, r) = await d.computed(_panzanella);
        final row = d.rowOf(db, r, 2);
        expect(
          (row.status, row.fdcId, row.gramSource, row.hold),
          ('auto', 173468, 'density', null),
        );
        expect(row.grams, closeTo(4.5099618, 1e-6));
        final n = db.nutritionFor(r.id)!;
        final j = jsonDecode(n.nutrientsJson) as Map;
        // Sodium a serving (4 servings), the fixtures' records — the
        // library's label after the replay too (849.66 there on f773ec6).
        expect((j['sodium'] as Map)['amount'], 1140.99);
      });
      test('THE PERSON PATH: a pick of 173468 then a Confirm through the real '
          'PUT stores the grams the engine row holds', () async {
        const basis =
            'from steps 1, 2: ¼ teaspoon + ½ teaspoon (no amount on the line)';
        final (db, _, r) = await d.computed(_panzanella);
        final raw = nutritionLines(r)[2].raw;
        expect(raw, 'Table salt and ground black pepper');
        final engine = d.rowOf(db, r, 2).grams;
        await applyMatchOverride(db, _fx, r, 2, {'raw': raw, 'fdc_id': 173468});
        expect(d.rowOf(db, r, 2).grams, closeTo(engine!, 1e-9));
        await applyMatchOverride(db, _fx, r, 2, {
          'raw': raw,
          'confirmed': true,
        });
        for (final at in ['confirmed', 'recomputed']) {
          if (at == 'recomputed') await matchAndCompute(db, _fx, r);
          final row = d.rowOf(db, r, 2);
          expect(
            (row.status, row.fdcId, row.gramSource, row.hold),
            ('confirmed', 173468, 'density', null),
            reason: at,
          );
          expect(row.grams, closeTo(4.5099618, 1e-9), reason: at);
          final body = await matchesBody(db, _fx, r);
          final m = ((body['items']! as List)[2] as Map)['match']! as Map;
          expect((m['hold'], m['gram_basis']), (null, basis), reason: at);
        }
      });
    },
  );
}
