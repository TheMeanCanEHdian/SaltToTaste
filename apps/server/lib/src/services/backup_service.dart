import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive_io.dart';
import 'package:logging/logging.dart';
import 'package:salt_server/src/config.dart';
import 'package:salt_server/src/db/salt_database.dart';
import 'package:salt_server/src/exceptions.dart';

final Logger _log = Logger('backup');

/// How many backups [pruneBackups] keeps by default.
/// Kept for callers/tests that name it; the runtime default now lives on
/// ServerConfig.backupRetention (`BACKUP_RETENTION`).
const int defaultBackupRetention = ServerConfig.defaultBackupRetention;

/// Backup file names: `salt-backup-<utc stamp>[-<n>]-<trigger>.tar.gz`
/// (the `-<n>` disambiguates several backups within one second). The strict
/// shape doubles as the path-containment check for the download endpoint —
/// a name that matches cannot address outside the backups directory.
final RegExp backupNamePattern = RegExp(
  r'^salt-backup-[0-9]{8}T[0-9]{6}(-[0-9]{1,4})?-[a-z-]{1,32}\.tar\.gz$',
);

/// One entry of the backup listing.
class BackupInfo {
  /// Describes an on-disk backup archive.
  const BackupInfo({
    required this.name,
    required this.sizeBytes,
    required this.createdAt,
  });

  /// File name (matches [backupNamePattern]; the trigger is readable in it).
  final String name;

  /// Archive size in bytes.
  final int sizeBytes;

  /// File modification time (UTC) — when the backup finished writing.
  final DateTime createdAt;
}

/// Directory holding backup archives.
String backupsDir(ServerConfig config) => '${config.dataDir}/backups';

/// Creates a `.tar.gz` backup of the YAML library plus a compacted database
/// snapshot, prunes old backups, and returns the new archive's file name.
///
/// [trigger] (lowercase letters/dashes, e.g. `manual`, `before-delete`,
/// `before-import`, `scheduled`) is baked into the file name so the listing
/// explains itself. Image files are 97% of the library's bytes, are never
/// touched by destructive operations, and self-heal on re-import — so they
/// are excluded unless [includeImages] is set (a full manual backup).
///
/// Memory is bounded by the LARGEST single archived file, not a fixed
/// streaming bound: each entry's bytes are materialized whole
/// (the DB snapshot is the biggest, and it grows with the nutrition cache);
/// only the gzip pass truly streams, reading the tar back from disk
/// (review B20 — this comment once promised full streaming; size container
/// memory for the snapshot). Streamed tar entries are a possible upgrade.
String createBackup({
  required SaltDatabase db,
  required ServerConfig config,
  required String trigger,
  bool includeImages = false,
  int? keep,
}) {
  final safeTrigger = trigger.toLowerCase().replaceAll(RegExp('[^a-z-]'), '-');
  if (safeTrigger.isEmpty || safeTrigger.length > 32) {
    throw const ValidationException('Invalid backup trigger.');
  }
  final stamp = DateTime.now()
      .toUtc()
      .toIso8601String()
      .replaceAll(RegExp('[-:]'), '')
      .split('.')
      .first;
  final dir = Directory(backupsDir(config))..createSync(recursive: true);
  var name = 'salt-backup-$stamp-$safeTrigger.tar.gz';
  var counter = 2;
  while (File('${dir.path}/$name').existsSync()) {
    // Never silently replace an existing archive (two before-delete backups
    // can land within one second).
    name = 'salt-backup-$stamp-$counter-$safeTrigger.tar.gz';
    counter += 1;
  }
  final finalPath = '${dir.path}/$name';
  final tarPath = '$finalPath.tar.tmp';
  final gzPath = '$finalPath.tmp';
  final snapshotPath = '$finalPath.db.tmp';
  final stopwatch = Stopwatch()..start();

  try {
    db.vacuumInto(snapshotPath);

    // Entries are added one at a time (each materializes a single file's
    // bytes), so memory stays bounded by the largest file and no two file
    // handles are open at once.
    final tarOut = OutputFileStream(tarPath);
    _addTarEntry(tarOut, 'salt.db', File(snapshotPath).readAsBytesSync());
    final libraryRoot = Directory(config.libraryDir);
    final prefixLength = '${libraryRoot.parent.path}/'.length;
    final entries = libraryRoot.existsSync()
        ? (libraryRoot.listSync(recursive: true).whereType<File>().toList()
            ..sort((a, b) => a.path.compareTo(b.path)))
        : const <File>[];
    for (final file in entries) {
      final relative = file.path.substring(prefixLength);
      if (!includeImages && relative.contains('/images/')) {
        continue;
      }
      if (relative.endsWith('.tmp')) {
        continue;
      }
      _addTarEntry(tarOut, relative, file.readAsBytesSync());
    }
    // A tar ends with two blocks of zeros.
    tarOut
      ..writeBytes(Uint8List(1024))
      ..closeSync();

    final tarIn = InputFileStream(tarPath);
    final gzOut = OutputFileStream(gzPath);
    const GZipEncoder().encodeStream(tarIn, gzOut);
    tarIn.closeSync();
    gzOut.closeSync();

    File(gzPath).renameSync(finalPath);
    _log.info(
      'Backup $name written '
      '(${File(finalPath).lengthSync()} bytes, '
      '${stopwatch.elapsedMilliseconds} ms, trigger: $safeTrigger)',
    );
  } finally {
    for (final temp in [snapshotPath, tarPath, gzPath]) {
      final file = File(temp);
      if (file.existsSync()) {
        file.deleteSync();
      }
    }
  }

  pruneBackups(config, keep: keep);
  return name;
}

