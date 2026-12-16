// Matcher v142, lane B (2026-12-11): salt nobody reads — the amount-less
// seasoning salt line's prints a guard left unread (engine.dart
// `_saltOrphansOf`, `_saltNamedElsewhere` / `_saltLinesOf` /
// `_potSaltPrint`, `_saltPrintRead`'s coat arm / `_holdsCoat`,
// `measuredStepSalt`, `_m52Plan`'s dip arm / `_dipSaltGrams`).
//   B1 a print in a step NO salt line has in scope is read by the one
//      amount-less seasoning salt line whose group no step carries — now
//      also BESIDE a salt line that carries its own amount; a print there
//      that is an amount line's ("of the salt", "remaining … salt", or
//      exactly the amount of an amount line no step carries) is refused.
//   B2 the pasta pot's own salt line (an amount, all of it in drained
//      cooking water) is no "other salt line" for guard (i); a print of
//      exactly its amount stays its own.
//   B3 a coat station drops its salt only where the recipe HOLDS a coat (a
//      non-salt line read as `coating`); a coat counted whole keeps it.
//   B4 the owner's ruling 4 of 2026-12-11, "The same share as the eggs":
//      the salt whisked into a coat's egg dip counts at the share the
//      dip's other lines get; the line's other prints count in full. No
//      new figure, no new note.
// Every valid input is a real corpus recipe on the recorded fixtures
// (173468 "Salt, table": 6.0133 g a table-salt teaspoon, 3.00 g kosher).
// The synthesized inputs are negative paths no corpus recipe prints (an
// orphan print that is an amount line's share or amount). Corpus-backed:
// every corpus read sits inside a test body; the groups skip without
// SALT_CORPUS_DIR.
// ignore_for_file: lines_longer_than_80_chars
import 'dart:convert';

import 'package:salt_server/src/db/salt_database.dart';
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

/// The engine's reading of [r]'s line at [position] on [salt]: `rule` (the
/// 0 g seasoning rule row) or "<grams to 3> <basis> | <flag>".
String _reading(Recipe r, int position, FdcFood salt) {
  final line = nutritionLines(r)[position];
  final n = normalizeItem(lineItemOf(line));
  if (!measuredStepSalt(r, line, n)) {
    return 'rule';
  }
  final g = stepAmountGrams(r, line, salt, n)!;
  return '${g.grams.toStringAsFixed(3)} ${g.basis} | ${m50FlagOf(r, line)}';
}

/// Each (recipe, position, want).
Future<void> _expectReadings(List<(Recipe, int, String)> rows) async {
  final salt = (await _fx.food(173468))!;
  for (final (r, position, want) in rows) {
    expect(_reading(r, position, salt), want, reason: '${r.slug}|$position');
  }
}

/// Each (file, position, want) on its whole corpus recipe.
Future<void> _expectCorpus(List<(String, int, String)> rows) =>
    _expectReadings([
      for (final (file, position, want) in rows)
        (loadCorpusRecipe(file), position, want),
    ]);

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

const _potPie = '0098-chicken-pot-pie-with-savory-crumble-topping.yaml';
const _roastBeef =
    '0216-roast-beef-tenderloin-with-caramelized-onion-and-mushroom-stuffing.yaml';
const _gnocchi = '0365-potato-gnocchi-with-browned-butter-and-sage-sauce.yaml';
const _manicotti = '0368-baked-manicotti.yaml';
const _lasagna = '0373-vegetable-lasagna.yaml';
const _meatballs = '0357-spaghetti-and-meatballs.yaml';
const _crowd = '0358-classic-spaghetti-and-meatballs-for-a-crowd.yaml';
const _horseradish = '0215-horseradish-crusted-beef-tenderloin.yaml';
const _baja = '1093-vegan-baja-style-cauliflower-tacos.yaml';
const _katsu = '0115-chicken-katsu-crispy-pan-fried-chicken-cutlets.yaml';
const _almond = '0042-almond-crusted-chicken-with-wilted-spinach-salad.yaml';

/// The row as (status, record, grams 2 dp, source, hold).
(String, int?, String?, String?, String?) _row(IngredientMatchRow m) =>
    (m.status, m.fdcId, m.grams?.toStringAsFixed(2), m.gramSource, m.hold);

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

