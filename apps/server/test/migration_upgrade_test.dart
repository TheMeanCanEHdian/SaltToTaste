// Upgrading a POPULATED database — the one code path every real deployment
// takes, and the one the rest of the suite never exercises: every other
// migration test starts from an empty file, so migration 007's `json_each`
// backfill and migration 008's Dart-side FTS reindex have never run over rows.
//
// The harness is a generic prefix loop: for each start version V in
// 1..migrations.length it builds a raw SQLite database carrying exactly the
// schema that shipped at version V, seeds it with real ATK corpus data written
// against that old shape, then hands the file to `SaltDatabase.open` (which
// migrates) and asserts nothing was lost and every data transform landed.
//
// The loop is driven by `migrations.length`, so a future migration 009 gets a
// populated-upgrade run for free. The one thing that must be maintained by hand
// is [_capabilityByVersion] — what each version's schema can hold — and the
// first test in this file fails loudly when it falls behind.

import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';

import 'package:logging/logging.dart';
import 'package:salt_server/src/auth/password_hasher.dart';
import 'package:salt_server/src/auth/tokens.dart';
import 'package:salt_server/src/db/migrations.dart';
import 'package:salt_server/src/db/salt_database.dart';
import 'package:salt_server/src/nutrition/engine.dart';
import 'package:salt_server/src/search/fts_compiler.dart';
import 'package:salt_server/src/services/item_key_backfill.dart';
import 'package:salt_server/src/services/serves_backfill.dart';
import 'package:salt_shared/salt_shared.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:test/test.dart';

import 'support/corpus.dart';
import 'support/fdc_fixtures.dart';

/// What each schema version can hold, keyed by the `PRAGMA user_version` at
/// which it first exists. The seeder consults this so it only ever writes
/// columns and tables that existed at the version it is impersonating.
///
/// **Append an entry whenever a migration lands** — the first test below
/// fails loudly if `migrations.length` outgrows this map, because a silent
/// skip would mean the new migration never gets a populated-upgrade run.
const Map<int, String> _capabilityByVersion = {
  1:
      'sources, recipes, recipe_ingredients, tags, recipe_tags, settings, '
      'import_jobs, recipe_fts (narrow: top-level text only)',
  2: 'users, sessions, api_tokens',
  3: 'tag_styles',
  4: 'user_favorites, user_notes',
  5:
      'fdc_search_cache, fdc_food_cache, ingredient_matches, '
      'recipe_nutrition, nutrition_jobs',
  6: 'import_jobs.legacy / .imported / .updated',
  7: 'recipes.variation_count (backfilled by 007)',
  8:
      'recipe_fts widened to subsection + technique text (reindexed in Dart '
      'by SaltDatabase._migrate, keyed on the fts.widened_v8 settings marker)',
  9:
      'ingredient_matches.item_key (+ index): the cross-recipe reuse key, '
      'backfilled at boot by backfillItemKeys under the backfill.item_key '
      'marker',
  10:
      'ingredient_decisions: a human food decision keyed by ingredient '
      '(human-only, not seeded; re-keyed at boot by rekeyDecisions under the '
      'decisions.matcher_version marker)',
  11:
      'ingredient_matches.hold: why an auto row is held out of the totals '
      '(NULL on every existing row; the next compute sets it)',
  12:
      'recipe_layout: the layout sequence and laid-out line texts per recipe '
      '(no row until a layout runs)',
  13:
      'recipe_nutrition.layout_seq: the layout a stamp was computed on '
      '(backfilled from recipe_layout, 0 with none) + layout_counter: the '
      'global layout sequence',
  14:
      'ingredient_matches.derived_seq: what a decided row was derived for '
      '(NULL at open; a fresh recipe’s decided rows marked once at boot by '
      'backfillDerivedSeq under the nutrition.derived_seq_backfill marker)',
  15:
      'recipe_nutrition.totals: the unrounded per-recipe totals the label '
      'divides by its basis (NULL at open; the next compute writes it)',
  16:
      'ingredient_matches.retry_count: the computes in a row a decided '
      'row’s food failed (0 at open) + fdc_search_cache_foods: which '
      'cached search answers list which food, kept by triggers and '
      'backfilled from the cached answers by the migration itself',
  17:
      'recipe_nutrition.computing: how many writers have a pass in '
      'progress (0 at open) + a partial index of the rows '
      'held for a food with no record, by food',
  18:
      'ingredient_matches.child_recipe_id / child_share / child_stamp / '
      'parts: the composite row (matcher v41) — NULL on every existing row '
      '(not composite), CHECKed: a share above 0, parts a JSON array never '
      'beside a child',
  19:
      'ingredient_matches / recipe_nutrition / recipe_layout rebuilt with a '
      'VIRTUAL generated host_id carrying the FK to recipes (cascade): a '
      'section of a recipe is keyed <host id>#<title> (matcher v44); every '
      'existing row its own host, byte-equal',
  20:
      'idx_matches_host / idx_nutrition_host / idx_layout_host: the three '
      "tables indexed on 019's host_id (matcher v47, F9) — the cascade and "
      'the dead-section drop SEARCH, never SCAN; no row changes',
  21:
      'ingredient_decisions.as_picked: a decision kept as picked (matcher '
      'v101, Run 073/074 U1) — 0 on every existing decision',
  22:
      'ingredient_matches.held_on + its partial index: the record a FOOD '
      "hold waits on when not the row's own (matcher v103, Run 076 U5) — "
      'NULL on every existing row',
  23:
      'recipe_nutrition.basis_set: whether a person set the stored serving '
      'basis (v128, batch YL1, the yield label) — 0 on every existing row',
  // RE-PIN (PB3 batch, v132): migration 024 (line_sums) — the map ended at 23.
  24:
      "recipe_nutrition.line_sums: the compute's six batch sums per label "
      'line (v132, batch PB3, the label-line marks) — NULL on every existing '
      'row',
  // RE-PIN (typed-in nutrition, 2026-12-22): the map ended at 24.
  25:
      'typed_foods: foods a person typed from their packages (human-only, '
      'not seeded; empty at open)',
  // RE-PIN (the eaten part, 2026-12-26): the map ended at 25.
  26:
      'ingredient_matches.eaten_part: the part of a line a person said is '
      'eaten (human-only) — NULL on every existing row, CHECKed above 0 and '
      'at most 1',
  // RE-PIN (the eaten part, 2026-12-27): the map ended at 26.
  27:
      'ingredient_matches.apps_food: whether the row of a person stands on '
      'the food the app put there (human-only) — 0 on every existing row',
};

/// Mirror of migration 009: rows captured from the current engine carry
/// `item_key`, which a database below this version has no column for.
const int _itemKeyVersion = 9;

/// Mirror of migration 011: the same for `hold`.
const int _holdVersion = 11;

/// Mirror of migration 013: `recipe_nutrition.layout_seq`, backfilled from
/// `recipe_layout` (which the seed never holds: 0).
const int _layoutSeqVersion = 13;

/// Mirror of migration 014: `ingredient_matches.derived_seq` (NULL on every
/// existing row at open; the boot's one-shot backfill marks a fresh
/// recipe's decided rows — the seed's captured rows hold no decision).
const int _derivedSeqVersion = 14;

/// Mirror of migration 015: `recipe_nutrition.totals` (NULL on every
/// existing row at open; the next compute writes it).
const int _totalsVersion = 15;

/// Mirror of migration 016: `ingredient_matches.retry_count` (0 on every
/// existing row at open).
const int _retryVersion = 16;

/// Mirror of migration 017: `recipe_nutrition.computing` (0 on every
/// existing row at open).
const int _markerVersion = 17;

/// Mirror of migration 018: the composite row's four columns (NULL on every
/// existing row at open).
const int _compositeVersion = 18;

/// Mirror of migration 019: the three nutrition tables carry a VIRTUAL
/// generated `host_id` (read back by `SELECT *` at head, never written).
const int _hostIdVersion = 19;

/// Mirror of migration 020: the three tables indexed on `host_id`.
const int _hostIndexVersion = 20;

/// Migration 022 added `ingredient_matches.held_on` (matcher v103, U5).
const int _heldOnVersion = 22;

