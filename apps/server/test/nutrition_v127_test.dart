// Matcher v127 (batch M110): the review card of a meat the recipe cooks and
// then discards. ONE engine helper, [fatKeptLine] (the line the engine reads
// as `DiscardedMedium.fatKept`), read at three sites: the matches GET's
// optional `fat_kept` key, `gramBasisFor`'s person 0 g basis ("discarded —
// counted as 0 g") and `derivedFor`'s note ("discarded after your …"). No
// stored column, hold or matcherVersion moves (the replay is byte-identical).
//
// Every valid input is a real corpus recipe on the recorded FDC answers; the
// three synthesized inputs are STATED at their tests: the RULE C cap shape
// (400 copies of the stew's wing line) and the owner gate's two — a stored
// food hold on the wing row, and the soup with another recipe's bacon line.
// ignore_for_file: lines_longer_than_80_chars
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:salt_server/src/db/salt_database.dart';
import 'package:salt_server/src/exceptions.dart';
import 'package:salt_server/src/handlers/nutrition_handlers.dart';
import 'package:salt_server/src/nutrition/engine.dart';
import 'package:salt_server/src/nutrition/matcher.dart';
import 'package:salt_shared/salt_shared.dart';
import 'package:test/test.dart';

import 'nutrition_v25_decided_test.dart' as d;
import 'nutrition_v26_cost_test.dart' show capLines;
import 'nutrition_v26_rule_a_test.dart' as a;
import 'support/corpus.dart';
import 'support/cost_bounds.dart';
import 'support/fdc_fixtures.dart';

final _fx = FixtureProvider(pending: pendingSearches);

const _stew = '0096-best-chicken-stew.yaml';

/// The seven rows held `discarded_medium` on a `fatKept` line (the replay's
/// rows; notes N2), each with the record a person picks as "another": the
/// GET's first candidate whose record differs from the row's — on the two
/// bacon rows, whose GET lists 168277 alone, 167869 "Canadian bacon,
/// unprepared" (critic K3); the stew's 2646171 is v117's.
const _seven = [
  (_stew, 3, 2646171),
  ('0023-modern-ham-and-split-pea-soup.yaml', 6, 167869),
  ('0211-french-style-pork-chops-with-apples-and-calvados.yaml', 3, 167869),
  ('0237-milk-braised-pork-loin.yaml', 3, 2705892),
  ('1120-new-england-fish-chowder.yaml', 2, 2705892),
  ('0402-italian-wedding-soup.yaml', 4, 2705863),
  ('0402-italian-wedding-soup.yaml', 5, 173068),
];

/// P4: the policy-strained solids (`strainedSolid`, v117's rows and picks):
/// not held, so no decision resolves a hold — no note, "poured away".
const _strained = [
  ('1207-caldo-de-siete-mares.yaml', 0, 170931),
  ('0538-chinese-style-barbecued-spareribs.yaml', 0, 1104647),
  ('0002-hearty-chicken-noodle-soup.yaml', 1, 2646170),
];

/// The corpus files, sorted, and each one's scopes (the recipe and its
/// titled sections), tagged "file" or "file§title" (v122's loop).
Iterable<(String, Recipe)> _scopes() sync* {
  final files =
      Directory(corpusRecipesDir)
          .listSync()
          .whereType<File>()
          .map((f) => f.uri.pathSegments.last)
          .where((n) => n.endsWith('.yaml'))
          .toList()
        ..sort();
  for (final file in files) {
    final host = loadCorpusRecipe(file);
    yield (file, host);
    for (final sub in host.subsections) {
      yield ('$file§${sub.title ?? ''}', sectionRecipeOf(host, sub));
    }
  }
}

String _sha(Iterable<String> lines) =>
    sha256.convert(utf8.encode(lines.join('\n'))).toString();

Future<(SaltDatabase, Recipe)> _computed(String file) async {
  final (db, _) = a.pathDb();
  final r = loadCorpusRecipe(file);
  await d.editAndCompute(db, _fx, r);
  return (db, r);
}

Map<Object?, Object?> _matchAt(Map<String, Object?> body, int position) =>
    ((body['items']! as List)[position] as Map)['match']! as Map;

