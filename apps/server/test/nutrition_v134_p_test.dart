// Matcher v134 (Run 095, the fix program's step 2) — GROUP P: a person's act
// on rows they did not touch (U21, U22, U23, U26, U28). Every pin is a REAL
// corpus row through the REAL PUT ([applyMatchOverride]), the card's offer
// through [matchesBody] and the compute through [matchAndCompute], on the
// recorded fixtures (FixtureProvider: 170931 "Spices, pepper, black",
// 173468 "Salt, table", 746775 "Salt, table, iodized" — a 6.1 g teaspoon —,
// 171447 / 171052 chicken "meat and skin" / "meat only", 175206 / 2644288
// chickpeas). Nothing is synthesized. Each test that pins a rule FAILS on
// 2aa180c's lib (the fixer's proof: the item's candidate patch reversed);
// each NEIGHBOUR pin passes on both.
//
// THE RULES (engine.dart / nutrition_handlers.dart, "Run 095 U<n>"):
//   U21 — a seasoning line's step print is its SALT's: `stepAmountGrams`
//     weighs only a salt record ("Salt, …"); a two-food seasoning key
//     (`saltKeyTakes`) takes only a salt record as its decision — a pick or
//     a Confirm of another food there stores no decision and reaches nothing.
//   U22 — a coat line a person decided (skipped, picked, typed) is still the
//     coat for whether M52's plan has a budget and for the mixture parts held
//     with it (`heldCoats`).
//   U23 — STATED, not changed: a pick of a move's TARGET on a line the move
//     does not cover is the key's decision; every line takes it.
//   U26 — `_leftOnItsRecord` leaves out a row the decision's skin / shell /
//     can move already puts on its own record at confidence 1: the offer is
//     the rows the apply changes.
//   U28 — typed grams on a skipped row make it `overridden` (they count).
import 'dart:convert';

import 'package:salt_server/src/db/salt_database.dart';
import 'package:salt_server/src/handlers/nutrition_handlers.dart';
import 'package:salt_server/src/nutrition/engine.dart';
import 'package:salt_shared/salt_shared.dart';
import 'package:test/test.dart';

import 'nutrition_writepath_test.dart' as wp;
import 'support/corpus.dart';
import 'support/fdc_fixtures.dart';

const _meatballs = '0000-italian-style-turkey-meatballs.yaml';
const _alcatra = '0007-alcatra-portuguese-style-beef-stew.yaml';
const _piperade = '0726-eggs-piperade.yaml';
const _greens = '0685-quick-cooked-tough-greens.yaml';
const _pork = '0235-maple-glazed-pork-tenderloin.yaml';
const _meuniere = '0466-fish-meuniere-with-browned-butter-and-lemon.yaml';
const _easierFried = '0149-easier-fried-chicken.yaml';
const _cutlets = '0114-breaded-chicken-cutlets.yaml';
const _mac = '0300-classic-macaroni-and-cheese.yaml';

/// Every recipe holding a `whole chicken` row the recorded fixtures compute
/// whole: 23 of the deployed library's 26 (0004, 0100 and 0146 ask searches
/// no fixture records). Covered (on 171052, the skin discarded): 0002|1,
/// 0127|0, 0637|0; the other 20 uncovered (on 171447, skin kept).
const _chickens = [
  '0002-classic-chicken-noodle-soup',
  '0074-roast-chicken-with-warm-bread-salad',
  '0075-chicken-under-a-brick-with-herb-roasted-potatoes',
  '0127-coq-au-riesling',
  '0134-perfect-roast-chicken',
  '0134-weeknight-roast-chicken',
  '0136-crisp-skinned-roast-chicken',
  '0137-classic-roast-lemon-chicken',
  '0137-one-hour-broiled-chicken-and-pan-sauce',
  '0138-glazed-roast-chicken',
  '0139-peruvian-roast-chicken-with-garlic-and-lime',
  '0143-best-roast-chicken-with-root-vegetables',
  '0144-crisp-roast-butterflied-chicken-with-rosemary-and-garlic',
  '0145-high-roast-butterflied-chicken-with-potatoes',
  '0423-italian-style-grilled-chicken',
  '0453-french-chicken-in-a-pot',
  '0637-grilled-lemon-chicken-with-rosemary',
  '0639-grill-roasted-whole-chicken',
  '0640-grill-roasted-beer-can-chicken',
  '1076-broiled-chicken-with-gravy',
  '1122-roast-chicken-with-quinoa-swiss-chard-and-lime',
  '1142-grilled-chicken-with-adobo-and-sazon',
  '1177-multicooker-chicken-in-a-pot-with-lemon-herb-sauce',
];

