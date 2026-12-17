// Matcher v148, lane R: wrong records and fates the label audit found.
//   R1 plain "beef broth" on the regular SR 171538, not the reduced-sodium
//      172889 (matcher `_rankAs`); "low-sodium beef broth" stays.
//   R2 "whole or 2 percent low-fat milk" on whole 2705385, "2 percent
//      low-fat milk" on 2 % 2705386 — not 1 % 2705387 (`_queryRewrites`).
//   R3 "¾ cup skim milk plus 2 additional tablespoons" on FNDDS 2705388
//      "Milk, fat free (skim)", not a skim-milk yogurt (`_rankAs`).
//   R4 boneless shell sirloin on Foundation 2727574 "Beef, top sirloin
//      steak, raw", not the top sirloin cap (`_rankAs`).
//   R5 'nuts' lines on a portion-less nut record read its volume sibling's
//      cup (grams `gramsFor`, `volumeSiblings` 2346394 → 170187).
//   R6 the beer a chicken is lifted off counts 0 g (engine `_partialUseOf`).
//   R7 beef burgundy's cheesecloth "pouch" reads as a bundle, its coarse
//      cuts included (engine `_removesBundle`, `_tiesBundle`).
//   R9 plain jars and a low-fat mozzarella off the salt-free, the fortified
//      and the low-sodium record (`_queryRewrites`, `_rankAs`).
//   R10 katsuobushi on SR 175156, strained out (`_rankAs`,
//      engine `_strainedHeads`).
// Every valid input is a real corpus recipe on the recorded fixtures (the
// 'skim milk' and 'part-skim mozzarella cheese' answers and the details of
// 171538, 2705386, 2705388, 170187, 2705723 and 2706185 copied from the
// library's cache with tool/record_fdc_fixtures.dart --from-db).
// Corpus-backed: every corpus read sits inside a test body; the group skips
// without SALT_CORPUS_DIR.
// ignore_for_file: lines_longer_than_80_chars
import 'package:salt_server/src/db/salt_database.dart';
import 'package:salt_server/src/handlers/nutrition_handlers.dart';
import 'package:salt_server/src/nutrition/engine.dart';
import 'package:salt_server/src/nutrition/matcher.dart';
import 'package:salt_shared/salt_shared.dart';
import 'package:test/test.dart';

import 'nutrition_v25_decided_test.dart' as d;
import 'support/corpus.dart';
import 'support/fdc_fixtures.dart';

final _fx = FixtureProvider(pending: pendingSearches);

/// Line [p]'s (raw, record, grams %.2f, gram source) and the matches GET's
/// (description, gram_basis).
Future<(String, int?, String?, String?, Object?, Object?)> _row(
  SaltDatabase db,
  Recipe r,
  int p,
) async {
  final row = d.rowOf(db, r, p);
  final body = await matchesBody(db, _fx, r);
  final m = ((body['items']! as List)[p] as Map)['match']! as Map;
  return (
    nutritionLines(r)[p].raw,
    row.fdcId,
    row.grams?.toStringAsFixed(2),
    row.gramSource,
    m['description'],
    m['gram_basis'],
  );
}

(String?, String?, int, int) _label(SaltDatabase db, Recipe r) {
  final n = db.nutritionFor(r.id)!;
  return (
    n.status,
    n.caloriesPerServing?.toStringAsFixed(2),
    n.matchedCount,
    n.totalCount,
  );
}

const _pouch = 'removed and discarded (step 6) — counted as 0 g';

