// The v121 pins (batch M108, prep52 P9 E1: measured step salt behind the
// seasoning zero rule; matcherVersion 107). Sodium only: every moved row is
// SR 173468 "Salt, table" at 0.00 kcal. An amount-less seasoning line whose
// item names salt (`seasoningSaltOf`: the set's salt spelling before " and ";
// the corpus typo "table alt" mended) is read by R-H1 with the FORM `salt`
// (`_readHeadsOf`), guard (i) by NAMING (`_saltNamedElsewhere`: no other line
// of its scope names salt), guards (ii) and (iii) as shipped. The line is a
// food row (`measuredStepSalt`) when the reading is not empty, at least one
// print is not lost (`_lostSaltPrint`, arms (a)–(e), (c') and (e') the
// critic's narrowings), no coat station holds it (`_dipsOf`,
// `_batterInBowl`), and no medium takes the line or any print
// (`discardedMediumOf`, per print through `_printedSaltLine`); a lost print
// is dropped and named after R-H1's basis (" · not counted: … the steps
// drain off or discard", the owner's wording to rule on). Every other such
// line stays the 0 g `confirmed` rule row. Corpus-backed groups skip without
// SALT_CORPUS_DIR; every corpus read sits inside a test body or setUpAll.
//
// Hand derivations (the step's printed amount × grams.dart's densities, the
// engine's: 'salt' 1.22 g/mL = 6.0133 g a teaspoon, 18.04 g a tablespoon;
// 'kosher salt' 0.60865 g/mL = 3.00 g a teaspoon where the line names
// kosher — `packsLikeKosherSalt`): breakfast-strata-with-spinach-and-
// gruyere|4 "Table salt and ground black pepper", step 3 "1 teaspoon salt"
// = 6.01 g; simple-pot-au-feu|1 "Kosher salt", step 1 "1 tablespoon salt" =
// 3 × 3.00 = 9.00 g; brazilian-shrimp-and-fish-stew-moqueca|8 "Table alt
// and pepper", ½ + ½ + ½ teaspoon = 9.02 g; creamy-baked-four-cheese-pasta|2,
// ¼ + ¼ teaspoon = 3.01 g, step 3's "1 tablespoon salt" into the pasta water
// (drained) not counted. Sodium: SR 173468 nutrient 307 = 38,758 mg per 100
// g in the snapshot's cache.
// ignore_for_file: lines_longer_than_80_chars
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:logging/logging.dart';
import 'package:salt_server/src/config.dart';
import 'package:salt_server/src/db/salt_database.dart';
import 'package:salt_server/src/exceptions.dart';
import 'package:salt_server/src/handlers/nutrition_handlers.dart';
import 'package:salt_server/src/nutrition/engine.dart';
import 'package:salt_server/src/nutrition/matcher.dart';
import 'package:salt_server/src/nutrition/provider.dart';
import 'package:salt_shared/salt_shared.dart';
import 'package:test/test.dart';

import 'nutrition_v25_decided_test.dart' as d;
import 'nutrition_v26_cost_test.dart' show capLines, capStep, capSteps, capped;
import 'nutrition_v26_rule_a_test.dart' as a;
import 'support/corpus.dart';
import 'support/cost_bounds.dart';
import 'support/fdc_fixtures.dart';

final _fx = FixtureProvider(pending: pendingSearches);

const _strata = '0743-breakfast-strata-with-spinach-and-gruyere.yaml';
const _risotto = '0713-almost-hands-free-risotto-with-parmesan-and-herbs.yaml';
const _pistou = '0029-soupe-au-pistou-provencal-vegetable-soup.yaml';
const _potAuFeu = '0092-simple-pot-au-feu.yaml';
const _porkTenderloin = '0236-broiled-pork-tenderloin.yaml';

/// R11: moved rows computed in their WHOLE recipe on the fixtures —
/// "file|position", record, description, status, hold, gram source,
/// confidence, grams, kcal, basis; each the v121 replay's row (snapshot 33).
/// grilled-mojo-marinated-skirt-steak|5 and spanish-chilled-almond-and-
/// garlic-soup|5 (the (c') and (e') rows) are pinned at the engine in
/// [_arms]: the fixtures hold no "skirt steak" / "blanched almonds" search.
const _moved = [
  '$_strata|4\t173468\tSalt, table\tauto\t\tdensity\t1.000000\t6.01\t0.00\tfrom step 3: 1 teaspoon (no amount on the line)',
  '0284-brazilian-shrimp-and-fish-stew-moqueca.yaml|8\t173468\tSalt, table\tauto\t\tdensity\t1.000000\t9.02\t0.00\tfrom steps 2, 4: ½ teaspoon + ½ teaspoon + ½ teaspoon (no amount on the line)',
  '$_potAuFeu|1\t173468\tSalt, table\tauto\t\tdensity\t1.000000\t9.00\t0.00\tfrom step 1: 1 tablespoon (no amount on the line)',
  '0366-creamy-baked-four-cheese-pasta.yaml|2\t173468\tSalt, table\tauto\t\tdensity\t1.000000\t3.01\t0.00\tfrom steps 1, 4: ¼ teaspoon + ¼ teaspoon (no amount on the line) · not counted: 1 tablespoon the steps drain off or discard',
  '0403-italian-chicken-soup-with-parmesan-dumplings.yaml|1\t173468\tSalt, table\tauto\t\tdensity\t1.000000\t3.01\t0.00\tfrom step 2: ½ teaspoon (no amount on the line)',
  '0222-best-prime-rib.yaml|1\t173468\tSalt, table\tauto\t\tdensity\t1.000000\t18.00\t0.00\tfrom step 1: 2 tablespoons (no amount on the line)',
];

