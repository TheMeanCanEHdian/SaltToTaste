// Matcher v144, lane B (2026-12-16): what is mixed into a breading follows
// the grams a person types — the owner's ruling of 2026-12-16, "Follow my
// grams (Recommended)": "The share becomes your grams divided by the full
// amount on the line … Salt whisked into an egg dip would follow typed egg
// grams the same way." (engine.dart `_m52Plan`: `typed`, `stationOf`,
// `typedShare`, its parts, dip, station-salt and add-in arms; `_m52RowKey`;
// `gramBasisFor`'s empty flag.)
//   (a) a coat, batter or dip line whose grams a person typed keeps its
//       place in the coat block — the record, the budget and every share
//       worked out as on the engine's row; its own row stays as typed;
//   (b) its station's share becomes typed ÷ the line's full grams, never
//       above 1 (several typed lines of one station: Σ typed ÷ Σ full);
//   (c) that share is every other line's of that station (its other coat
//       lines, its salt, its add-ins); every other station keeps the
//       engine's figures — a batter left in the bowl is one station, the
//       dip is one;
//   (h) only a station's flour, starch, crumbs, nuts, eggs or buttermilk set
//       its share (`base`) — grams typed on a spice, a liquid or a cheese of
//       it are that line's alone;
//   (d) nothing typed, the plan is the engine's;
//   (e) a Confirm or a pick with no grams typed, and a skip, stay as they
//       are;
//   (f) a row sized by typed grams reads the coat's (or dip's) existing
//       wording with no record figure; every other station keeps its note;
//   (g) two row lists that differ only in the typed grams never share a
//       plan ([m52KeyOf]);
//   (i) a line is a flour by its own words (`isFlour`), never by the name of
//       the record a person picks for it.
// Every valid input is a real corpus recipe on the recorded fixtures.
// Corpus-backed: every corpus read sits inside a test body; the group skips
// without SALT_CORPUS_DIR.
// ignore_for_file: lines_longer_than_80_chars
import 'dart:convert';

import 'package:salt_server/src/db/salt_database.dart';
import 'package:salt_server/src/handlers/nutrition_handlers.dart';
import 'package:salt_server/src/nutrition/engine.dart';
import 'package:salt_shared/salt_shared.dart';
import 'package:test/test.dart';

import 'nutrition_v25_decided_test.dart' as d;
import 'support/corpus.dart';
import 'support/fdc_fixtures.dart';

final _fx = FixtureProvider(pending: pendingSearches);

const _coat = 'discarded in cooking — only the coat on the food counted';
const _keptCoat =
    'discarded in cooking — only the part the recipe keeps and the coat on '
    'the food counted';
const _dip = 'discarded in cooking — only the dip on the food counted';

/// The matches GET's match object of [r]'s line at [position].
Future<Map<String, Object?>> _match(
  SaltDatabase db,
  Recipe r,
  int position,
) async {
  final body = await matchesBody(db, _fx, r);
  return ((body['items']! as List)[position] as Map)['match']!
      as Map<String, Object?>;
}

/// The label's sodium a serving.
Object? _sodium(SaltDatabase db, Recipe r) =>
    ((jsonDecode(db.nutritionFor(r.id)!.nutrientsJson) as Map)['sodium']
        as Map)['amount'];

/// Types [grams] on [r]'s line [position] through the PUT's write path.
Future<void> _type(SaltDatabase db, Recipe r, int position, num grams) =>
    applyMatchOverride(db, _fx, r, position, {
      'raw': nutritionLines(r)[position].raw,
      'grams': grams,
    });

/// The stored grams (2 dp) of [positions], each checked equal to the GET's.
Future<Map<int, String>> _grams(
  SaltDatabase db,
  Recipe r,
  List<int> positions,
) async => {
  for (final p in positions)
    p: await () async {
      final stored = d.rowOf(db, r, p).grams!;
      expect((await _match(db, r, p))['grams'], stored, reason: '|$p GET');
      return stored.toStringAsFixed(2);
    }(),
};

/// The basis of [r]'s line [position] on the GET.
Future<String> _basis(SaltDatabase db, Recipe r, int position) async =>
    (await _match(db, r, position))['gram_basis']! as String;

