import 'dart:io';

import 'package:logging/logging.dart';
import 'package:salt_server/src/config.dart';
import 'package:salt_server/src/db/salt_database.dart';
import 'package:salt_server/src/services/import_service.dart';
import 'package:salt_server/src/services/legacy_import.dart';
import 'package:salt_server/src/services/library_io.dart';
import 'package:salt_server/src/services/library_scan.dart';
import 'package:salt_server/src/services/serves_backfill.dart';
import 'package:salt_shared/salt_shared.dart';
import 'package:test/test.dart';

import 'support/corpus.dart';

/// The serves-vs-yield backfill, driven by two real corpus recipes: a pie
/// dough whose verbatim servings is a YIELD ('MAKES ENOUGH FOR ONE 9-INCH
/// PIE') and the Bundt cake, which really does state 'SERVES 12'.
void main() {
  // No corpus needed, so these stand above its gate.
  _filledFromFiles();

  if (!corpusAvailable) {
    test(
      'corpus-backed tests (skipped: corpus absent)',
      () {},
      skip: 'ATK corpus not present; set SALT_CORPUS_DIR',
    );
    return;
  }

  const sourceSlug = 'test-source';
  late Directory tempDir;
  late ServerConfig config;
  late SaltDatabase db;

  /// Stores [recipe] the way an import would, with [serves] forced into the
  /// document — reproducing a row written before the parser told a yield
  /// from a serving count.
  Recipe storeWithServes(Recipe recipe, Serves? serves) {
    final map = recipe.toMap();
    map['serves'] = serves?.toMap();
    final stale = RecipeMapper.fromMap(map);
    final canonical = RecipeYamlCodec.encode(stale);
    db.upsertRecipe(
      stale,
      sourceSlug: sourceSlug,
      contentHash: contentHashOfText(canonical),
    );
    exportRecipeYaml(
      config: config,
      sourceSlug: sourceSlug,
      recipeId: stale.id,
      canonical: canonical,
    );
    return stale;
  }

  setUp(() {
    tempDir = Directory.systemTemp.createTempSync('salt-backfill-test');
    config = ServerConfig(
      dataDir: tempDir.path,
      logLevel: Level.WARNING,
      trustProxy: false,
    );
    db = SaltDatabase.open(config.dbPath)
      ..upsertSource(slug: sourceSlug, name: 'Test', type: 'epub');
  });

  tearDown(() {
    db.dispose();
    tempDir.deleteSync(recursive: true);
  });

  test('clears a yield that had been stored as a serving count', () {
    final dough = loadCorpusRecipe('0972-basic-double-crust-pie-dough.yaml');
    // Precondition: this recipe states a yield, not servings.
    expect(dough.servings, 'MAKES ENOUGH FOR ONE 9-INCH PIE');
    // The old parser read 'ONE' as a count and stored serves 1.
    final stale = storeWithServes(dough, const Serves(min: 1, max: 1));
    expect(db.recipeByIdOrSlug(stale.id)!.recipe.serves?.min, 1);

    expect(backfillServes(db, config), 1);

    final fixed = db.recipeByIdOrSlug(stale.id)!.recipe;
    expect(fixed.serves, isNull, reason: 'a yield states no serving count');
    // The verbatim yield survives — it is what the UI now shows.
    expect(fixed.servings, 'MAKES ENOUGH FOR ONE 9-INCH PIE');
  });

  test('rewrites the exported YAML and the content hash', () {
    final dough = loadCorpusRecipe('0972-basic-double-crust-pie-dough.yaml');
    final stale = storeWithServes(dough, const Serves(min: 1, max: 1));
    final staleHash = db.contentHashOf(stale.id);
    final exportFile = File(exportPathFor(config, sourceSlug, stale.id));
    expect(exportFile.readAsStringSync(), contains('min: 1'));

    backfillServes(db, config);

    expect(db.contentHashOf(stale.id), isNot(staleHash));
    final rewritten = exportFile.readAsStringSync();
    expect(rewritten, contains('serves: null'));
    // The rewritten file must still decode, with no serving count.
    expect(RecipeYamlCodec.decode(rewritten).recipe.serves, isNull);
  });

  test('leaves a real SERVES count alone', () {
    final bundt = loadCorpusRecipe('0857-rich-chocolate-bundt-cake.yaml');
    expect(bundt.servings, 'SERVES 12');
    final stored = storeWithServes(bundt, const Serves(min: 12, max: 12));
    final hash = db.contentHashOf(stored.id);

    expect(backfillServes(db, config), 0, reason: 'nothing to correct');

    expect(db.recipeByIdOrSlug(stored.id)!.recipe.serves?.min, 12);
    expect(db.contentHashOf(stored.id), hash, reason: 'row untouched');
  });

  test('runs once: a second pass is a no-op', () {
    final dough = loadCorpusRecipe('0972-basic-double-crust-pie-dough.yaml');
    storeWithServes(dough, const Serves(min: 1, max: 1));

    expect(backfillServes(db, config), 1);
    expect(db.getSetting(servesBackfillSetting), isNotNull);
    // Even with another stale row present, the marker stops a second pass.
    final bundt = loadCorpusRecipe('0857-rich-chocolate-bundt-cake.yaml');
    storeWithServes(bundt, const Serves(min: 99, max: 99));
    expect(backfillServes(db, config), 0);
    expect(db.recipeByIdOrSlug(bundt.id)!.recipe.serves?.min, 99);
  });

  test('preserves a hand-edited library file as a conflict copy', () {
    final dough = loadCorpusRecipe('0972-basic-double-crust-pie-dough.yaml');
    final stale = storeWithServes(dough, const Serves(min: 1, max: 1));
    final exportFile = File(exportPathFor(config, sourceSlug, stale.id));
    // Someone edited the YAML by hand while the server was down.
    exportFile.writeAsStringSync(
      '# hand edited\n${exportFile.readAsStringSync()}',
    );

    backfillServes(db, config);

    final conflicts = exportFile.parent
        .listSync()
        .whereType<File>()
        .where((f) => f.path.contains('.conflict-'))
        .toList();
    expect(conflicts, hasLength(1), reason: 'hand edit must not be clobbered');
    expect(conflicts.single.readAsStringSync(), contains('# hand edited'));
  });
}