/// Q7: each arm of `_lostSaltPrint` and each condition of the count on a
/// real corpus row it ALONE decides (re-measured on this tree: the class
/// probe with that one arm removed moves exactly these rows), plus the
/// negatives. `rule` = the line stays the 0 g seasoning rule row; else the
/// grams and basis `stepAmountGrams` writes on SR 173468.
const _arms = [
  // (a) S names water, wine or a brine and a later sentence drains (since
  // v140, 2026-12-11: water or a brine — a marinade's wine is no pot).
  (
    '0366-creamy-baked-four-cheese-pasta.yaml',
    2,
    '3.01 from steps 1, 4: ¼ teaspoon + ¼ teaspoon (no amount on the line) · not counted: 1 tablespoon the steps drain off or discard',
  ),
  ('0728-poached-eggs.yaml', 0, 'rule'),
  // RE-PIN (v140 batch, 2026-12-11, lane S, the owner's ruling 2): (a'')
  // arm (a) asks for a pot — water or a brine; the shrimp's rice-wine
  // marinade is neither, so step 1's 1 teaspoon counts in full like the
  // wine (was '1.50 from step 6: ½ teaspoon (no amount on the line) · not
  // counted: 1 teaspoon the steps drain off or discard'); (a) stays pinned
  // by the four-cheese pasta and the poached eggs.
  (
    '0279-crispy-salt-and-pepper-shrimp.yaml',
    2,
    '4.50 from steps 1, 6: 1 teaspoon + ½ teaspoon (no amount on the line)',
  ),
  // (b) the rest of the print's step drains, squeezes, wrings or soaks.
  // RE-PIN (v138 batch, 2026-12-09, R-A (b')): mushroom-bisque|3's step reserves the
  // liquid WHOLE ("Reserve liquid.", stirred back in step 2) — counted (was
  // 'rule'); (b) stays pinned by the duck-fat potatoes and the latkes.
  (
    '0017-mushroom-bisque.yaml',
    3,
    '9.00 from step 1: 1 tablespoon (no amount on the line)',
  ),
  (
    '0700-duck-fatroasted-potatoes.yaml',
    1,
    '3.00 from step 2: 1 teaspoon (no amount on the line) · not counted: ⅓ cup the steps drain off or discard',
  ),
  // RE-PIN (v140 batch, 2026-12-11, lane S, the owner's ruling 3a): (b''')
  // the latkes' draw is DRY (no water, broth, brine or soak in step 1) and
  // never rinsed — counted in full, flagged in the basis (was 'rule'); (b)
  // stays pinned by the duck-fat potatoes (a pot of water).
  (
    '0689-crispy-potato-latkes.yaml',
    2,
    '6.01 from step 1: 1 teaspoon (no amount on the line)',
  ),
  // (c') a crumb station that dredges / lets the excess off / coats.
  // RE-PIN (since v143, 2026-12-15, the owner's ruling "The flour's share"):
  // (c') no longer loses the print — it names the coat station, and the
  // engine's reading weighs the line's every counted print (was 'rule',
  // 'rule' and 1.50 with "not counted: ½ teaspoon"); the coat plan counts
  // each station print at its flour's or crumbs' share
  // (nutrition_v143_s_test.dart: 3.49, 7.87, 2.20 g).
  (
    '0122-chicken-kiev.yaml',
    8,
    '5.26 from steps 2, 4: ⅛ teaspoon + ¼ teaspoon + ½ teaspoon (no amount on the line)',
  ),
  (
    '0416-lighter-chicken-parmesan.yaml',
    5,
    '18.04 from step 2: 1 tablespoon (no amount on the line)',
  ),
  (
    '0117-nut-crusted-chicken-breasts-with-lemon-and-thyme.yaml',
    1,
    '3.00 from steps 1, 2: ½ teaspoon + ½ teaspoon (no amount on the line)',
  ),
  // (c') negative: a coat word with no crumb — "Flip steaks to coat both
  // sides with marinade" — the marinade is eaten.
  (
    '0590-grilled-mojo-marinated-skirt-steak.yaml',
    5,
    '4.51 from step 1: ¾ teaspoon (no amount on the line)',
  ),
  // (d) S names chicken and the skin is discarded.
  // RE-PIN (v140 batch, 2026-12-11, lane S, the owner's ruling 3b): (d) no
  // longer drops — the salt counts in full, flagged in the basis (was
  // 'rule', and french-style's '1.50 from step 4: ¼ teaspoon (no amount on
  // the line) · not counted: ½ teaspoon the steps drain off or discard').
  (
    '0095-lighter-chicken-and-dumplings.yaml',
    1,
    '6.01 from step 1: 1 teaspoon (no amount on the line)',
  ),
  (
    '0454-french-style-chicken-and-stuffing-in-a-pot.yaml',
    17,
    '4.51 from steps 3, 4: ½ teaspoon + ¼ teaspoon (no amount on the line)',
  ),
  // (e') a remainder kept for another use / discarded that names a liquid.
  // RE-PIN (v138 batch, 2026-12-09, R-A (e')): only when S itself names a liquid — al
  // pastor's S names water: still 'rule'. The cherry tomatoes' S and the
  // carne adovada's dry salt name none — counted (were 'rule' and "3.00
  // from step 3: 1 teaspoon … not counted: 1 tablespoon …"); the cherry
  // tomatoes' print counts WHOLE though part of the liquid is discarded
  // (an upper bound, the M108 convention, STATED).
  ('0490-spicy-pork-tacos-al-pastor.yaml', 5, 'rule'),
  (
    '0046-cherry-tomato-salad-with-feta-and-olives.yaml',
    2,
    '1.50 from step 1: ¼ teaspoon (no amount on the line)',
  ),
  (
    '0494-braised-new-mexicostyle-pork-in-red-chile-sauce-carne-adovada.yaml',
    1,
    '12.00 from steps 1, 3: 1 tablespoon + 1 teaspoon (no amount on the line)',
  ),
  // (e') negatives: the remainder names no liquid (the crumbs; the garnish).
  (
    '0403-italian-chicken-soup-with-parmesan-dumplings.yaml',
    1,
    '3.01 from step 2: ½ teaspoon (no amount on the line)',
  ),
  (
    '0032-spanish-chilled-almond-and-garlic-soup.yaml',
    5,
    '4.50 from steps 3, 5: 1¼ teaspoons + ¼ teaspoon (no amount on the line)',
  ),
  // A negative of (a) and (b): "Transfer drained tomatoes" — `drained`
  // is no drain verb.
  (
    '0347-shrimp-fra-diavolo.yaml',
    1,
    '3.01 from step 1: ½ teaspoon (no amount on the line)',
  ),
  // The count: every print lost (the bean soak, (a) and (b) together).
  ('0406-hearty-tuscan-bean-stew.yaml', 0, 'rule'),
  // The per-print medium ask (closer 1): pot water, a purpose line, a brine.
  ('0058-cool-and-creamy-macaroni-salad.yaml', 0, 'rule'),
  ('0369-hand-rolled-meat-ravioli.yaml', 16, 'rule'),
  ('0198-sauteed-pork-cutlets-with-mustard-cider-sauce.yaml', 0, 'rule'),
  // The coat-station exclusion (a dip M52 plans).
  // RE-PIN (Matcher v142, lane B4, 2026-12-11, the owner's ruling 4 "The
  // same share as the eggs"): a dip no longer holds the line — the reading
  // is the dip's teaspoon, which M52's plan counts at the eggs' share
  // (3.21 g, [coatStation]); the bowl-batter arm stays pinned by the
  // synthesized 'batter left in the bowl' (was 'rule').
  (
    '0115-chicken-katsu-crispy-pan-fried-chicken-cutlets.yaml',
    2,
    '6.01 from step 1: 1 teaspoon (no amount on the line)',
  ),
  // Guard (i) by naming (another line names salt: "… or celery salt").
  // RE-PIN (v141 batch, 2026-12-11, lane M, M5 + M2): "⅛ teaspoon garlic
  // powder or celery salt (optional)" is another product, no salt line —
  // guard (i) no longer refuses, and step 2's "garlic powder (if using)"
  // hedge is the garlic powder's: its ½ teaspoon is read; the pot's 2
  // teaspoons stays dropped (was 'rule'). Guard (i) itself is pinned by
  // the next row.
  (
    '0302-light-macaroni-and-cheese.yaml',
    0,
    '3.01 from step 2: ½ teaspoon (no amount on the line) · not counted: 2 '
        'teaspoons the steps drain off or discard',
  ),
  // v141 (lane M): guard (i) by naming a SALT line — "2 tablespoons table
  // salt" (the pasta pot's) beside the sauce's "Table salt and ground black
  // pepper": the sauce's 1½ teaspoons stays unread (docs/KNOWN-GAPS.md).
  // RE-PIN (Matcher v142, lane B2, 2026-12-11): a salt line with its own
  // amount all in drained cooking water is no other salt line — the
  // sauce's 1½ teaspoons is read (was 'rule'); guard (i) stays pinned by
  // fennel-coriander-top-sirloin-roast|10 below.
  (
    '0358-classic-spaghetti-and-meatballs-for-a-crowd.yaml',
    21,
    '9.02 from step 4: 1½ teaspoons (no amount on the line)',
  ),
  ('0220-fennel-coriander-top-sirloin-roast.yaml', 10, 'rule'),
  // The weigh under the salt part: "… and ground black pepper" at salt's
  // 1.22 g/mL, never pepper's.
  (_strata, 4, '6.01 from step 3: 1 teaspoon (no amount on the line)'),
  // Kosher: 3.00 g a teaspoon.
  (_potAuFeu, 1, '9.00 from step 1: 1 tablespoon (no amount on the line)'),
];

void main() {
  test('matcherVersion 110', () {
    // RE-PIN (M109 batch, v122): matcherVersion 108 (was 107).
    // RE-PIN (PB1 batch, v123): matcherVersion 109 (was 108).
    // RE-PIN (PB2a batch, v124): matcherVersion 110 (was 109).
    // RE-PIN (PB2b batch, v125): matcherVersion 111 (was 110).
    // RE-PIN (M112 batch, v130): matcherVersion 112 (was 111).
    // RE-PIN (P9b batch, v131): matcherVersion 113 (was 112).
    // RE-PIN (PB3 batch, v132): matcherVersion 114 (was 113).
    // RE-PIN (fix134 batch, v134): matcherVersion 115 (was 114).
    // RE-PIN (v139 batch, 2026-12-10): matcherVersion 117 (was 116).
    // RE-PIN (v140 batch, 2026-12-11): matcherVersion 118 (was 117).
    // RE-PIN (v141 batch, 2026-12-11): matcherVersion 119 (was 118).
    // RE-PIN (v142 gate, 2026-12-12): matcherVersion 120 (was 119).
    // RE-PIN (v143 gate, 2026-12-16): matcherVersion 121 (was 120).
    // RE-PIN (v144 gate, 2026-12-16): matcherVersion 122 (was 121).
    // RE-PIN (v145 gate, 2026-12-16): matcherVersion 123 (was 122).
    // RE-PIN (v146 gate, 2026-12-16): matcherVersion 124 (was 123).
    // RE-PIN (v147 gate, 2026-12-16): matcherVersion 125 (was 124).
    // RE-PIN (v148 gate, 2026-12-17): matcherVersion 126 (was 125).
    // RE-PIN (v149 gate, 2026-12-17): matcherVersion 127 (was 126).
    // RE-PIN (v150 gate, 2026-12-17): matcherVersion 128 (was 127).
    // RE-PIN (v151 gate, 2026-12-17): matcherVersion 129 (was 128).
    // RE-PIN (v153 gate, 2026-12-17): matcherVersion 130 (was 129).
    // RE-PIN (v154 gate, 2026-12-18): matcherVersion 131 (was 130).
    // RE-PIN (v156 gate, 2026-12-28): matcherVersion 132 (was 131).
    expect(matcherVersion, 132);
  });
  group('v121 (M108: measured step salt)', skip: skipIfNoCorpus, () {
    arms();
    section();
    moved();
    travel();
    ownVerbs();
    ruleRowSibling();
    label();
    coatStation();
    property();
  });
  caps();
  synthesized();
}

