// Matcher v130 (batch M112, the owner's ruling of 2026-11-21): a SALT line
// the steps divide between cooking water, a salt bed or an ice bath and the
// dish counts the dish's WRITTEN share — an eaten plus part, or the rest of
// a written pot share — unheld, the medium's share 0 g, its basis naming
// what was left out ([engineOutcome]'s policy branch, `_dividedSaltPrint`,
// `_gramBasis`, `_notCounted`). matcherVersion 111 → 112.
//
// Every valid input is a real corpus recipe on the recorded FDC answers
// (173468 "Salt, table", 746775; 748608 in (h), (i) and (k); 173430 in
// (i); 167747 "Lemon juice, raw" in (j)). No synthesized input; (i)'s
// typed amount is a person's 5 g.
// ignore_for_file: lines_longer_than_80_chars
import 'dart:convert';

import 'package:salt_server/src/db/salt_database.dart';
import 'package:salt_server/src/handlers/nutrition_handlers.dart';
import 'package:salt_server/src/nutrition/engine.dart';
import 'package:salt_server/src/nutrition/grams.dart';
import 'package:salt_server/src/nutrition/matcher.dart';
import 'package:salt_server/src/nutrition/nutrients.dart';
import 'package:salt_server/src/nutrition/panel_fills.g.dart';
import 'package:salt_server/src/nutrition/provider.dart';
import 'package:salt_shared/salt_shared.dart';
import 'package:test/test.dart';

import 'nutrition_v25_decided_test.dart' as d;
import 'nutrition_writepath_test.dart' as wp;
import 'support/corpus.dart';
import 'support/fdc_fixtures.dart';

final _fx = FixtureProvider(pending: pendingSearches);

/// The six rows (G1 on SNAPW2): file, position, the medium, the stored
/// grams (the dish's written share on 173468), the basis.
const _six = [
  (
    '0300-classic-macaroni-and-cheese.yaml',
    2,
    DiscardedMedium.cookingWater,
    6.0132824,
    'discarded in cooking — only "plus 1 teaspoon table salt" counted · not counted: 1 tablespoon the steps drain off or discard',
  ),
  (
    '0301-stovetop-macaroni-and-cheese.yaml',
    5,
    DiscardedMedium.cookingWater,
    3.0066412,
    'discarded in cooking — only the part the recipe keeps counted · not counted: 1½ teaspoons the steps drain off or discard',
  ),
  (
    '0303-cincinnati-chili.yaml',
    0,
    DiscardedMedium.cookingWater,
    6.0132824,
    'discarded in cooking — only the part the recipe keeps counted · not counted: 1 teaspoon the steps drain off or discard',
  ),
  (
    '0691-salt-baked-potatoes-with-roasted-garlic-and-rosemary-butter.yaml',
    0,
    DiscardedMedium.saltBath,
    0.7516603,
    'discarded in cooking — only "plus ⅛ teaspoon salt" counted · not counted: 2½ cups the steps leave out of the food',
  ),
  (
    '1073-broccoli-salad-with-creamy-avocado-dressing.yaml',
    1,
    DiscardedMedium.cookingWater,
    4.5099618,
    'discarded in cooking — only the part the recipe keeps counted · not counted: ½ teaspoon the steps drain off or discard',
  ),
  (
    '1203-pistachio-gelato.yaml',
    5,
    DiscardedMedium.saltBath,
    1.5033206,
    'discarded in cooking — only "plus ¼ teaspoon table salt" counted · not counted: ⅓ cup the steps leave out of the food',
  ),
];

/// The label's sodium per serving on the recorded fixtures (the base tree
/// reads 805.74, 850.25, 996.58, 10.0, 63.75, 474.94 on them; SNAPW2's G1
/// 1194.25, 1141.58, 1385.19, 82.84, 500.74, 1057.6 — the fixtures hold
/// older records of some other lines), and v128's basis keys, unchanged.
/// RE-PIN (Matcher v152): 0301's "¼ teaspoon hot sauce" on SR 174527,
/// (1.1875 g × 26.43 − 1.3333 g × 6.33) ÷ 4 = +5.73 mg (measured; was
/// 1141.58).
const _sodium = [1194.18, 1147.31, 1385.02, 82.83, 500.74, 1057.6];