/// Migration 023 added `recipe_nutrition.basis_set` (v128, batch YL1).
const int _basisSetVersion = 23;

/// Migration 024 added `recipe_nutrition.line_sums` (v132, batch PB3; NULL
/// on every existing row at open, the next compute writes it).
// RE-PIN (PB3 batch, v132): the 024 arm beside 023's.
const int _lineSumsVersion = 24;

/// Migration 026 added `ingredient_matches.eaten_part` (2026-12-26; NULL on
/// every existing row at open, only a person sets it).
// RE-PIN (the eaten part, 2026-12-26): the 026 arm beside 024's.
const int _eatenPartVersion = 26;

/// Migration 027 added `ingredient_matches.apps_food` (2026-12-27; 0 on every
/// existing row at open, only a person's act sets it).
// RE-PIN (the eaten part, 2026-12-27): the 027 arm beside 026's.
const int _appsFoodVersion = 27;

/// The columns migration 018 adds to `ingredient_matches`.
const Set<String> _compositeColumns = {
  'child_recipe_id',
  'child_share',
  'child_stamp',
  'parts',
};

/// Mirror of the private `SaltDatabase._ftsWideningVersion`: a database whose
/// start version is below this gets its FTS rows re-derived in Dart on open.
/// Kept as a literal on purpose — the point of the assertions below is to pin
/// the production value, so reading it from production would prove nothing.
const int _ftsWideningVersion = 8;

/// The migration that added `recipes.variation_count` and backfilled it. From
/// this start version on, the seed already carries the column, so the
/// post-upgrade check is preservation rather than backfill (see below).
const int _variationCountVersion = 7;

const String _sourceSlug = 'atk-tv-2023';

/// The corpus's own `source.yaml` identity, verbatim.
const String _sourceName =
    "The Complete America's Test Kitchen TV Show Cookbook 2001–2023";
const Map<String, Object?> _sourceMeta = {'isbn': '9781954210110'};

/// Value of the seeded [SaltDatabase.ftsWidenedSetting] row for a healthy v8.
const String _ftsWidenedValue = '2026-07-16T02:11:15.000Z';

/// Value of the seeded [servesBackfillSetting] row — the completion timestamp
/// the backfill records. Compared byte-exact after the upgrade: corrupt this
/// marker and the once-per-database backfill re-runs over a live library.
final String _servesBackfillValue = DateTime.utc(
  2026,
  3,
  4,
  5,
  6,
  7,
).toIso8601String();

/// Corpus recipes chosen to cover all three shapes migration 007 must handle,
/// plus the technique text migration 008 also widens the index to. Their
/// subsection/variation/technique content is verified from the real files in
/// the first corpus-backed test — nothing here is assumed from the filename.

/// Subsections that are all `kind: variation`, carry their own ingredient
/// lines (invisible to a pre-008 narrow FTS row), and a non-empty `tags` list
/// so the `tag_styles` seed can point at a tag that really exists.
const String _withVariations = '0859-marbled-blueberry-bundt-cake.yaml';

/// 1 subsection, `kind: component` — the "has subsections, zero variations"
/// case, which the backfill must count as 0 rather than as 1.
const String _subsectionsNoVariations = '0093-cuban-style-picadillo.yaml';

/// No subsections at all — the backfill's zero case. Also the recipe the
/// recorded real FDC payloads in `test/fixtures/fdc/` were captured against,
/// so the seeded nutrition rows can be real engine output (see
/// [_captureNutritionRows]) instead of invented values.
const String _noSubsections = '0857-rich-chocolate-bundt-cake.yaml';

/// Non-empty `techniques` — the other half of what migration 008 widens the
/// FTS row to (step captions fold into `directions`, heading/description into
/// `background`). 221 of the 1,198 corpus recipes carry techniques.
const String _withTechniques = '0292-new-england-lobster-roll.yaml';

/// Words of five or more letters, lowercased — the candidate pool the
/// tracer terms are drawn from.
Iterable<String> _words(String text) =>
    RegExp('[a-z]{5,}').allMatches(text.toLowerCase()).map((m) => m.group(0)!);

/// The text a **pre-008** FTS row could see for [recipe] — exactly the fields
/// `_rebuildFts` indexed before the widening (`git show 11f9dc7~1`): title,
/// category, tags, TOP-LEVEL ingredients and steps, notes, background and
/// prep notes. No subsection text and **no technique text**; both are what
/// 008 adds. Used to propose candidate tracer terms; the term is then
/// confirmed empirically against the seeded FTS table so the real
/// tokenizer/stemmer has the last word.
Set<String> _topLevelWords(Recipe recipe) => {
  ..._words(recipe.title),
  ..._words(recipe.category ?? ''),
  for (final tag in recipe.tags) ..._words(tag),
  for (final group in recipe.ingredients)
    for (final line in group.items) ..._words(line.raw),
  for (final step in recipe.steps) ..._words(step.text),
  ..._words(recipe.notes ?? ''),
  ..._words(recipe.background ?? ''),
  ..._words(recipe.prepNotes ?? ''),
};

/// Words reachable only through [recipe]'s subsections — exactly the text
/// migration 008 adds to the index.
Set<String> _subsectionWords(Recipe recipe) => {
  for (final sub in recipe.subsections) ...[
    ..._words(sub.title ?? ''),
    ..._words(sub.body ?? ''),
    for (final group in sub.ingredients ?? const <IngredientGroup>[])
      for (final line in group.items) ..._words(line.raw),
    for (final step in sub.steps ?? const <RecipeStep>[]) ..._words(step.text),
  ],
};

/// Words in [recipe]'s technique STEP CAPTIONS — one of the two technique
/// paths migration 008 opens: `_rebuildFts` folds these into `directions`.
Set<String> _techniqueCaptionWords(Recipe recipe) => {
  for (final technique in recipe.techniques)
    for (final step in technique.steps) ..._words(step.caption),
};

/// Words in [recipe]'s technique HEADINGS and DESCRIPTIONS — the other
/// technique path: `_rebuildFts` folds these into `background`.
Set<String> _techniqueProseWords(Recipe recipe) => {
  for (final technique in recipe.techniques) ...[
    ..._words(technique.heading ?? ''),
    ..._words(technique.description ?? ''),
  ],
};

/// All technique text — the half of the 008 widening that no subsection
/// carries.
Set<String> _techniqueWords(Recipe recipe) => {
  ..._techniqueCaptionWords(recipe),
  ..._techniqueProseWords(recipe),
};

/// Number of `variation` subsections in [recipe], derived from the real
/// document exactly the way migration 007's SQL and `upsertRecipe` both
/// define it. Never hardcoded on either side of an assertion.
int _variationCount(Recipe recipe) =>
    recipe.subsections.where((sub) => sub.kind == 'variation').length;

/// Applies `migrations[0 .. version-1]` statement by statement and stamps
/// `PRAGMA user_version`, reproducing the schema as it shipped at [version].
void _applyPrefix(Database raw, int version) {
  for (var index = 0; index < version; index += 1) {
    for (final statement in migrations[index]) {
      raw.execute(statement);
    }
  }
  raw.execute('PRAGMA user_version = $version');
}

/// The nutrition tables migration 005 adds, each with the column that gives a
/// deterministic read order, so captured rows and post-upgrade rows line up.
/// Migrations 006–008 never touch them, so a row captured at head is exactly
/// the row a v5 deployment holds.
const Map<String, String> _nutritionTables = {
  'fdc_search_cache': 'query',
  'fdc_food_cache': 'fdc_id',
  'ingredient_matches': 'position',
  'recipe_nutrition': 'recipe_id',
};

