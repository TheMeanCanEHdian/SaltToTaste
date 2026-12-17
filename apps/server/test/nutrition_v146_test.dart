// Matcher v146 (2026-12-16): the owner's four rulings of that day.
//   Q1 "Same as the eggs": a frying oil's part beaten into the egg dip ("Beat
//      the eggs with 1 tablespoon of the oil", 0114, 0118, 0233) is a line of
//      the dip — it shares W with the eggs and counts at their share, beside
//      the oil the fried food absorbs.
//   Q3 "Name the dip": that row's note.
//   Q2 "Only remove the eggs": a skipped dip line sizes the dip as the row it
//      was, so every other line counts what it counted before the skip.
//   Q4 "Only remove that line": so does a skipped coat or batter line, a
//      frying oil, a pan fat, a strained solid; what is mixed only into a
//      skipped flour or crumb line still drops to 0.
// And grams typed on a frying oil, a pan fat or a strained solid are that
// line's own: no other line moves.
// (engine.dart `_m52Plan`: `oilInDip`, `unskipped`; `_fatPlace`;
// `_m52RowKey`.)
// Every valid input is a real corpus recipe on the recorded fixtures.
// Corpus-backed: every corpus read sits inside a test body; the group skips
// without SALT_CORPUS_DIR.
// ignore_for_file: lines_longer_than_80_chars
import 'package:salt_server/src/db/salt_database.dart';
import 'package:salt_server/src/handlers/nutrition_handlers.dart';
import 'package:salt_server/src/nutrition/engine.dart';
import 'package:salt_shared/salt_shared.dart';
import 'package:test/test.dart';

import 'nutrition_v25_decided_test.dart' as d;
import 'support/corpus.dart';
import 'support/fdc_fixtures.dart';

final _fx = FixtureProvider(pending: pendingSearches);

const _oilNote =
    'discarded in cooking — only the dip on the food and the oil the fried '
    'food absorbs counted · approximation (frying oil absorbed: 6.68 % of ';

Future<void> _put(SaltDatabase db, Recipe r, int p, Map<String, Object> b) =>
    applyMatchOverride(db, _fx, r, p, {'raw': nutritionLines(r)[p].raw, ...b});

/// What the matches GET shows of every line: grams and note, by position.
Future<Map<int, (num?, String?)>> _seen(SaltDatabase db, Recipe r) async {
  final body = await matchesBody(db, _fx, r);
  return {
    for (final item in (body['items']! as List).cast<Map<String, Object?>>())
      item['position']! as int: switch (item['match']) {
        final Map<String, Object?> m => (
          m['grams'] as num?,
          m['gram_basis'] as String?,
        ),
        _ => (null, null),
      },
  };
}

double? _kcal(SaltDatabase db, Recipe r) =>
    db.nutritionFor(r.id)!.caloriesPerServing;

void _oil() {
  // (file, eggs, oil, their grams, kcal a serving). f = W / (100 g of eggs +
  // the tablespoon); the oil = f × the tablespoon + the uptake. Before: the
  // eggs alone shared W and the tablespoon counted whole. (The library's own
  // records: 339.61, 640.84, 345.48.)
  for (final (file, eggs, oil, eggGrams, oilGrams, kcal) in [
    ('0114-breaded-chicken-cutlets.yaml', 4, 5, 36.77, 46.81, 339.29),
    (
      '0118-stuffed-chicken-cutlets-with-ham-and-cheddar.yaml',
      11,
      12,
      77.78,
      52.55,
      640.52,
    ),
    (
      '0233-pork-schnitzel-breaded-pork-cutlets.yaml',
      2,
      3,
      33.43,
      42.56,
      345.48,
    ),
  ]) {
    test("Q1, Q3 $file: the tablespoon of |$oil is the dip's — eggs $eggGrams "
        'g, oil $oilGrams g under the new note; a Confirm of the oil agrees; '
        'the eggs skipped leave it', () async {
      final (db, _, r) = await d.computed(file);
      final seen = await _seen(db, r);
      expect(d.rowOf(db, r, eggs).grams, eggGrams);
      expect(d.rowOf(db, r, oil).grams, oilGrams);
      expect(seen[eggs]!.$1, eggGrams);
      expect(seen[oil]!.$1, oilGrams);
      expect(seen[oil]!.$2, startsWith(_oilNote));
      expect(_kcal(db, r), kcal);
      await _put(db, r, oil, {'confirmed': true});
      expect((await _seen(db, r))[oil], seen[oil]);
      expect(_kcal(db, r), kcal);
      await _put(db, r, eggs, {'skipped': true});
      expect((await _seen(db, r))[oil], seen[oil]);
    });
  }
  test("Q1 0114: 50 g typed on the eggs of 100 set the tablespoon's share "
      'too; the oil skipped leaves the eggs', () async {
    final (db, _, r) = await d.computed('0114-breaded-chicken-cutlets.yaml');
    const uptake = 46.81 - .3677 * 14;
    await _put(db, r, 4, {'grams': 50});
    expect(d.rowOf(db, r, 5).grams, closeTo(uptake + .5 * 14, .02));
    final (db2, _, r2) = await d.computed('0114-breaded-chicken-cutlets.yaml');
    await _put(db2, r2, 5, {'skipped': true});
    expect(d.rowOf(db2, r2, 4).grams, 36.77);
  });
}

