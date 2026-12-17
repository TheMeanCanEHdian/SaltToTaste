// Matcher v135 (Run 095, the fix program's step 3) — LANE U24: an
// apply-to-all wrote the decided food onto lines that record cannot weigh
// (rule N1, the orchestrator's ruling of 2026-12-04 under the owner's
// standing matcher authorization). Every pin is a REAL corpus row through
// the REAL PUT ([applyMatchOverride]), the card's offer through
// [matchesBody] and the compute through [matchAndCompute], on the recorded
// fixtures (FixtureProvider: 2709783 "Corn, raw" / 169217 "Corn, yellow,
// whole kernel, frozen, microwaved" — a cup portion, no ear —, 790646
// "Onions, yellow, raw" / 1104962 "Onions, white, raw" — no spoon
// portion —, 2747659 / 170417 "Parsnips, raw", 746775 "Salt, table,
// iodized"). Nothing is synthesized. Each rule pin FAILS on 0bb167f's lib;
// the salt and parsnip NEIGHBOURS pass on both; the own-line test's own row
// passes on both, its offer (2 / 2, was 4 / 4) is rule 1's.
//
// THE RULE (engine.dart, "Run 095 U24 (N1)"):
//   1. REACH — [decisionReach] (the offer's `others`, the apply's writes, the
//      receipt's `lines`) leaves out a line that HAS a weight today and that
//      the decided record weighs nothing of (`_weighsNothingOn`).
//   2. CARRY — a decision that weighs nothing of a line (`_decidedLineRow`'s
//      `unweighed`) waits on the line's own match: the compute matches the
//      line and writes the decision only where that match weighs nothing
//      either (`_weighs`); the stored-state callers ([decidedKeyRowFor]:
//      settle, un-skip) leave a line whose stored engine row weighs it
//      (`_ownMatchWeighs`) to the compute. A line nothing weighs takes the
//      decision.
//   3. The person's own line is theirs: the pick stores with no grams.
//   4. A line with no weight today is reached as before.
import 'dart:convert';

import 'package:salt_server/src/db/salt_database.dart';
import 'package:salt_server/src/handlers/nutrition_handlers.dart';
import 'package:salt_server/src/nutrition/engine.dart';
import 'package:salt_server/src/nutrition/provider.dart';
import 'package:salt_shared/salt_shared.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:test/test.dart';

import 'nutrition_v26_rule_a_test.dart' as a;
import 'nutrition_writepath_test.dart' as wp;
import 'support/corpus.dart';
import 'support/fdc_fixtures.dart';

const _quinoa = '0012-quinoa-and-vegetable-stew.yaml';
const _chowder = '0034-lighter-corn-chowder.yaml';
const _risotto = '0410-corn-risotto.yaml';
const _boiled = '0676-boiled-corn.yaml';
const _grilled = '0658-mexican-style-grilled-corn.yaml';
const _corn = [_quinoa, _chowder, _risotto, _boiled, _grilled];
const _piperade = '0726-eggs-piperade.yaml';
const _guacamole = '0471-classic-guacamole.yaml';
const _alcatra = '0007-alcatra-portuguese-style-beef-stew.yaml';
const _meatballs = '0000-italian-style-turkey-meatballs.yaml';
const _roast = '0143-best-roast-chicken-with-root-vegetables.yaml';
const _stew = '0006-hearty-beef-and-vegetable-stew.yaml';
const _soup = '0402-italian-wedding-soup.yaml';
const _almond = '0042-almond-crusted-chicken-with-wilted-spinach-salad.yaml';
const _apples = '0953-best-baked-apples.yaml';

/// "N ears corn, husks and silk removed" on 2709783 by the piece, as every
/// fixture compute stores it (0034|0 8 ears, 0676|0 and 0658|11 6 ears).
const _chowderEars = ('auto', 2709783, '840.00', 'piece', null);
const _sixEars = ('auto', 2709783, '630.00', 'piece', null);

/// FDC failing — synthesized, stated: an outage cannot come from the corpus.
/// [scope] GLOBAL is the network down, FOOD one record's 503, as FdcProvider
/// classes them.
class _Down implements NutritionProvider {
  const _Down(this.scope);
  final FailureScope scope;

