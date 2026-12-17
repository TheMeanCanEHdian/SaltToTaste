// The v126 pins (batch M111, the engine tightening the v122 owner gate
// scheduled; NO matcherVersion bump — no corpus row, rec, section, note or
// bucket moves, so no stored value differs).
//
// R1 — engine.dart `_appliesCure` (its one caller in `_rinsedCureLines`
// passes the rinse's FOOD set, the sentence's heads and the sentence
// directly before): a sentence applies a cure only when one of its rub or
// spread words has an OBJECT that names the food (`_namesCureFood`: O1 the
// food word behind at most one determiner, first or second word; O2 a part
// side / sides — with "of", O1 after it; BARE, by its antecedent, ALL its
// heads FOOD heads), each word read to its clause end ("," or ";").
// R2 — `_scrapedOffLines`' two vessel tests read ONE word-bound list
// (`_vesselNouns`; the tail `_vesselTail` / `_vesselTailOf`, the part rule
// `_vesselParts` a subset of the list, the object `_scrapedVessel`).
//
// The N cases are the kit's (.claude/diag/2026-11-20/m111/kit/cases.tsv,
// 122 = N-R1 80 + N-R2 42): 120 synthesized rule-shape recipes — a STATED
// exception (Q-REP5: no corpus scope holds the shape with a rinse; each
// comment names the corpus sentence its wording follows) — and two corpus
// variants (one step of the real recipe edited, the find hitting exactly
// one step). The synthesized group needs no corpus; every corpus read sits
// inside a test body (the file loads corpusless).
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

import 'nutrition_v26_cost_test.dart' show capLines, capStep, capSteps, capped;
import 'support/corpus.dart';
import 'support/cost_bounds.dart';
import 'support/fdc_fixtures.dart';

const _confit = '1077-turkey-thigh-confit-with-citrus-mustard-sauce.yaml';
const _corned = '0090-new-englandstyle-home-corned-beef-and-cabbage.yaml';
const _turkey =
    '0165-crisp-skin-high-roast-butterflied-turkey-with-sausage-dressing.yaml';
const _rolls = '0510-goi-cuo-n-vietnamese-summer-rolls.yaml';

void main() {
  nCases();
  ownerCases();
  group('v126 (M111) on the corpus', skip: skipIfNoCorpus, corpusCases);
  caps();
}

List<int> _sorted(Set<int> s) => s.toList()..sort();

/// A recipe of [lines] and [steps] (synthesized: a STATED exception — each
/// case names the gate it pins and the corpus sentence its wording follows;
/// the v122 file's `_syn` shape).
Recipe _syn(List<String> lines, List<String> steps) => Recipe(
  id: 'syn',
  title: 'syn',
  slug: 'syn',
  source: const RecipeSource(name: 'Test', type: 'book'),
  ingredients: [
    IngredientGroup(
      items: [
        for (final raw in lines)
          () {
            final p = parseIngredientLine(raw);
            return IngredientLine(
              raw: raw,
              item: p.item,
              prep: p.prep,
              amounts: p.amounts,
            );
          }(),
      ],
    ),
  ],
  steps: [
    for (final (i, s) in steps.indexed) RecipeStep(number: i + 1, text: s),
  ],
);

/// R5 (a): every synthesized N case — its reader, its `want` the expected
/// value, its gate the reason (derived from R1 / R2's text, never from an
/// engine run).
void nCases() {
  group('v126 (M111) N cases (synthesized, stated exceptions)', () {
    for (final (id, reader, lines, steps, want, gate) in _nCases) {
      test(id, () {
        final r = _syn(lines, steps);
        expect(
          _sorted(
            reader == 'cure'
                ? rinsedCureLinesForTest(r)
                : scrapedOffLinesForTest(r),
          ),
          want,
          reason: gate,
        );
      });
    }
    // The fixer's own gate (A23; its mutant, the into / over / on / onto
    // index never advanced past the rub word, survived the kit's cases):
    // (c) reads the first prep AFTER the rub word — an "on" before it is
    // never (c)'s. Synthesized (a STATED exception); wording follows
    // 1077|0|3 "spread remaining onion mixture evenly over thighs."
    test('N-R1-rub prep before the rub word (fixer)', () {
      final r = _syn(
        ['3 large onions, chopped coarse', '4 pounds bone-in turkey thighs'],
        [
          'Arrange thighs in dish. Lay the onions on thighs and rub well.',
          'Rinse thighs well.',
        ],
      );
      expect(
        _sorted(rinsedCureLinesForTest(r)),
        isEmpty,
        reason:
            'R1 (c): the "on" before the rub word is not its prep; "well" names no food',
      );
    });
    // The fixer's own pin (R6: the part recursion made one level survived
    // the kit's two nested cases, each two parts deep): three parts deep,
    // the food after the third "of". Synthesized (a STATED exception);
    // wording follows memphis-style-barbecued-spareribs 0614 "Rub 2
    // tablespoons Spice Rub on each side of each rack of ribs."
    test('N-R2-part of, three deep (fixer)', () {
      final r = _syn(
        ['1 cup chopped fresh dill', '2 racks baby back ribs'],
        [
          'Cover ribs with dill.',
          'Scrape dill off the bottom of the side of each rack of ribs.',
        ],
      );
      expect(
        _sorted(scrapedOffLinesForTest(r)),
        [0],
        reason: 'R2 (P): a part + "of" again, recursively, to the food',
      );
    });
    // And its twin (the nested rest read whole, `_names` anywhere): after a
    // nested part's "of" the food is still read as its first or second word
    // alone — the ruled limit "the food third or later after a part's of".
    // Synthesized (a STATED exception); wording follows
    // memphis-style-barbecued-spareribs 0614 "Rub 2 tablespoons Spice Rub on
    // each side of each rack of ribs."
    test('N-R2-part of, nested, food third word (fixer)', () {
      final r = _syn(
        ['1 cup chopped fresh dill', '2 racks baby back ribs'],
        [
          'Cover ribs with dill.',
          'Scrape dill off the side of the rack of the big smoked ribs.',
        ],
      );
      expect(
        _sorted(scrapedOffLinesForTest(r)),
        isEmpty,
        reason: 'R2 (P): "the big smoked ribs" — the food is the third word',
      );
    });
  });
}

/// The owner gate's pins (2026-11-21): one case for each mutant of the gate's
/// own that the batch's cases left alive and that some sentence tells from
/// the tip (the boundary named in its reason), two for the gate's one lib
/// correction (a compound word naming the food and a line), and one for a
/// mutant of the hand-edit verifier's (a bare part in a sentence that names
/// no head).
void ownerCases() {
  group('v126 (M111) owner gate (synthesized, stated exceptions)', () {
    for (final (id, reader, lines, steps, want, gate) in _ownerCases) {
      test(id, () {
        final r = _syn(lines, steps);
        expect(
          _sorted(
            reader == 'cure'
                ? rinsedCureLinesForTest(r)
                : scrapedOffLinesForTest(r),
          ),
          want,
          reason: gate,
        );
      });
    }
  });
}

/// [file] with ONE step's [find] replaced by [replace] (a STATED synthesized
/// variant of the corpus sentence; the find must hit exactly one step).
Recipe _variant(String file, String find, String replace) {
  final host = loadCorpusRecipe(file);
  var hit = 0;
  final steps = [
    for (final s in host.steps)
      if (s.text.contains(find))
        () {
          hit++;
          return s.copyWith(text: s.text.replaceFirst(find, replace));
        }()
      else
        s,
  ];
  expect(hit, 1, reason: '"$find" in $file');
  return host.copyWith(steps: steps);
}

void corpusCases() {
  // R5 (a): the two corpus variants — the base zeroes the named line.
  test(
    'N-R1-bread-corpus: 0165 "Spread the onions in an even layer on two rimmed baking sheets" zeroes nothing',
    () {
      final r = _variant(
        _turkey,
        'Spread the bread in an even layer',
        'Spread the onions in an even layer',
      );
      expect(
        _sorted(rinsedCureLinesForTest(r)),
        isEmpty,
        reason:
            'R1 spread object: "two rimmed baking sheets" names no food (the base zeroes line 9)',
      );
    },
  );
  test(
    'N-R1-noodles-corpus: 0510 "then spread mint on large plate to dry" zeroes nothing',
    () {
      final r = _variant(
        _rolls,
        'then spread on large plate to dry',
        'then spread mint on large plate to dry',
      );
      expect(
        _sorted(rinsedCureLinesForTest(r)),
        isEmpty,
        reason:
            'R1 spread object: "large plate" names no food, FOOD {water, shrimp} (the base zeroes line 12)',
      );
    },
  );
  // R5 (b): the two true cures, whole (the v122 property's sets): 1077|0|3
  // "spread remaining onion mixture evenly over thighs." (O1) and 0090|1|1
  // "rub each side evenly with salt mixture." (a bare part whose antecedent,
  // the sentence before, names "brisket" alone).
  test('the confit (1077) keeps its five zeroed lines', () {
    expect(_sorted(rinsedCureLinesForTest(loadCorpusRecipe(_confit))), [
      0,
      1,
      2,
      3,
      4,
    ]);
  });
  test('the corned beef (0090) keeps its six zeroed lines', () {
    expect(_sorted(rinsedCureLinesForTest(loadCorpusRecipe(_corned))), [
      0,
      1,
      2,
      3,
      4,
      5,
    ]);
  });
}

String _fill(String prefix, String unit) =>
    prefix +
    List.filled((capStep - prefix.length) ~/ unit.length, unit).join().trim();

/// R5 (e), RULE C: two cap shapes that REACH the object test — the confit's
/// thighs and 399 pepper lines, 120 steps (step 1 a making sentence, every
/// step naming the thighs, the last the rinse), every filler sentence with
/// rub and spread words; and one (ANT) shape that runs the antecedent's word
/// pass on every sentence (1 thigh line + 399 distinct heads, every rub
/// word's bare part with a LINE antecedent). The counts EXACT, the clock a
/// backstop.
void caps() {
  group(
    "RULE C, the rinsed cure's object test at the caps",
    skip: skipIfNoCorpus,
    () {
      for (final (shape, unit, zeroed, compute, get) in _capShapes) {
        test(
          '$shape: the counts exact, within the backstop',
          () async {
            final dir = Directory.systemTemp.createTempSync('salt-v126-cap-');
            final db = SaltDatabase.open(
              ServerConfig(
                dataDir: dir.path,
                logLevel: Level.WARNING,
                trustProxy: false,
              ).dbPath,
            )..upsertSource(slug: 'atk-tv-2023', name: 'ATK', type: 'epub');
            addTearDown(() {
              db.dispose();
              dir.deleteSync(recursive: true);
            });
            final fdc = FixtureProvider(pending: {...pendingSearches});
            final r = capped(
              loadCorpusRecipe(_confit),
              [
                '4 pounds bone-in turkey thighs',
                ...List.filled(capLines - 1, '1½ teaspoons pepper'),
              ],
              [
                _fill('Combine pepper in bowl. Arrange thighs in dish. ', unit),
                for (var k = 1; k < capSteps - 1; k++)
                  _fill('Arrange thighs in dish. ', unit),
                'Rinse thighs well.',
              ],
            ).copyWith(id: 'cap-$shape', slug: 'cap-$shape');
            db.upsertRecipe(
              r,
              sourceSlug: 'atk-tv-2023',
              contentHash: contentHashOf(r),
            );
            final stored = db.recipeByIdOrSlug(r.id)!.recipe;
            stepIndexCounts.clear();
            final sw = Stopwatch()..start();
            expect(await matchAndCompute(db, fdc, stored), isNull);
            expect(sw.elapsedMilliseconds, lessThan(backstopMs));
            final computed = Map.of(stepIndexCounts)..remove('names');
            expectBounded(stored, computed, '$shape compute');
            expect(computed, jsonDecode(compute), reason: '$shape compute');
            expect(
              db
                  .ingredientMatchesFor(r.id)
                  .where((m) => m.gramSource == 'discarded')
                  .length,
              zeroed,
            );
            stepIndexCounts.clear();
            sw.reset();
            await matchesBody(db, fdc, db.recipeByIdOrSlug(r.id)!.recipe);
            expect(sw.elapsedMilliseconds, lessThan(backstopMs));
            final got = Map.of(stepIndexCounts)..remove('names');
            expectBounded(stored, got, '$shape GET');
            expect(got, jsonDecode(get), reason: '$shape GET');
          },
          timeout: const Timeout(Duration(minutes: 3)),
        );
      }
      test(
        'ANT WORD PASS: the counts exact, within the backstop',
        () {
          String w(int k) =>
              'zq${String.fromCharCode(97 + k % 26)}${String.fromCharCode(97 + k ~/ 26 % 26)}x';
          final b = StringBuffer('Arrange thighs in dish. Toss ${w(0)} and ');
          for (var k = 0; b.length < capStep - 40; k++) {
            b.write('rub each side with ${w(k % (capLines - 1))} and ');
          }
          final r = capped(
            loadCorpusRecipe(_confit),
            [
              '4 pounds bone-in turkey thighs',
              for (var k = 0; k < capLines - 1; k++) '1 teaspoon ${w(k)}',
            ],
            [
              for (var k = 0; k < capSteps - 1; k++) b.toString().trim(),
              'Rinse thighs well.',
            ],
          );
          stepIndexCounts.clear();
          final sw = Stopwatch()..start();
          // Every rub word's bare part has a LINE antecedent: nothing zeroed (the
          // base zeroes the lines the sentences name — proof the shape reaches
          // the reader).
          expect(rinsedCureLinesForTest(r), isEmpty);
          expect(sw.elapsedMilliseconds, lessThan(backstopMs));
          final got = Map.of(stepIndexCounts)..remove('names');
          expectBounded(r, got, 'ANT WORD PASS');
          expect(got, jsonDecode(_antCounts), reason: 'ANT WORD PASS');
        },
        timeout: const Timeout(Duration(minutes: 3)),
      );
    },
  );
}