void main() {
  test('matcherVersion 112 (v127 itself moved nothing stored)', () {
    // RE-PIN (M112 batch, v130): matcherVersion 112 (was 111).
    // RE-PIN (P9b batch, v131): matcherVersion 113 (was 112).
    // RE-PIN (PB3 batch, v132): matcherVersion 114 (was 113).
    // RE-PIN (fix134 batch, v134): matcherVersion 115 (was 114).
    // RE-PIN (v139 batch, 2026-12-10): matcherVersion 117 (was 116).
    // RE-PIN (v140 batch, 2026-12-11): matcherVersion 118 (was 117).
    // RE-PIN (v141 batch, 2026-12-11): matcherVersion 119 (was 118).
    // RE-PIN (v142 gate, 2026-12-12): matcherVersion 120 (was 119).
    // RE-PIN (v143 gate, 2026-12-16): matcherVersion 121 (was 120).
    // RE-PIN (v144 gate, 2026-12-16): matcherVersion 122 (was 121).
    // RE-PIN (v145 gate, 2026-12-16): matcherVersion 123 (was 122).
    // RE-PIN (v146 gate, 2026-12-16): matcherVersion 124 (was 123).
    // RE-PIN (v147 gate, 2026-12-16): matcherVersion 125 (was 124).
    // RE-PIN (v148 gate, 2026-12-17): matcherVersion 126 (was 125).
    // RE-PIN (v149 gate, 2026-12-17): matcherVersion 127 (was 126).
    // RE-PIN (v150 gate, 2026-12-17): matcherVersion 128 (was 127).
    // RE-PIN (v151 gate, 2026-12-17): matcherVersion 129 (was 128).
    // RE-PIN (v153 gate, 2026-12-17): matcherVersion 130 (was 129).
    // RE-PIN (v154 gate, 2026-12-18): matcherVersion 131 (was 130).
    // RE-PIN (v156 gate, 2026-12-28): matcherVersion 132 (was 131).
    expect(matcherVersion, 132);
  });
  group('v127 (M110: the fatKept card)', skip: skipIfNoCorpus, () {
    property();
    weighed();
    normalized();
    getKey();
    person();
    liquids();
  });
  group('v127 RULE C cap', cost);
}

/// P1: the (corpus file, position) set where [fatKeptLine] is true on the
/// weighed line, over every recipe and titled section line — the seven held
/// rows and 0499-huevos-rancheros.yaml§Refried Beans|3, a section line no
/// line routes to (no section row in the replay; built by the condition,
/// Q6 RULED 2026-11-21). Producers measured by the fixer's probe on the
/// base: `_discardedByName` 0023|6, 0096|3, 0237|3, 0499§Refried Beans|3,
/// 1120|2; `_strainedOut` 0211|3, 0402|4, 0402|5.
void property() {
  test(
    'P1: fatKeptLine is true on exactly eight corpus lines',
    () {
      final got = <String>[];
      for (final (tag, r) in _scopes()) {
        for (final (i, line) in nutritionLines(r).indexed) {
          if (fatKeptLine(r, weighedLine(r, line))) {
            got.add('$tag|$i');
          }
        }
      }
      got.sort();
      expect(got, [
        '0023-modern-ham-and-split-pea-soup.yaml|6',
        '0096-best-chicken-stew.yaml|3',
        '0211-french-style-pork-chops-with-apples-and-calvados.yaml|3',
        '0237-milk-braised-pork-loin.yaml|3',
        '0402-italian-wedding-soup.yaml|4',
        '0402-italian-wedding-soup.yaml|5',
        '0499-huevos-rancheros.yaml§Refried Beans|3',
        '1120-new-england-fish-chowder.yaml|2',
      ]);
      expect(got.length, 8);
      expect(
        _sha(got),
        'c0c608b1809e8e0816492e96076d8b733ea644b239a94a850e9235c57da86330',
      );
    },
    timeout: const Timeout(Duration(minutes: 5)),
  );
}

/// M5 / M11 shown (L7): the GET and the note read the WEIGHED line; on every
/// corpus line whose weighed line differs from the line, the two answers
/// are equal (5 lines, all false).
void weighed() {
  test(
    'the weighed line and the line give the same answer (5 lines)',
    () {
      final differ = <String>[];
      for (final (tag, r) in _scopes()) {
        for (final (i, line) in nutritionLines(r).indexed) {
          final w = weighedLine(r, line);
          if (identical(w, line)) {
            continue;
          }
          differ.add('$tag|$i');
          expect(fatKeptLine(r, w), fatKeptLine(r, line), reason: '$tag|$i');
          expect(fatKeptLine(r, w), isFalse, reason: '$tag|$i');
        }
      }
      expect(differ.length, 5);
    },
    timeout: const Timeout(Duration(minutes: 5)),
  );
}

