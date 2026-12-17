// Matcher v138, lane S (KNOWN-GAPS L14, L15, L16; the orchestrator's ruling
// of 2026-12-09 under the owner's standing matcher authorization): the
// step reader's seasoning salt counts twelve prints the recipe EATS.
// R-A, `_lostSaltPrint` — the arms ask WHAT is drained: (a') a later drain
// must be S's own (in S's step, a drain sentence naming a line head S
// names — salt, water, pepper excluded — or "the … water|liquid" from S to
// it); (b') off when S's step reserves the liquid WHOLE and nothing from
// that reserve on pours off or discards the remainder; (e') only when S
// itself names a liquid. M1, `_printedSaltMedium` / `_firstOwn` — a print's
// medium is read at ITS OWN mention (step, sentence, written amount), never
// a same-amount group or a smaller written share.
//
// Every input is a real corpus recipe; the grams and basis are the
// engine's on 173468 "Salt, table" (the recorded fixture), each the v138
// replay's row on the library (K/lib.db copy, rp43 cache-only, calls 0):
// table salt 1.22 g/mL = 6.0133 g a teaspoon, kosher 3.00 g a teaspoon.
// Sodium a serving through the compute is the FIXTURES' (their records are
// not the library's: pho 4401.0 here, 4400.98 on the library; since v148
// lane R1, 5444.35 here, 5444.34 on the library). Corpus-backed:
// every corpus read sits inside a test body; the group skips without
// SALT_CORPUS_DIR.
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

const _drained = 'the steps drain off or discard';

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

Future<void> _expectReadings(
  List<(String, String?, int, String)> rows,
) async {
  final salt = (await _fx.food(173468))!;
  for (final (file, section, position, want) in rows) {
    final host = loadCorpusRecipe(file);
    final r = section == null
        ? host
        : sectionRecipeOf(
            host,
            host.subsections.singleWhere((s) => s.title == section),
          );
    expect(
      _reading(r, position, salt),
      want,
      reason: '$file${section == null ? '' : '#$section'}|$position',
    );
  }
}

/// R-A (a'): the later drain is another food's — the print is eaten.
const _aPrime = [
  // Step 2 "Add broth, 2 cups water, … 2 teaspoons salt …" simmered into
  // the broth that is served; the drains are the noodles'.
  (
    '0010-vietnamese-beef-pho.yaml',
    null,
    9,
    '12.027 from step 2: 2 teaspoons (no amount on the line)',
  ),
  // Step 1 "Toss beef with 2 tablespoons water, 1 teaspoon salt, …"; the
  // drain is the potatoes'.
  (
    '0094-shepherds-pie.yaml',
    null,
    2,
    '9.020 from steps 1, 3: 1 teaspoon + ½ teaspoon (no amount on the line) · not counted: 1 tablespoon $_drained',
  ),
  // Step 1 "Dissolve 1⅛ teaspoons salt and baking soda in water … Add
  // pork"; the drain is the pasta's (its 2 tablespoons stay lost).
  // RE-PIN (v140 batch, 2026-12-11, lane K, the owner's ruling 1): the
  // pasta pot's 2 tablespoons count at the 1½ cups of its 4 quarts the
  // steps keep (measured; was '3.750 from steps 1, 5: 1⅛ teaspoons + ⅛
  // teaspoon … · not counted: 2 tablespoons …').
  (
    '0345-pasta-alla-norcina.yaml',
    null,
    0,
    '5.437 from steps 1, 4, 5: 1⅛ teaspoons + 2 tablespoons + ⅛ teaspoon (no amount on the line)',
  ),
  // Step 2's ½ teaspoon is the sauce's; the drain is the pasta's.
  // RE-PIN (v140 batch, 2026-12-11, lane K, the owner's ruling 1): the
  // pasta pot's 1 tablespoon counts at the ½ cup of its 4 quarts the steps
  // keep (measured; was '3.007 from step 2: ½ teaspoon … · not counted: 1
  // tablespoon …').
  (
    '0348-linguine-allo-scoglio-linguine-with-seafood.yaml',
    null,
    12,
    '3.570 from steps 2, 3: ½ teaspoon + 1 tablespoon (no amount on the line)',
  ),
  // Step 3's ½ teaspoon (with rice wine) is the filling's; "Drain well." is
  // the boiled dumplings'. Step 2's cabbage ½ teaspoon (squeezed) stays
  // dropped by arm (b).
  // RE-PIN (v140 batch, 2026-12-11, lane S, the owner's ruling 3a): the
  // cabbage's draw is dry (no water, broth, brine or soak in step 2) and
  // never rinsed — counted, flagged in the basis (b''') (was '3.007 from
  // step 3: ½ teaspoon (no amount on the line) · not counted: ½ teaspoon
  // $_drained').
  (
    '0506-chinese-pork-dumplings.yaml',
    null,
    3,
    '6.013 from steps 2, 3: ½ teaspoon + ½ teaspoon (no amount on the line)',
  ),
];