void _rules() {
  test(
    "(a) 0117's panko |5 typed 10 g keeps its place: the coat record, the "
    "budget and the flour's share stay the engine's (|9 flour 38.50, |10 eggs "
    '105.19, their notes unchanged); the crumbs take 10 ÷ 59.15 (|2 almonds '
    '24.18 — base: the panko left the budget, the record moved, 26.82)',
    () async {
      const file = '0117-nut-crusted-chicken-breasts-with-lemon-and-thyme.yaml';
      final (db, _, r) = await d.computed(file);
      final flour = await _basis(db, r, 9);
      final eggs = await _basis(db, r, 10);
      await _type(db, r, 5, 10);
      expect(await _grams(db, r, [5, 9, 10, 2, 3, 4, 1]), {
        5: '10.00',
        9: '38.50',
        10: '105.19',
        2: '24.18',
        3: '9.59',
        4: '5.07',
        1: '1.75',
      });
      expect(await _basis(db, r, 9), flour);
      expect(await _basis(db, r, 10), eggs);
      expect(await _basis(db, r, 5), 'entered by hand');
      expect(d.rowOf(db, r, 5).gramSource, 'override');
    },
  );
  test(
    "(b) 0304's flour |0 typed 50 g of its 425.24: the share 50 ÷ 425.24 — "
    '|1 salt 3.54, |2 cayenne 0.03, sodium 684.17 a serving on the fixtures '
    '(684.22 on the library; base: 0.00 g, 455.56) — on the PUT, the GET '
    'and through a compute; above the line '
    "the share is 1 (600 g = the line's full grams)",
    () async {
      const file = '0304-chicken-fried-steaks.yaml';
      final (db, provider, r) = await d.computed(file);
      await _type(db, r, 0, 50);
      expect(await _grams(db, r, [0, 1, 2]), {
        0: '50.00',
        1: '3.54',
        2: '0.03',
      });
      expect(_sodium(db, r), 684.17);
      await matchAndCompute(db, provider, r);
      expect(await _grams(db, r, [0, 1, 2]), {
        0: '50.00',
        1: '3.54',
        2: '0.03',
      });
      expect(_sodium(db, r), 684.17);
      await _type(db, r, 0, 425.243);
      final whole = await _grams(db, r, [1, 2]);
      await _type(db, r, 0, 600);
      expect(await _grams(db, r, [1, 2]), whole);
      expect(whole, {1: '30.07', 2: '0.23'});
    },
  );
  test(
    '(b) several typed lines of one station: Σ typed ÷ Σ full — 0255 '
    "|2 flour 60 g and |3 cornstarch 10 g of the batter's 212.62 + 56.70 "
    'g: 70 ÷ 269.32 (|10 beer 88.42 g, |7 salt 3.13)',
    () async {
      const file = '0255-fish-and-chips.yaml';
      final (db, _, r) = await d.computed(file);
      await _type(db, r, 2, 60);
      await _type(db, r, 3, 10);
      expect(await _grams(db, r, [2, 3, 10, 7]), {
        2: '60.00',
        3: '10.00',
        10: '88.42',
        7: '3.13',
      });
    },
  );
  test(
    "(c) the share is the station's, every other station the engine's: "
    "0254's bread |0 typed 40 g of 181.44 — its butter, salt, parsley and "
    'shallot at .2205, the |5 flour (27.15) and the egg dip unmoved; '
    "0255's batter is one station — the flour |2 typed 60 g of 212.62 "
    'moves its cornstarch, beer, salt, baking powder and pepper',
    () async {
      final (db, _, r) = await d.computed('0254-crunchy-oven-fried-fish.yaml');
      final flour = await _basis(db, r, 5);
      await _type(db, r, 0, 40);
      expect(await _grams(db, r, [1, 2, 3, 4, 5, 6, 7]), {
        1: '6.25',
        2: '0.33',
        3: '1.65',
        4: '2.20',
        // RE-PIN (since v145, 2026-12-16): its 5 tablespoons whisked into the
        // egg mixture at the dip's share (was 57.17).
        5: '27.15',
        // RE-PIN (since v145, 2026-12-16, the owner's go to count only
        // the part of the egg mixture that sticks): the egg dip is the
        // coat's dip now — at its own share of the engine's W, still unmoved
        // by the typed bread (was 100.00 and 41.40, the whole lines).
        6: '32.21',
        7: '13.33',
      });
      expect(await _basis(db, r, 5), flour);
      final (db2, _, r2) = await d.computed('0255-fish-and-chips.yaml');
      await _type(db2, r2, 2, 60);
      expect(await _grams(db2, r2, [3, 10, 7, 8, 6]), {
        3: '16.00',
        10: '96.00',
        7: '3.39',
        8: '1.28',
        6: '0.08',
      });
    },
  );
  test(
    "(c) the dip is one station: chicken-katsu's eggs |1 typed 30 g of 100 "
    '— the salt whisked into them |2 1.80 g (base: the eggs left the dip '
    'and its salt had no share, 0.00 g); the panko |0 unmoved',
    () async {
      const file = '0115-chicken-katsu-crispy-pan-fried-chicken-cutlets.yaml';
      final (db, _, r) = await d.computed(file);
      final panko = await _grams(db, r, [0]);
      await _type(db, r, 1, 30);
      expect(await _grams(db, r, [1, 2]), {1: '30.00', 2: '1.80'});
      expect(await _grams(db, r, [0]), panko);
      expect(await _basis(db, r, 2), _dip);
    },
  );
  test(
    "(d) nothing typed, the plan is the engine's: 0255's batter rows at the "
    "coat's share under the coat's own note (lane A's figures)",
    () async {
      final (db, _, r) = await d.computed('0255-fish-and-chips.yaml');
      expect(await _grams(db, r, [2, 3, 10, 7, 8, 6]), {
        2: '100.36',
        3: '26.76',
        10: '160.58',
        7: '5.68',
        8: '2.14',
        6: '0.14',
      });
      final flag = (await _basis(db, r, 2)).substring(_coat.length);
      expect(flag, startsWith(' · approximation (coat: '));
      for (final p in [3, 10, 7, 8, 6]) {
        expect(await _basis(db, r, p), '$_coat$flag', reason: '|$p');
      }
    },
  );
  test(
    "(e) a skip and a pick with no grams stay as they are: 0304's typed "
    'flour skipped — its salt and cayenne 0 g (the share is gone, as '
    "before); picked back with no grams — the engine's 7.22 and 0.05 g; "
    'a Confirm keeps them',
    () async {
      const file = '0304-chicken-fried-steaks.yaml';
      final (db, _, r) = await d.computed(file);
      final engine = await _grams(db, r, [0, 1, 2]);
      final salt = await _basis(db, r, 1);
      final raw = nutritionLines(r)[0].raw;
      await _type(db, r, 0, 50);
      expect(await _grams(db, r, [1, 2]), {1: '3.54', 2: '0.03'});
      await applyMatchOverride(db, _fx, r, 0, {'raw': raw, 'skipped': true});
      expect(await _grams(db, r, [1, 2]), {1: '0.00', 2: '0.00'});
      expect(
        await _basis(db, r, 1),
        'discarded in cooking — counted as 0 g',
      );
      await applyMatchOverride(db, _fx, r, 0, {
        'raw': raw,
        'fdc_id': d.rowOf(db, r, 0).fdcId,
      });
      expect(await _grams(db, r, [0, 1, 2]), engine);
      expect(await _basis(db, r, 1), salt);
      await applyMatchOverride(db, _fx, r, 0, {'raw': raw, 'confirmed': true});
      expect(await _grams(db, r, [0, 1, 2]), engine);
    },
  );
  test(
    "(f) a row sized by typed grams claims no record figure: 0416's flour "
    '|3 typed 20 g — its salt |5 5.09 and garlic powder |4 1.31 read the '
    "coat's wording alone; the crumbs' oil |1 keeps the coat's note",
    () async {
      const file = '0416-lighter-chicken-parmesan.yaml';
      final (db, _, r) = await d.computed(file);
      final oil = await _basis(db, r, 1);
      await _type(db, r, 3, 20);
      expect(await _grams(db, r, [5, 4, 1]), {
        5: '5.09',
        4: '1.31',
        1: '9.08',
      });
      expect(await _basis(db, r, 5), _coat);
      expect(await _basis(db, r, 4), _coat);
      expect(await _basis(db, r, 1), oil);
      expect(oil, startsWith('$_coat · approximation (coat: '));
      // A kept part reads the kept wording, unflagged (0149's buttermilk).
      final (db2, _, r2) = await d.computed('0149-easier-fried-chicken.yaml');
      await _type(db2, r2, 8, 60);
      expect(await _grams(db2, r2, [0, 9, 1]), {
        0: '256.91',
        9: '1.92',
        1: '1.27',
      });
      expect(await _basis(db2, r2, 0), _keptCoat);
    },
  );
  test(
    '(g) two row lists that differ only in the typed grams never share a '
    "plan: 0304's flour typed 50 g then 100 g in one process — the key "
    'differs, the salt follows (3.54 → 7.07 g)',
    () async {
      const file = '0304-chicken-fried-steaks.yaml';
      final (db, _, r) = await d.computed(file);
      await _type(db, r, 0, 50);
      final fifty = db.ingredientMatchesFor(r.id);
      expect(await _grams(db, r, [1]), {1: '3.54'});
      await _type(db, r, 0, 100);
      final hundred = db.ingredientMatchesFor(r.id);
      expect(await _grams(db, r, [1]), {1: '7.07'});
      final typedAt100 = [
        for (final row in fifty)
          if (row.position == 0)
            hundred.firstWhere((h) => h.position == 0)
          else
            row,
      ];
      expect(m52KeyOf(r, fifty), isNot(m52KeyOf(r, typedAt100)));
    },
  );
  test(
    "(h) only a mixture's flour, crumbs, nuts, eggs or buttermilk set its "
    "share (the orchestrator's gate): grams typed on any other line of it "
    "are that line's alone — 0255's cayenne |4 and beer |10 (a batter), "
    "0117's pepper |12 (an egg dip), 0416's Parmesan |2 (the crumbs) move "
    'no other row',
    () async {
      for (final (file, position, grams) in [
        ('0255-fish-and-chips.yaml', 4, 2.0),
        ('0255-fish-and-chips.yaml', 10, 100.0),
        ('0117-nut-crusted-chicken-breasts-with-lemon-and-thyme.yaml', 12, 1.0),
        ('0416-lighter-chicken-parmesan.yaml', 2, 5.0),
      ]) {
        final (db, _, r) = await d.computed(file);
        final others = [
          for (final row in db.ingredientMatchesFor(r.id))
            if (row.position != position && row.grams != null) row.position,
        ];
        final before = await _grams(db, r, others);
        final notes = [for (final p in others) await _basis(db, r, p)];
        await _type(db, r, position, grams);
        expect(await _grams(db, r, others), before, reason: '$file|$position');
        expect(
          [for (final p in others) await _basis(db, r, p)],
          notes,
          reason: '$file|$position',
        );
      }
    },
  );
  test(
    "(c) a batter is one mixture whichever of its starches is typed: 0255's "
    'cornstarch |3 typed 13.38 g of 56.70 — the flour |2, the beer |10 and '
    "the salt |7 follow as they do the flour's (.236)",
    () async {
      final (db, _, r) = await d.computed('0255-fish-and-chips.yaml');
      await _type(db, r, 3, 13.38);
      expect(await _grams(db, r, [2, 10, 7]), {
        2: '50.18',
        10: '80.28',
        7: '2.84',
      });
    },
  );
  test(
    "(a) a typed coat is still a coat on the fried food: 0304's frying oil "
    '|8 keeps its grams and its note (the country-fried steak record) with '
    'the flour |0 typed 50 g',
    () async {
      final (db, _, r) = await d.computed('0304-chicken-fried-steaks.yaml');
      final oil = await _basis(db, r, 8);
      final grams = await _grams(db, r, [8]);
      await _type(db, r, 0, 50);
      expect(await _basis(db, r, 8), oil);
      expect(await _grams(db, r, [8]), grams);
      expect(oil, isNot(contains('no record for beef')));
    },
  );
  test(
    '(i) the flour line is the flour whatever record a person picks for it: '
    'on "Wheat flours, bread" (168913, no "Flour," name) 0304\'s salt |1 '
    "keeps the flour's share (before: 0 g) and follows typed grams; 0416's "
    'typed flour |3 leaves the crumb station |0, |1 and |2 alone, and typed '
    'panko |0 leaves the flour',
    () async {
      Future<void> bread(SaltDatabase db, Recipe r, int position) =>
          applyMatchOverride(db, _fx, r, position, {
            'raw': nutritionLines(r)[position].raw,
            'fdc_id': 168913,
          });
      final (db, _, r) = await d.computed('0304-chicken-fried-steaks.yaml');
      await bread(db, r, 0);
      expect(await _grams(db, r, [0, 1, 2]), {
        0: '103.07',
        1: '7.54',
        2: '0.06',
      });
      await _type(db, r, 0, 51.06);
      expect(await _grams(db, r, [1, 2]), {1: '3.74', 2: '0.03'});
      const file = '0416-lighter-chicken-parmesan.yaml';
      final (db2, _, r2) = await d.computed(file);
      final crumbs = await _grams(db2, r2, [0, 1, 2]);
      await bread(db2, r2, 3);
      final flour = await _grams(db2, r2, [3, 4, 5]);
      expect(flour, {3: '31.22', 4: '2.12', 5: '8.22'});
      expect(await _grams(db2, r2, [0, 1, 2]), crumbs);
      await _type(db2, r2, 0, 28.77);
      expect(await _grams(db2, r2, [3, 4, 5]), flour);
      await _type(db2, r2, 3, 15.46);
      expect(await _grams(db2, r2, [1, 2]), {1: '4.54', 2: '9.19'});
    },
  );
}

void main() {
  group(
    'v144 lane B: what is mixed into a breading follows typed grams',
    skip: skipIfNoCorpus,
    _rules,
  );
}
