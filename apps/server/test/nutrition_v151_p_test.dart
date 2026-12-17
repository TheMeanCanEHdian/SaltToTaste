// Matcher v151, lane P (engine.dart `_drainedMention`, `_potShareOf`,
// `_dividedSaltPrint`): a sugar boiled into a syrup that a drain discards
// leaves with it — "Bring 1 cup sugar and 1 cup water to boil …", then
// "Drain cranberries, discarding syrup" (0940 pavlova's Orange, Cranberry,
// and Mint Topping |0, "1½ cups (10½ ounces) sugar, divided"). The cup the
// step prints is the syrup's share; the rest of the line (the "remaining ½
// cup sugar" the berries are rolled in) counts whole and unheld, as v130
// counts a divided salt's dish share, under that rule's existing note. What
// the drained berries keep of the syrup has no source and is not counted.
// Real corpus recipes on the recorded fixtures; every corpus read sits in a
// test body, and the tests skip without SALT_CORPUS_DIR.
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

const _pavlova = '0940-pavlova-with-fruit-and-whipped-cream.yaml';
const _topping = 'Orange, Cranberry, and Mint Topping';

/// Line [p]'s (raw, record, grams %.2f, source, status, hold, gram_basis).
Future<(String, int?, String?, String?, String, String?, Object?)> _row(
  SaltDatabase db,
  Recipe r,
  int p,
) async {
  final row = d.rowOf(db, r, p);
  final body = await matchesBody(
    db,
    FixtureProvider(pending: pendingSearches),
    r,
  );
  final m = ((body['items']! as List)[p] as Map)['match']! as Map;
  return (
    row.raw,
    row.fdcId,
    row.grams?.toStringAsFixed(2),
    row.gramSource,
    row.status,
    row.hold,
    m['gram_basis'],
  );
}

/// The topping section of a computed 0940, [edit]ed, computed.
Future<(SaltDatabase, Recipe)> _section([
  Recipe Function(Recipe)? edit,
]) async {
  final (db, fx, host) = await d.computed(_pavlova);
  final own = sectionOf(host, sectionKeyOf(host.id, _topping))!;
  final s = edit == null ? own : edit(own);
  await matchAndCompute(db, fx, s);
  return (db, s);
}

void main() {
  test('0940: the syrup takes its printed cup, the rest counts whole, '
      'unheld, under the v130 note', () async {
    final (db, s) = await _section();
    expect(await _row(db, s, 0), (
      '1½ cups (10½ ounces) sugar, divided',
      746784,
      // 297.67 g printed × (1 − 1 cup ÷ 1½ cups) = 99.22.
      '99.22',
      'discarded',
      'auto',
      null,
      'discarded in cooking — only the part the recipe keeps counted · '
          'not counted: 1 cup the steps drain off or discard',
    ));
    // The berries the syrup is drained from count as printed.
    expect((await _row(db, s, 1)).$3, '170.10');
    final n = db.nutritionFor(s.id)!;
    expect(
      (
        n.status,
        n.caloriesPerServing?.toStringAsFixed(2),
        n.matchedCount,
        n.totalCount,
      ),
      // 1,545.50 − 198.45 g × 3.85 kcal = 781.48.
      ('complete', '781.48', 4, 4),
    );
  }, skip: skipIfNoCorpus);

  test('a syrup the step boils the whole line into takes no share: held, '
      'no grams (SYNTHESIZED: no corpus line boils its whole divided line '
      'into a discarded syrup)', () async {
    final (db, s) = await _section(
      (own) => own.copyWith(
        steps: [
          own.steps.first.copyWith(
            text: own.steps.first.text.replaceFirst(
              '1 cup sugar',
              '1½ cups sugar',
            ),
          ),
          ...own.steps.skip(1),
        ],
      ),
    );
    final row = d.rowOf(db, s, 0);
    expect((row.grams, row.hold), (null, 'discarded_medium'));
  }, skip: skipIfNoCorpus);

  test('the sugars whose liquid is kept, eaten or emptied by a skimmer '
      'stay as they were (each line alone, its real steps)', () async {
    for (final (file, raw, grams, hold) in const [
      // Its syrup is poured over the baklava.
      ('0851-baklava.yaml', '1¼ cups granulated sugar', '235.00', null),
      // "Drain the potatoes …, reserving the cooking liquid."
      (
        '0056-austrian-style-potato-salad.yaml',
        '1 tablespoon sugar',
        '12.40',
        null,
      ),
      // A skimmer pot with no written share, and a quick pickle drained off.
      (
        '0810-new-york-bagels.yaml',
        '¼ cup (1¾ ounces) sugar',
        null,
        'discarded_medium',
      ),
      (
        '0481-carne-deshebrada-shredded-beef-tacos.yaml',
        '1 tablespoon sugar',
        null,
        'discarded_medium',
      ),
    ]) {
      final r = d.oneLine(file, raw);
      final db = wp.tempDb();
      wp.saveRecipe(db, r);
      await matchAndCompute(db, FixtureProvider(pending: pendingSearches), r);
      final row = d.rowOf(db, r, 0);
      expect(
        (row.grams?.toStringAsFixed(2), row.hold),
        (grams, hold),
        reason: file,
      );
    }
  }, skip: skipIfNoCorpus);
}