/// Every nutrition row the REAL engine writes for [recipe] when it runs
/// against the RECORDED REAL USDA payloads in `test/fixtures/fdc/` — the same
/// fixtures `nutrition_engine_test.dart` computes its label from.
///
/// Nutrition values have no corpus counterpart (they come from the FDC API),
/// so they are captured from production code over recorded real responses
/// rather than invented: what gets seeded below is byte-for-byte what a real
/// deployment holds before the upgrade, down to FDC's own `data_type`
/// spelling.
Future<Map<String, List<Map<String, Object?>>>> _captureNutritionRows(
  Recipe recipe,
) async {
  final dir = Directory.systemTemp.createTempSync('salt_migr_nutrition');
  final path = '${dir.path}/salt.db';
  try {
    final db = SaltDatabase.open(path)
      ..upsertSource(
        slug: _sourceSlug,
        name: _sourceName,
        type: 'epub',
        meta: _sourceMeta,
      )
      ..upsertRecipe(
        recipe,
        sourceSlug: _sourceSlug,
        contentHash: contentHashOf(recipe),
      );
    await matchAndCompute(db, FixtureProvider(), recipe);
    db.dispose();

    final raw = sqlite3.open(path);
    final captured = {
      for (final entry in _nutritionTables.entries)
        entry.key: [
          for (final row in raw.select(
            // Both names are literals from [_nutritionTables], never input.
            'SELECT * FROM ${entry.key} ORDER BY ${entry.value}',
          ))
            {for (final column in row.keys) column: row[column] as Object?},
        ],
    };
    raw.dispose();
    return captured;
  } finally {
    dir.deleteSync(recursive: true);
  }
}

/// Writes [rows] back into [table] verbatim, column for column.
void _replay(Database raw, String table, List<Map<String, Object?>> rows) {
  for (final row in rows) {
    // Migration 019's `host_id` is generated: SQLite refuses a value for it
    // (and no version below 19 has the column).
    final columns = row.keys.where((column) => column != 'host_id').toList();
    raw.execute(
      // `table` is a literal from [_nutritionTables]; the column names come
      // from the schema itself. Neither is external input.
      'INSERT INTO $table (${columns.join(', ')}) '
      'VALUES (${List.filled(columns.length, '?').join(', ')})',
      [for (final column in columns) row[column]],
    );
  }
}

/// Everything the seeder wrote, so the post-upgrade assertions compare against
/// the exact bytes that went in rather than against a recomputed guess.
class _Seed {
  _Seed({
    required this.docs,
    required this.hashes,
    required this.ingredientCounts,
    required this.tagNames,
    required this.styledTag,
    required this.sessionTokenHash,
    required this.patTokenHash,
    required this.passwordHash,
    required this.noteBody,
  });

  final Map<String, String> docs;
  final Map<String, String> hashes;
  final Map<String, int> ingredientCounts;
  final Map<String, List<String>> tagNames;
  final String styledTag;
  final String sessionTokenHash;
  final String patTokenHash;
  final String passwordHash;
  final String noteBody;
}

/// Writes the pre-008 **narrow** FTS row for [recipe] — top-level text only,
/// a verbatim reproduction of `_rebuildFts` as it stood before migration 008
/// (`git show 11f9dc7~1:apps/server/lib/src/db/salt_database.dart`). Seeding
/// the widened content here would make the reindex assertion vacuous.
void _seedNarrowFts(Database raw, Recipe recipe, int rowid) {
  final tags = [for (final tag in recipe.tags) tag.toLowerCase().trim()].join(
    ' ',
  );
  final ingredients = [
    for (final group in recipe.ingredients)
      for (final line in group.items) line.raw,
  ].join('\n');
  final directions = [for (final step in recipe.steps) step.text].join('\n');
  raw.execute(
    'INSERT INTO recipe_fts '
    '(rowid, recipe_id, title, category, tags, ingredients, directions, '
    'notes, background, prep_notes) '
    'VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)',
    [
      rowid,
      recipe.id,
      recipe.title,
      recipe.category ?? '',
      tags,
      ingredients,
      directions,
      recipe.notes ?? '',
      recipe.background ?? '',
      recipe.prepNotes ?? '',
    ],
  );
}