/// (shape, filler unit, zeroed rows, compute counts, GET counts) — the
/// filler one sentence (no ". " inside). CURE NO FOOD OBJECT: every rub and
/// spread word without a food object (0 zeroed; the base zeroes 1, the
/// making sentence's pepper). CURE OVER THIGHS: every spread an application
/// (the making sentence's pepper, 1 line).
// RE-PIN (v142 lane A, 2026-12-11, the owner's ruling 1): +
// memo:seasoningMixes 1 (once per index) on each compute and GET; the ANT
// WORD PASS counts unchanged (measured).
const _capShapes = [
  (
    'CURE NO FOOD OBJECT',
    'rub onion mixture well and spread it on the dish and ',
    0,
    // RE-PIN (v145, 2026-12-16): + memo:dipSentences, once per index, in each
    // of this file's count pins (measured).
    '{"allSentences":1,"cheese":1,"heads":1,"indexes":1,"lower":1,"memo:braise":1,"memo:brineWords":1,"memo:brines":1,"memo:browningFat":1,"memo:bundles":1,"memo:defatsLiquid":1,"memo:dipSentences":1,"memo:dips":1,"memo:discards":1,"memo:foodNaming":1,"memo:keptSolids":1,"memo:leftInBowl":1,"memo:measuresOut":1,"memo:mentionLines":1,"memo:namedHeads":1,"memo:naming":2,"memo:parting":1,"memo:pourAway":1,"memo:reservedWhole":1,"memo:rinsedCureLines":1,"memo:seasoningMixes":1,"memo:savesRemainder":1,"memo:setAsideLine":2,"memo:skinSentences":1,"memo:starter":1,"memo:strain":1,"memo:strainAt":1,"memo:wordHeads":1,"sentences":240,"skinScans":2,"windowLogs":119,"words":25235}',
    '{"allSentences":1,"carriedReads":2,"cheese":1,"heads":1,"indexes":1,"lower":1,"memo:braise":1,"memo:brineWords":1,"memo:brines":1,"memo:browningFat":1,"memo:bundles":1,"memo:cutShare":1,"memo:dipSentences":1,"memo:dips":1,"memo:discards":1,"memo:foodNaming":1,"memo:keptSolids":1,"memo:leftInBowl":1,"memo:liftedFromMarinade":1,"memo:measuresOut":1,"memo:mentionLines":1,"memo:namedHeads":1,"memo:naming":2,"memo:panFatLines":1,"memo:parting":1,"memo:pourAway":1,"memo:reservedWhole":1,"memo:rinsedCureLines":1,"memo:seasoningMixes":1,"memo:savesRemainder":1,"memo:scrapedOff":1,"memo:setAsideLine":2,"memo:skinSentences":1,"memo:starter":1,"memo:strain":1,"memo:strainAt":1,"memo:wordHeads":1,"sentences":240,"skinScans":2,"words":25235}',
  ),
  (
    'CURE OVER THIGHS',
    'rub onion mixture well and spread it over thighs and ',
    1,
    // RE-PIN (since v144, 2026-12-16, lane A, the owner's ruling "Same
    // share"): + memo:stationAddIns, once per index (the coat stations'
    // add-ins, `_stationAddInsOf`, behind its gate; measured).
    '{"allSentences":1,"cheese":1,"heads":1,"indexes":1,"lower":1,"memo:braise":1,"memo:brineWords":1,"memo:brines":1,"memo:browningFat":1,"memo:bundles":1,"memo:cutShare":1,"memo:defatsLiquid":1,"memo:dipSentences":1,"memo:dips":1,"memo:discards":1,"memo:foodNaming":1,"memo:keptSolids":1,"memo:leftInBowl":1,"memo:makingStep":1,"memo:mayHoldCoat":1,"memo:measuresOut":1,"memo:mentionLines":1,"memo:mixtureLines":2,"memo:namedHeads":1,"memo:naming":2,"memo:panFatLines":1,"memo:parting":1,"memo:pourAway":1,"memo:reservedWhole":1,"memo:rinsedCureLines":1,"memo:seasoningMixes":1,"memo:savesRemainder":1,"memo:setAsideLine":2,"memo:skinSentences":1,"memo:starter":1,"memo:stationAddIns":1,"memo:strain":1,"memo:strainAt":1,"memo:wordHeads":1,"sentences":240,"skinScans":2,"windowLogs":119,"words":22974}',
    // RE-PIN (since v144, 2026-12-16, lane A, the owner's ruling "Same
    // share"): + memo:mayHoldCoat and memo:stationAddIns, once per
    // index (the coat stations' add-ins, `_stationAddInsOf`, behind its
    // gate; measured).
    '{"allSentences":1,"carriedReads":2,"cheese":1,"heads":1,"indexes":1,"lower":1,"memo:braise":1,"memo:brineWords":1,"memo:brines":1,"memo:browningFat":1,"memo:bundles":1,"memo:cutShare":1,"memo:dipSentences":1,"memo:dips":1,"memo:discards":1,"memo:foodNaming":1,"memo:keptSolids":1,"memo:leftInBowl":1,"memo:liftedFromMarinade":1,"memo:makingStep":1,"memo:mayHoldCoat":1,"memo:measuresOut":1,"memo:mentionLines":1,"memo:mixtureLines":2,"memo:namedHeads":1,"memo:naming":2,"memo:panFatLines":1,"memo:parting":1,"memo:pourAway":1,"memo:reservedWhole":1,"memo:rinsedCureLines":1,"memo:seasoningMixes":1,"memo:savesRemainder":1,"memo:scrapedOff":1,"memo:setAsideLine":2,"memo:skinSentences":1,"memo:starter":1,"memo:stationAddIns":1,"memo:strain":1,"memo:strainAt":1,"memo:wordHeads":1,"sentences":240,"skinScans":2,"words":22974}',
  ),
];

const _antCounts =
    '{"heads":1,"indexes":1,"lower":1,"memo:mentionLines":1,"memo:named":400,"memo:namedHeads":1,"memo:naming":11,"memo:namingAll":1,"memo:rinsedCureLines":1,"sentences":239,"windowLogs":119,"words":25112}';