/// atk/recipes/0516-negimaki-japanese-grilled-steak-and-scallion-rolls.yaml of
/// the extraction's final format, cut down to a few keys: the file says 4 to
/// 10, a parse of its `servings` text 8 to 10.
const _negimakiId =
    'atk-tv-2023-0516-negimaki-japanese-grilled-steak-and-scallion-rolls';
const _negimaki =
    '''
id: $_negimakiId
kind: recipe
title: Negimaki (Japanese Grilled Steak and Scallion Rolls)
slug: negimaki-japanese-grilled-steak-and-scallion-rolls
source: {name: The Complete America's Test Kitchen TV Show Cookbook 2001–2023, type: epub}
servings: SERVES 8 TO 10 AS AN APPETIZER OR 4 TO 6 AS A MAIN DISH
serves: {min: 4, max: 10, multiple_contexts: true}
ingredients:
- group: null
  items:
  - raw: 3 tablespoons sugar
    amounts:
    - {measure: volume, quantity: '3', unit: tablespoon, approximate: false, primary: true}
    item: sugar
    prep: null
steps:
- {number: 1, label: null, text: 'Place flank steak on large plate and freeze until firm, about 30 minutes.'}
''';

/// atk/recipes/0972-basic-double-crust-pie-dough.yaml, cut down likewise. It
/// gives no `serves`; the 1 is what the old parser stored for its yield.
const _pieDoughId = 'atk-tv-2023-0972-basic-double-crust-pie-dough';
const _pieDoughAsStored =
    '''
id: $_pieDoughId
title: Basic Double-Crust Pie Dough
slug: basic-double-crust-pie-dough
source: {name: The Complete America's Test Kitchen TV Show Cookbook 2001–2023, type: epub}
servings: MAKES ENOUGH FOR ONE 9-INCH PIE
serves: {min: 1, max: 1}
ingredients:
- group: null
  items:
  - raw: 2 tablespoons sugar
    amounts:
    - {measure: volume, quantity: '2', unit: tablespoon, approximate: false, primary: true}
    item: sugar
    prep: null
''';

/// The `serves` a file gives on a database this build filled from empty,
/// against the corrected `serves` of a row an older build stored.
void _filledFromFiles() {
  group('a database filled from files', () {
    late Directory temp;
    late ServerConfig config;
    late SaltDatabase db;

    setUp(() {
      temp = Directory.systemTemp.createTempSync('salt-backfill-files');
      config = ServerConfig(
        dataDir: '${temp.path}/data',
        logLevel: Level.WARNING,
        trustProxy: false,
      );
      db = SaltDatabase.open(config.dbPath);
    });

    tearDown(() {
      db.dispose();
      temp.deleteSync(recursive: true);
    });

    /// What `initServer` runs on the recipes at every start, in its order.
    void firstStart() {
      scanLibrary(db: db, config: config);
      backfillServes(db, config);
    }

    void writeNegimaki(String recipesDir) {
      Directory(recipesDir).createSync(recursive: true);
      File('$recipesDir/$_negimakiId.yaml').writeAsStringSync(_negimaki);
    }

    ImportSummary importNegimaki() {
      writeNegimaki('${temp.path}/atk/recipes');
      return importSourceRoot(
        sourceRootPath: '${temp.path}/atk',
        db: db,
        config: config,
      );
    }

    void expectTheFilesServes() {
      final recipe = db.recipeByIdOrSlug(_negimakiId)!.recipe;
      expect((recipe.serves?.min, recipe.serves?.max), (4, 10));
      final parsed = parseServings(recipe.servings);
      expect(
        (parsed?.min, parsed?.max),
        (8, 10),
        reason: 'premise: the correction would change this recipe',
      );
    }

    test('an import into an empty database keeps the `serves` of the file', () {
      expect(importNegimaki().imported, 1);
      firstStart();
      expectTheFilesServes();
    });

    test('a scan into an empty database keeps the `serves` of the file', () {
      writeNegimaki('${config.libraryDir}/atk/recipes');
      firstStart();
      expectTheFilesServes();
    });

    test('an import after a legacy import keeps the `serves` of the file', () {
      importLegacyRoot(
        sourceRootPath: 'test/fixtures/legacy-v0',
        db: db,
        config: config,
      );
      expect(db.recipeCount(), greaterThan(0));
      importNegimaki();
      firstStart();
      expectTheFilesServes();
    });

    test('an old row is still corrected, also after a new import', () {
      final old = RecipeYamlCodec.decode(_pieDoughAsStored).recipe;
      db
        ..upsertSource(slug: 'old', name: 'Old', type: 'epub')
        ..upsertRecipe(
          old,
          sourceSlug: 'old',
          contentHash: contentHashOfText(RecipeYamlCodec.encode(old)),
        );
      expect(db.recipeByIdOrSlug(_pieDoughId)!.recipe.serves?.min, 1);

      importNegimaki();
      firstStart();

      expect(db.recipeByIdOrSlug(_pieDoughId)!.recipe.serves, isNull);
    });
  });
}
