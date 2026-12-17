// Matcher v151, lane a: six foods on a wrong record or counted with their
// peel or skin on.
//   a1 goat cheese on SR 173435 "Cheese, goat, soft type", the fresh log,
//      not FNDDS 2705716 (the semisoft figures) — matcher `_rankAs`.
//   a2 the wings of a recipe that discards the skin on the meat-only SR
//      173632 at AH-102 item 590's meat 31 % — engine `_skinlessRecords`,
//      grams `ah102Records`; wings whose skin is eaten stay.
//   a3 "fresh fettuccine" on SR 169727, the refrigerated noodle — matcher
//      `_formPhrases`, `_queryRewrites`; "fresh or dried" stays dry.
//   a4 'canola oil for frying' on SR 172336 "Oil, canola", not the
//      industrial partially hydrogenated 172360 — `_queryRewrites`.
//   a5 'with salt butter' on stick butter SR 173410, not whipped 173411 —
//      `_queryRewrites`; grams as before.
//   a6 ripe plantains bought by weight and peeled at AH-102 item 1880's
//      flesh 65 % — grams `produceYields`; the frying oil reads the peeled
//      grams.
// Every valid input is a real corpus recipe on the recorded fixtures (the
// detail of 173632 and the 'cold buttermilk' answer copied from the
// library's cache with tool/record_fdc_fixtures.dart --from-db). Every
// corpus read sits inside a test body; the group skips without
// SALT_CORPUS_DIR.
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

