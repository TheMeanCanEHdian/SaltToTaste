// Matcher v142, lane C (2026-12-11): three weights.
//   C1 (KNOWN-GAPS G16) a salted pot whose step says "(do not discard (the)
//      water)" ends at the next drain that reserves its water; where that
//      drain prints no volume, the kept part is the first "<volume> (of the)
//      reserved (…) water" after it (engine.dart `_keptShareAt`,
//      `_keptShareTablesOf`) — pasta-with-pesto-potatoes-and-green-beans|3.
//   C2 (KNOWN-GAPS G14) the ruled browning-fat plan where the browned meat
//      is strained out: with no browned row counted, the plan reads the
//      heaviest browned row the steps strain out (its engine row 0 g
//      `discarded`) at its own printed line weight; a person's typed grams
//      on that row do not size it (engine.dart `_browningFatPlan`) —
//      restaurant-style-herb-sauce-for-pan-seared-steaks#Sauce Base|4.
//   C3 the owner's ruling 5 of 2026-12-11, "The app's rustic slice, 50 g":
//      a rustic bread's slices the line prints thick, with no weight, take
//      the rustic slice (`_rusticBreadGrams`) instead of the record's "large
//      or thick slice" (grams.dart `_resolveGrams` 3a / 3a.5) —
//      hearty-tuscan-bean-stew|15.
// Every input is a real corpus recipe over the recorded real FDC answers
// (FixtureProvider), never the network. STATED: the fixtures do not record
// hearty-tuscan-bean-stew's record 2707598, so C3 drives `resolveGrams` on
// the real line and the real FNDDS record 2707614, which publishes the same
// sized slices (as nutrition_v134_w_test's U33). Corpus-backed: every corpus
// read sits inside a test body; the groups skip without SALT_CORPUS_DIR.
// ignore_for_file: lines_longer_than_80_chars
import 'dart:io';

import 'package:logging/logging.dart';
import 'package:salt_server/src/config.dart';
import 'package:salt_server/src/db/salt_database.dart';
import 'package:salt_server/src/handlers/nutrition_handlers.dart';
import 'package:salt_server/src/nutrition/engine.dart';
import 'package:salt_server/src/nutrition/grams.dart';
import 'package:salt_server/src/nutrition/matcher.dart';
import 'package:salt_server/src/nutrition/provider.dart';
import 'package:salt_shared/salt_shared.dart';
import 'package:test/test.dart';

import 'support/corpus.dart';
import 'support/fdc_fixtures.dart';

final _fx = FixtureProvider(pending: pendingSearches);

const _source = 'atk-tv-2023';
const _pesto = '0336-pasta-with-pesto-potatoes-and-green-beans.yaml';
const _smashed = '0692-smashed-potatoes.yaml';
const _alPastor = '0490-spicy-pork-tacos-al-pastor.yaml';
const _farfalle = '0335-farfalle-with-pesto.yaml';
const _herb = '0184-restaurant-style-herb-sauce-for-pan-seared-steaks.yaml';
const _hearty = '0002-hearty-chicken-noodle-soup.yaml';
const _stuffing =
    '0178-baked-bread-stuffing-with-sausage-dried-cherries-and-pecans.yaml';
const _tuscan = '0406-hearty-tuscan-bean-stew.yaml';
const _acquacotta = '0405-acquacotta-tuscan-white-bean-and-escarole-soup.yaml';
const _strata = '0743-breakfast-strata-with-spinach-and-gruyere.yaml';
const _drained = 'the steps drain off or discard';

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

/// [line]'s grams and basis on [food], as `resolveGrams` gives them.
String? _on(IngredientLine line, FdcFood? food) {
  final g = resolveGrams(
    amounts: line.amounts,
    food: food,
    normalizedItem: normalizeItem(lineItemOf(line)),
    raw: line.raw,
  );
  return g == null ? null : '${g.grams.toStringAsFixed(2)} ${g.basis}';
}

/// [file]'s line starting [raw] (main lines and sections).
IngredientLine _lineOf(String file, String raw) {
  final r = loadCorpusRecipe(file);
  return [
    for (final g in r.ingredients) ...g.items,
    for (final s in r.subsections)
      for (final g in s.ingredients ?? const <IngredientGroup>[]) ...g.items,
  ].firstWhere((l) => l.raw.startsWith(raw));
}

SaltDatabase _db() {
  final dir = Directory.systemTemp.createTempSync('salt-v142c-');
  final db = SaltDatabase.open(
    ServerConfig(
      dataDir: dir.path,
      logLevel: Level.WARNING,
      trustProxy: false,
    ).dbPath,
  )..upsertSource(slug: _source, name: 'ATK', type: 'epub');
  addTearDown(() {
    db.dispose();
    dir.deleteSync(recursive: true);
  });
  return db;
}