/// R-A (b'): the step reserves the liquid whole and puts it back.
const _bPrime = [
  // "Reserve liquid." → step 2 "Stir in reserved mushroom liquid".
  (
    '0017-mushroom-bisque.yaml',
    null,
    3,
    '9.000 from step 1: 1 tablespoon (no amount on the line)',
  ),
  // "let drain, reserving liquid" → "Brush … with reserved apple liquid".
  (
    '0956-apple-strudel.yaml',
    null,
    5,
    '1.503 from steps 1, 2: ⅛ teaspoon + ⅛ teaspoon (no amount on the line)',
  ),
];

/// R-A (e'): S names no liquid, so a later discarded liquid is not its.
const _ePrime = [
  // "Toss pork and 1 tablespoon salt" (a dry brine); the discarded soak
  // is the chiles'.
  (
    '0494-braised-new-mexicostyle-pork-in-red-chile-sauce-carne-adovada.yaml',
    null,
    1,
    '12.000 from steps 1, 3: 1 tablespoon + 1 teaspoon (no amount on the line)',
  ),
  // "Toss the tomatoes, sugar, and ¼ teaspoon salt"; "½ cup of the tomato
  // liquid (discard any extra)": counted WHOLE — an UPPER BOUND, part of
  // the liquid is discarded (the M108 convention, STATED).
  (
    '0046-cherry-tomato-salad-with-feta-and-olives.yaml',
    null,
    2,
    '1.503 from step 1: ¼ teaspoon (no amount on the line)',
  ),
];

/// M1: the print read at its own mention.
const _m1 = [
  // Step 2 "1½ teaspoons salt … pulse" (food processor) took step 1's
  // bulgur-water "½ teaspoon" share; that ½ teaspoon stays dropped.
  (
    '0315-pinto-beanbeet-burgers.yaml',
    null,
    0,
    '9.020 from step 2: 1½ teaspoons (no amount on the line) · not counted: ½ teaspoon $_drained',
  ),
  // Step 4's pesto "½ teaspoon" took step 3's bean-water "¼ teaspoon"
  // share; the potato water's 1 tablespoon and that ¼ stay dropped.
  // RE-PIN (v142 batch, 2026-12-11, lane C1): the potato water's 1
  // tablespoon now counts at its kept share (step 2 "(Do not discard
  // water.)": 1¼ cups of 3 quarts); step 3's ¼ stays dropped (measured;
  // was '3.007 from step 4: ½ teaspoon (no amount on the line) · not
  // counted: 1 tablespoon + ¼ teaspoon $_drained').
  (
    '0336-pasta-with-pesto-potatoes-and-green-beans.yaml',
    null,
    3,
    '4.886 from steps 2, 4: 1 tablespoon + ½ teaspoon (no amount on the line) · not counted: ¼ teaspoon $_drained',
  ),
  // Step 4's rice "1 teaspoon" (absorbed) took step 2's lentil-water "1
  // teaspoon" group; step 2's stays dropped.
  (
    '0711-mujaddara-rice-and-lentils-with-crispy-onions.yaml',
    null,
    5,
    '6.013 from step 4: 1 teaspoon (no amount on the line) · not counted: 1 teaspoon $_drained',
  ),
];