/// The owner gate's pin (2026-11-22; the hand-edit verifier's finding):
/// [fatKeptLine] asks the medium of the item NORMALIZED, as `heldMediumLine`
/// does. STATED synthesized (v95's idiom): 0023's soup with its bacon line
/// (position 6) replaced by the real corpus line of 0205-smothered-pork-chops,
/// whose item prints a parenthesis ("bacon (about 3 slices)") — read
/// un-normalized, its head noun is "about" and the line is no meat's.
void normalized() {
  test('fatKeptLine reads the item normalized (a printed parenthesis)', () {
    const raw = '3 ounces bacon (about 3 slices), cut into ¼-inch pieces';
    final soup = loadCorpusRecipe('0023-modern-ham-and-split-pea-soup.yaml');
    final bacon = nutritionLines(
      loadCorpusRecipe('0205-smothered-pork-chops.yaml'),
    ).singleWhere((l) => l.raw == raw);
    final group = soup.ingredients.single;
    final r = soup.copyWith(
      id: '${soup.id}-v127-6',
      slug: '${soup.slug}-v127-6',
      ingredients: [
        group.copyWith(
          items: [
            for (final (i, l) in group.items.indexed) i == 6 ? bacon : l,
          ],
        ),
      ],
    );
    final line = weighedLine(r, nutritionLines(r)[6]);
    expect(lineItemOf(line), 'bacon (about 3 slices)');
    expect((heldMediumLine(r, line), fatKeptLine(r, line)), (true, true));
  });
}

/// P2: the key on the real matches GET — the stew's position 3 alone; a held
/// liquid with an eaten part (0286's lemon juice since v130; 0300's salt, the
/// golden's held row until v129, now counted) and one without (0052's salt)
/// carry none.
void getKey() {
  test('P2: best-chicken-stew reads fat_kept on position 3 alone', () async {
    final (db, r) = await _computed(_stew);
    final items = (await matchesBody(db, _fx, r))['items']! as List;
    expect(items, hasLength(17));
    final keyed = [
      for (final (i, item) in items.indexed)
        if (((item as Map)['match'] as Map?)?.containsKey('fat_kept') ?? false)
          (i, (item['match'] as Map)['fat_kept']),
    ];
    expect(keyed, [(3, true)]);
    expect(
      _matchAt(await matchesBody(db, _fx, r), 3)['hold'],
      'discarded_medium',
    );
  });
  // RE-PIN (M112 batch, v130): 0300's divided salt is counted unheld (the
  // owner's ruling of 2026-11-21) — (null, '6.01') (was ('discarded_medium',
  // '6.01')), still no key; the held liquid WITH an eaten part is now
  // 0286's lemon juice (Q10, RULED (a)), held at its plus part.
  for (final (file, raw, hold, grams) in [
    (
      '0300-classic-macaroni-and-cheese.yaml',
      '1 tablespoon plus 1 teaspoon table salt',
      null,
      '6.01',
    ),
    (
      '0286-shrimp-salad.yaml',
      '¼ cup plus 1 tablespoon juice from 2 to 3 lemons, spent halves '
          'reserved',
      'discarded_medium',
      '15.23',
    ),
    (
      '0052-sesame-lemon-cucumber-salad.yaml',
      '1 tablespoon table salt',
      'discarded_medium',
      '-',
    ),
  ]) {
    test('P2: a held liquid reads no key ($file "$raw")', () async {
      final db = a.pathDb().$1;
      final r = d.oneLine(file, raw);
      await d.editAndCompute(db, _fx, r);
      final m = _matchAt(await matchesBody(db, _fx, r), 0);
      expect(
        (m['hold'], (m['grams'] as num?)?.toStringAsFixed(2) ?? '-'),
        (hold, grams),
      );
      expect(m.containsKey('fat_kept'), isFalse);
    });
  }
  // The owner gate's pin (2026-11-21): the key needs the `discarded_medium`
  // hold ITSELF, not any hold (R1: absent on every other row). STATED
  // synthesized stored state (v82's idiom, a food hold written onto a
  // computed row): `food_unavailable`, the hold `unskippedRow` stores on an
  // `auto` row whose food no cache holds (v103 U4) — a hold the engine
  // itself can store on a line that still reads fatKept.
  test('P2: the wing row stored under a food hold reads no key', () async {
    final (db, r) = await _computed(_stew);
    db.upsertIngredientMatch(
      d.rowOf(db, r, 3).copyWith(hold: 'food_unavailable'),
    );
    final m = _matchAt(await matchesBody(db, _fx, r), 3);
    expect(
      (
        m['hold'],
        m.containsKey('fat_kept'),
        fatKeptLine(r, weighedLine(r, nutritionLines(r)[3])),
      ),
      ('food_unavailable', false, true),
    );
  });
}