Future<(SaltDatabase, Recipe)> _computed(String file) async {
  // v149 (lane F4): carbonara's bacon is rule B1's, whose cooked part 168322
  // only a cached search answer holds — the deli ham computed first caches
  // it (as nutrition_v59_test).
  if (file == '0362-foolproof-spaghetti-carbonara.yaml') {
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
    return (db, loadCorpusRecipe(file));
  }
  final (db, _, r) = await d.computed(file);
  return (db, r);
}

Map<Object?, Object?> _matchAt(Map<String, Object?> body, int position) =>
    ((body['items']! as List)[position] as Map)['match']! as Map;

String _g(double? x) => x?.toStringAsFixed(4) ?? '-';

void main() {
  test('matcherVersion 112', () {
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
  group(
    'v130 (M112: a divided salt counts its written share)',
    skip: skipIfNoCorpus,
    () {
      six();
      negatives();
      decided();
      wholePanel();
      act();
      person();
    },
  );
}

/// R6 (a): each of the six by its real slug — the row (173468 at today's
/// stored grams, `discarded`, `auto`, no hold), its basis, the recipe
/// complete; and the medium, unmoved (R3).
void six() {
  for (final (file, position, medium, grams, basis) in _six) {
    test("(a) $file|$position counts the dish's share, unheld", () async {
      final (db, r) = await _computed(file);
      final line = nutritionLines(r)[position];
      final row = d.rowOf(db, r, position);
      expect(
        discardedMediumOf(r, line, normalizeItem(lineItemOf(line))),
        medium,
      );
      expect(
        (row.fdcId, row.gramSource, row.status, row.hold),
        (173468, 'discarded', 'auto', null),
      );
      expect(row.grams, closeTo(grams, 1e-9));
      expect(gramBasisFor(db, line, row, recipe: r), basis);
      final n = db.nutritionFor(r.id)!;
      expect((n.status, n.matchedCount), ('complete', n.totalCount));
    });
  }
}

/// R6 (b): what the rule refuses, each row as on e570ccb — no written eaten
/// part (carbonara's pasta water — since v141, 2026-12-11, counted at its
/// kept share instead —, cauliflower's salt bath, ricotta's cheese
/// milk: held, no grams), a non-salt head (shrimp-salad's juice: held at its
/// plus part), a brine's plus part (counted, no clause: a policy medium) and
/// v121's clause on an amount-less line (byte for byte).
void negatives() {
  for (final (file, position, want) in [
    // RE-PIN (v141 lane B, 2026-12-11, the owner's ruling 2 "count the
    // share"): carbonara's pot salt is still no DIVIDED line (this rule's
    // refusal stands: no written eaten part), but "Pour 1 cup cooking water
    // into liquid measuring cup and discard remainder" now keeps 1 cup of
    // its 2-quart pot, so the line counts that share, unheld
    // (`lineKeptShareOf`): was '173468 ¦ - ¦ - ¦ discarded_medium ¦ null'.
    (
      '0362-foolproof-spaghetti-carbonara.yaml',
      7,
      '173468 ¦ 0.7517 ¦ density ¦ - ¦ 1 teaspoon ≈ 5 mL · ${keptShareFlag('1 teaspoon', '1 cup', '2 quarts')}',
    ),
    (
      '0656-grilled-cauliflower.yaml',
      1,
      '173468 ¦ - ¦ - ¦ discarded_medium ¦ null',
    ),
    (
      '0380-homemade-ricotta-cheese.yaml',
      3,
      '173468 ¦ - ¦ - ¦ discarded_medium ¦ null',
    ),
    (
      '0286-shrimp-salad.yaml',
      1,
      '167747 ¦ 15.2304 ¦ discarded ¦ discarded_medium ¦ discarded in cooking — only "plus 1 tablespoon juice from 2 to 3 lemons" counted',
    ),
    (
      '0246-indoor-pulled-pork-with-sweet-and-tangy-barbecue-sauce.yaml',
      0,
      '173468 ¦ 12.0266 ¦ discarded ¦ - ¦ discarded in cooking — only "plus 2 teaspoons table salt" counted',
    ),
    (
      '0028-hearty-minestrone.yaml',
      0,
      '173468 ¦ 3.0066 ¦ density ¦ - ¦ from step 2: ½ teaspoon (no amount on the line) · not counted: 1½ tablespoons the steps drain off or discard',
    ),
  ]) {
    test('(b) $file|$position stays as today', () async {
      final (db, r) = await _computed(file);
      final row = d.rowOf(db, r, position);
      final line = nutritionLines(r)[position];
      expect(
        [
          row.fdcId,
          _g(row.grams),
          row.gramSource ?? '-',
          row.hold ?? '-',
          gramBasisFor(db, line, row, recipe: r),
        ].join(' ¦ '),
        want,
      );
    });
  }
  test('(b) shrimp-salad stays partial', () async {
    final (db, r) = await _computed('0286-shrimp-salad.yaml');
    expect(db.nutritionFor(r.id)!.status, 'partial');
  });
}

/// R6 (c): THE DECIDED ARM — the rule precedes `engineOutcome`'s decided
/// return, so a decision carried by the compute writes the row unheld at
/// the kept grams; and a "use this food everywhere" on another recipe's
/// 'table salt' now REACHES classic-macaroni-and-cheese|2 (R3: `discarded`,
/// unheld — `decisionReach`'s v104 U7 carve-out) and writes it so.
void decided() {
  for (final (file, position, _, grams, _) in _six) {
    test('(c) engineOutcome(decided: true) on $file|$position', () async {
      final (db, r) = await _computed(file);
      final line = nutritionLines(r)[position];
      final food = knownFood(db, 173468, line: line)!;
      final out = engineOutcome(
        r,
        line,
        food,
        lineGrams(db, line, food, recipe: r),
        decided: true,
      );
      expect((out.source, out.hold), ('discarded', null));
      expect(out.grams, closeTo(grams, 1e-9));
    });
  }
  test('(c) a pick of 746775 applied to all from '
      'garlic-and-olive-oil-mashed-potatoes|2 reaches classic|2, then its '
      'compute keeps it', () async {
    final db = wp.tempDb();
    final garlic = loadCorpusRecipe(
      '0000-garlic-and-olive-oil-mashed-potatoes.yaml',
    );
    final mac = loadCorpusRecipe('0300-classic-macaroni-and-cheese.yaml');
    for (final r in [garlic, mac]) {
      wp.saveRecipe(db, r);
      await matchAndCompute(db, _fx, r);
    }
    final applied = await applyMatchOverride(db, _fx, garlic, 2, {
      'raw': nutritionLines(garlic)[2].raw,
      'fdc_id': 746775,
      'apply_to_all': true,
    });
    // The base: (0, 0, 0) — the held row is out of the reach. Completed 0:
    // classic is complete before the apply on the tip.
    expect((applied!.recipes, applied.lines, applied.completed), (1, 1, 0));
    final line = nutritionLines(mac)[2];
    final food = knownFood(db, 746775, line: line)!;
    final kept = engineOutcome(
      mac,
      line,
      food,
      lineGrams(db, line, food, recipe: mac),
      decided: true,
    ).grams!;
    // pp_base S2's 6.1000: the remaining teaspoon on 746775.
    expect(kept, closeTo(6.1, 1e-4));
    var row = d.rowOf(db, mac, 2);
    expect((row.fdcId, row.gramSource, row.hold), (746775, 'discarded', null));
    expect(row.grams, closeTo(kept, 1e-9));
    await matchAndCompute(db, _fx, mac);
    row = d.rowOf(db, mac, 2);
    expect((row.fdcId, row.gramSource, row.hold), (746775, 'discarded', null));
    expect(row.grams, closeTo(kept, 1e-9));
    expect(db.nutritionFor(mac.id)!.status, 'complete');
  });
}

/// R6 (d), THE WHOLE PANEL on the six (L3): every totals key but energy ==
/// the sum over the rows `recomputeTotals` counts of grams × the record's
/// first present number (`nutrientSiblings` applied; the `panelFills` entry
/// applied AS DATA — the table's entry, never `withPanelFill`; a negative
/// read as 0), within 1e-9, and the key sets equal. Energy and
/// `calories_per_serving` EQUAL the base tree's on these fixtures (e570ccb,
/// measured):
/// 173468 publishes 208 = 0.0, so the counted salt adds `0.0 × g / 100`,
/// and `x + 0.0 == x` for every finite x — exact by construction.
void wholePanel() {
  const kcal = [995.8, 953.77, 962.71, 344.12, 327.25, 3824.81];
  for (final (i, (file, _, _, _, _)) in _six.indexed) {
    test('(d) $file: the whole panel', () async {
      final (db, r) = await _computed(file);
      final model = _model(db, r.id);
      final totals = _totals(db, r.id)..remove('energy');
      expect(totals.keys.toSet(), model.keys.toSet());
      for (final MapEntry(:key, :value) in model.entries) {
        expect(totals[key] as num, closeTo(value, 1e-9), reason: key);
      }
      expect(db.nutritionFor(r.id)!.caloriesPerServing, kcal[i]);
    });
  }
}

Map<String, dynamic> _totals(SaltDatabase db, String recipeId) =>
    jsonDecode(db.nutritionFor(recipeId)!.totalsJson!) as Map<String, dynamic>;

double? _first(Map<String, double> per100, List<String> numbers) {
  for (final n in numbers) {
    if (per100[n] case final v?) return v;
  }
  return null;
}

/// The model's per-100 g value of [def] on [record] (v125's model): its
/// own first present number, a negative read as 0; else the TABLE's entry,
/// saturated / trans scaled by own fat ÷ the entry's fat.
double? _per100(FdcFood record, NutrientDef def) {
  final own = _first(record.nutrientsPer100g, def.fdcNumbers);
  if (own != null) return own < 0 ? 0 : own;
  final fill = panelFills[record.fdcId];
  if (fill == null) return null;
  final value = _first(fill.numbers, def.fdcNumbers);
  if (value == null) return null;
  final ownFat = _first(record.nutrientsPer100g, const ['204', '298']);
  final fillFat = fill.fat;
  if ((def.key == 'saturated' || def.key == 'trans') &&
      ownFat != null &&
      fillFat != null &&
      fillFat > 0) {
    return value * ownFat / fillFat;
  }
  return value;
}

/// v125's whole-panel model (nutrition_v125_test.dart `_model`): the rows
/// `recomputeTotals` counts, in its order; none of the six routes a row.
Map<String, double> _model(SaltDatabase db, String recipeId) {
  final recipe = nutritionRecipeOf(db, recipeId)!.recipe;
  final lines = nutritionLines(recipe);
  final sums = <String, double>{};
  void add(FdcFood record, double grams) {
    for (final def in nutrientDefs.skip(1)) {
      final v = _per100(record, def);
      if (v != null) sums[def.key] = (sums[def.key] ?? 0) + v * grams / 100;
    }
  }

  FdcFood read(int id, IngredientLine line) {
    final own = knownFood(db, id, line: line)!;
    final sibling = nutrientSiblings[id];
    return sibling == null ? own : knownFood(db, sibling)!;
  }

  for (final row in db.ingredientMatchesFor(recipeId)) {
    if (row.position >= lines.length) continue;
    if (row.status == 'skipped' || recipeChoiceHolds.contains(row.hold)) {
      continue;
    }
    expect(row.childRecipeId, isNull);
    final grams = row.grams;
    if (row.fdcId == null || grams == null || grams <= 0) continue;
    if (row.status == 'auto' &&
        (belowConfidenceGate(row.confidence) || row.hold != null)) {
      continue;
    }
    if (noRecordHolds.contains(row.hold)) continue;
    final line = lines[row.position];
    if (row.parts != null && row.gramSource != GramSource.override.name) {
      for (final part in partsOf(row.parts)) {
        add(read(part.fdcId, line), part.grams);
      }
      continue;
    }
    add(read(row.fdcId!, line), grams);
  }
  return sums;
}

/// R6 (e), THE ACT: the matches GET of classic-macaroni-and-cheese|2 — no
/// hold, R2's basis, no note, every portion's fill null (`heldMediumLine`
/// still true: its line amount is the pot's, R3) and no v127 `fat_kept`
/// key; and the nutrition GET of the six — sodium per serving and v128's
/// basis keys, unchanged (pistachio-gelato per batch).
void act() {
  test('(e) the matches GET of classic-macaroni-and-cheese|2', () async {
    final (db, r) = await _computed('0300-classic-macaroni-and-cheese.yaml');
    final item = ((await matchesBody(db, _fx, r))['items']! as List)[2] as Map;
    final m = item['match']! as Map;
    expect(
      (m['hold'], m['hold_note'], m['gram_basis']),
      (null, null, _six[0].$5),
    );
    expect(m.containsKey('fat_kept'), isFalse);
    final portions = (item['portions']! as List).cast<Map<Object?, Object?>>();
    expect(portions, isNotEmpty);
    expect([for (final p in portions) p['fill']], everyElement(isNull));
    expect(heldMediumLine(r, nutritionLines(r)[2]), isTrue);
  });
  for (final (i, (file, _, _, _, _)) in _six.indexed) {
    test('(e) the nutrition GET of $file', () async {
      final (db, r) = await _computed(file);
      final body = nutritionBody(db, r, forAdmin: false);
      final sodium =
          ((body['per_serving']! as Map)['sodium']! as Map)['amount'];
      expect(sodium, _sodium[i]);
      expect(
        (body['basis_kind'], body['basis_unit'], body['yield_words']),
        i == 5
            ? ('per_batch', 'batch', 'about 1 quart')
            : ('per_serving', null, null),
      );
    });
  }
}

/// The sibling-nutrients note of 748608 ([nutrientSiblings]: 171413).
const _oil = ' · nutrients of "Oil, olive, salad or cooking"';

/// The kept grams of each of the six on 746775 "Salt, table, iodized".
const _on746775 = [6.1, 3.05, 6.1, 0.7625, 4.575, 1.525];

/// A person's decisions in order: the PUT's body, then the stored row after
/// it — (status, record, gram source).
const _paths = <List<(Map<String, Object>, String, int, String)>>[
  [
    ({'fdc_id': 173468}, 'overridden', 173468, 'discarded'),
  ],
  [
    ({'skipped': true}, 'skipped', 173468, 'discarded'),
  ],
  [
    ({'skipped': true}, 'skipped', 173468, 'discarded'),
    ({'skipped': false}, 'auto', 173468, 'discarded'),
  ],
  [
    ({'confirmed': true}, 'confirmed', 173468, 'discarded'),
    ({'skipped': true}, 'skipped', 173468, 'discarded'),
    ({'skipped': false}, 'auto', 173468, 'discarded'),
  ],
  [
    ({'grams': 5}, 'overridden', 173468, 'override'),
    ({'skipped': true}, 'skipped', 173468, 'override'),
    ({'skipped': false}, 'overridden', 173468, 'override'),
  ],
  [
    ({'grams': 5}, 'overridden', 173468, 'override'),
    ({'confirmed': true}, 'confirmed', 173468, 'override'),
  ],
  [
    ({'grams': 5}, 'overridden', 173468, 'override'),
    ({'fdc_id': 173468}, 'overridden', 173468, 'discarded'),
  ],
  [
    ({'fdc_id': 173430}, 'overridden', 173430, 'discarded'),
    ({'fdc_id': 173468}, 'overridden', 173468, 'discarded'),
  ],
  [
    ({'fdc_id': 746775}, 'overridden', 746775, 'discarded'),
    ({'skipped': true}, 'skipped', 746775, 'discarded'),
    ({'skipped': false}, 'auto', 746775, 'discarded'),
  ],
  [
    ({'fdc_id': 748608}, 'overridden', 748608, 'discarded'),
    ({'skipped': true}, 'skipped', 748608, 'discarded'),
    ({'skipped': false}, 'auto', 748608, 'discarded'),
  ],
  [
    ({'fdc_id': 748608}, 'overridden', 748608, 'discarded'),
    ({'confirmed': true}, 'confirmed', 748608, 'discarded'),
  ],
  [
    ({'fdc_id': 748608}, 'overridden', 748608, 'discarded'),
    ({'grams': 5}, 'overridden', 748608, 'override'),
  ],
];

/// R6 (f) and (g), THE PERSON PATH through the real PUT: a Confirm of
/// classic-macaroni-and-cheese|2 (no hold resolves, so no "eaten part
/// counted after your confirm" note), and a skip then an un-skip of
/// stovetop-macaroni-and-cheese|5 — the engine's row again (S0).
///
/// PINNED AT THE OWNER GATE (hand-edit verifier round 1): in (g) the SKIPPED
/// row between the two PUTs keeps its kept grams and the clause in its
/// basis; and (h) a person's pick of 748608 "Oil, olive, extra virgin" on
/// classic-macaroni-and-cheese|2 — a real record of the fixtures whose
/// nutrients are a sibling's ([nutrientSiblings]: 171413), so the basis
/// carries the "nutrients of" note — reads the clause BEFORE that note.
///
/// PINNED AT THE OWNER GATE (hand-edit verifier round 2), THE CLASS CLOSED BY
/// PATH: (i) on EACH of the six rows, twelve sequences of a person's
/// decisions through the real PUT ([_paths], 26 steps a row) — after every
/// step, and again after a recompute at the path's end, the stored row is
/// the one the table names, unheld, with no hold note, no portion of its
/// record is filled from the line amount, and its basis is ONE string: the
/// row's approved basis while the grams are the engine's (`discarded`),
/// "entered by hand" while they are typed (`override`), the "nutrients of"
/// note LAST whenever the record is 748608. (j) the three decisions on two
/// rows the rule refuses — a non-salt head held at its plus part
/// (shrimp-salad|1) and a brine's plus part (pulled-pork|0) — gain no
/// clause. (k) a pick of 746775, and one of 748608, applied to all from
/// another recipe's line of the same key ('table salt':
/// garlic-and-olive-oil-mashed-potatoes|2; 'salt': tuscan-style-beef-stew|1)
/// lands on each of the six: `auto` on the picked record at its kept grams,
/// unheld, the basis with the clause — and a recompute keeps it.
void person() {
  test('(f) a Confirm of classic-macaroni-and-cheese|2', () async {
    final (db, r) = await _computed('0300-classic-macaroni-and-cheese.yaml');
    await applyMatchOverride(db, _fx, r, 2, {
      'raw': nutritionLines(r)[2].raw,
      'confirmed': true,
    });
    final row = d.rowOf(db, r, 2);
    expect(
      (row.status, row.gramSource, row.hold),
      ('confirmed', 'discarded', null),
    );
    expect(row.grams, closeTo(6.0132824, 1e-9));
    final m = _matchAt(await matchesBody(db, _fx, r), 2);
    expect((m['hold_note'], m['gram_basis']), (null, _six[0].$5));
  });
  test(
    '(g) a skip then an un-skip of stovetop-macaroni-and-cheese|5',
    () async {
      final (db, r) = await _computed('0301-stovetop-macaroni-and-cheese.yaml');
      final raw = nutritionLines(r)[5].raw;
      await applyMatchOverride(db, _fx, r, 5, {'raw': raw, 'skipped': true});
      var row = d.rowOf(db, r, 5);
      expect(
        (row.status, row.fdcId, row.gramSource, row.hold),
        ('skipped', 173468, 'discarded', null),
      );
      expect(row.grams, closeTo(3.0066412, 1e-9));
      expect(
        _matchAt(await matchesBody(db, _fx, r), 5)['gram_basis'],
        _six[1].$5,
      );
      await applyMatchOverride(db, _fx, r, 5, {'raw': raw, 'skipped': false});
      row = d.rowOf(db, r, 5);
      expect(
        (row.status, row.fdcId, row.gramSource, row.hold),
        ('auto', 173468, 'discarded', null),
      );
      expect(row.grams, closeTo(3.0066412, 1e-9));
      final m = _matchAt(await matchesBody(db, _fx, r), 5);
      expect(m['gram_basis'], _six[1].$5);
    },
  );
  test('(h) a pick of 748608 on classic-macaroni-and-cheese|2', () async {
    final (db, r) = await _computed('0300-classic-macaroni-and-cheese.yaml');
    await applyMatchOverride(db, _fx, r, 2, {
      'raw': nutritionLines(r)[2].raw,
      'fdc_id': 748608,
    });
    final row = d.rowOf(db, r, 2);
    expect(
      (row.status, row.fdcId, row.gramSource, row.hold),
      ('overridden', 748608, 'discarded', null),
    );
    expect(row.grams, closeTo(6.0132824, 1e-9));
    final m = _matchAt(await matchesBody(db, _fx, r), 2);
    expect(
      (m['hold_note'], m['gram_basis']),
      (null, '${_six[0].$5} · nutrients of "Oil, olive, salad or cooking"'),
    );
  });
  for (final (i, (file, position, _, grams, basis)) in _six.indexed) {
    test('(i) every decision on $file|$position', () async {
      for (final path in _paths) {
        final (db, r) = await _computed(file);
        final raw = nutritionLines(r)[position].raw;
        Future<void> reads(
          (Map<String, Object>, String, int, String) step,
          String at,
        ) async {
          final (_, status, fdcId, source) = step;
          final row = d.rowOf(db, r, position);
          expect(
            (row.status, row.fdcId, row.gramSource, row.hold),
            (status, fdcId, source, null),
            reason: at,
          );
          expect(
            row.grams,
            closeTo(
              source == 'override'
                  ? 5
                  : fdcId == 746775
                  ? _on746775[i]
                  : grams,
              1e-9,
            ),
            reason: at,
          );
          final item =
              ((await matchesBody(db, _fx, r))['items']! as List)[position]
                  as Map;
          final m = item['match']! as Map;
          expect(
            (m['hold'], m['hold_note'], m['gram_basis']),
            (
              null,
              null,
              '${source == 'override' ? 'entered by hand' : basis}'
                  '${fdcId == 748608 ? _oil : ''}',
            ),
            reason: at,
          );
          // The line amount is never the dish's share: no portion is filled.
          final portions = item['portions']! as List;
          expect(portions, isNotEmpty, reason: at);
          expect(
            [for (final p in portions) (p as Map)['fill']].nonNulls,
            isEmpty,
            reason: at,
          );
        }

        for (final step in path) {
          await applyMatchOverride(db, _fx, r, position, {
            'raw': raw,
            ...step.$1,
          });
          await reads(step, '${step.$1} of $path');
        }
        // A recompute after the path moves nothing.
        await matchAndCompute(db, _fx, r);
        await reads(path.last, 'the recompute after $path');
      }
    });
  }
  test('(j) a decision on shrimp-salad|1 or pulled-pork|0 gains no '
      'clause', () async {
    for (final (file, position, fdcId, basis, held) in [
      (
        '0286-shrimp-salad.yaml',
        1,
        167747,
        'discarded in cooking — only "plus 1 tablespoon juice from 2 to 3 lemons" counted',
        true,
      ),
      (
        '0246-indoor-pulled-pork-with-sweet-and-tangy-barbecue-sauce.yaml',
        0,
        173468,
        'discarded in cooking — only "plus 2 teaspoons table salt" counted',
        false,
      ),
    ]) {
      for (final (body, status, verb) in [
        ({'confirmed': true}, 'confirmed', 'confirm'),
        ({'fdc_id': fdcId}, 'overridden', 'pick'),
        ({'skipped': true}, 'skipped', null),
      ]) {
        final (db, r) = await _computed(file);
        await applyMatchOverride(db, _fx, r, position, {
          'raw': nutritionLines(r)[position].raw,
          ...body,
        });
        final row = d.rowOf(db, r, position);
        expect(
          (row.status, row.fdcId, row.gramSource, row.hold),
          (status, fdcId, 'discarded', null),
          reason: '$body on $file',
        );
        final m = _matchAt(await matchesBody(db, _fx, r), position);
        expect(
          (m['hold_note'], m['gram_basis']),
          (
            held && verb != null ? 'eaten part counted after your $verb' : null,
            basis,
          ),
          reason: '$body on $file',
        );
      }
    }
  });
  for (final (fdcId, note) in [(746775, ''), (748608, _oil)]) {
    test('(k) a pick of $fdcId applied to all from another recipe lands on '
        'each of the six', () async {
      final db = wp.tempDb();
      // The two keys' sources: 'table salt' (five of the six) and 'salt'
      // (the potatoes').
      final garlic = loadCorpusRecipe(
        '0000-garlic-and-olive-oil-mashed-potatoes.yaml',
      );
      final stew = loadCorpusRecipe('0007-tuscan-style-beef-stew.yaml');
      final six = [for (final row in _six) loadCorpusRecipe(row.$1)];
      for (final r in [garlic, stew, ...six]) {
        wp.saveRecipe(db, r);
        await matchAndCompute(db, _fx, r);
      }
      final landed = [
        for (final (source, position) in [(garlic, 2), (stew, 1)])
          (await applyMatchOverride(db, _fx, source, position, {
            'raw': nutritionLines(source)[position].raw,
            'fdc_id': fdcId,
            'apply_to_all': true,
          }))!.lines,
      ];
      expect(landed, [5, 1]);
      for (final (i, (file, position, _, grams, basis)) in _six.indexed) {
        Future<void> reads(String at) async {
          final row = d.rowOf(db, six[i], position);
          expect(
            (row.status, row.fdcId, row.gramSource, row.hold),
            ('auto', fdcId, 'discarded', null),
            reason: at,
          );
          expect(
            row.grams,
            closeTo(fdcId == 746775 ? _on746775[i] : grams, 1e-9),
            reason: at,
          );
          final m = _matchAt(await matchesBody(db, _fx, six[i]), position);
          expect(
            (m['hold'], m['hold_note'], m['gram_basis']),
            (null, null, '$basis$note'),
            reason: at,
          );
        }

        await reads('$file as applied');
        await matchAndCompute(db, _fx, six[i]);
        await reads('$file recomputed');
      }
    });
  }
}