/// The real neighbours that must NOT move, each with the clause that holds
/// it (measured: the replay moves none of them).
const _neighbours = [
  // (a') held by the back-reference ALONE — "the boiling water" from S to
  // the drain: the pasta pot's 1 tablespoon stays lost.
  (
    '0366-creamy-baked-four-cheese-pasta.yaml',
    null,
    2,
    '3.007 from steps 1, 4: ¼ teaspoon + ¼ teaspoon (no amount on the line) · not counted: 1 tablespoon $_drained',
  ),
  // (a') the back-reference alone ("the … water" to the rice's drain).
  // RE-PIN (v140 batch, 2026-12-11, lane K, the owner's ruling 1): still
  // lost by (a'), but the steps keep ¾ cup of the 3 quarts — counted at
  // that share (measured; was 'rule').
  (
    '0566-chicken-biryani.yaml',
    null,
    10,
    '0.564 from step 2: 1½ teaspoons (no amount on the line)',
  ),
  // (a') the back-reference alone ("the boiling water", step 2).
  ('0728-poached-eggs.yaml', null, 0, 'rule'),
  // (b) still fires: the reserved potato liquid's water is poured off.
  // RE-PIN (v140 batch, 2026-12-11, lane S, the owner's ruling 3a): (b)
  // fires, but the draw is dry and never rinsed (b''') — counted, flagged
  // in the basis (was 'rule').
  (
    '0689-crispy-potato-latkes.yaml',
    null,
    2,
    '6.013 from step 1: 1 teaspoon (no amount on the line)',
  ),
  // (b) still fires: "Drain potatoes." with nothing reserved (the ⅓ cup).
  (
    '0700-duck-fatroasted-potatoes.yaml',
    null,
    1,
    '3.000 from step 2: 1 teaspoon (no amount on the line) · not counted: ⅓ cup $_drained',
  ),
  // (e') S names water — "pour off all but ½ cup … reserve for another
  // use" still drops it (a kept PART: the owner's pending ruling).
  ('0490-spicy-pork-tacos-al-pastor.yaml', null, 5, 'rule'),
  // (a') the drain names shrimp, a head S names: the marinade's 1
  // teaspoon stays dropped (the owner's ruling, pending).
  // RE-PIN (v140 batch, 2026-12-11, lane S, the owner's ruling 2 — "Count
  // the salt"): (a'') arm (a) asks for water or a brine; the rice-wine
  // marinade is neither — counted, unflagged (was '1.500 from step 6: ½
  // teaspoon (no amount on the line) · not counted: 1 teaspoon $_drained').
  (
    '0279-crispy-salt-and-pepper-shrimp.yaml',
    null,
    2,
    '4.500 from steps 1, 6: 1 teaspoon + ½ teaspoon (no amount on the line)',
  ),
  // Left by R-A: the juices are named only in the NEXT step.
  // RE-PIN (v139 batch, 2026-12-10, lane S (b'')): step 2's ½ teaspoon
  // drains into "a colander set over a bowl" and step 3 whisks the
  // dressing "into the tomato juices" — counted (was '1.503 from step 1:
  // ¼ teaspoon (no amount on the line) · not counted: ½ teaspoon $_drained';
  // nutrition_v139_s_test.dart pins it).
  (
    '0047-panzanella-italian-bread-salad.yaml',
    null,
    2,
    '4.510 from steps 1, 2: ¼ teaspoon + ½ teaspoon (no amount on the line)',
  ),
  // M1 keeps the true losses decided at their OWN mention.
  (
    '0729-eggs-benedict-with-perfect-poached-eggs-and-foolproof-hollandaise.yaml',
    null,
    7,
    'rule',
  ),
  ('0434-salade-lyonnaise.yaml', 'Perfect Poached Eggs', 2, 'rule'),
  // RE-PIN (v140 batch, 2026-12-11, lane K, the owner's ruling 1): still
  // lost to its pot, but the steps keep 1 cup of the 4 quarts — counted at
  // that share (measured; was 'rule').
  (
    '1132-orecchiette-with-broccoli-rabe-and-sausage.yaml',
    null,
    5,
    '1.127 from step 2: 1 tablespoon (no amount on the line)',
  ),
  // The brine is asked FIRST (`_droppedSaltPrint`): its prints stay
  // dropped whatever R-A says.
  (
    '0261-sesame-crusted-salmon-with-lemon-and-ginger.yaml',
    null,
    0,
    '0.752 from step 3: ⅛ teaspoon (no amount on the line) · not counted: 5 tablespoons the steps leave out of the food',
  ),
  ('0688-roasted-mushrooms-with-parmesan-and-pine-nuts.yaml', null, 0, 'rule'),
];

