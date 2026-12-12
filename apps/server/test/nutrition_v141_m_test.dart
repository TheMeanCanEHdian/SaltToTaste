// Matcher v141, lane M (2026-12-11): the amount-less salt line reader — its
// guards read the SALT's own words, and a print no salt line claims is read
// (engine.dart `_stepAmountsAt`, `_multipliesSalt`, `_hedgesSaltPrint`,
// `_saltOrphansOf`, `_saltNamedElsewhere`, `_saltPrintRead`'s tables).
//   M1 guard (ii) on a seasoning salt line refuses only a sentence whose
//      word multiplies or partitions the SALT: "each"/"per" in a clause
//      printing a salt amount, "remaining" whose noun names salt, "portion",
//      a "repeat" (M3: but a "repeat with …" printing its own salt amount is
//      a plain print, read once). Another food's "remaining ½ cup cream"
//      and a per-part note under a printed total ("(½ tablespoon per
//      side)") refuse nothing.
//   M2 guard (iii) drops a salt print only for its OWN hedge — "up to"
//      before its amount, "to taste" / "(if using)" right after its salt.
//   M4 cornflakes are a crumb and "shake (off) (the) excess" a coat: two
//      coat stations M1 opens stay the 0 g rule row.
//   M5 guard (i) counts another line only when it IS a salt (its item a
//      salt spelling): "garlic powder or celery salt" is another product.
//   M6 a print in a step NO salt line has in scope is read by the one
//      amount-less seasoning salt line that can own it.
//   M7 a draw INTO a bowl already holding a mixture is no salt's draw.
// Every valid input is a real corpus recipe; the grams and basis are the
// engine's on 173468 "Salt, table" (the recorded fixture): table salt 1.22
// g/mL = 6.0133 g a teaspoon, kosher 3.00 g a teaspoon. The synthesized
// inputs are the negative paths no corpus recipe prints (a salt print
// hedged by its own "up to" / "to taste" / "(if using)": none of the 1,198
// recipes has one). Corpus-backed: every corpus read sits inside a test
// body; the group skips without SALT_CORPUS_DIR.
// ignore_for_file: lines_longer_than_80_chars
import 'package:salt_server/src/nutrition/engine.dart';
import 'package:salt_server/src/nutrition/matcher.dart';
import 'package:salt_server/src/nutrition/provider.dart';
import 'package:salt_shared/salt_shared.dart';
import 'package:test/test.dart';

import 'support/corpus.dart';
import 'support/fdc_fixtures.dart';

final _fx = FixtureProvider(pending: pendingSearches);

const _drained = 'the steps drain off or discard';

/// The engine's reading of [r]'s line at [position] on [salt]: `rule` (the
/// 0 g seasoning rule row) or "<grams to 3> <basis> | <flag>" — the basis
/// `stepAmountGrams` writes and the flag `m50FlagOf` joins to it.
String _reading(Recipe r, int position, FdcFood salt) {
  final line = nutritionLines(r)[position];
  final n = normalizeItem(lineItemOf(line));
  if (!measuredStepSalt(r, line, n)) {
    return 'rule';
  }
  final g = stepAmountGrams(r, line, salt, n)!;
  return '${g.grams.toStringAsFixed(3)} ${g.basis} | ${m50FlagOf(r, line)}';
}

/// Reads each (recipe, position, want).
Future<void> _expectReadings(List<(Recipe, int, String)> rows) async {
  final salt = (await _fx.food(173468))!;
  for (final (r, position, want) in rows) {
    expect(_reading(r, position, salt), want, reason: '${r.slug}|$position');
  }
}

/// Each (file, position, want) on its whole corpus recipe.
Future<void> _expectCorpus(List<(String, int, String)> rows) =>
    _expectReadings([
      for (final (file, position, want) in rows)
        (loadCorpusRecipe(file), position, want),
    ]);

/// [file]'s corpus recipe with step [step] (0-based) edited by [edit] — a
/// synthesized negative path.
Recipe _editStep(String file, int step, String Function(String) edit) {
  final r = loadCorpusRecipe(file);
  return r.copyWith(
    steps: [
      for (final (i, s) in r.steps.indexed)
        if (i == step) s.copyWith(text: edit(s.text)) else s,
    ],
  );
}

const _porkLoin = '0238-french-style-pot-roasted-pork-loin.yaml';
const _fusilli = '0328-fusilli-with-ricotta-and-spinach.yaml';
const _salmon = '0264-roasted-whole-side-of-salmon.yaml';
const _esquites = '0501-esquites-mexican-corn-salad.yaml';
const _pommesAnna = '0445-pommes-anna.yaml';
const _lightMac = '0302-light-macaroni-and-cheese.yaml';
const _gravy = '0351-pasta-with-hearty-italian-meat-sauce-sunday-gravy.yaml';
const _moqueca = '0284-brazilian-shrimp-and-fish-stew-moqueca.yaml';
const _swordfish =
    '0654-grilled-swordfish-skewers-with-tomato-scallion-caponata.yaml';

