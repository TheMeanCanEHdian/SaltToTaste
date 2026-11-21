/// Generates `lib/src/nutrition/panel_fills.g.dart` (v125, batch PB2b): the
/// panel-fill table `withPanelFill` (engine.dart) reads — for each record the
/// totals read that publishes a [panelFillKeys] def under none of its
/// numbers, a same-food record's numbers.
///
/// Usage (from apps/server; no key, no network, no database — files only):
/// `dart run tool/gen_panel_fills.dart --tsv <tsv> --raw-dir <dir>
/// [--raw-dir <dir> …] --out <file>`
///
/// READS: the TSV (five tab-separated columns, no header: own_id, fill_id,
/// grade, own_description, reason) and the raw FDC details of every
/// `--raw-dir` through `readRawDetails` (fdc_provider.dart, the loop
/// `tool/fdc_merge_numbers.dart` shares) — RAW FILES ALONE.
/// WRITES: `--out` (overwritten; byte-deterministic): an ordinary library
/// importing nutrients.dart alone, every line at most 80 characters, one
/// entry per TSV line in ascending own id. An entry's `numbers` holds, for
/// each [panelFillKeys] def in `nutrientDefs` order, the FIRST of the def's
/// `fdcNumbers` the fill's raw publishes; its `fat` the first present number
/// of the `fat` def. The header prints the CANONICAL regenerate command (the
/// `--out` line is always `lib/src/nutrition/panel_fills.g.dart`).
/// REFUSES (nothing written): 64 an unknown argument, a missing `--tsv`,
/// `--raw-dir` or `--out`, a flag with no value (trailing or empty); 65 an
/// unreadable TSV, a line that is not five fields (any empty line but the
/// one final '\n' included), an id that is not a positive integer, an empty
/// own_description or reason, a grade outside exact / parent / variant, an
/// own id equal to its fill id, a duplicated own id; the shared loop's 66 /
/// 65 / 65 / 65; 65 a fill id with no raw (each printed, in own id order),
/// two raws of a fill that disagree on an emitted number or the fat, a fill
/// that publishes none of the defs, a negative emitted value or fat; 73
/// `--out` cannot be written. PRINTS: lines, raw files read and skipped,
/// fill ids, the out path.
library;

import 'dart:io';

import 'package:salt_server/src/nutrition/fdc_provider.dart';
import 'package:salt_server/src/nutrition/nutrients.dart';

void main(List<String> args) => exitCode = run(args);

const _canonicalOut = 'lib/src/nutrition/panel_fills.g.dart';

final _positive = RegExp(r'^[1-9][0-9]*$');

