// sw14 (v128, batch YL1; the kit's sw14_basis.dart, committed lint-clean) —
// THE ADMIN'S SERVING-COUNT STEPPER (GATE-P for YL1): the
// person path sw3–sw13 never ran. On a COPY of a replayed database (opening
// it runs the tree's migrations), per main recipe and per count N of
// {1, stored + 1} (stored + 1 capped at 1000): the PUT's own call
// (rebaseNutrition — the route validates 1..1000 and that a row exists, then
// calls it), the GET body; a plain recompute (recomputeTotals, as a stale
// sweep or a person's match write runs it), the body; a second recompute,
// the body; then the row is restored from its saved copy (every column).
// usage (from apps/server):
//   dart --packages=../../.dart_tool/package_config.json \
//     tool/replay/person_sweeps/sw14.dart <db copy> [<slugs file>] > sw14.out
// PRINTS one ROW line per combo: slug, N, then per body (put, re1, re2)
// "basis/kind/unit/kcal" (unit '-' when the body has no basis_unit — every
// body before YL1), then the checks: SURVIVES (all three bases == N), TOTALS
// (the totals JSON byte-identical through the three), KCAL (each body's
// calories == totals.energy / N at 2 dp), ROWS (the recipe's
// ingredient_matches unchanged), each 1/0; a final line: combos, failing.
// GATE-P: base and tip outputs equal line for line once the unit field is
// masked (the tip's units: rule U with the count person-set — a per-batch
// N reads 'loaf' / 'batch', any other N null), and failing 0 on both.
import 'dart:convert';
import 'dart:io';

import 'package:salt_server/src/db/salt_database.dart';
import 'package:salt_server/src/handlers/nutrition_handlers.dart';
import 'package:salt_server/src/nutrition/engine.dart';
import 'package:sqlite3/sqlite3.dart' as raw;

void main(List<String> args) {
  final db = SaltDatabase.open(args[0]);
  final side = raw.sqlite3.open(args[0]);
  final only = args.length > 1
      ? File(
          args[1],
        ).readAsLinesSync().where((l) => l.trim().isNotEmpty).toSet()
      : null;
  var combos = 0;
  var failing = 0;
  String body(String slug) {
    final found = db.recipeByIdOrSlug(slug)!;
    final b = nutritionBody(db, found.recipe, forAdmin: false);
    return '${b['serving_basis']}/${b['basis_kind']}/'
        '${b.containsKey('basis_unit') ? b['basis_unit'] : '-'}/'
        '${b['calories_per_serving']}';
  }

  String matches(String id) => jsonEncode(
    side
        .select(
          'SELECT * FROM ingredient_matches WHERE recipe_id = ? '
          'ORDER BY position',
          [id],
        )
        .map((r) => r.values)
        .toList(),
  );
  final ids = db.allRecipeIds()..sort();
  for (final id in ids) {
    final recipe = db.recipeByIdOrSlug(id)!.recipe;
    if (only != null && !only.contains(recipe.slug)) continue;
    final saved = side.select(
      'SELECT * FROM recipe_nutrition WHERE recipe_id = ?',
      [id],
    );
    if (saved.isEmpty) continue;
    final row = saved.first;
    final stored = row['serving_basis'] as int;
    final rowsBefore = matches(id);
    for (final n in {1, if (stored + 1 > 1000) 1000 else stored + 1}) {
      combos++;
      rebaseNutrition(db, id, n);
      final put = body(recipe.slug);
      final t0 = db.nutritionFor(id)!.totalsJson;
      recomputeTotals(db, db.recipeByIdOrSlug(id)!.recipe);
      final re1 = body(recipe.slug);
      final t1 = db.nutritionFor(id)!.totalsJson;
      recomputeTotals(db, db.recipeByIdOrSlug(id)!.recipe);
      final re2 = body(recipe.slug);
      final t2 = db.nutritionFor(id)!.totalsJson;
      final bases = [put, re1, re2].map((s) => s.split('/').first).toSet();
      final energy = t0 == null
          ? null
          : ((jsonDecode(t0) as Map)['energy'] as num?)?.toDouble();
      final want = energy == null
          ? 'null'
          : '${double.parse((energy / n).toStringAsFixed(2))}';
      final kcal = [put, re1, re2].every((s) => s.split('/').last == want);
      final checks = [
        bases.length == 1 && bases.first == '$n',
        t0 == t1 && t1 == t2,
        kcal,
        matches(id) == rowsBefore,
      ];
      if (checks.contains(false)) failing++;
      stdout.writeln(
        [
          'ROW',
          recipe.slug,
          n,
          put,
          re1,
          re2,
          for (final c in checks) c ? 1 : 0,
        ].join('\t'),
      );
      final cols = row.keys.where((c) => c != 'host_id').toList();
      side
        ..execute('DELETE FROM recipe_nutrition WHERE recipe_id = ?', [id])
        ..execute(
          'INSERT INTO recipe_nutrition (${cols.join(', ')}) '
          'VALUES (${List.filled(cols.length, '?').join(', ')})',
          [for (final c in cols) row[c]],
        );
    }
  }
  stdout.writeln('combos $combos failing $failing');
  side.dispose();
  db.dispose();
}
