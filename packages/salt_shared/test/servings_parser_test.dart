import 'package:salt_shared/src/model/recipe.dart' show Amount, Measure, Serves;
import 'package:salt_shared/src/util/servings_parser.dart';
import 'package:test/test.dart';

import 'corpus.dart';

/// Every distinct top-level `servings:` value in the corpus, unquoted,
/// nulls skipped (exactly one corpus recipe has `servings: null`).
Set<String> _distinctCorpusServings() => distinctCorpusValues(
  RegExp(r'^servings: (.+)$', multiLine: true),
  firstMatchOnly: true,
);

/// Asserts [text] parses to `Serves(min, max)`.
void expectServes(String text, int min, int max) {
  final Serves? serves = parseServings(text);
  expect(serves, isNotNull, reason: 'no parse for "$text"');
  expect(serves!.min, min, reason: 'min for "$text"');
  expect(serves.max, max, reason: 'max for "$text"');
}

/// Asserts [text] states no serving count (a bare yield does not).
void expectNoServes(String text) {
  expect(parseServings(text), isNull, reason: 'expected no serves for "$text"');
}

/// Asserts [text] parses to a yield count of `min..max`.
void expectYield(String text, int min, int max) {
  final Serves? yielded = parseYieldCount(text);
  expect(yielded, isNotNull, reason: 'no yield parse for "$text"');
  expect(yielded!.min, min, reason: 'yield min for "$text"');
  expect(yielded.max, max, reason: 'yield max for "$text"');
}