String _reading(Recipe r, int position, FdcFood salt) {
  final line = nutritionLines(r)[position];
  final n = normalizeItem(lineItemOf(line));
  if (!measuredStepSalt(r, line, n)) {
    return 'rule';
  }
  final g = stepAmountGrams(r, line, salt, n)!;
  return '${g.grams.toStringAsFixed(2)} ${g.basis}';
}

/// Q7 / R11: the per-arm rows and the negatives (engine level, each whole
/// corpus recipe on its own steps).
void arms() {
  test('Q7: each arm and condition on the row it alone decides', () async {
    final salt = (await _fx.food(173468))!;
    for (final (file, position, want) in _arms) {
      expect(
        _reading(loadCorpusRecipe(file), position, salt),
        want,
        reason: '$file|$position',
      );
    }
  });
}

/// R11: a section's line on the section's own steps — tamales "Red Chile
/// Chicken Filling" |7 "Salt and pepper", step 2's ½ teaspoon.
void section() {
  test('tamales §0 "Red Chile Chicken Filling" |7: 3.01 g', () async {
    final host = loadCorpusRecipe('0475-tamales.yaml');
    final sub = host.subsections.first;
    expect(sub.title, 'Red Chile Chicken Filling');
    final r = sectionRecipeOf(host, sub);
    expect(nutritionLines(r)[7].raw, 'Salt and pepper');
    expect(
      _reading(r, 7, (await _fx.food(173468))!),
      '3.01 from step 2: ½ teaspoon (no amount on the line)',
    );
  });
}

/// A database holding [files] computed whole on the fixtures (the recipe
/// ids are the corpus ids; each once).
Future<(SaltDatabase, Map<String, Recipe>)> _computed(
  List<String> files,
) async {
  final (db, _) = a.pathDb();
  final out = <String, Recipe>{};
  for (final f in files) {
    final r = loadCorpusRecipe(f);
    await d.editAndCompute(db, _fx, r);
    out[f] = r;
  }
  return (db, out);
}

String _columnsOf(SaltDatabase db, Recipe r, int position) {
  final row = d.rowOf(db, r, position);
  final line = nutritionLines(r)[position];
  return [
    row.fdcId,
    row.description,
    row.status,
    row.hold ?? '',
    row.gramSource,
    row.confidence.toStringAsFixed(6),
    row.grams?.toStringAsFixed(2),
    // Salt has no energy: SR 173468's 208 is 0.0.
    (row.grams! * 0).toStringAsFixed(2),
    gramBasisFor(db, line, row, recipe: r),
  ].join('\t');
}

/// R11 / A2: every stored column the rule writes on the moved rows, the GET
/// and the label's sodium a serving.
void moved() {
  test(
    'the moved rows: every stored column and the basis, in the whole recipe',
    () async {
      final files = {for (final w in _moved) w.split('|').first}.toList();
      final (db, recipes) = await _computed(files);
      for (final want in _moved) {
        final [key, ...columns] = want.split('\t');
        final [file, position] = key.split('|');
        expect(
          _columnsOf(db, recipes[file]!, int.parse(position)),
          columns.join('\t'),
          reason: key,
        );
      }
    },
    timeout: const Timeout(Duration(minutes: 5)),
  );
  test(
    'A2: the matches GET reads breakfast-strata-with-spinach-and-gruyere|4',
    () async {
      final (db, recipes) = await _computed([_strata]);
      final body = await matchesBody(db, _fx, recipes[_strata]!);
      final m = ((body['items']! as List)[4] as Map)['match'] as Map;
      expect(
        (
          m['fdc_id'],
          (m['grams'] as num?)?.toStringAsFixed(2),
          m['hold'],
          m['status'],
          m['gram_basis'],
        ),
        (
          173468,
          '6.01',
          null,
          'auto',
          'from step 3: 1 teaspoon (no amount on the line)',
        ),
      );
    },
  );
}

/// The row at [position] of [r] as the probe read it: record, description,
/// status, hold, gram source, confidence, grams, the basis.
String _rowOf(SaltDatabase db, Recipe r, int position) {
  final m = d.rowOf(db, r, position);
  return '${m.fdcId}|${m.description}|${m.status}|${m.hold}|${m.gramSource}|'
      '${m.confidence.toStringAsFixed(6)}|${m.grams?.toStringAsFixed(2)}|'
      '${gramBasisFor(db, nutritionLines(r)[position], m, recipe: r)}';
}

/// The matches GET's view of [position]: grams, hold, status, basis.
Future<String> _getOf(SaltDatabase db, Recipe r, int position) async {
  final body = await matchesBody(db, _fx, r);
  final m = ((body['items']! as List)[position] as Map)['match'] as Map;
  return '${(m['grams'] as num?)?.toStringAsFixed(2)}|${m['hold']}|'
      '${m['status']}|${m['gram_basis']}';
}

/// R7 (A13): a decision on the key made on ANOTHER recipe's line reaches a
/// moved row as the shipped "Decisions travel" rules give — the stored row,
/// the GET and the next compute (measured first by a printing probe on both
/// trees: at the base 412d9d5 every A row below was the 0 g rule row before
/// and after each verb, and a pick + apply_to_all applied 0 lines).
void travel() {
  for (final (aFile, aPos, bFile, bPos, verb, body, applied, row) in [
    (
      _risotto, 4, _pistou, 8, 'Confirm + apply_to_all', //
      {'confirmed': true, 'apply_to_all': true}, '0/0',
      '173468|Salt, table|auto|null|density|1.000000|4.51|from step 2: ¾ teaspoon (no amount on the line)',
    ),
    (
      _risotto,
      4,
      _pistou,
      8,
      'pick 746775 + apply_to_all',
      {'fdc_id': 746775, 'apply_to_all': true},
      '1/1',
      '746775|Salt, table, iodized|auto|null|portion|1.000000|4.57|from step 2: ¾ teaspoon (no amount on the line)',
    ),
    (
      _potAuFeu,
      1,
      _porkTenderloin,
      1,
      'Confirm + apply_to_all',
      {'confirmed': true, 'apply_to_all': true},
      '0/0',
      '173468|Salt, table|auto|null|density|1.000000|9.00|from step 1: 1 tablespoon (no amount on the line)',
    ),
    (
      _potAuFeu,
      1,
      _porkTenderloin,
      1,
      'pick 746775 + apply_to_all',
      {'fdc_id': 746775, 'apply_to_all': true},
      '1/1',
      '746775|Salt, table, iodized|auto|null|density|1.000000|9.00|from step 1: 1 tablespoon (no amount on the line)',
    ),
  ]) {
    test(
      'R7: $bFile|$bPos $verb → $aFile|$aPos keeps its step grams',
      () async {
        final (db, recipes) = await _computed([aFile, bFile]);
        final ra = recipes[aFile]!;
        final out = await applyMatchOverride(
          db,
          _fx,
          recipes[bFile]!,
          bPos,
          body,
        );
        expect('${out?.lines ?? 0}/${out?.recipes ?? 0}', applied);
        expect(_rowOf(db, ra, aPos), row);
        final [_, _, status, hold, _, _, grams, basis] = row.split('|');
        expect(await _getOf(db, ra, aPos), '$grams|$hold|$status|$basis');
        await matchAndCompute(db, _fx, ra);
        expect(_rowOf(db, ra, aPos), row);
      },
    );
  }
  test(
    'R7: a skip + apply_to_all elsewhere is refused (no food decision)',
    () async {
      final (db, recipes) = await _computed([_risotto, _pistou]);
      await expectLater(
        applyMatchOverride(db, _fx, recipes[_pistou]!, 8, {
          'skipped': true,
          'apply_to_all': true,
        }),
        throwsA(isA<ValidationException>()),
      );
      expect(
        _rowOf(db, recipes[_risotto]!, 4),
        '173468|Salt, table|auto|null|density|1.000000|4.51|from step 2: ¾ teaspoon (no amount on the line)',
      );
    },
  );
}