String _g(double? x) => x?.toStringAsFixed(2) ?? '-';

/// P3 / P4: each verb through the real PUT, then the real GET — the stored
/// row (record, grams, source, hold, status), the GET's `gram_basis` and
/// `hold_note` and whether the `fat_kept` key is present.
void person() {
  test('P3 / P4: the person verbs on the seven and the three strained '
      'solids', () async {
    final got = <String, String>{};
    for (final (file, position, other) in [..._seven, ..._strained]) {
      for (final (verb, puts)
          in <(String, List<Map<String, Object?>> Function(int own))>[
            ('get', (own) => []),
            (
              'confirm',
              (own) => [
                {'confirmed': true},
              ],
            ),
            (
              'pick-same',
              (own) => [
                {'fdc_id': own},
              ],
            ),
            (
              'pick-other',
              (own) => [
                {'fdc_id': other},
              ],
            ),
            (
              'typed',
              (own) => [
                {'grams': 77},
              ],
            ),
            (
              'skip',
              (own) => [
                {'skipped': true},
              ],
            ),
            (
              'skip-back',
              (own) => [
                {'skipped': true},
                {'skipped': false},
              ],
            ),
          ]) {
        final (db, r) = await _computed(file);
        final raw = nutritionLines(r)[position].raw;
        final own = d.rowOf(db, r, position).fdcId!;
        for (final body in puts(own)) {
          try {
            await applyMatchOverride(db, _fx, r, position, {
              'raw': raw,
              ...body,
            });
          } on ValidationException catch (e) {
            fail('${r.slug}|$position $verb refused: ${e.message}');
          }
        }
        final m = _matchAt(await matchesBody(db, _fx, r), position);
        final row = d.rowOf(db, r, position);
        got['${r.slug}|$position $verb'] = [
          row.fdcId,
          _g(row.grams),
          row.gramSource ?? '-',
          row.hold ?? '-',
          row.status,
          m['gram_basis'],
          m['hold_note'],
          if (m.containsKey('fat_kept')) 'key ${m['fat_kept']}' else 'no key',
        ].join(' ¦ ');
      }
    }
    expect(got, _states);
  }, timeout: const Timeout(Duration(minutes: 5)));
}