void main() {
  group('Matcher v148 lane R', skip: skipIfNoCorpus, () {
    test('R1: "1 cup beef broth" (0087|7) counts the regular broth 171538 '
        '(372 mg sodium a 100 g): 236.59 g × 3.72 = 880.11 mg, 146.68 a '
        'serving of 6 (was 88.72 on 172889 at 2.25); a printed "low-sodium '
        'beef broth" (0351|9) stays on 172889', () async {
      final (db, _, r) = await d.computed('0087-braised-beef-short-ribs.yaml');
      expect(await _row(db, r, 7), (
        '1 cup beef broth',
        171538,
        '236.59',
        'density',
        'Soup, beef broth or bouillon canned, ready-to-serve',
        '1 cup ≈ 237 mL',
      ));
      expect(_label(db, r), ('complete', '648.98', 13, 13));
      expect(rankAsFor('low-sodium beef broth'), isNull);
      final (db2, _, sunday) = await d.computed(
        '0351-pasta-with-hearty-italian-meat-sauce-sunday-gravy.yaml',
      );
      final low = await _row(db2, sunday, 9);
      expect(
        (low.$1, low.$2, low.$5),
        (
          '⅔ cup low-sodium beef broth',
          172889,
          'Soup, beef broth, less/reduced sodium, ready to serve',
        ),
      );
    });

    test('R2: "⅔ cup whole or 2 percent low-fat milk" (0945|1) on whole '
        '2705385 and "1½ cups 2 percent low-fat milk" (1109|2) on 2 % '
        "2705386, each by the record's '1 cup' 244 g", () async {
      final (db, _, r) = await d.computed(
        '0945-dark-chocolate-fudge-sauce.yaml',
      );
      expect(await _row(db, r, 1), (
        '⅔ cup whole or 2 percent low-fat milk',
        2705385,
        '162.67',
        'portion',
        'Milk, whole',
        '2/3 cup · USDA portion',
      ));
      expect(_label(db, r), ('complete', '1017.07', 7, 7));
      final (db2, _, popovers) = await d.computed('1109-popovers.yaml');
      final milk = await _row(db2, popovers, 2);
      expect(
        (milk.$2, milk.$3, milk.$5),
        (
          2705386,
          '366.00',
          'Milk, reduced fat (2%)',
        ),
      );
      expect(_label(db2, popovers), ('complete', '182.63', 5, 5));
    });

    test('R3: "¾ cup skim milk plus 2 additional tablespoons" (0394|1) on '
        '2705388, both parts counted: 0.875 cup × 244 g = 213.46 g', () async {
      final (db, _, r) = await d.computed('0394-pepperoni-pan-pizza.yaml');
      expect(rankAsFor('skim milk'), (
        query: 'milk fat free skim',
        answer: 'skim milk',
      ));
      expect(await _row(db, r, 1), (
        '¾ cup skim milk plus 2 additional tablespoons, warmed to 110 degrees',
        2705388,
        '213.46',
        'portion',
        'Milk, fat free (skim)',
        '3/4 cup · USDA portion + 2 tablespoons',
      ));
    });

    test('R4: the shell sirloin steaks (0587 New Mexican chile rub |5) on '
        '2727574 at the same printed weight, 1,474.17 g', () async {
      final (db, _, r) = await d.computed(
        '0587-grilled-steak-with-new-mexican-chile-rub.yaml',
      );
      expect(await _row(db, r, 5), (
        '2 (1½- to 1¾-pound) boneless shell sirloin steaks, 1 to 1¼ inches thick',
        2727574,
        '1474.17',
        'weight',
        'Beef, top sirloin steak, raw',
        '2 × 737 g (printed 1½–1¾ lb, the midpoint)',
      ));
      expect(_label(db, r), ('complete', '391.59', 15, 15));
    });

    test(
      "R5: nut cups on a portion-less record read its sibling's cup — "
      '"1½ cups pecans or walnuts, … chopped" (1200|5) 1.5 × 109 = '
      '163.50 g (was 195.19 by 0.55); walnuts on SR 170187: "chopped '
      "fine\" its 'cup, chopped' 117 g (0784|19), a plain cup the "
      "median of its cups, 'cup shelled (50 halves)' 100 g (0863|5)",
      () async {
        final (db, _, bark) = await d.computed(
          '1200-chocolate-toffee-bark.yaml',
        );
        expect(await _row(db, bark, 5), (
          '1½ cups pecans or walnuts, toasted and chopped, divided',
          2346395,
          '163.50',
          'portion',
          'Nuts, pecans, halves, raw',
          '1 1/2 cup · USDA portion of "Nuts, pecans"',
        ));
        expect(_label(db, bark), ('complete', '4129.36', 7, 7));
        final (db2, _, bread) = await d.computed('0784-pumpkin-bread.yaml');
        final chopped = await _row(db2, bread, 19);
        expect(
          (chopped.$2, chopped.$3, chopped.$6),
          (
            2346394,
            '117.00',
            '1 cup · USDA portion of "Nuts, walnuts, english"',
          ),
        );
        final (db3, _, cake) = await d.computed(
          '0863-pear-walnut-upside-down-cake.yaml',
        );
        final plain = await _row(db3, cake, 5);
        expect(
          (plain.$1, plain.$3, plain.$4),
          (
            '1 cup walnuts, toasted',
            '100.00',
            'portion',
          ),
        );
        expect(_label(db3, cake), ('complete', '491.68', 14, 14));
        // The line nutrition_v18/v19 kept on 'nuts' 0.55 (65.06 g): ½ × 117.
        final (db4, _, salad) = await d.computed(
          '0040-arugula-salad-with-figs-prosciutto-walnuts-and-parmesan.yaml',
        );
        final half = await _row(db4, salad, 8);
        expect(
          (half.$1, half.$3, half.$4),
          (
            '½ cup walnuts, toasted and chopped',
            '58.50',
            'portion',
          ),
        );
      },
    );

    test('R6: the can of beer the glazed chicken stands on and is lifted off '
        "(0138|4) counts 0 g, as 0640's beer-can chicken does", () async {
      final (db, _, r) = await d.computed('0138-glazed-roast-chicken.yaml');
      expect(await _row(db, r, 4), (
        '1 (16-ounce) can beer',
        2710616,
        '0.00',
        'discarded',
        'Beer',
        'the rest discarded (step 7) — counted as 0 g',
      ));
      expect(_label(db, r), ('complete', '1228.62', 13, 13));
      final (db2, _, can) = await d.computed(
        '0640-grill-roasted-beer-can-chicken.yaml',
      );
      expect(
        (await _row(db2, can, 0)).$6,
        'the rest discarded (step 6) — counted as 0 g',
      );
    });

    test("R7: beef burgundy's pouch (0457) zeroes what step 2 ties in it, "
        'the coarse-chopped onions and carrots and the crumbled bay with it; '
        'the minced parsley sprinkled at the end and the pearl onions stay '
        "counted, and so do the oxtail soup's mushrooms, added beside a "
        'cheesecloth bundle (1172|7)', () async {
      final (db, _, r) = await d.computed('0457-beef-burgundy.yaml');
      final rows = {
        for (final p in [1, 2, 3, 4, 5, 6, 7, 8, 18, 19])
          p: await _row(db, r, p),
      };
      expect(
        {for (final e in rows.entries) e.key: (e.value.$3, e.value.$4)},
        {
          1: ('0.00', 'discarded'),
          2: ('0.00', 'discarded'),
          3: ('0.00', 'discarded'),
          4: ('0.00', 'discarded'),
          5: ('0.00', 'discarded'),
          6: ('0.00', 'discarded'),
          7: ('0.00', 'discarded'),
          8: ('0.00', 'discarded'),
          18: ('11.25', 'portion'),
          19: ('198.45', 'weight'),
        },
      );
      for (final p in [1, 2, 3, 4, 5, 6, 7]) {
        expect(rows[p]!.$6, _pouch, reason: '$p');
      }
      expect(
        rows[8]!.$6,
        '$_pouch · approximate (FDC holds no porcini — counted as dried '
        'shiitake)',
      );
      expect(_label(db, r), ('complete', '991.56', 25, 25));
      final (db2, _, soup) = await d.computed(
        '1172-multicooker-hawaiian-oxtail-soup.yaml',
      );
      final mushrooms = await _row(db2, soup, 7);
      expect((mushrooms.$3, mushrooms.$4), ('28.35', 'weight'));
    });

    test(
      'R7: a cut line a bundle holds leaves with it — the sliced ginger of '
      'the oxtail soup (1172|0) — and its "plus" part, stirred in at the '
      'end, stays counted: avgolemono (0005|3) 2 teaspoons chopped dill',
      () async {
        final (db, _, soup) = await d.computed(
          '1172-multicooker-hawaiian-oxtail-soup.yaml',
        );
        final ginger = await _row(db, soup, 0);
        // v149 (lane P1): its "plus 4 tablespoons … for serving" is now a
        // part, counted beside the discarded bundle: 12 tsp × 2 g.
        expect(
          (ginger.$3, ginger.$6),
          (
            '24.00',
            'removed and discarded (step 3): 8 ounces fresh ginger, sliced '
                'thin — only the rest counted',
          ),
        );
        final (db2, _, avgo) = await d.computed(
          '0005-avgolemono-greek-chicken-and-rice-soup-with-egg-and-lemon.yaml',
        );
        final dill = await _row(db2, avgo, 3);
        expect(
          (dill.$3, dill.$4, dill.$6),
          (
            '0.37',
            'discarded',
            'removed and discarded (step 3): 2 sprigs fresh dill — only the '
                'rest counted',
          ),
        );
      },
    );

    test('R9: smooth peanut butter (0058|3) on the creamy 2262072, not the '
        'salt-free jar; chunky (0519|2) on 2707537, not the fortified one; '
        'low-fat mozzarella (0416|10) on part-skim 170847, not the '
        'low-sodium one — the same grams', () async {
      final got = <Object>[];
      for (final (f, p) in [
        ('0058-confetti-cabbage-salad-with-spicy-peanut-dressing.yaml', 3),
        ('0519-sesame-noodles-with-shredded-chicken.yaml', 2),
        ('0416-lighter-chicken-parmesan.yaml', 10),
      ]) {
        final (db, _, r) = await d.computed(f);
        final row = await _row(db, r, p);
        got.add((row.$1, row.$2, row.$3, row.$5));
      }
      expect(got, [
        (
          '2 tablespoons smooth peanut butter',
          2262072,
          '32.24',
          'Peanut butter, creamy',
        ),
        ('¼ cup chunky peanut butter', 2707537, '64.47', 'Peanut butter'),
        (
          '3 ounces low-fat mozzarella cheese, shredded (about ¾ cup)',
          170847,
          '85.05',
          'Cheese, mozzarella, part skim milk',
        ),
      ]);
    });

    test('R10: the katsuobushi of the dashi (1172 nikujaga |2), strained out, '
        'counts 0 g on the fish it is shaved from, and the label is '
        'complete', () async {
      final (db, _, r) = await d.computed(
        '1172-nikujaga-beef-and-potato-stew.yaml',
      );
      expect(await _row(db, r, 2), (
        '1 cup katsuobushi (bonito flakes)',
        175156,
        '0.00',
        'discarded',
        'Fish, tuna, fresh, skipjack, raw',
        'discarded in cooking — counted as 0 g · approximate (strained out '
            'and discarded — what it gives the liquid is not counted)',
      ));
      expect(_label(db, r), ('complete', '498.61', 12, 12));
    });
  });
}
