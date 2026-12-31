// Matcher v139, lane H (KNOWN-GAPS v137 U19 "Search live" line; the
// orchestrator's ruling of 2026-12-10 under the owner's standing matcher
// authorization): the matches GET reports no cached search —
// `candidates_query`, `candidates_name_ingredient` and
// `candidates_cached_at` all null — for a line the matcher never searches
// ([asksFdc]: no item, water-like, not a food). An old cache entry on such
// a line drew the app's cache line and a "Search live" whose press could
// only answer nothing. The line search itself answers as before.
//
// Real corpus recipes (Tamales 0475, Cold-Brew Coffee Concentrate 0779);
// the old entries are written where a person's typed search wrote them until
// 2026-12-31 (since then: [handSearchKey]), from the RECORDED FDC answers
// ('dried corn husks', 'filtered water', 'frozen corn' — the library's own
// entries, fetched 2026-09-26). Nothing is computed:
// the three keys are the GET's whatever the rows. Corpus-backed: every
// corpus read sits in a test body; the group skips without SALT_CORPUS_DIR.
import 'package:salt_server/src/db/salt_database.dart';
import 'package:salt_server/src/handlers/nutrition_handlers.dart';
import 'package:salt_server/src/nutrition/engine.dart';
import 'package:salt_server/src/nutrition/matcher.dart';
import 'package:salt_shared/salt_shared.dart';
import 'package:test/test.dart';

import 'nutrition_v26_rule_a_test.dart' as a;
import 'support/corpus.dart';
import 'support/fdc_fixtures.dart';

final _fx = FixtureProvider(pending: pendingSearches);

/// [file] stored (not computed), and an old answer to each of [typed] in the
/// row a line of those words reads.
Future<(SaltDatabase, Recipe)> _stored(String file, List<String> typed) async {
  final (db, _) = a.pathDb();
  final r = loadCorpusRecipe(file);
  db.upsertRecipe(r, sourceSlug: 'src', contentHash: r.id);
  for (final term in typed) {
    await searchCandidates(db, _fx, term);
    expect(
      searchQueryFor(normalizeItem(term)),
      term,
      reason: 'the typed key is the line key',
    );
  }
  return (db, r);
}

/// The GET's three search keys of the line at [position], with its raw text.
Future<List<Object?>> _keys(SaltDatabase db, Recipe r, int position) async {
  final body = await matchesBody(db, _fx, r, forAdmin: true);
  final item = (body['items']! as List)[position] as Map<String, Object?>;
  return [
    item['raw'],
    item['candidates_query'],
    item['candidates_name_ingredient'],
    item['candidates_cached_at'],
    item['candidates'],
  ];
}

void main() {
  group('v139 H: no cached search for a line the matcher never searches', () {
    test('0475 Tamales: the corn-husk line (not a food) with an old cached '
        'answer reports no search (it reported "dried corn husks", false and '
        'the fetch time — a dead "Search live"); the boiling-water line '
        '(water-like, never cached) no query', () async {
      final (db, r) = await _stored('0475-tamales.yaml', ['dried corn husks']);
      expect(db.fdcSearchCacheEntry('dried corn husks'), isNotNull);
      expect(await _keys(db, r, 3), [
        '20 large dried corn husks',
        null,
        null,
        null,
        isEmpty,
      ]);
      expect(await _keys(db, r, 1), [
        '1½ cups boiling water',
        null,
        null,
        null,
        isEmpty,
      ]);
      // The line search answers as before: no items, the key its words
      // read, cached — the stored answer stands.
      final at = db.fdcSearchCacheEntry('dried corn husks')!.fetchedAt;
      expect(
        await foodSearchBody(db, _fx, '', line: (recipe: r, position: 3)),
        {
          'items': isEmpty,
          'query': 'dried corn husks',
          'cached': true,
          'cached_at': at,
        },
      );
    });

    test('0779 Cold-Brew Coffee: the filtered-water line (water-like) with an '
        'old cached answer reports no search', () async {
      final (db, r) = await _stored(
        '0779-cold-brew-coffee-concentrate.yaml',
        ['filtered water'],
      );
      expect(db.fdcSearchCacheEntry('filtered water'), isNotNull);
      expect(await _keys(db, r, 1), [
        '3½ cups filtered water, room temperature',
        null,
        null,
        null,
        isEmpty,
      ]);
    });

    test('neighbours that do not move: 0475 frozen corn (asks, cached) keeps '
        'its query, flag and fetch time; 0475 quick grits (asks, never '
        'searched) keeps its words with no flag and no time', () async {
      final (db, r) = await _stored('0475-tamales.yaml', ['frozen corn']);
      expect(await _keys(db, r, 4), [
        '1½ cups frozen corn, thawed',
        'frozen corn',
        isTrue,
        db.fdcSearchCacheEntry('frozen corn')!.fetchedAt,
        isEmpty,
      ]);
      expect(await _keys(db, r, 0), [
        '1 cup plus 2 tablespoons quick grits',
        'quick grits',
        null,
        null,
        isEmpty,
      ]);
    });
  }, skip: skipIfNoCorpus);
}