/// R5 (a): the kit's 120 synthesized N cases (id, reader, lines, steps,
/// want, gate), in the kit's order.
const _nCases = <(String, String, List<String>, List<String>, List<int>, String)>[
  // synthesized (a STATED exception, Q-REP5); wording follows 1077|0|3 "spread remaining onion mixture evenly over thighs."
  (
    'N-R1-bread-syn',
    'cure',
    ['3 large onions, chopped coarse', '4 pounds bone-in turkey thighs'],
    [
      'Arrange turkey thighs in dish. Spread the onions in an even layer on two rimmed baking sheets.',
      'Rinse thighs well.',
    ],
    <int>[],
    "R1 spread object: a vessel (the brief's synthesized variant)",
  ),
  // synthesized (a STATED exception, Q-REP5); wording follows 1077|0|3 "spread remaining onion mixture evenly over thighs."
  (
    'N-R1-beside',
    'cure',
    ['3 large onions, chopped coarse', '4 pounds bone-in turkey thighs'],
    [
      'Arrange turkey thighs in dish. Spread the onions on the baking sheet beside the thighs.',
      'Rinse thighs well.',
    ],
    <int>[],
    'R1 two-word reach: the food third or later is not the object',
  ),
  // synthesized (a STATED exception, Q-REP5); wording follows 1077|0|3 "spread remaining onion mixture evenly over thighs."
  (
    'N-R1-F1 second word',
    'cure',
    [
      '3 large onions, chopped coarse (4¾ cups)',
      '2½ tablespoons table salt for curing',
      '4½ teaspoons sugar',
      '4 pounds bone-in turkey thighs',
    ],
    [
      'Process onions, salt, and sugar in food processor. Arrange turkey thighs in single layer in dish. Spread remaining onion mixture evenly over the turkey thighs.',
      'Remove thighs from onion mixture and rinse well.',
    ],
    [0, 1, 2],
    'R1: F1 second word',
  ),
  // synthesized (a STATED exception, Q-REP5); wording follows 1077|0|3 "spread remaining onion mixture evenly over thighs."
  (
    'N-R1-F1 third word (limit)',
    'cure',
    [
      '3 large onions, chopped coarse (4¾ cups)',
      '2½ tablespoons table salt for curing',
      '4½ teaspoons sugar',
      '4 pounds bone-in turkey thighs',
    ],
    [
      'Process onions, salt, and sugar in food processor. Arrange turkey thighs in single layer in dish. Spread remaining onion mixture evenly over the two big thighs.',
      'Remove thighs from onion mixture and rinse well.',
    ],
    <int>[],
    'R1: F1 third word (limit)',
  ),
  // synthesized (a STATED exception, Q-REP5); wording follows 1077|0|3 "spread remaining onion mixture evenly over thighs."
  (
    'N-R1-det each',
    'cure',
    [
      '3 large onions, chopped coarse (4¾ cups)',
      '2½ tablespoons table salt for curing',
      '4½ teaspoons sugar',
      '4 pounds bone-in turkey thighs',
    ],
    [
      'Process onions, salt, and sugar in food processor. Arrange turkey thighs in single layer in dish. Spread remaining onion mixture evenly over each turkey thigh.',
      'Remove thighs from onion mixture and rinse well.',
    ],
    [0, 1, 2],
    'R1: det each',
  ),
  // synthesized (a STATED exception, Q-REP5); wording follows 1077|0|3 "spread remaining onion mixture evenly over thighs."
  (
    'N-R1-det both',
    'cure',
    [
      '3 large onions, chopped coarse (4¾ cups)',
      '2½ tablespoons table salt for curing',
      '4½ teaspoons sugar',
      '4 pounds bone-in turkey thighs',
    ],
    [
      'Process onions, salt, and sugar in food processor. Arrange turkey thighs in single layer in dish. Spread remaining onion mixture evenly over both turkey thighs.',
      'Remove thighs from onion mixture and rinse well.',
    ],
    [0, 1, 2],
    'R1: det both',
  ),
  // synthesized (a STATED exception, Q-REP5); wording follows 1077|0|3 "spread remaining onion mixture evenly over thighs."
  (
    'N-R1-det all',
    'cure',
    [
      '3 large onions, chopped coarse (4¾ cups)',
      '2½ tablespoons table salt for curing',
      '4½ teaspoons sugar',
      '4 pounds bone-in turkey thighs',
    ],
    [
      'Process onions, salt, and sugar in food processor. Arrange turkey thighs in single layer in dish. Spread remaining onion mixture evenly over all turkey thighs.',
      'Remove thighs from onion mixture and rinse well.',
    ],
    [0, 1, 2],
    'R1: det all',
  ),
  // synthesized (a STATED exception, Q-REP5); wording follows 0090|1|1 "rub each side evenly with salt mixture."
  (
    'N-R1-part each (the corned shape)',
    'cure',
    [
      '3 large onions, chopped coarse (4¾ cups)',
      '2½ tablespoons table salt for curing',
      '4½ teaspoons sugar',
      '4 pounds bone-in turkey thighs',
    ],
    [
      'Process onions, salt, and sugar in food processor. Arrange turkey thighs in single layer in dish. Rub each side evenly with onion mixture.',
      'Remove thighs from onion mixture and rinse well.',
    ],
    [0, 1, 2],
    'R1: part each (the corned shape)',
  ),
  // synthesized (a STATED exception, Q-REP5); wording follows 0090|1|1 "rub each side evenly with salt mixture."
  (
    'N-R1-part both',
    'cure',
    [
      '3 large onions, chopped coarse (4¾ cups)',
      '2½ tablespoons table salt for curing',
      '4½ teaspoons sugar',
      '4 pounds bone-in turkey thighs',
    ],
    [
      'Process onions, salt, and sugar in food processor. Arrange turkey thighs in single layer in dish. Rub both sides evenly with onion mixture.',
      'Remove thighs from onion mixture and rinse well.',
    ],
    [0, 1, 2],
    'R1: part both',
  ),
  // synthesized (a STATED exception, Q-REP5); wording follows 0090|1|1 "rub each side evenly with salt mixture."
  (
    'N-R1-part all',
    'cure',
    [
      '3 large onions, chopped coarse (4¾ cups)',
      '2½ tablespoons table salt for curing',
      '4½ teaspoons sugar',
      '4 pounds bone-in turkey thighs',
    ],
    [
      'Process onions, salt, and sugar in food processor. Arrange turkey thighs in single layer in dish. Rub all sides evenly with onion mixture.',
      'Remove thighs from onion mixture and rinse well.',
    ],
    [0, 1, 2],
    'R1: part all',
  ),
  // synthesized (a STATED exception, Q-REP5); wording follows 0090|1|1 "rub each side evenly with salt mixture."
  (
    'N-R1-part the, bare (refused)',
    'cure',
    [
      '3 large onions, chopped coarse (4¾ cups)',
      '2½ tablespoons table salt for curing',
      '4½ teaspoons sugar',
      '4 pounds bone-in turkey thighs',
    ],
    [
      'Process onions, salt, and sugar in food processor. Arrange turkey thighs in single layer in dish. Rub the sides evenly with onion mixture.',
      'Remove thighs from onion mixture and rinse well.',
    ],
    <int>[],
    'R1: part the, bare (refused)',
  ),
  // synthesized (a STATED exception, Q-REP5); wording follows 0090|1|1 "rub each side evenly with salt mixture."
  (
    'N-R1-part the, of food',
    'cure',
    [
      '3 large onions, chopped coarse (4¾ cups)',
      '2½ tablespoons table salt for curing',
      '4½ teaspoons sugar',
      '4 pounds bone-in turkey thighs',
    ],
    [
      'Process onions, salt, and sugar in food processor. Arrange turkey thighs in single layer in dish. Rub the sides of the thighs with onion mixture.',
      'Remove thighs from onion mixture and rinse well.',
    ],
    [0, 1, 2],
    'R1: part the, of food',
  ),
  // synthesized (a STATED exception, Q-REP5); wording follows 0090|1|1 "rub each side evenly with salt mixture."
  (
    'N-R1-part of no food (refused)',
    'cure',
    [
      '3 large onions, chopped coarse (4¾ cups)',
      '2½ tablespoons table salt for curing',
      '4½ teaspoons sugar',
      '4 pounds bone-in turkey thighs',
    ],
    [
      'Process onions, salt, and sugar in food processor. Arrange turkey thighs in single layer in dish. Rub all sides of the baking dish with onion mixture.',
      'Remove thighs from onion mixture and rinse well.',
    ],
    <int>[],
    'R1: part of no food (refused)',
  ),
  // synthesized (a STATED exception, Q-REP5); wording follows 0090|1|1 "rub each side evenly with salt mixture."
  (
    'N-R1-rub with',
    'cure',
    [
      '3 large onions, chopped coarse (4¾ cups)',
      '2½ tablespoons table salt for curing',
      '4½ teaspoons sugar',
      '4 pounds bone-in turkey thighs',
    ],
    [
      'Process onions, salt, and sugar in food processor. Arrange turkey thighs in single layer in dish. Pat thighs dry and rub with onion mixture.',
      'Remove thighs from onion mixture and rinse well.',
    ],
    [0, 1, 2],
    'R1: rub with',
  ),
  // synthesized (a STATED exception, Q-REP5); wording follows 0090|1|1 "rub each side evenly with salt mixture."
  (
    'N-R1-rub with, no food before',
    'cure',
    [
      '3 large onions, chopped coarse (4¾ cups)',
      '2½ tablespoons table salt for curing',
      '4½ teaspoons sugar',
      '4 pounds bone-in turkey thighs',
    ],
    [
      'Process onions, salt, and sugar in food processor. Arrange turkey thighs in single layer in dish. Toast the bread and rub with onion mixture.',
      'Remove thighs from onion mixture and rinse well.',
    ],
    <int>[],
    'R1: rub with, no food before',
  ),
  // synthesized (a STATED exception, Q-REP5); wording follows 0090|1|1 "rub each side evenly with salt mixture."
  (
    'N-R1-rub adverb (limit)',
    'cure',
    [
      '3 large onions, chopped coarse (4¾ cups)',
      '2½ tablespoons table salt for curing',
      '4½ teaspoons sugar',
      '4 pounds bone-in turkey thighs',
    ],
    [
      'Process onions, salt, and sugar in food processor. Arrange turkey thighs in single layer in dish. Pat thighs dry and rub evenly with onion mixture.',
      'Remove thighs from onion mixture and rinse well.',
    ],
    <int>[],
    'R1: rub adverb (limit)',
  ),
  // synthesized (a STATED exception, Q-REP5); wording follows 0090|1|1 "rub each side evenly with salt mixture."
  (
    'N-R1-rub direct object clause ends',
    'cure',
    [
      '3 large onions, chopped coarse (4¾ cups)',
      '2½ tablespoons table salt for curing',
      '4½ teaspoons sugar',
      '4 pounds bone-in turkey thighs',
    ],
    [
      'Process onions, salt, and sugar in food processor. Arrange turkey thighs in single layer in dish. Set out the onion rub, thighs, and pepper.',
      'Remove thighs from onion mixture and rinse well.',
    ],
    <int>[],
    'R1: rub direct object clause ends',
  ),
  // synthesized (a STATED exception, Q-REP5); wording follows 0090|1|1 "rub each side evenly with salt mixture."
  (
    'N-R1-part not sentence-initial',
    'cure',
    [
      '3 large onions, chopped coarse (4¾ cups)',
      '2½ tablespoons table salt for curing',
      '4½ teaspoons sugar',
      '4 pounds bone-in turkey thighs',
    ],
    [
      'Process onions, salt, and sugar in food processor. Arrange turkey thighs in single layer in dish. Pat thighs dry, then rub each side with onion mixture.',
      'Remove thighs from onion mixture and rinse well.',
    ],
    [0, 1, 2],
    'R1: part not sentence-initial',
  ),
  // synthesized (a STATED exception, Q-REP5); wording follows 0090|1|1 "rub each side evenly with salt mixture."
  (
    'N-R1-part bare in (c) (refused)',
    'cure',
    [
      '3 large onions, chopped coarse (4¾ cups)',
      '2½ tablespoons table salt for curing',
      '4½ teaspoons sugar',
      '4 pounds bone-in turkey thighs',
    ],
    [
      'Process onions, salt, and sugar in food processor. Arrange turkey thighs in single layer in dish. Rub onion mixture on both sides.',
      'Remove thighs from onion mixture and rinse well.',
    ],
    <int>[],
    'R1: part bare in (c) (refused)',
  ),
  // synthesized (a STATED exception, Q-REP5); wording follows 1077|0|3 "spread remaining onion mixture evenly over thighs."
  (
    'N-R1-part bare in (S) (refused)',
    'cure',
    [
      '3 large onions, chopped coarse (4¾ cups)',
      '2½ tablespoons table salt for curing',
      '4½ teaspoons sugar',
      '4 pounds bone-in turkey thighs',
    ],
    [
      'Process onions, salt, and sugar in food processor. Arrange turkey thighs in single layer in dish. Spread remaining onion mixture on both sides.',
      'Remove thighs from onion mixture and rinse well.',
    ],
    <int>[],
    'R1: part bare in (S) (refused)',
  ),
  // synthesized (a STATED exception, Q-REP5); wording follows 1077|0|3 "spread remaining onion mixture evenly over thighs."
  (
    'N-R1-over all of (limit)',
    'cure',
    [
      '3 large onions, chopped coarse (4¾ cups)',
      '2½ tablespoons table salt for curing',
      '4½ teaspoons sugar',
      '4 pounds bone-in turkey thighs',
    ],
    [
      'Process onions, salt, and sugar in food processor. Arrange turkey thighs in single layer in dish. Spread remaining onion mixture evenly over all of the thighs.',
      'Remove thighs from onion mixture and rinse well.',
    ],
    <int>[],
    'R1: over all of (limit)',
  ),
  // synthesized (a STATED exception, Q-REP5); wording follows 0090|1|1 "rub each side evenly with salt mixture."
  (
    'N-R1-rub over',
    'cure',
    [
      '3 large onions, chopped coarse (4¾ cups)',
      '2½ tablespoons table salt for curing',
      '4½ teaspoons sugar',
      '4 pounds bone-in turkey thighs',
    ],
    [
      'Process onions, salt, and sugar in food processor. Arrange turkey thighs in single layer in dish. Rub onion mixture over thighs.',
      'Remove thighs from onion mixture and rinse well.',
    ],
    [0, 1, 2],
    'R1: rub over',
  ),
  // synthesized (a STATED exception, Q-REP5); wording follows 0090|1|1 "rub each side evenly with salt mixture."
  (
    'N-R1-rub on',
    'cure',
    [
      '3 large onions, chopped coarse (4¾ cups)',
      '2½ tablespoons table salt for curing',
      '4½ teaspoons sugar',
      '4 pounds bone-in turkey thighs',
    ],
    [
      'Process onions, salt, and sugar in food processor. Arrange turkey thighs in single layer in dish. Rub onion mixture on thighs.',
      'Remove thighs from onion mixture and rinse well.',
    ],
    [0, 1, 2],
    'R1: rub on',
  ),
  // synthesized (a STATED exception, Q-REP5); wording follows 0090|1|1 "rub each side evenly with salt mixture."
  (
    'N-R1-rub onto',
    'cure',
    [
      '3 large onions, chopped coarse (4¾ cups)',
      '2½ tablespoons table salt for curing',
      '4½ teaspoons sugar',
      '4 pounds bone-in turkey thighs',
    ],
    [
      'Process onions, salt, and sugar in food processor. Arrange turkey thighs in single layer in dish. Rub onion mixture onto thighs.',
      'Remove thighs from onion mixture and rinse well.',
    ],
    [0, 1, 2],
    'R1: rub onto',
  ),
  // synthesized (a STATED exception, Q-REP5); wording follows 0090|1|1 "rub each side evenly with salt mixture."
  (
    'N-R1-rub clause ends (limit)',
    'cure',
    [
      '3 large onions, chopped coarse (4¾ cups)',
      '2½ tablespoons table salt for curing',
      '4½ teaspoons sugar',
      '4 pounds bone-in turkey thighs',
    ],
    [
      'Process onions, salt, and sugar in food processor. Arrange turkey thighs in single layer in dish. Rub onion mixture well, pressing it into thighs.',
      'Remove thighs from onion mixture and rinse well.',
    ],
    <int>[],
    'R1: rub clause ends (limit)',
  ),
  // synthesized (a STATED exception, Q-REP5); wording follows 0090|1|1 "rub each side evenly with salt mixture."
  (
    'N-R1-rub noun (0203)',
    'cure',
    [
      '3 large onions, chopped coarse (4¾ cups)',
      '2½ tablespoons table salt for curing',
      '4½ teaspoons sugar',
      '4 pounds bone-in turkey thighs',
    ],
    [
      'Process onions, salt, and sugar in food processor. Arrange turkey thighs in single layer in dish. Combine the rub ingredients in a small bowl.',
      'Remove thighs from onion mixture and rinse well.',
    ],
    <int>[],
    'R1: rub noun (0203)',
  ),
  // synthesized (a STATED exception, Q-REP5); wording follows 1077|0|3 "spread remaining onion mixture evenly over thighs."
  (
    'N-R1-spread clause ends (1129)',
    'cure',
    [
      '3 large onions, chopped coarse (4¾ cups)',
      '2½ tablespoons table salt for curing',
      '4½ teaspoons sugar',
      '4 pounds bone-in turkey thighs',
    ],
    [
      'Process onions, salt, and sugar in food processor. Arrange turkey thighs in single layer in dish. Spread remaining onion mixture in even layer, leaving 1-inch border on the thighs.',
      'Remove thighs from onion mixture and rinse well.',
    ],
    <int>[],
    'R1: spread clause ends (1129)',
  ),
  // synthesized (a STATED exception, Q-REP5); wording follows 1077|0|3 "spread remaining onion mixture evenly over thighs."
  (
    'N-R1-spread clause ends at ;',
    'cure',
    [
      '3 large onions, chopped coarse (4¾ cups)',
      '2½ tablespoons table salt for curing',
      '4½ teaspoons sugar',
      '4 pounds bone-in turkey thighs',
    ],
    [
      'Process onions, salt, and sugar in food processor. Arrange turkey thighs in single layer in dish. Spread remaining onion mixture in even layer; leave border on the thighs.',
      'Remove thighs from onion mixture and rinse well.',
    ],
    <int>[],
    'R1: spread clause ends at ;',
  ),
  // synthesized (a STATED exception, Q-REP5); wording follows 1077|0|3 "spread remaining onion mixture evenly over thighs."
  (
    'N-R1-every spread',
    'cure',
    [
      '3 large onions, chopped coarse (4¾ cups)',
      '2½ tablespoons table salt for curing',
      '4½ teaspoons sugar',
      '4 pounds bone-in turkey thighs',
    ],
    [
      'Process onions, salt, and sugar in food processor. Arrange turkey thighs in single layer in dish. Spread half of onion mixture over bottom of dish, arrange thighs on top, and spread remaining onion mixture over thighs.',
      'Remove thighs from onion mixture and rinse well.',
    ],
    [0, 1, 2],
    'R1: every spread',
  ),
  // synthesized (a STATED exception, Q-REP5); wording follows 0090|1|1 "rub each side evenly with salt mixture."
  (
    'N-R1-every rub',
    'cure',
    [
      '3 large onions, chopped coarse (4¾ cups)',
      '2½ tablespoons table salt for curing',
      '4½ teaspoons sugar',
      '4 pounds bone-in turkey thighs',
    ],
    [
      'Process onions, salt, and sugar in food processor. Arrange turkey thighs in single layer in dish. Stir salt into onion rub, then rub thighs with it.',
      'Remove thighs from onion mixture and rinse well.',
    ],
    [0, 1, 2],
    'R1: every rub',
  ),
  // synthesized (a STATED exception, Q-REP5); wording follows 0090|1|1 "rub each side evenly with salt mixture."
  (
    'N-R1-pronoun (limit)',
    'cure',
    [
      '3 large onions, chopped coarse (4¾ cups)',
      '2½ tablespoons table salt for curing',
      '4½ teaspoons sugar',
      '4 pounds bone-in turkey thighs',
    ],
    [
      'Process onions, salt, and sugar in food processor. Arrange turkey thighs in single layer in dish. Pat thighs dry and rub them with onion mixture.',
      'Remove thighs from onion mixture and rinse well.',
    ],
    <int>[],
    'R1: pronoun (limit)',
  ),
  // synthesized (a STATED exception, Q-REP5); wording follows 1077|0|3 "spread remaining onion mixture evenly over thighs."
  (
    'N-R1-synonym (limit)',
    'cure',
    [
      '3 large onions, chopped coarse (4¾ cups)',
      '2½ tablespoons table salt for curing',
      '4½ teaspoons sugar',
      '4 pounds bone-in turkey thighs',
    ],
    [
      'Process onions, salt, and sugar in food processor. Arrange turkey thighs in single layer in dish. Spread remaining onion mixture evenly over the meat.',
      'Remove thighs from onion mixture and rinse well.',
    ],
    <int>[],
    'R1: synonym (limit)',
  ),
  // synthesized (a STATED exception, Q-REP5); wording follows the corpus sentence the gate names (0510|5|7 "spread ¼ cup herb mixture over pork.")
  (
    'N-R1-not the rinsed food',
    'cure',
    [
      '3 large onions, chopped coarse (4¾ cups)',
      '2½ tablespoons table salt for curing',
      '4½ teaspoons sugar',
      '4 pounds bone-in turkey thighs',
      '1 pound pork belly',
    ],
    [
      'Process onions, salt, and sugar in food processor. Arrange turkey thighs in single layer in dish. Spread remaining onion mixture over pork belly.',
      'Remove thighs from onion mixture and rinse well.',
    ],
    <int>[],
    'R1: the object names a line that is not the rinsed food (the FOOD set, never every head; census CURE22 0510|5|7 "spread ¼ cup herb mixture over pork.")',
  ),
  // synthesized (a STATED exception, Q-REP5); wording follows 1077|0|3 "spread remaining onion mixture evenly over thighs."
  (
    'N-R1-two foods',
    'cure',
    [
      '3 large onions, chopped coarse (4¾ cups)',
      '2½ tablespoons table salt for curing',
      '4½ teaspoons sugar',
      '4 pounds bone-in turkey thighs',
      '1 pound pork belly',
    ],
    [
      'Process onions, salt, and sugar in food processor. Arrange turkey thighs in single layer in dish. Spread remaining onion mixture over pork belly.',
      'Rinse thighs and pork belly well.',
    ],
    [0, 1, 2],
    'R1: a rinse naming two foods — an application to either',
  ),
  // synthesized (a STATED exception, Q-REP5); wording follows 0090|1|1 "rub each side evenly with salt mixture."
  (
    'N-R1-H1 rub with garlic (C01)',
    'cure',
    [
      '1 garlic clove, peeled',
      '4 slices country bread',
      '1 pound extra-large shrimp',
    ],
    [
      'Dissolve salt in water and submerge shrimp. Toast the bread and rub with garlic.',
      'Drain shrimp, rinse, and pat dry.',
    ],
    <int>[],
    'R1 (repair): H1 rub with garlic (C01) — a non-cure beside a brined, rinsed food',
  ),
  // synthesized (a STATED exception, Q-REP5); wording follows 0090|1|1 "rub each side evenly with salt mixture."
  (
    'N-R1-H1 rubbed with garlic (C02)',
    'cure',
    [
      '1 garlic clove, peeled',
      '4 slices country bread',
      '1 pound extra-large shrimp',
    ],
    [
      'Dissolve salt in water and submerge shrimp. Broil the bread until golden and, while hot, rub with garlic.',
      'Drain shrimp, rinse, and pat dry.',
    ],
    <int>[],
    'R1 (repair): H1 rubbed with garlic (C02) — a non-cure beside a brined, rinsed food',
  ),
  // synthesized (a STATED exception, Q-REP5); wording follows 0090|1|1 "rub each side evenly with salt mixture."
  (
    'N-R1-H2 rub zucchini both sides (C03)',
    'cure',
    [
      '2 tablespoons olive oil',
      '2 medium zucchini, halved lengthwise',
      '1 pound extra-large shrimp',
    ],
    [
      'Dissolve salt in water and submerge shrimp. Rub the zucchini on both sides with oil.',
      'Drain shrimp, rinse, and pat dry.',
    ],
    <int>[],
    'R1 (repair): H2 rub zucchini both sides (C03) — a non-cure beside a brined, rinsed food',
  ),
  // synthesized (a STATED exception, Q-REP5); wording follows 1077|0|3 "spread remaining onion mixture evenly over thighs."
  (
    'N-R1-H2 spread butter both sides (C04)',
    'cure',
    [
      '4 tablespoons unsalted butter, softened',
      '4 slices country bread',
      '1 pound extra-large shrimp',
    ],
    [
      'Dissolve salt in water and submerge shrimp. Spread the butter on both sides and toast the bread.',
      'Drain shrimp, rinse, and pat dry.',
    ],
    <int>[],
    'R1 (repair): H2 spread butter both sides (C04) — a non-cure beside a brined, rinsed food',
  ),
  // synthesized (a STATED exception, Q-REP5); wording follows 0090|1|1 "rub each side evenly with salt mixture."
  (
    'N-R1-H2 rub each side bread (C05)',
    'cure',
    [
      '1 garlic clove, peeled',
      '4 slices country bread',
      '1 pound extra-large shrimp',
    ],
    [
      'Dissolve salt in water and submerge shrimp. Toast the bread, then rub each side with garlic.',
      'Drain shrimp, rinse, and pat dry.',
    ],
    <int>[],
    'R1 (repair): H2 rub each side bread (C05) — a non-cure beside a brined, rinsed food',
  ),
  // synthesized (a STATED exception, Q-REP5); wording follows 0090|1|1 "rub each side evenly with salt mixture."
  (
    'N-R1-H2 rub the bread both sides (T05)',
    'cure',
    [
      '1 garlic clove, peeled',
      '4 slices country bread',
      '4 pounds bone-in turkey thighs',
    ],
    [
      'Arrange thighs in dish. Rub the bread on both sides with garlic.',
      'Rinse thighs well.',
    ],
    <int>[],
    'R1 (repair): a bare part after a non-food object',
  ),
  // synthesized (a STATED exception, Q-REP5); wording follows 1077|0|3 "spread remaining onion mixture evenly over thighs."
  (
    'N-R1-food word as modifier (limit, fails OPEN)',
    'cure',
    ['2 cups pecans', '1 (12-pound) turkey'],
    [
      'Submerge turkey in brine. Spread the pecans on the turkey platter to cool.',
      'Remove the turkey from the brine and rinse it well.',
    ],
    [0],
    'R1 ruled limit (C06; no corpus sentence of the shape): O1 reads "turkey" of "the turkey platter" as the food — the rule zeroes the pecans',
  ),
  // synthesized (a STATED exception, Q-REP5); wording follows 0090|1|1 "rub each side evenly with salt mixture."
  (
    'N-R1-rub the food dry (limit, fails OPEN)',
    'cure',
    ['1 tablespoon vegetable oil', '1 (5-pound) beef brisket'],
    [
      'Combine salt and spices. Rub the brisket dry with paper towels, then with oil.',
      'Rinse brisket and pat it dry.',
    ],
    [0],
    'R1 ruled limit (C13; no corpus "rub <food> dry" sentence): a rub whose direct object is the food applies, whatever it rubs on — the rule zeroes the oil',
  ),
  // synthesized (a STATED exception, Q-REP5); wording follows 0090|1|1 "rub each side evenly with salt mixture."
  (
    'N-R1-rub with, food before but not the object',
    'cure',
    [
      '1 garlic clove, peeled',
      '4 slices country bread',
      '4 pounds bone-in turkey thighs',
    ],
    [
      'Arrange thighs in dish. Arrange thighs in dish, toast the bread, and rub with garlic.',
      'Rinse thighs well.',
    ],
    <int>[],
    'R1 (ANT-with, Q11 2026-11-20): the LAST head before the rub word is "bread", a line and no food — refused (was a fail-open limit [0 1] under QA); kills (ANT-with) last -> any / first',
  ),
  // synthesized (a STATED exception, Q-REP5); wording follows 1077|0|3 "spread remaining onion mixture evenly over thighs."
  (
    'N-R1-pecans same step',
    'cure',
    [
      '3 large onions, chopped coarse (4¾ cups)',
      '2½ tablespoons table salt for curing',
      '4½ teaspoons sugar',
      '4 pounds bone-in turkey thighs',
      '1 cup pecans',
    ],
    [
      'Process onions, salt, and sugar in food processor. Arrange turkey thighs in single layer in dish. Spread remaining onion mixture evenly over thighs. Spread pecans on rimmed baking sheet and toast until fragrant.',
      'Remove thighs from onion mixture and rinse well.',
    ],
    [0, 1, 2],
    'R1 spread object: a vessel (the v122 owner gate quirk_probe_r3: the same step)',
  ),
  // synthesized (a STATED exception, Q-REP5); wording follows 1077|0|3 "spread remaining onion mixture evenly over thighs."
  (
    'N-R1-pecans later step',
    'cure',
    [
      '3 large onions, chopped coarse (4¾ cups)',
      '2½ tablespoons table salt for curing',
      '4½ teaspoons sugar',
      '4 pounds bone-in turkey thighs',
      '1 cup pecans',
    ],
    [
      'Process onions, salt, and sugar in food processor. Arrange turkey thighs in single layer in dish. Spread remaining onion mixture evenly over thighs.',
      'Turn thighs. Spread pecans on rimmed baking sheet and toast until fragrant.',
      'Remove thighs from onion mixture and rinse well.',
    ],
    [0, 1, 2],
    'R1 spread object: a vessel (quirk_probe_r3: a later step that names the thighs first)',
  ),
  // synthesized (a STATED exception, Q-REP5); wording follows 0090|1|1 "rub each side evenly with salt mixture."
  (
    'N-R1-ANT last, not first',
    'cure',
    [
      '1 garlic clove, peeled',
      '4 slices country bread',
      '4 pounds bone-in turkey thighs',
    ],
    [
      'Arrange thighs in dish, toast the bread, then rub each side with garlic.',
      'Rinse thighs well.',
    ],
    <int>[],
    'R1 (ANT): heads before the part "thighs", "bread" — a line among them (the FIRST is the food): refused — kills own every -> first (ANT-ALL; was LAST -> first)',
  ),
  // synthesized (a STATED exception, Q-REP5); wording follows 0090|1|1 "rub each side evenly with salt mixture."
  (
    'N-R1-ANT last, not any',
    'cure',
    [
      '1 garlic clove, peeled',
      '4 slices country bread',
      '4 pounds bone-in turkey thighs',
    ],
    [
      'Toast the bread, set thighs aside, and toast the bread again, then rub each side with garlic.',
      'Rinse thighs well.',
    ],
    <int>[],
    'R1 (ANT): heads "bread", "thighs", "bread" — the food among lines: refused — kills own every -> any (ANT-ALL; the first-head mutant does not reach it)',
  ),
  // synthesized (a STATED exception, Q-REP5); wording follows 0090|1|1 "rub each side evenly with salt mixture."
  (
    'N-R1-ANT directly before, not any earlier',
    'cure',
    [
      '1 garlic clove, peeled',
      '4 slices country bread',
      '4 pounds bone-in turkey thighs',
    ],
    [
      'Arrange thighs in dish. Toast until golden. Rub each side with garlic.',
      'Rinse thighs well.',
    ],
    <int>[],
    'R1 (ANT): the sentence directly before names no head; an earlier one names the food: refused — kills directly-before -> any earlier sentence',
  ),
  // synthesized (a STATED exception, Q-REP5); wording follows 0090|1|1 "rub each side evenly with salt mixture."
  (
    'N-R1-ANT same step, not an earlier step',
    'cure',
    [
      '1 garlic clove, peeled',
      '4 slices country bread',
      '4 pounds bone-in turkey thighs',
    ],
    [
      'Arrange thighs in dish.',
      'Rub each side with garlic and return thighs to dish.',
      'Rinse thighs well.',
    ],
    <int>[],
    "R1 (ANT): the part opens its step: no sentence directly before in the SAME step — kills same step -> earlier step (F6's shape)",
  ),
  // synthesized (a STATED exception, Q-REP5); wording follows 0090|1|1 "rub each side evenly with salt mixture."
  (
    'N-R1-ANT the FOOD test',
    'cure',
    [
      '1 garlic clove, peeled',
      '4 slices country bread',
      '4 pounds bone-in turkey thighs',
    ],
    [
      'Arrange thighs in dish. Toast the bread. Rub each side with garlic.',
      'Rinse thighs well.',
    ],
    <int>[],
    'R1 (ANT): the antecedent "bread" is a line and no food (F2): kills the FOOD test dropped',
  ),
  // synthesized (a STATED exception, Q-REP5); wording follows 0090|1|1 "rub each side evenly with salt mixture."
  (
    'N-R1-ANT a line head between the food and the part',
    'cure',
    [
      '1 garlic clove, peeled',
      '4 slices country bread',
      '4 pounds bone-in turkey thighs',
    ],
    [
      'Arrange thighs beside the bread and rub each side with garlic.',
      'Rinse thighs well.',
    ],
    <int>[],
    'R1 (ANT): the food, then a line head that is no food, then the part: refused',
  ),
  // synthesized (a STATED exception, Q-REP5); wording follows 0090|1|1 "rub each side evenly with salt mixture."
  (
    'N-R1-ANT no head at all',
    'cure',
    [
      '1 garlic clove, peeled',
      '4 slices country bread',
      '4 pounds bone-in turkey thighs',
    ],
    [
      'Arrange thighs in dish.',
      'Toast until golden. Rub each side with garlic, then add thighs.',
      'Rinse thighs well.',
    ],
    <int>[],
    'R1 (ANT): no head before the part and none in the sentence directly before: refused — kills none -> admitted',
  ),
  // synthesized (a STATED exception, Q-REP5); wording follows the corpus sentence the gate names (0090|1|1)
  (
    'N-R1-ANT directly before names the food',
    'cure',
    [
      '1 garlic clove, peeled',
      '4 slices country bread',
      '4 pounds bone-in turkey thighs',
    ],
    [
      'Arrange thighs in dish. Toast the bread. Turn thighs. Rub each side with garlic.',
      'Rinse thighs well.',
    ],
    [0],
    "R1 (ANT): the sentence directly before names the food: the bare part qualifies (0090|1|1's shape) — kills the directly-before reach dropped (a bare part read in its own sentence only)",
  ),
  // synthesized (a STATED exception, Q-REP5); wording follows 0090|1|1 "rub each side evenly with salt mixture."
  (
    'N-R1-ANT before the part word, not the rub word',
    'cure',
    [
      '3 large onions, chopped coarse (4¾ cups)',
      '2½ tablespoons table salt for curing',
      '4½ teaspoons sugar',
      '4 pounds bone-in turkey thighs',
    ],
    [
      'Process onions, salt, and sugar in food processor. Arrange turkey thighs in single layer in dish. Turn thighs and rub onion mixture on both sides.',
      'Remove thighs from onion mixture and rinse well.',
    ],
    <int>[],
    'R1 (ANT): a line head ("onion") between the rub word and the part, the food before the rub word: refused — kills before-part -> before-rub',
  ),
  // synthesized (a STATED exception, Q-REP5); wording follows 0090|1|1 "rub each side evenly with salt mixture."
  (
    'N-R1-ANT shrimp F1',
    'cure',
    [
      '1 garlic clove, peeled',
      '4 slices country bread',
      '1 pound extra-large shrimp',
    ],
    [
      'Dissolve salt in water and submerge shrimp. Toast the bread. Rub each side with garlic.',
      'Drain shrimp, rinse, and pat dry.',
    ],
    <int>[],
    "R1 (ANT): the orchestrator's F1 — the sides are the bread's",
  ),
  // synthesized (a STATED exception, Q-REP5); wording follows the corpus sentence the gate names (0611|0|1 "rub evenly on both sides with salt …")
  (
    'N-R1-ANT limit: a non-line object, the food last in the sentence before (fails OPEN)',
    'cure',
    ['1 garlic clove, peeled', '1 pound extra-large shrimp'],
    [
      'Submerge shrimp and toast the baguette. Rub each side with garlic.',
      'Drain shrimp, rinse, and pat dry.',
    ],
    [0],
    'R1 (ANT): heads only: "baguette" is no line, so the antecedent is "shrimp" — the garlic zeroed; nearest corpus 0611|0|1 "rub evenly on both sides with salt …" (its antecedent sentence "pat ribs dry …" names no head)',
  ),
  // synthesized (a STATED exception, Q-REP5); wording follows the corpus sentence the gate names (0630|1|2 "holding 1 drumstick by bone end, press lightly into rub on all sides.")
  (
    'N-R1-ANT limit: a non-line object in its own sentence (fails OPEN)',
    'cure',
    [
      '2 tablespoons olive oil',
      '1 garlic clove, peeled',
      '4 pounds bone-in turkey thighs',
    ],
    [
      'Arrange thighs in dish, slice the baguette, then rub each side with garlic.',
      'Rinse thighs well.',
    ],
    [1],
    'R1 (ANT): heads only: the antecedent before the part is "thighs" — the garlic zeroed (the repaired QB refused it); nearest corpus 0630|1|2 "holding 1 drumstick by bone end, press lightly into rub on all sides."',
  ),
  // synthesized (a STATED exception, Q-REP5); wording follows the corpus sentence the gate names (0144|1|2 "pat chicken dry with paper towels, then rub with remaining 1 tablespoon oil and season with salt and pepper.")
  (
    'N-R1-ANT limit: rub with after a non-line object (fails OPEN)',
    'cure',
    [
      '2 tablespoons olive oil',
      '1 garlic clove, peeled',
      '4 pounds bone-in turkey thighs',
    ],
    [
      'Pat thighs dry and toast baguette, then rub with garlic.',
      'Rinse thighs well.',
    ],
    [1],
    'R1 (ANT): heads only: the last head before the rub word is "thighs" — the garlic zeroed (QA admitted it too); nearest corpus 0144|1|2 "pat chicken dry with paper towels, then rub with remaining 1 tablespoon oil …"',
  ),
  // synthesized (a STATED exception, Q-REP5); wording follows the corpus sentence the gate names (0595|0|3 "rub steaks evenly on both sides with salt …")
  (
    'N-R1-ANT limit: a pronoun of a non-line object (fails OPEN)',
    'cure',
    [
      '2 tablespoons olive oil',
      '1 garlic clove, peeled',
      '4 pounds bone-in turkey thighs',
    ],
    [
      'Arrange thighs in dish. Toast baguette and rub it on both sides with garlic.',
      'Rinse thighs well.',
    ],
    [1],
    'R1 (ANT): the bare part in (c) reaches the sentence before ("thighs") — the garlic zeroed (the repaired QB refused it); nearest corpus 0595|0|3 "rub steaks evenly on both sides with salt …"',
  ),
  // synthesized (a STATED exception, Q-REP5); wording follows the corpus sentence the gate names (0595|0|3)
  (
    'N-R1-ANT a pronoun object, bare part after it',
    'cure',
    [
      '3 large onions, chopped coarse (4¾ cups)',
      '2½ tablespoons table salt for curing',
      '4½ teaspoons sugar',
      '4 pounds bone-in turkey thighs',
    ],
    [
      'Process onions, salt, and sugar in food processor. Arrange turkey thighs in single layer in dish. Rub them on both sides with onion mixture.',
      'Remove thighs from onion mixture and rinse well.',
    ],
    [0, 1, 2],
    'R1 (ANT): the bare part in (c) reaches "thighs" in the sentence before (the repaired QB refused it); nearest corpus 0595|0|3',
  ),
  // synthesized (a STATED exception, Q-REP5); wording follows the corpus sentence the gate names (0229|1|3 "sprinkle roast with remaining 1½ teaspoons salt and remaining ½ teaspoon pepper, then rub with 1 tablespoon oil.")
  (
    'N-R1-ANT limit: a line named last before rub with (fails CLOSED)',
    'cure',
    [
      '3 large onions, chopped coarse (4¾ cups)',
      '2½ tablespoons table salt for curing',
      '4½ teaspoons sugar',
      '4 pounds bone-in turkey thighs',
    ],
    [
      'Process onions, salt, and sugar in food processor. Arrange turkey thighs in single layer in dish. Season thighs with salt and rub with onion mixture.',
      'Remove thighs from onion mixture and rinse well.',
    ],
    <int>[],
    'R1 (ANT): a line ("salt") among the heads before the rub word (ANT-ALL; QA admitted it); nearest corpus 0229|1|3 "sprinkle roast with remaining 1½ teaspoons salt and remaining ½ teaspoon pepper, then rub with 1 tablespoon oil."',
  ),
  // synthesized (a STATED exception, Q-REP5); wording follows the corpus sentence the gate names (0090|1|1)
  (
    'N-R1-ANT limit: a line named last in the sentence before (fails CLOSED)',
    'cure',
    [
      '3 large onions, chopped coarse (4¾ cups)',
      '2½ tablespoons table salt for curing',
      '4½ teaspoons sugar',
      '4 pounds bone-in turkey thighs',
    ],
    [
      'Process onions, salt, and sugar in food processor. Arrange turkey thighs in single layer in dish. Arrange turkey thighs in dish and sprinkle with sugar. Rub each side with onion mixture.',
      'Remove thighs from onion mixture and rinse well.',
    ],
    <int>[],
    'R1 (ANT): a line ("sugar") among the heads of the sentence before (ANT-ALL; QB admitted it); nearest corpus 0090|1|1 (its sentence before ends "… each side of brisket.")',
  ),
  // synthesized (a STATED exception, Q-REP5); wording follows the corpus sentence the gate names (0090|1|1)
  (
    'N-R1-ANT limit: a pronoun in the sentence before (fails CLOSED)',
    'cure',
    [
      '3 large onions, chopped coarse (4¾ cups)',
      '2½ tablespoons table salt for curing',
      '4½ teaspoons sugar',
      '4 pounds bone-in turkey thighs',
    ],
    [
      'Process onions, salt, and sugar in food processor. Arrange turkey thighs in single layer in dish. Arrange turkey thighs in dish. Turn them over. Rub each side with onion mixture.',
      'Remove thighs from onion mixture and rinse well.',
    ],
    <int>[],
    'R1 (ANT): the sentence directly before names no head ("them"): refused (QB admitted it); nearest corpus 0090|1|1',
  ),
  // synthesized (a STATED exception, Q-REP5); wording follows 0090|1|1 "rub each side evenly with salt mixture."
  (
    'N-R1-ANT all, not last (own sentence)',
    'cure',
    [
      '1 garlic clove, peeled',
      '4 slices country bread',
      '4 pounds bone-in turkey thighs',
    ],
    [
      'Arrange thighs in dish. Toast the bread next to the thighs, then rub each side with garlic.',
      'Rinse thighs well.',
    ],
    <int>[],
    'R1 (ANT-ALL): ALL gate, own-sentence site: heads before the part "bread", "thighs" — a line among them: refused (LAST read "thighs" and zeroed the garlic and the bread: critic X02) — kills own every -> last / any',
  ),
  // synthesized (a STATED exception, Q-REP5); wording follows 0090|1|1 "rub each side evenly with salt mixture."
  (
    'N-R1-ANT-with all, not last',
    'cure',
    [
      '1 garlic clove, peeled',
      '4 slices country bread',
      '4 pounds bone-in turkey thighs',
    ],
    [
      'Arrange thighs in dish. Toast the bread alongside the thighs and rub with garlic.',
      'Rinse thighs well.',
    ],
    <int>[],
    'R1 (ANT-ALL): ALL gate in (ANT-with): heads before the rub word "bread", "thighs": refused (critic X03) — kills own every -> last / any',
  ),
  // synthesized (a STATED exception, Q-REP5); wording follows 0090|1|1 "rub each side evenly with salt mixture."
  (
    'N-R1-ANT prev: all, not last',
    'cure',
    [
      '1 garlic clove, peeled',
      '4 slices country bread',
      '4 pounds bone-in turkey thighs',
    ],
    [
      'Arrange thighs in dish. Arrange bread around thighs. Rub each side with garlic.',
      'Rinse thighs well.',
    ],
    <int>[],
    'R1 (ANT-ALL): ALL gate, sentence-before site: its heads "bread", "thighs" — refused (critic X15) — kills prev every -> last / any and prev heads = FOOD only',
  ),
  // synthesized (a STATED exception, Q-REP5); wording follows 0090|1|1 "rub each side evenly with salt mixture."
  (
    'N-R1-ANT prev: all, not first',
    'cure',
    [
      '1 garlic clove, peeled',
      '4 slices country bread',
      '4 pounds bone-in turkey thighs',
    ],
    [
      'Arrange thighs and bread on rimmed baking sheet. Rub each side with garlic.',
      'Rinse thighs well.',
    ],
    <int>[],
    'R1 (ANT-ALL): ALL gate, sentence-before site: its heads "thighs", "bread" — refused (critic X05) — kills prev every -> first / any and prev heads = FOOD only',
  ),
  // synthesized (a STATED exception, Q-REP5); wording follows the corpus sentence the gate names (0090|1|0-1 "Using metal skewer, poke about 30 holes on each side of brisket. Rub each side evenly with salt mixture.")
  (
    'N-R1-ANT limit: a line named before the food in the sentence before (fails CLOSED)',
    'cure',
    [
      '3 large onions, chopped coarse (4¾ cups)',
      '2½ tablespoons table salt for curing',
      '4½ teaspoons sugar',
      '4 pounds bone-in turkey thighs',
      '8 wooden skewers',
    ],
    [
      'Process onions, salt, and sugar in food processor. Using skewer, poke holes on each side of thighs. Rub each side evenly with onion mixture.',
      'Remove thighs from onion mixture and rinse well.',
    ],
    <int>[],
    'R1 (ANT-ALL): ALL\'s cost (critic X38): "skewer" names a line before "thighs" in the sentence before — a TRUE application refused; nearest corpus 0090|1|0-1 "Using metal skewer, poke about 30 holes on each side of brisket. Rub each side evenly with salt mixture." (0090 holds no skewer line)',
  ),
  // synthesized (a STATED exception, Q-REP5); wording follows 0090|1|1 "rub each side evenly with salt mixture."
  (
    'N-R1-ANT limit: the food word as a modifier before the part (fails OPEN)',
    'cure',
    [
      '1 garlic clove, peeled',
      '4 slices country bread',
      '4 pounds bone-in turkey thighs',
    ],
    [
      'Arrange thighs in dish. Toast the bread. Line the thigh tray with foil and rub each side with garlic.',
      'Rinse thighs well.',
    ],
    [0],
    'R1 (ANT-ALL): the ruled MODIFIER limit through (ANT) (critic X33): "thigh" of "the thigh tray" is the only head before the part — the garlic zeroed; no corpus sentence of the shape',
  ),
  // synthesized (a STATED exception, Q-REP5); wording follows 0090|1|1 "rub each side evenly with salt mixture."
  (
    'N-R1-ANT all food heads, no line head in the sentence',
    'cure',
    [
      '3 large onions, chopped coarse (4¾ cups)',
      '2½ tablespoons table salt for curing',
      '4½ teaspoons sugar',
      '4 pounds bone-in turkey thighs',
    ],
    [
      'Process onions, salt, and sugar in food processor. Arrange turkey thighs in single layer in dish. Pat thighs dry, then rub each side with the mixture.',
      'Remove thighs from onion mixture and rinse well.',
    ],
    [0, 1, 2],
    'R1 (ANT-ALL): ALL with no LINE head anywhere in its sentence (only "thighs"; "the mixture" names no head): admitted — kills the no-line sentinel (the first line head\'s start read as 0); the repaired QB refused it (not sentence-initial), the base admits it',
  ),
  // synthesized (a STATED exception, Q-REP5); wording follows the corpus sentence the gate names (0630|1|2 "… press lightly into rub on all sides.")
  (
    'N-R1-ANT limit: a rub line named by the rub verb (fails CLOSED)',
    'cure',
    ['3 tablespoons spice rub', '4 pounds bone-in turkey thighs'],
    [
      'Poke holes all over thighs. Rub each side evenly with spice rub.',
      'Rinse thighs well.',
    ],
    <int>[],
    'R1 (ANT-ALL): the rub VERB names the line head "rub" before the part: refused (critic X13; M2); nearest corpus 0630|1|2 "… press lightly into rub on all sides." (9 corpus scopes hold a rub line; none a rinse)',
  ),
  // synthesized (a STATED exception, Q-REP5); wording follows the corpus sentence the gate names (0630|1|2)
  (
    'N-R1-ANT-with before the rub word, not at it',
    'cure',
    [
      '2 tablespoons spice rub',
      '4 slices country bread',
      '4 pounds bone-in turkey thighs',
    ],
    [
      'Arrange thighs in dish. Toast the bread. Rub with spice rub.',
      'Rinse thighs well.',
    ],
    <int>[],
    'R1 (repair 3): (b) reads the heads BEFORE the rub word: "Rub" itself names the line head "rub" AT the word, none sits before it — refused (the (b) twin of F2: the spice rub must not be zeroed for a rub of the bread); kills `< at` -> `<= at`; nearest corpus 0630|1|2 (a scope with a rub line)',
  ),
  // synthesized (a STATED exception, Q-REP5); wording follows the corpus sentence the gate names (0144|1|2 "pat chicken dry with paper towels, then rub with …)
  (
    'N-R1-ANT-with a rub line at the rub word, food before',
    'cure',
    ['2 tablespoons spice rub', '4 pounds bone-in turkey thighs'],
    ['Pat thighs dry and rub with spice rub.', 'Rinse thighs well.'],
    [0],
    'R1 (repair 3): (b): the head before the rub word is "thighs" (food); the rub word naming the "rub" line AT the word is not before it — admitted; kills the ALL test `>= at` -> `> at`; nearest corpus 0144|1|2 "pat chicken dry with paper towels, then rub with …"',
  ),
  // synthesized (a STATED exception, Q-REP5); wording follows the corpus sentence the gate names (1077|0|3)
  (
    'N-R1-word digits (O1 reach)',
    'cure',
    [
      '3 large onions, chopped coarse (4¾ cups)',
      '4 pounds bone-in turkey thighs',
    ],
    [
      'Arrange thighs in dish. Spread onion mixture over 2 large thighs.',
      'Rinse thighs well.',
    ],
    <int>[],
    'R1 (repair 3): WORDS: a digit run is a word, so "2", "large" are O1\'s two words and "thighs" (third) is not read — refused (fails CLOSED); kills digits dropped from the word class; nearest corpus 1077|0|3',
  ),
  // synthesized (a STATED exception, Q-REP5); wording follows the corpus sentence the gate names (1077|0|3)
  (
    'N-R1-word hyphen (O1 reach)',
    'cure',
    [
      '3 large onions, chopped coarse (4¾ cups)',
      '4 pounds bone-in turkey thighs',
    ],
    [
      'Arrange thighs in dish. Spread onion mixture over pan-seared thighs.',
      'Rinse thighs well.',
    ],
    [0],
    'R1 (repair 3): WORDS: "pan-seared" is ONE word, so "thighs" is O1\'s second word — admitted; kills the hyphen dropped from the word class (and the shipped `\\w+` word reader read for O1); nearest corpus 1077|0|3',
  ),
  // synthesized (a STATED exception, Q-REP5); wording follows the corpus sentence the gate names (1077|0|3)
  (
    'N-R1-word apostrophe (O1 reach)',
    'cure',
    [
      '3 large onions, chopped coarse (4¾ cups)',
      '4 pounds bone-in turkey thighs',
    ],
    [
      "Arrange thighs in dish. Spread onion mixture over the cook's thighs.",
      'Rinse thighs well.',
    ],
    [0],
    'R1 (repair 3): WORDS: "cook\'s" is ONE word behind "the", so "thighs" is O1\'s second word — admitted; kills the apostrophe dropped from the word class (and `\\w+`); nearest corpus 1077|0|3',
  ),
  // synthesized (a STATED exception, Q-REP5); wording follows the corpus sentence the gate names (0203|1|0 "combine the rub ingredients in a small bowl.")
  (
    'N-R1-rub noun before with (limit, fails OPEN)',
    'cure',
    [
      '3 large onions, chopped coarse (4¾ cups)',
      '4½ teaspoons sugar',
      '4 pounds bone-in turkey thighs',
    ],
    ['Pat thighs dry and mix the rub with sugar.', 'Rinse thighs well.'],
    [1],
    'R1 (repair 3): (b) reads no object, so the rub NOUN right before "with" with only the food before it is read as "rub with" — the sugar zeroed though nothing is applied; v122 zeroes it too (subset holds); no corpus sentence: the corpus\'s step "rub(s|bed|bing)? with" are verbs; nearest 0203|1|0 "combine the rub ingredients in a small bowl."',
  ),
  // synthesized (a STATED exception, Q-REP5); wording follows the corpus sentence the gate names (1077|0|3)
  (
    'N-R1-every line the sentence names (limit, fails OPEN)',
    'cure',
    [
      '3 large onions, chopped coarse (4¾ cups)',
      '1 baguette',
      '4 pounds bone-in turkey thighs',
    ],
    [
      'Arrange thighs in dish. Toast the baguette, then rub onion mixture over thighs.',
      'Rinse thighs well.',
    ],
    [0, 1],
    "R1 (repair 3): a qualifying sentence zeroes EVERY line it names (v122 C1, unchanged), another clause's too: the baguette zeroed with the cure; v122 zeroes it too (subset holds); nearest corpus 1077|0|3",
  ),
  // synthesized (a STATED exception, Q-REP5); wording follows 1148-gravlax "Scrape off dill." / 0259 "scrape miso mixture from fillets"
  (
    'N-R2-noun saucepan',
    'scrape',
    ['1 cup chopped fresh dill', '1 (1-pound) skin-on salmon fillet'],
    ['Cover salmon with dill.', 'Scrape dill off saucepan.'],
    <int>[],
    'R2: noun saucepan',
  ),
  // synthesized (a STATED exception, Q-REP5); wording follows 1148-gravlax "Scrape off dill." / 0259 "scrape miso mixture from fillets"
  (
    'N-R2-object saucepan',
    'scrape',
    ['1 cup chopped fresh dill', '1 (1-pound) skin-on salmon fillet'],
    [
      'Cover salmon with dill, pressing firmly to adhere.',
      'Scrape the dill and saucepan off the salmon.',
    ],
    <int>[],
    'R2 object: saucepan',
  ),
  // synthesized (a STATED exception, Q-REP5); wording follows 1148-gravlax "Scrape off dill." / 0259 "scrape miso mixture from fillets"
  (
    'N-R2-noun counter',
    'scrape',
    ['1 cup chopped fresh dill', '1 (1-pound) skin-on salmon fillet'],
    ['Cover salmon with dill.', 'Scrape dill off counter.'],
    <int>[],
    'R2: noun counter',
  ),
  // synthesized (a STATED exception, Q-REP5); wording follows 1148-gravlax "Scrape off dill." / 0259 "scrape miso mixture from fillets"
  (
    'N-R2-object counter',
    'scrape',
    ['1 cup chopped fresh dill', '1 (1-pound) skin-on salmon fillet'],
    [
      'Cover salmon with dill, pressing firmly to adhere.',
      'Scrape the dill and counter off the salmon.',
    ],
    <int>[],
    'R2 object: counter',
  ),
  // synthesized (a STATED exception, Q-REP5); wording follows 1148-gravlax "Scrape off dill." / 0259 "scrape miso mixture from fillets"
  (
    'N-R2-noun rim',
    'scrape',
    ['1 cup chopped fresh dill', '1 (1-pound) skin-on salmon fillet'],
    ['Cover salmon with dill.', 'Scrape dill off rim.'],
    <int>[],
    'R2: noun rim',
  ),
  // synthesized (a STATED exception, Q-REP5); wording follows 1148-gravlax "Scrape off dill." / 0259 "scrape miso mixture from fillets"
  (
    'N-R2-object rim',
    'scrape',
    ['1 cup chopped fresh dill', '1 (1-pound) skin-on salmon fillet'],
    [
      'Cover salmon with dill, pressing firmly to adhere.',
      'Scrape the dill and rim off the salmon.',
    ],
    <int>[],
    'R2 object: rim',
  ),
  // synthesized (a STATED exception, Q-REP5); wording follows 1148-gravlax "Scrape off dill." / 0259 "scrape miso mixture from fillets"
  (
    'N-R2-noun strainer',
    'scrape',
    ['1 cup chopped fresh dill', '1 (1-pound) skin-on salmon fillet'],
    ['Cover salmon with dill.', 'Scrape dill off strainer.'],
    <int>[],
    'R2: noun strainer',
  ),
  // synthesized (a STATED exception, Q-REP5); wording follows 1148-gravlax "Scrape off dill." / 0259 "scrape miso mixture from fillets"
  (
    'N-R2-object strainer',
    'scrape',
    ['1 cup chopped fresh dill', '1 (1-pound) skin-on salmon fillet'],
    [
      'Cover salmon with dill, pressing firmly to adhere.',
      'Scrape the dill and strainer off the salmon.',
    ],
    <int>[],
    'R2 object: strainer',
  ),
  // synthesized (a STATED exception, Q-REP5); wording follows 1148-gravlax "Scrape off dill." / 0259 "scrape miso mixture from fillets"
  (
    'N-R2-noun side',
    'scrape',
    ['1 cup chopped fresh dill', '1 (1-pound) skin-on salmon fillet'],
    ['Cover salmon with dill.', 'Scrape dill off side.'],
    <int>[],
    'R2: noun side',
  ),
  // synthesized (a STATED exception, Q-REP5); wording follows 1148-gravlax "Scrape off dill." / 0259 "scrape miso mixture from fillets"
  (
    'N-R2-object side',
    'scrape',
    ['1 cup chopped fresh dill', '1 (1-pound) skin-on salmon fillet'],
    [
      'Cover salmon with dill, pressing firmly to adhere.',
      'Scrape the dill and side off the salmon.',
    ],
    <int>[],
    'R2 object: side',
  ),
  // synthesized (a STATED exception, Q-REP5); wording follows 1148-gravlax "Scrape off dill." / 0259 "scrape miso mixture from fillets"
  (
    'N-R2-word bound (pot)',
    'scrape',
    ['1 cup chopped fresh dill', '1 (1-pound) skin-on salmon fillet'],
    ['Cover salmon with dill.', 'Scrape dill off potatoes.'],
    [0],
    'R2: word bound (pot)',
  ),
  // synthesized (a STATED exception, Q-REP5); wording follows 1148-gravlax "Scrape off dill." / 0259 "scrape miso mixture from fillets"
  (
    'N-R2-word bound (pan)',
    'scrape',
    ['1 cup chopped fresh dill', '1 (1-pound) skin-on salmon fillet'],
    ['Cover salmon with dill.', 'Scrape dill off the pancetta.'],
    [0],
    'R2: word bound (pan)',
  ),
  // synthesized (a STATED exception, Q-REP5); wording follows 1148-gravlax "Scrape off dill." / 0259 "scrape miso mixture from fillets"
  (
    'N-R2-hyphen is no end',
    'scrape',
    ['1 cup chopped fresh dill', '1 (1-pound) skin-on salmon fillet'],
    ['Cover salmon with dill.', 'Scrape dill off the pan-seared steaks.'],
    [0],
    'R2: hyphen is no end',
  ),
  // synthesized (a STATED exception, Q-REP5); wording follows 1148-gravlax "Scrape off dill." / 0259 "scrape miso mixture from fillets"
  (
    'N-R2-det the',
    'scrape',
    ['1 cup chopped fresh dill', '1 (1-pound) skin-on salmon fillet'],
    ['Cover salmon with dill.', 'Scrape dill off the large rimmed bowl.'],
    <int>[],
    'R2: det the',
  ),
  // synthesized (a STATED exception, Q-REP5); wording follows 1148-gravlax "Scrape off dill." / 0259 "scrape miso mixture from fillets"
  (
    'N-R2-det both',
    'scrape',
    ['1 cup chopped fresh dill', '1 (1-pound) skin-on salmon fillet'],
    ['Cover salmon with dill.', 'Scrape dill off both large rimmed bowls.'],
    <int>[],
    'R2: det both',
  ),
  // synthesized (a STATED exception, Q-REP5); wording follows 1148-gravlax "Scrape off dill." / 0259 "scrape miso mixture from fillets"
  (
    'N-R2-one adjective (0942)',
    'scrape',
    ['1 cup chopped fresh dill', '1 (1-pound) skin-on salmon fillet'],
    ['Cover salmon with dill.', 'Scrape dill off the small bowl.'],
    <int>[],
    'R2: one adjective (0942)',
  ),
  // synthesized (a STATED exception, Q-REP5); wording follows 1148-gravlax "Scrape off dill." / 0259 "scrape miso mixture from fillets"
  (
    'N-R2-three adjectives (limit)',
    'scrape',
    ['1 cup chopped fresh dill', '1 (1-pound) skin-on salmon fillet'],
    [
      'Cover salmon with dill.',
      'Scrape dill off the large rimmed baking sheet.',
    ],
    [0],
    'R2: three adjectives (limit)',
  ),
  // synthesized (a STATED exception, Q-REP5); wording follows 1148-gravlax "Scrape off dill." / 0259 "scrape miso mixture from fillets"
  (
    'N-R2-into',
    'scrape',
    ['1 cup chopped fresh dill', '1 (1-pound) skin-on salmon fillet'],
    ['Cover salmon with dill.', 'Scrape dill off fillets into bowl.'],
    [0],
    'R2: into',
  ),
  // synthesized (a STATED exception, Q-REP5); wording follows 1148-gravlax "Scrape off dill." / 0259 "scrape miso mixture from fillets"
  (
    'N-R2-onto',
    'scrape',
    ['1 cup chopped fresh dill', '1 (1-pound) skin-on salmon fillet'],
    ['Cover salmon with dill.', 'Scrape dill off fillets onto sheet.'],
    [0],
    'R2: onto',
  ),
  // synthesized (a STATED exception, Q-REP5); wording follows 1148-gravlax "Scrape off dill." / 0259 "scrape miso mixture from fillets"
  (
    'N-R2-part of: side',
    'scrape',
    ['1 cup chopped fresh dill', '1 (1-pound) skin-on salmon fillet'],
    ['Cover salmon with dill.', 'Scrape dill off the side of salmon.'],
    [0],
    'R2: part of: side',
  ),
  // synthesized (a STATED exception, Q-REP5); wording follows 1148-gravlax "Scrape off dill." / 0259 "scrape miso mixture from fillets"
  (
    'N-R2-part of: bottom',
    'scrape',
    ['1 cup chopped fresh dill', '1 (1-pound) skin-on salmon fillet'],
    ['Cover salmon with dill.', 'Scrape dill off the bottom of the salmon.'],
    [0],
    'R2: part of: bottom',
  ),
  // synthesized (a STATED exception, Q-REP5); wording follows 1148-gravlax "Scrape off dill." / 0259 "scrape miso mixture from fillets"
  (
    'N-R2-part of a vessel',
    'scrape',
    ['1 cup chopped fresh dill', '1 (1-pound) skin-on salmon fillet'],
    ['Cover salmon with dill.', 'Scrape dill off the sides of the bowl.'],
    <int>[],
    'R2: part of a vessel',
  ),
  // synthesized (a STATED exception, Q-REP5); wording follows 1148-gravlax "Scrape off dill." / 0259 "scrape miso mixture from fillets"
  (
    'N-R2-part of an unlisted vessel (S28)',
    'scrape',
    ['1 cup chopped fresh dill', '1 (1-pound) skin-on salmon fillet'],
    [
      'Cover salmon with dill.',
      'Scrape dill off the bottom of the dutch oven.',
    ],
    <int>[],
    'R2: part of an unlisted vessel (S28)',
  ),
  // synthesized (a STATED exception, Q-REP5); wording follows 1148-gravlax "Scrape off dill." / 0259 "scrape miso mixture from fillets"
  (
    'N-R2-part of an unlisted vessel (S36)',
    'scrape',
    ['1 cup chopped fresh dill', '1 (1-pound) skin-on salmon fillet'],
    [
      'Cover salmon with dill.',
      'Scrape dill off the sides of the slow cooker.',
    ],
    <int>[],
    'R2: part of an unlisted vessel (S36)',
  ),
  // synthesized (a STATED exception, Q-REP5); wording follows 1148-gravlax "Scrape off dill." / 0259 "scrape miso mixture from fillets"
  (
    'N-R2-part of plastic wrap (S35)',
    'scrape',
    ['1 cup chopped fresh dill', '1 (1-pound) skin-on salmon fillet'],
    ['Cover salmon with dill.', 'Scrape dill off the sheet of plastic wrap.'],
    <int>[],
    'R2: part of plastic wrap (S35)',
  ),
  // synthesized (a STATED exception, Q-REP5); wording follows 1148-gravlax "Scrape off dill." / 0259 "scrape miso mixture from fillets"
  (
    'N-R2-reach names a line head (S10)',
    'scrape',
    ['1 cup chopped fresh dill', '1 (1-pound) skin-on salmon fillet'],
    ['Cover salmon with dill.', 'Scrape dill off the salmon side.'],
    [0],
    'R2: reach names a line head (S10)',
  ),
  // synthesized (a STATED exception, Q-REP5); wording follows 1148-gravlax "Scrape off dill." / 0259 "scrape miso mixture from fillets"
  (
    'N-R2-refused and (S01)',
    'scrape',
    ['1 cup chopped fresh dill', '1 (1-pound) skin-on salmon fillet'],
    [
      'Cover salmon with dill.',
      'Scrape dill off the fillets and grill until charred.',
    ],
    [0],
    'R2: refused and (S01)',
  ),
  // synthesized (a STATED exception, Q-REP5); wording follows 1148-gravlax "Scrape off dill." / 0259 "scrape miso mixture from fillets"
  (
    'N-R2-refused with (S03)',
    'scrape',
    ['1 cup chopped fresh dill', '1 (1-pound) skin-on salmon fillet'],
    ['Cover salmon with dill.', 'Scrape dill off the fillets with towels.'],
    [0],
    'R2: refused with (S03)',
  ),
  // synthesized (a STATED exception, Q-REP5); wording follows 1148-gravlax "Scrape off dill." / 0259 "scrape miso mixture from fillets"
  (
    'N-R2-refused to (S06)',
    'scrape',
    ['1 cup chopped fresh dill', '1 (1-pound) skin-on salmon fillet'],
    ['Cover salmon with dill.', 'Scrape dill off fillets to board.'],
    [0],
    'R2: refused to (S06)',
  ),
  // synthesized (a STATED exception, Q-REP5); wording follows 1148-gravlax "Scrape off dill." / 0259 "scrape miso mixture from fillets"
  (
    'N-R2-refused in (S14)',
    'scrape',
    ['1 cup chopped fresh dill', '1 (1-pound) skin-on salmon fillet'],
    ['Cover salmon with dill.', 'Scrape dill off fillets in bowl.'],
    [0],
    'R2: refused in (S14)',
  ),
  // synthesized (a STATED exception, Q-REP5); wording follows 1148-gravlax "Scrape off dill." / 0259 "scrape miso mixture from fillets"
  (
    'N-R2-refused on (S23)',
    'scrape',
    ['1 cup chopped fresh dill', '1 (1-pound) skin-on salmon fillet'],
    ['Cover salmon with dill.', 'Scrape dill off the fillets on rack.'],
    [0],
    'R2: refused on (S23)',
  ),
  // synthesized (a STATED exception, Q-REP5); wording follows 1148-gravlax "Scrape off dill." / 0259 "scrape miso mixture from fillets"
  (
    'N-R2-refused then',
    'scrape',
    ['1 cup chopped fresh dill', '1 (1-pound) skin-on salmon fillet'],
    ['Cover salmon with dill.', 'Scrape dill off fillets then grill.'],
    [0],
    'R2: refused then',
  ),
  // synthesized (a STATED exception, Q-REP5); wording follows 1148-gravlax "Scrape off dill." / 0259 "scrape miso mixture from fillets"
  (
    'N-R2-a food named by a vessel word (limit)',
    'scrape',
    ['1 cup chopped fresh dill', '1 (1-pound) skin-on salmon fillet'],
    ['Cover salmon with dill.', 'Scrape dill off the pot roast.'],
    <int>[],
    'R2: a food named by a vessel word (limit)',
  ),
  // synthesized (a STATED exception, Q-REP5); wording follows 1148-gravlax "Scrape off dill." / 0259 "scrape miso mixture from fillets"
  (
    'N-R2-part of: rim',
    'scrape',
    ['1 cup chopped fresh dill', '1 (1-pound) loaf country bread'],
    ['Cover bread with dill.', 'Scrape dill off the rim of the bread.'],
    [0],
    'R2: part of: rim (the food after "of" is a line head)',
  ),
  // synthesized (a STATED exception, Q-REP5); wording follows 1148-gravlax "Scrape off dill." / 0259 "scrape miso mixture from fillets"
  (
    'N-R2-part of: rack',
    'scrape',
    ['1 cup chopped fresh dill', '2 racks baby back ribs'],
    ['Cover ribs with dill.', 'Scrape dill off the rack of ribs.'],
    [0],
    'R2: part of: rack (the food after "of" is a line head)',
  ),
  // synthesized (a STATED exception, Q-REP5); wording follows 1148-gravlax "Scrape off dill." / 0259 "scrape miso mixture from fillets"
  (
    'N-R2-part of: sheet',
    'scrape',
    ['1 cup chopped fresh dill', '1 (9½ by 9-inch) sheet puff pastry, thawed'],
    ['Cover pastry with dill.', 'Scrape dill off the sheet of pastry.'],
    [0],
    'R2: part of: sheet (the food after "of" is a line head)',
  ),
  // synthesized (a STATED exception, Q-REP5); wording follows 1148-gravlax "Scrape off dill." / 0259 "scrape miso mixture from fillets"
  (
    'N-R2-part of, twice (0614)',
    'scrape',
    ['1 cup chopped fresh dill', '2 racks baby back ribs'],
    [
      'Cover ribs with dill.',
      'Scrape dill off each side of each rack of ribs.',
    ],
    [0],
    'R2: part of, twice (0614) (the food after "of" is a line head)',
  ),
  // synthesized (a STATED exception, Q-REP5); wording follows 1148-gravlax "Scrape off dill." / 0259 "scrape miso mixture from fillets"
  (
    'N-R2-part of the part (det the)',
    'scrape',
    ['1 cup chopped fresh dill', '2 racks baby back ribs'],
    ['Cover ribs with dill.', 'Scrape dill off the side of the rack of ribs.'],
    [0],
    'R2: part of the part (det the) (the food after "of" is a line head)',
  ),
  // synthesized (a STATED exception, Q-REP5); wording follows 1148-gravlax "Scrape off dill." / 0259 "scrape miso mixture from fillets"
  (
    'N-R2-part of, food second word',
    'scrape',
    ['1 cup chopped fresh dill', '1 (1-pound) skin-on salmon fillet'],
    ['Cover salmon with dill.', 'Scrape dill off the side of smoked salmon.'],
    [0],
    'R2: part of, food second word (the food after "of" is a line head)',
  ),
  // synthesized (a STATED exception, Q-REP5); wording follows 1148-gravlax "Scrape off dill." / 0259 "scrape miso mixture from fillets"
  (
    'N-R2-part of, food third word (limit)',
    'scrape',
    ['1 cup chopped fresh dill', '1 (1-pound) skin-on salmon fillet'],
    [
      'Cover salmon with dill.',
      'Scrape dill off the side of the big smoked salmon.',
    ],
    <int>[],
    'R2 (repair M3): after "of" the food third or later is not read — a vessel, no note',
  ),
  // synthesized (a STATED exception, Q-REP5); wording follows 1148-gravlax "Scrape off dill." / 0259 "scrape miso mixture from fillets"
  (
    'N-R2-object start bound',
    'scrape',
    ['1 cup chopped fresh dill', '1 (1-pound) skin-on salmon fillet'],
    [
      'Cover salmon with dill, pressing firmly to adhere.',
      'Scrape the dill and trim off the salmon.',
    ],
    [0],
    'R2 object: a list word ending another word ("trim") is no vessel',
  ),
  // synthesized (a STATED exception, Q-REP5); wording follows 1148-gravlax "Scrape off dill." / 0259 "scrape miso mixture from fillets"
  (
    'N-R2-object word bound',
    'scrape',
    ['1 cup chopped fresh dill', '1 (1-pound) skin-on salmon fillet'],
    [
      'Cover salmon with dill, pressing firmly to adhere.',
      'Scrape the dill and potatoes off the salmon.',
    ],
    [0],
    'R2 object: word bound',
  ),
];