/// Through the compute on the fixtures: file, position, the row's grams,
/// sodium a serving (the fixtures' records).
const _computedRows = [
  // RE-PIN (v148 lane R1): pho|2 "12 cups beef broth" on the regular SR 171538 (7 kcal and 372 mg sodium a 100 g, was 172889's 6 and 225): 2,839.06 g
  // × 1.47 mg ÷ 4 = +1,043.35 (measured; was 4401.0).
  ('0010-vietnamese-beef-pho.yaml', 9, 12.0265648, 5444.35),
  ('0017-mushroom-bisque.yaml', 3, 8.999985820000001, 1109.42),
  // RE-PIN (v148 lane R1): shepherds-pie|16 "1¼ cups beef broth" on SR
  // 171538: 295.74 g × 1.47 mg ÷ 4 = +108.69 (measured; was 1402.79).
  ('0094-shepherds-pie.yaml', 2, 9.019923599999998, 1511.48),
  // RE-PIN (v140 batch, 2026-12-11, lane K, the owner's ruling 1): each
  // pasta pot's print at its kept share (measured; were 3.7499839474999996
  // g, 431.35 mg and 3.0066412 g, 630.6 mg).
  ('0345-pasta-alla-norcina.yaml', 0, 5.437479505591559, 540.35),
  (
    '0348-linguine-allo-scoglio-linguine-with-seafood.yaml',
    12,
    3.57038735429549,
    667.01,
  ),
  (
    '0494-braised-new-mexicostyle-pork-in-red-chile-sauce-carne-adovada.yaml',
    1,
    11.999972978,
    967.53,
  ),
  // RE-PIN (v150 lane G): |9's 14 phyllo sheets at the Athens label's 11.4
  // g (was SR 172791's unsized 19 g): −106.4 g × 4.83 mg / 6 = −85.66 (was
  // 323.11).
  ('0956-apple-strudel.yaml', 5, 1.5033206, 237.45),
  ('0315-pinto-beanbeet-burgers.yaml', 0, 9.019923599999998, 905.31),
  // RE-PIN (v142 batch, 2026-12-11, lane C1): + step 2's tablespoon at
  // 1¼ cups of 3 quarts (measured; was 3.0066412, 257.69).
  (
    '0336-pasta-with-pesto-potatoes-and-green-beans.yaml',
    3,
    4.885795047651634,
    379.08,
  ),
  (
    '0711-mujaddara-rice-and-lentils-with-crispy-onions.yaml',
    5,
    6.0132824,
    901.89,
  ),
];

void main() {
  group("v138 lane S (the step reader's salt)", skip: skipIfNoCorpus, () {
    test(
      "R-A (a'): a drain that is another food's leaves the print eaten",
      () async {
        await _expectReadings(_aPrime);
      },
    );
    test("R-A (b'): a liquid reserved whole keeps its print", () async {
      await _expectReadings(_bPrime);
    });
    test("R-A (e'): a discarded liquid S does not name is not S's", () async {
      await _expectReadings(_ePrime);
    });
    test('M1: a print is read at its own mention', () async {
      await _expectReadings(_m1);
    });
    test('the neighbours that must not move', () async {
      await _expectReadings(_neighbours);
    });
    for (final (file, position, grams, sodium) in _computedRows) {
      test('through the compute: $file|$position on 173468', () async {
        final (db, _, r) = await d.computed(file);
        final row = d.rowOf(db, r, position);
        expect(
          (row.status, row.fdcId, row.gramSource, row.hold),
          ('auto', 173468, 'density', null),
        );
        expect(row.grams, closeTo(grams, 1e-6));
        final n = db.nutritionFor(r.id)!;
        final j = jsonDecode(n.nutrientsJson) as Map;
        expect((j['sodium'] as Map)['amount'], sodium);
      });
    }
    test('THE PERSON PATH (L16): pinto-beanbeet-burgers|0, a pick of 173468 '
        'then a Confirm through the real PUT stores the print', () async {
      // The fixture provider refuses any FDC call it holds no recording of
      // (no network). On 3a60210 the pick stores no grams and the Confirm
      // 0 g `unmeasured` ("no amount on the line — counted as 0 g").
      const file = '0315-pinto-beanbeet-burgers.yaml';
      const basis =
          'from step 2: 1½ teaspoons (no amount on the line) · not counted: ½ teaspoon $_drained';
      final (db, _, r) = await d.computed(file);
      final raw = nutritionLines(r)[0].raw;
      expect(raw, 'Salt and pepper');
      await applyMatchOverride(db, _fx, r, 0, {'raw': raw, 'fdc_id': 173468});
      expect(d.rowOf(db, r, 0).grams, closeTo(9.019923599999998, 1e-9));
      await applyMatchOverride(db, _fx, r, 0, {'raw': raw, 'confirmed': true});
      for (final at in ['confirmed', 'recomputed']) {
        if (at == 'recomputed') await matchAndCompute(db, _fx, r);
        final row = d.rowOf(db, r, 0);
        expect(
          (row.status, row.fdcId, row.gramSource, row.hold),
          ('confirmed', 173468, 'density', null),
          reason: at,
        );
        expect(row.grams, closeTo(9.019923599999998, 1e-9), reason: at);
        final body = await matchesBody(db, _fx, r);
        final m = ((body['items']! as List)[0] as Map)['match']! as Map;
        expect((m['hold'], m['gram_basis']), (null, basis), reason: at);
      }
    });
  });
}
