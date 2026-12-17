// Matcher v148 (2026-12-16): a person's skip removes only its own line,
// everywhere — the owner's rulings of that day, "Only remove the eggs" and
// "Only remove that line" (v146 built them for the coat, dip and batter
// lines, the frying oil, the pan fat and the strained solid). v148 reads
// EVERY skipped row as the row it was at the door of the plan (engine.dart
// `_m52Plan`: `stored`, `at`, `_unskipped`), so a skip of the FOOD the plan
// measures on moves no other line either: the coated food (the coat's
// budget), the fried food (the frying oil's uptake), the browned food (the
// browning fat, a strained one too) and a shallow fry's pieces. The one
// exception stays: what is mixed only into a skipped flour or crumb line
// drops to 0 g. Typed grams on a coat line, then a skip of it, keep the
// typed share (`_unskipped`: a typed row reads `overridden`).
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
import 'nutrition_writepath_test.dart' as wp;
import 'support/corpus.dart';
import 'support/fdc_fixtures.dart';

final _fx = FixtureProvider(pending: pendingSearches);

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
    db.nutritionFor(r.id)?.caloriesPerServing;

/// Skips line [p] of [r] alone: every other line keeps its grams (those in
/// [mixed] drop to 0), on the GET after the PUT and after a recompute, the
/// stored rows as the GET reads them; the label never rises; the un-skip
/// gives every line and the label back.
Future<void> _skipAlone(
  SaltDatabase db,
  Recipe r,
  int p, {
  List<int> mixed = const [],
}) async {
  final before = await _seen(db, r);
  final kcal = _kcal(db, r);
  await _put(db, r, p, {'skipped': true});
  for (final when in ['the skip', 'a recompute']) {
    final after = await _seen(db, r);
    for (final i in before.keys) {
      if (i == p) {
        continue;
      }
      expect(
        after[i]!.$1,
        mixed.contains(i) ? 0 : before[i]!.$1,
        reason: '|$p skipped, |$i after $when',
      );
      final row = db.ingredientMatchesFor(r.id).where((m) => m.position == i);
      if (row.isNotEmpty && row.single.status != 'skipped') {
        expect(row.single.grams, after[i]!.$1, reason: '|$i stored, $when');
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

void _food() {
  // (file, the line skipped, what the steps mix only into it) — the reader
  // the skipped food fed before v148, and what v146 gave (the probe of
  // 2026-12-16 on the replayed library).
  for (final (file, p, mixed, why) in [
    // The coated food: the coat's budget (v146: the coat lines no grams,
    // the frying oil 53.02 → 0 g).
    ('0116-chicken-schnitzel.yaml', 4, <int>[], 'the coated chicken'),
    // The coated food, its crumbs' add-ins (v146: the add-ins whole).
    ('0206-crunchy-baked-pork-chops.yaml', 1, <int>[], 'the coated chops'),
    // A batter left in the bowl and the oil the shrimp take up (v146: the
    // batter whole, the oil 104.64 → 0 g).
    ('0511-shrimp-tempura.yaml', 1, <int>[], 'the battered shrimp'),
    // The fried food alone (v146: the oil 111.6 → 0 g, the bacon fat
    // 3.31 → 0 g).
    ('0316-classic-french-fries.yaml', 0, <int>[], 'the fried potatoes'),
    // The browned food (v146: the oil 4.84 → 14.0 g, counted whole).
    ('0002-classic-chicken-noodle-soup.yaml', 1, <int>[], 'the browned bird'),
    // The browned food beside a strained one (v146: 6.72 → 6.89 g, sized
    // on the strained ground chicken).
    (
      '0002-hearty-chicken-noodle-soup.yaml',
      9,
      <int>[],
      'the browned breasts',
    ),
    // A shallow fry's piece (v146: the oil 10.02 → 4.85 g).
    ('0357-spaghetti-and-meatballs.yaml', 2, <int>[], 'a meatball piece'),
    // The raw mix of a fried product no line names (v146: the oil 92.1 →
    // 43.03 g).
    ('0570-falafel.yaml', 0, <int>[], 'the chickpeas of the fried mix'),
    // A cut dough's mix (v146: the oil 139.5 → 69.91 g).
    ('1105-yeasted-doughnuts.yaml', 0, <int>[], 'the flour of the cut dough'),
    // The ruled exception (the owner's "Drop to 0 too", v143): what the
    // steps mix only into the skipped crumbs drops to 0 g.
    (
      '0206-crunchy-baked-pork-chops.yaml',
      2,
      [0, 3, 4, 5, 7, 8, 9],
      'the crumbs (the exception)',
    ),
  ]) {
    test(
      '$file|$p ($why) skipped: no other line moves'
      '${mixed.isEmpty ? '' : ' but $mixed, 0 g'}; never raises the '
      'label; after a recompute too; the un-skip gives it all back',
      () async {
        final (db, _, r) = await d.computed(file);
        await _skipAlone(db, r, p, mixed: mixed);
      },
    );
  }
}

void _typedThenSkipped() {
  // (file, the line, the grams typed on it, then skipped): every other line
  // keeps what it counted with the typed grams. A skip clears a row's hold
  // but not its typed grams, so the plan reads the typed row as a typed coat
  // line (its station's share) or a typed frying oil (its part of the
  // uptake).
  for (final (file, p, grams) in [
    ('0114-breaded-chicken-cutlets.yaml', 3, 20),
    // Two oils of one fry: the bacon fat beside the peanut oil.
    ('0316-classic-french-fries.yaml', 2, 20),
  ]) {
    test('$file|$p: $grams g typed, then the line skipped — every other '
        'line keeps what it counted with the typed grams, after a '
        'recompute too', () async {
      final (db, _, r) = await d.computed(file);
      await _put(db, r, p, {'grams': grams});
      final typed = await _seen(db, r);
      await _put(db, r, p, {'skipped': true});
      for (final when in ['the skip', 'a recompute']) {
        final after = await _seen(db, r);
        for (final i in typed.keys) {
          if (i != p) {
            expect(after[i]!.$1, typed[i]!.$1, reason: '|$i after $when');
          }
        }
        recomputeTotals(db, r);
      }
    });
  }
}

void _key() {
  // The plan's key ([m52KeyOf]) keys apart two row lists whose plans differ.
  test('0206-crunchy-baked-pork-chops: its rows and the same rows with the '
      'crumbs |2 skipped key apart (the add-ins mixed into the crumbs drop '
      'to 0 g)', () async {
    final (db, _, r) = await d.computed('0206-crunchy-baked-pork-chops.yaml');
    final rows = db.ingredientMatchesFor(r.id);
    expect(
      m52KeyOf(r, rows),
      isNot(
        m52KeyOf(r, [
          for (final m in rows)
            m.position == 2 ? m.copyWith(status: 'skipped') : m,
        ]),
      ),
    );
  });
  test('0672-buffalo-cauliflower-bites with the cauliflower |10 skipped: '
      'the plan still reads it as the fried food, so the batter rows its '
      "oil is sized by key too — the cornstarch |5's grams halved (STATED: "
      'one real row changed) keys apart', () async {
    final (db, _, r) = await d.computed(
      '0672-buffalo-cauliflower-bites.yaml',
    );
    final skipped = [
      for (final m in db.ingredientMatchesFor(r.id))
        m.position == 10 ? m.copyWith(status: 'skipped') : m,
    ];
    expect(
      m52KeyOf(r, skipped, fryer: true),
      isNot(
        m52KeyOf(r, fryer: true, [
          for (final m in skipped)
            m.position == 5 ? m.copyWith(grams: m.grams! / 2) : m,
        ]),
      ),
    );
  });
}

void _strained() {
  test('restaurant-style-herb-sauce#Sauce Base|5 (the strained beef, 0 g) '
      'skipped: the oil keeps the film the beef sized, 3.45 g (v146: back '
      'to the whole 14.00 g)', () async {
    final db = wp.tempDb();
    final host = loadCorpusRecipe(
      '0184-restaurant-style-herb-sauce-for-pan-seared-steaks.yaml',
    );
    wp.saveRecipe(db, host);
    final stored = db.recipeByIdOrSlug(host.id)!.recipe;
    for (final key in sectionChildKeysOf(db, stored, ResolverMemo(db))) {
      await matchAndCompute(db, _fx, nutritionRecipeOf(db, key)!.recipe);
    }
    final base = nutritionRecipeOf(db, '${host.id}#Sauce Base')!.recipe;
    expect((await _seen(db, base))[4]!.$1, 3.45);
    await _skipAlone(db, base, 5);
  });
}

void main() {
  group(
    'v148: a skip of the food the plan measures on moves no other line',
    skip: skipIfNoCorpus,
    () {
      _food();
      _typedThenSkipped();
      _strained();
      _key();
    },
  );
}