void _skips() {
  // (file, the lines skipped one at a time, per line the lines mixed only
  // into it — 0 then).
  for (final (file, lines) in [
    (
      '0254-crunchy-oven-fried-fish.yaml',
      {
        0: [1, 2, 3, 4],
        5: <int>[],
        6: <int>[],
        7: <int>[],
        8: <int>[],
      },
    ),
    (
      '0114-breaded-chicken-cutlets.yaml',
      {2: <int>[], 3: <int>[], 4: <int>[]},
    ),
    (
      '0150-oven-fried-chicken.yaml',
      {
        8: [7],
        9: <int>[],
        10: <int>[],
        12: <int>[],
      },
    ),
    // FNDDS 2706442's two budgets; |4 and |5 are mixed into the flour.
    (
      '0416-lighter-chicken-parmesan.yaml',
      {
        2: <int>[],
        3: [4, 5],
        6: <int>[],
      },
    ),
    // A batter left in the bowl.
    (
      '0511-shrimp-tempura.yaml',
      {2: <int>[], 3: <int>[], 4: <int>[], 6: <int>[]},
    ),
    // A batter whose starch sizes the oil its cauliflower takes up.
    ('0672-buffalo-cauliflower-bites.yaml', {5: <int>[], 6: <int>[]}),
    // The oil a wash with no coat line is shallow-fried in.
    ('0415-best-chicken-parmesan.yaml', {19: <int>[]}),
    // Two fats of one pan, two oils of one fry: each keeps its own part.
    ('0420-chicken-francese.yaml', {12: <int>[], 13: <int>[]}),
    ('1133-chicken-francese.yaml', {8: <int>[], 9: <int>[]}),
    // The oil a cut dough is fried in: the dough stays cut.
    ('1105-yeasted-doughnuts.yaml', {7: <int>[]}),
    // Two solids strained out together and kept in part.
    (
      '0659-grilled-potatoes-with-garlic-and-rosemary.yaml',
      {1: <int>[], 2: <int>[]},
    ),
  ]) {
    test(
      'Q2, Q4 $file: a skip of one of ${lines.keys.toList()} moves no other '
      'line (what is mixed only into it: 0 g) and never raises the label; '
      'after a job too; an un-skip gives every line back',
      () async {
        for (final MapEntry(key: p, value: mixed) in lines.entries) {
          final (db, _, r) = await d.computed(file);
          final before = await _seen(db, r);
          // Null for 0416: its sauce, a recipe of its own, is not computed here.
          final kcal = _kcal(db, r);
          await _put(db, r, p, {'skipped': true});
          for (final when in ['the skip', 'a recompute']) {
            final after = await _seen(db, r);
            for (final i in before.keys) {
              if (i != p) {
                expect(
                  after[i]!.$1,
                  mixed.contains(i) ? 0 : before[i]!.$1,
                  reason: '|$p skipped, |$i after $when',
                );
              }
            }
            expect(
              _kcal(db, r) ?? 0,
              lessThanOrEqualTo(kcal ?? 0),
              reason: '|$p after $when',
            );
            recomputeTotals(db, r);
          }
          await _put(db, r, p, {'skipped': false});
          expect(await _seen(db, r), before, reason: '|$p un-skipped');
          expect(_kcal(db, r), kcal, reason: '|$p un-skipped');
        }
      },
    );
  }
  test("Q2 0254: the eggs' 50 g typed, then the eggs skipped — the mixture "
      'stays at the typed share; every line of the mixture skipped, the flour '
      "whisked into it stays at the dip's share", () async {
    final (db, _, r) = await d.computed('0254-crunchy-oven-fried-fish.yaml');
    await _put(db, r, 6, {'grams': 50});
    final typed = await _seen(db, r);
    await _put(db, r, 6, {'skipped': true});
    final after = await _seen(db, r);
    for (final p in [0, 5, 7, 8, 9, 10]) {
      expect(after[p], typed[p], reason: '|$p');
    }
    final (db2, _, r2) = await d.computed('0254-crunchy-oven-fried-fish.yaml');
    final flour = d.rowOf(db2, r2, 5).grams;
    for (var p = 6; p <= 10; p++) {
      await _put(db2, r2, p, {'skipped': true});
    }
    expect(d.rowOf(db2, r2, 5).grams, flour);
  });
}

void _typed() {
  for (final (file, lines) in [
    ('0415-best-chicken-parmesan.yaml', [19]),
    ('0420-chicken-francese.yaml', [12, 13]),
    ('1133-chicken-francese.yaml', [8, 9]),
    ('0316-classic-french-fries.yaml', [1, 2]),
    ('1105-yeasted-doughnuts.yaml', [7]),
    ('0659-grilled-potatoes-with-garlic-and-rosemary.yaml', [1, 2]),
  ]) {
    test('$file: twice its grams typed on one of $lines moves no other line, '
        'after a job too', () async {
      for (final p in lines) {
        final (db, _, r) = await d.computed(file);
        final before = await _seen(db, r);
        final grams = 2 * before[p]!.$1!;
        await _put(db, r, p, {'grams': grams});
        for (final when in ['the PUT', 'a recompute']) {
          final after = await _seen(db, r);
          expect(after[p]!.$1, grams, reason: '|$p after $when');
          for (final i in before.keys) {
            if (i != p) {
              expect(
                after[i],
                before[i],
                reason: '|$p typed, |$i after $when',
              );
            }
          }
          recomputeTotals(db, r);
        }
      }
    });
  }
}

void main() {
  group(
    'v146: oil beaten into the eggs, and a skip removes its own line',
    skip: skipIfNoCorpus,
    () {
      _oil();
      _skips();
      _typed();
    },
  );
}