/// [r] stored and computed whole, its sections first.
Future<Recipe> _compute(SaltDatabase db, Recipe r) async {
  db.upsertRecipe(r, sourceSlug: _source, contentHash: contentHashOf(r));
  final stored = db.recipeByIdOrSlug(r.id)!.recipe;
  for (final key in sectionChildKeysOf(db, stored, ResolverMemo(db))) {
    expect(
      await matchAndCompute(db, _fx, nutritionRecipeOf(db, key)!.recipe),
      isNull,
    );
  }
  expect(await matchAndCompute(db, _fx, stored), isNull);
  return db.recipeByIdOrSlug(r.id)!.recipe;
}

/// The row of [id] at [position].
IngredientMatchRow _row(SaltDatabase db, String id, int position) =>
    db.ingredientMatchesFor(id).singleWhere((m) => m.position == position);

/// The matches GET's item at [position] of [r] (a section by its key).
Future<Map<String, Object?>> _item(
  SaltDatabase db,
  Recipe r,
  int position,
) async =>
    ((await matchesBody(db, _fx, r))['items']! as List)
            .cast<Map<String, Object?>>()
            .singleWhere((i) => i['position'] == position)['match']!
        as Map<String, Object?>;

void main() {
  group(
    'v142 lane C1: "(Do not discard water.)" — the pot ends at the '
    'drain that reserves its water',
    skip: skipIfNoCorpus,
    () {
      test("pasta-with-pesto-potatoes-and-green-beans|3: step 2's 1 tablespoon "
          'counts at the "1¼ cups reserved cooking water" of its 3 quarts '
          "(base: 3.007 g, step 4's ½ teaspoon only — the pot ended at step "
          "3's green-bean drain)", () async {
        final salt = (await _fx.food(173468))!;
        expect(
          _reading(loadCorpusRecipe(_pesto), 3, salt),
          '4.886 from steps 2, 4: 1 tablespoon + ½ teaspoon (no amount on the '
          'line) · not counted: ¼ teaspoon $_drained | '
          '${keptShareFlag('1 tablespoon', '1¼ cups', '3 quarts')}',
        );
      });
      test('the neighbours that must not move: smashed-potatoes|1 (no pot '
          'volume printed), spicy-pork-tacos-al-pastor|5 (a kept sauce, ruled), '
          'farfalle-with-pesto|5 (a kept volume at the drain)', () async {
        final salt = (await _fx.food(173468))!;
        for (final (file, position, want) in [
          (
            _smashed,
            1,
            '3.007 from step 2: ½ teaspoon (no amount on the line) · not counted: 1 teaspoon $_drained | null',
          ),
          (_alPastor, 5, 'rule'),
          (
            _farfalle,
            5,
            '3.570 from steps 3, 4: ½ teaspoon + 1 tablespoon (no amount on the line) | ${keptShareFlag('1 tablespoon', '½ cup', '4 quarts')}',
          ),
        ]) {
          expect(
            _reading(loadCorpusRecipe(file), position, salt),
            want,
            reason: '$file|$position',
          );
        }
      });
    },
  );

  group(
    'v142 lane C2: the browning-fat plan where the browned meat is '
    'strained out',
    skip: skipIfNoCorpus,
    () {
      test(
        'restaurant-style-herb-sauce#Sauce Base|4 "1 tablespoon vegetable '
        'oil": the film the 8 ounces of browned (then strained) beef keep — '
        '2 / 131.62 × 226.80 = 3.45 g `discarded` (base: 14.00 g `portion`); '
        'Sauce Base 445.94 → 350.99 kcal, the host 107.46 → 95.59 a serving',
        () async {
          final db = _db();
          final host = await _compute(db, loadCorpusRecipe(_herb));
          final key = '${host.id}#Sauce Base';
          final base = nutritionRecipeOf(db, key)!.recipe;
          final oil = _row(db, key, 4);
          expect(
            (oil.grams?.toStringAsFixed(2), oil.gramSource),
            (
              '3.45',
              'discarded',
            ),
          );
          expect(
            (await _item(db, base, 4))['gram_basis'],
            'skimmed / poured off — only the fat the browned food keeps '
            'counted · approximation (browning fat: 1.52 g fat per 100 g of '
            'the raw beef — USDA FNDDS 2705972 recipe: 2 g oil per 131.62 g '
            'raw chicken breast (the browned piece keeps a film; the steps '
            'skim / pour off the rest))',
          );
          // RE-PIN (v148 lane R1): the Sauce Base's |8 "4 cups beef broth"
          // on the regular SR 171538 (7 kcal a 100 g, was 172889's 6):
          // 946.35 g × 0.01 = +9.46 — the section 350.99 → 360.45, the host
          // (½ recipe a serving of 4) 95.59 → 96.77 (measured).
          expect(
            db.nutritionFor(key)!.caloriesPerServing?.toStringAsFixed(2),
            '360.45',
          );
          expect(
            db.nutritionFor(host.id)!.caloriesPerServing?.toStringAsFixed(2),
            '96.77',
          );
        },
      );
      test("a person's typed grams on the strained beef (|5, 10 g) leave the "
          'oil at the same 3.45 g — stored, on the GET and after a recompute '
          '(base: 0.15 g, the plan sized on the typed 10 g)', () async {
        final db = _db();
        final host = await _compute(db, loadCorpusRecipe(_herb));
        final key = '${host.id}#Sauce Base';
        final base = nutritionRecipeOf(db, key)!.recipe;
        await applyMatchOverride(db, _fx, base, 5, {
          'raw': nutritionLines(base)[5].raw,
          'grams': 10,
        });
        expect(_row(db, key, 5).grams, 10);
        final stored = _row(db, key, 4).grams?.toStringAsFixed(2);
        final item = await _item(db, base, 4);
        expect(await matchAndCompute(db, _fx, base), isNull);
        for (final form in <String?>[
          stored,
          (item['grams'] as num?)?.toStringAsFixed(2),
          _row(db, key, 4).grams?.toStringAsFixed(2),
        ]) {
          expect(form, '3.45');
        }
      });
      test('the oil row on every path: a Confirm (stored, derived, GET), a '
          'skip then an un-skip — each 3.45 g', () async {
        final db = _db();
        final host = await _compute(db, loadCorpusRecipe(_herb));
        final key = '${host.id}#Sauce Base';
        final base = nutritionRecipeOf(db, key)!.recipe;
        final line = nutritionLines(base)[4];
        await applyMatchOverride(db, _fx, base, 4, {
          'raw': line.raw,
          'confirmed': true,
        });
        final stored = _row(db, key, 4);
        final derived = (await derivedFor(
          db,
          _fx,
          base,
          4,
          line,
          stored,
        )).row;
        for (final form in <String?>[
          stored.grams?.toStringAsFixed(2),
          derived.grams?.toStringAsFixed(2),
          ((await _item(db, base, 4))['grams'] as num?)?.toStringAsFixed(2),
        ]) {
          expect(form, '3.45');
        }
        final again = _db();
        final host2 = await _compute(again, loadCorpusRecipe(_herb));
        final base2 = nutritionRecipeOf(
          again,
          '${host2.id}#Sauce Base',
        )!.recipe;
        await applyMatchOverride(again, _fx, base2, 4, {
          'raw': line.raw,
          'skipped': true,
        });
        await applyMatchOverride(again, _fx, base2, 4, {
          'raw': line.raw,
          'skipped': false,
        });
        expect(
          _row(again, '${host2.id}#Sauce Base', 4).grams?.toStringAsFixed(2),
          '3.45',
        );
        expect(
          ((await _item(again, base2, 4))['grams'] as num?)?.toStringAsFixed(
            2,
          ),
          '3.45',
        );
      });
      test('the neighbours that must not move: hearty-chicken-noodle-soup|0 '
          '(a counted meat row: the breasts, 6.72 g); '
          'baked-bread-stuffing-with-sausage|2 (no skim: no browning line, '
          '9.07 g)', () async {
        final db = _db();
        final hearty = await _compute(db, loadCorpusRecipe(_hearty));
        expect(_row(db, hearty.id, 0).grams?.toStringAsFixed(2), '6.72');
        final stuffing = await _compute(db, loadCorpusRecipe(_stuffing));
        expect(
          (
            _row(db, stuffing.id, 2).grams?.toStringAsFixed(2),
            _row(db, stuffing.id, 2).gramSource,
          ),
          ('9.07', 'density'),
        );
      });
    },
  );

  group(
    'v142 lane C3: a thick rustic slice is the rustic slice (ruling 5)',
    skip: skipIfNoCorpus,
    () {
      test('hearty-tuscan-bean-stew|15 "8 slices country white bread, each '
          '1¼ inches thick" takes 8 × 50 g (base: the record\'s "1 large or '
          'thick slice", 344.00 g)', () async {
        final bread = (await _fx.food(2707614))!;
        expect(
          _on(
            _lineOf(_tuscan, '8 slices country white bread, each 1¼ inches'),
            bread,
          ),
          '400.00 8 slice × 50 g each',
        );
      });
      test("the neighbours: the class's ½-inch slices on SR 174913 (no sized "
          "slice) keep its bare 'slice' 29 g — acquacotta|16, "
          'breakfast-strata|0', () async {
        final italian = (await _fx.food(174913))!;
        expect(
          _on(
            _lineOf(_acquacotta, '10 (½-inch-thick) slices thick-crusted'),
            italian,
          ),
          '290.00 10 slice · USDA portion',
        );
        expect(
          _on(_lineOf(_strata, '8–10 (½-inch-thick) slices'), italian),
          '261.00 8–10 slice · USDA portion',
        );
      });
    },
  );
}