void _b4() {
  // (file, the salt line, its grams, the dip's eggs line, their grams, the
  // label's sodium a serving on the fixtures).
  for (final (file, salt, grams, eggs, eggGrams, sodium) in [
    // "Whisk eggs and 1 teaspoon salt" (6.0133 g) at the eggs' 53.35 of
    // 100 g.
    (_katsu, 2, '3.21', 1, '53.35', 574.45),
    // The dip's "½ teaspoon salt" (3.0066 g) at the eggs' 39.11 of 100 g,
    // plus the salad's "¼ teaspoon salt" (1.5033 g, eaten whole).
    (_almond, 1, '2.68', 4, '39.11', 473.23),
  ]) {
    test('B4: $file|$salt — the engine row, a Confirm, a pick then a '
        'Confirm, a skip then un-skip and the GET tell $grams g', () async {
      final (db, _, r) = await d.computed(file);
      final raw = nutritionLines(r)[salt].raw;
      final engine = ('auto', 173468, grams, 'discarded', null);
      expect(_row(d.rowOf(db, r, salt)), engine);
      // The eggs keep their share: the salt never shares W with them.
      expect(
        _row(d.rowOf(db, r, eggs)),
        ('auto', 748967, eggGrams, 'discarded', null),
      );
      expect(_sodium(db, r), sodium);
      // No new note: the salt's basis carries the eggs' dip flag.
      final m = await _match(db, r, salt);
      final e = await _match(db, r, eggs);
      expect(m['hold_note'], isNull);
      expect(
        (m['gram_basis']! as String).split(' · ').last,
        (e['gram_basis']! as String).split(' · ').last,
      );
      await applyMatchOverride(db, _fx, r, salt, {
        'raw': raw,
        'confirmed': true,
      });
      expect(
        _row(d.rowOf(db, r, salt)),
        ('confirmed', 173468, grams, 'discarded', null),
      );
      final (db2, _, r2) = await d.computed(file);
      await applyMatchOverride(db2, _fx, r2, salt, {
        'raw': raw,
        'fdc_id': 173468,
      });
      expect(
        _row(d.rowOf(db2, r2, salt)),
        ('overridden', 173468, grams, 'discarded', null),
      );
      await applyMatchOverride(db2, _fx, r2, salt, {
        'raw': raw,
        'confirmed': true,
      });
      expect(
        _row(d.rowOf(db2, r2, salt)),
        ('confirmed', 173468, grams, 'discarded', null),
      );
      expect(_row(d.rowOf(db2, r2, eggs)).$3, eggGrams);
      final (db3, _, r3) = await d.computed(file);
      await applyMatchOverride(db3, _fx, r3, salt, {
        'raw': raw,
        'skipped': true,
      });
      await applyMatchOverride(db3, _fx, r3, salt, {
        'raw': raw,
        'skipped': false,
      });
      expect(_row(d.rowOf(db3, r3, salt)), engine);
      expect((await _match(db3, r3, salt))['grams'], m['grams']);
    });
  }
  test("B4 neighbours: a dip line whose one print is a held coat's, and a "
      'pepper line, stay the rule row (since v143, 2026-12-15: the dip '
      "line's station print is read)", () async {
    await _expectCorpus([
      // "Combine the flour, 1 teaspoon salt … and whisk the eggs and milk
      // together": the flour's station, held — dropped before the dip.
      // RE-PIN (since v143, 2026-12-15, lane S, the owner's ruling "The
      // flour's share"): the flour's station no longer drops its print —
      // the engine reads it, and the coat plan counts it at the flour's
      // share, never the dip's (nutrition_v143_s_test.dart: 1.15 g) (was
      // 'rule').
      (
        '0420-chicken-francese.yaml',
        8,
        '6.013 from step 4: 1 teaspoon (no amount on the line) | approximate (the steps leave an excess of it in the bowl — how much is eaten is not written)',
      ),
      ('0206-crunchy-baked-pork-chops.yaml', 6, 'rule'),
    ]);
  });
}