/// R8 (A13): a person's own verbs on a moved line, and the same verbs on the
/// line with no steps (it stays the rule row): the stored row, the GET and
/// the next compute. RE-PIN (PG1 batch, v133): a pick on the moved
/// amount-less line keeps the step print the engine weighs for it on the
/// picked record (746775's 6.1 g teaspoon: ¾ teaspoon 4.575 g, `portion`;
/// it stored no grams until v133); on the rule row (no steps) a pick still
/// stores no grams.
void ownVerbs() {
  const rule =
      'null|Seasoning to taste — no measurable amount|confirmed|null|null|1.000000|null|null';
  for (final (verb, body, moved, ruled) in [
    (
      'Confirm',
      {'confirmed': true},
      '173468|Salt, table|confirmed|null|density|1.000000|4.51|from step 2: ¾ teaspoon (no amount on the line)',
      rule,
    ),
    (
      'pick 746775',
      {'fdc_id': 746775},
      // RE-PIN (PG1 batch, v133): was
      // '746775|Salt, table, iodized|overridden|null|null|1.000000|null|null'.
      '746775|Salt, table, iodized|overridden|null|portion|1.000000|4.57|from step 2: ¾ teaspoon (no amount on the line)',
      '746775|Salt, table, iodized|overridden|null|null|1.000000|null|null',
    ),
    (
      'typed 5 g', {'grams': 5},
      '173468|Salt, table|overridden|null|override|1.000000|5.00|entered by hand',
      // Refused on the rule row: "Pick a matching food first, then set the
      // grams."
      rule,
    ),
    (
      'skip',
      {'skipped': true},
      '173468|Salt, table|skipped|null|density|1.000000|4.51|from step 2: ¾ teaspoon (no amount on the line)',
      'null|Seasoning to taste — no measurable amount|skipped|null|null|1.000000|null|null',
    ),
  ]) {
    for (final (label, steps, want) in [
      ('the moved line', true, moved),
      ('the same line with no steps (the rule row)', false, ruled),
    ]) {
      test(
        'R8: $verb on almost-hands-free-risotto-with-parmesan-and-herbs|4, $label',
        () async {
          final (db, _) = a.pathDb();
          final r = steps
              ? loadCorpusRecipe(_risotto)
              : loadCorpusRecipe(_risotto).copyWith(steps: const []);
          await d.editAndCompute(db, _fx, r);
          try {
            await applyMatchOverride(db, _fx, r, 4, body);
          } on ValidationException {
            expect((verb, steps), ('typed 5 g', false));
          }
          expect(_rowOf(db, r, 4), want);
          final [_, _, status, hold, _, _, grams, basis] = want.split('|');
          expect(await _getOf(db, r, 4), '$grams|$hold|$status|$basis');
          await matchAndCompute(db, _fx, r);
          expect(_rowOf(db, r, 4), want);
        },
      );
    }
  }
}

/// v102's P7 (the rule order inside the own-recipe settle, its mutants m7
/// and m8) on a line that STAYS a rule row: falafel|16 "Table salt" (step 2
/// prints salt, but |7 "1 teaspoon table salt" names salt in the same scope
/// — guard (i)); a pick of 746775 on |7 (the same key) leaves |16 the rule
/// row.
void ruleRowSibling() {
  test("falafel|7 pick 746775 → |16 'Table salt' stays the rule row", () async {
    const file = '0570-falafel.yaml';
    final (db, recipes) = await _computed([file]);
    final r = recipes[file]!;
    expect(nutritionLines(r)[16].raw, 'Table salt');
    expect(nutritionLines(r)[7].raw, '1 teaspoon table salt');
    const rule =
        'null|Seasoning to taste — no measurable amount|confirmed|null|null|1.000000|null|null';
    expect(_rowOf(db, r, 16), rule);
    await applyMatchOverride(db, _fx, r, 7, {'fdc_id': 746775});
    expect(d.rowOf(db, r, 7).fdcId, 746775);
    expect(_rowOf(db, r, 16), rule);
  });
}

/// R11: the label a person reads — breakfast-strata-with-spinach-and-
/// gruyere's sodium a serving (6 servings): 1,005.72 mg with |4 counted (the
/// v121 replay's), 617.29 mg with |4 skipped — the v120 replay's figure, the
/// rule row's 0 g (6.01 g × 387.58 mg/g ÷ 6 = +388.43 mg). RE-PIN (Matcher
/// v134, Run 095 U6): `dv_percent` is a whole number — 44.0 and 27.0 (was
/// 43.7 and 26.8, ÷ 2,300 mg to 1 place).
void label() {
  test('R11: the sodium a serving on the label, counted and skipped', () async {
    final (db, recipes) = await _computed([_strata]);
    final r = recipes[_strata]!;
    String sodium() => jsonEncode(
      (nutritionBody(db, r, forAdmin: false)['per_serving']! as Map)['sodium'],
    );
    expect(
      sodium(),
      '{"label":"Sodium","amount":1005.72,"unit":"mg","dv_percent":44.0}',
    );
    await applyMatchOverride(db, _fx, r, 4, {'skipped': true});
    expect(
      sodium(),
      '{"label":"Sodium","amount":617.29,"unit":"mg","dv_percent":27.0}',
    );
  });
}

/// R3 / Q7: the coat-station exclusion keeps ENERGY — chicken-katsu-crispy-
/// pan-fried-chicken-cutlets|2 "Salt" (step 1's dip) stays the rule row and
/// the dip's eggs keep M52's share (|1 53.35 g, the v120 row; counted, the
/// salt diluted the coat's carbohydrate share: 50.33 g, run 1's replay).
/// RE-PIN (Matcher v142, lane B4, 2026-12-11, the owner's ruling 4): |2
/// counts the dip's teaspoon at the eggs' share, `discarded` with the dip's
/// note — the salt never joins the dip's budget, so the eggs still keep
/// 53.35 g (ENERGY unchanged). Was: the rule row; title was "chicken-
/// katsu|2 stays the rule row; |1 eggs 53.35 g".
void coatStation() {
  test(
    "chicken-katsu|2 counts the dip at the eggs' share; |1 eggs 53.35 g",
    () async {
      const file = '0115-chicken-katsu-crispy-pan-fried-chicken-cutlets.yaml';
      final (db, recipes) = await _computed([file]);
      final r = recipes[file]!;
      expect(
        _rowOf(db, r, 2),
        '173468|Salt, table|auto|null|discarded|1.000000|3.21|discarded in cooking — only the dip on the food counted · approximation (dip: 1.17 g per g of the coat\'s carbohydrate — USDA FNDDS 2710785 "Breading or batter as ingredient in food": 15 g egg and 120 g water in 287 g at 40.1 g carbohydrate per 100 g; the dip\'s excess not counted)',
      );
      final eggs = d.rowOf(db, r, 1);
      expect(
        (eggs.fdcId, eggs.gramSource, eggs.grams?.toStringAsFixed(2)),
        (748967, 'discarded', '53.35'),
      );
    },
  );
}