/// Measured on the v127 tree (base 539c6ce: the 21 confirm / pick lines of
/// the seven read "poured away — counted as 0 g" and "poured away after your
/// …", and no line carried a key — G7's 35 moved lines).
const Map<String, String> _states = {
  'best-chicken-stew|3 get':
      '2727568 ¦ - ¦ - ¦ discarded_medium ¦ auto ¦ null ¦ null ¦ key true',
  'best-chicken-stew|3 confirm':
      '2727568 ¦ 0.00 ¦ discarded ¦ - ¦ confirmed ¦ discarded — counted as 0 g ¦ discarded after your confirm ¦ no key',
  'best-chicken-stew|3 pick-same':
      '2727568 ¦ 0.00 ¦ discarded ¦ - ¦ overridden ¦ discarded — counted as 0 g ¦ discarded after your pick ¦ no key',
  'best-chicken-stew|3 pick-other':
      '2646171 ¦ 0.00 ¦ discarded ¦ - ¦ overridden ¦ discarded — counted as 0 g ¦ discarded after your pick ¦ no key',
  'best-chicken-stew|3 typed':
      '2727568 ¦ 77.00 ¦ override ¦ - ¦ overridden ¦ entered by hand ¦ null ¦ no key',
  'best-chicken-stew|3 skip':
      '2727568 ¦ - ¦ - ¦ - ¦ skipped ¦ null ¦ null ¦ no key',
  'best-chicken-stew|3 skip-back':
      '2727568 ¦ - ¦ - ¦ discarded_medium ¦ auto ¦ null ¦ null ¦ key true',
  'modern-ham-and-split-pea-soup|6 get':
      '168277 ¦ - ¦ - ¦ discarded_medium ¦ auto ¦ null ¦ null ¦ key true',
  'modern-ham-and-split-pea-soup|6 confirm':
      '168277 ¦ 0.00 ¦ discarded ¦ - ¦ confirmed ¦ discarded — counted as 0 g ¦ discarded after your confirm ¦ no key',
  'modern-ham-and-split-pea-soup|6 pick-same':
      '168277 ¦ 0.00 ¦ discarded ¦ - ¦ overridden ¦ discarded — counted as 0 g ¦ discarded after your pick ¦ no key',
  'modern-ham-and-split-pea-soup|6 pick-other':
      '167869 ¦ 0.00 ¦ discarded ¦ - ¦ overridden ¦ discarded — counted as 0 g ¦ discarded after your pick ¦ no key',
  'modern-ham-and-split-pea-soup|6 typed':
      '168277 ¦ 77.00 ¦ override ¦ - ¦ overridden ¦ entered by hand ¦ null ¦ no key',
  'modern-ham-and-split-pea-soup|6 skip':
      '168277 ¦ - ¦ - ¦ - ¦ skipped ¦ null ¦ null ¦ no key',
  'modern-ham-and-split-pea-soup|6 skip-back':
      '168277 ¦ - ¦ - ¦ discarded_medium ¦ auto ¦ null ¦ null ¦ key true',
  'french-style-pork-chops-with-apples-and-calvados|3 get':
      '168277 ¦ - ¦ - ¦ discarded_medium ¦ auto ¦ null ¦ null ¦ key true',
  'french-style-pork-chops-with-apples-and-calvados|3 confirm':
      '168277 ¦ 0.00 ¦ discarded ¦ - ¦ confirmed ¦ discarded — counted as 0 g ¦ discarded after your confirm ¦ no key',
  'french-style-pork-chops-with-apples-and-calvados|3 pick-same':
      '168277 ¦ 0.00 ¦ discarded ¦ - ¦ overridden ¦ discarded — counted as 0 g ¦ discarded after your pick ¦ no key',
  'french-style-pork-chops-with-apples-and-calvados|3 pick-other':
      '167869 ¦ 0.00 ¦ discarded ¦ - ¦ overridden ¦ discarded — counted as 0 g ¦ discarded after your pick ¦ no key',
  'french-style-pork-chops-with-apples-and-calvados|3 typed':
      '168277 ¦ 77.00 ¦ override ¦ - ¦ overridden ¦ entered by hand ¦ null ¦ no key',
  'french-style-pork-chops-with-apples-and-calvados|3 skip':
      '168277 ¦ - ¦ - ¦ - ¦ skipped ¦ null ¦ null ¦ no key',
  'french-style-pork-chops-with-apples-and-calvados|3 skip-back':
      '168277 ¦ - ¦ - ¦ discarded_medium ¦ auto ¦ null ¦ null ¦ key true',
  'milk-braised-pork-loin|3 get':
      '168287 ¦ - ¦ - ¦ discarded_medium ¦ auto ¦ null ¦ null ¦ key true',
  'milk-braised-pork-loin|3 confirm':
      '168287 ¦ 0.00 ¦ discarded ¦ - ¦ confirmed ¦ discarded — counted as 0 g ¦ discarded after your confirm ¦ no key',
  'milk-braised-pork-loin|3 pick-same':
      '168287 ¦ 0.00 ¦ discarded ¦ - ¦ overridden ¦ discarded — counted as 0 g ¦ discarded after your pick ¦ no key',
  'milk-braised-pork-loin|3 pick-other':
      '2705892 ¦ 0.00 ¦ discarded ¦ - ¦ overridden ¦ discarded — counted as 0 g ¦ discarded after your pick ¦ no key',
  'milk-braised-pork-loin|3 typed':
      '168287 ¦ 77.00 ¦ override ¦ - ¦ overridden ¦ entered by hand ¦ null ¦ no key',
  'milk-braised-pork-loin|3 skip':
      '168287 ¦ - ¦ - ¦ - ¦ skipped ¦ null ¦ null ¦ no key',
  'milk-braised-pork-loin|3 skip-back':
      '168287 ¦ - ¦ - ¦ discarded_medium ¦ auto ¦ null ¦ null ¦ key true',
  'new-england-fish-chowder|2 get':
      '168287 ¦ - ¦ - ¦ discarded_medium ¦ auto ¦ null ¦ null ¦ key true',
  'new-england-fish-chowder|2 confirm':
      '168287 ¦ 0.00 ¦ discarded ¦ - ¦ confirmed ¦ discarded — counted as 0 g ¦ discarded after your confirm ¦ no key',
  'new-england-fish-chowder|2 pick-same':
      '168287 ¦ 0.00 ¦ discarded ¦ - ¦ overridden ¦ discarded — counted as 0 g ¦ discarded after your pick ¦ no key',
  'new-england-fish-chowder|2 pick-other':
      '2705892 ¦ 0.00 ¦ discarded ¦ - ¦ overridden ¦ discarded — counted as 0 g ¦ discarded after your pick ¦ no key',
  'new-england-fish-chowder|2 typed':
      '168287 ¦ 77.00 ¦ override ¦ - ¦ overridden ¦ entered by hand ¦ null ¦ no key',
  'new-england-fish-chowder|2 skip':
      '168287 ¦ - ¦ - ¦ - ¦ skipped ¦ null ¦ null ¦ no key',
  'new-england-fish-chowder|2 skip-back':
      '168287 ¦ - ¦ - ¦ discarded_medium ¦ auto ¦ null ¦ null ¦ key true',
  'italian-wedding-soup|4 get':
      '2514745 ¦ - ¦ - ¦ discarded_medium ¦ auto ¦ null ¦ null ¦ key true',
  'italian-wedding-soup|4 confirm':
      '2514745 ¦ 0.00 ¦ discarded ¦ - ¦ confirmed ¦ discarded — counted as 0 g ¦ discarded after your confirm ¦ no key',
  'italian-wedding-soup|4 pick-same':
      '2514745 ¦ 0.00 ¦ discarded ¦ - ¦ overridden ¦ discarded — counted as 0 g ¦ discarded after your pick ¦ no key',
  'italian-wedding-soup|4 pick-other':
      '2705863 ¦ 0.00 ¦ discarded ¦ - ¦ overridden ¦ discarded — counted as 0 g ¦ discarded after your pick ¦ no key',
  'italian-wedding-soup|4 typed':
      '2514745 ¦ 77.00 ¦ override ¦ - ¦ overridden ¦ entered by hand ¦ null ¦ no key',
  'italian-wedding-soup|4 skip':
      '2514745 ¦ - ¦ - ¦ - ¦ skipped ¦ null ¦ null ¦ no key',
  'italian-wedding-soup|4 skip-back':
      '2514745 ¦ - ¦ - ¦ discarded_medium ¦ auto ¦ null ¦ null ¦ key true',
  'italian-wedding-soup|5 get':
      '171796 ¦ - ¦ - ¦ discarded_medium ¦ auto ¦ null ¦ null ¦ key true',
  'italian-wedding-soup|5 confirm':
      '171796 ¦ 0.00 ¦ discarded ¦ - ¦ confirmed ¦ discarded — counted as 0 g ¦ discarded after your confirm ¦ no key',
  'italian-wedding-soup|5 pick-same':
      '171796 ¦ 0.00 ¦ discarded ¦ - ¦ overridden ¦ discarded — counted as 0 g ¦ discarded after your pick ¦ no key',
  'italian-wedding-soup|5 pick-other':
      '173068 ¦ 0.00 ¦ discarded ¦ - ¦ overridden ¦ discarded — counted as 0 g ¦ discarded after your pick ¦ no key',
  'italian-wedding-soup|5 typed':
      '171796 ¦ 77.00 ¦ override ¦ - ¦ overridden ¦ entered by hand ¦ null ¦ no key',
  'italian-wedding-soup|5 skip':
      '171796 ¦ - ¦ - ¦ - ¦ skipped ¦ null ¦ null ¦ no key',
  'italian-wedding-soup|5 skip-back':
      '171796 ¦ - ¦ - ¦ discarded_medium ¦ auto ¦ null ¦ null ¦ key true',
  'caldo-de-siete-mares|0 get':
      '169396 ¦ 0.00 ¦ discarded ¦ - ¦ auto ¦ discarded in cooking — counted as 0 g · approximate (strained out and discarded — what it gives the liquid is not counted) ¦ null ¦ no key',
  'caldo-de-siete-mares|0 confirm':
      '169396 ¦ 0.00 ¦ discarded ¦ - ¦ confirmed ¦ poured away — counted as 0 g ¦ null ¦ no key',
  'caldo-de-siete-mares|0 pick-same':
      '169396 ¦ 0.00 ¦ discarded ¦ - ¦ overridden ¦ poured away — counted as 0 g ¦ null ¦ no key',
  'caldo-de-siete-mares|0 pick-other':
      '170931 ¦ 0.00 ¦ discarded ¦ - ¦ overridden ¦ poured away — counted as 0 g ¦ null ¦ no key',
  'caldo-de-siete-mares|0 typed':
      '169396 ¦ 77.00 ¦ override ¦ - ¦ overridden ¦ entered by hand ¦ null ¦ no key',
  'caldo-de-siete-mares|0 skip':
      '169396 ¦ 0.00 ¦ discarded ¦ - ¦ skipped ¦ poured away — counted as 0 g ¦ null ¦ no key',
  'caldo-de-siete-mares|0 skip-back':
      '169396 ¦ 0.00 ¦ discarded ¦ - ¦ auto ¦ discarded in cooking — counted as 0 g · approximate (strained out and discarded — what it gives the liquid is not counted) ¦ null ¦ no key',
  'chinese-style-barbecued-spareribs|0 get':
      '169231 ¦ 0.00 ¦ discarded ¦ - ¦ auto ¦ discarded in cooking — counted as 0 g · approximate (strained out and discarded — what it gives the liquid is not counted) ¦ null ¦ no key',
  'chinese-style-barbecued-spareribs|0 confirm':
      '169231 ¦ 0.00 ¦ discarded ¦ - ¦ confirmed ¦ poured away — counted as 0 g ¦ null ¦ no key',
  'chinese-style-barbecued-spareribs|0 pick-same':
      '169231 ¦ 0.00 ¦ discarded ¦ - ¦ overridden ¦ poured away — counted as 0 g ¦ null ¦ no key',
  'chinese-style-barbecued-spareribs|0 pick-other':
      '1104647 ¦ 0.00 ¦ discarded ¦ - ¦ overridden ¦ poured away — counted as 0 g ¦ null ¦ no key',
  'chinese-style-barbecued-spareribs|0 typed':
      '169231 ¦ 77.00 ¦ override ¦ - ¦ overridden ¦ entered by hand ¦ null ¦ no key',
  'chinese-style-barbecued-spareribs|0 skip':
      '169231 ¦ 0.00 ¦ discarded ¦ - ¦ skipped ¦ poured away — counted as 0 g ¦ null ¦ no key',
  'chinese-style-barbecued-spareribs|0 skip-back':
      '169231 ¦ 0.00 ¦ discarded ¦ - ¦ auto ¦ discarded in cooking — counted as 0 g · approximate (strained out and discarded — what it gives the liquid is not counted) ¦ null ¦ no key',
  'hearty-chicken-noodle-soup|1 get':
      '171116 ¦ 0.00 ¦ discarded ¦ - ¦ auto ¦ discarded in cooking — counted as 0 g · approximate (strained out and discarded — what it gives the liquid is not counted) ¦ null ¦ no key',
  'hearty-chicken-noodle-soup|1 confirm':
      '171116 ¦ 0.00 ¦ discarded ¦ - ¦ confirmed ¦ poured away — counted as 0 g ¦ null ¦ no key',
  'hearty-chicken-noodle-soup|1 pick-same':
      '171116 ¦ 0.00 ¦ discarded ¦ - ¦ overridden ¦ poured away — counted as 0 g ¦ null ¦ no key',
  'hearty-chicken-noodle-soup|1 pick-other':
      '2646170 ¦ 0.00 ¦ discarded ¦ - ¦ overridden ¦ poured away — counted as 0 g ¦ null ¦ no key',
  'hearty-chicken-noodle-soup|1 typed':
      '171116 ¦ 77.00 ¦ override ¦ - ¦ overridden ¦ entered by hand ¦ null ¦ no key',
  'hearty-chicken-noodle-soup|1 skip':
      '171116 ¦ 0.00 ¦ discarded ¦ - ¦ skipped ¦ poured away — counted as 0 g ¦ null ¦ no key',
  'hearty-chicken-noodle-soup|1 skip-back':
      '171116 ¦ 0.00 ¦ discarded ¦ - ¦ auto ¦ discarded in cooking — counted as 0 g · approximate (strained out and discarded — what it gives the liquid is not counted) ¦ null ¦ no key',
};

