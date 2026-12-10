// Matcher v139, lane T (2026-12-10, the orchestrator's ruling under the
// owner's standing matcher authorization): the 'oil-packed tuna' rank-as
// entry (matcher.dart `_rankAs`) ranks the cached 'oil-packed tuna' answer
// as `tuna light canned in oil drained` (was `… white …`). Its one library
// line — Pan Bagnat (0467) |14 "2 (6½-ounce) jars oil-packed tuna, drained"
// — was developed with Tonnino's yellowfin fillets in olive oil (the prep
// note), sold as LIGHT tuna ("white" is albacore alone), so it lands on SR
// 173708 "Fish, tuna, light, canned in oil, drained solids", which
// publishes vitamin D and its own 'can (12.5 oz), drained' 321 g: the same
// 333.84 g, now by the record's own portion (unflagged), the label 732.94 →
// 742.96 kcal a serving, vitamin D 0.88 → 6.47 µg. A person may still pick
// SR 175157 (the white record): it still weighs drained by 173708's
// borrowed share (grams.dart `_drainedCanShares`, C6b), and the label reads
// the base's 732.94 again.
//
// The real corpus recipe, computed whole on the recorded FDC answers
// (FixtureProvider: the 'oil-packed tuna' answer equals the library's
// cached one, 25 records, 173708 first), never the network. Every figure is
// the cache-only replay's (rp43 on the v138 library, lane T's tree): one
// row and one label move. Corpus-backed tests skip without SALT_CORPUS_DIR;
// every corpus read sits inside a test body.
// ignore_for_file: lines_longer_than_80_chars
import 'dart:convert';
import 'dart:io';

import 'package:logging/logging.dart';
import 'package:salt_server/src/config.dart';
import 'package:salt_server/src/db/salt_database.dart';
import 'package:salt_server/src/handlers/nutrition_handlers.dart';
import 'package:salt_server/src/nutrition/engine.dart';
import 'package:salt_shared/salt_shared.dart';
import 'package:test/test.dart';

import 'support/corpus.dart';
import 'support/fdc_fixtures.dart';

const _source = 'atk-tv-2023';
const _file = '0467-pan-bagnat-provencal-tuna-sandwich.yaml';
const _raw = '2 (6½-ounce) jars oil-packed tuna, drained';

/// The recipe's other 15 rows — the same on the base and on this tree.
const _others = [
  '0 auto|170457|123.00|piece|null',
  '1 auto|790577|70.00|piece|null',
  '2 auto|172240|44.80|density|null',
  '3 auto|1104647|3.00|piece|null',
  '4 auto|173468|1.50|density|null',
  '5 auto|2707610|324.00|piece|null',
  '6 auto|2710090|101.25|portion|null',
  '7 auto|2709796|30.00|portion|null',
  '8 auto|172238|25.80|portion|null',
  '9 auto|170928|1.13|portion|null',
  '10 auto|2706232|12.00|piece|null',
  '11 auto|748608|107.29|portion|null',
  '12 auto|326698|31.05|density|null',
  '13 auto|170931|0.57|portion|null',
  '15 auto|173424|150.00|piece|null',
];

void main() {
  group('v139 lane T', skip: skipIfNoCorpus, () {
    late SaltDatabase db;
    late FixtureProvider fdc;
    late Recipe recipe;
    late IngredientLine line;

    setUp(() async {
      final dir = Directory.systemTemp.createTempSync('salt-v139t-');
      db = SaltDatabase.open(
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
      fdc = FixtureProvider(pending: {...pendingSearches});
      final r = loadCorpusRecipe(_file);
      db.upsertRecipe(r, sourceSlug: _source, contentHash: contentHashOf(r));
      recipe = db.recipeByIdOrSlug(r.id)!.recipe;
      expect(await matchAndCompute(db, fdc, recipe), isNull);
      line = nutritionLines(recipe)[14];
      expect(line.raw, _raw);
    });

    String sig(IngredientMatchRow m) =>
        '${m.position} ${m.status}|${m.fdcId}|${m.grams?.toStringAsFixed(2)}|${m.gramSource}|${m.hold}';
    IngredientMatchRow row14() =>
        db.ingredientMatchesFor(recipe.id).singleWhere((m) => m.position == 14);

    /// (kcal a serving, status, vitamin D a serving, sodium a serving).
    (String, String, Object?, Object?) label() {
      final n = db.nutritionFor(recipe.id)!;
      final per = jsonDecode(n.nutrientsJson) as Map<String, dynamic>;
      Object? amount(String key) =>
          (per[key] as Map<String, dynamic>)['amount'];
      return (
        n.caloriesPerServing!.toStringAsFixed(2),
        n.status,
        amount('vitamin_d'),
        amount('sodium'),
      );
    }

    test('T: pan-bagnat|14 lands on the light tuna 173708, weighed by its '
        'own drained can (was 175157 by the borrowed share)', () {
      expect(
        [for (final m in db.ingredientMatchesFor(recipe.id)) sig(m)],
        [
          ..._others.take(14),
          '14 auto|173708|333.84|weight|null',
          _others.last,
        ],
      );
      expect(
        gramBasisFor(db, line, row14(), recipe: recipe),
        '2 × 184 g (printed weight) · drained (USDA can portion)',
      );
      // Base: ('732.94', 'complete', 0.88, 1550.99).
      expect(label(), ('742.96', 'complete', 6.47, 1567.68));
    });

    test("T: the line's cache-only ranked list leads with 173708 and still "
        'offers 175157', () async {
      final ranked = await candidatesForLine(
        db,
        fdc,
        line,
        cacheOnly: true,
        recipe: recipe,
      );
      // Base (ranked as the white): [175157, 171987, 173708, 174227].
      expect(
        [for (final c in ranked.take(4)) c.candidate.fdcId],
        [173708, 174227, 175157, 171987],
      );
    });

    // The neighbour that must not move (C6b's person path): a pick of the
    // white record still weighs drained by 173708's borrowed share, and the
    // label reads the base's figures (the entry dropped: 368.54 g).
    test("T neighbour: a person's pick of 175157 still weighs 333.84 g, "
        'flagged, and the label reads the base', () async {
      await applyMatchOverride(db, fdc, recipe, 14, {
        'raw': _raw,
        'fdc_id': 175157,
      });
      expect(
        [for (final m in db.ingredientMatchesFor(recipe.id)) sig(m)],
        [
          ..._others.take(14),
          '14 overridden|175157|333.84|weight|null',
          _others.last,
        ],
      );
      expect(
        gramBasisFor(db, line, row14(), recipe: recipe),
        "2 × 184 g (printed weight) × 0.906 drained · approximate (drained weight: FDC's oil-packed light tuna can, 321 g of 12.5 oz)",
      );
      expect(label(), ('732.94', 'complete', 0.88, 1550.99));
    });
  });
}