/// Seeds a raw connection sitting at [version] with real corpus recipes plus
/// every side table that exists at that version.
_Seed _seed(
  Database raw,
  int version,
  List<Recipe> recipes, {
  required String passwordHash,
  required String sessionToken,
  required String patToken,
  required Map<String, List<Map<String, Object?>>> nutritionRows,
}) {
  raw.execute(
    'INSERT INTO sources (slug, name, type, meta) VALUES (?, ?, ?, ?)',
    [_sourceSlug, _sourceName, 'epub', jsonEncode(_sourceMeta)],
  );

  final docs = <String, String>{};
  final hashes = <String, String>{};
  final ingredientCounts = <String, int>{};
  final tagNames = <String, List<String>>{};
  final hasVariationCount = version >= _variationCountVersion;

  for (final recipe in recipes) {
    // Exactly what upsertRecipe persists: the mapped document as JSON, and
    // the SHA-256 of the canonical v2 YAML.
    final doc = jsonEncode(recipe.toMap());
    final hash = contentHashOf(recipe);
    docs[recipe.id] = doc;
    hashes[recipe.id] = hash;

    final columns = [
      'id',
      'slug',
      'source_slug',
      'title',
      'category',
      'servings_text',
      'serves_min',
      'serves_max',
      'prep_min',
      'cook_min',
      'total_min',
      'hero_image',
      if (hasVariationCount) 'variation_count',
      'doc',
      'content_hash',
    ];
    final values = <Object?>[
      recipe.id,
      recipe.slug,
      _sourceSlug,
      recipe.title,
      recipe.category,
      recipe.servings,
      recipe.serves?.min,
      recipe.serves?.max,
      recipe.times.prep,
      recipe.times.cook,
      recipe.times.total,
      recipe.images.hero,
      // A deployment already past 007 carries the correct count; the upgrade
      // must leave it alone rather than re-running the backfill.
      if (hasVariationCount) _variationCount(recipe),
      doc,
      hash,
    ];
    raw.execute(
      'INSERT INTO recipes (${columns.join(', ')}) '
      'VALUES (${List.filled(columns.length, '?').join(', ')})',
      values,
    );

    var position = 0;
    for (final group in recipe.ingredients) {
      for (final line in group.items) {
        raw.execute(
          'INSERT INTO recipe_ingredients '
          '(recipe_id, position, group_name, raw, item, prep, amounts) '
          'VALUES (?, ?, ?, ?, ?, ?, ?)',
          [
            recipe.id,
            position,
            group.group,
            line.raw,
            line.item,
            line.prep,
            jsonEncode([for (final amount in line.amounts) amount.toMap()]),
          ],
        );
        position += 1;
      }
    }
    ingredientCounts[recipe.id] = position;

    final names = <String>[];
    for (final tag in recipe.tags) {
      final name = tag.toLowerCase().trim();
      if (name.isEmpty || names.contains(name)) {
        continue;
      }
      names.add(name);
      raw.execute('INSERT OR IGNORE INTO tags (name) VALUES (?)', [name]);
      final tagId =
          raw.select('SELECT id FROM tags WHERE name = ?', [
                name,
              ]).first['id']
              as int;
      raw.execute(
        'INSERT OR IGNORE INTO recipe_tags (recipe_id, tag_id) VALUES (?, ?)',
        [recipe.id, tagId],
      );
    }
    names.sort();
    tagNames[recipe.id] = names;

    final rowid =
        raw.select('SELECT rowid FROM recipes WHERE id = ?', [
              recipe.id,
            ]).first['rowid']
            as int;
    _seedNarrowFts(raw, recipe, rowid);
  }

  // A real settings row (the serves backfill's once-per-database guard). The
  // key comes from production so renaming the constant cannot leave this test
  // seeding something nothing reads.
  raw.execute('INSERT INTO settings (key, value) VALUES (?, ?)', [
    servesBackfillSetting,
    _servesBackfillValue,
  ]);
  // A deployment that reached v8 the normal way completed its FTS reindex
  // and holds the marker. Seeding it is what makes the at-head case below a
  // real "healthy database" and not the stuck one (v8, narrow rows, no
  // marker) that the self-heal test seeds on purpose.
  if (version >= _ftsWideningVersion) {
    raw.execute('INSERT INTO settings (key, value) VALUES (?, ?)', [
      SaltDatabase.ftsWidenedSetting,
      _ftsWidenedValue,
    ]);
  }

  // import_jobs exists from 001; 006 adds three counters.
  final jobColumns = [
    'status',
    'source_path',
    'total',
    'done',
    'skipped',
    'failed',
    'log',
    if (version >= 6) ...['legacy', 'imported', 'updated'],
  ];
  final jobValues = <Object?>[
    'done',
    corpusRoot,
    recipes.length,
    recipes.length,
    0,
    0,
    jsonEncode(['imported ${recipes.length} recipes']),
    if (version >= 6) ...[0, recipes.length, 0],
  ];
  raw.execute(
    'INSERT INTO import_jobs (${jobColumns.join(', ')}) '
    'VALUES (${List.filled(jobColumns.length, '?').join(', ')})',
    jobValues,
  );

  final noteBody = recipes.first.notes ?? recipes.first.title;
  if (version >= 2) {
    raw
      ..execute(
        'INSERT INTO users (username, password_hash, role, '
        'must_change_password, disabled) VALUES (?, ?, ?, ?, ?)',
        ['admin', passwordHash, 'admin', 1, 0],
      )
      ..execute(
        'INSERT INTO sessions (token_hash, user_id, expires_at, remember, '
        'user_agent) VALUES (?, ?, ?, ?, ?)',
        [
          hashToken(sessionToken),
          1,
          DateTime.utc(2030).toIso8601String(),
          1,
          'salt-migration-test',
        ],
      )
      ..execute(
        'INSERT INTO api_tokens (user_id, name, prefix, token_hash, scope) '
        'VALUES (?, ?, ?, ?, ?)',
        [
          1,
          'kitchen tablet',
          patToken.substring(patMarker.length, patMarker.length + 12),
          hashToken(patToken),
          'read',
        ],
      );
  }
  final styledTag = tagNames.values
      .firstWhere(
        (names) => names.isNotEmpty,
        orElse: () => throw StateError(
          'none of the seeded corpus recipes carries a tag, so tag_styles '
          'cannot be seeded against real data — pick a tagged recipe',
        ),
      )
      .first;
  if (version >= 3) {
    // Style a tag that really exists on a seeded recipe.
    raw.execute(
      'INSERT INTO tag_styles (tag_name, icon, color, bg_color) '
      'VALUES (?, ?, ?, ?)',
      [styledTag, 'cake-slice', '#960000', '#f4e4e4'],
    );
  }
  if (version >= 4) {
    raw
      ..execute(
        'INSERT INTO user_favorites (user_id, recipe_id) VALUES (?, ?)',
        [1, recipes.first.id],
      )
      ..execute(
        'INSERT INTO user_notes (user_id, recipe_id, body) VALUES (?, ?, ?)',
        [1, recipes.first.id, noteBody],
      );
  }
  if (version >= 5) {
    // Real engine output over recorded real FDC payloads, replayed verbatim
    // (see [_captureNutritionRows]) — the rows a v5+ deployment really holds.
    for (final table in _nutritionTables.keys) {
      _replay(raw, table, [
        for (final row
            in nutritionRows[table]!
                .map(
                  (r) => version < _heldOnVersion
                      ? ({...r}..remove('held_on'))
                      : r,
                )
                .map(
                  (r) => version < _basisSetVersion
                      ? ({...r}..remove('basis_set'))
                      : r,
                )
                // RE-PIN (PB3 batch, v132): 024's line_sums, as 023's above.
                .map(
                  (r) => version < _lineSumsVersion
                      ? ({...r}..remove('line_sums'))
                      : r,
                )
                // RE-PIN (the eaten part, 2026-12-26): 026's, as above.
                .map(
                  (r) => version < _eatenPartVersion
                      ? ({...r}..remove('eaten_part'))
                      : r,
                )
                // RE-PIN (the eaten part, 2026-12-27): 027's, as above.
                .map(
                  (r) => version < _appsFoodVersion
                      ? ({...r}..remove('apps_food'))
                      : r,
                ))
          if (table == 'recipe_nutrition' && version < _totalsVersion)
            {
              for (final entry in row.entries)
                if (entry.key != 'totals' &&
                    entry.key != 'computing' &&
                    (entry.key != 'layout_seq' || version >= _layoutSeqVersion))
                  entry.key: entry.value,
            }
          else if (table == 'recipe_nutrition' && version < _markerVersion)
            {...row}..remove('computing')
          else if (table == 'ingredient_matches' && version < _holdVersion)
            {
              for (final entry in row.entries)
                if (!_compositeColumns.contains(entry.key) &&
                    entry.key != 'hold' &&
                    entry.key != 'derived_seq' &&
                    entry.key != 'retry_count' &&
                    (entry.key != 'item_key' || version >= _itemKeyVersion))
                  entry.key: entry.value,
            }
          else if (table == 'ingredient_matches' &&
              version < _derivedSeqVersion)
            {...row}
              ..remove('derived_seq')
              ..remove('retry_count')
              ..removeWhere((key, _) => _compositeColumns.contains(key))
          else if (table == 'ingredient_matches' && version < _retryVersion)
            {...row}
              ..remove('retry_count')
              ..removeWhere((key, _) => _compositeColumns.contains(key))
          else if (table == 'ingredient_matches' && version < _compositeVersion)
            {...row}..removeWhere((key, _) => _compositeColumns.contains(key))
          else
            row,
      ]);
    }
    // Job bookkeeping, not nutrition data: one completed run over one recipe.
    raw.execute(
      'INSERT INTO nutrition_jobs (status, total, done, failed, log) '
      'VALUES (?, ?, ?, ?, ?)',
      ['done', 1, 1, 0, jsonEncode(<String>[])],
    );
  }

  return _Seed(
    docs: docs,
    hashes: hashes,
    ingredientCounts: ingredientCounts,
    tagNames: tagNames,
    styledTag: styledTag,
    sessionTokenHash: hashToken(sessionToken),
    patTokenHash: hashToken(patToken),
    passwordHash: passwordHash,
    noteBody: noteBody,
  );
}

int _count(Database raw, String sql, [List<Object?> params = const []]) =>
    raw.select('SELECT COUNT(*) AS n FROM $sql', params).first['n'] as int;

/// Column names of [table] as the connection currently sees them.
List<String> _columnNames(Database raw, String table) => [
  // `table` is a literal from this file, never external input; PRAGMA does
  // not accept bound parameters.
  for (final row in raw.select('PRAGMA table_info($table)'))
    row['name'] as String,
];

