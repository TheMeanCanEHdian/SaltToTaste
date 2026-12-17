// Matcher v151, M: the mozzarella the book shreds is the low-moisture block
// ("be sure to use low-moisture, shrink-wrapped mozzarella", 0399; "Use a
// block cheese, not fresh mozzarella", 0389), SR 170846; a FRESH one stays
// on SR 170845 (matcher.dart `_rankAs`, `_formPhrases`, normalizeItem;
// tool/panel_fills.tsv). Real corpus lines on the recorded fixtures; every
// corpus read sits in a test body, and the group skips without
// SALT_CORPUS_DIR.
import 'package:salt_server/src/nutrition/matcher.dart';
import 'package:salt_server/src/nutrition/panel_fills.g.dart';
import 'package:test/test.dart';

import 'nutrition_v25_decided_test.dart' as d;
import 'support/corpus.dart';

void main() {
  test('"fresh" names the food before mozzarella alone', () {
    expect(
      normalizeItem('fresh mozzarella cheese'),
      'fresh mozzarella cheese',
    );
    expect(
      normalizeItem('fresh whole-milk mozzarella cheese'),
      'fresh whole-milk mozzarella cheese',
    );
    expect(normalizeItem('fresh basil'), 'basil');
    expect(normalizeItem('fresh or frozen blueberries'), 'blueberries');
  });

  test("170846's unpublished nutrients fill as 170845's do", () {
    expect(panelFills[170846]!.from, panelFills[170845]!.from);
  });

  test('each way the library names it: the block on 170846, the fresh on '
      '170845, at the weight the line prints', () async {
    for (final (file, position, id, grams) in const [
      ('0068-cast-iron-baked-ziti-with-charred-tomatoes', 10, 170846, '113.40'),
      ('0068-skillet-baked-ziti', 11, 170846, '113.40'),
      ('0367-baked-ziti', 15, 170846, '226.80'),
      ('0387-chicago-style-deep-dish-pizza', 17, 170846, '453.59'),
      ('0382-one-hour-pizza', 20, 170846, '170.10'),
      ('0327-pasta-caprese', 6, 170845, '340.19'),
      ('0398-ultimate-grilled-pizza', 14, 170845, '226.80'),
    ]) {
      final (db, _, recipe) = await d.computed('$file.yaml');
      final row = d.rowOf(db, recipe, position);
      expect(
        (row.fdcId, row.grams?.toStringAsFixed(2)),
        (id, grams),
        reason: file,
      );
    }
  }, skip: skipIfNoCorpus);
}