/// P4: the held liquids keep the liquid note — 0052's salt (v25's line):
/// a confirm reads "poured away after your confirm", a pick "… pick".
void liquids() {
  for (final (verb, body, note) in [
    ('confirm', {'confirmed': true}, 'poured away after your confirm'),
    ('pick', {'fdc_id': 173468}, 'poured away after your pick'),
  ]) {
    test('P4: a held liquid keeps "poured away" ($verb)', () async {
      const raw = '1 tablespoon table salt';
      final db = a.pathDb().$1;
      final r = d.oneLine('0052-sesame-lemon-cucumber-salad.yaml', raw);
      await d.editAndCompute(db, _fx, r);
      await applyMatchOverride(db, _fx, r, 0, {'raw': raw, ...body});
      final m = _matchAt(await matchesBody(db, _fx, r), 0);
      expect(
        (m['gram_basis'], m['hold_note'], m.containsKey('fat_kept')),
        ('poured away — counted as 0 g', note, false),
      );
    });
  }
}

/// RULE C: the GET's new read on a SYNTHESIZED recipe of [capLines] copies
/// of the stew's wing line ("1 pound chicken wings, halved at joint") with
/// v117's W1-D wing sentences ("Brown wings in dutch oven." "Discard
/// wings.") — every row stored held `discarded_medium` (STATED synthesized
/// cap shape), so the GET asks [fatKeptLine] on each of the 400.
/// The key reads the medium `heldMediumLine` already asked: the GET's step
/// counts equal the base's (measured on 539c6ce and on this tree).
void cost() {
  test(
    'the 400-line held GET: counts as the base, the two fatKept rows keyed',
    () async {
      // A fresh decode for the GET, as the route reads the stored recipe:
      // the compute's step memos are the compute's Recipe's.
      Recipe shape() {
        final stew = loadCorpusRecipe(_stew);
        final wing = nutritionLines(stew)[3];
        return stew.copyWith(
          id: 'v127cap',
          slug: 'v127cap',
          ingredients: [
            // One object per line (a repeated instance is one line to
            // the step readers' identity reads).
            IngredientGroup(
              items: [for (var i = 0; i < capLines; i++) wing.copyWith()],
            ),
          ],
          subsections: const [],
          steps: const [
            RecipeStep(number: 1, text: 'Brown wings in dutch oven.'),
            RecipeStep(number: 2, text: 'Discard wings.'),
          ],
        );
      }

      final db = a.pathDb().$1;
      await d.editAndCompute(db, _fx, shape());
      // The compute holds the first two copies alone (a repeated line), so
      // every row is stored as row 0 is — held, no grams — as the replay
      // stores the seven (STATED: a synthesized stored state).
      final held = d.rowOf(db, shape(), 0);
      expect(held.hold, 'discarded_medium');
      for (var i = 1; i < capLines; i++) {
        db.upsertIngredientMatch(held.copyWith(position: i));
      }
      final r = shape();
      stepIndexCounts.clear();
      final sw = Stopwatch()..start();
      final items = (await matchesBody(db, _fx, r))['items']! as List;
      final ms = sw.elapsedMilliseconds;
      final counts = Map.of(stepIndexCounts);
      // ignore: avoid_print
      print('v127 cap GET ${ms}ms $counts');
      final matches = [
        for (final item in items) (item as Map)['match']! as Map,
      ];
      expect(
        matches.where((m) => m['hold'] == 'discarded_medium').length,
        _capHeld,
      );
      // Every row pays the key's read (each is held); the discard by name
      // names two copies of a repeated line, so two read `fatKept`.
      expect(
        [
          for (final (i, m) in matches.indexed)
            if (m.containsKey('fat_kept')) (i, m['fat_kept']),
        ],
        [(0, true), (1, true)],
      );
      expect(counts, _capCounts);
      expect(ms, lessThan(backstopMs), reason: '${ms}ms');
    },
    skip: skipIfNoCorpus,
    timeout: const Timeout(Duration(minutes: 2)),
  );
}