/// The `chickpea` rows the fixtures compute: 0340|10 "(do not drain)" and
/// 1096|11 "undrained" on 175206 (solids and liquids), four rinsed on
/// 2644288; every one at confidence 0.89.
const _chickpeas = [
  '0340-pasta-e-ceci-pasta-with-chickpeas.yaml',
  '1096-chana-masala.yaml',
  '0026-harira-moroccan-lentil-and-chickpea-soup.yaml',
  '0330-meatless-meat-sauce-with-chickpeas-and-mushrooms.yaml',
  '0572-ultracreamy-hummus.yaml',
  '1075-espinacas-con-garbanzos-andalusian-spinach-and-chickpeas.yaml',
];

void main() {
  group("v134 group P (a person's act)", skip: skipIfNoCorpus, () {
    late FixtureProvider fx;
    setUpAll(() => fx = FixtureProvider(pending: pendingSearches));

    /// A fresh database holding [files], each stored and computed (its
    /// sections first, the bulk order).
    Future<SaltDatabase> library(List<String> files) async {
      final db = wp.tempDb();
      for (final file in files) {
        final host = loadCorpusRecipe(file);
        wp.saveRecipe(db, host);
        final stored = db.recipeByIdOrSlug(host.id)!.recipe;
        for (final key in sectionChildKeysOf(db, stored, ResolverMemo(db))) {
          expect(
            await matchAndCompute(db, fx, nutritionRecipeOf(db, key)!.recipe),
            isNull,
          );
        }
        expect(await matchAndCompute(db, fx, stored), isNull, reason: file);
      }
      return db;
    }

    Recipe rec(SaltDatabase db, String file) =>
        db.recipeByIdOrSlug(loadCorpusRecipe(file).id)!.recipe;

    IngredientMatchRow row(SaltDatabase db, Recipe r, int position) => db
        .ingredientMatchesFor(r.id)
        .singleWhere((m) => m.position == position);

    /// The row as (status, record, grams 2 dp, source, hold).
    (String, int?, String?, String?, String?) at(
      SaltDatabase db,
      Recipe r,
      int position,
    ) {
      final m = row(db, r, position);
      return (
        m.status,
        m.fdcId,
        m.grams?.toStringAsFixed(2),
        m.gramSource,
        m.hold,
      );
    }

    /// The label as (status, matched/total, kcal, sodium) a serving.
    (String, String, double?, num?) label(SaltDatabase db, Recipe r) {
      final n = db.nutritionFor(r.id)!;
      final sodium =
          (jsonDecode(n.nutrientsJson) as Map)['sodium'] as Map? ?? const {};
      return (
        n.status,
        '${n.matchedCount}/${n.totalCount}',
        n.caloriesPerServing,
        sodium['amount'] as num?,
      );
    }

    /// The matches GET's apply-to-all offer on line [position].
    Future<(Object?, Object?)> offer(
      SaltDatabase db,
      Recipe r,
      int position,
    ) async {
      final body = await matchesBody(db, fx, r);
      final item = (body['items']! as List)[position] as Map;
      return (item['others'], item['others_lines']);
    }

    Future<AppliedToOthers?> put(
      SaltDatabase db,
      Recipe r,
      int position,
      Map<String, Object> body,
    ) => applyMatchOverride(db, fx, r, position, {
      'raw': nutritionLines(r)[position].raw,
      ...body,
    });

    int lineOf(Recipe r, String raw) =>
        nutritionLines(r).indexWhere((l) => l.raw == raw);

    /// Every row of [r] as text, the [positions] left out.
    List<String> rest(SaltDatabase db, Recipe r, Set<int> positions) => [
      for (final m in db.ingredientMatchesFor(r.id))
        if (!positions.contains(m.position))
          [
            m.position,
            m.status,
            m.fdcId,
            m.grams,
            m.gramSource,
            m.hold,
            m.confidence,
          ].join(' '),
    ];

    // ---- U21 -------------------------------------------------------------
    // italian-style-turkey-meatballs|6 "Salt and pepper": the engine weighs
    // the step's "1 teaspoon salt" on 173468 (6.0132824 g `density`, v133
    // pin 1). Until v134 a pick of 170931 black pepper stored that SALT print
    // on the pepper (6.01 g, the recipe complete) and became the key's
    // decision: an apply (or the next compute) put the pepper, at the salt's
    // print, on every "salt and pepper" line — alcatra and eggs-piperade lost
    // their salt. Now the pick stores no grams (`partial`, as before v133),
    // no decision, offers 0 and applies to nothing; its Confirm is 0 g
    // `unmeasured`.
    test('U21: meatballs|6 pick 170931 stores no grams and no decision, '
        'offers 0/0, applies to nothing; Confirm 0 g; a compute keeps all '
        '(alcatra|1, eggs-piperade|3 keep their salt)', () async {
      final db = await library([_meatballs, _alcatra, _piperade]);
      final m = rec(db, _meatballs);
      final a = rec(db, _alcatra);
      final e = rec(db, _piperade);
      final ap = lineOf(a, 'Salt and pepper');
      final ep = lineOf(e, 'Salt and pepper');
      expect((nutritionLines(m)[6].raw, ap, ep), ('Salt and pepper', 1, 3));
      const alcatraSalt = ('auto', 173468, '6.01', 'density', null);
      const piperadeSalt = ('auto', 173468, '12.03', 'density', null);
      expect((at(db, a, ap), at(db, e, ep)), (alcatraSalt, piperadeSalt));
      final applied = (await put(db, m, 6, {
        'fdc_id': 170931,
        'apply_to_all': true,
      }))!;
      expect(at(db, m, 6), ('overridden', 170931, null, null, null));
      expect(label(db, m), ('partial', '17/18', 517.28, 826.16));
      expect(db.decisionFor('salt and pepper'), isNull);
      expect(await offer(db, m, 6), (0, 0));
      expect((applied.recipes, applied.lines), (0, 0));
      expect(await put(db, m, 6, {'confirmed': true}), isNull);
      expect(at(db, m, 6), ('confirmed', 170931, '0.00', 'unmeasured', null));
      expect(label(db, m), ('complete', '18/18', 517.28, 826.16));
      expect(db.decisionFor('salt and pepper'), isNull);
      for (final r in [m, a, e]) {
        expect(await matchAndCompute(db, fx, r), isNull);
      }
      expect(at(db, m, 6), ('confirmed', 170931, '0.00', 'unmeasured', null));
      expect((at(db, a, ap), at(db, e, ep)), (alcatraSalt, piperadeSalt));
      expect(label(db, a), ('complete', '10/10', 482.95, 1250.69));
      expect(label(db, e), ('complete', '14/14', 432.56, 1419.01));
    });

    // NEIGHBOURS the rule must not touch: a SALT record picked on the same
    // key is its decision and spreads (eggs-piperade|3 "Salt and pepper",
    // step 1 tablespoon … 746775 × 2 teaspoons = 12.2 g `portion`; the
    // apply's two other lines 6.1 g each, v133 pin 7's figure); a pepper
    // picked on a ONE-food salt key (quick-cooked-tough-greens|0 "Table
    // salt", its 0 g seasoning rule row) is still that key's decision.
    test(
      'U21 neighbours: a salt pick on "salt and pepper" decides and '
      'spreads; a pepper pick on the one-food "table salt" decides',
      () async {
        final db = await library([_meatballs, _alcatra, _piperade, _greens]);
        final m = rec(db, _meatballs);
        final a = rec(db, _alcatra);
        final e = rec(db, _piperade);
        final g = rec(db, _greens);
        final applied = (await put(db, e, 3, {
          'fdc_id': 746775,
          'apply_to_all': true,
        }))!;
        expect((applied.recipes, applied.lines), (2, 2));
        expect(db.decisionFor('salt and pepper')?.fdcId, 746775);
        expect(at(db, e, 3), ('overridden', 746775, '12.20', 'portion', null));
        expect(at(db, m, 6), ('auto', 746775, '6.10', 'portion', null));
        expect(at(db, a, 1), ('auto', 746775, '6.10', 'portion', null));
        final gp = lineOf(g, 'Table salt');
        expect(gp, 0);
        await put(db, g, gp, {'fdc_id': 170931});
        expect(db.decisionFor('table salt')!.fdcId, 170931);
        expect(at(db, g, gp), ('overridden', 170931, null, null, null));
      },
    );

    // ---- U22 -------------------------------------------------------------
    // maple-glazed-pork-tenderloin: |6 "¼ cup cornstarch" is a coat held with
    // no budget, and |7 sugar, |8 salt, |9 pepper are whisked into it (D-E1:
    // held with it, `coating`). Until v134 a skip, typed grams or a pick of
    // the coat dropped it from M52's coats, so the parts counted WHOLE again
    // (the v70 F9 revert: sodium 146.52 → 1,312.03 on the deployed library);
    // only a Confirm kept them held. Now the hold follows its coat whatever
    // the verb; a Confirm of each part is 0 g poured away.
    const parts = [(7, 746784), (8, 173468), (9, 170931)];
    (String, int?, String?, String?, String?) held(int fdc) =>
        ('auto', fdc, null, null, 'coating');
    for (final (tag, body, coat, status) in [
      (
        'skip',
        <String, Object>{'skipped': true},
        ('skipped', 169698, null, null, null),
        ('partial', '9/13', 430.7, 146.52),
      ),
      (
        'typed 10 g',
        <String, Object>{'grams': 10},
        ('overridden', 169698, '10.00', 'override', null),
        ('partial', '10/13', 437.05, 146.67),
      ),
      (
        'pick of its own record',
        <String, Object>{'fdc_id': 169698},
        ('overridden', 169698, null, null, 'coating'),
        ('partial', '9/13', 430.7, 146.52),
      ),
    ]) {
      test('U22: 0235 $tag on the coat |6 keeps |7–|9 held with it; a '
          'compute agrees', () async {
        final db = await library([_pork]);
        final r = rec(db, _pork);
        expect(nutritionLines(r)[6].raw, '¼ cup cornstarch');
        for (final p in [7, 8, 9]) {
          expect(at(db, r, p).$5, 'coating');
        }
        await put(db, r, 6, body);
        expect(at(db, r, 6), coat, reason: tag);
        for (final (p, fdc) in parts) {
          expect(at(db, r, p), held(fdc), reason: '$tag |$p');
        }
        expect(label(db, r), status, reason: tag);
        expect(await matchAndCompute(db, fx, r), isNull);
        for (final (p, fdc) in parts) {
          expect(at(db, r, p), held(fdc), reason: '$tag compute |$p');
        }
        expect(label(db, r), status, reason: '$tag compute');
      });
    }

    test('U22: 0235 skip of the coat, then a Confirm of each part: 0 g '
        'poured away, the recipe complete 12/13', () async {
      final db = await library([_pork]);
      final r = rec(db, _pork);
      await put(db, r, 6, {'skipped': true});
      for (final p in [7, 8, 9]) {
        await put(db, r, p, {'confirmed': true});
      }
      for (final (p, fdc) in [(7, 746784), (8, 173468), (9, 170931)]) {
        expect(at(db, r, p), ('confirmed', fdc, '0.00', 'discarded', null));
      }
      expect(label(db, r), ('complete', '12/13', 430.7, 146.52));
      expect(await matchAndCompute(db, fx, r), isNull);
      expect(label(db, r), ('complete', '12/13', 430.7, 146.52));
    });

    // The third status the hold asks (the owner gate; the batch's second
    // verifier's mutant — `confirmed` dropped from `heldCoats`' statuses —
    // passed every test above): a Confirm then typed grams leave the coat
    // `confirmed` with an `override` weight, a row M52 does not weigh.
    test(
      'U22: 0235 Confirm of the coat |6, then typed 10 g (`confirmed`, '
      '`override`), keeps |7–|9 held with it — as typed grams alone',
      () async {
        final db = await library([_pork]);
        final r = rec(db, _pork);
        await put(db, r, 6, {'confirmed': true});
        await put(db, r, 6, {'grams': 10});
        expect(at(db, r, 6), ('confirmed', 169698, '10.00', 'override', null));
        for (final (p, fdc) in parts) {
          expect(at(db, r, p), held(fdc), reason: '|$p');
        }
        expect(label(db, r), ('partial', '10/13', 437.05, 146.67));
        expect(await matchAndCompute(db, fx, r), isNull);
        for (final (p, fdc) in parts) {
          expect(at(db, r, p), held(fdc), reason: 'compute |$p');
        }
        expect(label(db, r), ('partial', '10/13', 437.05, 146.67));
      },
    );

    // fish-meuniere|0 "½ cup unbleached all-purpose flour" is the recipe's
    // only coat: its budget sizes the frying oil |3 at 12.7 g. Until v134 a
    // skip of the flour dropped the budget and the oil counted 28.0 g (the
    // deployed library, M1's coat-skip sweep); now skipping the flour does
    // not change what the fish keeps.
    test(
      'U22: 0466 skip of the only coat |0 keeps the oil |3 at 12.7 g',
      () async {
        final db = await library([_meuniere]);
        final r = rec(db, _meuniere);
        const oil = ('auto', 2710180, '12.70', 'discarded', null);
        expect(at(db, r, 3), oil);
        final before = rest(db, r, {0});
        await put(db, r, 0, {'skipped': true});
        expect(at(db, r, 3), oil);
        expect(rest(db, r, {0}), before);
        expect(label(db, r), ('complete', '9/10', 264.06, 464.03));
        expect(await matchAndCompute(db, fx, r), isNull);
        expect(rest(db, r, {0}), before);
      },
    );

    // NEIGHBOURS: a coat skip the rule must leave as it was — a BUDGETED
    // coat's seasonings stay counted (easier-fried-chicken|8: the 9 other
    // rows unchanged, not held — since v144, 2026-12-16: the add-ins mixed
    // into that flour count their station part at 0 g, see below), and a
    // multi-part coat keeps its budget and every other part (breaded-chicken-
    // cutlets|3: the bread |2, the egg |4 and the oil |5 unchanged — since
    // v146, 2026-12-16, the owner's ruling "Only remove that line"; before,
    // the parts left took the flour's: the bread 33.52 → 72.31 g).
    test('U22 neighbours: 0149|8 and 0114|3 coat skips as before', () async {
      final db = await library([_easierFried, _cutlets]);
      final f = rec(db, _easierFried);
      final before = rest(db, f, {8});
      await put(db, f, 8, {'skipped': true});
      // RE-PIN (since v143, 2026-12-15, lane S, the owner's ruling "The
      // flour's share"): |1's step-2 teaspoon is the flour station's and
      // counts at the flour's share (1.02 g) — the flour skipped, it keeps
      // no share: 0 g `discarded` (was: every other row as before, |1 the
      // 0 g rule row before and after).
      // RE-PIN (since v144, 2026-12-16, lane A, the owner's ruling "Same
      // share"): the buttermilk |0, black pepper |3, garlic powder |4,
      // paprika |5, cayenne |6 and baking powder |9 mixed into the flour
      // keep no share of it either — their station part counts 0 g, the rest
      // (the brine's part) in full: 244.00, 2.32, 0.78, 0.58, 0.11 and 0 g
      // `discarded` (was: each as before the skip — 254.36, 3.11, 1.18,
      // 0.88, 0.17, 1.54 g at the flour's share).
      const freed = {
        '0 ': '0 auto 2705393 244.0 discarded null 0.9900000000000001',
        '1 ': '1 auto 173468 0.0 discarded null 1.0',
        '3 ': '3 auto 170931 2.32 discarded null 1.0',
        '4 ': '4 auto 171325 0.78 discarded null 0.9333333333333333',
        '5 ': '5 auto 171329 0.58 discarded null 0.9',
        '6 ': '6 auto 170932 0.11 discarded null 1.0',
        '9 ': '9 auto 172804 0.0 discarded null 0.8500000000000001',
      };
      expect(rest(db, f, {8}), [
        for (final row in before) freed[row.substring(0, 2)] ?? row,
      ]);
      // RE-PIN (v141 batch, 2026-12-11, lane S, the owner's ruling 4 "Brine:
      // count none"): |1 "Table salt" is the 0 g rule row again, as 6746107
      // pinned — step 1's tablespoon goes into the buttermilk soak the
      // chicken is lifted out of to dredge (a brine, `_soakedSalt`), step
      // 2's teaspoon with the coat it seasons (lane M had 2192.84 mg sodium,
      // its 18.04 g). (since v143, 2026-12-15: |1 counts step 2's teaspoon
      // at the flour's share, 1.02 g — with the flour skipped, 0 g, so this
      // label is unchanged.)
      // RE-PIN (since v144, 2026-12-16, lane A, the owner's ruling "Same
      // share"): the freed rows above (measured): was 638.71 kcal, 444.87 mg.
      // RE-PIN (Matcher v152): 0149|2's dash of hot sauce on SR 174527, (0.30 ×
      // 26.43 − 0.33 × 6.33) ÷ 4 = +1.45 mg (measured):
      // was 250.98.
      expect(label(db, f), ('complete', '10/11', 624.67, 252.43));
      final c = rec(db, _cutlets);
      expect(at(db, c, 2), ('auto', 174924, '33.52', 'discarded', null));
      await put(db, c, 3, {'skipped': true});
      // RE-PIN (v146, 2026-12-16): was 72.31, 41.92, 55.66 g and 363.46 kcal,
      // 204.7 mg.
      expect(at(db, c, 2), ('auto', 174924, '33.52', 'discarded', null));
      expect(at(db, c, 4), ('auto', 748967, '36.77', 'discarded', null));
      expect(at(db, c, 5), ('auto', 2710180, '46.81', 'discarded', null));
      expect(label(db, c), ('complete', '6/7', 315.85, 155.52));
    });

    // ---- U23 (STATED, no rule changed) -----------------------------------
    // A pick of the skin move's TARGET 171052 "meat only" on a line that
    // keeps its skin (roast-chicken-with-warm-bread-salad|0, 171447) is the
    // `whole chicken` decision: at their next compute the 19 other skin-kept
    // lines of this library take 171052 at the meat-only weight (the
    // deployed library: 20 — 0146 too, which no fixture computes), the
    // three skin-discarded lines stay; crisp-skinned-roast-chicken 1,115.23
    // → 442.17 kcal a serving. API.md states this reach (the owner's
    // egg-pair ruling of 2026-11-17 is the precedent).
    test('U23: a target pick on an uncovered whole-chicken line re-points '
        'the 19 other uncovered rows at their next compute', () async {
      final db = await library([for (final f in _chickens) '$f.yaml']);
      Map<String, (int?, String?)> census() => {
        for (final m in db.matchesForItemKey('whole chicken'))
          '${m.recipeId}|${m.position}': (
            m.fdcId,
            m.grams?.toStringAsFixed(2),
          ),
      };
      final before = census();
      expect(before.length, 23);
      expect(
        before.values.where((v) => v.$1 == 171447).length,
        20,
        reason: 'uncovered',
      );
      final from = rec(db, '0074-roast-chicken-with-warm-bread-salad.yaml');
      final crisp = rec(db, '0136-crisp-skinned-roast-chicken.yaml');
      expect(label(db, crisp).$3, 1115.23);
      await put(db, from, 0, {'fdc_id': 171052});
      final decision = db.decisionFor('whole chicken')!;
      expect((decision.fdcId, decision.asPicked), (171052, false));
      for (final f in _chickens) {
        final r = rec(db, '$f.yaml');
        if (r.id != from.id) {
          expect(await matchAndCompute(db, fx, r), isNull);
        }
      }
      final after = census();
      final moved = [
        for (final k in before.keys)
          if (!k.startsWith(from.id) && before[k] != after[k]) k,
      ];
      expect(moved.length, 19);
      expect(after.values.every((v) => v.$1 == 171052), isTrue);
      expect(after['${crisp.id}|0'], (171052, '738.75'));
      expect(label(db, crisp).$3, 442.17);
    });

    // ---- U26 -------------------------------------------------------------
    // A Confirm of 171447 on a skin-kept whole-chicken line decides 171447;
    // the skin-discarded lines (0002|1, 0127|0, 0637|0) are already on
    // 171052 at confidence 1 by their own line's move, so the apply rewrites
    // them unchanged. Until v134 the card offered them (3 / 3 here; 5 / 5 on
    // the deployed library) and the receipt counted them, changing nothing.
    test('U26: whole chicken Confirm on 171447 (0074|0) and on 171052 '
        '(0002|1) offer 0/0; the apply changes no other row', () async {
      final db = await library([for (final f in _chickens) '$f.yaml']);
      Map<String, String> census() => {
        for (final m in db.matchesForItemKey('whole chicken'))
          '${m.recipeId}|${m.position}':
              '${m.fdcId} ${m.grams} ${m.gramSource} ${m.status} ${m.hold} '
              '${m.confidence}',
      };
      for (final (file, position) in [
        ('0074-roast-chicken-with-warm-bread-salad.yaml', 0),
        ('0002-classic-chicken-noodle-soup.yaml', 1),
      ]) {
        final r = rec(db, file);
        expect(await offer(db, r, position), (0, 0), reason: file);
        final before = census()..remove('${r.id}|$position');
        final applied = (await put(db, r, position, {
          'confirmed': true,
          'apply_to_all': true,
        }))!;
        expect((applied.recipes, applied.lines), (0, 0), reason: file);
        expect(census()..remove('${r.id}|$position'), before, reason: file);
        expect(db.decisionFor('whole chicken')!.fdcId, 171447, reason: file);
      }
    });

    // NEIGHBOUR: a row on the move's target whose confidence the apply
    // raises is still offered — chana-masala|11 "undrained" on 175206 at
    // 0.89 after a Confirm of pasta-e-ceci|10 "(do not drain)" (decided
    // 2644288, the can bought): offer 1 / 1, receipt 1 / 1, 0.89 → 1.0.
    test('U26 neighbour: chickpea Confirm on 0340|10 still offers the '
        'confidence rise on 1096|11', () async {
      final db = await library(_chickpeas);
      final r = rec(db, _chickpeas[0]);
      final c = rec(db, _chickpeas[1]);
      expect(await offer(db, r, 10), (1, 1));
      expect(row(db, c, 11).confidence, closeTo(.89, 1e-9));
      final applied = (await put(db, r, 10, {
        'confirmed': true,
        'apply_to_all': true,
      }))!;
      expect((applied.recipes, applied.lines), (1, 1));
      expect(db.decisionFor('chickpea')!.fdcId, 2644288);
      expect(at(db, c, 11), ('auto', 175206, '850.49', 'weight', null));
      expect(row(db, c, 11).confidence, 1.0);
      // Closer (verify LOW 2): now on 175206 by its can move at confidence
      // 1, the row is left out — the can arm, pinned by its value. The
      // shell arm (2706350 → 174216) has no real row to pin: a Confirm +
      // apply of paella|14 leaves the five mussel rows on 174216 at 0.99
      // (measured on the fixtures), never at 1.
      expect(await offer(db, r, 10), (0, 0));
    });

    // ---- U28 -------------------------------------------------------------
    // classic-macaroni-and-cheese|2 "1 tablespoon plus 1 teaspoon table
    // salt" (its pasta water poured away: 6.01 g kept, `discarded`). The Fix
    // editor's Save on a skipped row sends the grams alone; until v134 the
    // row stayed `skipped` and the 3 g counted nothing (sodium 805.74). Now
    // it is `overridden` and counts, as a skip, an un-skip and 3 g do.
    test('U28: macaroni|2 skip then 3 g is overridden and counted, as '
        'skip, un-skip, 3 g', () async {
      for (final steps in [
        [
          <String, Object>{'skipped': true},
          <String, Object>{'grams': 3},
        ],
        [
          <String, Object>{'skipped': true},
          <String, Object>{'skipped': false},
          <String, Object>{'grams': 3},
        ],
      ]) {
        final db = await library([_mac]);
        final r = rec(db, _mac);
        for (final body in steps) {
          await put(db, r, 2, body);
        }
        expect(at(db, r, 2), ('overridden', 173468, '3.00', 'override', null));
        expect(label(db, r), ('complete', '11/11', 995.8, 999.53));
        expect(await matchAndCompute(db, fx, r), isNull);
        expect(at(db, r, 2), ('overridden', 173468, '3.00', 'override', null));
      }
    });

    // NEIGHBOUR: typed grams on a CONFIRMED row keep `confirmed`.
    test(
      'U28 neighbour: macaroni|2 Confirm then 3 g stays confirmed',
      () async {
        final db = await library([_mac]);
        final r = rec(db, _mac);
        await put(db, r, 2, {'confirmed': true});
        await put(db, r, 2, {'grams': 3});
        expect(at(db, r, 2), ('confirmed', 173468, '3.00', 'override', null));
        expect(label(db, r), ('complete', '11/11', 995.8, 999.53));
      },
    );
  });
}