/// R12 (A5): ONE loop over every corpus recipe's own lines — the selector.
/// The amount-less seasoning lines `measuredStepSalt` turns into food rows
/// are exactly the v121 replay's 149 main rows (count, and the SHA-256 of
/// the sorted "file|position grams basis" list, each `stepAmountGrams` on SR
/// 173468 — the replay's grams and basis, compared row by row with
/// kit/moved_g2.tsv: 0 differences); every other one (413: pepper, no
/// reading, a medium, every print lost, a coat station) is not. The titled
/// sections are not looped: the one stamped section row is tamales §0|7
/// ([section]); 13 more section lines read a step in sections no host
/// routes to (none stored).
void property() {
  test(
    'R12: the selector over every corpus recipe',
    () async {
      final salt = (await _fx.food(173468))!;
      final files =
          Directory(corpusRecipesDir)
              .listSync()
              .whereType<File>()
              .where((f) => f.path.endsWith('.yaml'))
              .map((f) => f.uri.pathSegments.last)
              .toList()
            ..sort();
      final food = <String>[];
      var other = 0;
      for (final file in files) {
        final r = loadCorpusRecipe(file);
        for (final (i, line) in nutritionLines(r).indexed) {
          final n = normalizeItem(lineItemOf(line));
          if (line.amounts.isNotEmpty || !isSeasoningToTaste(n)) {
            continue;
          }
          final read = _reading(r, i, salt);
          if (read == 'rule') {
            other++;
          } else {
            food.add('$file|$i $read');
          }
        }
      }
      food.sort();
      // RE-PIN (P9b batch, v131): 36 more main lines measured — the lines
      // whose prints a medium takes beside a kept one — was (149, 413).
      // RE-PIN (v138 batch, 2026-12-09, R-A + M1): 8 more main lines
      // measured — pho|9, mushroom-bisque|3, cherry-tomato|2, linguine|12,
      // chinese-pork-dumplings|3 (R-A) and pinto|0, pasta-with-pesto|3,
      // mujaddara|5 (M1) — was (185, 377).
      // RE-PIN (v140 batch, 2026-12-11, lane S, the owner's rulings 2 and
      // 3): 3 more main lines measured — mediterranean-chopped-salad|2,
      // crispy-potato-latkes|2 (the dry draw) and lighter-chicken-and-
      // dumplings|1 (the skin) — was (193, 369).
      // RE-PIN (v140 batch, 2026-12-11, lane K, the owner's ruling 1): 16
      // more main lines measured — the rule rows whose cooking water the
      // steps keep a stated part of (tostadas|4, biryani|10, pecorino|2,
      // austrian|4 and twelve pasta pots: carbonara|8, tomato-bacon|5,
      // orecchiette 1132|5, fresh-tomato-sauce|4, slow-simmered|2,
      // fresh-tomatoes-and-herbs|4, trapanese|0, ragu|16,
      // spaghetti-puttanesca|1, quick-mushroom-ragu|9, summer-puttanesca|7,
      // weeknight-tagliatelle|3) — the list diffed line by line on both
      // trees (was (196, 366)).
      // RE-PIN (v141 batch, 2026-12-11, lane M): 55 more main lines
      // measured — guard (ii) reads the salt's own words (M1), a repeat
      // printing its own salt amount (M3: esquites|4), guard (iii) the
      // salt's own hedge (M2), light-macaroni-and-cheese|0's "celery salt"
      // line no salt line (M5) and the prints no salt line has in scope
      // (M6: ground-beef-tacos|8, enchiladas-verdes|9, carnitas|5,
      // pan-seared-scallops|4, sunday-gravy|15) — every one a moved row of
      // the lane's replay; the list diffed line by line on both trees (was
      // (212, 350)).
      // RE-PIN (v141 batch, 2026-12-11, lane C, the owner's ruling 3): 8
      // more main lines measured — the "each <piece>" salt counted × the
      // printed pieces (crispy-skinned-chicken-breasts|1, pan-seared-thick-
      // cut-pork-chops|1, french-style-pork-chops|1, poached-fish-fillets|1,
      // crispy-slow-roasted-pork-belly|1, rosemary-focaccia|6) or as the
      // printed total (braised-brisket|1, ultimate-charcoal-grilled-
      // steaks|1) — the lane's 8 moved rows; the list diffed line by line
      // on both trees (was (267, 295)).
      // RE-PIN (v141 batch, 2026-12-11, lane S, the owner's ruling 4): one
      // main line fewer measured — easier-fried-chicken|1, its step-1
      // tablespoon in the buttermilk soak the chicken is lifted out of now a
      // brine and step 2's teaspoon a coat's, so no print is counted.
      // RE-PIN (v141 merge, 2026-12-11): lanes C and S together, measured on
      // the merged tree (lane C alone (275, 287); lane S alone (266, 296)).
      // RE-PIN (v142 lane A, 2026-12-11, the owner's ruling 1): 4 more main
      // lines measured — easier-roast-turkey-and-gravy|1 and
      // italian-style-grilled-chicken|7 (A1: a salt mixture used whole),
      // roast-rack-of-lamb-with-roasted-red-pepper-relish|1 (A3: the mix's
      // part) and american-potato-salad-with-hard-cooked-eggs-and-sweet-
      // pickles|2 (A2) — the lane's replay rows; the list diffed line by
      // line on both trees (was (274, 288)).
      // RE-PIN (v142 batch, 2026-12-11, lane P, the owner's rulings 2 and 3
      // of that day): 7 more main lines measured — porchetta|4 (P1: the cut
      // prints "2 equal pieces"), perfect-pan-seared-pork-tenderloin-
      // steaks|1 (P2: 2 tenderloins × "halve each"), and the plain prints
      // beside uncountable per-piece salt (P3): roast-chicken-with-warm-
      // bread-salad|1, roast-whole-turkey-breast-with-gravy (0162)|1,
      // simple-grill-roasted-turkey|1, pollo-en-pepitoria|1, pommes-anna|3
      // — the lane's 7 moved rows; the list diffed line by line on both
      // trees (was (274, 288)).
      // RE-PIN (Matcher v142, lane B, 2026-12-11): 9 more main lines
      // measured — B1's six orphan readers (chicken-pot-pie|6,
      // roast-beef-tenderloin-with-caramelized-onion|9, potato-gnocchi|3,
      // baked-manicotti|4, vegetable-lasagna|14, spaghetti-and-meatballs|15),
      // B2's crowd|21 and B4's dips' salt lines (katsu|2, almond-crusted|1);
      // the list diffed line by line on both trees (was (274, 288)).
      // RE-PIN (Matcher v142 merge, 2026-12-11): lanes A, P, B and C
      // together, measured on the merged tree — the 20 new lines are lane
      // A's 4, lane P's 7 and lane B's 9, no other (the list dumped on the
      // base and the merged tree and diffed line by line; lane A alone
      // (278, 284), lane P alone (281, 281), lane B alone (283, 279), lane
      // C alone (274, 288)).
      // RE-PIN (since v143, 2026-12-15, lane S, the owner's ruling "The
      // flour's share"): 7 more main lines measured — the coat-station salt
      // lines arm (c') no longer loses (chicken-kiev|8, easier-fried-
      // chicken|1, crispy-pan-fried-pork-chops|5, crunchy-oven-fried-
      // fish|2, chicken-fried-steaks|1, lighter-chicken-parmesan|5,
      // chicken-francese|8); the list dumped on the base and the tip and
      // diffed line by line (was (294, 268)).
      // RE-PIN (since v143, 2026-12-15, lane X, the same ruling): 2 more
      // main lines measured — fish-and-chips|7 (its coat-station print is
      // in the batter left in the bowl: "12.03 from step 2: 2 teaspoons")
      // and crunchy-baked-pork-chops|0 (its line is also the brine's: "1.50
      // from step 2: ¼ teaspoon … not counted: ¼ cup …"); the list dumped
      // on lane S's tree and lane X's and diffed line by line — those 2
      // lines, nothing else (was (301, 261)).
      // RE-PIN (v156 gate, 2026-12-28): 2 more main lines are seasoning by the
      // pattern, no food row among them — "Table salt and ground white pepper"
      // (maryland-crab-cakes|6) and "Salt and coarsely ground white pepper"
      // (thai-grilled-beef-salad|8); the food list is the same (was (303,
      // 259)).
      expect((food.length, other), (303, 261));
      expect(
        sha256.convert(utf8.encode(food.join('\n'))).toString(),
        // RE-PIN (P9b batch, v131): the list's hash with the 36 (was
        // 9b74984b…).
        // RE-PIN (fix134 batch, v134, Run 095 U32): four bases name the
        // PRINTED step — paella-on-the-grill|1 'steps 1, 5' (was 1, 6),
        // grilled-frozen-steaks|1 and grilled-tuna-steaks|4 'step 3' (was
        // 4), grilled-baba-ghanoush|5 'step 4' (was 5); with U32 put back
        // the old hash returns (was 0f5aa98a…).
        // RE-PIN (v138 batch, 2026-12-09, R-A + M1): the 8 new lines and
        // the four whose grams and basis move (pasta-alla-norcina|0,
        // shepherds-pie|2, carne-adovada|1, apple-strudel|5) (was
        // 13b5c39a…).
        // RE-PIN (v139 batch, 2026-12-10, lane S (b'')): one line moves —
        // panzanella-italian-bread-salad|2 "1.50 from step 1: ¼ teaspoon …
        // not counted: ½ teaspoon …" → "4.51 from steps 1, 2: ¼ teaspoon +
        // ½ teaspoon (no amount on the line)"; the list diffed line by line
        // on both trees, nothing else (was f780df88…).
        // RE-PIN (v140 batch, 2026-12-11, lane S): the 3 new lines and the
        // three whose grams and basis move — crispy-salt-and-pepper-
        // shrimp|2 1.50 → 4.50 ("from steps 1, 6: 1 teaspoon + ½ teaspoon"),
        // french-style-chicken-and-stuffing-in-a-pot|17 1.50 → 4.51 ("from
        // steps 3, 4: ½ teaspoon + ¼ teaspoon"), chinese-pork-dumplings|3
        // 3.01 → 6.01 ("from steps 2, 3: ½ teaspoon + ½ teaspoon"), each
        // losing its "not counted" clause; the list diffed line by line on
        // both trees, nothing else (was ff4a07f8…).
        // RE-PIN (v140 batch, 2026-12-11, lane K, the owner's ruling 1): the
        // 16 new lines and the 19 whose grams and basis move (each pot's
        // print now counted at its kept share, cuban|0's in full), each
        // losing its "not counted" clause but cuban's (its brine stays);
        // the list diffed line by line on both trees, nothing else (was
        // 91dd2b49…).
        // RE-PIN (v141 batch, 2026-12-11, lane M): the 55 new lines and the
        // three whose grams and basis move — best-crab-cakes|3 3.01 → 4.51
        // and pasta-with-pesto-alla-trapanese|0 0.56 → 6.58 (M2: a hedged
        // print beside a weighed one), catalan-style-beef-stew|3 6.00 →
        // 7.50 (M6: the picada's ½ teaspoon); the list diffed line by line
        // on both trees, nothing else (was e5b409b3…).
        // RE-PIN (v141 batch, 2026-12-11, lane C): the 8 new lines, no
        // other line moves; the list diffed line by line on both trees
        // (was fe9a447f…).
        // RE-PIN (v141 batch, 2026-12-11, lane S, the owner's ruling 4): the
        // list loses one line, "0149-easier-fried-chicken.yaml|1 18.04 from
        // step 1: 1 tablespoon …" (a brine now: the buttermilk soak the
        // chicken is lifted out of).
        // RE-PIN (v141 merge, 2026-12-11): lanes C and S together — lane C's
        // 8 lines in, lane S's one line out; measured on the merged tree
        // (lane C alone 31c12091…; lane S alone 1fa10e9b…).
        // RE-PIN (v142 lane A, 2026-12-11, ruling 1): the 4 new lines and
        // barbecued-baby-back-ribs|0 4.51 → 2.25 (the rub's 6 of 12
        // teaspoons); the list diffed line by line on both trees, nothing
        // else (was 8705e917…, measured again on the base tree).
        // RE-PIN (v142 batch, 2026-12-11, lane P): the 7 new lines, no other
        // line moves; the list diffed line by line on both trees (was
        // 8705e917…).
        // RE-PIN (Matcher v142, lane B, 2026-12-11): the 9 new lines and
        // B3's two whose grams and basis move — horseradish-crusted-beef-
        // tenderloin|1 9.00 → 9.75 ("from steps 1, 2: 1 tablespoon + ¼
        // teaspoon") and vegan-baja-style-cauliflower-tacos|5 1.50 → 7.52
        // ("from steps 1, 2: ¼ teaspoon + 1 teaspoon"), each losing its "not
        // counted" clause; the list diffed line by line on both trees,
        // nothing else (was 8705e917…).
        // RE-PIN (v142 batch, 2026-12-11, lane C1): one line moves —
        // pasta-with-pesto-potatoes-and-green-beans|3 "3.01 from step 4: ½
        // teaspoon … not counted: 1 tablespoon + ¼ teaspoon …" → "4.89 from
        // steps 2, 4: 1 tablespoon + ½ teaspoon … not counted: ¼ teaspoon
        // …"; the list diffed line by line on both trees, nothing else (was
        // 8705e917…).
        // RE-PIN (Matcher v142 merge, 2026-12-11): the four lanes together,
        // measured on the merged tree — the 20 new lines (A 4, P 7, B 9) and
        // the four whose grams and basis move (A: barbecued-baby-back-
        // ribs|0; B3: horseradish-crusted-beef-tenderloin|1 and vegan-baja-
        // style-cauliflower-tacos|5; C1: pasta-with-pesto-potatoes-and-
        // green-beans|3); the list diffed line by line against the base
        // tree's (8705e917…), nothing else (lane A alone 90174d5c…, P alone
        // 2eb78da7…, B alone 8d26d739…, C alone c601a7ae…).
        // RE-PIN (since v143, 2026-12-15, lane S): the 7 new lines and
        // nut-crusted-chicken-breasts-with-lemon-and-thyme|1 "1.50 from step
        // 1: ½ teaspoon … not counted: ½ teaspoon …" → "3.00 from steps 1,
        // 2: ½ teaspoon + ½ teaspoon …" (its crumb station's print no longer
        // lost); the list diffed line by line on both trees, nothing else
        // (was 77396594…).
        // RE-PIN (since v143, 2026-12-15, lane X): the 2 new lines
        // (fish-and-chips|7, crunchy-baked-pork-chops|0), no other line
        // moves; the list diffed line by line on both trees (was
        // 0e964454…).
        'c218138bc4687c2df8ccd604618163faea3d9f1b832fc2b5fe3aaba9d18081ba',
      );
    },
    timeout: const Timeout(Duration(minutes: 3)),
  );
}