/// Writes one file to the tar stream [out] under [name].
///
/// A name longer than 100 bytes does not fit the header's name field; every
/// recipe YAML's path of the ATK book under `library/…/recipes/` is that
/// long. Such an entry
/// is preceded by a GNU long-name record: an entry named `././@LongLink` of
/// type `L` whose content is the whole name and a NUL. `TarEncoder.add` of
/// package:archive 4.0.9 wrote that record with type `0` and its size in
/// characters, which only package:archive reads back: bsdtar (the macOS
/// `tar`) and Python's tarfile cut each name to 100 bytes and unpacked the
/// record as a file named `@LongLink` (review Run 104, O16), so the entries
/// are written here. The TarEncoder of 4.3.0 writes type `L` itself.
/// Pinned by test/backup_service_test.dart, which reads the archive with the
/// system `tar`.
void _addTarEntry(OutputStream out, String name, Uint8List content) {
  final nameBytes = utf8.encode(name);
  if (nameBytes.length > 100) {
    final longName = Uint8List(nameBytes.length + 1)..setAll(0, nameBytes);
    (TarFile()
          ..filename = '././@LongLink'
          ..typeFlag = 'L'
          ..mode = 0
          ..fileSize = longName.length
          ..contentBytes = longName)
        .write(out);
  }
  // Mode 0644 and the time of the backup, as TarEncoder wrote them.
  (TarFile()
        ..filename = name
        ..mode = 0x1a4
        ..lastModTime = DateTime.now().millisecondsSinceEpoch ~/ 1000
        ..fileSize = content.length
        ..contentBytes = content)
      .write(out);
}

/// All backups, newest first.
List<BackupInfo> listBackups(ServerConfig config) {
  final dir = Directory(backupsDir(config));
  if (!dir.existsSync()) {
    return const [];
  }
  final infos =
      <BackupInfo>[
          for (final file in dir.listSync().whereType<File>())
            if (backupNamePattern.hasMatch(_basename(file.path)))
              BackupInfo(
                name: _basename(file.path),
                sizeBytes: file.lengthSync(),
                createdAt: file.lastModifiedSync().toUtc(),
              ),
        ]
        // Newest first by actual creation time — lexical name order misranks
        // the `-N` same-second archives (retention would prune the wrong ones
        // during a burst of before-delete backups); the name only tiebreaks.
        ..sort((a, b) {
          final byTime = b.createdAt.compareTo(a.createdAt);
          return byTime != 0 ? byTime : b.name.compareTo(a.name);
        });
  return infos;
}

/// Deletes old backups, keeping the newest [keep] (default
/// `config.backupRetention`) PER TRIGGER.
///
/// Per-trigger pools, not one shared pool: a bulk-delete session's burst of
/// `before-delete` archives once evicted the entire scheduled history within
/// minutes, falsifying deleteRecipe's recoverability promise (review B14).
/// A flood of one kind can now never erase another kind's timeline.
void pruneBackups(ServerConfig config, {int? keep}) {
  final limit = keep ?? config.backupRetention;
  final byTrigger = <String, List<BackupInfo>>{};
  for (final backup in listBackups(config)) {
    // listBackups is newest-first, so each group stays newest-first.
    byTrigger.putIfAbsent(_triggerOf(backup.name), () => []).add(backup);
  }
  for (final group in byTrigger.values) {
    for (final backup in group.skip(limit)) {
      File('${backupsDir(config)}/${backup.name}').deleteSync();
      _log.info('Pruned old backup ${backup.name}');
    }
  }
}

/// The trigger baked into a backup file name (`…-<trigger>.tar.gz`).
String _triggerOf(String name) =>
    RegExp(r'-([a-z-]{1,32})\.tar\.gz$').firstMatch(name)!.group(1)!;

/// Absolute path of the named backup for download, or throws.
///
/// [name] must match [backupNamePattern] (which admits no separators, so it
/// cannot escape the backups directory) and must exist.
String backupPathFor(ServerConfig config, String name) {
  if (!backupNamePattern.hasMatch(name)) {
    throw const ValidationException('Not a valid backup name.');
  }
  final path = '${backupsDir(config)}/$name';
  if (!File(path).existsSync()) {
    throw NotFoundException('backup not found: $name');
  }
  return path;
}

String _basename(String path) {
  final slash = path.lastIndexOf('/');
  return slash < 0 ? path : path.substring(slash + 1);
}