/// The owner gate's cases (id, reader, lines, steps, want, gate) — each
/// `want` derived from R1 / R2's text, each killed mutant named in
/// docs/API.md's v126 block (the owner-gate bullet).
const _ownerCases = <(String, String, List<String>, List<String>, List<int>, String)>[
  // synthesized (a STATED exception, Q-REP5); wording follows grill-roasted-beef-short-ribs 0591|1|1 "Sprinkle ribs with spice rub, pressing into all sides of ribs." (the kit's CURE39)
  (
    'OG-R1-rub clause ends AT the rub word (0591)',
    'cure',
    ['3 large onions, chopped coarse', '4 pounds bone-in turkey thighs'],
    [
      'Arrange thighs in dish. Sprinkle thighs with onion rub, pressing into all sides of thighs.',
      'Rinse thighs well.',
    ],
    <int>[],
    'R1 (R)(c): the "," right after the rub word ends its clause — "into all sides of thighs" is another clause',
  ),
  // synthesized (a STATED exception, Q-REP5); wording follows 1077|0|3 "Spread remaining onion mixture evenly over thighs."
  (
    'OG-R1-spread clause ends AT the spread word',
    'cure',
    ['3 large onions, chopped coarse', '4 pounds bone-in turkey thighs'],
    [
      'Arrange thighs in dish. Spread, then pat the onions on thighs.',
      'Rinse thighs well.',
    ],
    <int>[],
    'R1 (S): the "," right after the spread word ends its clause — the "on" is another clause',
  ),
  // synthesized (a STATED exception, Q-REP5); wording follows grill-roasted-beef-tenderloin-for-a-crowd 0594 "Pat tenderloin dry with paper towels and rub with salt."
  (
    'OG-R1-rub without is not rub with',
    'cure',
    ['3 large onions, chopped coarse', '4 pounds bone-in turkey thighs'],
    [
      'Arrange thighs in dish. Pat thighs dry and rub without the onions.',
      'Rinse thighs well.',
    ],
    <int>[],
    'R1 (R)(b): "with" is a whole word — "without" is no (b), and its object names no food',
  ),
  // synthesized (a STATED exception, Q-REP5); wording follows 0090|1|1 "Rub each side evenly with salt mixture."
  (
    'OG-R1-part is a whole word (sidewall)',
    'cure',
    ['3 large onions, chopped coarse', '4 pounds bone-in turkey thighs'],
    [
      'Arrange thighs in dish. Pat thighs dry and rub each sidewall with onions.',
      'Rinse thighs well.',
    ],
    <int>[],
    'R1 (O2): a part is the word side / sides — "each sidewall" is no bare part',
  ),
  // synthesized (a STATED exception, Q-REP5); wording follows slow-roasted-beef 0214 "Pat the roast dry with paper towels; rub with 2 teaspoons of the oil and sprinkle all sides evenly with the pepper."
  (
    'OG-R1-rub direct object ends at ;',
    'cure',
    ['3 large onions, chopped coarse', '4 pounds bone-in turkey thighs'],
    [
      'Arrange thighs in dish. Pat dry and rub; thighs should sit on the onions.',
      'Rinse thighs well.',
    ],
    <int>[],
    'R1 (R)(a): the ";" right after the rub word ends the object read — "thighs" is another clause',
  ),
  // synthesized (a STATED exception, Q-REP5); wording follows 1077|0|3 "Spread remaining onion mixture evenly over thighs." and 0594 "… and rub with salt."
  (
    'OG-R1-ANT-with a compound naming the food and a line',
    'cure',
    [
      '3 large onions, chopped coarse',
      '2½ tablespoons table salt for curing',
      '4 pounds bone-in turkey thighs',
    ],
    [
      'Pat the thigh-onion stack dry and rub with salt.',
      'Rinse thighs well.',
    ],
    <int>[],
    'R1 (ANT-with): "thigh-onion" names the food AND a line, so it is a LINE head before the rub word (the correction of the owner gate; the batch gave [0, 1])',
  ),
  // synthesized (a STATED exception, Q-REP5); wording follows 0090|1|0–1 "Using metal skewer, poke about 30 holes on each side of brisket. Rub each side evenly with salt mixture."
  (
    'OG-R1-ANT-part a compound naming the food and a line, the sentence before',
    'cure',
    [
      '3 large onions, chopped coarse',
      '2½ tablespoons table salt for curing',
      '4 pounds bone-in turkey thighs',
    ],
    [
      'Lay the thigh-onion stack in dish. Rub each side with salt.',
      'Rinse thighs well.',
    ],
    <int>[],
    'R1 (ANT-part): the sentence before names only "thigh-onion", a LINE head word — ALL fails (the correction of the owner gate; the batch gave [1])',
  ),
  // synthesized (a STATED exception, Q-REP5); wording follows 0090|1|1 "Rub each side evenly with salt mixture."
  (
    'OG-R1-ANT word digits (a digit glued to the food word)',
    'cure',
    ['3 large onions, chopped coarse', '4 pounds bone-in turkey thighs'],
    [
      'Pat thighs2 dry and rub each side with onions, then turn thighs.',
      'Rinse thighs well.',
    ],
    <int>[],
    'R1 (ANT) WORDS: a digit belongs to its word, so "thighs2" names no head — no head stands before the bare part, and the step has no sentence before: refused',
  ),
  // synthesized (a STATED exception, Q-REP5); wording follows 0090|1|1 "Rub each side evenly with salt mixture."
  (
    'OG-R1-ANT-part in a sentence that names no head',
    'cure',
    [
      '3 large onions, chopped coarse',
      '2½ tablespoons table salt for curing',
      '4 pounds bone-in turkey thighs',
    ],
    [
      'Process onions and salt in food processor.',
      'Arrange thighs in dish. Rub each side evenly with the mixture.',
      'Rinse thighs well.',
    ],
    [0, 1],
    'R1 (ANT-part): the sentence names NO head, so the antecedent is the sentence directly before — "thighs" alone, a FOOD head: admitted, and "the mixture" carries the making step\'s lines (the hand-edit verifier\'s case)',
  ),
  // synthesized (a STATED exception, Q-REP5); wording follows 1144 1.0 "Add tomato and cook, scraping browned bits from bottom of saucepan."
  (
    'OG-R2-part of a vessel of food',
    'scrape',
    ['1 cup chopped fresh dill', '1 (1-pound) skin-on salmon fillet'],
    [
      'Cover salmon with dill.',
      'Scrape dill off the sides of the bowl of salmon.',
    ],
    <int>[],
    'R2 (P): after the "of" of the part, "the bowl" names no line head and "bowl" is no part — the read stops, a vessel',
  ),
  // synthesized (a STATED exception, Q-REP5); wording follows homemade-vanilla-ice-cream 0942 "Scrape the frozen custard from the small bowl into the large bowl of custard."
  (
    'OG-R2-a vessel that is no part, then of food',
    'scrape',
    ['1 cup chopped fresh dill', '1 (1-pound) skin-on salmon fillet'],
    [
      'Cover salmon with dill.',
      'Scrape dill off the bowl of salmon.',
    ],
    <int>[],
    'R2 (P): "of" is read after a PART alone — "bowl" is a vessel whatever follows',
  ),
  // synthesized (a STATED exception, Q-REP5); wording follows homemade-vanilla-ice-cream 0942 "Scrape the frozen custard from the small bowl into the large bowl of custard."
  (
    'OG-R2-reach word top is not the refused to',
    'scrape',
    ['1 cup chopped fresh dill', '1 (1-pound) skin-on salmon fillet'],
    [
      'Cover salmon with dill.',
      'Scrape dill off the top rack.',
    ],
    <int>[],
    'R2 (T)(ii): a refused word is a whole word — "top" is a reach word, "rack" the vessel',
  ),
  // synthesized (a STATED exception, Q-REP5); wording follows memphis-style-barbecued-spareribs 0614 "Rub 2 tablespoons Spice Rub on each side of each rack of ribs."
  (
    'OG-R2-two list nouns, the first without of (limit)',
    'scrape',
    ['1 cup chopped fresh dill', '2 racks baby back ribs'],
    [
      'Cover ribs with dill.',
      'Scrape dill off the bottom rack of ribs.',
    ],
    <int>[],
    'R2 (T): the reach is LAZY — the FIRST list noun, "bottom", has no "of" after it: a vessel (a ruled limit, the note withheld)',
  ),
  // synthesized (a STATED exception, Q-REP5); wording follows chinese-pork-dumplings 0506 "While dough rests, scrape any excess dough from now-empty processor bowl and blade." (the kit's SCR27)
  (
    'OG-R2-reach word with a hyphen (0506)',
    'scrape',
    ['1 cup chopped fresh dill', '1 (1-pound) skin-on salmon fillet'],
    [
      'Cover salmon with dill.',
      'Scrape dill off the now-empty processor bowl.',
    ],
    <int>[],
    'R2 (T): a reach word may hold a hyphen — "now-empty processor bowl" is a vessel',
  ),
  // synthesized (a STATED exception, Q-REP5); wording follows homemade-vanilla-ice-cream 0942 "Scrape the frozen custard from the small bowl into the large bowl of custard."
  (
    'OG-R2-reach word with a straight apostrophe',
    'scrape',
    ['1 cup chopped fresh dill', '1 (1-pound) skin-on salmon fillet'],
    [
      'Cover salmon with dill.',
      "Scrape dill off the cook's bowl.",
    ],
    <int>[],
    'R2 (T): a reach word may hold an apostrophe (straight)',
  ),
  // synthesized (a STATED exception, Q-REP5); wording follows homemade-vanilla-ice-cream 0942 "Scrape the frozen custard from the small bowl into the large bowl of custard."
  (
    'OG-R2-reach word with a curly apostrophe',
    'scrape',
    ['1 cup chopped fresh dill', '1 (1-pound) skin-on salmon fillet'],
    [
      'Cover salmon with dill.',
      'Scrape dill off the cook’s bowl.',
    ],
    <int>[],
    'R2 (T): a reach word may hold an apostrophe (curly)',
  ),
  // synthesized (a STATED exception, Q-REP5); wording follows 1144 1.0 "Add tomato and cook, scraping browned bits from bottom of saucepan."
  (
    'OG-R2-of not right after the part',
    'scrape',
    ['1 cup chopped fresh dill', '1 (1-pound) skin-on salmon fillet'],
    [
      'Cover salmon with dill.',
      'Scrape dill off the sides, then pat the rest of salmon dry.',
    ],
    <int>[],
    'R2 (P): only an "of" RIGHT AFTER the part is read — "the sides" is a vessel, the later "of salmon" another clause',
  ),
  // synthesized (a STATED exception, Q-REP5); wording follows memphis-style-barbecued-spareribs 0614 "Rub 2 tablespoons Spice Rub on each side of each rack of ribs."
  (
    'OG-R2-nested part not right after of (limit)',
    'scrape',
    ['1 cup chopped fresh dill', '2 racks baby back ribs'],
    [
      'Cover ribs with dill.',
      'Scrape dill off the side of the hot oven rack of ribs.',
    ],
    <int>[],
    'R2 (P): after "of" the next part must come FIRST (behind the / each) — "the hot oven rack of ribs" is not read, a vessel',
  ),
];