void main() {
  group('v141 lane M: the salt line reader', skip: skipIfNoCorpus, () {
    test('M1: guard (ii) reads the salt\'s own words — kind (d) "(½ '
        'tablespoon per side)" under a printed total, kind (e) another '
        'food\'s "remaining"', () async {
      await _expectCorpus([
        // "Sprinkle 1 tablespoon salt evenly over both sides of the loin (½
        // tablespoon per side)": the printed total, once (kosher, 3.00 g a
        // teaspoon).
        (
          _porkLoin,
          3,
          '9.000 from step 2: 1 tablespoon (no amount on the line) | null',
        ),
        // "whisk in remaining ⅓ cup ricotta, cream, … and ¾ teaspoon salt":
        // the ricotta's remainder; the pot's 1 tablespoon at its kept share.
        (
          _fusilli,
          2,
          '6.389 from steps 1, 2, 3: ⅛ teaspoon + 1 tablespoon + ¾ teaspoon (no amount on the line) | ${keptShareFlag('1 tablespoon', '1 cup', '4 quarts')}',
        ),
      ]);
    });
    test("M1 neighbours: the salt's own multipliers still refuse", () async {
      await _expectCorpus([
        // (c) "sprinkle each chop with ½ teaspoon salt" — an owner question.
        // RE-PIN (v141 lane C, 2026-12-11; was 'rule'): the owner's ruling
        // 3 ("Multiply when printed") counts it × the 4 chops the line
        // prints (nutrition_v141_c_test.dart); "each" on a count only
        // IMPLIED (a bird's two breasts) still refuses — that file's C2.
        (
          '0201-pan-seared-thick-cut-pork-chops.yaml',
          1,
          '12.027 from step 1: ½ teaspoon × 4 (no amount on the line) | null',
        ),
        // (a-mixture) "sprinkle remaining ½ teaspoon salt mixture".
        ('0423-italian-style-grilled-chicken.yaml', 7, 'rule'),
        // (b) "passing relish and remaining salt mixture separately"; and
        // the rack's "rub ¾ teaspoon salt mixture over … each rack".
        (
          '0228-roast-rack-of-lamb-with-roasted-red-pepper-relish.yaml',
          9,
          'rule',
        ),
        (
          '0228-roast-rack-of-lamb-with-roasted-red-pepper-relish.yaml',
          1,
          'rule',
        ),
        // "combine the remaining ingredients and salt and pepper to taste".
        (
          '0055-american-potato-salad-with-hard-cooked-eggs-and-sweet-pickles.yaml',
          2,
          'rule',
        ),
      ]);
    });
    test('M2: guard (iii) drops a salt print only for its own hedge — "up '
        'to 4 hours" is a time, "(if using)" the chives\'', () async {
      await _expectCorpus([
        (
          _salmon,
          1,
          '9.000 from step 1: 1 tablespoon (no amount on the line) | null',
        ),
        (
          '0692-smashed-potatoes.yaml',
          1,
          '3.007 from step 2: ½ teaspoon (no amount on the line) · not counted: 1 teaspoon $_drained | null',
        ),
        // A hedged print beside a weighed one: step 2's ¼ teaspoon joins
        // step 3's ½ teaspoon.
        (
          '0289-best-crab-cakes.yaml',
          3,
          '4.510 from steps 2, 3: ¼ teaspoon + ½ teaspoon (no amount on the line) | null',
        ),
      ]);
    });
    test('M2 neighbours (synthesized: no corpus print carries its own '
        'hedge): "up to", "to taste" and "(if using)" on the salt still '
        'drop it', () async {
      await _expectReadings([
        for (final hedged in [
          'with up to 1 tablespoon salt and refrigerate',
          'with 1 tablespoon salt, to taste, and refrigerate',
          'with 1 tablespoon salt (if using) and refrigerate',
        ])
          (
            _editStep(
              _salmon,
              0,
              (s) => s.replaceFirst(
                'with 1 tablespoon salt and refrigerate',
                hedged,
              ),
            ),
            1,
            'rule',
          ),
      ]);
    });
    test('M3: a "repeat with" printing its own salt amount is a plain '
        'print, read once; "Repeat, … until no slices remain" still '
        'refuses', () async {
      await _expectCorpus([
        (
          _esquites,
          4,
          '4.510 from steps 1, 2: ¼ teaspoon + ¼ teaspoon + ¼ teaspoon (no amount on the line) | null',
        ),
        (_pommesAnna, 3, 'rule'),
      ]);
    });
    test('M4: the coat stations M1 opens stay the rule row — cornflakes are '
        'a crumb, "shake (off) excess" a coat', () async {
      await _expectCorpus([
        ('0304-chicken-fried-steaks.yaml', 1, 'rule'),
        ('0198-crispy-pan-fried-pork-chops.yaml', 5, 'rule'),
        // Neighbour: a breaded cutlet's eaten ¾ teaspoon, read (M1).
        (
          '0415-best-chicken-parmesan.yaml',
          2,
          '2.250 from step 1: ¾ teaspoon (no amount on the line) | null',
        ),
      ]);
    });
    test('M5: "⅛ teaspoon garlic powder or celery salt (optional)" is no '
        "salt line — the sauce's ½ teaspoon is read, the pot's 2 "
        'teaspoons stays dropped', () async {
      await _expectCorpus([
        (
          _lightMac,
          0,
          '3.007 from step 2: ½ teaspoon (no amount on the line) · not counted: 2 teaspoons $_drained | null',
        ),
      ]);
    });
    test(
      'M5 neighbours: another SALT line still refuses (guard (i))',
      () async {
        await _expectCorpus([
          // "2 tablespoons table salt" (the pasta pot's) beside the sauce's
          // "Table salt and ground black pepper" (docs/KNOWN-GAPS.md).
          ('0358-classic-spaghetti-and-meatballs-for-a-crowd.yaml', 21, 'rule'),
          // "⅛ teaspoon plus ¼ teaspoon table salt, divided" beside "Kosher
          // salt": the prints are that line's.
          (
            '1190-ricotta-calzones-with-sausage-and-broccoli-rabe.yaml',
            18,
            'rule',
          ),
        ]);
      },
    );
    test('M6: a print no salt line has in scope is read by the one line '
        'that can own it', () async {
      await _expectCorpus([
        // "BEEF FILLING" under the step label "FOR THE FILLING".
        (
          '0478-ground-beef-tacos.yaml',
          8,
          '3.007 from step 1: ½ teaspoon (no amount on the line) | null',
        ),
        // No step carries a label: the only salt line reads them.
        (
          '0488-enchiladas-verdes.yaml',
          9,
          '6.013 from step 3: 1 teaspoon (no amount on the line) | null',
        ),
        (
          '0492-carnitas-mexican-pulled-pork.yaml',
          5,
          '6.013 from step 1: 1 teaspoon (no amount on the line) | null',
        ),
        // The DRESSING group names no salt: the SCALLOPS line, the only one.
        (
          '0043-pan-seared-scallops-with-wilted-spinach-watercress-and-orange-salad.yaml',
          4,
          '3.007 from step 4: ½ teaspoon (no amount on the line) | null',
        ),
        // Two salt lines: "MEATBALLS AND PASTA"'s (no step carries "FOR THE
        // MEATBALLS AND PASTA") reads the meatballs' ½ teaspoon and the
        // pot's 2 tablespoons at its kept share.
        (
          _gravy,
          15,
          '3.758 from steps 3, 5: ½ teaspoon + 2 tablespoons (no amount on the line) | ${keptShareFlag('2 tablespoons', '½ cup', '6 quarts')}',
        ),
        // A weighed line gains the PICADA's ½ teaspoon (kosher).
        (
          '0084-catalan-style-beef-stew-with-mushrooms.yaml',
          3,
          '7.500 from steps 1, 2, 4: ½ teaspoon + 1½ teaspoons + ½ teaspoon (no amount on the line) | null',
        ),
      ]);
    });
    test('M6 neighbours: a print another line can own stays unread', () async {
      await _expectCorpus([
        // The STEW's "Table alt and pepper" reads the stew's prints; the
        // PEPPER SAUCE's "Table salt" gains nothing.
        (_moqueca, 4, 'rule'),
        (
          _moqueca,
          8,
          '9.020 from steps 2, 4: ½ teaspoon + ½ teaspoon + ½ teaspoon (no amount on the line) | null',
        ),
        // "1 teaspoon kosher salt" and "½ teaspoon kosher salt" carry
        // amounts: the unlabelled prints may be theirs.
        ('0373-vegetable-lasagna.yaml', 14, 'rule'),
        // Two empty scopes ("¾ teaspoon table salt" beside it).
        ('0098-chicken-pot-pie-with-savory-crumble-topping.yaml', 6, 'rule'),
        // The SAUCE line keeps its own steps.
        (_gravy, 2, 'rule'),
      ]);
    });
    test("M7: a draw INTO a bowl holding a mixture is no salt's draw — the "
        "dressing's ¾ teaspoon, unflagged", () async {
      await _expectCorpus([
        (
          _swordfish,
          2,
          '4.510 from step 4: ¾ teaspoon (no amount on the line) | null',
        ),
        // Neighbour: a dry draw keeps its flag.
        (
          '0689-crispy-potato-latkes.yaml',
          2,
          '6.013 from step 1: 1 teaspoon (no amount on the line) | $stepSaltDrawFlag',
        ),
      ]);
    });
    // M8 (easier-fried-chicken|1's tablespoon in the buttermilk soak) MOVED
    // (v141 lane S, 2026-12-11): the owner's ruling 4 "Brine: count none"
    // makes it the 0 g rule row — pinned in nutrition_v141_s_test.dart.
  });
}