  @override
  Future<List<FdcCandidate>> search(String query) async =>
      throw NutritionProviderException('FDC is down', scope: scope);

  @override
  Future<FdcFood?> food(int fdcId) async =>
      throw NutritionProviderException('FDC is down', scope: scope);
}

void main() {
  group('v135 lane U24 (N1)', skip: skipIfNoCorpus, () {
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

    int lineOf(Recipe r, String raw) =>
        nutritionLines(r).indexWhere((l) => l.raw == raw);

    /// The row as (status, record, grams 2 dp, source, hold).
    (String, int?, String?, String?, String?) at(
      SaltDatabase db,
      Recipe r,
      int position,
    ) {
      final m = db
          .ingredientMatchesFor(r.id)
          .singleWhere((m) => m.position == position);
      return (
        m.status,
        m.fdcId,
        m.grams?.toStringAsFixed(2),
        m.gramSource,
        m.hold,
      );
    }

    /// The label as (status, matched/total, kcal a serving).
    (String, String, double?) label(SaltDatabase db, Recipe r) {
      final n = db.nutritionFor(r.id)!;
      return (
        n.status,
        '${n.matchedCount}/${n.totalCount}',
        n.caloriesPerServing,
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

    /// Every stored row of [files] and their labels, as text.
    List<String> state(SaltDatabase db, List<String> files) => [
      for (final file in files) ...[
        for (final m in db.ingredientMatchesFor(rec(db, file).id))
          [
            m.recipeId,
            m.position,
            m.status,
            m.fdcId,
            m.grams,
            m.gramSource,
            m.hold,
            m.confidence,
          ].join(' '),
        label(db, rec(db, file)).toString(),
      ],
    ];

    /// boiled-corn with its first line's amount edited: 6 ears → 4.
    Recipe edited(Recipe r) => r.copyWith(
      ingredients: [
        for (final (i, g) in r.ingredients.indexed)
          i > 0
              ? g
              : g.copyWith(
                  items: [
                    for (final (j, l) in g.items.indexed)
                      j > 0
                          ? l
                          : l.copyWith(
                              raw: '4 ears corn, husks and silk removed',
                              amounts: [
                                l.amounts.single.copyWith(quantity: '4'),
                              ],
                            ),
                  ],
                ),
      ],
    );

    Future<void> recomputeAll(SaltDatabase db, List<String> files) async {
      for (final file in files) {
        expect(await matchAndCompute(db, fx, rec(db, file)), isNull);
      }
    }

    // ---- RULES 1 + 2: the review's corn pick ------------------------------
    // quinoa-and-vegetable-stew|10 "1 cup fresh or frozen corn": a pick of
    // 169217 (a cup portion, no ear) and its apply. Until v135 the offer and
    // the receipt were 4 / 4 here and the three "N ears corn" lines took
    // 169217 with NO grams: 0034 368.21 → partial 247.81, 0658 224.2 →
    // partial 133.9, 0676 boiled-corn 135.45 → partial, no figure. Now the
    // ears keep 2709783 by the piece, their recipes complete as they were;
    // only 0410|0 (4 cups) is reached, 600 → 564 g on 169217.
    test(
      'U24: corn pick 169217 on 0012|10 offers and applies 1 / 1; the '
      'ears keep 2709783 and their figures; a recompute keeps them',
      () async {
        final db = await library(_corn);
        final q = rec(db, _quinoa);
        final c = rec(db, _chowder);
        final r = rec(db, _risotto);
        final b = rec(db, _boiled);
        final g = rec(db, _grilled);
        expect(lineOf(q, '1 cup fresh or frozen corn'), 10);
        expect(
          (at(db, c, 0), at(db, b, 0), at(db, g, 11)),
          (
            _chowderEars,
            _sixEars,
            _sixEars,
          ),
        );
        const chowder = ('complete', '12/12', 368.21);
        const boiled = ('complete', '3/3', 135.45);
        const grilled = ('complete', '12/12', 224.2);
        expect(
          (label(db, c), label(db, b), label(db, g)),
          (
            chowder,
            boiled,
            grilled,
          ),
        );
        expect(at(db, r, 0), ('auto', 2709783, '600.00', 'portion', null));
        await put(db, q, 10, {'fdc_id': 169217});
        expect(db.decisionFor('corn')?.fdcId, 169217);
        expect(await offer(db, q, 10), (1, 1));
        final applied = (await put(db, q, 10, {
          'fdc_id': 169217,
          'apply_to_all': true,
        }))!;
        expect(
          (applied.recipes, applied.lines, applied.unavailable),
          (1, 1, 0),
        );
        expect(at(db, q, 10), (
          'overridden',
          169217,
          '141.00',
          'portion',
          null,
        ));
        expect(at(db, r, 0), ('auto', 169217, '564.00', 'portion', null));
        expect(label(db, r), ('complete', '13/13', 377.25));
        for (var pass = 0; pass < 2; pass++) {
          expect(
            (at(db, c, 0), at(db, b, 0), at(db, g, 11)),
            (
              _chowderEars,
              _sixEars,
              _sixEars,
            ),
            reason: 'pass $pass',
          );
          expect(
            (label(db, c), label(db, b), label(db, g)),
            (
              chowder,
              boiled,
              grilled,
            ),
            reason: 'pass $pass',
          );
          // RULE 2 (the carry): the next compute keeps the ears where the
          // apply left them.
          final before = state(db, _corn);
          await recomputeAll(db, _corn);
          expect(state(db, _corn), before, reason: 'pass $pass');
        }
      },
    );

    test('U24: corn in two orders — pick, apply, recompute == pick, '
        'recompute, apply — the stored rows agree', () async {
      final one = await library(_corn);
      final two = await library(_corn);
      await put(one, rec(one, _quinoa), 10, {'fdc_id': 169217});
      await put(one, rec(one, _quinoa), 10, {
        'fdc_id': 169217,
        'apply_to_all': true,
      });
      await recomputeAll(one, _corn);
      await put(two, rec(two, _quinoa), 10, {'fdc_id': 169217});
      // RULE 2 alone: the compute carries the decision before any apply.
      await recomputeAll(two, _corn);
      expect(at(two, rec(two, _chowder), 0), _chowderEars);
      expect(at(two, rec(two, _risotto), 0), (
        'auto',
        169217,
        '564.00',
        'portion',
        null,
      ));
      final applied = (await put(two, rec(two, _quinoa), 10, {
        'fdc_id': 169217,
        'apply_to_all': true,
      }))!;
      // 0410|0 already carries the decision at confidence 1: nothing left.
      expect((applied.recipes, applied.lines), (0, 0));
      expect(state(two, _corn), state(one, _corn));
    });

    // ---- RULE 1, another kind: a volume the record has no portion for ----
    // eggs-piperade|1 "1 large onion": a pick of 1104962 (Foundation, no
    // spoon portion). classic-guacamole|0 "2 tablespoons finely chopped
    // onion" (790646, 20 g `portion`) was offered and written no grams
    // (2 / 2; 478.05 → partial 474.25); now it keeps 790646 and only
    // alcatra|6 "2 large onions" (300 g by the piece on 1104962) is reached.
    test('U24: onion pick 1104962 on piperade|1 offers and applies 1 / 1; '
        'guacamole|0 keeps its 20 g on 790646', () async {
      final db = await library([_piperade, _guacamole, _alcatra]);
      final p = rec(db, _piperade);
      final gu = rec(db, _guacamole);
      final a = rec(db, _alcatra);
      expect(lineOf(p, '1 large onion, cut into ½-inch pieces'), 1);
      expect(lineOf(gu, '2 tablespoons finely chopped onion'), 0);
      expect(lineOf(a, '2 large onions, halved and sliced thin'), 6);
      const guac = ('auto', 790646, '20.00', 'portion', null);
      expect(at(db, gu, 0), guac);
      expect(label(db, gu), ('complete', '7/7', 478.05));
      await put(db, p, 1, {'fdc_id': 1104962});
      expect(await offer(db, p, 1), (1, 1));
      final applied = (await put(db, p, 1, {
        'fdc_id': 1104962,
        'apply_to_all': true,
      }))!;
      expect((applied.recipes, applied.lines), (1, 1));
      expect(at(db, a, 6), ('auto', 1104962, '300.00', 'piece', null));
      expect(at(db, gu, 0), guac);
      expect(label(db, gu), ('complete', '7/7', 478.05));
      await recomputeAll(db, [_piperade, _guacamole, _alcatra]);
      expect(at(db, gu, 0), guac);
    });

    // ---- NEIGHBOURS the rule must not move --------------------------------
    // v134's salt pick: 746775 weighs every reached "Salt and pepper" line
    // (6.1 g a teaspoon), so the offer is the whole reach, as before.
    test('U24 neighbour: salt pick 746775 on piperade|3 still offers and '
        'applies 2 / 2 (every reached line weighed)', () async {
      final db = await library([_meatballs, _alcatra, _piperade]);
      final e = rec(db, _piperade);
      await put(db, e, 3, {'fdc_id': 746775});
      expect(await offer(db, e, 3), (2, 2));
      final applied = (await put(db, e, 3, {
        'fdc_id': 746775,
        'apply_to_all': true,
      }))!;
      expect((applied.recipes, applied.lines), (2, 2));
      expect(at(db, rec(db, _meatballs), 6), (
        'auto',
        746775,
        '6.10',
        'portion',
        null,
      ));
      expect(at(db, rec(db, _alcatra), 1), (
        'auto',
        746775,
        '6.10',
        'portion',
        null,
      ));
    });

    // RULE 4: hearty-beef-and-vegetable-stew|15 "4 parsnips" has no weight
    // today (2747659 holds no piece portion): nothing is lost, so a pick of
    // 170417 on best-roast-chicken|5 (12 ounces) still reaches it.
    // RE-PIN (lane G, v147): the line now weighs 400 g on 2747659 and on
    // 170417 alike (grams.dart's 'parsnip' piece row), so it is reached by
    // rule 1 (170417 weighs it), no longer by rule 4.
    test('U24 neighbour: a reached line that had no weight until v147 (0006|15 '
        'parsnips) is still offered and written', () async {
      final db = await library([_roast, _stew]);
      final r = rec(db, _roast);
      final s = rec(db, _stew);
      expect(
        lineOf(
          r,
          '12 ounces parsnips, peeled, halved crosswise, thick ends halved '
          'lengthwise',
        ),
        5,
      );
      expect(at(db, s, 15), ('auto', 2747659, '400.00', 'piece', null));
      await put(db, r, 5, {'fdc_id': 170417});
      expect(await offer(db, r, 5), (1, 1));
      final applied = (await put(db, r, 5, {
        'fdc_id': 170417,
        'apply_to_all': true,
      }))!;
      expect((applied.recipes, applied.lines), (1, 1));
      expect(at(db, s, 15), ('auto', 170417, '400.00', 'piece', null));
      // RE-PIN (lane G, v147): was ('partial', '18/19', 670.63) — the four
      // parsnips now weigh 400 g on either record (grams.dart's 'parsnip'
      // piece row): + 400 × 75 kcal (170417) / 4 servings = 75.00.
      // RE-PIN (v148 lane R1): hearty-beef-and-vegetable-stew|11 "2 cups
      // beef broth" on the regular SR 171538 (7 kcal and 372 mg sodium a
      // 100 g, was 172889's 6 and 225): 473.18 g × 0.01 ÷ 4 = +1.18 (was
      // 745.63).
      expect(label(db, s), ('complete', '19/19', 746.81));
      await recomputeAll(db, [_roast, _stew]);
      expect(at(db, s, 15), ('auto', 170417, '400.00', 'piece', null));
    });

    // RULE 4 with the decided record's detail already cached (owner gate:
    // above, 170417's detail is not cached when the offer is read, so the
    // reach never weighs it — the pin passed with the rule's "has a weight
    // today" guard removed). A library where an earlier line asked for
    // 170417's portions holds it, cached here as [matchAndCompute] caches a
    // fetched record: 170417 weighs nothing of "4 parsnips" either, the line
    // has no weight to lose, so it is still offered and written.
    // RE-PIN (lane G, v147): both records now weigh it 400 g (rule 1).
    test('U24 neighbour: a line that had no weight until v147 is still reached '
        "when the decided record's detail is cached", () async {
      final db = await library([_roast, _stew]);
      final r = rec(db, _roast);
      final s = rec(db, _stew);
      db.fdcFoodCachePut(170417, jsonEncode((await fx.food(170417))!.toJson()));
      expect(at(db, s, 15), ('auto', 2747659, '400.00', 'piece', null));
      await put(db, r, 5, {'fdc_id': 170417});
      expect(await offer(db, r, 5), (1, 1));
      final applied = (await put(db, r, 5, {
        'fdc_id': 170417,
        'apply_to_all': true,
      }))!;
      expect((applied.recipes, applied.lines), (1, 1));
      expect(at(db, s, 15), ('auto', 170417, '400.00', 'piece', null));
    });

    // RULE 1 on a PLAN row (owner gate; the lane left a coat's share —
    // `discarded` — reached "as before", NOT CHECKED): almond-crusted
    // chicken|6 "1¼ teaspoons grated zest from 1 orange" is part of the crust,
    // 1.28 g of 169103 "Orange peel, raw" by the totals' plan. 746771
    // "Oranges, raw, navels" weighs no teaspoon of zest: the apply wrote the
    // coat row 746771 with no grams (`complete` 11/11 → `partial` 10/11, read
    // fresh) while the compute's carry kept it — so the reach leaves it too.
    // A coat the decided record DOES weigh is still reached and re-sized
    // (nutrition_v104_test U7: panko onto 0117|5).
    test("U24 reach: a coat's share the decided record cannot weigh keeps "
        'its record (0042|6 orange zest)', () async {
      final db = await library([_almond, _apples]);
      final c = rec(db, _almond);
      final t = rec(db, _apples);
      expect(lineOf(t, '1 teaspoon finely grated zest from 1 orange'), 6);
      const coat = ('auto', 169103, '1.28', 'discarded', null);
      expect(at(db, c, 6), coat);
      final before = label(db, c);
      expect(before.$1, 'complete');
      await put(db, t, 6, {'fdc_id': 746771});
      expect(await offer(db, t, 6), (0, 0));
      final applied = await put(db, t, 6, {
        'fdc_id': 746771,
        'apply_to_all': true,
      });
      expect((applied?.recipes, applied?.lines), (0, 0));
      expect(at(db, c, 6), coat);
      expect(label(db, c), before);
      // The compute agrees: the carry keeps the coat on its own record.
      await recomputeAll(db, [_almond]);
      expect(at(db, c, 6), coat);
      expect(label(db, c), before);
      // And an un-skip returns it to that row (it wrote 746771 with no
      // grams, `partial`, which the next compute moved back).
      await put(db, c, 6, {'skipped': true});
      expect(at(db, c, 6), ('skipped', 169103, '1.28', 'discarded', null));
      await put(db, c, 6, {'skipped': false});
      expect(at(db, c, 6), coat);
      expect(label(db, c), before);
    });

    // RULE 3: the person's own line is theirs — a pick of 169217 on
    // boiled-corn|0 "6 ears corn" stores the pick with no grams (the card's
    // `no_grams`), and is the key's decision; only the OTHER ear lines are
    // kept on 2709783 (offer 2 / 2: 0012|10 and 0410|0, by the cup).
    test("U24 neighbour: the person's own unweighable line takes the pick "
        'with no grams; the other ears stay', () async {
      final db = await library(_corn);
      final b = rec(db, _boiled);
      await put(db, b, 0, {'fdc_id': 169217});
      expect(at(db, b, 0), ('overridden', 169217, null, null, null));
      expect(label(db, b).$1, 'partial');
      expect(db.decisionFor('corn')?.fdcId, 169217);
      expect(await offer(db, b, 0), (2, 2));
      final applied = (await put(db, b, 0, {
        'fdc_id': 169217,
        'apply_to_all': true,
      }))!;
      expect((applied.recipes, applied.lines), (2, 2));
      expect(at(db, rec(db, _chowder), 0), _chowderEars);
      expect(at(db, rec(db, _grilled), 11), _sixEars);
      expect(at(db, rec(db, _quinoa), 10), (
        'auto',
        169217,
        '141.00',
        'portion',
        null,
      ));
      await recomputeAll(db, _corn);
      expect(at(db, b, 0), ('overridden', 169217, null, null, null));
      expect(at(db, rec(db, _chowder), 0), _chowderEars);
    });

    // ---- RULE 2 on a line with no stored row of its text (closer D1) -----
    // The carry judges the line's automatic match by MATCHING it (the
    // compute's own search), never by a stored row of the same text: a
    // recipe added after the decision, and an amount edit after the apply,
    // keep the ears on 2709783 by the piece. Until the closer both took
    // 169217 with no grams (boiled-corn partial 2/3, no figure).
    test('U24 D1 (a): a recipe added after the pick keeps its ears on '
        '2709783', () async {
      final db = await library([_quinoa]);
      await put(db, rec(db, _quinoa), 10, {'fdc_id': 169217});
      expect(db.decisionFor('corn')?.fdcId, 169217);
      final more = await library([_boiled]);
      final alone = (
        at(more, rec(more, _boiled), 0),
        label(more, rec(more, _boiled)),
      );
      expect(alone, (_sixEars, ('complete', '3/3', 135.45)));
      final host = loadCorpusRecipe(_boiled);
      wp.saveRecipe(db, host);
      expect(await matchAndCompute(db, fx, rec(db, _boiled)), isNull);
      final b = rec(db, _boiled);
      expect((at(db, b, 0), label(db, b)), alone);
      // The next compute keeps it (no stored row moves).
      final before = state(db, [_boiled]);
      await recomputeAll(db, [_boiled]);
      expect(state(db, [_boiled]), before);
    });

    // The un-skip ([decidedKeyRowFor]) reads the skipped engine row as the
    // row it returns to: "6 ears corn" skipped then un-skipped with 169217
    // decided is back on 2709783 by the piece, as the compute writes it
    // (until the closer: 169217 with no grams, partial, then moved back by
    // the next compute).
    test('U24 D1 (c): an un-skip of an ear line returns it to 2709783, as '
        'the compute writes it', () async {
      final db = await library([_quinoa, _boiled]);
      await put(db, rec(db, _quinoa), 10, {'fdc_id': 169217});
      final b = rec(db, _boiled);
      await put(db, b, 0, {'skipped': true});
      expect(at(db, b, 0), ('skipped', 2709783, '630.00', 'piece', null));
      await put(db, b, 0, {'skipped': false});
      expect(at(db, b, 0), _sixEars);
      expect(label(db, b), ('complete', '3/3', 135.45));
      final before = state(db, [_boiled]);
      await recomputeAll(db, [_boiled]);
      expect(state(db, [_boiled]), before);
    });

    test('U24 D1 (b): after pick and apply, an amount edit of an ear line '
        'keeps it on 2709783', () async {
      final db = await library([_quinoa, _boiled]);
      final q = rec(db, _quinoa);
      await put(db, q, 10, {'fdc_id': 169217});
      await put(db, q, 10, {'fdc_id': 169217, 'apply_to_all': true});
      final b = rec(db, _boiled);
      expect(at(db, b, 0), _sixEars);
      final item = b.ingredients.first.items.first;
      expect(item.raw, '6 ears corn, husks and silk removed');
      wp.saveRecipe(db, edited(b));
      expect(await matchAndCompute(db, fx, rec(db, _boiled)), isNull);
      // The same edit with no decision anywhere: the control.
      final none = await library([_boiled]);
      wp.saveRecipe(none, edited(rec(none, _boiled)));
      expect(await matchAndCompute(none, fx, rec(none, _boiled)), isNull);
      const fourEars = ('auto', 2709783, '420.00', 'piece', null);
      expect(at(none, rec(none, _boiled), 0), fourEars);
      expect(at(db, rec(db, _boiled), 0), fourEars);
      expect(label(db, rec(db, _boiled)), label(none, rec(none, _boiled)));
      expect(label(db, rec(db, _boiled)).$1, 'complete');
    });

    // The PUT's settle ([decidedKeyRowFor] over the picked line's own
    // recipe) leaves a line its stored engine row weighs to the compute too:
    // italian-wedding-soup|15 "4 teaspoons finely grated onion" (790646,
    // 13.33 g by the spoon) keeps its record when |0 "1 onion, chopped" is
    // picked onto 1104962, which holds no spoon portion (owner gate: with
    // `_ownMatchWeighs` narrowed to skipped rows the PUT wrote |15 as
    // 1104962 with no grams, 22/24 → 21/24, until the next compute).
    test('U24 settle: a pick on wedding-soup|0 leaves |15 on 790646 by the '
        'spoon', () async {
      final db = await library([_soup]);
      final s = rec(db, _soup);
      expect(lineOf(s, '1 onion, chopped'), 0);
      expect(lineOf(s, '4 teaspoons finely grated onion'), 15);
      const grated = ('auto', 790646, '13.33', 'portion', null);
      expect(at(db, s, 15), grated);
      expect(label(db, s).$2, '22/24');
      await put(db, s, 0, {'fdc_id': 1104962});
      expect(db.decisionFor('onion')?.fdcId, 1104962);
      expect(at(db, s, 15), grated);
      expect(label(db, s).$2, '22/24');
      await recomputeAll(db, [_soup]);
      expect(at(db, s, 15), grated);
    });

    // AN OUTAGE IS THE JOB'S, NEVER A ROW'S (the owner's ruling on Run 059
    // O11; owner gate, U24 × U47). A decision that weighs nothing of a line
    // waits on the line's own match; when that match cannot be read — FDC
    // DOWN (GLOBAL: the network, the budget, the sweep's own `cacheOnly`
    // after it stopped asking) or failing that one record (FOOD) — the line
    // takes an engine line's failure path: the decision is NOT written, the
    // recipe reads stale and a later compute matches the line. Until the
    // gate the decision was written with no grams and the pass ended
    // normally: boiled-corn read FRESH and partial (2/3, no figure), and a
    // `stale` sweep skipped it. Synthesized, stated: the failing provider,
    // and 2709783's food-cache row deleted, so the edited ear line — the
    // only line with no stored row — must ask for its portions.
    for (final scope in FailureScope.values) {
      test('U24 × FDC failing (${scope.name}): an ear line whose own match '
          'cannot be read is left for a later compute, not written the '
          'decision', () async {
        final (db, path) = a.pathDb();
        for (final file in [_quinoa, _boiled]) {
          wp.saveRecipe(db, loadCorpusRecipe(file));
          expect(await matchAndCompute(db, fx, rec(db, file)), isNull);
        }
        await put(db, rec(db, _quinoa), 10, {'fdc_id': 169217});
        expect(db.decisionFor('corn')?.fdcId, 169217);
        expect(at(db, rec(db, _boiled), 0), _sixEars);
        sqlite3.open(path)
          ..execute('DELETE FROM fdc_food_cache WHERE fdc_id = 2709783')
          ..dispose();
        wp.saveRecipe(db, edited(rec(db, _boiled)));
        final b = rec(db, _boiled);
        Object? failure;
        try {
          failure = await matchAndCompute(db, _Down(scope), b);
        } on NutritionProviderException catch (error) {
          failure = error;
        }
        // (The pass hands back the failure of either scope.)
        expect(failure, isA<NutritionProviderException>());
        expect([
          for (final m in db.ingredientMatchesFor(b.id))
            if (m.position == 0) m.fdcId,
        ], isNot(contains(169217)));
        expect(nutritionIsFresh(db, b, db.nutritionFor(b.id)), isFalse);
        // FDC back: the line's own match, as with no outage.
        expect(await matchAndCompute(db, fx, b), isNull);
        expect(at(db, b, 0), ('auto', 2709783, '420.00', 'piece', null));
        expect(label(db, b).$1, 'complete');
      });
    }
  });
}
