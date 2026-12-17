// Matcher v150, the known-gaps items (2026-12-17): a plant record that
// publishes no cholesterol or no vitamin D leaves neither line "not known"
// (engine.dart `_plantNoCholesterol`, `_plantNoVitaminD`); a "plus" part reads
// the line's cut word on a picked record's own cup (grams.dart
// `_resolveGrams`). 0214's ", with 1 teaspoon adobo sauce" is pinned in
// nutrition_v147_s_test.
// Real corpus recipes on the recorded fixtures; skips without SALT_CORPUS_DIR.
import 'dart:convert';

import 'package:salt_server/src/handlers/nutrition_handlers.dart';
import 'package:salt_server/src/nutrition/engine.dart';
import 'package:salt_server/src/nutrition/grams.dart';
import 'package:test/test.dart';

import 'nutrition_v25_decided_test.dart' as d;
import 'support/corpus.dart';
import 'support/fdc_fixtures.dart';

void main() {
  test('", with <amount>" opens a second amount of the same food only: 0214 § '
      "Chipotle and Garlic Butter's adobo sauce, not the lime zest of 0836's "
      'lime cookies', () {
    expect(
      plusPartOf(
        '1 medium chipotle chile in adobo sauce, seeded and minced, with 1 '
        'teaspoon adobo sauce',
      )!.text,
      '1 teaspoon adobo sauce',
    );
    const dough =
        '1 recipe butter cookie dough from Glazed Butter Cookies (this '
        'page), with 1 teaspoon grated lime zest added with the dry '
        'ingredients, prepared through step 2';
    expect(plusPartOf(dough), isNull);
    expect(namesSecondFood(dough), isFalse);
  });

  group('v150 known gaps', () {
    test('simple-farro (0717): its pearled farro, 282 of 300 g, leaves '
        'cholesterol and vitamin D read in full, 0 each', () async {
      final (db, _, r) = await d.computed('0717-simple-farro.yaml');
      final n = db.nutritionFor(r.id)!;
      final sums = jsonDecode(n.lineSumsJson!) as Map<String, dynamic>;
      for (final key in ['cholesterol', 'vitamin_d']) {
        final line = sums[key]! as Map<String, dynamic>;
        expect(line['u'], 0, reason: '$key unread grams');
        expect(line['b'], greaterThan(299), reason: '$key basis');
      }
    });

    test('best-almond-cake (0870) |0 "1½ cups plus ⅓ cup blanched sliced '
        'almonds" weighs 1⅚ sliced cups, 168.67 g, also on a pick of '
        '"Nuts, almonds" (was 185.67: the ⅓ cup on whole kernels)', () async {
      final (db, _, r) = await d.computed('0870-best-almond-cake.yaml');
      expect(d.rowOf(db, r, 0).grams, closeTo(168.67, 0.005));
      await applyMatchOverride(
        db,
        FixtureProvider(pending: pendingSearches),
        r,
        0,
        {'raw': nutritionLines(r)[0].raw, 'fdc_id': 170567},
      );
      expect(d.rowOf(db, r, 0).fdcId, 170567);
      expect(d.rowOf(db, r, 0).grams, closeTo(168.67, 0.005));
    });
  }, skip: skipIfNoCorpus);
}
