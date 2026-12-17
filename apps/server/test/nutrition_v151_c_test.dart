// Matcher v151, lane c: bittersweet chocolate on SR 170272 "Chocolate, dark,
// 60-69% cacao solids". The book's bittersweet, wherever it prints one, is
// 60 % cacao (0932's "about 60 percent", 0930's "60 percent bittersweet");
// a bittersweet bar named alone or FIRST reads the cached 'dark chocolate'
// answer under 170272's own words (matcher `_rankAs`); semisweet named first
// or alone stays on SR 170271 (45-59 %), its answer and words unchanged.
// 170272 publishes no vitamin D: its panel fill is 170271's (SR 170274,
// vitamin D 0), so the label's vitamin D line stays read.
// Every valid input is a real corpus recipe on the recorded fixtures (the
// 'dark chocolate' and 'dark or dark chocolate' answers hold both records).
// Corpus-backed: every corpus read sits inside a test body; the group skips
// without SALT_CORPUS_DIR.
// ignore_for_file: lines_longer_than_80_chars
import 'package:salt_server/src/handlers/nutrition_handlers.dart';
import 'package:salt_server/src/nutrition/engine.dart';
import 'package:salt_server/src/nutrition/matcher.dart';
import 'package:salt_server/src/nutrition/panel_fills.g.dart';
import 'package:test/test.dart';

import 'nutrition_v25_decided_test.dart' as d;
import 'support/corpus.dart';
import 'support/fdc_fixtures.dart';

final _fx = FixtureProvider(pending: pendingSearches);

/// (key, the record the line's search lands first, its confidence) of
/// line [p] of corpus recipe [file], ranked on the recorded fixtures.
Future<(String, int, String)> _lands(String file, int p) async {
  final line = nutritionLines(loadCorpusRecipe(file))[p];
  final normalized = normalizeItem(lineItemOf(line));
  final search =
      rankAsFor(normalized) ?? (query: normalized, answer: normalized);
  final top = rankCandidates(
    search.query,
    await _fx.search(search.answer),
  ).first;
  return (
    lineKeyOf(line),
    top.candidate.fdcId,
    top.confidence.toStringAsFixed(4),
  );
}

void main() {
  group('Matcher v151 lane c', skip: skipIfNoCorpus, () {
    test('a bittersweet bar named alone or first lands on 170272 (1.0); '
        'semisweet first or alone stays on 170271 (0.8667) under its old '
        'answer; chips keep their key', () async {
      expect(await _lands('0932-dark-chocolate-mousse.yaml', 0), (
        'bittersweet chocolate',
        170272,
        '1.0000',
      ));
      // "bittersweet or semisweet chocolate"
      expect(await _lands('0895-flourless-chocolate-cake.yaml', 1), (
        'bittersweet or dark chocolate',
        170272,
        '1.0000',
      ));
      // "bittersweet, semisweet, or Mexican chocolate": the item is
      // 'bittersweet', its alternatives in the prep.
      expect(
        await _lands(
          '0141-pollo-en-mole-poblano-chicken-in-puebla-style-mole.yaml',
          4,
        ),
        ('bittersweet', 170272, '1.0000'),
      );
      // "semisweet or bittersweet chocolate": the old 'dark or dark
      // chocolate' answer under the same words.
      expect(rankAsFor('dark or bittersweet chocolate'), (
        query: 'dark or dark chocolate',
        answer: 'dark or dark chocolate',
      ));
      expect(await _lands('0844-fudgy-triple-chocolate-brownies.yaml', 0), (
        'dark or bittersweet chocolate',
        170271,
        '0.8667',
      ));
      // "16 ounces semisweet chocolate"
      expect(
        await _lands('0821-thick-and-chewy-double-chocolate-cookies.yaml', 4),
        ('dark chocolate', 170271, '0.8667'),
      );
      // "1½ cups (9 ounces) semisweet chocolate chips"
      expect(
        lineKeyOf(
          nutritionLines(
            loadCorpusRecipe(
              '0818-thick-and-chewy-chocolate-chip-cookies.yaml',
            ),
          )[9],
        ),
        'dark chocolate chip',
      );
      // The roulade's ganache item, as the corpus prints it.
      expect(
        normalizeItem('high-quality bittersweet or semisweet chocolate'),
        'bittersweet or dark chocolate',
      );
    });

    test('the bundt cake: 6 ounces bittersweet on 170272 at 170.10 g; the '
        'label 471.91 → 476.59 kcal a serving (+170.10 g × 33 kcal / 100 g / 12 = 4.68); its '
        'vitamin D line read (the fill, 0 µg), no unread share', () async {
      final (db, _, r) = await d.computed(
        '0857-rich-chocolate-bundt-cake.yaml',
      );
      final row = d.rowOf(db, r, 2);
      expect(row.raw, '6 ounces bittersweet chocolate, chopped coarse');
      expect(
        (row.fdcId, row.grams?.toStringAsFixed(2), row.itemKey),
        (
          170272,
          '170.10',
          'bittersweet chocolate',
        ),
      );
      expect(panelFills[170272]?.numbers['328'], 0);
      final n = db.nutritionFor(r.id)!;
      expect(
        (n.status, n.caloriesPerServing?.toStringAsFixed(2)),
        (
          'complete',
          '476.59', // was 471.91 on 170271
        ),
      );
      final perServing =
          nutritionBody(db, r, forAdmin: false)['per_serving']! as Map;
      expect(perServing['vitamin_d'], isNot(contains('unread_share')));
      expect(perServing['vitamin_d'], containsPair('amount', 0.51));
    });
  });
}