String _fill(String sentence) => List.filled(
  capStep ~/ sentence.length,
  sentence,
).join().trim();

/// R14 / Q8 (RULE C): the new arm at the caps — 400 lines ("Table salt" and
/// 399 "Ground black pepper"), 120 steps of 10,000 characters. TRUE: every
/// sentence prints "½ teaspoon salt" (48,000 prints, each asked of
/// `_lostSaltPrint` — its tables built once, `memo:lostSalt` — and of the
/// per-print medium); QUIET: no print (the rule row). The counts EXACT, the
/// clock a backstop. Measured on both trees (scratch probe): the base reads
/// nothing on either shape (TRUE compute 288 ms, its counts the index's
/// alone); v2's per-print scan form (no tables) took 848,811 ms on the TRUE
/// compute.
/// RE-PIN (M109 batch, v122): + memo:rinsedCureLines 1 (the rinsed-cure
/// reader, once per index) on TRUE's compute and GET and QUIET's GET, and
/// memo:scrapedOff 1 (the scraped-off flag) on TRUE's GET; QUIET's compute
/// unchanged; no other family moves.
/// RE-PIN (P9b batch, v131): + memo:printedSaltMedium 1 on TRUE's compute
/// and GET (a print's medium, once per line and amount); TRUE's GET now
/// asks the medium the compute asks — + ends 120, hits 360, lineMentions
/// 2 → 4, memo:firstOwn 4, memo:firstShare 1, memo:parted 48000,
/// memo:shares 1, mentionVisits 192000 (the compute's own figures); QUIET
/// unchanged.
/// RE-PIN (v138 batch, M1): a print's medium is read at ITS OWN mention —
/// memo:printedSaltMedium 1 → 48000 (once per print, each its own key) and
/// + memo:printMentions 1 (the salt mentions placed by sentence and amount,
/// once); a print line asks no group, pair or share — memo:firstOwn 4,
/// memo:firstShare 1, memo:shares 1 gone and lineMentions 4 → 2 (the real
/// line's own); mentionVisits unchanged (192000), on TRUE's compute and
/// GET; QUIET unchanged.
/// RE-PIN (v141 batch, 2026-12-11, lane M, M6): + memo:saltOrphans 1 (the
/// steps no salt line has in scope and their reader, once per index) on
/// TRUE's compute and GET and QUIET's compute — every path that reads a
/// seasoning salt line's steps; QUIET's GET unchanged; no other family
/// moves.
/// RE-PIN (v141 batch, 2026-12-11, lane S, the owner's ruling 4): +
/// memo:soakSentences 1 (the salted-soak sentences, once per index) on
/// TRUE's compute and GET and QUIET's GET — every path that asks a salt
/// line's or print's medium past the drained-away arm; QUIET's compute
/// unchanged; no other family moves.
/// RE-PIN (v142 lane A, 2026-12-11, the owner's ruling 1): +
/// memo:seasoningMixes 1 (the seasoning mixes the steps make and name, once
/// per index) on TRUE's compute and GET — a salt line's step prints ask
/// whether they portion a mix; QUIET unchanged (no print); measured.
void caps() {
  group('RULE C, measured step salt at the caps', skip: skipIfNoCorpus, () {
    // RE-PIN (since v143, 2026-12-15, the owner's ruling "The flour's
    // share"): TRUE's GET reads the salt line's coat-station prints once
    // (`memo:stationPrints`: 1, a decision's plan gate); the rest unchanged.
    for (final (shape, sentence, row, compute, get) in [
      (
        'TRUE',
        'Stir in ½ teaspoon salt. ',
        '173468 auto 144318.78',
        // RE-PIN (v145, 2026-12-16): + memo:dipSentences, once per index, in each
        // of this file's count pins (measured).
        '{"allSentences":1,"cheese":1,"ends":120,"heads":1,"hits":360,"indexes":1,"lineMentions":2,"lower":1,"memo:braise":1,"memo:brinedByVolume":1,"memo:browningFat":1,"memo:dipSentences":1,"memo:dips":1,"memo:dissolving":1,"memo:kept":1,"memo:keptSolids":1,"memo:labelScope":1,"memo:lastRinse":1,"memo:leftInBowl":1,"memo:lostSalt":1,"memo:mentions":1,"memo:naming":2,"memo:parted":48000,"memo:parting":1,"memo:pourAway":1,"memo:printMentions":1,"memo:printedSaltMedium":48000,"memo:rinsedCureLines":1,"memo:saltLines":1,"memo:saltOrphans":1,"memo:seasoningMixes":1,"memo:soakSentences":1,"memo:starter":1,"memo:stepAmountGrams":2,"memo:stepAmounts":1,"memo:stepAmountsAt":1,"memo:strain":1,"mentionVisits":192000,"mentions":48000,"sentences":48000,"stepPrints":48000,"stepPrintsWalked":48000,"words":192000}',
        '{"allSentences":1,"carriedReads":1,"cheese":1,"ends":120,"heads":1,"hits":360,"indexes":1,"lineMentions":2,"lower":1,"memo:braise":1,"memo:brineWords":1,"memo:brinedByVolume":1,"memo:brines":1,"memo:browningFat":1,"memo:cutShare":1,"memo:dipSentences":1,"memo:dips":1,"memo:dissolving":1,"memo:kept":1,"memo:keptSolids":1,"memo:labelScope":1,"memo:lastRinse":1,"memo:leftInBowl":1,"memo:liftedFromMarinade":1,"memo:lostSalt":1,"memo:mentions":1,"memo:naming":2,"memo:panFatLines":1,"memo:parted":48000,"memo:parting":1,"memo:pourAway":1,"memo:printMentions":1,"memo:printedSaltMedium":48000,"memo:rinsedCureLines":1,"memo:saltLines":1,"memo:saltOrphans":1,"memo:scrapedOff":1,"memo:seasoningMixes":1,"memo:soakSentences":1,"memo:starter":1,"memo:stationPrints":1,"memo:stepAmountGrams":1,"memo:stepAmounts":1,"memo:stepAmountsAt":1,"memo:strain":1,"memo:strainAt":1,"memo:wordHeads":1,"mentionVisits":192000,"mentions":48000,"sentences":48000,"stepPrints":48000,"stepPrintsWalked":48000,"words":192000}',
      ),
      (
        'QUIET',
        'Stir in the pepper. ',
        'null confirmed null',
        '{"heads":1,"indexes":1,"lower":1,"memo:browningFat":1,"memo:dipSentences":1,"memo:dips":1,"memo:keptSolids":1,"memo:labelScope":1,"memo:leftInBowl":1,"memo:naming":2,"memo:saltLines":1,"memo:saltOrphans":1,"memo:stepAmounts":1,"memo:stepAmountsAt":1,"sentences":60000,"stepPrints":0,"words":240000}',
        '{"allSentences":1,"cheese":1,"heads":1,"indexes":1,"lineMentions":2,"lower":1,"memo:braise":1,"memo:brineWords":1,"memo:brinedByVolume":1,"memo:brines":1,"memo:dissolving":1,"memo:kept":1,"memo:lastRinse":1,"memo:mentions":1,"memo:naming":1,"memo:parting":1,"memo:pourAway":1,"memo:rinsedCureLines":1,"memo:soakSentences":1,"memo:starter":1,"memo:strain":1,"memo:strainAt":1,"memo:wordHeads":1,"mentions":0,"sentences":60000,"words":240000}',
      ),
    ]) {
      test(
        '$shape: the counts exact, within the backstop',
        () async {
          final dir = Directory.systemTemp.createTempSync('salt-v121-cap-');
          final db = SaltDatabase.open(
            ServerConfig(
              dataDir: dir.path,
              logLevel: Level.WARNING,
              trustProxy: false,
            ).dbPath,
          )..upsertSource(slug: 'atk-tv-2023', name: 'ATK', type: 'epub');
          addTearDown(() {
            db.dispose();
            dir.deleteSync(recursive: true);
          });
          final fdc = FixtureProvider(pending: {...pendingSearches});
          final r =
              capped(loadCorpusRecipe(_risotto), [
                'Table salt',
                ...List.filled(capLines - 1, 'Ground black pepper'),
              ], List.filled(capSteps, _fill(sentence))).copyWith(
                id: 'cap-$shape',
                slug: 'cap-$shape',
              );
          db.upsertRecipe(
            r,
            sourceSlug: 'atk-tv-2023',
            contentHash: contentHashOf(r),
          );
          final stored = db.recipeByIdOrSlug(r.id)!.recipe;
          stepIndexCounts.clear();
          final sw = Stopwatch()..start();
          expect(await matchAndCompute(db, fdc, stored), isNull);
          expect(sw.elapsedMilliseconds, lessThan(backstopMs));
          final computed = Map.of(stepIndexCounts);
          expectBounded(stored, computed, '$shape compute');
          expect(computed, jsonDecode(compute), reason: '$shape compute');
          final m = db.ingredientMatchesFor(r.id).first;
          expect('${m.fdcId} ${m.status} ${m.grams?.toStringAsFixed(2)}', row);
          stepIndexCounts.clear();
          sw.reset();
          final body = await matchesBody(
            db,
            fdc,
            db.recipeByIdOrSlug(r.id)!.recipe,
          );
          expect(sw.elapsedMilliseconds, lessThan(backstopMs));
          final got = Map.of(stepIndexCounts);
          expectBounded(stored, got, '$shape GET');
          expect(got, jsonDecode(get), reason: '$shape GET');
          expect(body['items']! as List, hasLength(capLines));
        },
        timeout: const Timeout(Duration(minutes: 3)),
      );
    }
  });
}