void main() {
  // ---- Corpus-free: these must run in CI, which has no ATK corpus. ----

  test('the version -> capability table covers every shipped migration', () {
    expect(
      _capabilityByVersion.keys.toList()..sort(),
      [for (var v = 1; v <= migrations.length; v += 1) v],
      reason:
          'migrations.length is ${migrations.length} but _capabilityByVersion '
          'describes versions ${_capabilityByVersion.keys.toList()..sort()}. '
          'Add the new migration here (and teach _seed what it can hold) so '
          'the populated-upgrade loop covers it instead of silently skipping.',
    );
  });

  test('every migration prefix applies cleanly and then upgrades to head', () {
    for (var version = 1; version <= migrations.length; version += 1) {
      final dir = Directory.systemTemp.createTempSync('salt_migr_empty');
      final path = '${dir.path}/salt.db';
      try {
        final raw = sqlite3.open(path);
        _applyPrefix(raw, version);
        expect(
          raw.select('PRAGMA user_version').first.columnAt(0),
          version,
          reason: 'prefix of $version migrations should stamp version $version',
        );
        raw.dispose();

        SaltDatabase.open(path).dispose();

        final after = sqlite3.open(path);
        expect(
          after.select('PRAGMA user_version').first.columnAt(0),
          migrations.length,
          reason: 'opening a v$version database must migrate to head',
        );
        after.dispose();
      } finally {
        dir.deleteSync(recursive: true);
      }
    }
  });

  test('migration 018 refuses a malformed composite row', () {
    // Synthesized negative inputs (the corpus cannot supply a malformed
    // row): each write breaks one CHECK of the four columns 018 adds. The
    // well-formed shapes are written too, so the refusals are the CHECKs.
    final dir = Directory.systemTemp.createTempSync('salt_migr_018');
    try {
      SaltDatabase.open('${dir.path}/salt.db').dispose();
      final raw = sqlite3.open('${dir.path}/salt.db');
      var position = 0;
      void write(String columns, List<Object?> values) => raw.execute(
        'INSERT INTO ingredient_matches (recipe_id, position, raw, '
        'confidence, status, $columns) VALUES (?, ?, ?, ?, ?, '
        '${List.filled(values.length, '?').join(', ')})',
        ['r', position++, 'line', 1, 'auto', ...values],
      );
      expect(
        raw.select('PRAGMA user_version').first.columnAt(0),
        migrations.length,
      );
      write('child_recipe_id, child_share', ['c', 0.5]);
      write('parts', ['[{"fdc_id":1,"grams":2}]']);
      for (final (columns, values) in [
        ('child_recipe_id, child_share', ['c', 0]),
        ('child_recipe_id, child_share', ['c', -1]),
        ('parts', ['{"fdc_id":1}']),
        ('parts', ['not json']),
        ('child_recipe_id, parts', ['c', '[]']),
      ]) {
        expect(
          () => write(columns, values),
          throwsA(isA<SqliteException>()),
          reason: '$columns = $values must be refused',
        );
      }
      raw.dispose();
    } finally {
      dir.deleteSync(recursive: true);
    }
  });

  test('migration 026 refuses an eaten part that is no part of a line', () {
    // SYNTHESIZED negative inputs: none of the line, less than none, more than
    // the line; the well-formed ones prove the CHECK. (Any part of a line fits
    // the column, and 1, "All": the five on offer are the PUT's.)
    final dir = Directory.systemTemp.createTempSync('salt_migr_026');
    try {
      SaltDatabase.open('${dir.path}/salt.db').dispose();
      final raw = sqlite3.open('${dir.path}/salt.db');
      var position = 0;
      void write(Object? part) => raw.execute(
        'INSERT INTO ingredient_matches (recipe_id, position, raw, '
        'confidence, status, eaten_part) VALUES (?, ?, ?, ?, ?, ?)',
        ['r', position++, 'line', 1, 'overridden', part],
      );
      for (final part in [null, ...eatenParts, 0.6, 1]) {
        write(part);
      }
      for (final part in [0, -0.5, 1.5]) {
        expect(
          () => write(part),
          throwsA(isA<SqliteException>()),
          reason: '$part must be refused',
        );
      }
      raw.dispose();
    } finally {
      dir.deleteSync(recursive: true);
    }
  });

  test('migration 025 refuses a malformed typed food', () {
    // SYNTHESIZED negative inputs: each write breaks one CHECK or
    // the unique name of `typed_foods`; the well-formed ones prove it.
    final dir = Directory.systemTemp.createTempSync('salt_migr_025');
    try {
      SaltDatabase.open('${dir.path}/salt.db').dispose();
      final raw = sqlite3.open('${dir.path}/salt.db');
      void write(Object? id, Object? name, Object? serving, Object? figures) =>
          raw.execute(
            'INSERT INTO typed_foods (id, name, serving, figures) '
            'VALUES (?, ?, ?, ?)',
            [id, name, serving, figures],
          );
      const ok = '{"energy":0.0}';
      write(2000000001, 'a', '1 g', ok);
      write(0x7fffffff, 'b', '1 g', '{"energy":10,"fat":0.5}');
      for (final (id, name, serving, figures) in [
        (5, 'c', '1 g', ok),
        (2000000000, 'c', '1 g', ok),
        (0x80000000, 'c', '1 g', ok),
        (2000000002, '', '1 g', ok),
        (2000000002, null, '1 g', ok),
        (2000000002, 'c', '', ok),
        (2000000002, 'c', null, ok),
        (2000000002, 'c', '1 g', null),
        (2000000002, 'c', '1 g', 'not json'),
        // SQLite's relaxed JSON, which `jsonDecode` cannot read back.
        (2000000002, 'c', '1 g', '{energy:10}'),
        // No Calories: json_type is NULL there, which a bare IN lets pass.
        (2000000002, 'c', '1 g', '{"fat":0.5}'),
        (2000000002, 'c', '1 g', '{"energy":"10"}'),
        (2000000002, 'c', '1 g', '{"energy":null}'),
        // A name taken, capitals and outer spaces aside (`typed_foods_name`).
        (2000000002, 'a', '2 g', ok),
        (2000000002, ' A ', '2 g', ok),
      ]) {
        expect(
          () => write(id, name, serving, figures),
          throwsA(isA<SqliteException>()),
          reason: '$id, $name, $serving, $figures must be refused',
        );
      }
      write(2000000002, 'c', '1 g', ok);
      raw.dispose();
    } finally {
      dir.deleteSync(recursive: true);
    }
  });

  test('a fresh database is marked FTS-widened at its first open', () {
    // No rows to reindex, so the marker is written at once and every later
    // boot skips the pass. The MARKER is the key, not the start version: a
    // reindex keyed on "started below v8" ran exactly once, after the loop
    // had already committed version 8, so a single undecodable row made it
    // throw once and never run again.
    final dir = Directory.systemTemp.createTempSync('salt_migr_fresh');
    try {
      final db = SaltDatabase.open('${dir.path}/salt.db');
      expect(db.getSetting(SaltDatabase.ftsWidenedSetting), isNotNull);
      db.dispose();
    } finally {
      dir.deleteSync(recursive: true);
    }
  });

  test('a database written by a NEWER release is refused', () {
    // Rollback is the one way a set marker ends up over narrow rows: a
    // pre-008 build opens a v8 file without complaint (008's SQL is a no-op),
    // writes narrow FTS rows, and the re-upgrade trusts the marker. No build
    // can safely drive a schema it does not know; refuse instead.
    final dir = Directory.systemTemp.createTempSync('salt_migr_newer');
    final path = '${dir.path}/salt.db';
    try {
      SaltDatabase.open(path).dispose();
      sqlite3.open(path)
        ..execute('PRAGMA user_version = ${migrations.length + 1}')
        ..dispose();
      expect(
        () => SaltDatabase.open(path),
        throwsA(
          isA<StateError>().having(
            (e) => e.message,
            'message',
            contains('newer release'),
          ),
        ),
      );
    } finally {
      dir.deleteSync(recursive: true);
    }
  });

  test(
    'a lock held by another connection defers the reindex, not the boot',
    () async {
      // With the marker absent, open() takes the write lock for the reindex.
      // A connection holding a write transaction past busy_timeout (5 s) —
      // an operator's sqlite3 shell mid-transaction — must not turn that into
      // a failed boot: the marker stays absent, the pass runs next time.
      // This test genuinely waits out busy_timeout, so it costs ~5 s.
      final dir = Directory.systemTemp.createTempSync('salt_migr_locked');
      final path = '${dir.path}/salt.db';
      final records = <LogRecord>[];
      final subscription = Logger.root.onRecord.listen(records.add);
      addTearDown(subscription.cancel);
      try {
        SaltDatabase.open(path).dispose(); // fresh: marked at once
        sqlite3.open(path)
          ..execute('DELETE FROM settings WHERE key = ?', [
            SaltDatabase.ftsWidenedSetting,
          ])
          ..dispose();
        final holder = Isolate.run(() {
          final lock = sqlite3.open(path)..execute('BEGIN IMMEDIATE');
          sleep(const Duration(milliseconds: 6500));
          lock
            ..execute('COMMIT')
            ..dispose();
        });
        await Future<void>.delayed(const Duration(milliseconds: 300));

        final db = SaltDatabase.open(path); // must NOT throw
        expect(
          db.getSetting(SaltDatabase.ftsWidenedSetting),
          isNull,
          reason: 'deferred, not done: the marker stays absent for next boot',
        );
        db.dispose();
        expect(
          records.where(
            (r) => r.level >= Level.WARNING && r.message.contains('deferred'),
          ),
          isNotEmpty,
          reason: 'the deferral is announced, not silent',
        );
        await holder;
      } finally {
        dir.deleteSync(recursive: true);
      }
    },
  );

  // ---- Corpus-backed: the populated upgrade. ----

  group('populated upgrade from every shipped version', () {
    late Recipe withVariations;
    late Recipe subsectionsOnly;
    late Recipe plain;
    late Recipe withTechniques;
    late List<Recipe> recipes;
    late String passwordHash;
    late String sessionToken;
    late String patToken;
    late Map<String, List<Map<String, Object?>>> nutritionRows;

    setUpAll(() async {
      withVariations = loadCorpusRecipe(_withVariations);
      subsectionsOnly = loadCorpusRecipe(_subsectionsNoVariations);
      plain = loadCorpusRecipe(_noSubsections);
      withTechniques = loadCorpusRecipe(_withTechniques);
      recipes = [withVariations, subsectionsOnly, plain, withTechniques];
      // Real nutrition rows for the one seeded recipe the recorded FDC
      // fixtures were captured against.
      nutritionRows = await _captureNutritionRows(plain);
      // Real production credential material, so the rows that survive the
      // upgrade are the shapes production actually stores.
      passwordHash = await PasswordHasher(
        random: Random(20260728),
      ).hash('correct horse battery staple');
      sessionToken = generateOpaqueToken();
      patToken = generatePat().token;
    });

    test('the chosen corpus recipes cover the 007 shapes and 008 text', () {
      expect(
        _variationCount(withVariations),
        greaterThan(0),
        reason: '$_withVariations must carry variations',
      );
      expect(
        subsectionsOnly.subsections,
        isNotEmpty,
        reason: '$_subsectionsNoVariations must carry subsections',
      );
      expect(
        _variationCount(subsectionsOnly),
        0,
        reason: '$_subsectionsNoVariations must carry none of kind variation',
      );
      expect(
        plain.subsections,
        isEmpty,
        reason: '$_noSubsections must carry no subsections',
      );
      expect(
        _subsectionWords(withVariations).difference(
          _topLevelWords(withVariations),
        ),
        isNotEmpty,
        reason: 'the 008 assertion needs subsection-only vocabulary',
      );
      expect(
        withTechniques.techniques,
        isNotEmpty,
        reason:
            '$_withTechniques must carry techniques — the other half of the '
            '008 widening, which no other seeded recipe exercises',
      );
      final elsewhere = {
        for (final recipe in recipes) ...[
          ..._topLevelWords(recipe),
          ..._subsectionWords(recipe),
        ],
      };
      expect(
        _techniqueWords(withTechniques).difference(elsewhere),
        isNotEmpty,
        reason:
            'the 008 technique assertions need vocabulary reachable ONLY '
            'through technique text, so the subsection half of the widening '
            'cannot satisfy them',
      );
      expect(
        _techniqueCaptionWords(withTechniques)
            .difference(_techniqueProseWords(withTechniques))
            .difference(elsewhere),
        isNotEmpty,
        reason: 'the captions -> directions fold needs its own tracer pool',
      );
      expect(
        _techniqueProseWords(withTechniques)
            .difference(_techniqueCaptionWords(withTechniques))
            .difference(elsewhere),
        isNotEmpty,
        reason:
            'the heading/description -> background fold needs its own tracer '
            'pool',
      );
      expect(
        withVariations.tags,
        isNotEmpty,
        reason: 'tag_styles must be seeded against a tag that really exists',
      );
    });

    test('the seeded nutrition rows are real engine output over real FDC '
        'payloads', () {
      final matches = nutritionRows['ingredient_matches']!;
      // A food the compute built from its search hit (the detail is fetched
      // only when the grams need its portions) is in a captured search
      // answer instead of the food cache.
      final foods = {
        for (final row in nutritionRows['fdc_search_cache']!)
          for (final hit in jsonDecode(row['response']! as String) as List)
            (hit as Map<String, dynamic>)['fdc_id']! as int: hit,
        for (final row in nutritionRows['fdc_food_cache']!)
          row['fdc_id']! as int:
              jsonDecode(row['response']! as String) as Map<String, dynamic>,
      };
      final matched = [
        for (final row in matches)
          if (row['fdc_id'] != null) row,
      ];
      expect(
        matched,
        isNotEmpty,
        reason:
            'the recorded fixtures must still match ${plain.slug}, otherwise '
            'the seeded nutrition rows are empty ballast',
      );
      for (final row in matched) {
        final food = foods[row['fdc_id']! as int];
        expect(
          food,
          isNotNull,
          reason:
              'every matched fdc_id must be in the captured food cache or '
              'a captured search answer',
        );
        expect(
          row['data_type'],
          food!['data_type'],
          reason:
              "the stored data_type must be FDC's own spelling, straight "
              'from the recorded payload — never a made-up variant',
        );
      }
      expect(
        nutritionRows['recipe_nutrition'],
        hasLength(1),
        reason: 'the engine computes one totals row for the recipe',
      );
      final dir = Directory.systemTemp.createTempSync('salt-hash');
      addTearDown(() => dir.deleteSync(recursive: true));
      final db = SaltDatabase.open('${dir.path}/salt.db');
      addTearDown(db.dispose);
      expect(
        nutritionRows['recipe_nutrition']!.single['ingredients_hash'],
        ingredientsHashOf(plain, ResolverMemo(db)),
        reason: 'the totals row must be keyed to the real corpus recipe',
      );
    });

    for (
      var startVersion = 1;
      startVersion <= migrations.length;
      startVersion += 1
    ) {
      final atHead = startVersion == migrations.length;
      final expectReindex = startVersion < _ftsWideningVersion;

      test('v$startVersion populated -> v${migrations.length}'
          '${atHead ? ' (no-op)' : ''}', () {
        final dir = Directory.systemTemp.createTempSync('salt_migr_pop');
        final path = '${dir.path}/salt.db';
        late _Seed seed;
        late String subsectionTerm;
        late String techniqueCaptionTerm;
        late String techniqueProseTerm;
        try {
          // --- build a real deployment sitting at startVersion ---
          final raw = sqlite3.open(path)..execute('PRAGMA foreign_keys = ON');
          _applyPrefix(raw, startVersion);
          seed = _seed(
            raw,
            startVersion,
            recipes,
            passwordHash: passwordHash,
            sessionToken: sessionToken,
            patToken: patToken,
            nutritionRows: nutritionRows,
          );

          /// Picks a term the seeded narrow index genuinely cannot find, out
          /// of [pool] — confirmed by running the real FTS matcher, so
          /// stemming and the other seeded recipes are accounted for rather
          /// than guessed at.
          String tracer(Set<String> pool, String what) {
            final candidates = pool.toList()..sort();
            return candidates.firstWhere(
              (word) =>
                  _count(raw, 'recipe_fts WHERE recipe_fts MATCH ?', [
                    word,
                  ]) ==
                  0,
              orElse: () => throw StateError(
                'no $what term is invisible to the narrow index; candidates '
                'were $candidates',
              ),
            );
          }

          // Everything the seeded corpus already says outside the text 008
          // adds — subtracted from every tracer pool, so each tracer can only
          // come back through the one code path it is named for.
          final seededElsewhere = {
            for (final recipe in recipes) ...[
              ..._topLevelWords(recipe),
              ..._subsectionWords(recipe),
            ],
          };
          subsectionTerm = tracer(
            _subsectionWords(withVariations).difference({
              for (final recipe in recipes) ..._topLevelWords(recipe),
            }),
            'subsection-only',
          );
          // The two technique paths get a tracer each: _rebuildFts folds step
          // captions into `directions` and heading/description into
          // `background`. Delete either fold and the matching tracer stops
          // coming back.
          techniqueCaptionTerm = tracer(
            _techniqueCaptionWords(withTechniques)
                .difference(_techniqueProseWords(withTechniques))
                .difference(seededElsewhere),
            'technique-caption-only',
          );
          techniqueProseTerm = tracer(
            _techniqueProseWords(withTechniques)
                .difference(_techniqueCaptionWords(withTechniques))
                .difference(seededElsewhere),
            'technique-heading/description-only',
          );

          // The seeded file really is the OLD shape: without this, a v1 case
          // could be silently seeding a v8 schema and every "the migration
          // did its work" assertion below would be vacuous.
          expect(
            _columnNames(raw, 'recipes'),
            startVersion >= 7
                ? contains('variation_count')
                : isNot(contains('variation_count')),
            reason: 'recipes.variation_count arrives with migration 007',
          );
          expect(
            _columnNames(raw, 'import_jobs'),
            startVersion >= 6
                ? contains('imported')
                : isNot(contains('imported')),
            reason: 'import_jobs.imported arrives with migration 006',
          );
          for (final table in [
            'users',
            'tag_styles',
            'user_notes',
            'recipe_nutrition',
          ]) {
            final since = {
              'users': 2,
              'tag_styles': 3,
              'user_notes': 4,
              'recipe_nutrition': 5,
            }[table]!;
            expect(
              _count(raw, "sqlite_master WHERE type = 'table' AND name = ?", [
                table,
              ]),
              startVersion >= since ? 1 : 0,
              reason:
                  '$table exists from v$since '
                  '(${_capabilityByVersion[since]})',
            );
          }
          raw.dispose();

          // --- the upgrade under test ---
          final db = SaltDatabase.open(path);
          List<String> idsFor(String term) => [
            for (final card
                in db
                    .searchCards(
                      compileSearch(parseSearchQuery(term).root!),
                      page: 1,
                      limit: 50,
                    )
                    .items)
              card.id,
          ];
          // Every path the 008 widening opens, one tracer each.
          for (final (term, recipe, where) in [
            (subsectionTerm, withVariations, 'inside a subsection of'),
            (
              techniqueCaptionTerm,
              withTechniques,
              'inside a technique step caption of',
            ),
            (
              techniqueProseTerm,
              withTechniques,
              'inside a technique heading/description of',
            ),
          ]) {
            if (expectReindex) {
              expect(
                idsFor(term),
                contains(recipe.id),
                reason:
                    '"$term" appears only $where ${recipe.slug}; after '
                    'upgrading from v$startVersion across the 008 widening '
                    'the Dart reindex must have made it findable through the '
                    'real search path',
              );
            } else {
              expect(
                idsFor(term),
                isNot(contains(recipe.id)),
                reason:
                    'a database at v${migrations.length} that HOLDS the '
                    'completion marker must not be reindexed — the narrow '
                    'tracer rows prove _migrate honoured it. (A v8 database '
                    'WITHOUT the marker is the stuck case and IS reindexed; '
                    'see the self-heal test.)',
              );
            }
          }
          // The pre-existing narrow content still resolves either way.
          final titleWord = _words(withVariations.title).first;
          expect(
            idsFor(titleWord),
            contains(withVariations.id),
            reason: 'the upgrade must not drop existing FTS rows',
          );
          expect(db.recipeCount(), recipes.length);
          db.dispose();

          // --- inspect the migrated file directly ---
          final after = sqlite3.open(path);
          expect(
            after.select('PRAGMA user_version').first.columnAt(0),
            migrations.length,
          );

          for (final recipe in recipes) {
            final rows = after.select(
              'SELECT doc, content_hash, slug, title, variation_count '
              'FROM recipes WHERE id = ?',
              [recipe.id],
            );
            expect(rows, hasLength(1), reason: '${recipe.id} must survive');
            final row = rows.first;
            expect(
              row['doc'],
              seed.docs[recipe.id],
              reason: 'the stored document must be byte-identical',
            );
            expect(row['content_hash'], seed.hashes[recipe.id]);
            expect(row['slug'], recipe.slug);
            // For startVersion < 7 this is genuinely independent: the SQL
            // backfill computed the column and Dart computed the expectation.
            // For startVersion >= 7 it is only a PRESERVATION check — _seed
            // wrote _variationCount(recipe) into the column itself, so the
            // two sides are the same expression and all this pins is that the
            // upgrade did not clobber the value. Do not read the v7/v8 rows
            // as backfill coverage.
            expect(
              row['variation_count'],
              _variationCount(recipe),
              reason: startVersion >= _variationCountVersion
                  ? 'the upgrade must preserve the stored variation_count for '
                        '${recipe.slug} (it predates this start version)'
                  : 'migration 007 must count only kind == variation for '
                        '${recipe.slug} '
                        '(${recipe.subsections.length} subsections)',
            );
            expect(
              _count(after, 'recipe_ingredients WHERE recipe_id = ?', [
                recipe.id,
              ]),
              seed.ingredientCounts[recipe.id],
            );
            final tags = after.select(
              'SELECT t.name AS name FROM recipe_tags rt '
              'JOIN tags t ON t.id = rt.tag_id '
              'WHERE rt.recipe_id = ? ORDER BY t.name',
              [recipe.id],
            );
            expect(
              [for (final tag in tags) tag['name']],
              seed.tagNames[recipe.id],
            );
          }

          expect(
            after.select('SELECT value FROM settings WHERE key = ?', [
              servesBackfillSetting,
            ]).single['value'],
            _servesBackfillValue,
            reason:
                'the serves-backfill marker must come back byte-identical — '
                'corrupt it and the once-per-database backfill re-runs over a '
                'live library',
          );
          final job = after.select('SELECT * FROM import_jobs').first;
          expect(job['done'], recipes.length);
          expect(job['total'], recipes.length);
          expect(
            job['imported'],
            startVersion >= 6 ? recipes.length : 0,
            reason: startVersion >= 6
                ? 'seeded counters must survive'
                : 'migration 006 adds the column with DEFAULT 0',
          );

          if (startVersion >= 2) {
            final user = after.select('SELECT * FROM users').single;
            expect(user['username'], 'admin');
            expect(user['password_hash'], seed.passwordHash);
            expect(user['role'], 'admin');
            expect(user['must_change_password'], 1);
            expect(
              after.select(
                'SELECT user_id FROM sessions WHERE token_hash = ?',
                [
                  seed.sessionTokenHash,
                ],
              ).single['user_id'],
              user['id'],
            );
            expect(
              after.select(
                'SELECT scope FROM api_tokens WHERE token_hash = ?',
                [seed.patTokenHash],
              ).single['scope'],
              'read',
            );
          }
          if (startVersion >= 3) {
            final style = after.select('SELECT * FROM tag_styles').single;
            expect(style['tag_name'], seed.styledTag);
            expect(style['color'], '#960000');
          }
          if (startVersion >= 4) {
            expect(
              after
                  .select('SELECT recipe_id FROM user_favorites')
                  .single['recipe_id'],
              recipes.first.id,
            );
            expect(
              after.select('SELECT body FROM user_notes').single['body'],
              seed.noteBody,
            );
          }
          if (startVersion >= 5) {
            // Every nutrition row, every column, byte-identical to the real
            // engine output that was seeded. The one exception is the column
            // 009 adds: a pre-009 database comes through the upgrade with
            // item_key NULL — SQL cannot derive it — and the boot-time
            // backfill is what keys it. Run that pass, then demand identity.
            void expectIdentical({required bool keysExpected}) {
              for (final entry in _nutritionTables.entries) {
                final expected = nutritionRows[entry.key]!;
                final rows = after.select(
                  'SELECT * FROM ${entry.key} ORDER BY ${entry.value}',
                );
                expect(
                  rows,
                  hasLength(expected.length),
                  reason: '${entry.key} must survive the upgrade intact',
                );
                for (final (index, row) in rows.indexed) {
                  final actual = {
                    for (final column in row.keys)
                      column: row[column] as Object?,
                  };
                  if (entry.key == 'recipe_nutrition' &&
                      startVersion < _totalsVersion) {
                    expect(
                      actual.remove('totals'),
                      isNull,
                      reason: 'nothing at open fills the totals 015 adds',
                    );
                  }
                  // RE-PIN (PB3 batch, v132): 024's line_sums as 015's
                  // totals — a head capture carries the sums, an upgraded
                  // database NULL until a compute.
                  if (entry.key == 'recipe_nutrition' &&
                      startVersion < _lineSumsVersion) {
                    expect(
                      actual.remove('line_sums'),
                      isNull,
                      reason: 'nothing at open fills the line sums 024 adds',
                    );
                  }
                  final wantTotals =
                      entry.key == 'recipe_nutrition' &&
                          startVersion < _totalsVersion
                      ? ({...expected[index]}..remove('totals'))
                      : expected[index];
                  final want =
                      entry.key == 'recipe_nutrition' &&
                          startVersion < _lineSumsVersion
                      ? ({...wantTotals}..remove('line_sums'))
                      : wantTotals;
                  if (entry.key == 'recipe_nutrition' &&
                      startVersion < _layoutSeqVersion) {
                    expect(
                      actual.remove('layout_seq'),
                      0,
                      reason:
                          '013 backfills the stamp layout from '
                          'recipe_layout: none seeded, 0',
                    );
                    expect(actual, {...want}..remove('layout_seq'));
                    continue;
                  }
                  if (entry.key == 'ingredient_matches' && !keysExpected) {
                    expect(
                      actual.remove('item_key'),
                      isNull,
                      reason:
                          'nothing at open fills item_key for a pre-009 row',
                    );
                    expect(actual, {...expected[index]}..remove('item_key'));
                    continue;
                  }
                  expect(
                    actual,
                    want,
                    reason: '${entry.key} row $index must come back unchanged',
                  );
                }
              }
            }

            expectIdentical(keysExpected: startVersion >= _itemKeyVersion);
            // 019: every seeded row is its own host (no section key existed
            // before v44), and the FK on the generated column holds.
            if (migrations.length >= _hostIdVersion) {
              expect(
                _count(
                  after,
                  'ingredient_matches WHERE host_id IS NOT recipe_id',
                ),
                0,
              );
              expect(after.select('PRAGMA foreign_key_check'), isEmpty);
            }
            // 020: each table's `host_id` index, and the dead-section drop
            // and the cascade read it — SEARCH, never SCAN (v47 F9).
            if (migrations.length >= _hostIndexVersion) {
              for (final (table, index) in [
                ('ingredient_matches', 'idx_matches_host'),
                ('recipe_nutrition', 'idx_nutrition_host'),
                ('recipe_layout', 'idx_layout_host'),
              ]) {
                expect(
                  _count(
                    after,
                    "sqlite_master WHERE type = 'index' AND name = ? "
                    'AND tbl_name = ?',
                    [index, table],
                  ),
                  1,
                );
                expect(
                  [
                    for (final row in after.select(
                      'EXPLAIN QUERY PLAN DELETE FROM $table '
                      'WHERE host_id = ? AND recipe_id <> host_id',
                      ['h'],
                    ))
                      row['detail'],
                  ],
                  ['SEARCH $table USING INDEX $index (host_id=?)'],
                );
              }
            }
            if (startVersion < _itemKeyVersion) {
              final booted = SaltDatabase.open(path);
              expect(backfillItemKeys(booted), greaterThan(0));
              booted.dispose();
              expectIdentical(keysExpected: true);
            }
            expect(
              after
                  .select('SELECT status FROM nutrition_jobs')
                  .single['status'],
              'done',
            );
          }
          after.dispose();
        } finally {
          dir.deleteSync(recursive: true);
        }
      });
    }

    /// Every text column of the FTS row for [recipeId], joined — where a
    /// subsection word lands (title, ingredients, directions, background)
    /// depends on the fold, and this test cares only that it landed.
    String ftsText(Database raw, String recipeId) {
      final rowid =
          raw.select('SELECT rowid FROM recipes WHERE id = ?', [
                recipeId,
              ]).first['rowid']
              as int;
      final row = raw.select('SELECT * FROM recipe_fts WHERE rowid = ?', [
        rowid,
      ]).first;
      return [
        for (final column in row.keys)
          if (row[column] is String) row[column] as String,
      ].join(' ');
    }

    /// A word that lives only in a subsection of [withVariations] and that
    /// the seeded NARROW row provably lacks — the sanity check inside makes
    /// the choice empirical rather than assumed.
    String narrowMissingTerm(Database raw) {
      final narrow = ftsText(raw, withVariations.id);
      final candidates = _subsectionWords(
        withVariations,
      ).difference(_topLevelWords(withVariations));
      return candidates.firstWhere(
        (word) => !narrow.contains(word),
        orElse: () => fail('no subsection-only word is absent from the seed'),
      );
    }

    test(
      'a v${migrations.length} database with narrow rows and NO marker is '
      'healed at the next open',
      () {
        // The stuck deployment: it reached v8 on a boot whose reindex threw,
        // so the version committed and the rows stayed narrow. Keying on the
        // marker heals it. A reindex inside the 008 transaction never could —
        // at version 8 there is nothing left to roll back.
        final dir = Directory.systemTemp.createTempSync('salt_migr_stuck');
        final path = '${dir.path}/salt.db';
        try {
          final raw = sqlite3.open(path)..execute('PRAGMA foreign_keys = ON');
          _applyPrefix(raw, migrations.length);
          _seed(
            raw,
            migrations.length,
            recipes,
            passwordHash: passwordHash,
            sessionToken: sessionToken,
            patToken: patToken,
            nutritionRows: nutritionRows,
          );
          raw.execute('DELETE FROM settings WHERE key = ?', [
            SaltDatabase.ftsWidenedSetting,
          ]);
          final term = narrowMissingTerm(raw);
          raw.dispose();

          SaltDatabase.open(path).dispose();

          final after = sqlite3.open(path);
          expect(
            after.select('SELECT value FROM settings WHERE key = ?', [
              SaltDatabase.ftsWidenedSetting,
            ]),
            isNotEmpty,
            reason: 'healed: the completion marker is written',
          );
          expect(
            ftsText(after, withVariations.id),
            contains(term),
            reason:
                '"$term" lives only in a subsection; a healed row carries it',
          );
          after.dispose();
        } finally {
          dir.deleteSync(recursive: true);
        }
      },
    );

    test(
      'an undecodable stored doc is skipped and named, and the pass retries '
      'until it is fixed',
      () {
        // Crafted negative input — the one class the corpus cannot supply.
        // What a real deployment hits when a model change makes an OLD doc
        // stop decoding on the upgrade boot.
        final dir = Directory.systemTemp.createTempSync('salt_migr_baddoc');
        final path = '${dir.path}/salt.db';
        final records = <LogRecord>[];
        final subscription = Logger.root.onRecord.listen(records.add);
        addTearDown(subscription.cancel);
        try {
          final raw = sqlite3.open(path)..execute('PRAGMA foreign_keys = ON');
          _applyPrefix(raw, _ftsWideningVersion - 1);
          final seed = _seed(
            raw,
            _ftsWideningVersion - 1,
            recipes,
            passwordHash: passwordHash,
            sessionToken: sessionToken,
            patToken: patToken,
            nutritionRows: nutritionRows,
          );
          final term = narrowMissingTerm(raw);
          raw
            ..execute('UPDATE recipes SET doc = ? WHERE id = ?', [
              'not json',
              plain.id,
            ])
            ..dispose();

          Iterable<LogRecord> namingTheVictim() => records.where(
            (record) =>
                record.level >= Level.WARNING &&
                record.message.contains(plain.id),
          );

          // Boot 1: succeeds, skips the bad row, names it, does NOT mark.
          var db = SaltDatabase.open(path);
          expect(
            db.getSetting(SaltDatabase.ftsWidenedSetting),
            isNull,
            reason: 'one skipped row must leave the pass unmarked',
          );
          expect(namingTheVictim(), isNotEmpty, reason: 'the log names it');
          db.dispose();
          final check = sqlite3.open(path);
          expect(
            ftsText(check, withVariations.id),
            contains(term),
            reason: 'the rows that DID decode are widened and committed',
          );
          check.dispose();

          // Boot 2: retries and names it again — every boot, until fixed.
          final named = namingTheVictim().length;
          db = SaltDatabase.open(path);
          expect(db.getSetting(SaltDatabase.ftsWidenedSetting), isNull);
          expect(namingTheVictim().length, greaterThan(named));
          db.dispose();

          // Fix the row (restore the exact seeded document) and boot 3.
          sqlite3.open(path)
            ..execute('UPDATE recipes SET doc = ? WHERE id = ?', [
              seed.docs[plain.id],
              plain.id,
            ])
            ..dispose();
          db = SaltDatabase.open(path);
          expect(
            db.getSetting(SaltDatabase.ftsWidenedSetting),
            isNotNull,
            reason: 'with every row decodable the pass completes and marks',
          );
          db.dispose();
        } finally {
          dir.deleteSync(recursive: true);
        }
      },
    );
  }, skip: skipIfNoCorpus);
}