int run(List<String> args) {
  String? tsvPath;
  final rawDirs = <String>[];
  String? outPath;
  final it = args.iterator;
  String? next() => it.moveNext() && it.current.isNotEmpty ? it.current : null;
  while (it.moveNext()) {
    final arg = it.current;
    if (arg != '--tsv' && arg != '--raw-dir' && arg != '--out') {
      stderr.writeln('unknown argument: $arg');
      return 64;
    }
    final value = next();
    if (value == null) {
      stderr.writeln('refused: $arg needs a value');
      return 64;
    }
    switch (arg) {
      case '--tsv':
        tsvPath = value;
      case '--raw-dir':
        rawDirs.add(value);
      default:
        outPath = value;
    }
  }
  if (tsvPath == null) {
    stderr.writeln('refused: no --tsv');
    return 64;
  }
  if (rawDirs.isEmpty) {
    stderr.writeln('refused: no --raw-dir');
    return 64;
  }
  if (outPath == null) {
    stderr.writeln('refused: no --out');
    return 64;
  }

  // The TSV, whole, before any raw.
  final String text;
  try {
    text = File(tsvPath).readAsStringSync();
  } on FileSystemException catch (e) {
    stderr.writeln('refused: unreadable tsv $tsvPath: ${e.message}');
    return 65;
  }
  final lines = text.split('\n');
  if (lines.last.isEmpty) lines.removeLast();
  final table = <(int, int, String, String)>[];
  final owns = <int>{};
  for (var i = 0; i < lines.length; i++) {
    String bad(String why) => 'refused: tsv line ${i + 1}: $why';
    final f = lines[i].split('\t');
    if (f.length != 5) {
      stderr.writeln(bad('not five tab-separated fields'));
      return 65;
    }
    if (!_positive.hasMatch(f[0]) || !_positive.hasMatch(f[1])) {
      stderr.writeln(bad('an id is not a positive integer'));
      return 65;
    }
    final own = int.parse(f[0]);
    final fill = int.parse(f[1]);
    if (f[3].isEmpty) {
      stderr.writeln(bad('empty own_description'));
      return 65;
    }
    if (f[4].isEmpty) {
      stderr.writeln(bad('empty reason'));
      return 65;
    }
    if (f[2] != 'exact' && f[2] != 'parent' && f[2] != 'variant') {
      stderr.writeln(bad('grade ${f[2]} is not exact, parent or variant'));
      return 65;
    }
    if (own == fill) {
      stderr.writeln(bad('own id $own is its own fill'));
      return 65;
    }
    if (!owns.add(own)) {
      stderr.writeln(bad('own id $own is duplicated'));
      return 65;
    }
    table.add((own, fill, f[2], f[3]));
  }
  table.sort((a, b) => a.$1.compareTo(b.$1));

  // The raws, through the shared loop.
  final ({List<RawDetail> details, int skipped}) read;
  try {
    read = readRawDetails(rawDirs);
  } on RawDirRefusal catch (e) {
    stderr.writeln(e.message);
    return e.exitCode;
  }
  final fillIds = {for (final (_, fill, _, _) in table) fill};
  final byId = <int, List<RawDetail>>{};
  for (final d in read.details) {
    if (fillIds.contains(d.id)) (byId[d.id] ??= []).add(d);
  }
  final missing = [
    for (final (own, fill, _, _) in table)
      if (!byId.containsKey(fill)) 'refused: no raw for fill $fill (own $own)',
  ];
  if (missing.isNotEmpty) {
    missing.forEach(stderr.writeln);
    return 65;
  }

  final fatDef = nutrientDefs.firstWhere((d) => d.key == 'fat');
  ({double? fat, Map<String, double> numbers}) entryOf(RawDetail d) {
    final numbers = <String, double>{};
    for (final def in nutrientDefs) {
      if (!panelFillKeys.contains(def.key)) continue;
      for (final n in def.fdcNumbers) {
        final v = d.amounts[n];
        if (v != null) {
          numbers[n] = v;
          break;
        }
      }
    }
    double? fat;
    for (final n in fatDef.fdcNumbers) {
      fat = d.amounts[n];
      if (fat != null) break;
    }
    return (fat: fat, numbers: numbers);
  }

  bool same(
    ({double? fat, Map<String, double> numbers}) a,
    ({double? fat, Map<String, double> numbers}) b,
  ) =>
      a.fat == b.fat &&
      a.numbers.length == b.numbers.length &&
      a.numbers.entries.every((e) => b.numbers[e.key] == e.value);

  final out = StringBuffer()
    ..writeln(
      '// GENERATED by tool/gen_panel_fills.dart — do not edit by hand.',
    )
    ..writeln('// Regenerate (from apps/server):')
    ..writeln('//   dart run tool/gen_panel_fills.dart')
    ..writeln('//   --tsv $tsvPath');
  for (final dir in rawDirs) {
    out.writeln('//   --raw-dir $dir');
  }
  out
    ..writeln('//   --out $_canonicalOut')
    ..writeln(
      '// ${table.length} lines; ${read.details.length} raw files read, '
      '${read.skipped} skipped; ${fillIds.length} fill ids.',
    )
    ..writeln()
    ..writeln("import 'package:salt_server/src/nutrition/nutrients.dart';")
    ..writeln()
    ..writeln("/// The panel fills: own FDC id → a same-food record's numbers")
    ..writeln('/// (`withPanelFill`, engine.dart).')
    ..writeln('const Map<int, PanelFill> panelFills = {');
  for (final (own, fill, grade, ownDescription) in table) {
    final raws = byId[fill]!;
    final entry = entryOf(raws.first);
    for (final other in raws.skip(1)) {
      if (!same(entry, entryOf(other))) {
        stderr.writeln(
          'refused: raws disagree for fill $fill: ${raws.first.path} vs '
          '${other.path}',
        );
        return 65;
      }
    }
    if (entry.numbers.isEmpty) {
      stderr.writeln(
        'refused: fill $fill (own $own) publishes none of the panel defs',
      );
      return 65;
    }
    final fat = entry.fat;
    if ((fat != null && fat < 0) || entry.numbers.values.any((v) => v < 0)) {
      stderr.writeln('refused: fill $fill (own $own) has a negative value');
      return 65;
    }
    final description = raws.first.description ?? '(no description)';
    _wrap('$ownDescription ← $description ($grade)').forEach(out.writeln);
    final fatLit = fat == null ? 'null' : _lit(fat);
    out.writeln('  $own: PanelFill($fill, $fatLit, {');
    entry.numbers.forEach((n, v) => out.writeln("    '$n': ${_lit(v)},"));
    out.writeln('  }),');
  }
  out.writeln('};');

  try {
    File(outPath).writeAsStringSync(out.toString());
  } on FileSystemException catch (e) {
    stderr.writeln('refused: cannot write $outPath: ${e.message}');
    return 73;
  }
  stdout.writeln(
    'lines: ${table.length}; raw files read: ${read.details.length}, '
    'skipped: ${read.skipped}; fill ids: ${fillIds.length}; wrote $outPath',
  );
  return 0;
}

/// A value as Dart source: an integral one as an int (prefer_int_literals).
String _lit(double v) =>
    v == v.truncateToDouble() ? v.toInt().toString() : v.toString();

/// [text] greedy-wrapped into `  // ` comment lines of at most 80 characters
/// (words split on single spaces).
List<String> _wrap(String text) {
  const prefix = '  //';
  final lines = <String>[];
  var words = <String>[];
  var length = prefix.length;
  for (final w in text.split(' ')) {
    if (words.isNotEmpty && length + 1 + w.length > 80) {
      lines.add('$prefix ${words.join(' ')}');
      words = [];
      length = prefix.length;
    }
    words.add(w);
    length += 1 + w.length;
  }
  return lines..add('$prefix ${words.join(' ')}');
}