void _b1() {
  test('B1: the six orphan readers beside a salt line with an amount', () async {
    await _expectCorpus([
      (
        _potPie,
        6,
        '1.503 from step 3: ¼ teaspoon (no amount on the line) | null',
      ),
      (
        _roastBeef,
        9,
        '9.020 from step 3: 1½ teaspoons (no amount on the line) | null',
      ),
      (
        _gnocchi,
        3,
        '6.013 from step 3: 1 teaspoon (no amount on the line) · not counted: 1 tablespoon the steps drain off or discard | null',
      ),
      (
        _manicotti,
        4,
        '3.007 from step 2: ½ teaspoon (no amount on the line) | null',
      ),
      (
        _lasagna,
        14,
        '3.750 from steps 3, 4: 1 teaspoon + ¼ teaspoon (no amount on the line) | null',
      ),
      (
        _meatballs,
        15,
        '0.564 from step 5: 1 tablespoon (no amount on the line) | approximate (1 tablespoon counted at ½ cup of 4 quarts, the part of its cooking liquid the steps keep)',
      ),
    ]);
  });
  test(
    "B1 negatives: an orphan print that is the amount line's — its share "
    'or its exact amount — stays unread (synthesized from pot-pie step 3)',
    () async {
      final rows = <(Recipe, int, String)>[
        for (final to in [
          // The amount line "¾ teaspoon table salt" (CRUMBLE TOPPING, a group
          // no step carries) printed exactly.
          '¾ teaspoon salt',
          '¼ teaspoon of the salt',
          'remaining ¼ teaspoon salt',
        ])
          (
            _editStep(_potPie, 2, (t) => t.replaceFirst('¼ teaspoon salt', to)),
            6,
            'rule',
          ),
      ];
      await _expectReadings(rows);
    },
  );
  test('B1 neighbours: a reader with its group carried and a whole-amount line '
      'do not move', () async {
    await _expectCorpus([
      (
        '0156-old-fashioned-stuffed-turkey.yaml',
        8,
        '6.000 from step 3: 2 teaspoons (no amount on the line) | null',
      ),
      (
        '0284-brazilian-shrimp-and-fish-stew-moqueca.yaml',
        8,
        '9.020 from steps 2, 4: ½ teaspoon + ½ teaspoon + ½ teaspoon (no amount on the line) | null',
      ),
    ]);
  });
}

void _b2() {
  test(
    "B2: crowd|21 reads its sauce step beside the pasta pot's own line",
    () async {
      await _expectCorpus([
        (
          _crowd,
          21,
          '9.020 from step 4: 1½ teaspoons (no amount on the line) | null',
        ),
      ]);
    },
  );
  test("B2 negative: a print of exactly the pot line's amount stays the "
      "pot's (synthesized from crowd step 4)", () async {
    await _expectReadings([
      (
        _editStep(
          _crowd,
          3,
          (t) => t.replaceFirst('1½ teaspoons salt', '2 tablespoons salt'),
        ),
        21,
        'rule',
      ),
    ]);
  });
  test(
    "B2 neighbours: guard (i)'s other refusals stay the rule row",
    () async {
      await _expectCorpus([
        ('0407-eggplant-parmesan.yaml', 4, 'rule'),
        ('0220-fennel-coriander-top-sirloin-roast.yaml', 10, 'rule'),
        (
          '1190-ricotta-calzones-with-sausage-and-broccoli-rabe.yaml',
          18,
          'rule',
        ),
      ]);
    },
  );
}

void _b3() {
  test('B3: a coat counted whole keeps its salt', () async {
    await _expectCorpus([
      (
        _horseradish,
        1,
        '9.750 from steps 1, 2: 1 tablespoon + ¼ teaspoon (no amount on the line) | null',
      ),
      (
        _baja,
        5,
        '7.517 from steps 1, 2: ¼ teaspoon + 1 teaspoon (no amount on the line) | null',
      ),
    ]);
  });
  test(
    'B3 neighbours: a held coat still drops its salt (since v143, '
    "2026-12-15: its station's salt is read, the batter's too)",
    () async {
      await _expectCorpus([
        // RE-PIN (since v143, 2026-12-15, lane S, the owner's ruling "The
        // flour's share"): a held coat's station salt is no longer dropped —
        // the engine reads it, and the coat plan counts it at its crumbs' or
        // flour's share (nutrition_v143_s_test.dart: 2.20 and 7.87 g) (was
        // 1.500 with "not counted: ½ teaspoon …", and 'rule'); fish-and-
        // chips|7's batter line stays the rule row.
        (
          '0117-nut-crusted-chicken-breasts-with-lemon-and-thyme.yaml',
          1,
          '3.000 from steps 1, 2: ½ teaspoon + ½ teaspoon (no amount on the line) | null',
        ),
        (
          '0416-lighter-chicken-parmesan.yaml',
          5,
          '18.040 from step 2: 1 tablespoon (no amount on the line) | null',
        ),
        // RE-PIN (since v143, 2026-12-15, lane X, the same ruling): the
        // batter left in the bowl no longer keeps fish-and-chips|7 the rule
        // row — its coat-station print is read, and the coat plan counts it
        // at the batter's one f (nutrition_v143_x_test.dart: 5.68 g); the
        // flag is the engine's existing bowl flag, which the plan's coat row
        // replaces (was 'rule').
        (
          '0255-fish-and-chips.yaml',
          7,
          '12.027 from step 2: 2 teaspoons (no amount on the line) | approximate (the steps leave an excess of it in the bowl — how much is eaten is not written)',
        ),
      ]);
    },
  );
}

void main() {
  group('v142 lane B: salt nobody reads', skip: skipIfNoCorpus, () {
    _b1();
    _b2();
    _b3();
    _b4();
  });
}