// Every test string below is a verbatim servings value from the corpus.
void main() {
  group('parseServings', () {
    test('SERVES n', () {
      expectServes('SERVES 4', 4, 4);
      expectServes('SERVES 2', 2, 2);
      expectServes('SERVES 9', 9, 9);
      expectServes('SERVES 16', 16, 16);
    });

    test('is case-insensitive', () {
      expectServes('Serves 4', 4, 4);
      expectServes('Serves 8 to 10', 8, 10);
      expectServes('SERVES 4 to 6', 4, 6);
      expectServes('Serves 6 as a main dish', 6, 6);
    });

    test('SERVES n TO m', () {
      expectServes('SERVES 4 TO 6', 4, 6);
      expectServes('SERVES 6 TO 8', 6, 8);
      expectServes('SERVES 10 TO 12', 10, 12);
      expectServes('SERVES 18 TO 24', 18, 24);
    });

    test('SERVES ABOUT n', () {
      expectServes('SERVES ABOUT 20', 20, 20);
    });

    test('SERVES with trailing prose keeps the first clause', () {
      expectServes('SERVES 4 AS A MAIN DISH', 4, 4);
      expectServes('SERVES 4 TO 6 AS A SIDE DISH', 4, 6);
      expectServes('SERVES 8 TO 10 AS A SIDE DISH', 8, 10);
      expectServes('SERVES 4 AS AN APPETIZER OR A SIDE DISH', 4, 4);
      expectServes('SERVES 4 AS A MAIN COURSE OR 6 AS AN APPETIZER', 4, 4);
      expectServes(
        'SERVES 8 TO 10 AS AN APPETIZER OR 4 TO 6 AS A MAIN DISH',
        8,
        10,
      );
      expectServes(
        'SERVES 6 TO 8 AS A MAIN COURSE OR 10 TO 12 AS AN APPETIZER',
        6,
        8,
      );
      expectServes('SERVES 10 TO 22, DEPENDING ON TURKEY SIZE', 10, 22);
    });

    test('SERVES with a parenthetical or trailing MAKES clause', () {
      expectServes('SERVES 8 (MAKES ABOUT 1 QUART)', 8, 8);
      expectServes('SERVES 8 (MAKES 2 LOAVES)', 8, 8);
      expectServes('SERVES 6 TO 8 (MAKES 24 PUFFS)', 6, 8);
      expectServes('SERVES 6 TO 8 (MAKES 4½ CUPS)', 6, 8);
      expectServes('SERVES 12 (MAKES ABOUT 2¾ CUPS)', 12, 12);
      expectServes('SERVES 4 (MAKES 12 PANCAKES)', 4, 4);
      expectServes('SERVES 4 (MAKES SIX 7-INCH WAFFLES)', 4, 4);
      expectServes('SERVES 4 TO 6; MAKES 36 RAVIOLI', 4, 6);
      expectServes('SERVES 4 TO 6 (MAKES ABOUT 15 PAKORAS)', 4, 6);
      expectServes('SERVES 6 (MAKES ABOUT 1 POUND SALMON)', 6, 6);
    });

    // A bare yield states what the recipe MAKES, never how many it serves:
    // two loaves is not "serves 2", and a pie's worth of dough is not
    // "serves 1". The count is still available via parseYieldCount.
    test('a bare MAKES yield states no serving count', () {
      expectNoServes('MAKES 24 COOKIES');
      expectNoServes('MAKES 2 LOAVES');
      expectNoServes('MAKES 1 LOAF');
      expectNoServes('MAKES ENOUGH FOR ONE 9-INCH PIE');
      expectNoServes('MAKES ABOUT 6 CUPS');
      expectNoServes('MAKES ONE 9-INCH SINGLE CRUST');
      expectNoServes('MAKES 4');
      expectNoServes('MAKES 2 DOZEN 2-INCH BROWNIES');
    });

    test('parseYieldCount reads MAKES n <things>', () {
      expectYield('MAKES 24 COOKIES', 24, 24);
      expectYield('MAKES 12 MUFFINS', 12, 12);
      expectYield('MAKES 1 LOAF', 1, 1);
      expectYield('MAKES 2 LOAVES', 2, 2);
      expectYield('MAKES 8 SCONES', 8, 8);
      expectYield('MAKES 64 TRUFFLES', 64, 64);
      expectYield('MAKES 1 COCKTAIL', 1, 1);
      expectYield('MAKES 80 1½-INCH COOKIES', 80, 80);
      expectYield('MAKES 2 FOLDED 8-INCH QUESADILLAS', 2, 2);
    });

    test('parseYieldCount reads a bare MAKES n', () {
      expectYield('MAKES 4', 4, 4);
      expectYield('MAKES 12', 12, 12);
    });

    test('parseYieldCount reads MAKES ABOUT n', () {
      expectYield('MAKES ABOUT 24 COOKIES', 24, 24);
      expectYield('MAKES ABOUT 48 SMALL COOKIES', 48, 48);
      expectYield('MAKES ABOUT 16 LARGE COOKIES', 16, 16);
      expectYield('MAKES ABOUT 40 DUMPLINGS', 40, 40);
    });

    test('parseYieldCount reads MAKES n TO m', () {
      expectYield('MAKES 32 TO 40 PIECES', 32, 40);
      expectYield('MAKES 1 TO 16 EGGS', 1, 16);
      expectYield(
        'MAKES 3 TO 4 WAFFLES, DEPENDING ON THE SIZE OF THE IRON',
        3,
        4,
      );
      // Fractional endpoints round to the nearest whole count.
      expectYield('MAKES 2½ TO 3 CUPS', 3, 3);
    });

    test('parseYieldCount reads number words', () {
      expectYield('MAKES ONE 8-INCH LOAF', 1, 1);
      expectYield('MAKES ONE 9-INCH SINGLE CRUST', 1, 1);
      expectYield('MAKES TWO 9-INCH PIZZAS', 2, 2);
      expectYield('MAKES TWO 11½-INCH PIZZAS', 2, 2);
      expectYield('MAKES FOUR 1-PINT JARS', 4, 4);
      expectYield('MAKES FOUR 15-INCH-LONG BAGUETTES', 4, 4);
      expectYield('MAKES EIGHT 7-INCH PITA BREADS', 8, 8);
      expectYield('MAKES TWELVE 2-INCH FRITTERS', 12, 12);
      expectYield('MAKES SIXTEEN 2-INCH BROWNIES', 16, 16);
      expectYield('MAKES ABOUT EIGHT 7-INCH ROUND WAFFLES', 8, 8);
      expectYield('MAKES ABOUT FORTY 2½-INCH COOKIES', 40, 40);
    });

    test('parseYieldCount reads MAKES ENOUGH FOR', () {
      expectYield('MAKES ENOUGH FOR ONE 9-INCH PIE', 1, 1);
      expectYield('MAKES ENOUGH FOR ONE 9-INCH TART', 1, 1);
    });

    test('parseYieldCount multiplies DOZEN by 12', () {
      expectYield('MAKES 2 DOZEN 2-INCH BROWNIES', 24, 24);
    });

    test('a SERVES/SERVING clause wins over a MAKES count', () {
      expectServes('MAKES 18 TAMALES; SERVES 6 TO 8', 6, 8);
      expectServes('MAKES 1 POUND; SERVES 4 TO 6', 4, 6);
      expectServes('MAKES 2 SMALL LOAVES; SERVES 6 TO 8', 6, 8);
      expectServes('MAKES 12 (4-INCH) PANCAKES; SERVES 3 TO 4', 3, 4);
      expectServes('MAKES SIXTEEN 4-INCH PANCAKES; SERVES 4 TO 6', 4, 6);
      expectServes('Makes about sixteen 4-inch pancakes; serves 4 to 6', 4, 6);
      expectServes('MAKES SIX 9-INCH CALZONES (SERVES 6 TO 8)', 6, 8);
      expectServes('MAKES 2 LOAVES (SERVES 20)', 20, 20);
      expectServes('MAKES ONE 8-INCH LOAF, SERVING 8', 8, 8);
      expectServes('MAKES 2 TARTS, SERVING 6', 6, 6);
      expectServes('MAKES 2 TARTS, SERVING 8 TO 10', 8, 10);
      expectServes('MAKES FOUR 9-INCH PIZZAS, SERVING 4 TO 6', 4, 6);
      expectServes('MAKES 18 TO 20, SERVING 6 TO 8 AS AN APPETIZER', 6, 8);
      expectServes('MAKES 24 PIECES, ENOUGH TO SERVE 4 TO 6', 4, 6);
    });

    test('a count before the noun SERVINGS wins over a MAKES count', () {
      expectServes(
        'MAKES 3 CUPS OF MIX; ENOUGH FOR TWELVE 1-CUP SERVINGS',
        12,
        12,
      );
    });

    // Volume/weight yields are emphatically not servings ('MAKES 2 CUPS'
    // serves nobody in particular), but their leading number is still the
    // yield count callers may use as an editable basis.
    test('volume and weight yields state no serving count', () {
      expectNoServes('MAKES ABOUT 4 CUPS');
      expectNoServes('MAKES 1 QUART');
      expectNoServes('MAKES ABOUT 2 POUNDS (4 CUPS)');
      expectNoServes('MAKES 1½ CUPS');
    });

    test('parseYieldCount reads volume and weight yields', () {
      expectYield('MAKES ABOUT 4 CUPS', 4, 4);
      expectYield('MAKES 2 CUPS', 2, 2);
      expectYield('MAKES ABOUT 1 QUART', 1, 1);
      expectYield('MAKES 1 QUART', 1, 1);
      expectYield('MAKES ABOUT 2 POUNDS (4 CUPS)', 2, 2);
      expectYield('MAKES ABOUT 2 CUPS, ENOUGH FOR 4 SANDWICHES', 2, 2);
      expectYield('MAKES 5 CUPS; ENOUGH FOR 1 POUND PASTA', 5, 5);
      expectYield('MAKES 6 CUPS; ENOUGH FOR 2 POUNDS PASTA', 6, 6);
      // Fractional leading numbers round to a whole count, floor of 1.
      expectYield('MAKES 1½ CUPS', 2, 2);
      expectYield('MAKES 2¼ CUPS', 2, 2);
      expectYield('MAKES 2½ CUPS', 3, 3);
      expectYield('MAKES ABOUT 1½ POUNDS', 2, 2);
      expectYield('MAKES ABOUT 1¾ CUPS BASE; ENOUGH FOR 7 QUARTS BROTH', 2, 2);
      expectYield('MAKES ABOUT 1½ CUPS; ENOUGH FOR 3 CUPS ICED COFFEE', 2, 2);
      expectYield(
        'MAKES ABOUT ¼ CUP, ENOUGH TO DRESS 8 TO 10 CUPS LIGHTLY '
        'PACKED GREENS',
        1,
        1,
      );
    });

    // Regression tests from the P0 code review. These forms come from
    // hand-edited files and editor input, so they are not in the corpus
    // vocabulary; the corpus coverage test below remains the real-data gate.
    test('SERVES hyphen/en-dash ranges parse like TO ranges', () {
      expectServes('SERVES 4-6', 4, 6);
      expectServes('SERVES 4–6', 4, 6);
      expectServes('SERVES 4 - 6', 4, 6);
    });

    test('a colon after the head word reads as the space (Run 095 U13)', () {
      expectServes('Serves: 4', 4, 4);
      expectServes('SERVES: 6 TO 8', 6, 8);
      expectServes('Serves:4', 4, 4);
      expectServes('SERVES :4', 4, 4);
      expectYield('MAKES:12 MUFFINS', 12, 12);
      expectYield('Makes: 12 muffins', 12, 12);
      expect(wholeYieldCount('Makes: 12 muffins'), 12);
      expect(yieldWordsOf('Makes: 12 muffins'), '12 muffins');
      expect(yieldMeasureOf('MAKES: 2 CUPS'), (quantity: 2.0, unit: 'cup'));
    });

    test('DOZEN multiplies before rounding', () {
      expectYield('MAKES 1½ DOZEN COOKIES', 18, 18);
      expectYield('MAKES 2 DOZEN COOKIES', 24, 24);
      expectYield('MAKES ½ DOZEN MUFFINS', 6, 6);
    });

    test('n SERVINGS with a preceding non-count word', () {
      expectServes('ABOUT 12 SERVINGS', 12, 12);
      expectServes('YIELDS 12 SERVINGS', 12, 12);
      expectServes('4 TO 6 SERVINGS', 4, 6);
      expectServes('MAKES ABOUT TWELVE 1-CUP SERVINGS', 12, 12);
    });

    test('returns null when no count can be extracted', () {
      for (final blank in [null, '', '   ']) {
        expect(parseServings(blank), isNull);
        expect(parseYieldCount(blank), isNull);
      }
      for (final text in ['SEE NOTE', 'MAKES A BATCH']) {
        expect(parseServings(text), isNull, reason: text);
        expect(parseYieldCount(text), isNull, reason: text);
      }
    });

    // The real-data gate: every distinct servings value in the corpus must
    // be UNDERSTOOD — either as a serving count or as a yield. A yield
    // returning no serves is correct, not a failure, so this asserts the
    // union (>= 99%) rather than the serves rate alone.
    test('understands >= 99% of all distinct corpus servings values', () {
      final values = _distinctCorpusServings();
      expect(
        values.length,
        greaterThan(100),
        reason: 'corpus not found at $corpusDir',
      );

      final failures = <String>[];
      for (final value in values) {
        if (parseServings(value) == null && parseYieldCount(value) == null) {
          failures.add(value);
        }
      }
      if (failures.isNotEmpty) {
        print('uninterpretable corpus servings values: $failures');
      }
      final rate = (values.length - failures.length) / values.length;
      expect(
        rate,
        greaterThanOrEqualTo(0.99),
        reason: '${failures.length}/${values.length} values failed',
      );
    }, skip: skipIfNoCorpus);

    // A yield must never masquerade as servings: no corpus value that only
    // states what it MAKES may produce a serving count.
    test('no corpus yield-only value produces a serving count', () {
      final offenders = <String>[];
      for (final value in _distinctCorpusServings()) {
        final statesServings = RegExp(
          r'\bSERV(ES|ING|E)',
          caseSensitive: false,
        ).hasMatch(value);
        if (!statesServings && parseServings(value) != null) {
          offenders.add(value);
        }
      }
      expect(
        offenders,
        isEmpty,
        reason: 'these state no servings but parsed to a serves count',
      );
    }, skip: skipIfNoCorpus);
  });

  // v101 (Run 074 critic 1, U6): a 0 yield reads no share — the division
  // gave +Infinity, which every route caller tests against null only.
  // STATED synthesized (a negative path the corpus cannot hold): 0139's
  // real line "1 cup Spicy Mayonnaise (recipe follows)" against its
  // "Spicy Mayonnaise" yield MAKES ABOUT 1 CUP edited to 0 CUPS.
  test('parseShare: a 0 yield reads no share (base: Infinity)', () {
    const amounts = [
      Amount(
        measure: Measure.volume,
        quantity: '1',
        unit: 'cup',
        primary: true,
      ),
    ];
    const raw = '1 cup Spicy Mayonnaise (recipe follows)';
    expect(parseShare(raw, amounts, 'MAKES ABOUT 1 CUP'), 1.0);
    expect(parseShare(raw, amounts, 'MAKES ABOUT 0 CUPS'), isNull);
  });

  // v41: the units a share of a child may be written in besides `recipe`.
  test('yieldMeasureOf: a MAKES measure, else none', () {
    expect(yieldMeasureOf('MAKES ENOUGH FOR ONE 9-INCH PIE'), isNull);
    expect(yieldMeasureOf('SERVES 8'), isNull);
    expect(yieldMeasureOf(null), isNull);
    expect(yieldMeasureOf('MAKES ABOUT 1½ CUPS'), (quantity: 1.5, unit: 'cup'));
    expect(yieldMeasureOf('MAKES ½ CUP'), (quantity: 0.5, unit: 'cup'));
    expect(yieldMeasureOf('MAKES ABOUT 8 OUNCES'), (
      quantity: 8.0,
      unit: 'ounce',
    ));
  });

  // v104 U3: a yield measure whose quantity is not finite and above 0 reads
  // as none (the validShare shape). STATED synthesized: no corpus yield
  // prints 0 — the nearest real print is 0867/0609's "MAKES ABOUT 2 CUPS",
  // the control.
  test('yieldMeasureOf: a zero yield names no measure (v104 U3)', () {
    expect(yieldMeasureOf('MAKES 0 CUPS'), isNull);
    expect(yieldMeasureOf('MAKES ABOUT 0 CUPS'), isNull);
    expect(yieldMeasureOf('MAKES ABOUT 2 CUPS'), (quantity: 2.0, unit: 'cup'));
  });

  // v103 U1: every arm of shareReaderOf reads the one validity predicate
  // (validShare — the PUT's (0, 100] bound). Real corpus forms: 0184 Herb
  // Sauce line 3 "¼ cup Sauce Base (½ recipe; recipe follows)" → ½ and
  // 0977|0 "1 recipe double-crust pie dough" → 1. STATED synthesized
  // negative paths (no corpus line writes 0 or more than 100 recipes): the
  // same 0184 line with its written share edited to 0 / 500000 / 101, and
  // 0977|0's `recipe` amount edited to 0.
  group('v103 U1 validShare', () {
    const cup = [
      Amount(
        measure: Measure.volume,
        quantity: '1/4',
        unit: 'cup',
        primary: true,
      ),
    ];
    Amount recipeAmount(String q) => Amount(
      measure: Measure.count,
      quantity: q,
      unit: 'recipe',
      primary: true,
    );
    test('the written "(N recipe" arm', () {
      expect(
        parseShare('¼ cup Sauce Base (½ recipe; recipe follows)', cup, null),
        0.5,
      );
      expect(
        parseShare('¼ cup Sauce Base (0 recipe; recipe follows)', cup, null),
        isNull,
      );
      expect(
        parseShare(
          '¼ cup Sauce Base (500000 recipes; recipe follows)',
          cup,
          null,
        ),
        isNull,
      );
      expect(
        parseShare('¼ cup Sauce Base (101 recipe; recipe follows)', cup, null),
        isNull,
      );
      expect(
        parseShare('¼ cup Sauce Base (100 recipes; recipe follows)', cup, null),
        100,
      );
    });
    test('the `recipe` amount arm', () {
      expect(
        parseShare('1 recipe double-crust pie dough', [
          recipeAmount('1'),
        ], null),
        1,
      );
      expect(
        parseShare('0 recipe double-crust pie dough', [
          recipeAmount('0'),
        ], null),
        isNull,
      );
      expect(
        parseShare('101 recipe double-crust pie dough', [
          recipeAmount('101'),
        ], null),
        isNull,
      );
    });
    // The yield-division arm: 0139's real "1 cup Spicy Mayonnaise (recipe
    // follows)" over its yield edited to MAKES 1 TEASPOON (48.0 shares).
    test('the yield-division arm', () {
      const amounts = [
        Amount(
          measure: Measure.volume,
          quantity: '1',
          unit: 'cup',
          primary: true,
        ),
      ];
      const raw = '1 cup Spicy Mayonnaise (recipe follows)';
      expect(parseShare(raw, amounts, 'MAKES ABOUT 1 CUP'), 1.0);
      expect(parseShare(raw, amounts, 'MAKES 1 TEASPOON'), closeTo(48, 0.01));
      expect(
        parseShare('5 cups x', [
          const Amount(
            measure: Measure.volume,
            quantity: '5',
            unit: 'cup',
            primary: true,
          ),
        ], 'MAKES 1 TEASPOON'),
        isNull,
      );
    });
    test('the predicate', () {
      expect(validShare(null), isFalse);
      expect(validShare(0), isFalse);
      expect(validShare(-1), isFalse);
      expect(validShare(double.infinity), isFalse);
      expect(validShare(double.nan), isFalse);
      expect(validShare(100.0001), isFalse);
      expect(validShare(100), isTrue);
      expect(validShare(1e-9), isTrue);
    });
  });

  // v106 U2 (Run 081/082 S2 / O3): the written share's two number classes.
  // `writesShare` matched only `_num` (digits + a vulgar fraction), so a
  // line writing its share as '(1/2 recipe)' — the corpus's own `item:`
  // spelling of 0184|3, "Sauce Base (1/2 recipe; recipe follows)" — or
  // '(0.5 recipe)' wrote none and read the whole batch. STATED synthesized
  // (negative path: every corpus `raw:` line writes '½') on 0184|3's raw
  // "¼ cup Sauce Base (½ recipe; recipe follows)". '(0.00001 recipe)' is a
  // share (validShare's (0, 100] — 1e-9 is pinned valid above: stated).
  group('v106 U2 the written share', () {
    const cup = [
      Amount(
        measure: Measure.volume,
        quantity: '1/4',
        unit: 'cup',
        primary: true,
      ),
    ];
    for (final (written, share) in const [
      ('(½ recipe', 0.5),
      ('(1/2 recipe', 0.5),
      ('(0.5 recipe', 0.5),
      ('(1.5 recipes', 1.5),
      ('(1 1/2 recipes', 1.5),
      ('(0.00001 recipe', 0.00001),
      ('(1e9 recipes', null),
      ('(1/0 recipe', null),
      ('(0.0 recipe', null),
      ('(1000000000000 recipes', null),
      ('(.5 recipe', null),
    ]) {
      test('"$written; recipe follows)" writes a share; reads $share', () {
        final raw = '¼ cup Sauce Base $written; recipe follows)';
        expect(writesShare(raw), isTrue);
        expect(parseShare(raw, cup, 'MAKES ABOUT 2 CUPS'), share);
      });
    }
    test('no written share: none written', () {
      for (final raw in const [
        '¼ cup Sauce Base (recipe follows)',
        '1 recipe double-crust pie dough',
        '1 cup Spicy Mayonnaise (see recipe)',
      ]) {
        expect(writesShare(raw), isFalse, reason: raw);
      }
    });
  });

  // v107 U2 (Run 083/084 S2 S11 / O3 O6 O14): the reader's ASCII fraction
  // took no spaces ('(1 / 2 recipe' read the whole batch where parseQuantity
  // reads ½) and the token class over-read ('(2-recipe batch' killed an
  // amount's yield share; '(1E9' was no token). STATED synthesized (negative
  // path: every corpus `raw:` writing a share writes '(½ recipe' — the 3
  // lines of 0184's "¼ cup Sauce Base (½ recipe; recipe follows)", grep) on
  // that raw with its amount re-read as '1 cup' over 0184's child yield
  // "MAKES ABOUT 1½ CUPS" (⅔ by the amount).
  group('v107 U2 the share grammar', () {
    const cup = [
      Amount(
        measure: Measure.volume,
        quantity: '1',
        unit: 'cup',
        primary: true,
      ),
    ];
    const yield = 'MAKES ABOUT 1½ CUPS';
    for (final (written, writes, share) in const [
      ('(1 / 2 recipe', true, 0.5),
      ('(1 /2 recipe', true, 0.5),
      ('(1/ 2 recipe', true, 0.5),
      ('(1 1 / 2 recipes', true, 1.5),
      ('(1E9 recipes', true, null),
      ('(1e9 recipes', true, null),
      ('(1-2 recipes', true, null),
      ('(2-recipe batch', false, 2 / 3),
      ('(-recipe follows', false, 2 / 3),
      // The leading digit: a token led by a class character alone is no
      // share (base: written, null).
      ('(- recipe follows', false, 2 / 3),
      ('(, recipe follows', false, 2 / 3),
      // One per class character (`-` above): each read as written; the
      // character dropped from the class reads ⅔ (the amount's share).
      ('(1+1 recipe', true, null),
      ('(1,5 recipe', true, null),
      ('(1/ recipe', true, null),
      ('(2e recipe', true, null),
    ]) {
      test('"1 cup Sauce Base $written; recipe follows)" writes $writes; '
          'reads $share', () {
        final raw = '1 cup Sauce Base $written; recipe follows)';
        expect(writesShare(raw), writes);
        expect(parseShare(raw, cup, yield), share);
      });
    }
  });

  // v108 V7 (Run 085/086 S2 / Opus critic 2 G1): '(1 ½ recipes' was neither
  // read nor written (the amount's ⅔ stored where the text says 1½), and
  // the case-sensitive gate / reader disagreed with the case-insensitive
  // token ('(2 Recipes; see below)' → the amount's share). STATED
  // synthesized (negative path: the corpus `raw:` writes only '(½ recipe' —
  // 0184's 3 lines, grep) on 0184's raw shape over its child yield
  // "MAKES ABOUT 1½ CUPS"; no lower-case 'recipe' elsewhere in the 2nd–4th.
  group('v108 V7 the share token, its gate and its reader agree', () {
    const cup = [
      Amount(
        measure: Measure.volume,
        quantity: '1',
        unit: 'cup',
        primary: true,
      ),
    ];
    const yield = 'MAKES ABOUT 1½ CUPS';
    for (final (raw, writes, share) in const [
      // Base: writes false, share ⅔ (the amount's).
      ('1 cup Sauce Base (1 ½ recipes; recipe follows)', true, 1.5),
      // Base: writes false, share ⅔.
      ('1 cup Sauce Base (2 Recipes; see below)', true, 2.0),
      // Base: writes false, share ⅔.
      ('1 cup Sauce Base (½ Recipe)', true, 0.5),
      // Base: writes false, share ⅔ — now written, no share.
      ('1 cup Sauce Base (1E9 RECIPES; see below)', true, null),
    ]) {
      test('"$raw" writes $writes; reads $share', () {
        expect(writesShare(raw), writes);
        expect(parseShare(raw, cup, yield), share);
      });
    }
  });

  // v109 W7 (Run 087 S3): a SPACED mixed number followed by a range was no
  // written share — '(1 ½-2 recipes)' read the amount's ⅔ where the unspaced
  // '(1½-2 recipes)' gave no share. STATED synthesized as V7's (the corpus
  // `raw:` writes only '(½ recipe' — 0184's 3 lines) on 0184's raw shape
  // over its child yield "MAKES ABOUT 1½ CUPS".
  group('v109 W7 a spaced mixed number and a range are written shares', () {
    const cup = [
      Amount(
        measure: Measure.volume,
        quantity: '1',
        unit: 'cup',
        primary: true,
      ),
    ];
    const yield = 'MAKES ABOUT 1½ CUPS';
    for (final (raw, writes, share) in const [
      // Base: writes false, share ⅔ (the amount's) — the three below.
      ('1 cup Sauce Base (1 ½-2 recipes; recipe follows)', true, null),
      ('1 cup Sauce Base (2 1/2-3 recipes; recipe follows)', true, null),
      ('1 cup Sauce Base (1 ½ to 2 recipes; recipe follows)', true, null),
      // The en dash range (ruled: a hyphen, an en dash or "to"); closer 1 D4.
      ('1 cup Sauce Base (1–2 recipes; recipe follows)', true, null),
      // v110 X5 (S7): a SPACED hyphen and a spaced en dash (the mutant
      // `[-–]` for `\s*[-–]\s*`: no share written, the amount's ⅔).
      ('1 cup Sauce Base (1 - 2 recipes; recipe follows)', true, null),
      ('1 cup Sauce Base (1 ½ – 2 recipes; recipe follows)', true, null),
      // v110 X5 (O6): a range ENDING in a spaced mixed number (the mutant
      // giving the second number one bare token: no share written).
      ('1 cup Sauce Base (1 to 1 ½ recipes; recipe follows)', true, null),
      ('1 cup Sauce Base (1-1 ½ recipes; recipe follows)', true, null),
      // The reader unchanged: a spaced mixed number alone reads 1.5.
      ('1 cup Sauce Base (1 ½ recipes; recipe follows)', true, 1.5),
      // A parenthetical with "to" that writes no number first: no share
      // written — the amount's ⅔ (base and tip).
      ('1 cup Sauce Base (up to 2 days; see recipe)', false, 2 / 3),
    ]) {
      test('"$raw" writes $writes; reads $share', () {
        expect(writesShare(raw), writes);
        expect(parseShare(raw, cup, yield), share);
      });
    }

    // closer 1 D1: COST at the transport's 1,000-character raw cap. STATED
    // synthesized (a cost shape no corpus line reaches) on 0184's reference
    // shape: a '1-' run that never reaches " recipe" after a number. With
    // '-' in both the token class and the range separator the run split at
    // every '-' — quadratic: 400 lines took ~5.6 s (1,000 chars ×100 1.5 s);
    // the range's first number without '-': ~0.05 s. The bound is ≥ 20×
    // the measured linear cost and ~5× under the quadratic one.
    test('COST: 400 cap-length "(1-1-…" lines read in linear time', () {
      final raw = '¼ cup Sauce Base (${'1-' * 477}1 x recipe; recipe follows)';
      expect(raw.length, lessThanOrEqualTo(1000));
      final watch = Stopwatch()..start();
      for (var i = 0; i < 400; i++) {
        expect(writesShare(raw), isFalse);
      }
      expect(watch.elapsedMilliseconds, lessThan(1000));
    });
  });

  // v128 (batch YL1, the yield label): the clause, the cookbook's words, the
  // unit and the whole count the label reads. Every text is a verbatim
  // corpus servings value unless its comment says synthesized.
  group('v128 YL1 the yield helpers', () {
    for (final (servings, words) in [
      // MOVED from apps/app nutrition_label_collapse_test.dart's
      // perBatchYieldLine table (its ten servings texts).
      ('MAKES 1 LOAF', '1 loaf'),
      ('MAKES ONE 9-INCH LOAF', 'one 9-inch loaf'),
      // Only the yield, up to its first comma.
      (
        'MAKES ABOUT ¼ CUP, ENOUGH TO DRESS 8 TO 10 CUPS LIGHTLY PACKED '
            'GREENS',
        'about ¼ cup',
      ),
      ('MAKES ENOUGH FOR ONE 9-INCH PIE', 'enough for one 9-inch pie'),
      // The first clause ends at a semicolon too.
      ('MAKES ABOUT 1½ CUPS; ENOUGH FOR 3 CUPS ICED COFFEE', 'about 1½ cups'),
      ('MAKES 1 TO 16 EGGS', '1 to 16 eggs'),
      // Synthesized (stated exception): the corpus writes these yields in
      // capitals; an editor-typed one is read the same way, and a trailing
      // parenthetical is kept as the cookbook printed it.
      ('Makes 1 loaf', '1 loaf'),
      ('MAKES 1 LOAF (ABOUT 2 POUNDS)', '1 loaf (about 2 pounds)'),
      // No yield (Latin Flan), or a serves count.
      (null, null),
      ('SERVES 4', null),
      // The owner gate's pin (2026-11-22): a yield printed in parentheses
      // AFTER a serves count is no yield clause — the clause must START
      // with MAKES (0805 fougasse; the corpus prints 21 such texts).
      ('SERVES 8 (MAKES 2 LOAVES)', null),
      // Added: the corpus's one mixed-case MAKES (0745 blueberry-pancakes).
      (
        'Makes about sixteen 4-inch pancakes; serves 4 to 6',
        'about sixteen 4-inch pancakes',
      ),
      ('MAKES ABOUT 2 POUNDS (4 CUPS)', 'about 2 pounds (4 cups)'),
    ]) {
      test('yieldWordsOf("$servings") is "$words"', () {
        expect(yieldWordsOf(servings), words);
        expect(yieldClauseOf(servings)?.substring(6).toLowerCase(), words);
      });
    }

    test('yieldClauseOf: up to the first comma or semicolon, trimmed', () {
      expect(
        yieldClauseOf('MAKES FOUR 9-INCH PIZZAS, SERVING 4 TO 6'),
        'MAKES FOUR 9-INCH PIZZAS',
      );
      expect(
        yieldClauseOf('MAKES ABOUT 1¾ CUPS BASE; ENOUGH FOR 7 QUARTS BROTH'),
        'MAKES ABOUT 1¾ CUPS BASE',
      );
      expect(yieldClauseOf('SERVES 4 TO 6'), isNull);
      // Synthesized (stated exception, a person's edit with a stray leading
      // space; the corpus prints none): the clause is trimmed before its
      // MAKES test.
      expect(yieldClauseOf(' MAKES 1 LOAF'), 'MAKES 1 LOAF');
    });

    for (final (servings, unit, whole) in [
      ('MAKES 1 LOAF', 'loaf', 1),
      ('MAKES 2 LOAVES', 'loaf', 2),
      ('MAKES TWO 9-INCH PIZZAS', 'pizza', 2),
      ('MAKES FOUR 15-INCH-LONG BAGUETTES', 'baguette', 4),
      ('MAKES ABOUT 9 CUPS', 'cup', 9),
      // '1-cup' is no word of the list; 'jars' is.
      ('MAKES FOUR 1-CUP JARS', 'jar', 4),
      ('MAKES ABOUT 2 POUNDS (4 CUPS)', 'pound', 2),
      // The owner gate's pin (2026-11-22, hand-edit verifier round 6): a
      // unit word inside a parenthesis is no bare token — "CUPS)" is not
      // "CUPS" (0393 the-best-gluten-free-pizza's flour-blend section).
      ('MAKES 42 OUNCES (ABOUT 9⅓ CUPS)', null, 42),
      // Not a whole count: a fraction, a range.
      ('MAKES ABOUT 1½ POUNDS', 'pound', null),
      ('MAKES 1½ CUPS', 'cup', null),
      ('MAKES 2½ TO 3 CUPS', 'cup', null),
      ('MAKES 1 TO 16 EGGS', null, null),
      ('MAKES 3 TO 4 WAFFLES', null, null),
      // 'quart' is no unit word: a quart is a batch.
      ('MAKES ABOUT 1 QUART', null, 1),
      ('MAKES ENOUGH FOR ONE 9-INCH PIE', null, 1),
      ('MAKES 1 OMELET', null, 1),
      ('MAKES FOUR 9-INCH PIZZAS, SERVING 4 TO 6', 'pizza', 4),
      ('SERVES 4 TO 6', null, null),
      (null, null, null),
      // Synthesized (stated exception, a person's edit; CRITIC F3): a count
      // word that is no number matches the MAKES pattern with no yield
      // count — null, never a throw.
      ('MAKES A LOAF', 'loaf', null),
    ]) {
      test('"$servings": unit $unit, whole count $whole', () {
        expect(yieldUnitOf(servings), unit);
        expect(wholeYieldCount(servings), whole);
      });
    }

    test('yieldUnitWords: the six units, singular to plural', () {
      expect(yieldUnitWords, {
        'loaf': 'loaves',
        'pizza': 'pizzas',
        'baguette': 'baguettes',
        'cup': 'cups',
        'jar': 'jars',
        'pound': 'pounds',
      });
    });
  });

  // v129 (batch M113, RULE A): a digit count continued as a hand-typed
  // fraction, range or decimal is no whole count ("MAKES 3 1/2 CUPS"); a
  // fraction followed directly by a hyphen is a SIZE and keeps the count
  // ("MAKES 4 1/2-CUP JARS" is four jars). parseYieldCount is unchanged.
  group('v129 M113 RULE A a typed fraction, range or decimal', () {
    // SYNTHESIZED (stated exception, N8): every row of this table is a
    // person's edit of a servings text — the corpus prints no ASCII fraction,
    // no en or em dash and no slash in any servings line. The table is the
    // M113 kit's hand_typed.tsv whole (278 rows); each want is the ruled
    // model's (kit servings_probe.tip.out, whole_new), and parseYieldCount's
    // (min, max) is the shipped value on the same text.
    test('the hand-typed table: wholeYieldCount and parseYieldCount', () {
      for (final (servings, whole, yieldCount) in <(String, int?, (int, int)?)>[
        // Each continuation form x a unit word / a non-unit noun / DOZEN x no
        // prefix / ABOUT / ENOUGH FOR; then the serves clauses and the specials.
        ('MAKES 3 1/2 CUPS', null, (3, 3)),
        ('MAKES 3 1/2 LOAVES', null, (3, 3)),
        ('MAKES 3 1/2 POUNDS', null, (3, 3)),
        ('MAKES 3 1/2 COOKIES', null, (3, 3)),
        ('MAKES 3 1/2 DOZEN COOKIES', null, (3, 3)),
        ('MAKES 3-1/2 CUPS', null, (3, 3)),
        ('MAKES 3-1/2 LOAVES', null, (3, 3)),
        ('MAKES 3-1/2 POUNDS', null, (3, 3)),
        ('MAKES 3-1/2 COOKIES', null, (3, 3)),
        ('MAKES 3-1/2 DOZEN COOKIES', null, (3, 3)),
        ('MAKES 3–1/2 CUPS', null, (3, 3)),
        ('MAKES 3–1/2 LOAVES', null, (3, 3)),
        ('MAKES 3–1/2 POUNDS', null, (3, 3)),
        ('MAKES 3–1/2 COOKIES', null, (3, 3)),
        ('MAKES 3–1/2 DOZEN COOKIES', null, (3, 3)),
        ('MAKES 2-3 CUPS', null, (2, 2)),
        ('MAKES 2-3 LOAVES', null, (2, 2)),
        ('MAKES 2-3 POUNDS', null, (2, 2)),
        ('MAKES 2-3 COOKIES', null, (2, 2)),
        ('MAKES 2-3 DOZEN COOKIES', null, (2, 2)),
        ('MAKES 2–3 CUPS', null, (2, 2)),
        ('MAKES 2–3 LOAVES', null, (2, 2)),
        ('MAKES 2–3 POUNDS', null, (2, 2)),
        ('MAKES 2–3 COOKIES', null, (2, 2)),
        ('MAKES 2–3 DOZEN COOKIES', null, (2, 2)),
        ('MAKES 1.5 CUPS', null, (1, 1)),
        ('MAKES 1.5 LOAVES', null, (1, 1)),
        ('MAKES 1.5 POUNDS', null, (1, 1)),
        ('MAKES 1.5 COOKIES', null, (1, 1)),
        ('MAKES 1.5 DOZEN COOKIES', null, (1, 1)),
        ('MAKES 1/2 CUPS', null, (1, 1)),
        ('MAKES 1/2 LOAVES', null, (1, 1)),
        ('MAKES 1/2 POUNDS', null, (1, 1)),
        ('MAKES 1/2 COOKIES', null, (1, 1)),
        ('MAKES 1/2 DOZEN COOKIES', null, (1, 1)),
        ('MAKES 3 CUPS', 3, (3, 3)),
        ('MAKES 3 LOAVES', 3, (3, 3)),
        ('MAKES 3 POUNDS', 3, (3, 3)),
        ('MAKES 3 COOKIES', 3, (3, 3)),
        ('MAKES 3 DOZEN COOKIES', 36, (36, 36)),
        ('MAKES 3½ CUPS', null, (4, 4)),
        ('MAKES 3½ LOAVES', null, (4, 4)),
        ('MAKES 3½ POUNDS', null, (4, 4)),
        ('MAKES 3½ COOKIES', null, (4, 4)),
        ('MAKES 3½ DOZEN COOKIES', null, (42, 42)),
        ('MAKES 2 TO 3 CUPS', null, (2, 3)),
        ('MAKES 2 TO 3 LOAVES', null, (2, 3)),
        ('MAKES 2 TO 3 POUNDS', null, (2, 3)),
        ('MAKES 2 TO 3 COOKIES', null, (2, 3)),
        ('MAKES 2 TO 3 DOZEN COOKIES', null, (24, 36)),
        ('MAKES ABOUT 3 1/2 CUPS', null, (3, 3)),
        ('MAKES ABOUT 3 1/2 LOAVES', null, (3, 3)),
        ('MAKES ABOUT 3 1/2 POUNDS', null, (3, 3)),
        ('MAKES ABOUT 3 1/2 COOKIES', null, (3, 3)),
        ('MAKES ABOUT 3 1/2 DOZEN COOKIES', null, (3, 3)),
        ('MAKES ABOUT 3-1/2 CUPS', null, (3, 3)),
        ('MAKES ABOUT 3-1/2 LOAVES', null, (3, 3)),
        ('MAKES ABOUT 3-1/2 POUNDS', null, (3, 3)),
        ('MAKES ABOUT 3-1/2 COOKIES', null, (3, 3)),
        ('MAKES ABOUT 3-1/2 DOZEN COOKIES', null, (3, 3)),
        ('MAKES ABOUT 3–1/2 CUPS', null, (3, 3)),
        ('MAKES ABOUT 3–1/2 LOAVES', null, (3, 3)),
        ('MAKES ABOUT 3–1/2 POUNDS', null, (3, 3)),
        ('MAKES ABOUT 3–1/2 COOKIES', null, (3, 3)),
        ('MAKES ABOUT 3–1/2 DOZEN COOKIES', null, (3, 3)),
        ('MAKES ABOUT 2-3 CUPS', null, (2, 2)),
        ('MAKES ABOUT 2-3 LOAVES', null, (2, 2)),
        ('MAKES ABOUT 2-3 POUNDS', null, (2, 2)),
        ('MAKES ABOUT 2-3 COOKIES', null, (2, 2)),
        ('MAKES ABOUT 2-3 DOZEN COOKIES', null, (2, 2)),
        ('MAKES ABOUT 2–3 CUPS', null, (2, 2)),
        ('MAKES ABOUT 2–3 LOAVES', null, (2, 2)),
        ('MAKES ABOUT 2–3 POUNDS', null, (2, 2)),
        ('MAKES ABOUT 2–3 COOKIES', null, (2, 2)),
        ('MAKES ABOUT 2–3 DOZEN COOKIES', null, (2, 2)),
        ('MAKES ABOUT 1.5 CUPS', null, (1, 1)),
        ('MAKES ABOUT 1.5 LOAVES', null, (1, 1)),
        ('MAKES ABOUT 1.5 POUNDS', null, (1, 1)),
        ('MAKES ABOUT 1.5 COOKIES', null, (1, 1)),
        ('MAKES ABOUT 1.5 DOZEN COOKIES', null, (1, 1)),
        ('MAKES ABOUT 1/2 CUPS', null, (1, 1)),
        ('MAKES ABOUT 1/2 LOAVES', null, (1, 1)),
        ('MAKES ABOUT 1/2 POUNDS', null, (1, 1)),
        ('MAKES ABOUT 1/2 COOKIES', null, (1, 1)),
        ('MAKES ABOUT 1/2 DOZEN COOKIES', null, (1, 1)),
        ('MAKES ABOUT 3 CUPS', 3, (3, 3)),
        ('MAKES ABOUT 3 LOAVES', 3, (3, 3)),
        ('MAKES ABOUT 3 POUNDS', 3, (3, 3)),
        ('MAKES ABOUT 3 COOKIES', 3, (3, 3)),
        ('MAKES ABOUT 3 DOZEN COOKIES', 36, (36, 36)),
        ('MAKES ABOUT 3½ CUPS', null, (4, 4)),
        ('MAKES ABOUT 3½ LOAVES', null, (4, 4)),
        ('MAKES ABOUT 3½ POUNDS', null, (4, 4)),
        ('MAKES ABOUT 3½ COOKIES', null, (4, 4)),
        ('MAKES ABOUT 3½ DOZEN COOKIES', null, (42, 42)),
        ('MAKES ABOUT 2 TO 3 CUPS', null, (2, 3)),
        ('MAKES ABOUT 2 TO 3 LOAVES', null, (2, 3)),
        ('MAKES ABOUT 2 TO 3 POUNDS', null, (2, 3)),
        ('MAKES ABOUT 2 TO 3 COOKIES', null, (2, 3)),
        ('MAKES ABOUT 2 TO 3 DOZEN COOKIES', null, (24, 36)),
        ('MAKES ENOUGH FOR 3 1/2 CUPS', null, (3, 3)),
        ('MAKES ENOUGH FOR 3 1/2 LOAVES', null, (3, 3)),
        ('MAKES ENOUGH FOR 3 1/2 POUNDS', null, (3, 3)),
        ('MAKES ENOUGH FOR 3 1/2 COOKIES', null, (3, 3)),
        ('MAKES ENOUGH FOR 3 1/2 DOZEN COOKIES', null, (3, 3)),
        ('MAKES ENOUGH FOR 3-1/2 CUPS', null, (3, 3)),
        ('MAKES ENOUGH FOR 3-1/2 LOAVES', null, (3, 3)),
        ('MAKES ENOUGH FOR 3-1/2 POUNDS', null, (3, 3)),
        ('MAKES ENOUGH FOR 3-1/2 COOKIES', null, (3, 3)),
        ('MAKES ENOUGH FOR 3-1/2 DOZEN COOKIES', null, (3, 3)),
        ('MAKES ENOUGH FOR 3–1/2 CUPS', null, (3, 3)),
        ('MAKES ENOUGH FOR 3–1/2 LOAVES', null, (3, 3)),
        ('MAKES ENOUGH FOR 3–1/2 POUNDS', null, (3, 3)),
        ('MAKES ENOUGH FOR 3–1/2 COOKIES', null, (3, 3)),
        ('MAKES ENOUGH FOR 3–1/2 DOZEN COOKIES', null, (3, 3)),
        ('MAKES ENOUGH FOR 2-3 CUPS', null, (2, 2)),
        ('MAKES ENOUGH FOR 2-3 LOAVES', null, (2, 2)),
        ('MAKES ENOUGH FOR 2-3 POUNDS', null, (2, 2)),
        ('MAKES ENOUGH FOR 2-3 COOKIES', null, (2, 2)),
        ('MAKES ENOUGH FOR 2-3 DOZEN COOKIES', null, (2, 2)),
        ('MAKES ENOUGH FOR 2–3 CUPS', null, (2, 2)),
        ('MAKES ENOUGH FOR 2–3 LOAVES', null, (2, 2)),
        ('MAKES ENOUGH FOR 2–3 POUNDS', null, (2, 2)),
        ('MAKES ENOUGH FOR 2–3 COOKIES', null, (2, 2)),
        ('MAKES ENOUGH FOR 2–3 DOZEN COOKIES', null, (2, 2)),
        ('MAKES ENOUGH FOR 1.5 CUPS', null, (1, 1)),
        ('MAKES ENOUGH FOR 1.5 LOAVES', null, (1, 1)),
        ('MAKES ENOUGH FOR 1.5 POUNDS', null, (1, 1)),
        ('MAKES ENOUGH FOR 1.5 COOKIES', null, (1, 1)),
        ('MAKES ENOUGH FOR 1.5 DOZEN COOKIES', null, (1, 1)),
        ('MAKES ENOUGH FOR 1/2 CUPS', null, (1, 1)),
        ('MAKES ENOUGH FOR 1/2 LOAVES', null, (1, 1)),
        ('MAKES ENOUGH FOR 1/2 POUNDS', null, (1, 1)),
        ('MAKES ENOUGH FOR 1/2 COOKIES', null, (1, 1)),
        ('MAKES ENOUGH FOR 1/2 DOZEN COOKIES', null, (1, 1)),
        ('MAKES ENOUGH FOR 3 CUPS', 3, (3, 3)),
        ('MAKES ENOUGH FOR 3 LOAVES', 3, (3, 3)),
        ('MAKES ENOUGH FOR 3 POUNDS', 3, (3, 3)),
        ('MAKES ENOUGH FOR 3 COOKIES', 3, (3, 3)),
        ('MAKES ENOUGH FOR 3 DOZEN COOKIES', 36, (36, 36)),
        ('MAKES ENOUGH FOR 3½ CUPS', null, (4, 4)),
        ('MAKES ENOUGH FOR 3½ LOAVES', null, (4, 4)),
        ('MAKES ENOUGH FOR 3½ POUNDS', null, (4, 4)),
        ('MAKES ENOUGH FOR 3½ COOKIES', null, (4, 4)),
        ('MAKES ENOUGH FOR 3½ DOZEN COOKIES', null, (42, 42)),
        ('MAKES ENOUGH FOR 2 TO 3 CUPS', null, (2, 3)),
        ('MAKES ENOUGH FOR 2 TO 3 LOAVES', null, (2, 3)),
        ('MAKES ENOUGH FOR 2 TO 3 POUNDS', null, (2, 3)),
        ('MAKES ENOUGH FOR 2 TO 3 COOKIES', null, (2, 3)),
        ('MAKES ENOUGH FOR 2 TO 3 DOZEN COOKIES', null, (24, 36)),
        ('MAKES 3 1/2 CUPS, SERVING 4', null, (3, 3)),
        ('MAKES 3 1/2 CUPS; SERVES 4 TO 6', null, (3, 3)),
        ('makes 3 1/2 cups', null, (3, 3)),
        ('MAKES 3-1/2 CUPS, SERVING 4', null, (3, 3)),
        ('MAKES 3-1/2 CUPS; SERVES 4 TO 6', null, (3, 3)),
        ('makes 3-1/2 cups', null, (3, 3)),
        ('MAKES 3–1/2 CUPS, SERVING 4', null, (3, 3)),
        ('MAKES 3–1/2 CUPS; SERVES 4 TO 6', null, (3, 3)),
        ('makes 3–1/2 cups', null, (3, 3)),
        ('MAKES 2-3 CUPS, SERVING 4', null, (2, 2)),
        ('MAKES 2-3 CUPS; SERVES 4 TO 6', null, (2, 2)),
        ('makes 2-3 cups', null, (2, 2)),
        ('MAKES 2–3 CUPS, SERVING 4', null, (2, 2)),
        ('MAKES 2–3 CUPS; SERVES 4 TO 6', null, (2, 2)),
        ('makes 2–3 cups', null, (2, 2)),
        ('MAKES 1.5 CUPS, SERVING 4', null, (1, 1)),
        ('MAKES 1.5 CUPS; SERVES 4 TO 6', null, (1, 1)),
        ('makes 1.5 cups', null, (1, 1)),
        ('MAKES 1/2 CUPS, SERVING 4', null, (1, 1)),
        ('MAKES 1/2 CUPS; SERVES 4 TO 6', null, (1, 1)),
        ('makes 1/2 cups', null, (1, 1)),
        ('MAKES 3 CUPS, SERVING 4', 3, (3, 3)),
        ('MAKES 3 CUPS; SERVES 4 TO 6', 3, (3, 3)),
        ('makes 3 cups', 3, (3, 3)),
        ('MAKES 3½ CUPS, SERVING 4', null, (4, 4)),
        ('MAKES 3½ CUPS; SERVES 4 TO 6', null, (4, 4)),
        ('makes 3½ cups', null, (4, 4)),
        ('MAKES 2 TO 3 CUPS, SERVING 4', null, (2, 3)),
        ('MAKES 2 TO 3 CUPS; SERVES 4 TO 6', null, (2, 3)),
        ('makes 2 to 3 cups', null, (2, 3)),
        // The specials.
        ('MAKES 1 LOAF', 1, (1, 1)),
        ('MAKES 1.5 LOAVES', null, (1, 1)),
        ('MAKES 1 1/2 LOAVES', null, (1, 1)),
        ('MAKES 2 9.5-INCH PIES', 2, (2, 2)),
        ('MAKES 2 9.5-INCH PIZZAS', 2, (2, 2)),
        ('MAKES 1 1/2-POUND LOAF', 1, (1, 1)),
        ('MAKES 1 1½-POUND LOAF', 1, (1, 1)),
        ('MAKES ONE 1½-POUND LOAF', 1, (1, 1)),
        ('MAKES ONE 1/2-CUP JAR', 1, (1, 1)),
        ('MAKES TWO 1/2-CUP JARS', 2, (2, 2)),
        ('MAKES 4 1/2-CUP JARS', 4, (4, 4)),
        ('MAKES 4 1-CUP JARS', 4, (4, 4)),
        ('MAKES 24 2-INCH COOKIES', 24, (24, 24)),
        ('MAKES 2 9-INCH PIZZAS', 2, (2, 2)),
        ('MAKES 1 9-INCH LOAF', 1, (1, 1)),
        ('MAKES 3 1/2 DOZEN COOKIES', null, (3, 3)),
        ('MAKES 2 - 3 CUPS', null, (2, 2)),
        ('MAKES 2—3 CUPS', null, (2, 2)),
        ('MAKES 3 1 / 2 CUPS', null, (3, 3)),
        ('MAKES 3 ½ CUPS', null, (3, 3)),
        ('MAKES 2.5 CUPS', null, (2, 2)),
        ('MAKES 2. CUPS', 2, (2, 2)),
        ('MAKES 2/ CUPS', 2, (2, 2)),
        ('MAKES 2- CUPS', 2, (2, 2)),
        ('MAKES 10-12 CUPS', null, (10, 10)),
        ('MAKES 2,5 CUPS', 2, (2, 2)),
        ('MAKES 3 1/2 CUPS (ABOUT 2 POUNDS)', null, (3, 3)),
        ('MAKES 3 CUPS (1/2 POUND)', 3, (3, 3)),
        ('MAKES 2 LOAVES, 1.5 POUNDS EACH', 2, (2, 2)),
        ('MAKES TWO-3 CUPS', 2, (2, 2)),
        ('MAKES 3 DOZEN 1/2-OUNCE TRUFFLES', 36, (36, 36)),
        ('MAKES 1/2 CUP', null, (1, 1)),
        // The forms the orchestrator's Q1 ruling widens RULE A to.
        ('MAKES 2 -3 CUPS', null, (2, 2)),
        ('MAKES 2- 3 CUPS', null, (2, 2)),
        ('MAKES 2 – 3 CUPS', null, (2, 2)),
        ('MAKES 2 – 3 LOAVES', null, (2, 2)),
        ('MAKES 2—3 LOAVES', null, (2, 2)),
        ('MAKES 2 — 3 CUPS', null, (2, 2)),
        ('MAKES 2 —3 CUPS', null, (2, 2)),
        ('MAKES 2— 3 CUPS', null, (2, 2)),
        ('MAKES 3 - 1/2 CUPS', null, (3, 3)),
        ('MAKES 1 / 2 CUP', null, (1, 1)),
        ('MAKES 1/ 2 CUP', null, (1, 1)),
        ('MAKES 1 /2 CUP', null, (1, 1)),
        ('MAKES 3 1/ 2 CUPS', null, (3, 3)),
        ('MAKES 3 1 /2 CUPS', null, (3, 3)),
        ('MAKES 3 ¼ CUPS', null, (3, 3)),
        ('MAKES 3 ½ LOAVES', null, (3, 3)),
        ('MAKES 3 ¾ CUPS', null, (3, 3)),
        ('MAKES 3 ⅓ CUPS', null, (3, 3)),
        ('MAKES 3 ⅔ CUPS', null, (3, 3)),
        ('MAKES 3 ⅕ CUPS', null, (3, 3)),
        ('MAKES 3 ⅖ CUPS', null, (3, 3)),
        ('MAKES 3 ⅗ CUPS', null, (3, 3)),
        ('MAKES 3 ⅘ CUPS', null, (3, 3)),
        ('MAKES 3 ⅙ CUPS', null, (3, 3)),
        ('MAKES 3 ⅚ CUPS', null, (3, 3)),
        ('MAKES 3 ⅐ CUPS', null, (3, 3)),
        ('MAKES 3 ⅛ CUPS', null, (3, 3)),
        ('MAKES 3 ⅜ CUPS', null, (3, 3)),
        ('MAKES 3 ⅝ CUPS', null, (3, 3)),
        ('MAKES 3 ⅞ CUPS', null, (3, 3)),
        ('MAKES 3 ⅑ CUPS', null, (3, 3)),
        ('MAKES 3 ⅒ CUPS', null, (3, 3)),
        ('MAKES 3 ½ COOKIES', null, (3, 3)),
        ('MAKES 3 ½ DOZEN COOKIES', null, (3, 3)),
        ('MAKES 2 - 3 COOKIES', null, (2, 2)),
        ('MAKES 2 - 3 DOZEN COOKIES', null, (2, 2)),
        ('MAKES ABOUT 2 - 3 CUPS', null, (2, 2)),
        ('MAKES ABOUT 3 ½ CUPS', null, (3, 3)),
        ('MAKES ABOUT 3 1 / 2 CUPS', null, (3, 3)),
        ('MAKES ENOUGH FOR 2 — 3 LOAVES', null, (2, 2)),
        ('MAKES ENOUGH FOR 3 ½ CUPS', null, (3, 3)),
        ('MAKES 2 - 3 CUPS, SERVING 4', null, (2, 2)),
        ('MAKES 3 ½ CUPS; SERVES 4 TO 6', null, (3, 3)),
        ('MAKES 3 1 / 2 CUPS, SERVING 4', null, (3, 3)),
        ('makes 2 — 3 cups', null, (2, 2)),
        ('makes 3 ½ cups', null, (3, 3)),
        ('MAKES 2 - CUPS', 2, (2, 2)),
        ('MAKES 2 / CUPS', 2, (2, 2)),
        // Q2's SIZE EXEMPTIONS: a fraction directly followed by a hyphen is a
        // size and keeps the count.
        ('MAKES 2 ½-CUP JARS', 2, (2, 2)),
        ('MAKES 4 ⅓-CUP JARS', 4, (4, 4)),
        ('MAKES 1 ½-POUND LOAF', 1, (1, 1)),
        ('MAKES 24 ½-INCH-THICK COOKIES', 24, (24, 24)),
        ('MAKES 6 1/2-CUP RAMEKINS', 6, (6, 6)),
        ('MAKES 2 1 1/2-POUND LOAVES', 2, (2, 2)),
        ('MAKES 4 1 / 2-CUP JARS', 4, (4, 4)),
        ('MAKES ABOUT 4 1/2-CUP JARS', 4, (4, 4)),
        ('MAKES ENOUGH FOR 6 1/2-CUP RAMEKINS', 6, (6, 6)),
        ('MAKES 3 DOZEN ½-OUNCE TRUFFLES', 36, (36, 36)),
        ('MAKES 2 DOZEN 1 1/2-INCH COOKIES', 24, (24, 24)),
        ('MAKES 4 1/2-CUP JARS, SERVING 8', 4, (4, 4)),
        ('MAKES 4 1/2-CUP JARS; SERVES 8', 4, (4, 4)),
        ('makes 4 1/2-cup jars', 4, (4, 4)),
        // The rows that kill the ruled pattern's mutants (kit/rule_a_mutants).
        ('MAKES 2 12 INCH PIZZAS', 2, (2, 2)),
        ('MAKES 24 1/16-OUNCE TRUFFLES', 24, (24, 24)),
        ('MAKES 3 DOZEN 1/2 OUNCE TRUFFLES', 36, (36, 36)),
        // Leading whitespace: the count's end indexes the TRIMMED text.
        ('  MAKES 3 1/2 CUPS', null, (3, 3)),
      ]) {
        expect(wholeYieldCount(servings), whole, reason: servings);
        final p = parseYieldCount(servings);
        expect(p == null ? null : (p.min, p.max), yieldCount, reason: servings);
      }
    });

    // Q6 (the owner gate's ruling, 2026-11-23): a dash before a VULGAR
    // fraction continues the count as a dash before a digit does — "2-½" is
    // what autocorrect makes of "2-1/2", and read as a whole 2 its label
    // would say "Per cup · makes 2-½ cups" over half the batch. SYNTHESIZED
    // (the stated exception above: a person's servings edit). The 18
    // characters are spelled here, never read from the lib's own list.
    test('a dash before a vulgar fraction is no whole count', () {
      for (final (servings, yieldCount) in <(String, (int, int))>[
        ('MAKES 2-½ CUPS', (2, 2)),
        ('MAKES 1-½ CUPS', (1, 1)),
        ('MAKES 2 - ½ CUPS', (2, 2)),
        ('MAKES 2–½ CUPS', (2, 2)),
        ('MAKES 2—¾ CUPS', (2, 2)),
        ('MAKES 2 — ⅓ LOAVES', (2, 2)),
        ('MAKES 3-½ DOZEN COOKIES', (3, 3)),
        ('MAKES 3-½ COOKIES', (3, 3)),
        ('MAKES ABOUT 2-½ CUPS', (2, 2)),
        ('MAKES ENOUGH FOR 2-½ POUNDS', (2, 2)),
        ('makes 2-½ cups', (2, 2)),
        ('MAKES 2-½ CUPS; SERVES 4', (2, 2)),
        // No size exemption behind a dash, as "MAKES 4-1/2-CUP JARS".
        ('MAKES 2-½-CUP JARS', (2, 2)),
      ]) {
        expect(wholeYieldCount(servings), isNull, reason: servings);
        final p = parseYieldCount(servings);
        expect(p == null ? null : (p.min, p.max), yieldCount, reason: servings);
      }
      const vulgar = '¼½¾⅓⅔⅕⅖⅗⅘⅙⅚⅐⅛⅜⅝⅞⅑⅒';
      expect(vulgar.length, 18);
      for (final c in vulgar.split('')) {
        expect(wholeYieldCount('MAKES 2-$c CUPS'), isNull, reason: c);
        expect(wholeYieldCount('MAKES 2 – $c CUPS'), isNull, reason: c);
      }
      // What the dash arm still does not read: a mark with nothing after
      // it, a count WORD, and the two characters that are no dash (U+2011,
      // U+2212) — each keeps its count.
      for (final servings in [
        'MAKES 2- CUPS',
        'MAKES TWO-½ CUPS',
        'MAKES 2\u2011½ CUPS',
        'MAKES 2\u2212½ CUPS',
      ]) {
        expect(wholeYieldCount(servings), 2, reason: servings);
      }
    });

    // N6, the null case on REAL text: the corpus look-alikes (a count, then a
    // size, a dash or a parenthesis), each verbatim, each keeping its count.
    for (final (file, servings, whole) in [
      ('0828-gingersnaps', 'MAKES 80 1½-INCH COOKIES', 80),
      ('0382-one-hour-pizza', 'MAKES TWO 11½-INCH PIZZAS', 2),
      ('0753-classic-banana-bread', 'MAKES ONE 9-INCH LOAF', 1),
      ('0777-classic-strawberry-jam', 'MAKES FOUR 1-CUP JARS', 4),
      (
        '0793-authentic-baguettes-at-home',
        'MAKES FOUR 15-INCH-LONG BAGUETTES',
        4,
      ),
      ('0845-chewy-brownies', 'MAKES 2 DOZEN 2-INCH BROWNIES', 24),
      (
        '0972-basic-double-crust-pie-dough',
        'MAKES ENOUGH FOR ONE 9-INCH PIE',
        1,
      ),
      ('0751-yeasted-waffles', 'SERVES 4 (MAKES SIX 7-INCH WAFFLES)', 6),
      ('0861-lemon-pound-cake', 'MAKES ONE 8-INCH LOAF, SERVING 8', 1),
      // A subsection's servings text (as shipped: TWENTY is the count word).
      (
        '0482-tinga-de-pollo-shredded-chicken-tacos',
        'MAKES ABOUT TWENTY-TWO 5-INCH TORTILLAS',
        20,
      ),
      // The count at the TEXT'S END (0728 and 0730 print "MAKES 4").
      ('0675-southern-corn-fritters', 'MAKES 12', 12),
      ('0728-poached-eggs', 'MAKES 4', 4),
      // A PARENTHESIZED size: no "(" leads a continuation.
      (
        '0746-lemon-ricotta-pancakes',
        'MAKES 12 (4-INCH) PANCAKES; SERVES 3 TO 4',
        12,
      ),
    ]) {
      test('$file "$servings": whole count $whole', () {
        expect(wholeYieldCount(servings), whole);
      });
    }

    // SYNTHESIZED look-alikes (stated exception, N8: the corpus prints no such
    // form; each follows the corpus's size form "FOUR 1-CUP JARS").
    test('synthesized look-alikes keep their count', () {
      for (final (servings, whole) in [
        ('MAKES 24 2-INCH COOKIES', 24),
        ('MAKES 2 9.5-INCH PIES', 2),
        ('MAKES 2- CUPS', 2),
        ('MAKES ONE 1/2-CUP JAR', 1),
        ('MAKES 1 1½-POUND LOAF', 1),
        ('MAKES 3 CUPS (1/2 POUND)', 3),
        ('MAKES 2 12 INCH PIZZAS', 2),
        ('MAKES 24 1/16-OUNCE TRUFFLES', 24),
        // The count's end is read before DOZEN.
        ('MAKES 3 DOZEN 1/2 OUNCE TRUFFLES', 36),
        ('MAKES 2 LOAVES, 1.5 POUNDS EACH', 2),
        // The digits test: a count WORD is never read.
        ('MAKES TWO-3 CUPS', 2),
        // A size (the hyphenless row above tells the DOZEN guard apart).
        ('MAKES 3 DOZEN 1/2-OUNCE TRUFFLES', 36),
        // Controls.
        ('MAKES 3 CUPS', 3),
        ('MAKES 3 DOZEN COOKIES', 36),
      ]) {
        expect(wholeYieldCount(servings), whole, reason: servings);
      }
    });
  });

  // v153 (links): a yield printed with no MAKES reads as one, unless the
  // ingredient parser reads its first clause as a measure (a batch). The
  // strings are the 2026-12-17 test recipes' servings values (ChefSteps,
  // Lagerstrom), quoted; "3 dozen cookies" is the batch brief's own.
  group('v153 a yield with no MAKES', () {
    test('a count reads as the MAKES clause; never a serves count', () {
      for (final (text, count) in [
        ('About 20 cookies', 20),
        ('6 rolls', 6),
        ('3 dozen cookies', 36),
        ('4 pizzas', 4),
        ('About 36 dumpling wrappers', 36),
        (
          'About 20 doughnuts, 20 doughnut holes, and enough scrap for a '
              'li’l loaf of monkey bread!',
          20,
        ),
        ('1 (9-inch) loaf', 1),
      ]) {
        expectYield(text, count, count);
        expectNoServes(text);
      }
    });

    test('a measure is no count', () {
      for (final text in [
        '2.5 L',
        '400 g',
        '2 1/2 cups (around 685 g)',
        'About a quart of sauce',
        'About 3 cups',
      ]) {
        expect(parseYieldCount(text), isNull, reason: text);
        expectNoServes(text);
      }
      // Only the first clause is read: ChefSteps' ranch dressing and dill
      // pickle chips print a measure, then servings (v153 gate, mut_engine).
      for (final text in ['1 cup; 6 to 8 servings', '1 pint; 8 servings']) {
        expect(parseYieldCount(text), isNull, reason: text);
      }
      // The MAKES clause is read first, as before.
      expectYield('MAKES 2 LOAVES', 2, 2);
    });
  });

  // v154 S1: the count after "for", read when nothing else gives one. The
  // strings are servings values of the 2026-12-18 exam (ChefSteps), of
  // Dessert Person and of What's for Dessert, quoted; the measure, fraction
  // and time cases are SYNTHESIZED (no corpus text prints a measure or a
  // time after "for" with no count before it).
  group('v154 a count after "for"', () {
    test('reads the count after "for"; never a serves count', () {
      for (final (text, count) in [
        ('Party for 2', 2),
        ('About 200 g (3/4 cup) pumpkin syrup (enough for 5 lattes)', 5),
        ('Makes enough dough for 12 large buns or 2 babkas', 12),
      ]) {
        expectYield(text, count, count);
        expectNoServes(text);
        // No whole yield: a child's share never reads it.
        expect(wholeYieldCount(text), isNull, reason: text);
      }
    });

    test('a size, a measure or a time after "for" is no count', () {
      for (final text in [
        'Makes enough pastry for two 10-inch crusts',
        'Sauce, enough for 3 cups of pasta', // SYNTHESIZED negative path
        'Rub for 2 1/2 pounds ribs', // SYNTHESIZED negative path
        '1 quart (keeps for 2 weeks)', // SYNTHESIZED negative path
        'Brine for 2.5 hours', // SYNTHESIZED negative path
      ]) {
        expect(parseYieldCount(text), isNull, reason: text);
      }
      // A MAKES count is read first, as before. The meringue prints no
      // MAKES count: its 1 is the "for" count (no yield before v154), and it
      // is still no whole yield.
      expectYield(
        'MAKES ENOUGH FOR 9 SHORTCAKES OR ONE 13 × 9-INCH COBBLER',
        9,
        9,
      );
      const meringue =
          'MAKES ENOUGH MERINGUE FOR 1 PAVLOVA OR 16 LARGE MERINGUE COOKIES';
      expectYield(meringue, 1, 1);
      expect(wholeYieldCount(meringue), isNull);
    });
  });
}
