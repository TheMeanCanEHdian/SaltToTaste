/// Validates [parseIngredientLine] against the real ATK extraction corpus:
/// every ingredient line's `raw` is re-parsed and compared with the stored
/// extraction (which the reviewed Python extractor produced), measuring
/// agreement on the primary amount, the full amounts list, item, and prep.
library;

import 'package:salt_shared/salt_shared.dart';
import 'package:test/test.dart';

import 'corpus.dart';

/// One corpus ingredient line paired with its stored extraction.
class _CorpusLine {
  _CorpusLine(this.file, this.stored);

  final String file;
  final IngredientLine stored;
}

/// Every ingredient line in the corpus — top-level groups plus subsection
/// sub-recipes (both carry the same extraction shape).
List<_CorpusLine> _allCorpusLines() {
  final decode = decodeCorpus();
  expect(decode.failures, isEmpty, reason: 'corpus must decode cleanly');
  final lines = <_CorpusLine>[];
  for (final entry in decode.results.entries) {
    final recipe = entry.value.recipe;
    final groups = [
      ...recipe.ingredients,
      for (final subsection in recipe.subsections) ...?subsection.ingredients,
    ];
    for (final group in groups) {
      for (final item in group.items) {
        lines.add(_CorpusLine(entry.key, item));
      }
    }
  }
  return lines;
}

/// Comparable projection of one amount.
String _amountKey(Amount a) =>
    '${a.measure.name}|${a.quantity}|${a.unit}|${a.approximate}|${a.primary}';

String? _primaryKey(List<Amount> amounts) {
  for (final a in amounts) {
    if (a.primary) return '${a.measure.name}|${a.quantity}|${a.unit}';
  }
  return null;
}

String _amountsKey(List<Amount> amounts) => amounts.map(_amountKey).join(' + ');