void main() {
  test('the keys: "fresh fettuccine" keeps its word, "fresh or dried" and '
      '"salted butter" key as before', () {
    expect(normalizeItem('fresh fettuccine'), 'fresh fettuccine');
    expect(normalizeItem('fresh or dried fettuccine'), 'fettuccine');
    expect(
      searchQueryFor('fresh fettuccine'),
      'pasta fresh-refrigerated plain as purchased',
    );
    expect(searchQueryFor('fettuccine'), 'pasta dry enriched');
    expect(normalizeItem('salted butter'), 'with salt butter');
    expect(searchQueryFor('with salt butter'), 'butter salted');
    expect(searchQueryFor('canola oil for frying'), 'canola oil');
  });

  group('Matcher v151 lane a', skip: skipIfNoCorpus, () {
    test(
      'a1: goat cheese (0337|8) on the soft 173435 (264 kcal a 100 g), '
      'not 2705716 (364): 0.85048 × −100 / 4 = −21.26 kcal a serving',
      () async {
        final (db, _, r) = await d.computed(
          '0337-campanelle-with-arugula-goat-cheese-and-sun-dried-tomato-pesto.yaml',
        );
        expect(await _row(db, r, 8), (
          '3 ounces goat cheese, crumbled (about ¾ cup)',
          173435,
          '85.05',
          'weight',
          'Cheese, goat, soft type',
          'from 3 ounce',
        ));
        expect(_label(db, r), ('complete', '791.45', 9, 9));
      },
    );

    test('a2: the wings of 0095, whose step 3 discards the skin, on the '
        'meat-only 173632 at 31 %; the thighs as before', () async {
      final (db, _, r) = await d.computed(
        '0095-lighter-chicken-and-dumplings.yaml',
      );
      expect(await _row(db, r, 9), (
        '1 pound chicken wings',
        173632,
        '140.61',
        'weight',
        'Chicken, broilers or fryers, wing, meat only, raw',
        'from 1 pound × 0.31 edible · approximate (USDA AH-102 item 590: '
            'chicken wing, raw → meat 31 % (13–42))',
      ));
      expect(d.rowOf(db, r, 0).fdcId, 2646171);
      expect(_label(db, r), ('complete', '524.55', 18, 18));
    });

    test('a2: wings whose skin is eaten stay on 2727568 at 50 %', () async {
      for (final (file, position, grams) in const [
        ('0151-buffalo-wings', 10, '680.39'),
        ('0526-dakgangjeong-korean-fried-chicken-wings', 10, '680.39'),
        ('1125-roasted-and-glazed-chicken-wings', 0, '907.18'),
      ]) {
        final (db, _, recipe) = await d.computed('$file.yaml');
        final row = d.rowOf(db, recipe, position);
        expect(
          (row.fdcId, row.grams?.toStringAsFixed(2)),
          (2727568, grams),
          reason: file,
        );
      }
    });

    test('a3: "9 ounces fresh fettuccine" (0363|4) on 169727 (288 kcal), '
        'not dry 169736 (371): 2.55145 × −83 / 4 = −52.94; "fresh or '
        'dried" (0354|9) stays dry', () async {
      final (db, _, r) = await d.computed('0363-fettuccine-alfredo.yaml');
      expect(await _row(db, r, 4), (
        '9 ounces fresh fettuccine',
        169727,
        '255.15',
        'weight',
        'Pasta, fresh-refrigerated, plain, as purchased',
        'from 9 ounce',
      ));
      expect(_label(db, r), ('complete', '577.93', 7, 7));
      final (db2, _, r2) = await d.computed(
        '0354-fettuccine-with-slow-simmered-bolognese-sauce.yaml',
      );
      expect(d.rowOf(db2, r2, 9).fdcId, 169736);
    });

    test('a4: "2 quarts canola oil for frying" (1137|14) on 172336, its '
        'absorbed 37.69 g as before; trans 37.69 × (27.017 − 0.395) / 100 '
        '/ 4 = −2.51 g, saturated 37.69 × (10.117 − 7.365) / 100 / 4 = '
        '−0.26 g a serving', () async {
      final (db, _, r) = await d.computed(
        '1137-pakoras-south-asian-spiced-vegetable-fritters.yaml',
      );
      final (raw, id, grams, source, description, _) = await _row(db, r, 14);
      expect(
        (raw, id, grams, source, description),
        (
          '2 quarts canola oil for frying',
          172336,
          '37.69',
          'discarded',
          'Oil, canola',
        ),
      );
      final ps = nutritionBody(db, r, forAdmin: false)['per_serving']! as Map;
      expect(
        [
          for (final k in ['saturated', 'trans'])
            ((ps[k]! as Map)['amount']! as num).toStringAsFixed(2),
        ],
        ['0.93', '0.04'],
      );
      expect(_label(db, r), ('complete', '212.27', 15, 15));
    });

    test(
      'a5: salted butter on stick butter 173410, its grams as before',
      () async {
        final (db, _, r) = await d.computed('0295-indoor-clambake.yaml');
        expect(await _row(db, r, 6), (
          '8 tablespoons (1 stick) salted butter, melted',
          173410,
          '113.44',
          'density',
          'Butter, salted',
          '8 tablespoon ≈ 118 mL',
        ));
      },
    );

    test("a6: peeled ripe plantains at AH-102 item 1880's flesh 65 %, the "
        'frying oil 5.5 % of those grams: 0706 5 × 241 × 0.65 = 783.15 g, '
        'oil 43.07 g', () async {
      final (db, _, r) = await d.computed(
        '0706-platanos-maduros-fried-sweet-plantains.yaml',
      );
      expect(await _row(db, r, 1), (
        '5 very ripe black plantains (8½ ounces each), peeled and sliced on '
            'bias into ½-inch pieces',
        2710817,
        '783.15',
        'weight',
        'Plantains, ripe, raw',
        '5 × 241 g (printed weight) × 0.65 edible · approximate (USDA AH-102 '
            'item 1880: plantains, fully ripe → flesh, raw 65 % (56–85; skin '
            '35))',
      ));
      expect(d.rowOf(db, r, 0).grams?.toStringAsFixed(2), '43.07');
      expect(_label(db, r), ('complete', '224.88', 3, 3));
      final (db2, _, r2) = await d.computed(
        '1123-pastelon-puerto-rican-sweet-plantain-and-picadillo-casserole.yaml',
      );
      final row = d.rowOf(db2, r2, 6);
      expect((row.fdcId, row.grams?.toStringAsFixed(2)), (2710817, '958.21'));
    });
  });
}
