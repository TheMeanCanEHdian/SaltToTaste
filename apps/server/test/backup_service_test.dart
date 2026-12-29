import 'dart:convert';
import 'dart:io';

import 'package:archive/archive_io.dart';
import 'package:logging/logging.dart';
import 'package:salt_server/src/config.dart';
import 'package:salt_server/src/db/salt_database.dart';
import 'package:salt_server/src/services/backup_service.dart';
import 'package:salt_server/src/services/import_service.dart';
import 'package:salt_server/src/services/recipe_edit_service.dart';
import 'package:salt_shared/salt_shared.dart';
import 'package:sqlite3/sqlite3.dart' show sqlite3;
import 'package:test/test.dart';

import 'support/corpus.dart';

/// Whether this machine has a `tar` command to read an archive back with.
bool get _hasSystemTar {
  try {
    return Process.runSync('tar', ['--version']).exitCode == 0;
  } on ProcessException {
    return false;
  }
}

/// P5 backup tests: archives carry the YAML library plus a usable database
/// snapshot, images stay out unless asked for, retention prunes, and the
/// download-name check refuses traversal.
void main() {
  // Pure name-containment pin — no corpus, no filesystem; runs everywhere
  // (CI included). It once sat behind the whole-file corpus gate and never
  // ran there (review T1). Crafted hostile names: negative-path inputs.
  test('backupPathFor refuses names that do not match the pattern', () {
    final freeDir = Directory.systemTemp.createTempSync('salt_backup_free_');
    addTearDown(() => freeDir.deleteSync(recursive: true));
    final freeConfig = ServerConfig(
      dataDir: freeDir.path,
      logLevel: Level.WARNING,
      trustProxy: false,
    );
    for (final name in [
      '../salt.db',
      'salt-backup-20260715T091423-manual.tar.gz/../../x',
      r'salt-backup-20260715T091423-manual.tar.gz\evil',
      'notabackup.tar.gz',
    ]) {
      expect(
        () => backupPathFor(freeConfig, name),
        throwsA(isA<Exception>()),
        reason: '"$name" must be rejected',
      );
    }
  });

  // Corpus-backed integration tests: skip (not fail) when the ATK corpus is
  // absent — e.g. CI — so `dart test` stays green. Set SALT_CORPUS_DIR to run.
  if (!corpusAvailable) {
    test(
      'corpus-backed tests (skipped: corpus absent)',
      () {},
      skip: 'ATK corpus not present; set SALT_CORPUS_DIR',
    );
    return;
  }
  late Directory tempDir;
  late ServerConfig config;
  late SaltDatabase db;
  late String recipeId;

  setUpAll(() {
    tempDir = Directory.systemTemp.createTempSync('salt-backup-test');
    config = ServerConfig(
      dataDir: tempDir.path,
      logLevel: Level.WARNING,
      trustProxy: false,
    );
    db = SaltDatabase.open(config.dbPath);
    final bundt = loadCorpusRecipe('0857-rich-chocolate-bundt-cake.yaml');
    final doc = bundt.toMap();
    recipeId = createRecipe(db, config, {
      for (final key in editableRecipeKeys)
        if (doc.containsKey(key)) key: doc[key],
    }).recipe.id;

    // A real corpus image in the library, to prove default backups skip it.
    const heroName = '0857-rich-chocolate-bundt-cake-hero.jpg';
    final source = File('$corpusImagesDir/$heroName');
    Directory(
      '${config.libraryDir}/$manualSourceSlug/images',
    ).createSync(recursive: true);
    source.copySync(
      '${config.libraryDir}/$manualSourceSlug/images/$heroName',
    );
  });

  tearDownAll(() {
    db.dispose();
    tempDir.deleteSync(recursive: true);
  });

  List<String> archiveEntries(String name) {
    final bytes = File('${backupsDir(config)}/$name').readAsBytesSync();
    final archive = TarDecoder().decodeBytes(
      const GZipDecoder().decodeBytes(bytes),
    );
    return [for (final file in archive) file.name];
  }

  test('a backup carries the database snapshot and the recipe YAML', () {
    final name = createBackup(db: db, config: config, trigger: 'manual');
    expect(backupNamePattern.hasMatch(name), isTrue);

    final entries = archiveEntries(name);
    expect(entries, contains('salt.db'));
    expect(
      entries,
      contains('library/$manualSourceSlug/recipes/$recipeId.yaml'),
    );
    expect(
      entries.where((entry) => entry.contains('/images/')),
      isEmpty,
      reason: 'images are excluded by default',
    );

    // The YAML inside the archive is the canonical export, byte for byte.
    final bytes = File('${backupsDir(config)}/$name').readAsBytesSync();
    final archive = TarDecoder().decodeBytes(
      const GZipDecoder().decodeBytes(bytes),
    );
    final yamlEntry = archive.files.firstWhere(
      (file) => file.name.endsWith('$recipeId.yaml'),
    );
    final decoded = RecipeYamlCodec.decode(
      utf8.decode(yamlEntry.content as List<int>),
    );
    expect(decoded.recipe.id, recipeId);

    // The snapshot must be a USABLE database, not just a file named
    // salt.db — this is the disaster-recovery artifact.
    final dbEntry = archive.files.firstWhere((file) => file.name == 'salt.db');
    final restoredPath = '${tempDir.path}/restored-salt.db';
    File(restoredPath).writeAsBytesSync(dbEntry.content as List<int>);
    final restored = sqlite3.open(restoredPath);
    try {
      expect(
        restored.select('SELECT COUNT(*) AS n FROM recipes').first['n'],
        1,
      );
      expect(
        restored.select('SELECT id FROM recipes').first['id'],
        recipeId,
      );
    } finally {
      restored.dispose();
    }
  });

  test(
    'a restored snapshot brings back the library plus favorites and notes',
    () {
      // Per-user data (favorites, notes) lives ONLY in the DB snapshot, never
      // in the exported YAML — a restore that opened just the library files
      // would silently drop it. This walks the disaster-recovery path end to
      // end: back up, extract into a FRESH data dir, reopen, assert it's back.
      final userId = db.createUser(
        username: 'restorer',
        passwordHash: 'unused-hash',
        role: 'member',
      );
      db
        ..setFavorite(userId: userId, recipeId: recipeId, favorite: true)
        ..setNote(
          userId: userId,
          recipeId: recipeId,
          body: 'add a pinch more salt',
        );

      final name = createBackup(db: db, config: config, trigger: 'manual');
      final archive = TarDecoder().decodeBytes(
        const GZipDecoder().decodeBytes(
          File('${backupsDir(config)}/$name').readAsBytesSync(),
        ),
      );

      final freshDir = Directory.systemTemp.createTempSync('salt-restore-');
      addTearDown(() => freshDir.deleteSync(recursive: true));
      final restoredDbPath = '${freshDir.path}/salt.db';
      File(restoredDbPath).writeAsBytesSync(
        archive.files.firstWhere((f) => f.name == 'salt.db').content
            as List<int>,
      );

      // Open the real app database (migrations + pragmas), not raw sqlite3.
      final restored = SaltDatabase.open(restoredDbPath);
      addTearDown(restored.dispose);
      expect(restored.recipeExists(recipeId), isTrue);
      expect(
        restored.isFavorite(userId: userId, recipeId: recipeId),
        isTrue,
        reason: 'a favorite must survive a backup/restore',
      );
      expect(
        restored.noteFor(userId: userId, recipeId: recipeId),
        'add a pinch more salt',
        reason: 'a personal note must survive a backup/restore',
      );

      // The canonical YAML library is archived too, so a file-based rescan
      // could rebuild the recipes even without the snapshot.
      expect(
        archive.files.map((f) => f.name),
        contains('library/$manualSourceSlug/recipes/$recipeId.yaml'),
      );
    },
  );

  test('include_images pulls the image files in', () {
    final name = createBackup(
      db: db,
      config: config,
      trigger: 'manual',
      includeImages: true,
    );
    expect(
      archiveEntries(name).where((entry) => entry.contains('/images/')),
      isNotEmpty,
    );
  });

  test(
    'the system tar unpacks a backup with every file under its whole path, '
    'past 100 characters too (Run 104 O16)',
    skip: _hasSystemTar ? false : 'no tar command on this machine',
    () {
      // An imported recipe's file sits under library/<source slug>/recipes/,
      // and with the corpus's own source that path is 105 characters at its
      // shortest (frico) — more than the 100 bytes of a tar header's name
      // field. The yule log's file NAME alone is 102, so no split of the
      // path into a directory and a name could hold it either.
      const yuleLog =
          '1160-caramel-espresso-yule-log-with-meringue-bracket-style-'
          'mushrooms-and-chocolate-cr.yaml';
      const recipeFiles = [
        '0402-frico.yaml',
        '0857-rich-chocolate-bundt-cake.yaml',
        yuleLog,
      ];
      const heroName = '0857-rich-chocolate-bundt-cake-hero.jpg';
      final sourceRoot = Directory.systemTemp.createTempSync('salt-backup-src');
      final dataDir = Directory.systemTemp.createTempSync('salt-backup-long');
      final unpacked = Directory.systemTemp.createTempSync('salt-backup-untar');
      addTearDown(() {
        for (final dir in [sourceRoot, dataDir, unpacked]) {
          dir.deleteSync(recursive: true);
        }
      });
      File(
        '$corpusRoot/source.yaml',
      ).copySync('${sourceRoot.path}/source.yaml');
      Directory('${sourceRoot.path}/recipes').createSync();
      Directory('${sourceRoot.path}/images').createSync();
      for (final name in recipeFiles) {
        File(
          '$corpusRecipesDir/$name',
        ).copySync('${sourceRoot.path}/recipes/$name');
      }
      File(
        '$corpusImagesDir/$heroName',
      ).copySync('${sourceRoot.path}/images/$heroName');

      final longConfig = ServerConfig(
        dataDir: dataDir.path,
        logLevel: Level.WARNING,
        trustProxy: false,
      );
      final longDb = SaltDatabase.open(longConfig.dbPath);
      addTearDown(longDb.dispose);
      final summary = importSourceRoot(
        sourceRootPath: sourceRoot.path,
        db: longDb,
        config: longConfig,
      );
      expect(summary.imported, recipeFiles.length, reason: '$summary');

      // Every file of the library, by its path from the data directory.
      Map<String, List<int>> filesBelow(Directory root, String from) => {
        for (final file in root.listSync(recursive: true).whereType<File>())
          file.path.substring(from.length + 1): file.readAsBytesSync(),
      };
      final library = filesBelow(
        Directory(longConfig.libraryDir),
        dataDir.path,
      );
      final recipePaths = library.keys
          .where((path) => path.contains('/recipes/'))
          .toList();
      expect(recipePaths, hasLength(recipeFiles.length));
      expect(
        recipePaths.map((path) => path.length),
        everyElement(greaterThan(100)),
        reason: 'the case under test: paths past the name field',
      );
      expect(
        recipePaths.map((path) => path.split('/').last.length),
        contains(greaterThan(100)),
        reason: 'the case under test: a file name past the name field',
      );
      expect(library.keys.where((path) => path.contains('/images/')), [
        endsWith('/images/$heroName'),
      ]);

      final name = createBackup(
        db: longDb,
        config: longConfig,
        trigger: 'manual',
        includeImages: true,
      );
      final archivePath = '${backupsDir(longConfig)}/$name';
      final expected = ['salt.db', ...library.keys];

      final listed = Process.runSync('tar', ['-tzf', archivePath]);
      expect(listed.exitCode, 0, reason: '${listed.stderr}');
      expect(
        (listed.stdout as String).trim().split('\n'),
        unorderedEquals(expected),
      );

      final extracted = Process.runSync('tar', [
        '-xzf',
        archivePath,
        '-C',
        unpacked.path,
      ]);
      expect(extracted.exitCode, 0, reason: '${extracted.stderr}');
      final restored = filesBelow(unpacked, unpacked.path);
      expect(restored.keys, unorderedEquals(expected));
      for (final entry in library.entries) {
        expect(restored[entry.key], entry.value, reason: entry.key);
      }

      // package:archive's own reader gives the same names.
      final archive = TarDecoder().decodeBytes(
        const GZipDecoder().decodeBytes(File(archivePath).readAsBytesSync()),
      );
      expect(archive.files.map((file) => file.name), unorderedEquals(expected));
    },
  );

  test('retention keeps only the newest backups', () {
    for (var i = 0; i < 3; i += 1) {
      createBackup(db: db, config: config, trigger: 'manual', keep: 2);
    }
    expect(listBackups(config), hasLength(2));
  });

  test('same-second backups never overwrite each other', () {
    final first = createBackup(db: db, config: config, trigger: 'manual');
    final second = createBackup(db: db, config: config, trigger: 'manual');
    expect(first, isNot(second));
    expect(backupNamePattern.hasMatch(second), isTrue);
  });
}