/// The base's (539c6ce) GET counts on the shape, measured (3 runs, equal);
/// the tip's are the same map — the key's read is the memoized medium.
const Map<String, int> _capCounts = {
  'carriedReads': 1,
  'indexes': 1,
  'memo:starter': 1,
  'heads': 1,
  'memo:braise': 1,
  'memo:strain': 1,
  'lower': 1,
  'sentences': 2,
  'memo:pourAway': 1,
  'cheese': 1,
  'memo:brines': 1,
  'memo:wordHeads': 1,
  'memo:brineWords': 1,
  'memo:parting': 1,
  'words': 7,
  'memo:naming': 1,
  'memo:strainAt': 1,
  'memo:foodNaming': 1,
  'memo:bundles': 1,
  'memo:discards': 1,
  'memo:fatSkimmed': 1,
  'memo:parenthetical': 1,
  'memo:savesRemainder': 1,
  'memo:setAsideLine': 1,
  'memo:measuresOut': 1,
  'memo:reservedWhole': 1,
  'memo:rinsedCureLines': 1,
  // RE-PIN (v142 lane A, 2026-12-11, the owner's ruling 1): + memo:seasoningMixes, once per index (measured).
  'memo:seasoningMixes': 1,
};

/// The shape's rows held `discarded_medium` (measured).
const _capHeld = 400;