void main() {
  group('parseIngredientLine corpus agreement', skip: skipIfNoCorpus, () {
    test('agrees with the stored extraction across all corpus lines', () {
      final lines = _allCorpusLines();
      // 13,615 top-level lines + subsection sub-recipe lines.
      expect(lines.length, greaterThan(16000));

      var primaryAgree = 0;
      var amountsAgree = 0;
      var itemAgree = 0;
      var prepAgree = 0;
      var disagreeingLines = 0;
      var disagreeingFlagged = 0;
      var knownCorpusMisparses = 0;
      final examples = <String>[];

      for (final line in lines) {
        final stored = line.stored;
        final got = parseIngredientLine(stored.raw);

        final primaryOk =
            _primaryKey(got.amounts) == _primaryKey(stored.amounts);
        final amountsOk =
            _amountsKey(got.amounts) == _amountsKey(stored.amounts);
        final itemOk = got.item == stored.item;
        final prepOk = got.prep == stored.prep;

        if (primaryOk) primaryAgree++;
        if (amountsOk) amountsAgree++;
        if (itemOk) itemAgree++;
        if (prepOk) prepAgree++;

        if (!(amountsOk && itemOk && prepOk)) {
          // The extractor that produced the corpus could not match
          // multi-word units, so the champagne-cocktail `fluid ounce` lines
          // are stored misparsed (count primary, unit glued to the item).
          // parseIngredientLine now reads them correctly, so they disagree
          // by design — counted separately and pinned to exactly the known
          // set below, and kept out of the flagged-ratio gate (which
          // measures whether hand-edited review-queue shapes still get
          // routed to review, not deliberate improvements).
          if (stored.raw.toLowerCase().contains('fluid ounce')) {
            knownCorpusMisparses++;
            continue;
          }
          disagreeingLines++;
          // Nearly every disagreement is a line the human review queue
          // hand-edited; the confidence flag should have routed it there.
          if (got.confidence != ParseConfidence.parsed) disagreeingFlagged++;
          if (examples.length < 10) {
            examples.add(
              '[${line.file}] ${stored.raw}\n'
              '    want amounts=${_amountsKey(stored.amounts)} '
              'item=${stored.item} prep=${stored.prep}\n'
              '    got  amounts=${_amountsKey(got.amounts)} '
              'item=${got.item} prep=${got.prep} '
              '(${got.confidence.name})',
            );
          }
        }
      }

      // The corpus has exactly seven `fluid ounce` lines (all in
      // 1155-champagne-cocktail.yaml), every one stored misparsed; a change
      // here means either the corpus moved or the carve-out leaks.
      expect(
        knownCorpusMisparses,
        7,
        reason: 'known corpus fluid-ounce misparses drifted',
      );

      final total = lines.length;
      String pct(int n) => (n / total * 100).toStringAsFixed(2);
      // One-line summary so a regression is diagnosable from the test log.
      print(
        'ingredient parser agreement over $total corpus lines: '
        'primary ${pct(primaryAgree)}% | amounts ${pct(amountsAgree)}% | '
        'item ${pct(itemAgree)}% | prep ${pct(prepAgree)}% | '
        'disagreements flagged check/none: '
        '$disagreeingFlagged/$disagreeingLines '
        '(+$knownCorpusMisparses known corpus misparses)',
      );
      if (examples.isNotEmpty) {
        print('top disagreements:\n  ${examples.join('\n  ')}');
      }

      // Hard floors, one point below the measured rates (2026-07-15):
      // primary 99.76%, amounts 99.76%, item 99.09%, prep 99.35% (the
      // seven known fluid-ounce misparses count against agreement but are
      // pinned above). The remaining disagreements are hand edits from the
      // extraction's human review queue (`or` alternatives, leading-verb
      // preps, parenthetical moves), not parser regressions.
      expect(
        primaryAgree / total,
        greaterThanOrEqualTo(0.988),
        reason: 'primary amount agreement regressed',
      );
      expect(
        amountsAgree / total,
        greaterThanOrEqualTo(0.988),
        reason: 'full amounts-list agreement regressed',
      );
      expect(
        itemAgree / total,
        greaterThanOrEqualTo(0.981),
        reason: 'item agreement regressed',
      );
      expect(
        prepAgree / total,
        greaterThanOrEqualTo(0.983),
        reason: 'prep agreement regressed',
      );

      // The confidence flag must keep routing the hand-edited shapes to
      // review: measured 98.6% of disagreeing lines flagged (2026-07-15).
      expect(
        disagreeingFlagged / disagreeingLines,
        greaterThanOrEqualTo(0.95),
        reason: 'disagreeing lines are no longer flagged check/none',
      );
    });
  });

  group('parseIngredientLine on real corpus lines', skip: skipIfNoCorpus, () {
    // All raw lines below are from 0857-rich-chocolate-bundt-cake.yaml.
    test('dual-amount flour line: volume primary + weight equivalent', () {
      final parsed = parseIngredientLine(
        '1¾ cups (8¾ ounces) unbleached all-purpose flour',
      );
      expect(parsed.amounts, hasLength(2));
      final primary = parsed.amounts.first;
      expect(primary.measure, Measure.volume);
      expect(primary.quantity, '1 3/4');
      expect(primary.unit, 'cup');
      expect(primary.approximate, isFalse);
      expect(primary.primary, isTrue);
      final equivalent = parsed.amounts.last;
      expect(equivalent.measure, Measure.weight);
      expect(equivalent.quantity, '8 3/4');
      expect(equivalent.unit, 'ounce');
      expect(equivalent.approximate, isFalse);
      expect(equivalent.primary, isFalse);
      expect(parsed.item, 'unbleached all-purpose flour');
      expect(parsed.prep, isNull);
      expect(parsed.confidence, ParseConfidence.parsed);
    });

    test(
      'butter line: stick parenthetical stays on item, prep after comma',
      () {
        final parsed = parseIngredientLine(
          '12 tablespoons (1½ sticks) unsalted butter, softened, '
          'plus 1 tablespoon, melted, for the pan',
        );
        expect(parsed.amounts, hasLength(1));
        final amount = parsed.amounts.single;
        expect(amount.measure, Measure.volume);
        expect(amount.quantity, '12');
        expect(amount.unit, 'tablespoon');
        expect(amount.primary, isTrue);
        // `(1½ sticks)` is a size note, not a weight/volume equivalent — it
        // stays on the item, fractions normalized to ASCII.
        expect(parsed.item, '(1 1/2 sticks) unsalted butter');
        expect(parsed.prep, 'softened, plus 1 tablespoon, melted, for the pan');
        expect(parsed.confidence, ParseConfidence.parsed);
      },
    );

    test('eggs line: count amount with null unit', () {
      final parsed = parseIngredientLine('5 large eggs, at room temperature');
      expect(parsed.amounts, hasLength(1));
      final amount = parsed.amounts.single;
      expect(amount.measure, Measure.count);
      expect(amount.quantity, '5');
      expect(amount.unit, isNull);
      expect(amount.primary, isTrue);
      expect(parsed.item, 'large eggs');
      expect(parsed.prep, 'at room temperature');
      expect(parsed.confidence, ParseConfidence.parsed);
    });

    test(
      'amount-less line: empty amounts, trailing "for ..." clause is prep',
      () {
        final parsed = parseIngredientLine('Confectioners’ sugar, for dusting');
        expect(parsed.amounts, isEmpty);
        expect(parsed.item, 'Confectioners’ sugar');
        expect(parsed.prep, 'for dusting');
        expect(parsed.confidence, ParseConfidence.none);
      },
    );

    test('unit-only pinch line: count amount with empty-string quantity', () {
      // e.g. 0022-broccoli-cheese-soup.yaml
      final parsed = parseIngredientLine('Pinch cayenne pepper');
      expect(parsed.amounts, hasLength(1));
      final amount = parsed.amounts.single;
      expect(amount.measure, Measure.count);
      // The YAML codec's convention for v1 `quantity: null` unit-only lines.
      expect(amount.quantity, '');
      expect(amount.unit, 'pinch');
      expect(amount.primary, isTrue);
      expect(parsed.item, 'cayenne pepper');
      expect(parsed.prep, isNull);
      expect(parsed.confidence, ParseConfidence.parsed);
    });

    test('package-size line: leading parenthetical flags check', () {
      // 0089-braised-oxtails-with-white-beans-tomatoes-and-aleppo-pepper.yaml
      final parsed = parseIngredientLine(
        '1 (28-ounce) can whole peeled tomatoes',
      );
      expect(parsed.amounts, hasLength(1));
      final amount = parsed.amounts.single;
      expect(amount.measure, Measure.count);
      expect(amount.quantity, '1');
      expect(amount.unit, 'can');
      expect(parsed.item, '(28-ounce) whole peeled tomatoes');
      expect(parsed.prep, isNull);
      expect(parsed.confidence, ParseConfidence.check);
    });

    test('about-marked same-measure parenthetical folds into the primary', () {
      // 0044-mediterranean-chopped-salad.yaml — the parenthetical is a
      // yield restatement, not a conversion; it marks the pint approximate
      // instead of adding a second volume amount.
      final parsed = parseIngredientLine(
        '1 pint grape tomatoes, quartered (about 1½ cups)',
      );
      expect(parsed.amounts, hasLength(1));
      final amount = parsed.amounts.single;
      expect(amount.measure, Measure.volume);
      expect(amount.quantity, '1');
      expect(amount.unit, 'pint');
      expect(amount.approximate, isTrue);
      expect(amount.primary, isTrue);
      expect(parsed.item, 'grape tomatoes');
      expect(parsed.prep, 'quartered');
      expect(parsed.confidence, ParseConfidence.parsed);
    });

    test('corpus fluid-ounce line: multi-word unit parses as volume', () {
      // 1155-champagne-cocktail.yaml — stored misparsed in the corpus (the
      // extractor matched single-token units only); parsed correctly here.
      final parsed = parseIngredientLine(
        '5½ fluid ounces (½ cup plus 3 tablespoons) champagne, chilled',
      );
      expect(parsed.amounts, hasLength(1));
      final amount = parsed.amounts.single;
      expect(amount.measure, Measure.volume);
      expect(amount.quantity, '5 1/2');
      expect(amount.unit, 'fluid ounce');
      expect(amount.primary, isTrue);
      // `plus` breaks the equivalent shape, so the parenthetical stays on
      // the item rather than becoming a secondary amount.
      expect(parsed.item, '(1/2 cup plus 3 tablespoons) champagne');
      expect(parsed.prep, 'chilled');
      expect(parsed.confidence, ParseConfidence.parsed);
    });
  });

  // Shapes the corpus never produced but the recipe editor and bulk paste
  // legitimately do (metric equivalents, abbreviations, missing-vocabulary
  // units). Synthetic by necessity — the ATK corpus has no metric lines.
  group('parseIngredientLine on editor/bulk-paste lines', () {
    test('same-measure metric parenthetical becomes a secondary amount', () {
      final parsed = parseIngredientLine('1 cup (240 ml) milk');
      expect(parsed.amounts, hasLength(2));
      final primary = parsed.amounts.first;
      expect(primary.measure, Measure.volume);
      expect(primary.quantity, '1');
      expect(primary.unit, 'cup');
      expect(primary.primary, isTrue);
      final equivalent = parsed.amounts.last;
      expect(equivalent.measure, Measure.volume);
      expect(equivalent.quantity, '240');
      expect(equivalent.unit, 'milliliter');
      expect(equivalent.approximate, isFalse);
      expect(equivalent.primary, isFalse);
      expect(parsed.item, 'milk');
      expect(parsed.prep, isNull);
      expect(parsed.confidence, ParseConfidence.parsed);
    });

    test('leading metric parenthetical becomes a secondary amount', () {
      final parsed = parseIngredientLine('(200 g) flour');
      expect(parsed.amounts, hasLength(1));
      final amount = parsed.amounts.single;
      expect(amount.measure, Measure.weight);
      expect(amount.quantity, '200');
      expect(amount.unit, 'gram');
      expect(amount.primary, isFalse);
      expect(parsed.item, 'flour');
      expect(parsed.prep, isNull);
      // Leading parentheticals are a known-hard shape -> review.
      expect(parsed.confidence, ParseConfidence.check);
    });

    test('bare fluid ounces line parses as a volume primary', () {
      final parsed = parseIngredientLine('8 fluid ounces milk');
      expect(parsed.amounts, hasLength(1));
      final amount = parsed.amounts.single;
      expect(amount.measure, Measure.volume);
      expect(amount.quantity, '8');
      expect(amount.unit, 'fluid ounce');
      expect(amount.primary, isTrue);
      expect(parsed.item, 'milk');
      expect(parsed.prep, isNull);
      expect(parsed.confidence, ParseConfidence.parsed);
    });

    test('fl oz abbreviation (with or without dots) expands', () {
      for (final raw in ['8 fl oz milk', '8 fl. oz. milk']) {
        final parsed = parseIngredientLine(raw);
        final amount = parsed.amounts.single;
        expect(amount.measure, Measure.volume, reason: raw);
        expect(amount.quantity, '8', reason: raw);
        expect(amount.unit, 'fluid ounce', reason: raw);
        expect(parsed.item, 'milk', reason: raw);
        expect(parsed.confidence, ParseConfidence.parsed, reason: raw);
      }
    });

    test('unrecognized unit-like token flags check, not a silent count', () {
      // 'Tb' (an abbreviation the vocabulary doesn't carry) and a half-typed
      // multi-word unit must not read as clean counts. (Re-pinned v153: the
      // old case '2 T sugar' now reads as 2 tablespoons, below.)
      for (final raw in ['2 Tb sugar', '8 fluid ouncez milk']) {
        final parsed = parseIngredientLine(raw);
        expect(parsed.amounts.single.measure, Measure.count, reason: raw);
        expect(parsed.confidence, ParseConfidence.check, reason: raw);
      }
      // A plain word after the quantity stays a clean count.
      expect(
        parseIngredientLine('5 large eggs').confidence,
        ParseConfidence.parsed,
      );
    });

    // v153 (amounts): two spellings a web recipe prints (Lagerstrom's khao
    // soi and pizza dough lines).
    test('a capital T after a quantity is a tablespoon, a small t a '
        'teaspoon; a bare word T is not', () {
      final t = parseIngredientLine('1 T coconut oil');
      expect(t.amounts.single.measure, Measure.volume);
      expect(t.amounts.single.quantity, '1');
      expect(t.amounts.single.unit, 'tablespoon');
      expect(t.item, 'coconut oil');
      expect(t.confidence, ParseConfidence.parsed);
      expect(
        parseIngredientLine('1 t coconut oil').amounts.single.unit,
        'teaspoon',
      );
      // Neighbour: no quantity, no unit — "T" opens the item.
      final bare = parseIngredientLine('T coconut oil');
      expect(bare.amounts, isEmpty);
      expect(bare.item, 'T coconut oil');
    });

    test('a decimal with no leading zero is a quantity', () {
      final p = parseIngredientLine('.7 g instant yeast');
      expect(p.amounts.single.quantity, '.7');
      expect(p.amounts.single.unit, 'gram');
      expect(p.item, 'instant yeast');
      // Neighbour: a leading zero reads as before.
      expect(
        parseIngredientLine('0.7 g instant yeast').amounts.single.quantity,
        '0.7',
      );
    });
  });
  // Run 054 (v24 close): the parser normalizes whitespace ONCE at its entry,
  // before any regex reads the line. Without it, `_parenMeasureRe`'s
  // lazy-with-space run was super-linear on a 1,000-character run of spaces
  // (105 ms on this input; 0.03 ms normalized). The input is a synthesized
  // negative-path line (the corpus prints no whitespace run) — a stated
  // exception to the real-data rule. A generous bound, so the pin never
  // flakes; the mutant dropping the normalization measures 100+ ms.
  test('whitespace is normalized before any regex: a hostile 1,000-char '
      'paren line parses in bounded time (synthesized)', () {
    final hostile = '(1${' ' * 997}x';
    parseIngredientLine('1 cup flour'); // warm the JIT
    final watch = Stopwatch()..start();
    parseIngredientLine(hostile);
    watch.stop();
    expect(
      watch.elapsedMilliseconds,
      lessThan(40),
      reason: 'the entry normalization (trim + collapse) must run first',
    );
  });

  group('ONE whitespace normaliser for the parser and the editor (Run 056 '
      'O12/S26/S27; typed runs: a stated exception — no corpus line prints '
      'one)', () {
    test('the parser reads a raw through normalizeLineWhitespace — every '
        'run of any whitespace (tab, newline, no-break space) is one space, '
        'as the editor reads a stored line', () {
      for (final raw in const [
        'Salt\nand pepper',
        'Salt\tand  pepper',
        'Salt\u00a0and pepper',
        ' Salt and\r\npepper ',
      ]) {
        expect(
          parseIngredientLine(raw).item,
          parseIngredientLine(normalizeLineWhitespace(raw)).item,
          reason: raw,
        );
        expect(parseIngredientLine(raw).item, 'Salt and pepper', reason: raw);
      }
      // The quantity run too: "1  1/2" reads as "1 1/2".
      expect(parseIngredientLine('1 \t 1/2 cups flour').amounts, [
        const Amount(
          measure: Measure.volume,
          quantity: '1 1/2',
          unit: 'cup',
          primary: true,
        ),
      ]);
    });

    test('normalizeLineFields reads the WHOLE stored line so: a pre-v24 '
        'line ("1  1/2 cups flour, sifted  twice" with its runs stored) '
        'equals its parse', () {
      const raw = '1  1/2 cups flour, sifted  twice';
      const stored = IngredientLine(
        raw: raw,
        amounts: [
          Amount(
            measure: Measure.volume,
            quantity: '1  1/2',
            unit: 'cup',
            primary: true,
          ),
        ],
        item: 'flour',
        prep: 'sifted  twice',
      );
      final parsed = parseIngredientLine(raw);
      final line = normalizeLineFields(stored);
      expect(
        (line.raw, line.item, line.prep),
        (normalizeLineWhitespace(raw), parsed.item, parsed.prep),
      );
      expect(line.amounts, parsed.amounts);
    });

    test('normalizeLineFields normalises each amount\'s UNIT too (Run 057 '
        'S11: a stored unit with a whitespace run — synthesized, a '
        'malformed stored line — stays locked as hand-curated otherwise)', () {
      const stored = IngredientLine(
        raw: '2 fluid ounces milk',
        amounts: [
          Amount(
            measure: Measure.volume,
            quantity: '2',
            unit: ' fluid   ounces ',
            primary: true,
          ),
        ],
        item: 'milk',
      );
      expect(normalizeLineFields(stored).amounts.single.unit, 'fluid ounces');
    });
  });

  // v153 (prints): the canonical print. Each reprint below is an ATK line
  // reprinted from the AMOUNT side in another site's style (the bench's
  // styles); it must parse as the ATK line does. A neighbour per rule is a
  // real line the rule must leave alone.
  group('canonicalPrint: a reprinted ATK line parses as the ATK line', () {
    void same(String reprint, String atk) {
      final a = parseIngredientLine(reprint), b = parseIngredientLine(atk);
      expect(a.amounts, b.amounts, reason: '"$reprint" vs "$atk"');
      expect((a.item, a.prep), (b.item, b.prep), reason: reprint);
    }

    test('a bullet before the amount', () {
      same('• 1 cup whole milk', '1 cup whole milk');
      same('- 2 garlic cloves, minced', '2 garlic cloves, minced');
      same(
        '▢ 2 (14-ounce) cans unsweetened coconut milk, not shaken',
        '2 (14-ounce) cans unsweetened coconut milk, not shaken',
      );
      same('* 1 tablespoon sugar', '1 tablespoon sugar');
    });

    test('a number word; "a" only before a unit', () {
      same('one onion, chopped fine', '1 onion, chopped fine');
      same('half an onion, peeled', '½ onion, peeled');
      final pinch = parseIngredientLine('A pinch of cayenne pepper');
      expect(pinch.amounts.single.unit, 'pinch');
      expect(pinch.item, 'cayenne pepper');
      // Neighbour (a test recipe's line): no number, so no rule.
      const generous = 'Generous pinch of kosher salt';
      expect(identical(canonicalPrint(generous), generous), isTrue);
    });

    test('a unit glued, abbreviated or metric is spelled out', () {
      same('3lb spaghetti', '3 pounds spaghetti');
      same('2 qt peanut oil', '2 quarts peanut oil');
      same(
        '1 pt grape tomatoes, quartered (about 1½ cups)',
        '1 pint grape tomatoes, quartered (about 1½ cups)',
      );
      same('1 tbsp vegetable oil', '1 tablespoon vegetable oil');
      same('1 c. whole milk', '1 cup whole milk');
      for (final (reprint, quantity, unit) in [
        ('1.35kg spaghetti', '1.35', 'kilogram'),
        ('1.9 litres peanut oil', '1.9', 'liter'),
        ('2.4 dl whole milk', '2.4', 'deciliter'),
        ('1 dessertspoon sugar', '1', 'dessertspoon'),
      ]) {
        final a = parseIngredientLine(reprint).amounts.single;
        expect((a.quantity, a.unit), (quantity, unit), reason: reprint);
      }
      // Neighbour: ATK's own hyphenated volume stays as printed.
      const chianti = '1 (750-ml) bottle Chianti';
      expect(identical(canonicalPrint(chianti), chianti), isTrue);
    });

    test('a range "N to M" at the start is dashed', () {
      same(
        '3 to 4 beef rib slabs (3 to 4 ribs per slab, about 5 pounds total), '
            'trimmed',
        '3–4 beef rib slabs (3 to 4 ribs per slab, about 5 pounds total), '
            'trimmed',
      );
    });

    test('a package size: "x", a bare size, a spaced or glued paren', () {
      same('1 14.5-oz can diced tomatoes', '1 (14.5-ounce) can diced tomatoes');
      same(
        '2 (14 oz) cans unsweetened coconut milk, not shaken',
        '2 (14-ounce) cans unsweetened coconut milk, not shaken',
      );
      same(
        '1 5lb boneless pork butt roast, cut in half horizontally',
        '1 5-pound boneless pork butt roast, cut in half horizontally',
      );
      for (final reprint in [
        '2 x 400g tins chopped tomatoes',
        '2x400g tins chopped tomatoes',
        '2 × 400 g tins chopped tomatoes',
      ]) {
        expect(canonicalPrint(reprint), '2 (400-gram) cans chopped tomatoes');
      }
      // Neighbour: ATK's spelled paren stays as printed. Its four bare
      // sizes read with the parentheses its other lines have (the corpus
      // test below names them).
      const wrappers = '1 (1 pound) package 5½-inch square egg roll wrappers';
      expect(identical(canonicalPrint(wrappers), wrappers), isTrue);
    });

    test('a size after its container, a bare range, a metric "x" range', () {
      same(
        '2 cans (15 oz) chickpeas (do not drain)',
        '2 (15-ounce) cans chickpeas (do not drain)',
      );
      same(
        '1 9- to 11-lb whole beef brisket, fat trimmed to ¼ inch',
        '1 (9- to 11-pound) whole beef brisket, fat trimmed to ¼ inch',
      );
      same(
        'One 6- to 8-pound bone-in pork butt',
        '1 (6- to 8-pound) bone-in pork butt',
      );
      expect(
        canonicalPrint('1 x 2.7–3.65kg bone-in pork butt'),
        '1 (2.7–3.65-kilogram) bone-in pork butt',
      );
      expect(
        canonicalPrint('1 3.2kg first-cut beef standing rib roast (3 bones)'),
        '1 (3.2-kilogram) first-cut beef standing rib roast (3 bones)',
      );
    });

    test('"cloves of garlic" as ATK prints it', () {
      same(
        'five medium cloves of garlic, minced or pressed through a garlic '
            'press (about 5 teaspoons)',
        '5 medium garlic cloves, minced or pressed through a garlic press '
            '(about 5 teaspoons)',
      );
      same('4 cloves of garlic, minced', '4 garlic cloves, minced');
      same(
        'a medium clove of garlic, minced or pressed through a garlic press '
            '(about 1 teaspoon)',
        '1 medium garlic clove, minced or pressed through a garlic press '
            '(about 1 teaspoon)',
      );
    });

    test('a slash dual reads as the parenthesis', () {
      same(
        '3 pounds/1.35 kilograms spaghetti',
        '3 pounds (1.35 kilograms) spaghetti',
      );
      same(
        '1¼ cups/177 grams all-purpose flour',
        '1¼ cups (177 grams) all-purpose flour',
      );
      // The metric measure first: the US one leads, as ATK prints it.
      same(
        '177g (1¼ cups) all-purpose flour',
        '1¼ cups (177 grams) all-purpose flour',
      );
      same(
        '177g/6¼oz all-purpose flour',
        '6¼ ounces (177 grams) all-purpose flour',
      );
      // A dual's parenthesis does not hide the adjective clause after it.
      final dual = parseIngredientLine(
        '4 pounds (1.8kg) bone-in, skin-on chicken pieces (split breasts cut '
        'in half, drumsticks, and/or thighs), trimmed',
      );
      final atk = parseIngredientLine(
        '4 pounds bone-in, skin-on chicken pieces (split breasts cut in half, '
        'drumsticks, and/or thighs), trimmed',
      );
      expect((dual.item, dual.prep), (atk.item, atk.prep));
      expect(dual.amounts.first, atk.amounts.single);
    });

    test('"+" for plus, "of" after the amount', () {
      same(
        '½ cup + 2 tbsp of extra-virgin olive oil',
        '½ cup plus 2 tablespoons extra-virgin olive oil',
      );
      same(
        '3½ pounds of bone-in, skin-on chicken pieces (split breasts cut in '
            'half, drumsticks, and/or thighs), trimmed',
        '3½ pounds bone-in, skin-on chicken pieces (split breasts cut in '
            'half, drumsticks, and/or thighs), trimmed',
      );
      // Neighbour: no number before the unit, ATK's own print stands.
      const dash = 'Dash of hot sauce';
      expect(identical(canonicalPrint(dash), dash), isTrue);
    });

    test('a Title Case line reads lower case; a bare title does not', () {
      same(
        '6 Slices Hearty White Sandwich Bread, Crusts Removed',
        '6 slices hearty white sandwich bread, crusts removed',
      );
      same(
        '1 (6- To 8-Pound) Butterflied Leg Of Lamb',
        '1 (6- to 8-pound) butterflied leg of lamb',
      );
      expect(
        canonicalPrint(
          '1 Pound Large Shrimp (31 To 40 Per Pound), Peeled And Deveined',
        ),
        '1 pound large shrimp (31 to 40 per pound), peeled and deveined',
      );
      // Neighbours: ATK's sub-recipe title, and a line not all Title Case.
      for (final atk in [
        '1 Vegan Cilantro Sauce',
        '1 (750-ml) bottle Chianti',
      ]) {
        expect(identical(canonicalPrint(atk), atk), isTrue, reason: atk);
      }
    });

    test('a step: only the units after a number', () {
      expect(
        canonicalPrint(
          'Strain bacon mixture through fine-mesh strainer set over bowl. '
          'Measure out 1 tbsp fat and place in medium bowl.',
          step: true,
        ),
        'Strain bacon mixture through fine-mesh strainer set over bowl. '
        'Measure out 1 tablespoon fat and place in medium bowl.',
      );
      // Synthesized negative path: a single letter in a step is not a unit
      // ("200C" is an oven), and a line rule never runs on a step.
      const oven = 'Heat oven to 200C. One at a time, add the eggs.';
      expect(identical(canonicalPrint(oven, step: true), oven), isTrue);
      // Nor a letter before an accented one (nutrition_v129's accent twin).
      const twin = 'Add 4 gàrlic cloves.';
      expect(identical(canonicalPrint(twin, step: true), twin), isTrue);
    });
  });

  // v153 (prints, the refuters' round): prints no set of ours holds. Each is
  // a synthesized line (stated: no library recipe prints it) beside the ATK
  // print it must parse as.
  group('canonicalPrint: more prints, each as its ATK print', () {
    void same(String reprint, String atk) {
      final a = parseIngredientLine(reprint), b = parseIngredientLine(atk);
      expect(a.amounts, b.amounts, reason: '"$reprint" vs "$atk"');
      expect(
        (a.item?.toLowerCase(), a.prep?.toLowerCase()),
        (b.item?.toLowerCase(), b.prep?.toLowerCase()),
        reason: reprint,
      );
    }

    test('a mixed number is one number, however it is joined', () {
      same('1 1/2 lbs ground beef', '1½ pounds ground beef');
      same('1 ½ pounds ground beef', '1½ pounds ground beef');
      same('1-1/2 cups whole milk', '1½ cups whole milk');
      same('1-½ cups whole milk', '1½ cups whole milk');
      same('1 1\u20442 cups whole milk', '1½ cups whole milk');
      same('2 and 1/2 cups whole milk', '2½ cups whole milk');
      same('one and a half cups whole milk', '1½ cups whole milk');
      same('1 1/2 to 2 pounds ground beef', '1½–2 pounds ground beef');
      // A count and a piece's size stay two numbers.
      expect(
        canonicalPrint('1 7lb beef standing rib roast'),
        '1 (7-pound) beef standing rib roast',
      );
    });

    test('a decimal or a thousands comma, before a unit only', () {
      same(
        '1,5 kg russet potatoes, peeled',
        '1.5 kilograms russet potatoes, peeled',
      );
      same('0,5 l whole milk', '0.5 liter whole milk');
      same('1,500 g bread flour', '1500 grams bread flour');
      const neighbour = '2 onions, 1 quartered and 1 chopped fine';
      expect(identical(canonicalPrint(neighbour), neighbour), isTrue);
    });

    test('a capital T is a tablespoon in a Title Case line too; a letter '
        'before a hyphen is no unit; a large "C" is a temperature', () {
      same('2 T Butter, Softened', '2 tablespoons butter, softened');
      same('1 t. Table Salt, Divided', '1 teaspoon table salt, divided');
      for (final line in ['2 T-bone steaks (1 pound each)', '1 L-shaped pan']) {
        expect(identical(canonicalPrint(line), line), isTrue, reason: line);
      }
      expect(canonicalPrint('2 cups water (45 C)'), '2 cups water (45 C)');
      same('1 C. sugar', '1 cup sugar');
    });

    test('pounds and ounces are one weight; two volumes are a "plus"', () {
      same('1 lb 8 oz ground beef', '24 ounces ground beef');
      same('1 pound, 12½ ounces bread flour', '28½ ounces bread flour');
      expect(
        canonicalPrint('1kg/2lb 4oz beef brisket'),
        '36 ounces (1 kilogram) beef brisket',
      );
      for (final reprint in [
        '1 cup 2 tablespoons all-purpose flour',
        '1 cup and 2 tbsp all-purpose flour',
        '1 cup + 2 tbsp all-purpose flour',
      ]) {
        same(reprint, '1 cup plus 2 tablespoons all-purpose flour');
      }
      expect(
        canonicalPrint('2 large eggs + 1 large yolk'),
        '2 large eggs plus 1 large yolk',
      );
      // Neighbour (0354): two foods, two weights.
      const noodles = '1 pound fresh or 8 ounces dried lo mein noodles';
      expect(identical(canonicalPrint(noodles), noodles), isTrue);
    });

    test('a range in words, in both halves of a dual', () {
      same('2 or 3 sprigs fresh thyme', '2–3 sprigs fresh thyme');
      expect(
        canonicalPrint('4 to 6 ounces/115 to 170 grams feta cheese, crumbled'),
        '4–6 ounces (115–170 grams) feta cheese, crumbled',
      );
    });

    // NYT Cooking's lines, each as its file prints it.
    test('a slash beside a sum of cups and spoons: the whole line\'s '
        'twin', () {
      void reads(String line, String print, List<(String, String?)> amounts) {
        expect(canonicalPrint(line), print);
        expect(canonicalPrint(print), print, reason: 'read twice');
        expect([
          for (final a in parseIngredientLine(line).amounts)
            (a.quantity, a.unit),
        ], amounts);
      }

      // 1027089, apple and plum croustade.
      reads(
        '1 cup plus 3 tablespoons/300 grams cold unsalted butter',
        '1 cup plus 3 tablespoons (300 grams) cold unsalted butter',
        [('1', 'cup'), ('300', 'gram')],
      );
      // 797278774, garlic and rosemary sourdough bread.
      reads(
        '19 grams/1 tablespoon plus ¼ teaspoon fine sea salt',
        '19 grams (1 tablespoon plus ¼ teaspoon) fine sea salt',
        [('19', 'gram')],
      );
      // Neighbour (780503452, lemon ricotta cake): the slash closes before
      // the "plus", whose spoons are more sugar.
      reads(
        '1 cup/200 grams plus 2 tablespoons sugar, divided',
        '1 cup (200 grams) plus 2 tablespoons sugar, divided',
        [('1', 'cup'), ('200', 'gram')],
      );
    });

    test('the food before its amount', () {
      same('Flour - 200 g', '200 grams flour');
      same('Sugar: 1/2 cup (100g)', '1/2 cup (100 grams) sugar');
      same('Vanilla extract - 1 tsp', '1 teaspoon vanilla extract');
      same('Unsalted butter, cubed 250 g', '250 grams unsalted butter, cubed');
      same('Bread flour 1000 g 100%', '1000 grams bread flour');
      same('Onion – 1 large, chopped', '1 large onion, chopped');
      same('Eggs - 2', '2 eggs');
      same('garlic 2-3 cloves', '2-3 cloves garlic');
      same('Kosher salt 10 g / 1 Tbsp', '1 tablespoon (10 grams) kosher salt');
      same('Vegetable oil, 2 tablespoons', '2 tablespoons vegetable oil');
      // Neighbours: a number that is no amount of the line's food.
      for (final line in [
        'Juice of 1 lemon',
        'Zest from 2 oranges (about 2 tablespoons)',
        'One 28-ounce can whole peeled tomatoes',
        'Pasta 100',
      ]) {
        expect(
          canonicalPrint(
                line,
              ).toLowerCase().startsWith(line.toLowerCase().substring(0, 4)) ||
              line.startsWith('One'),
          isTrue,
          reason: line,
        );
      }
      expect(
        canonicalPrint('One 28-ounce can whole peeled tomatoes'),
        '1 (28-ounce) can whole peeled tomatoes',
      );
    });

    test('an approximate sign, a level or heaped spoon, a short count', () {
      same('~200g spaghetti', '200 grams spaghetti');
      same('About 2 cups all-purpose flour', '2 cups all-purpose flour');
      same('1 heaped tbsp cocoa powder', '1 tablespoon cocoa powder');
      same('2 level tsp baking powder', '2 teaspoons baking powder');
      same('1 stk unsalted butter', '1 stick unsalted butter');
      same('4 ea large eggs', '4 large eggs');
      same('half cup sugar', '½ cup sugar');
      same('a quarter teaspoon table salt', '¼ teaspoon table salt');
      expect(canonicalPrint('1 doz. large eggs'), '1 dozen large eggs');
    });

    test('a size with no count, a container of another country', () {
      same('12-oz bag frozen peas', '1 (12-ounce) bag frozen peas');
      same('400g can diced tomatoes', '1 (400-gram) can diced tomatoes');
      same('250g pack mascarpone', '1 (250-gram) package mascarpone');
      same('3-1/2-pound whole chicken', '1 (3 1/2-pound) whole chicken');
      same('1 3 1/2-pound whole chicken', '1 (3 1/2-pound) whole chicken');
      same('1 6-pound beef tenderloin', '1 (6-pound) beef tenderloin');
      same(
        'Two 400 g tins chopped tomatoes',
        '2 (400-gram) cans chopped tomatoes',
      );
      same('1 x 7g sachet instant yeast', '1 (7-gram) packet instant yeast');
      same('2 (400ml) cans coconut milk', '2 (400-ml) cans coconut milk');
      same('1 can (796 mL) diced tomatoes', '1 (796-ml) can diced tomatoes');
      // Neighbour (0246): a weight of the food, no size.
      const beans = '8 ounces green beans, trimmed';
      expect(identical(canonicalPrint(beans), beans), isTrue);
    });

    test('a length before a piece, in inches', () {
      same('2.5cm piece ginger, grated', '1 (1-inch) piece ginger, grated');
      same(
        '5cm/2in piece of ginger, grated',
        '1 (2-inch) piece ginger, grated',
      );
      same('1-inch piece ginger, grated', '1 (1-inch) piece ginger, grated');
      same('1 x 4cm knob ginger', '1 (1½-inch) piece ginger');
    });

    // v153 round 2 (tests): one case per rule no test above breaks.
    test('"as needed" with no amount reads the food alone; "each" after a '
        'count is dropped; "gr" is grams', () {
      // ATK's own "Salt and pepper", reprinted as a site prints a line with
      // no amount ("0 as needed").
      same('0 as needed Salt and pepper', 'Salt and pepper');
      same('As needed: Salt and pepper', 'Salt and pepper');
      same('4 each large eggs', '4 large eggs');
      same(
        '½ cup (2½ ounces) unbleached all-purpose flour',
        '½ cup (2½ ounces) unbleached all-purpose flour',
      );
      same(
        '1¼ cups (177 gr) all-purpose flour',
        '1¼ cups (177 grams) all-purpose flour',
      );
    });

    test('a food before its amount: never after a joining word, never a '
        'number word or a modifier', () {
      // Synthesized negative prints (no recipe prints them): the number is
      // no amount of a food that ends in a joining word, so the line stays.
      for (final word in [
        'of', 'from', 'for', 'plus', 'and', 'or', 'with', 'in', 'into', //
        'per', 'to', 'by', 'at', 'about', 'x',
      ]) {
        final line = 'Water $word 1 cup';
        expect(identical(canonicalPrint(line), line), isTrue, reason: line);
      }
      // ATK's "4 (6-ounce) skinless cod fillets, about 1 inch thick"
      // reprinted with a number word: the word is the count, never a food
      // moved after its amount.
      final cod = canonicalPrint(
        'Four 6 oz (170 g) skinless cod fillets, about 1 inch thick',
      );
      expect(cod, startsWith('4 '), reason: cod);
      // And ATK's "1 (12-ounce) bag cranberries, picked through".
      final bag = canonicalPrint('One 12 oz (340 g) bag cranberries');
      expect(bag, startsWith('1 '), reason: bag);
      // Synthesized: "another" is no food either ("heaping" before a
      // number is dropped: round 2's "scant 1 cup").
      final another = canonicalPrint('Another ½ cup (120 ml) sugar');
      expect(another, startsWith('Another ½ cup'), reason: another);
    });

    test('"a" is a number only before a unit, a size or a count unit', () {
      // Synthesized negatives: no ATK line opens with "A" or "An".
      for (final line in ['A few sprigs fresh thyme', 'An egg, beaten']) {
        expect(identical(canonicalPrint(line), line), isTrue, reason: line);
      }
      expect(canonicalPrint('A dash hot sauce'), '1 dash hot sauce');
    });

    test('a step: a one-letter unit is no unit', () {
      // Synthesized negative step: below the oven's 20, a lone letter
      // after a number in a step stays as printed.
      const step = 'Stir in 1 t vanilla and 2 c milk.';
      expect(identical(canonicalPrint(step, step: true), step), isTrue);
    });

    test('pounds and ounces never start inside another number', () {
      // Synthesized negatives: a decimal, a range and a fraction before the
      // pounds; and the size inside ATK's hyphenated paren.
      for (final line in [
        '1.5 pounds 8 ounces bacon',
        '1–2 pounds 8 ounces bacon',
        '1/2 pound 8 ounces bacon',
        '2 (1-pound 8-ounce) packages bacon',
      ]) {
        expect(identical(canonicalPrint(line), line), isTrue, reason: line);
      }
    });

    test('a metric range size after a bare count is parenthesised', () {
      expect(
        canonicalPrint('1 2.7–3.65kg bone-in pork butt'),
        '1 (2.7–3.65-kilogram) bone-in pork butt',
      );
    });

    test('read twice, a print is the same answer (idempotent)', () {
      // Synthesized prints (stated): ATK lines reprinted in the styles
      // above, and Title Case prints whose size this function itself puts
      // in parentheses ("12-Oz Bag …": the final Title Case pass).
      for (final print in [
        '12-Oz Bag Cranberries',
        '12-Oz Bag Cranberries, Picked Through',
        '1 5-Pound Boneless Pork Butt Roast',
        '5-Pound Boneless Pork Butt Roast, Trimmed',
        '1 (6- To 8-Pound) Butterflied Leg Of Lamb',
        '6 Slices Hearty White Sandwich Bread, Crusts Removed',
        '2 T Butter, Softened',
        '• 1 cup whole milk',
        'one onion, chopped fine',
        'half cup sugar',
        '3lb spaghetti',
        '1 c. whole milk',
        '3 to 4 beef rib slabs (3 to 4 ribs per slab, about 5 pounds total)',
        '1 14.5-oz can diced tomatoes',
        '2 (14 oz) cans unsweetened coconut milk, not shaken',
        '2 x 400g tins chopped tomatoes',
        '2 cans (15 oz) chickpeas (do not drain)',
        '1 9- to 11-lb whole beef brisket, fat trimmed to ¼ inch',
        '1 x 2.7–3.65kg bone-in pork butt',
        '1 3.2kg first-cut beef standing rib roast (3 bones)',
        '4 cloves of garlic, minced',
        '1¼ cups/177 grams all-purpose flour',
        '177g (1¼ cups) all-purpose flour',
        '177g/6¼oz all-purpose flour',
        '½ cup + 2 tbsp of extra-virgin olive oil',
        '1 1/2 lbs ground beef',
        '1-1/2 cups whole milk',
        '1 1⁄2 cups whole milk',
        'one and a half cups whole milk',
        '1,5 kg russet potatoes, peeled',
        '1,500 g bread flour',
        '1 lb 8 oz ground beef',
        '1kg/2lb 4oz beef brisket',
        '1 cup and 2 tbsp all-purpose flour',
        '4 to 6 ounces/115 to 170 grams feta cheese, crumbled',
        'Flour - 200 g',
        'Sugar: 1/2 cup (100g)',
        'Kosher salt 10 g / 1 Tbsp',
        '~200g spaghetti',
        '1 heaped tbsp cocoa powder',
        '4 ea large eggs',
        '0 as needed Salt and pepper',
        '12-oz bag frozen peas',
        '250g pack mascarpone',
        '3-1/2-pound whole chicken',
        'Two 400 g tins chopped tomatoes',
        '1 x 7g sachet instant yeast',
        '2 (400ml) cans coconut milk',
        '1 can (796 mL) diced tomatoes',
        '5cm/2in piece of ginger, grated',
        '1 x 4cm knob ginger',
      ]) {
        final once = canonicalPrint(print);
        expect(canonicalPrint(once), once, reason: '"$print" -> "$once"');
      }
    });
  });

  group(
    'canonicalPrint is the identity on the corpus',
    skip: skipIfNoCorpus,
    () {
      test('every ATK line and step is returned as itself', () {
        final changed = <String>[];
        var lines = 0, steps = 0;
        for (final entry in decodeCorpus().results.values) {
          final recipe = entry.recipe;
          for (final group in [
            ...recipe.ingredients,
            for (final sub in recipe.subsections) ...?sub.ingredients,
          ]) {
            for (final line in group.items) {
              lines++;
              if (!identical(canonicalPrint(line.raw), line.raw)) {
                changed.add(line.raw);
              }
            }
          }
          for (final step in [
            ...recipe.steps,
            for (final sub in recipe.subsections) ...?sub.steps,
          ]) {
            steps++;
            if (!identical(canonicalPrint(step.text, step: true), step.text)) {
              changed.add(step.text);
            }
          }
        }
        expect(lines, greaterThan(16000));
        expect(steps, greaterThan(5000));
        // The four lines ATK prints with a bare size: read with the
        // parentheses every other line of theirs has.
        expect(changed.toSet(), {
          '1 4-pound boneless pork butt roast, trimmed and halved',
          '1 5-pound boneless pork butt roast, cut in half horizontally',
          '1 7-pound first-cut beef standing rib roast (3 bones)',
          '2 1-pound whole boneless shell sirloin steaks (top butt) or whole '
              'flap meat steaks, each about 1¼ inches thick',
        });
        expect(
          canonicalPrint(
            '1 7-pound first-cut beef standing rib roast (3 bones)',
          ),
          '1 (7-pound) first-cut beef standing rib roast (3 bones)',
        );
      });
    },
  );

  // What two refuters' fuzz found (2026-12-17). Every line here is
  // SYNTHESIZED — prints of other sites, deliberately odd inputs — none is
  // an ATK line.
  group('canonicalPrint: round 2, the refuters\' prints', () {
    test('an absurd pound count is no pounds-and-ounces weight, and nothing '
        'throws (int.parse did, past 2^63)', () {
      const absurd = '99999999999999999999 pounds 5 ounces';
      expect(canonicalPrint(absurd), absurd);
      expect(() => parseIngredientLine(absurd), returnsNormally);
      expect(canonicalPrint('1 pound 8 ounces flour'), '24 ounces flour');
    });

    test('a run of bullets goes at once, so the print is the same read '
        'twice', () {
      expect(canonicalPrint('- • 2 cups flour'), '2 cups flour');
      final once = canonicalPrint('**2 cups** flour');
      expect(canonicalPrint(once), once);
    });

    test('"pot" is a food\'s own word, never a container', () {
      for (final line in [
        '1 pot roast',
        '1 (3-pound) pot roast',
        '8 ounces pot cheese',
        '2 pot stickers',
      ]) {
        expect(canonicalPrint(line), line);
      }
      expect(canonicalPrint('1 tub margarine'), '1 container margarine');
    });

    test('a leading number word is the food\'s own before its amount, a '
        'count before a unit or a size', () {
      expect(
        canonicalPrint('Five spice powder - 1 teaspoon'),
        '1 teaspoon Five spice powder',
      );
      expect(
        canonicalPrint('Six grain flour 200g'),
        '200 grams Six grain flour',
      );
      expect(
        canonicalPrint('two cups flour, 240 g'),
        '2 cups flour, 240 grams',
      );
      expect(
        canonicalPrint('one stick butter, 4 ounces'),
        '1 stick butter, 4 ounces',
      );
      expect(
        canonicalPrint('four large eggs, 200 g'),
        '4 large eggs, 200 grams',
      );
    });

    test('"1 1/2-inch piece ginger" is one piece of 1½ inches; a plural or '
        'an "x" is a count', () {
      expect(
        canonicalPrint('1 1/2-inch piece ginger'),
        '1 (1½-inch) piece ginger',
      );
      expect(
        canonicalPrint('2 ½-inch pieces ginger'),
        '2 (½-inch) pieces ginger',
      );
      expect(
        canonicalPrint('2 x 1/2-inch piece ginger'),
        '2 (1/2-inch) piece ginger',
      );
      expect(
        canonicalPrint('1 1-inch piece ginger'),
        '1 (1-inch) piece ginger',
      );
    });

    test('a spaced thousand before a unit: "2 000 g" is 2000 grams, never '
        'two pieces of 000 grams', () {
      expect(
        canonicalPrint('2 000 g all-purpose flour'),
        '2000 grams all-purpose flour',
      );
      expect(
        canonicalPrint('2 200g sirloin steaks'),
        '2 (200-gram) sirloin steaks',
      );
    });

    test('"3 cloves of fresh garlic" keeps the garlic\'s words with the '
        'garlic', () {
      expect(
        canonicalPrint('3 cloves of fresh garlic, minced'),
        '3 fresh garlic cloves, minced',
      );
      expect(canonicalPrint('3 cloves of garlic'), '3 garlic cloves');
    });

    test('"scant 1 cup", "a heaping 1 cup", "just under 1 cup": the plain '
        'amount', () {
      expect(canonicalPrint('Scant 1 cup flour'), '1 cup flour');
      expect(canonicalPrint('A heaping 1 cup sugar'), '1 cup sugar');
      expect(
        canonicalPrint('Just under 1 cup (200 g) sugar'),
        '1 cup (200 grams) sugar',
      );
      expect(canonicalPrint('Nearly 1 cup milk'), '1 cup milk');
    });

    test('every counted tin of a line is a can; a tin that is not counted '
        'stays', () {
      expect(
        canonicalPrint(
          '2 x 425g tins chickpeas (1 tin drained, 1 tin undrained)',
        ),
        '2 (425-gram) cans chickpeas (1 can drained, 1 can undrained)',
      );
      expect(canonicalPrint('1 loaf tin'), '1 loaf tin');
    });

    test('a 20,000-space line is read in linear time (the "+" rule tried '
        'every space: 2.5 s; 14 ms since)', () {
      // A clock, with a margin of about a hundred.
      final clock = Stopwatch()..start();
      canonicalPrint('1 cup${' ' * 20000}flour');
      expect(clock.elapsedMilliseconds, lessThan(1500));
    });
  });

  // v153 gate (mut_prints): one case per rule a mutant showed no test held.
  // Every valid line or step below is a real ATK line or step, quoted, or a
  // reprint of one FROM THE AMOUNT SIDE (the same amount in another site's
  // spelling); a deliberately odd input is synthesized and says so. Each
  // expectation is the canonical print, as ATK prints the amount.
  group('canonicalPrint: each rule by its own case (v153 gate)', () {
    void same(String reprint, String atk) {
      final a = parseIngredientLine(reprint), b = parseIngredientLine(atk);
      expect(a.amounts, b.amounts, reason: '"$reprint" vs "$atk"');
      expect(
        (a.item?.toLowerCase(), a.prep?.toLowerCase()),
        (b.item?.toLowerCase(), b.prep?.toLowerCase()),
        reason: reprint,
      );
    }

    void prints(List<(String, String)> cases, {bool step = false}) {
      for (final (reprint, print) in cases) {
        expect(canonicalPrint(reprint, step: step), print, reason: reprint);
      }
    }

    test('every printed spelling of a unit is spelled out', () {
      prints([
        // ATK "1 teaspoon baking soda", "2 tablespoons unsalted butter".
        ('1 tsp baking soda', '1 teaspoon baking soda'),
        ('2 tbs unsalted butter', '2 tablespoons unsalted butter'),
        ('2 tbl unsalted butter', '2 tablespoons unsalted butter'),
        ('2 tblsp unsalted butter', '2 tablespoons unsalted butter'),
        ('2 tbsp. unsalted butter', '2 tablespoons unsalted butter'),
        // ATK "1 cup whole milk" (236.6 ml, 8 fluid ounces) and "4 cups
        // whole milk" (0.95 liter).
        ('1 cup (237 ml) whole milk', '1 cup (237 milliliters) whole milk'),
        ('237mls whole milk', '237 milliliters whole milk'),
        ('237 millilitres whole milk', '237 milliliters whole milk'),
        ('0.95 l whole milk', '0.95 liter whole milk'),
        ('0.95 ltr whole milk', '0.95 liter whole milk'),
        ('2.37 decilitre whole milk', '2.37 deciliters whole milk'),
        ('23.7 cl whole milk', '23.7 centiliters whole milk'),
        ('23.7 centilitre whole milk', '23.7 centiliters whole milk'),
        ('8 fl oz whole milk', '8 fluid ounces whole milk'),
        ('8 Fluid Ounces Whole Milk', '8 fluid ounces Whole Milk'),
        // ATK "2 tablespoons sugar" (29.6 ml): 3 dessertspoons (30 ml).
        ('3 dsp sugar', '3 dessertspoons sugar'),
        ('3 Dessertspoons Sugar', '3 dessertspoons Sugar'),
        // ATK "1 pound ground pork" (454 g).
        ('454 gramme ground pork', '454 grams ground pork'),
        ('454 grammes ground pork', '454 grams ground pork'),
        ('454 Grams Ground Pork', '454 grams Ground Pork'),
        ('0.454 kilo ground pork', '0.454 kilogram ground pork'),
        ('0.454 kilogramme ground pork', '0.454 kilogram ground pork'),
        ('0.454 Kilograms Ground Pork', '0.454 kilograms Ground Pork'),
        ('1 Pound Ground Pork', '1 pound Ground Pork'),
        // ATK "4 quarts water" (1 gallon), "2 quarts vegetable oil", "3 pints
        // ice cream", "½ ounce dried porcini mushrooms, rinsed".
        ('1 gal water', '1 gallon water'),
        ('1 Gallon Water', '1 gallon Water'),
        ('2 Quarts Vegetable Oil', '2 quarts Vegetable Oil'),
        ('3 Pints Ice Cream', '3 pints Ice Cream'),
        ('½ Ounce Dried Porcini Mushrooms', '½ ounce Dried Porcini Mushrooms'),
      ]);
      // The parser knows the centiliter as a unit, not a word of the item.
      expect(
        parseIngredientLine('23.7 cl whole milk').amounts.single.unit,
        'centiliter',
      );
    });

    test('a number spelled another way, only before a unit and never inside '
        'a longer number', () {
      // A real ATK canning step: its thousands are feet, not a unit's.
      const canning =
          'While jars are hot, wipe rims clean, add lids, and screw on rings until fingertip-tight; do not overtighten. Return pot of water with canning rack to boil. Lower jars into water, cover, bring water back to boil, then start timer. Cooking time will depend on your altitude: Boil 10 minutes for up to 1,000 feet, 15 minutes for 1,001 to 3,000 feet, 20 minutes for 3,001 to 6,000 feet, or 25 minutes for 6,001 to 8,000 feet. Turn off heat and let jars sit in pot for 5 minutes. Remove jars from pot and let cool for 24 hours. Remove rings, check seal, and clean rims. (Sealed jars can be stored for up to 1 year.)';
      expect(identical(canonicalPrint(canning, step: true), canning), isTrue);
      // ATK "¼–½ teaspoon red pepper flakes", its range in slashes.
      prints([
        ('1/4-1/2 tsp red pepper flakes', '1/4-1/2 teaspoon red pepper flakes'),
      ]);
      // Synthesized odd numbers: a comma, a space or a dash inside a longer
      // number is no thousands, no decimal and no mixed number.
      prints([
        ('1234,567 g sugar', '1234,567 grams sugar'),
        ('123,5 kg flour', '123,5 kilograms flour'),
        ('1/2 000 g sugar', '1/2 000 gram sugar'),
        ('2 000 eggs', '2 000 eggs'),
        ('1-1/2/3 cups whole milk', '1-1/2/3 cups whole milk'),
        // Nor is a number glued after a letter or a dot one before a unit.
        ('B12 g', 'B12 g'),
        ('x2 tsp sugar', 'x2 tsp sugar'),
        ('1.5.5 tsp sugar', '1.5.5 tsp sugar'),
      ]);
    });

    test('each approximate word or sign before the amount is dropped', () {
      // ATK "2 cups unbleached all-purpose flour" and "1 teaspoon baking
      // soda", each word before the amount synthesized.
      const flour = '2 cups unbleached all-purpose flour';
      for (final word in [
        '≈ ',
        '≈',
        'approx. ',
        'approx ',
        'approximately ',
        'Approximately ',
        'around ',
        'roughly ',
        'nearly ',
        'almost ',
        'just over ',
        'just under ',
        'generous ',
        'a generous ',
        'heaped ',
        'rounded ',
        'level ',
        'scant ',
        'heaping ',
      ]) {
        same('$word$flour', flour);
      }
      const soda = '1 teaspoon baking soda';
      for (final word in [
        'heaping',
        'heaped',
        'rounded',
        'level',
        'scant',
        'generous',
      ]) {
        same('1 $word tsp baking soda', soda);
      }
    });

    test('a food before its amount: a short count, the food\'s comma cut, '
        'and only where the amount ends the food', () {
      same('Large eggs 4 ea', '4 large eggs');
      expect(
        canonicalPrint('Vegetable oil, 2 tablespoons'),
        '2 tablespoons Vegetable oil',
      );
      // ATK "¼ teaspoon finely grated lemon zest plus ½ teaspoon juice",
      // its first amount moved last (synthesized): the "plus" part's amount
      // is no amount of the food before it.
      expect(
        canonicalPrint('finely grated lemon zest + ½ tsp juice - ¼ tsp'),
        'finely grated lemon zest plus ½ teaspoon juice - ¼ teaspoon',
      );
    });

    test('a short count, a container of another country, a bare size of '
        'each container', () {
      prints([
        // ATK "1 envelope instant yeast", "1 (¼-ounce) package gelatin".
        ('1 env instant yeast', '1 envelope instant yeast'),
        ('1 pkt instant yeast', '1 packet instant yeast'),
        ('1 pkg (¼ oz) gelatin', '1 (¼-ounce) package gelatin'),
        // ATK "2 (8-ounce) bottles clam juice", "1 (4-ounce) jar carrot baby
        // food", "3 (6-ounce) bags baby spinach (about 18 cups)", "1
        // (9-ounce) package fresh Chinese noodles", each a carton, a punnet,
        // a pouch or a bare size.
        ('8-ounce bottle clam juice', '1 (8-ounce) bottle clam juice'),
        ('4-ounce jar carrot baby food', '1 (4-ounce) jar carrot baby food'),
        ('6-ounce bag baby spinach', '1 (6-ounce) bag baby spinach'),
        (
          '9-ounce package fresh Chinese noodles',
          '1 (9-ounce) package fresh Chinese noodles',
        ),
        (
          '9-ounce packet fresh Chinese noodles',
          '1 (9-ounce) packet fresh Chinese noodles',
        ),
        (
          '9-ounce box fresh Chinese noodles',
          '1 (9-ounce) box fresh Chinese noodles',
        ),
        (
          '9-ounce container fresh Chinese noodles',
          '1 (9-ounce) container fresh Chinese noodles',
        ),
        // The same lines with the size in grams, spelled out (113 g = 4
        // ounces, 227 g = 8, 170 g = 6, 255 g = 9).
        ('113 grams jar carrot baby food', '1 (113-gram) jar carrot baby food'),
        ('227 grams bottle clam juice', '1 (227-gram) bottle clam juice'),
        ('170 grams bag baby spinach', '1 (170-gram) bag baby spinach'),
        (
          '255 grams package fresh Chinese noodles',
          '1 (255-gram) package fresh Chinese noodles',
        ),
        (
          '255 grams packet fresh Chinese noodles',
          '1 (255-gram) packet fresh Chinese noodles',
        ),
        (
          '255 grams box fresh Chinese noodles',
          '1 (255-gram) box fresh Chinese noodles',
        ),
        (
          '255 grams container fresh Chinese noodles',
          '1 (255-gram) container fresh Chinese noodles',
        ),
        ('1 carton clam juice', '1 container clam juice'),
        ('2 punnets baby spinach', '2 containers baby spinach'),
        ('1 pouch fresh Chinese noodles', '1 package fresh Chinese noodles'),
      ]);
    });

    test('a mixed inch is one piece of its length, each fraction', () {
      // ATK "1 (1½-inch) piece ginger, peeled and chopped coarse"; the
      // other fractions synthesized from the same line.
      for (final (frac, vulgar) in [
        ('1/2', '½'),
        ('1/4', '¼'),
        ('3/4', '¾'),
        ('1/3', '⅓'),
        ('2/3', '⅔'),
      ]) {
        expect(
          canonicalPrint(
            '1 $frac-inch piece ginger, peeled and chopped coarse',
          ),
          '1 (1$vulgar-inch) piece ginger, peeled and chopped coarse',
        );
      }
      // An inch mark, a chunk or a length; under a quarter inch no inches.
      prints([
        (
          '1" piece ginger, peeled and chopped coarse',
          '1 (1-inch) piece ginger, peeled and chopped coarse',
        ),
        (
          '4cm chunk ginger, peeled and chopped coarse',
          '1 (1½-inch) piece ginger, peeled and chopped coarse',
        ),
        (
          '4cm length ginger, peeled and chopped coarse',
          '1 (1½-inch) piece ginger, peeled and chopped coarse',
        ),
        // ATK "1 (1-inch) piece ginger, sliced into ½-inch-thick rounds and
        // smashed", its piece "of" ginger.
        (
          '1 inch piece of ginger, sliced into ½-inch-thick rounds and smashed',
          '1 (1-inch) piece ginger, sliced into ½-inch-thick rounds and smashed',
        ),
        // Synthesized: 0.5 cm is no half inch.
        ('0.5cm piece ginger', '0.5cm piece ginger'),
      ]);
    });

    test('every number word, each to its digits', () {
      for (final (reprint, atk) in [
        ('three garlic cloves, minced', '3 garlic cloves, minced'),
        ('five cups water', '5 cups water'),
        ('six garlic cloves, minced', '6 garlic cloves, minced'),
        (
          'seven tablespoons unsalted butter, melted and cooled',
          '7 tablespoons unsalted butter, melted and cooled',
        ),
        ('eight large eggs', '8 large eggs'),
        (
          'nine tablespoons unsalted butter, divided',
          '9 tablespoons unsalted butter, divided',
        ),
        (
          'ten tablespoons unsalted butter, melted and cooled',
          '10 tablespoons unsalted butter, melted and cooled',
        ),
        (
          'eleven ounces (1⅓ cups) whole-milk ricotta cheese',
          '11 ounces (1⅓ cups) whole-milk ricotta cheese',
        ),
        (
          'twelve tablespoons (1½ sticks) unsalted butter, softened',
          '12 tablespoons (1½ sticks) unsalted butter, softened',
        ),
        ('quarter teaspoon table salt', '¼ teaspoon table salt'),
        ('half a cup sugar', '½ cup sugar'),
        (
          'a (14-ounce) can sweetened condensed milk',
          '1 (14-ounce) can sweetened condensed milk',
        ),
        ('a pound ground pork', '1 pound ground pork'),
        (
          'an ounce feta cheese, crumbled (¼ cup)',
          '1 ounce feta cheese, crumbled (¼ cup)',
        ),
      ]) {
        expect(canonicalPrint(reprint), atk, reason: reprint);
      }
    });

    test('a Title Case line reads lower case with each short joining word '
        'left lower case', () {
      // Real ATK lines, reprinted in Title Case with the joining words
      // lower case (a headline style); each reads as the ATK line.
      for (final atk in [
        '1 cup wild rice, rinsed well in a strainer',
        '1–2 tablespoons juice from 1 lime, plus an additional lime cut into wedges, for serving',
        '4 carrots, peeled and sliced',
        '1–2 teaspoons sugar, as needed',
        '¼ cup milk, at room temperature',
        '10 (14 by 9-inch) sheets phyllo, thawed',
        '¼ cup sugar, for brining',
        '⅓ cup juice from 2 lemons (see note)',
        '6 ounces angel hair pasta, broken in half',
        '2 limes, cut into wedges',
        '4 ounces ham steak, trimmed of rind',
        '3 scallions, sliced thin on bias',
        '1 pound ziti, rigatoni, or penne',
        '1½ pounds shell-on shrimp (31 to 40 per pound)',
        '¼ cup sugar, plus more to taste',
        '4 scallions, sliced thin on the bias',
        '1 sprig fresh thyme, tied with kitchen twine',
      ]) {
        const joins = {
          'a', 'an', 'and', 'as', 'at', 'by', 'for', 'from', 'in', 'into', //
          'of', 'on', 'or', 'per', 'plus', 'the', 'to', 'with',
        };
        final title = atk.replaceAllMapped(
          RegExp(r'(?<![\w-])([a-z])([a-z]*)'),
          (m) => joins.contains(m[0]) ? m[0]! : '${m[1]!.toUpperCase()}${m[2]}',
        );
        expect(title, isNot(atk));
        expect(canonicalPrint(title), atk, reason: title);
      }
    });

    test('two amounts of one food: "pounds and ounces", a comma between two '
        'volumes', () {
      // ATK "1½ pounds small red potatoes, unpeeled" (24 ounces).
      expect(
        canonicalPrint('1 pound and 8 ounces small red potatoes, unpeeled'),
        '24 ounces small red potatoes, unpeeled',
      );
      // ATK "1 cup plus 2 tablespoons heavy cream, chilled", "1 tablespoon
      // plus 2 teaspoons soy sauce".
      same(
        '1 cup, 2 tablespoons heavy cream, chilled',
        '1 cup plus 2 tablespoons heavy cream, chilled',
      );
      same(
        '1 cup & 2 tbsp heavy cream, chilled',
        '1 cup plus 2 tablespoons heavy cream, chilled',
      );
      same(
        '1 tablespoon 2 teaspoons soy sauce',
        '1 tablespoon plus 2 teaspoons soy sauce',
      );
      // ATK "2½ cups water".
      same('2 and ½ cups water', '2½ cups water');
    });

    test('a size: a capital X, an abbreviation with a dot, a range, metric, '
        'a count\'s size in ounces', () {
      prints([
        // ATK "2 (14-ounce) cans coconut milk" (a capital X, a dot).
        ('2 X 14oz cans coconut milk', '2 (14-ounce) cans coconut milk'),
        ('2X14oz cans coconut milk', '2 (14-ounce) cans coconut milk'),
        // ATK "4 (5- to 6-ounce) bone-in, skin-on chicken thighs, trimmed",
        // its second size spaced.
        (
          '4 (5- to 6 oz) bone-in, skin-on chicken thighs, trimmed',
          '4 (5- to 6-ounce) bone-in, skin-on chicken thighs, trimmed',
        ),
        ('2 (14 oz.) cans coconut milk', '2 (14-ounce) cans coconut milk'),
        // ATK "4 (5- to 6-ounce) bone-in, skin-on chicken thighs, trimmed".
        (
          '4 (5–6 oz) bone-in, skin-on chicken thighs, trimmed',
          '4 (5–6-ounce) bone-in, skin-on chicken thighs, trimmed',
        ),
        // ATK "2 (1-pint) containers coffee ice cream" (as above).
        (
          '2 (1 pt) containers coffee ice cream',
          '2 (1-pint) containers coffee ice cream',
        ),
        // ATK "1 (4-pound) whole chicken, giblets discarded" (1.8 kg).
        (
          '1 (1.8 kg) whole chicken, giblets discarded',
          '1 (1.8-kilogram) whole chicken, giblets discarded',
        ),
        (
          '1 1.8-kg whole chicken, giblets discarded',
          '1 (1.8-kilogram) whole chicken, giblets discarded',
        ),
        // ATK "1 (15-ounce) can chickpeas, rinsed" (425 g).
        ('1 425-g can chickpeas, rinsed', '1 (425-gram) can chickpeas, rinsed'),
        // ATK "1 (1-pound) flank steak, …" as "1 16 oz flank steak".
        (
          '1 16 oz flank steak, trimmed and cut into 2-inch-wide strips with the grain, then sliced across the grain into ⅛-inch-thick slices',
          '1 (16-ounce) flank steak, trimmed and cut into 2-inch-wide strips with the grain, then sliced across the grain into ⅛-inch-thick slices',
        ),
        // ATK "1 cup whole milk", "4 cups whole milk", "1 pound ground pork",
        // "¾–1 cup (5¼ to 7 ounces) sugar" with the metric first.
        ('237 ml (1 cup) whole milk', '1 cup (237 milliliters) whole milk'),
        ('0.95 l (4 cups) whole milk', '4 cups (0.95 liter) whole milk'),
        ('454 grams (1 pound) ground pork', '1 pound (454 grams) ground pork'),
        ('149–198 grams (¾–1 cup) sugar', '¾–1 cup (149–198 grams) sugar'),
      ]);
    });

    test(
      '"of" after a size paren or a dual; a range\'s second number ends',
      () {
        prints([
          // ATK "2 (6-ounce) cans solid white tuna in water", "1 cup whole
          // milk" with its milliliters.
          (
            '2 (6-ounce) cans of solid white tuna in water',
            '2 (6-ounce) cans solid white tuna in water',
          ),
          (
            '1 cup (237 milliliters) of whole milk',
            '1 cup (237 milliliters) whole milk',
          ),
          // Synthesized: "2 or 3rd" is no range.
          ('2 or 3rd time', '2 or 3rd time'),
        ]);
      },
    );

    test('a spelled unit keeps its number agreement as printed (ATK\'s own '
        '"1¼ cup walnuts")', () {
      for (final atk in [
        '1¼ cup walnuts, toasted and chopped coarse',
        '1½ teaspoon dried oregano',
      ]) {
        expect(identical(canonicalPrint(atk), atk), isTrue, reason: atk);
      }
    });

    test('a step: only the units after a number, an abbreviation\'s dot kept '
        'where it ends a sentence, nothing else', () {
      // Real ATK steps, each itself.
      for (final step in [
        'About 45 minutes before serving, adjust an oven rack to the lower-middle position and heat the oven to 350 degrees. While the oven heats, transfer the cold brisket to a carving board. Scrape off and discard any congealed fat from the sauce, then transfer the sauce to a medium saucepan and heat over medium heat until warm, skimming any fat on the surface with a wide shallow spoon (you should have about 2 cups of sauce without onions; if necessary, simmer the sauce over medium-high heat until reduced to 2 cups). While the sauce heats, use an electric knife, chef’s knife, or carving knife to slice the brisket against the grain into ¼-inch-thick slices, trimming and discarding any excess fat, if desired; place the slices in a 13 by 9-inch baking dish. Stir the reserved onions and the vinegar into the warmed sauce and season with salt and pepper to taste. Pour the sauce over the brisket slices, cover the baking dish with foil, and bake until heated through, 25 to 30 minutes. Serve immediately.',
        'Toss kale with dressing and refrigerate for at least 20 minutes or up to 6 hours. Toss dressed kale with croutons and remaining ¼ cup Parmesan. Serve.',
        'Pour off all but 1 tablespoon fat from skillet used to sear steak. (If necessary, add oil to equal 1 tablespoon.) Add shallot and cook over medium heat until softened, 1 to 2 minutes. Stir in wine, scraping up any browned bits. Bring to simmer and cook until wine is reduced to glaze, about 3 minutes.',
      ]) {
        expect(
          identical(canonicalPrint(step, step: true), step),
          isTrue,
          reason: step,
        );
      }
      // Reprints of real ATK steps from the amount side: the dot of "Tbsp."
      // stays where a sentence ends; "c." (a one-letter unit) and "+" stay.
      const cookies =
          'Divide the dough into 16 portions, each about 3 tablespoons. Place the cookies on the prepared baking sheets, spacing them about 2 inches apart.';
      prints(step: true, [
        (cookies.replaceFirst('3 tablespoons.', '3 Tbsp.'), cookies),
        // A real ATK step's 4 cups as 32 fluid ounces, its last word.
        (
          'Pour the tomatoes with their juice into a 4-cup liquid measuring cup. Add water until the mixture measures 32 fl. oz.',
          'Pour the tomatoes with their juice into a 4-cup liquid measuring cup. Add water until the mixture measures 32 fluid ounces.',
        ),
        // A sentence of a real ATK step, its "1 cup plus 2 tablespoons"
        // reprinted.
        (
          'In a stand mixer fitted with the paddle attachment, beat the butter, 1 c. + 2 Tbsp of the sugar, and the lemon zest at medium speed until light and fluffy, about 3 minutes.',
          'In a stand mixer fitted with the paddle attachment, beat the butter, 1 c. + 2 tablespoons of the sugar, and the lemon zest at medium speed until light and fluffy, about 3 minutes.',
        ),
      ]);
    });

    test('a bullet is a dash before a space, never a dash glued to the '
        'number', () {
      same('- 2½ cups water', '2½ cups water');
      // Synthesized negative: "-2" is no bullet.
      expect(canonicalPrint('-2 cups water'), '-2 cups water');
    });
  });

  // v153 gate, the fixes after the refuting read. Every line is STATED
  // SYNTHESIZED (another site's print of an ATK food): ATK prints digits.
  group('canonicalPrint: the gate\'s prints', () {
    test('a leading number word counts, unless the next word is a noun '
        'a number joins into a name', () {
      for (final name in [
        'Five spice powder',
        'Two percent milk',
        'Seven grain bread, toasted',
        'Seven layer dip',
        'Ten minute rice',
        'Five alarm chili sauce',
        'One percent milk',
        'One hundred percent whole wheat flour',
      ]) {
        expect(canonicalPrint(name), name);
        expect(parseIngredientLine(name).amounts, isEmpty, reason: name);
      }
      expect(canonicalPrint('Two eggs'), '2 eggs');
      expect(canonicalPrint('Six ears corn'), '6 ears corn');
      expect(canonicalPrint('Two large eggs'), '2 large eggs');
      expect(
        canonicalPrint('Four boneless, skinless chicken breasts'),
        '4 boneless, skinless chicken breasts',
      );
      // No plural "s" is needed to count.
      expect(canonicalPrint('Two zucchini, sliced'), '2 zucchini, sliced');
      expect(canonicalPrint('Eight shrimp, peeled'), '8 shrimp, peeled');
      expect(canonicalPrint('Three star anise'), '3 star anise');
      // The name noun is the NEXT word, whole: "spices" counts.
      expect(canonicalPrint('Seven spices'), '7 spices');
      expect(canonicalPrint('Two whole grain rolls'), '2 whole grain rolls');
      // The ceiling: an unlisted name noun reads as a count.
      expect(
        canonicalPrint('Four cheese blend, shredded'),
        '4 cheese blend, shredded',
      );
    });

    test('a counted food keeps its count before a separated amount; a '
        'named one goes after it', () {
      // ATK prints a count with its weight in a parenthesis after the
      // food; the measured amount of a counted food is printed so and
      // weighs the line.
      expect(
        canonicalPrint('Four chicken breasts, 2 pounds'),
        '4 chicken breasts (2 pounds)',
      );
      expect(
        canonicalPrint('Four chicken thighs - 1.5 lb, trimmed'),
        '4 chicken thighs (1.5 pounds), trimmed',
      );
      expect(canonicalPrint('One onion, 200 g'), '1 onion (200 grams)');
      expect(canonicalPrint('Two eggs, 100 g'), '2 eggs (100 grams)');
      expect(
        parseIngredientLine(
          'Two onions - 300g',
        ).amounts.map((a) => '${a.quantity} ${a.unit}'),
        ['2 null', '300 gram'],
      );
      // An amount that is itself a count goes first, the name whole.
      expect(
        canonicalPrint('Three Musketeers bars - 2'),
        '2 Three Musketeers bars',
      );
      expect(
        canonicalPrint('Seven grain crackers - 4 oz'),
        '4 ounces Seven grain crackers',
      );
      // A line that opens with its own amount is no food-first line.
      expect(
        canonicalPrint('two cups flour, 240 g'),
        '2 cups flour, 240 grams',
      );
      expect(
        canonicalPrint('Two large eggs, 100 g'),
        '2 large eggs, 100 grams',
      );
      expect(
        canonicalPrint('One percent milk, 2 cups'),
        '2 cups One percent milk',
      );
      expect(
        canonicalPrint('Five spice powder - 1 tsp'),
        '1 teaspoon Five spice powder',
      );
      expect(canonicalPrint('Half and half - 1 cup'), '1 cup Half and half');
    });

    test('a range in number words is one range', () {
      expect(
        canonicalPrint('two to three tablespoons olive oil'),
        '2–3 tablespoons olive oil',
      );
      expect(
        canonicalPrint('one or two garlic cloves, minced'),
        '1–2 garlic cloves, minced',
      );
      final read = parseIngredientLine('two or three sprigs thyme');
      expect((read.amounts.single.quantity, read.item), ('2–3', 'thyme'));
      // A range that ends in a digit, with or without a separated amount.
      expect(canonicalPrint('Two to 3 tablespoons oil'), '2–3 tablespoons oil');
      expect(canonicalPrint('Six to 8 chicken thighs'), '6–8 chicken thighs');
      expect(
        canonicalPrint('Two to three onions, 300 g'),
        '2–3 onions, 300 grams',
      );
    });

    test('a comma before three digits is a decimal one before kilograms '
        'and liters, a thousands one before the small units', () {
      expect(
        canonicalPrint('1,250 kg all-purpose flour'),
        '1.250 kilograms all-purpose flour',
      );
      expect(canonicalPrint('1,500 l water'), '1.500 liters water');
      expect(canonicalPrint('1,500 g flour'), '1500 grams flour');
      expect(canonicalPrint('1,000 ml water'), '1000 milliliters water');
      expect(canonicalPrint('1,500 lb beef'), '1500 pounds beef');
    });

    test('a weight right after a piece\'s size is the size again', () {
      expect(
        canonicalPrint('Four 6 oz (170 g) skinless salmon fillets'),
        '4 (6-ounce) skinless salmon fillets',
      );
      expect(
        canonicalPrint('1 (14 oz) (400 g) can diced tomatoes'),
        '1 (14-ounce) can diced tomatoes',
      );
      // Not after the food: ATK's own trailing weight is the line's.
      const atk = '2 (6-ounce) skinless salmon fillets (about 12 ounces)';
      expect(canonicalPrint(atk), atk);
    });

    test('a tin after its food is a can, the same when printed twice', () {
      final once = canonicalPrint('Chickpeas, 2 tins');
      expect(once, '2 cans Chickpeas');
      expect(canonicalPrint(once), once);
      expect(
        canonicalPrint('Chopped tomatoes - 1 tin'),
        '1 can Chopped tomatoes',
      );
      // Title Case too: the tin is read before the case is lowered.
      final titled = canonicalPrint('Chopped Tomatoes, 2 Tins, Drained');
      expect(titled, '2 cans chopped tomatoes, drained');
      expect(canonicalPrint(titled), titled);
      // Capitals: the can is spelled as the vocabulary spells it.
      expect(canonicalPrint('2 TINS chickpeas'), '2 cans chickpeas');
    });

    test('a fraction after a food is never cut at its slash', () {
      // Words after the unit with no comma: no food-first line, and the
      // number before the slash is no amount of its own (STATED
      // SYNTHESIZED: another site's "Milk - 1/2 cup warm"; ATK 0755
      // (blueberry-scones)|2 prints "½ cup whole milk").
      for (final line in [
        'Milk - 1/2 cup warm',
        'Butter: 1/2 cup melted',
        'Saffron - 1/32 teaspoon crumbled',
      ]) {
        expect(canonicalPrint(line), line);
        expect(parseIngredientLine(line).amounts, isEmpty, reason: line);
      }
      // The fraction whole, where the line is food-first.
      expect(
        canonicalPrint('Butter: 1/2 cup, melted'),
        '1/2 cup Butter, melted',
      );
      expect(canonicalPrint('Flour - 1 1/2 cups'), '1 1/2 cups Flour');
      // A count before a spaced slash is still the count, whatever the
      // second print of the amount (STATED SYNTHESIZED).
      expect(canonicalPrint('Eggs - 2 / 100 g'), '2 Eggs / 100 grams');
      expect(canonicalPrint('Garlic - 2 / 10 g'), '2 Garlic / 10 grams');
      for (final line in ['Eggs - 2 / 100 g', 'Garlic - 2 / 10 g']) {
        expect(
          parseIngredientLine(line).amounts.first.quantity,
          '2',
          reason: line,
        );
      }
      // A slash after the unit is a second print of the amount.
      expect(
        canonicalPrint('Butter 100g/3.5oz'),
        '3.5 ounces (100 grams) Butter',
      );
    });

    test('a parenthesis or a percent in a food-first name is the food\'s', () {
      expect(
        canonicalPrint('Butter (82% fat), 250 g'),
        '250 grams Butter (82% fat)',
      );
      expect(
        canonicalPrint('Dark chocolate (70%), 200 g'),
        '200 grams Dark chocolate (70%)',
      );
      expect(
        canonicalPrint('Milk, 3.5% fat, 500 ml'),
        '500 milliliters Milk, 3.5% fat',
      );
      // A baker's percentage after the amount is still dropped.
      expect(
        canonicalPrint('Bread flour 1000 g 100%'),
        '1000 grams Bread flour',
      );
      // A parenthesis that holds the amount is no name.
      expect(canonicalPrint('Butter (250 g)'), 'Butter (250 grams)');
    });

    test('an old trade size of a can is its size, never a count of the '
        'food', () {
      expect(
        canonicalPrint('1 #2 can crushed pineapple'),
        '1 can (#2) crushed pineapple',
      );
      expect(
        canonicalPrint('2 No. 10 cans crushed tomatoes'),
        '2 cans (No. 10) crushed tomatoes',
      );
      final read = parseIngredientLine('1 #303 can corn, drained');
      expect(read.amounts.single.unit, 'can');
      expect(read.amounts.single.quantity, '1');
      // A half size, as a glyph or spelled out.
      expect(canonicalPrint('1 #2½ can peaches'), '1 can (#2½) peaches');
      expect(canonicalPrint('1 #2 1/2 can peaches'), '1 can (#2 1/2) peaches');
      // A number sign with no can is left alone.
      expect(canonicalPrint('2 #1 russet potatoes'), '2 #1 russet potatoes');
    });

    // gate round 2 (mut2_shared): each case kills a mutant no test saw. Every
    // input is a STATED amount-side reprint (synthesized) of the real ATK
    // line quoted with it; ATK prints digits, so a number word or an "a" is
    // the reprint's.
    test('a range in number words counts before a size paren', () {
      // ATK 0070-skillet-chicken-fajitas: "8–12 (6-inch) flour tortillas,
      // warmed". No plural comes before the paren: only "to twelve" counts.
      const atk = '8–12 (6-inch) flour tortillas, warmed';
      expect(
        canonicalPrint('eight to twelve (6-inch) flour tortillas, warmed'),
        atk,
      );
    });

    test('a weight after a size that is no weight stays the line\'s', () {
      // ATK 0434-salade-lyonnaise: "1 (½-inch-thick) slice pancetta (about
      // 5 ounces)"; the reprint prints the weight before the food.
      const atk = '1 (½-inch-thick) slice pancetta (about 5 ounces)';
      const reprint = '1 (½-inch-thick) (about 5 oz) slice pancetta';
      expect(
        canonicalPrint(reprint),
        '1 (½-inch-thick) (about 5 ounces) slice pancetta',
      );
      Amount ounces(String line) => parseIngredientLine(
        line,
      ).amounts.singleWhere((a) => a.unit == 'ounce');
      expect(ounces(reprint), ounces(atk));
    });

    test('"a" before a unit, a size or a count unit is one, not a food', () {
      // ATK 0028-chicken-and-sausage-gumbo: "1 cup (5 ounces) all-purpose
      // flour".
      expect(
        canonicalPrint('A cup all-purpose flour, 5 oz'),
        '1 cup all-purpose flour, 5 ounces',
      );
      // ATK 0026-harira-moroccan-lentil-and-chickpea-soup: "1 (15-ounce) can
      // chickpeas, rinsed".
      expect(
        canonicalPrint('A can chickpeas, 15 oz, rinsed'),
        '1 can chickpeas, 15 ounces, rinsed',
      );
      // ATK 0335-pasta-with-cauliflower-bacon-and-bread-crumbs: "1 large head
      // cauliflower (3 pounds), cored and cut into 1-inch florets".
      expect(
        canonicalPrint(
          'A large head cauliflower, 3 lb, cored and cut into 1-inch florets',
        ),
        '1 large head cauliflower, 3 pounds, cored and cut into 1-inch '
        'florets',
      );
    });

    // gate round 3 (mut3): each case kills a mutant of the second fix round
    // that no test saw.
    test('"thousand" after a number word is the food\'s name', () {
      // STATED SYNTHESIZED negative input: no ATK line names the dressing
      // (0310-best-old-fashioned-burgers names a "Thousand Island–style
      // dressing" in its prose only); the name must not read as a count.
      const name = 'One thousand island dressing';
      expect(canonicalPrint(name), name);
      expect(parseIngredientLine(name).amounts, isEmpty);
    });

    test('a range from "half a" to "one" is one range', () {
      // ATK 1124-blackened-chicken: "½–1 teaspoon cayenne pepper",
      // reprinted from the amount side in words (STATED SYNTHESIZED).
      const atk = '½–1 teaspoon cayenne pepper';
      expect(canonicalPrint('half a to one teaspoon cayenne pepper'), atk);
      expect(
        parseIngredientLine('half a to one teaspoon cayenne pepper').amounts,
        parseIngredientLine(atk).amounts,
      );
    });

    test('an old trade size of a can reads in any case', () {
      // ATK 0357-spaghetti-and-meatballs: "1 (28-ounce) can crushed
      // tomatoes", reprinted from the amount side by its trade size (a No.
      // 2½ can holds 28 ounces; STATED SYNTHESIZED), lower case.
      const reprint = '1 no. 2½ can crushed tomatoes';
      expect(canonicalPrint(reprint), '1 can (no. 2½) crushed tomatoes');
      final read = parseIngredientLine(reprint).amounts.single;
      expect((read.quantity, read.unit), ('1', 'can'));
    });
  });
}
