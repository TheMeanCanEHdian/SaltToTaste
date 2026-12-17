// Matcher v143, lane X (2026-12-15): the two lines lane S left — the owner's
// ruling of 2026-12-15, "The flour's share": "The salt goes where its flour
// or crumbs go: it counts at the share of them that sticks, under the coat's
// existing note (no new note)" — built where the SAME rule needs no new
// share, no new reading and no new string (engine.dart `measuredStepSalt`,
// `_stationLineOf`, `_brineAtMost`; the share is lane S's station arm of
// `_m52Plan`):
//   X1 a coat-station print of a seasoning salt line a batter leaves in the
//      bowl counts at the batter's one f, as its flour does (fish-and-chips|7:
//      step 2's 2 teaspoons, the flour mixture that is both the dredge and
//      the bowl batter);
//   X2 a coat-station print of a seasoning salt line whose own medium is a
//      brine counts at its crumbs' share; the brine's print stays none
//      (crunchy-baked-pork-chops|0: step 2's ¼ teaspoon in the crumbs; step
//      1's ¼ cup is the brine's).
// Every valid input is a real corpus recipe on the recorded fixtures
// (173468 "Salt, table"). Corpus-backed: every corpus read sits inside a test
// body; the group skips without SALT_CORPUS_DIR.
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

const _coat = 'discarded in cooking — only the coat on the food counted';
const _fishChips = '0255-fish-and-chips.yaml';
const _porkChops = '0206-crunchy-baked-pork-chops.yaml';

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

/// The flag a basis carries after its first ` · `.
String _flagOf(String basis) => basis.substring(basis.indexOf(' · ') + 3);

/// The engine's reading of [r]'s line at [position] on [salt]: `rule` (the
/// 0 g seasoning rule row) or its grams to 3.
String _reading(Recipe r, int position, FdcFood salt) {
  final line = nutritionLines(r)[position];
  final n = normalizeItem(lineItemOf(line));
  return measuredStepSalt(r, line, n)
      ? stepAmountGrams(r, line, salt, n)!.grams.toStringAsFixed(3)
      : 'rule';
}

// (file, the salt line, the coat line whose flag it carries, its grams, the
// label's sodium a serving on the fixtures — the grams are the replay's of
// 2026-12-15; the fixtures' label reads its own records (0255: 1,112.08,
// the library 1,111.75; 0206: 339.51, the library 339.51)).
const _built = [
  // X1: "whisk the flour, cornstarch, … and 2 teaspoons salt" (12.03 g) at
  // the batter's one f .4720 (flour|2 100.36 of 212.62 g).
  // RE-PIN (since v144, 2026-12-16, lane A, the owner's ruling "Same share"):
  // the batter's black pepper counts at the batter's share (this test's
  // compute): was 1112.08.
  (_fishChips, 7, 2, '5.68', 1112.07),
  // X2: "add the oil, shallot, garlic, ¼ teaspoon salt" (1.50 g) at the
  // bread's f .4539 (bread|2 82.35 of 181.44 g); step 1's ¼ cup is the
  // brine's: none.
  // RE-PIN (since v144, 2026-12-16, lane A, the owner's ruling "Same share"):
  // the crumbs' oil, shallot, garlic, Parmesan, parsley and thyme count at the
  // bread's share .4539 (this test's compute): was 339.51.
  // RE-PIN (since v145, 2026-12-16): the 6 tablespoons of flour whisked into
  // the egg whites at the dip's share: was 327.21.
  (_porkChops, 0, 2, '0.68', 326.9),
];