/// A recipe of [lines] and [steps] (synthesized: a STATED exception — each
/// case below names the gate no corpus line alone decides and the corpus
/// sentence its wording follows).
Recipe _syn(List<String> lines, List<String> steps) => Recipe(
  id: 'syn',
  title: 'syn',
  slug: 'syn',
  source: const RecipeSource(name: 'Test', type: 'book'),
  ingredients: [
    IngredientGroup(
      items: [
        for (final raw in lines)
          () {
            final p = parseIngredientLine(raw);
            return IngredientLine(
              raw: raw,
              item: p.item,
              prep: p.prep,
              amounts: p.amounts,
            );
          }(),
      ],
    ),
  ],
  steps: [
    for (final (i, s) in steps.indexed) RecipeStep(number: i + 1, text: s),
  ],
);

/// R13 / A1: the gates whose narrowed neighbour survived every corpus pin
/// (the whole-library replay under each byte-identical to the tip's), each
/// shown to change behaviour on one synthesized input and pinned there.
void synthesized() {
  group('v121 synthesized gates (stated exceptions)', () {
    for (final (gate, steps, want) in [
      (
        // (c') `\bdredg` alone (the corpus's dredge stations also shake or
        // pat the excess: chicken-kiev, lighter-chicken-parmesan).
        'dredge',
        [
          'Combine flour and ½ teaspoon salt in shallow dish.',
          'Dredge cutlets in flour mixture.',
        ],
        // RE-PIN (since v143, 2026-12-15, the owner's ruling "The
        // flour's share"): (c') names the station and no longer loses the
        // print — the engine reading weighs it (was 'rule'); the gate now
        // decides [_m52Plan]'s station arm, pinned on the corpus rows of
        // nutrition_v143_s_test.dart.
        '3.01 from step 1: ½ teaspoon (no amount on the line)',
      ),
      (
        // (c') "coat both sides" with a crumb (the mojo steak's coat
        // sentence, with panko in the print's step).
        'coat both sides',
        [
          'Combine panko and ½ teaspoon salt in bowl.',
          'Press cutlets into panko to coat both sides.',
        ],
        // RE-PIN (since v143, 2026-12-15, the owner's ruling "The
        // flour's share"): (c') names the station and no longer loses the
        // print — the engine reading weighs it (was 'rule'); the gate now
        // decides [_m52Plan]'s station arm, pinned on the corpus rows of
        // nutrition_v143_s_test.dart.
        '3.01 from step 1: ½ teaspoon (no amount on the line)',
      ),
      (
        // (c') the crumb word `bread` alone.
        'bread',
        [
          'Pulse bread and ½ teaspoon salt in food processor.',
          'Dredge cutlets in bread mixture.',
        ],
        // RE-PIN (since v143, 2026-12-15, the owner's ruling "The
        // flour's share"): (c') names the station and no longer loses the
        // print — the engine reading weighs it (was 'rule'); the gate now
        // decides [_m52Plan]'s station arm, pinned on the corpus rows of
        // nutrition_v143_s_test.dart.
        '3.01 from step 1: ½ teaspoon (no amount on the line)',
      ),
      (
        // (b) "let … soak" alone (the bean soaks also drain).
        'let soak',
        [
          'Combine beans and 1 tablespoon salt in large bowl and let beans soak overnight.',
        ],
        'rule',
      ),
      (
        // (a) a later "draining" (`_saltDrain`'s inflections; the corpus's
        // rice-wine toss, crispy-salt-and-pepper-shrimp|2, meets "drain").
        // RE-PIN (v140 batch, 2026-12-11, lane S, the owner's ruling 2):
        // (a'') a rice-wine marinade is no pot — counted in full (was
        // 'rule'); the inflection stays pinned by 'draining (water)' below.
        'draining',
        [
          'Toss shrimp with 1 tablespoon rice wine and 1 teaspoon salt in bowl.',
          'Refrigerate for 15 minutes before draining shrimp and patting dry.',
        ],
        '6.01 from step 1: 1 teaspoon (no amount on the line)',
      ),
      (
        // v140: the same toss in WATER (a pot, `_saltPot`) — "draining"
        // still drops it (the inflection pin the rice-wine case held).
        'draining (water)',
        [
          'Toss shrimp with 1 tablespoon water and 1 teaspoon salt in bowl.',
          'Refrigerate for 15 minutes before draining shrimp and patting dry.',
        ],
        'rule',
      ),
      (
        // (d) S names `chicken` alone (the corpus prints name breasts or
        // thighs too).
        // RE-PIN (v140 batch, 2026-12-11, lane S, the owner's ruling 3b):
        // (d) no longer drops — counted, flagged (was 'rule'); the gate now
        // decides the flag, pinned in the loop below.
        'chicken',
        ['Season chicken with ½ teaspoon salt.', 'Remove and discard skin.'],
        '3.01 from step 1: ½ teaspoon (no amount on the line)',
      ),
      (
        // The coat-station exclusion's batter arm (`_batterInBowl`): the
        // corpus's batter lines are refused by `_dipsOf` or (c') as well
        // (fish-and-chips|7).
        'batter left in the bowl',
        [
          'Whisk cornstarch, beer, and ½ teaspoon salt in bowl to make batter.',
          'Dip fish in batter, allowing excess batter to drip back into bowl.',
        ],
        'rule',
      ),
    ]) {
      // RE-PIN (v140 batch, 2026-12-11, lane S): the name said "stays off";
      // 'draining' (rice wine) and 'chicken' now count — was '$gate: a
      // print it alone decides stays off'.
      test('$gate: the reading of a print it alone decides', () async {
        // RE-PIN (v138 batch, 2026-12-09, R-A (a')): a later drain must be S's own —
        // 'draining' names a line head S names (shrimp), so that recipe
        // carries a shrimp line as the corpus's does (was 'Table salt'
        // alone).
        // RE-PIN (Matcher v142, lane B3, 2026-12-11): (c) drops a coat
        // station's salt only where the recipe HOLDS a coat (`_holdsCoat`:
        // a line other than a seasoning salt line read as `coating`) — the
        // three coat gates carry a held dredge line, "for dredging" (read as
        // a coat by its own words, `_forDredging`), so each station sentence
        // still decides (was 'Table salt' alone, which now counts: a coat no
        // line holds is eaten whole — measured, '3.01 from step 1: ½
        // teaspoon (no amount on the line)').
        final r = _syn([
          'Table salt',
          if (gate.startsWith('draining')) '1 pound shrimp',
          if (const {'dredge', 'coat both sides', 'bread'}.contains(gate))
            '½ cup all-purpose flour, for dredging',
        ], steps);
        expect(_reading(r, 0, (await _fx.food(173468))!), want);
        if (gate == 'chicken') {
          expect(m50FlagOf(r, nutritionLines(r)[0]), stepSaltSkinFlag);
        }
      });
    }
    test('the line-level medium ask: "Table salt, for brining" stays the '
        'rule row', () async {
      // `measuredStepSalt`'s `discardedMediumOf(recipe, line, salt)` (the
      // amount-less line's own text; verify1 D1): the line's "for brining"
      // is a brine, while the per-print ask's "½ teaspoon table salt" reads
      // none — the line ask alone decides. No amount-less corpus line names
      // a purpose (corpus reach 0); the spelling follows the corpus's "½ cup
      // table salt, for brining" (0125, 0240) without its amount. Measured.
      final r = _syn(
        ['Table salt, for brining', '4 pork chops'],
        ['Season chops with ½ teaspoon salt.'],
      );
      expect(_reading(r, 0, (await _fx.food(173468))!), 'rule');
      // The same line without the purpose is counted (the control).
      final c = _syn(
        ['Table salt', '4 pork chops'],
        ['Season chops with ½ teaspoon salt.'],
      );
      expect(
        _reading(c, 0, (await _fx.food(173468))!),
        '3.01 from step 1: ½ teaspoon (no amount on the line)',
      );
    });
    test("(e') each liquid word that decides no corpus row: a discarded "
        'remainder of it keeps the print off', () async {
      // The owner gate's mutant: `_saltLeftLiquid` narrowed to the two words
      // on which a corpus sentence decides a seasoning-salt print (sauce —
      // spicy-pork-tacos-al-pastor|5; liquid —
      // cherry-tomato-salad-with-feta-and-olives|2 and the carne adovada)
      // passed this whole file, and the whole-library replay under it was
      // byte-identical to the tip's. The corpus names two of the other four
      // words in such a sentence — broth (braised-turkey, step 5) and water
      // (foolproof-spaghetti-carbonara, step 2) — and neither follows a
      // seasoning-salt print. Each of the four is pinned here on a
      // synthesized step (a STATED exception; the wording follows the carne
      // adovada's "discard remaining soaking liquid"). No other arm reads
      // these steps: no drain, no crumb, no chicken.
      // RE-PIN (v138 batch, 2026-12-09, R-A (e')): (e) fires only when S itself names a
      // liquid — S whisks the salt into SAUCE (al pastor's word) here and
      // in the control (was "into mixture", which S then names no liquid).
      final salt = (await _fx.food(173468))!;
      for (final word in ['broth', 'marinade', 'brine', 'water']) {
        final r = _syn(
          ['Table salt'],
          [
            'Whisk ½ teaspoon salt into sauce in bowl.',
            'Reserve ½ cup of mixture; discard remaining $word.',
          ],
        );
        expect(_reading(r, 0, salt), 'rule', reason: word);
      }
      // The control: a discarded remainder that names no liquid.
      final c = _syn(
        ['Table salt'],
        [
          'Whisk ½ teaspoon salt into sauce in bowl.',
          'Reserve ½ cup of mixture; discard remaining herbs.',
        ],
      );
      expect(
        _reading(c, 0, salt),
        '3.01 from step 1: ½ teaspoon (no amount on the line)',
      );
    });
    test('flake sea salt: its step teaspoon weighs 3.55 g', () async {
      // The design's mutant (e), the kosher flag of the weighing: no moved
      // corpus row is a flake spelling (corpus lines "Flake sea salt" read
      // no print), so the pin is this one; measured value.
      final r = _syn(['Flake sea salt'], ['Stir in 1 teaspoon salt.']);
      expect(
        _reading(r, 0, (await _fx.food(173468))!),
        '3.55 from step 1: 1 teaspoon (no amount on the line)',
      );
    });
    test(
      'the compute asks no search for a measured salt line (one detail)',
      () async {
        final (db, _) = a.pathDb();
        final fx = FixtureProvider(pending: pendingSearches);
        final r = _syn(['Table salt'], ['Stir in ½ teaspoon salt.']);
        await d.editAndCompute(db, fx, r);
        expect((fx.searchCalls, fx.foodCalls), (0, 1));
        expect(
          _rowOf(db, r, 0),
          '173468|Salt, table|auto|null|density|1.000000|3.01|from step 1: ½ teaspoon (no amount on the line)',
        );
      },
    );
  });
}