void _rows() {
  for (final (file, salt, coat, grams, sodium) in _built) {
    test("$file|$salt: $grams g under the coat's own note — the engine row, "
        'a Confirm, a pick then a Confirm, a skip then un-skip and the GET '
        'agree', () async {
      final (db, _, r) = await d.computed(file);
      final raw = nutritionLines(r)[salt].raw;
      final engine = ('auto', 173468, grams, 'discarded', null);
      expect(_row(d.rowOf(db, r, salt)), engine);
      expect(_sodium(db, r), sodium);
      final m = await _match(db, r, salt);
      final c = await _match(db, r, coat);
      expect(m['grams'], double.parse(grams));
      expect(m['hold_note'], isNull);
      expect(
        m['gram_basis'],
        '$_coat · ${_flagOf(c['gram_basis']! as String)}',
      );
      await applyMatchOverride(db, _fx, r, salt, {
        'raw': raw,
        'confirmed': true,
      });
      expect(
        _row(d.rowOf(db, r, salt)),
        ('confirmed', 173468, grams, 'discarded', null),
      );
      expect((await _match(db, r, salt))['gram_basis'], m['gram_basis']);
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
      expect((await _match(db3, r3, salt))['gram_basis'], m['gram_basis']);
      // A person skips the station's flour or crumbs: the salt keeps no
      // share of it (0 g, the existing "counted as 0 g"); the un-skip
      // brings it back.
      final station = nutritionLines(r3)[coat].raw;
      await applyMatchOverride(db3, _fx, r3, coat, {
        'raw': station,
        'skipped': true,
      });
      expect(
        _row(d.rowOf(db3, r3, salt)),
        ('auto', 173468, '0.00', 'discarded', null),
      );
      expect(
        (await _match(db3, r3, salt))['gram_basis'],
        'discarded in cooking — counted as 0 g',
      );
      await applyMatchOverride(db3, _fx, r3, coat, {
        'raw': station,
        'skipped': false,
      });
      expect(_row(d.rowOf(db3, r3, salt)), engine);
    });
  }
}

void _neighbours() {
  test("must not move: the batter's 17 other lines in its 4 recipes (the "
      "batter's f unchanged: salt has no carbohydrate)", () async {
    for (final (file, want) in [
      (
        _fishChips,
        {
          2: '100.36',
          3: '26.76',
          4: '0.42',
          5: '0.55',
          8: '2.14',
          10: '160.58',
        },
      ),
      (
        '0511-shrimp-tempura.yaml',
        {2: '107.04', 3: '28.54', 4: '112.76', 5: '25.17', 6: '119.10'},
      ),
      (
        '0526-dakgangjeong-korean-fried-chicken-wings.yaml',
        {8: '42.32', 9: '6.35'},
      ),
      (
        '1081-crispy-fish-sandwiches-with-tartar-sauce.yaml',
        {6: '54.47', 7: '43.57', 9: '1.74', 10: '138.33'},
      ),
    ]) {
      final (db, _, r) = await d.computed(file);
      expect(
        {
          for (final p in want.keys)
            p: (
              d.rowOf(db, r, p).grams?.toStringAsFixed(2),
              d.rowOf(db, r, p).gramSource,
            ),
        },
        {
          for (final MapEntry(:key, :value) in want.entries)
            key: (value, 'discarded'),
        },
        reason: file,
      );
    }
  });
  test("must not move: the brine's own print counts none (0206|0 weighs "
      "only the crumbs' ¼ teaspoon); the other salt lines whose own medium "
      'is a pot of water stay the 0 g rule row', () async {
    final salt = (await _fx.food(173468))!;
    expect(_reading(loadCorpusRecipe(_porkChops), 0, salt), '1.503');
    final host = loadCorpusRecipe(
      '0054-green-bean-salad-with-cherry-tomatoes-and-feta.yaml',
    );
    final section = sectionRecipeOf(
      host,
      host.subsections.firstWhere(
        (s) =>
            s.title ==
            'Green Bean Salad with Carrots, Cilantro, Fried Shallots, and Peanuts',
      ),
    );
    expect(_reading(section, 3, salt), 'rule');
    expect(
      _reading(
        loadCorpusRecipe('0318-thick-cut-sweet-potato-fries.yaml'),
        1,
        salt,
      ),
      'rule',
    );
  });
}

void main() {
  group(
    "v143 lane X: the held coat's station salt on a batter line and a "
    "brine's line",
    skip: skipIfNoCorpus,
    () {
      _rows();
      _neighbours();
    },
  );
}
