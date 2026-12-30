import '../model/recipe.dart';
import 'quantity.dart';

/// How much a [ParsedIngredient] should be trusted.
///
/// Drives the recipe editor's per-line chips and the legacy importer's
/// review routing.
enum ParseConfidence {
  /// Clean split — safe to accept as-is.
  parsed,

  /// Amounts were found but the line hit a known-hard shape (a leading
  /// `(14.5-ounce)` size descriptor, an `or` alternative, a missing item,
  /// a unit-like token the vocabulary doesn't recognize) — show the result
  /// but ask a human to check it.
  check,

  /// No amounts on the line (`Confectioners' sugar, for dusting`,
  /// `Salt and pepper`) — item/prep may still be filled in.
  none,
}

/// Result of parsing one raw ingredient line with [parseIngredientLine].
///
/// The raw line itself is not repeated here — callers pair the result with
/// the line they passed in (see [IngredientLine], which keeps `raw` verbatim
/// next to these fields).
class ParsedIngredient {
  const ParsedIngredient({
    this.amounts = const [],
    this.item,
    this.prep,
    required this.confidence,
  });

  /// 0, 1, or 2 amounts; dual lines (`1¾ cups (8¾ ounces) flour`) carry the
  /// as-listed measure flagged primary plus its equivalent.
  final List<Amount> amounts;

  /// The ingredient name (text before the first top-level comma), with any
  /// leading parenthetical size descriptor re-attached
  /// (`(15-ounce) chickpeas`).
  final String? item;

  /// Prep instructions (text after the item/prep comma boundary).
  final String? prep;

  final ParseConfidence confidence;
}

/// Splits a raw ingredient line (`1¾ cups (8¾ ounces) unbleached
/// all-purpose flour`) into structured [Amount]s, item, and prep.
///
/// This is a port of the Recipe Extraction project's Python
/// `ingredient_parser` — the module that produced the corpus — so its output
/// agrees with the stored corpus extraction on >99% of the 16,510 real
/// ingredient lines (see `test/ingredient_parser_test.dart` for the measured
/// rates). It deliberately improves on the extractor in one place: the
/// extractor could not match multi-word units, so the corpus stores its
/// seven `fluid ounce` lines misparsed (count, unit glued to the item);
/// this parser reads them correctly. The semantics, in the order applied:
///
/// * **Quantity** — a leading number in any corpus spelling: integer (`12`),
///   decimal, ASCII or unicode fraction (`3/4`, `¾`), mixed number (`1 3/4`,
///   `1¾`), or a dash range of two such numbers (`4–10`, `1½–2`). Kept as a
///   string with unicode fractions normalized to ASCII (`'1 3/4'`); ranges
///   keep their dash verbatim. A hyphen followed by letters is not a range,
///   so `(8-ounce)` package sizes never bleed into the quantity.
/// * **Unit** — the first token(s) after the quantity when they spell a
///   known cooking unit, canonicalized to singular (`cups` → `cup`);
///   recognized abbreviations (`tbsp`) expand and multi-word units are
///   matched longest-first (`8 fluid ounces` → `fluid ounce`). Units
///   classify as volume, weight, or count (containers like `can` and
///   `clove` are counts, as are unitless lines: `5 large eggs` → count,
///   unit null; `Pinch salt` → count with an empty-string quantity,
///   matching the YAML codec's convention). The whole vocabulary — names,
///   abbreviations, classification — lives in [_unitVocabulary]; the
///   parenthetical-equivalent regexes below derive from the same table.
/// * **Item / prep** — split at the first top-level comma (commas inside
///   parentheses don't count) after any leading compound-adjective clauses,
///   so `boneless, skinless chicken breasts, trimmed` keeps `boneless,
///   skinless chicken breasts` together as the item.
/// * **Dual amounts** — a parenthetical weight or volume *equivalent*
///   (`1 cup (7 ounces) sugar`, `1 pound cheddar (about 4 cups)`,
///   `1 cup (240 ml) milk`) becomes a secondary non-primary [Amount] and is
///   stripped from item/prep; `about` marks it [Amount.approximate]. One
///   exception: an `about`-marked equivalent of the *same* measure as the
///   primary (`1 pint grape tomatoes, quartered (about 1½ cups)`) is a
///   yield restatement and folds into the primary's approximate flag.
///   Hyphenated package sizes (`(8-ounce)`) are not equivalents and stay on
///   the item.
/// * **Confidence** — [ParseConfidence.none] when no amounts were found;
///   [ParseConfidence.check] when the line hit a shape the extractor
///   routinely got wrong (leading parenthetical size descriptor, `or`
///   alternatives, missing item) or the token after the quantity looks
///   unit-like but isn't in the vocabulary (`2 Tb sugar` must not silently
///   read as two of something); [ParseConfidence.parsed] otherwise.
ParsedIngredient parseIngredientLine(String line) {
  // Whitespace trimmed and its runs collapsed to one space HERE, once, before
  // any regex reads the line: a 1,000-character line of spaces made the
  // lazy-with-space runs below (`_parenMeasureRe`, `_fracCls`) super-linear
  // (Run 055 D1). The corpus prints no run, so no parse changes.
  final raw = canonicalPrint(normalizeLineWhitespace(line));
  // 1. Leading quantity (the publisher's number span, recovered from text).
  String? quantity;
  var rest = raw.trim();
  final quantityMatch = _quantityRe.firstMatch(raw);
  if (quantityMatch != null) {
    quantity = quantityMatch.group(1);
    rest = raw.substring(quantityMatch.end).trim();
  }

  rest = _normalizeFractions(rest);
  var low = false;

  // 2. Leading parenthetical size descriptor, e.g. `(14.5-ounce) can ...` —
  // a known hard case, always routed to review.
  String? size;
  final sizeMatch = _leadingParenRe.firstMatch(rest);
  if (sizeMatch != null) {
    size = sizeMatch.group(1)!.trim();
    rest = sizeMatch.group(2)!.trim();
    low = true;
  }

  // 3. Unit = leading token(s), stripped BEFORE splitting item/prep (so a
  // unit prefix like `pounds` doesn't hide a leading adjective clause
  // `bone-in`). Longest window first so a multi-word unit (`fluid ounces`)
  // beats its first word.
  String? unit;
  final tokens = rest.split(_whitespaceRe).where((t) => t.isNotEmpty).toList();
  // The cook's capital T (tablespoon) and small t (teaspoon): case is the
  // whole difference, so read before [_matchUnit] lowercases ("1 T coconut
  // oil").
  if (quantity != null && tokens.length > 1) {
    unit = const {'T': 'tablespoon', 't': 'teaspoon'}[tokens.first];
    if (unit != null) rest = tokens.sublist(1).join(' ');
  }
  for (var n = _maxUnitWords; n >= 1 && unit == null; n--) {
    if (tokens.length < n) continue;
    unit = _matchUnit(tokens.take(n).join(' '));
    if (unit != null) rest = tokens.sublist(n).join(' ');
  }
  // A unit-like but unrecognized token right after the quantity means the
  // count classification below is a guess — route to review.
  if (unit == null &&
      quantity != null &&
      tokens.isNotEmpty &&
      _looksUnitLike(tokens.first)) {
    low = true;
  }

  // 4. Item/prep at the first top-level comma after leading adjectives.
  var (:item, :prep) = _splitItemPrep(rest);

  // `or` alternatives are ambiguous to split -> flag for review.
  if (item != null && _orWordRe.hasMatch(item)) low = true;

  // Re-attach the size descriptor to the item so nothing is lost.
  if (size != null) item = item == null ? '($size)' : '($size) $item';

  // 5. Dual measurement: pull a parenthetical weight/volume equivalent out
  // of the item/prep text into typed amounts.
  final (:weight, :volume, :strip) = _extractMeasures(raw);
  if (strip.isNotEmpty) {
    item = _stripSubstrings(item, strip);
    prep = _stripSubstrings(prep, strip);
  }

  if (item == null) low = true;

  final amounts = _buildAmounts(
    quantity == null ? null : _normalizeFractions(quantity),
    unit,
    weight,
    volume,
  );
  return ParsedIngredient(
    amounts: amounts,
    item: item,
    prep: prep,
    confidence: amounts.isEmpty
        ? ParseConfidence.none
        : (low ? ParseConfidence.check : ParseConfidence.parsed),
  );
}

// --- the canonical print ------------------------------------------------------

/// [text] in the one print every reader of a line or a step already
/// understands (the ATK book's): "200g/7oz plain flour" -> "7 ounces (200
/// grams) plain flour", "2 x 400g tins tomatoes" -> "2 (400-gram) cans
/// tomatoes", "1 to 2 tbsp oil" -> "1–2 tablespoons oil". [text] itself when
/// nothing is respelled: the identity on every ATK step and on every ATK
/// line but the four that print a bare size ("1 5-pound …" reads "1
/// (5-pound) …"; pinned over the corpus). A closed vocabulary — units, number words, separators,
/// bullets, Title Case; never a food. For a [step] only the units after a number are
/// respelled (no single-letter unit: "200C" is an oven). The stored raw line
/// and step stay as printed; [parseIngredientLine] and the server's readers
/// read this.
String canonicalPrint(String text, {bool step = false}) {
  // One spelling of a number first: "1⁄2" -> "1/2", "1,5 kg" -> "1.5 kg",
  // "1,500 g" -> "1500 g", "1-1/2 cups" -> "1 1/2 cups".
  // Each of the four needs what [_oddNumberRe] finds: one pass over a long
  // step, not five.
  var t = !_oddNumberRe.hasMatch(text)
      ? text
      : text
            .replaceAll('\u2044', '/')
            // "1,250 kg" is 1.25 kilograms: no recipe weighs a ton.
            .replaceAllMapped(
              _thousandsRe,
              (m) => _bigUnitRe.hasMatch(m[3]!)
                  ? '${m[1]}.${m[2]}'
                  : '${m[1]}${m[2]}',
            )
            .replaceAllMapped(_spacedThousandRe, (m) => '${m[1]}000')
            .replaceAllMapped(_decimalCommaRe, (m) => '${m[1]}.${m[2]}')
            .replaceAllMapped(_dashedMixedRe, (m) => '${m[1]} ${m[2]}');
  // A Title Case line ("4 Slices Hearty White Bread, Crusts Removed",
  // "4 (8-Inch) Pitas") reads lower case, as ATK prints its lines; not a
  // bare title ("1 Vegan Cilantro Sauce", a sub-recipe).
  bool titled(String t) =>
      !_lowerWordRe.hasMatch(t) &&
      _capitalWordRe.hasMatch(t) &&
      t.contains(RegExp('[,(]'));
  final title = !step && titled(t);
  if (!step) {
    t = t
        .replaceFirst(_bulletRe, '')
        // "(1 tin drained, 1 tin undrained)", "Chickpeas, 2 tins": every
        // counted tin is a can — before the food-first rule reads the unit.
        .replaceAllMapped(_tinRe, (m) => 'can${m[1]!.toLowerCase()}')
        .replaceFirst(_approximatelyRe, '')
        .replaceFirst(_asNeededRe, '')
        .replaceFirstMapped(_foodFirstRe, _amountFirst)
        .replaceFirstMapped(_numberWordRe, (m) {
          final second = m[3] == null
              ? ''
              : '${m[2]}${_numberWords[m[3]!.toLowerCase()]}';
          return '${_numberWords[m[1]!.toLowerCase()]}$second';
        })
        .replaceFirstMapped(
          _andPartRe,
          (m) => m[2] == null ? '${m[1]} ' : '${m[1]}½',
        )
        .replaceFirstMapped(_timesRe, (m) => '${m[1]} x ')
        .replaceFirstMapped(_canNumberRe, (m) => '${m[1]} ${m[3]} (${m[2]})')
        .replaceFirstMapped(_shortUnitRe, (m) {
          final unit = _shortUnits[m[2]!.toLowerCase()]!;
          return unit.isEmpty ? '${m[1]} ' : '${m[1]} $unit${m[3]}';
        })
        .replaceFirstMapped(_levelRe, (m) => '${m[1]} ')
        .replaceFirstMapped(_lengthRe, _inInches)
        // An abbreviated size after a count is a per-piece size, as ATK
        // hyphenates it: "2 (14 oz) cans" -> "2 (14-ounce) cans".
        .replaceAllMapped(
          _abbrSizeRe,
          (m) => '${m[1]} (${m[2]}-${_sizeUnits[m[3]!.toLowerCase()]})',
        )
        // "2 cans (15 oz) chickpeas" -> "2 (15-ounce) cans chickpeas".
        .replaceFirstMapped(
          _containerSizeRe,
          (m) => '${m[1]} (${m[3]}-${_sizeUnits[m[4]!.toLowerCase()]}) ${m[2]}',
        );
  }
  t = t.replaceAllMapped(_printedUnitRe, (m) => _respelled(m, step: step));
  if (step) return t == text ? text : t;
  // After the units: "2 T Butter, Softened" is tablespoons by its capital.
  if (title) t = t.toLowerCase();
  t = t
      .replaceAllMapped(_rangeWordRe, (m) => '${m[1]}${m[2]}–')
      .replaceAllMapped(_poundsOuncesRe, (m) {
        final ounces = int.parse(m[1]!) * 16 + (int.tryParse(m[2]!) ?? 0);
        return '$ounces${m[3]} ounces';
      })
      .replaceFirstMapped(_twoPartRe, (m) => '${m[1]} plus ')
      .replaceFirstMapped(_xPackageRe, (m) {
        final unit = m[3]!.toLowerCase().replaceFirst(RegExp(r's$'), '');
        return '${m[1]} (${m[2]}-$unit) ';
      })
      .replaceFirstMapped(_sizeFirstRe, (m) {
        final unit = (m[2] ?? m[3]!).replaceFirst(RegExp(r's$'), '');
        return '1 (${m[1]}-$unit) ';
      })
      .replaceFirstMapped(_countSizeRe, (m) {
        final unit = m[3]!.replaceFirst(RegExp(r's$'), '');
        // A metric size ATK never prints bare: in parentheses.
        return unit.endsWith('gram')
            ? '${m[1]} (${m[2]}-$unit) '
            : '${m[1]} ${m[2]}-$unit ';
      })
      .replaceFirstMapped(_containerRe, (m) {
        final unit = _containers[m[2]!.toLowerCase()]!;
        return '${m[1]}$unit${m[3]!.isEmpty ? '' : 's'}';
      })
      .replaceFirstMapped(_bareSizeRe, (m) => '${m[1]} (${m[2]}) ')
      .replaceFirstMapped(_sizeTwinRe, (m) => '${m[1]} ')
      .replaceFirstMapped(_slashSumRe, (m) => '${m[1]} (${m[2]})')
      .replaceFirstMapped(_slashDualRe, (m) => '${m[1]} (${m[2]})')
      .replaceFirstMapped(_metricFirstRe, (m) => '${m[2]} (${m[1]})')
      .replaceFirstMapped(_cloveRe, (m) => '${m[1]}${m[3]} clove${m[2]}')
      .replaceAll(_plusSignRe, ' plus ')
      .replaceFirstMapped(_ofRe, (m) => '${m[1]} ');
  // A size this print put in parentheses ("12-Oz Bag Chocolate Chips"):
  // the same answer when read twice.
  if (t != text && titled(t)) t = t.toLowerCase();
  return t == text ? text : t;
}

/// What every odd spelling of a number holds: a fraction slash, a digit
/// then a comma or a hyphen then a digit or a fraction, or " 000".
final RegExp _oddNumberRe = RegExp('\u2044|\\d[,-][\\d$_frc]|\\d 000');

/// "1,500 g": a thousands comma, before a unit only.
final RegExp _thousandsRe = RegExp(
  '(?<![\\d.,])([1-9]\\d{0,2}),(\\d{3})(?=\\s?$_unitSpellings\\b)',
  caseSensitive: false,
);

/// A kilogram or a liter, however spelled ([_unitSpellings]).
final RegExp _bigUnitRe = RegExp(r'^(?:k|l(?:t|i|$))', caseSensitive: false);

/// "2 000 g": a spaced thousand, before a unit only (no size is "000").
// ponytail: "1 500 g flour" stays one 500-gram piece — the same print as
// "2 200 g steaks"; a rule if a source prints spaced thousands.
final RegExp _spacedThousandRe = RegExp(
  '(?<![\\d.,/])([1-9]\\d{0,2}) 000(?=\\s?$_unitSpellings\\b)',
  caseSensitive: false,
);

/// "1,5 kg", "0,5 l": a decimal comma, before a unit only.
final RegExp _decimalCommaRe = RegExp(
  '(?<![\\d.,])(\\d{1,2}),(\\d{1,3})(?=\\s?$_unitSpellings\\b)',
  caseSensitive: false,
);

/// "1-1/2 cups", "2-½ lb": a mixed number, never a range down to a fraction.
final RegExp _dashedMixedRe = RegExp(
  '(?<![\\w./$_frc-])(\\d+)-(\\d/\\d+|[$_frc])(?![\\d/])',
);

/// "~200g", "about 2 cups", "approx. 1 lb", "scant 1 cup", "a heaping 1
/// cup", "just under 1 cup" before the amount.
final RegExp _approximatelyRe = RegExp(
  '^(?:~|≈|(?:about|approx\\.?|approximately|around|roughly|nearly|almost'
  '|just (?:under|over)'
  '|(?:an? )?(?:scant|generous|heaping|heaped|rounded|level)) )\\s*'
  '(?=[\\d$_frc.])',
  caseSensitive: false,
);

/// "0 as needed Salt", "As needed: oil": no amount, the food alone.
final RegExp _asNeededRe = RegExp(
  r'^(?:0 )?as needed:? (?=\S)',
  caseSensitive: false,
);

/// The food before its amount: "Flour - 200 g", "Butter 100g (softened)",
/// "Garlic: 2-3 cloves", "Onion – 1 large, chopped", "Bread flour 1000 g
/// 100%". With no separator it takes a unit ("Juice of 1 lemon" stays); the
/// line ends there, or goes on with a comma, a parenthesis or a slash; the
/// food ends in no joining word ("Salt plus 1 teaspoon"). Not a line that
/// opens with a number word and its own amount: a number, a unit or a size
/// after the word ("Four 6 oz (170 g) fillets", "two cups flour, 240 g",
/// "two large eggs"), or a range ("two to three …").
final RegExp _foodFirstRe = RegExp(
  '^(?!(?:half|one|two|three|four|five|six|seven|eight|nine|ten|eleven|twelve'
  '|an?)\\s+(?:[\\d$_frc]|(?:small|medium|large|an?)\\b|$_unitWords\\b'
  '|$_countUnits\\b)'
  '|(?:$_wordNumbers)\\s+(?:to|or) (?:[\\d$_frc]|(?:$_wordNumbers)\\b)'
  '|(?:heaped|heaping|scant|generous|level|rounded|another|up)\\b)'
  // A parenthesis ("Butter (82% fat), 250 g") or a percent ("Milk, 3.5%
  // fat, 500 ml") is the food's own word too.
  '([A-Za-z\u00C0-\u024F](?:[^\\d$_frc(\\[:]|\\([^()\\[\\]]{0,30}\\)'
  '|\\d+(?:\\.\\d+)?\\s?%){0,60}?)'
  '(?<!\\b(?:of|from|for|plus|and|or|with|in|into|per|to|by|at|about|x))'
  '(?:(\\s*:\\s*|\\s+[-–—]\\s+)|\\s+)'
  '($_printedNumber(?:\\s*[-–]\\s*$_printedNumber)?)'
  // A number is never cut at a slash that touches both it and a digit, a
  // fraction's ("Milk - 1/2 cup warm"); a slash with a space on either
  // side starts a second print of the amount ("Eggs - 2 / 100 g").
  '(?!/\\d)'
  '(\\s?(?:$_unitSpellings|$_countUnits|ea|gr|pkg|stk)(?:\\.|\\b)'
  '(?:\\s?/\\s?$_printedNumber\\s?$_unitSpellings\\b)?'
  '|\\s(?:small|medium|large)\\b)?'
  '(?:\\s+\\d+(?:\\.\\d+)?\\s?%)?(?=\\s*(?:\$|[,(/]))(.*)\$',
  caseSensitive: false,
);

/// [_foodFirstRe]'s match, the amount first; itself when neither a
/// separator nor a unit marks the number as an amount ("Pasta 100"). A food
/// that a number word counts ([_numberWordRe]: "Four chicken thighs - 1.5
/// lb", "One onion, 200 g") keeps its count, and the measured amount weighs
/// it as ATK prints a count with its weight: "4 chicken thighs (1.5 pounds)". A
/// name's own number ("Five spice powder - 1 tsp") and an amount that is
/// itself a count ("Three Musketeers bars - 2") go amount first.
String _amountFirst(Match m) {
  if (m[2] == null && m[4] == null) {
    return m[0]!;
  }
  final food = m[1]!.trim().replaceFirst(RegExp(r',$'), '');
  final word = _numberWordRe.matchAsPrefix(food);
  return word != null && word[3] == null && _measuredRe.hasMatch(m[4] ?? '')
      ? '${_numberWords[word[1]!.toLowerCase()]}${food.substring(word.end)}'
            ' (${m[3]}${m[4]})${m[7]}'
      : '${m[3]}${m[4] ?? ''} $food${m[7]}';
}

/// A weight or volume unit, as [_foodFirstRe] captures it after the number.
final RegExp _measuredRe = RegExp('^\\s?$_unitWords\\b', caseSensitive: false);

/// "2 and 1/2 cups", "1 and a half cups": one mixed number.
final RegExp _andPartRe = RegExp(
  '^(\\d+) and (?:(a half\\b)|(?=\\d/\\d|[$_frc]))',
  caseSensitive: false,
);

/// A count's abbreviation before its food: "1 pkg. yeast", "4 ea eggs".
const Map<String, String> _shortUnits = {
  'pkg': 'package', 'pkgs': 'packages', 'pkt': 'packet', //
  'pkts': 'packets', 'stk': 'stick', 'stks': 'sticks',
  'doz': 'dozen', 'env': 'envelope', 'ea': '', 'each': '',
};

final RegExp _shortUnitRe = RegExp(
  '^($_printedNumber(?:\\s*[-–]\\s*$_printedNumber)?) ?'
  '(pkgs?|pkts?|stks?|doz|env|each|ea)\\.?( )',
  caseSensitive: false,
);

/// "1 heaped tbsp", "2 level tsp": the plain spoon.
// ponytail: a heaped spoon weighs as a level one; a factor if one is ever
// sourced.
final RegExp _levelRe = RegExp(
  '^($_printedNumber(?:\\s*[-–]\\s*$_printedNumber)?) '
  '(?:heaped|heaping|rounded|level|scant|generous) '
  '(?=$_unitSpellings\\b)',
  caseSensitive: false,
);

/// "1-inch piece ginger", "2.5cm piece of ginger", "1 x 5cm/2in knob …": a
/// length before a piece, in inches (centimeters to the half inch), as ATK
/// prints it ("1 (1-inch) piece ginger").
final RegExp _lengthRe = RegExp(
  '^(?:(\\d+) (?:x )?)?($_printedNumber)[ -]?(cm|in(?:ch)?|["”″])'
  '(?: ?/ ?$_printedNumber[ -]?(?:cm|in(?:ch)?|["”″]))? '
  '(?:piece|knob|chunk|length)(s?)(?: of)? ',
  caseSensitive: false,
);

String _inInches(Match m) {
  var count = m[1];
  var inches = m[2]!;
  // "1 1/2-inch piece ginger" is one piece of 1½ inches ("2 ½-inch pieces"
  // and "2 x ½-inch piece" are two).
  if (count != null &&
      m[4]!.isEmpty &&
      !m[0]!.contains(' x ') &&
      RegExp('^(?:\\d/\\d+|[$_frc])\$').hasMatch(inches)) {
    inches = '$count ${_vulgar[inches] ?? inches}'.replaceFirst(
      RegExp(' (?=[$_frc])'),
      '',
    );
    count = null;
  }
  if (m[3]!.toLowerCase() == 'cm') {
    final halves = ((parseQuantity(inches) ?? 0) / 2.54 * 2).round();
    if (halves == 0) return m[0]!;
    final whole = halves ~/ 2;
    inches = '${whole == 0 ? '' : whole}${halves.isOdd ? '½' : ''}';
  }
  return '${count ?? 1} ($inches-inch) piece${m[4]} ';
}

const Map<String, String> _vulgar = {
  '1/2': '½', '1/4': '¼', '3/4': '¾', '1/3': '⅓', '2/3': '⅔', //
};

/// "1 pound 8 ounces", "2 pounds, 4 ounces": one weight.
final RegExp _poundsOuncesRe = RegExp(
  '(?<![\\w.$_frc–-])(?<!\\d/)(\\d{1,4}) pounds?,? (?:and )?'
  '(?=[\\d$_frc])(\\d{0,2})((?:\\.\\d+|[$_frc])?) ounces?\\b',
);

/// "1 cup 2 tablespoons", "1 cup and 2 tablespoons": ATK's "plus".
final RegExp _twoPartRe = RegExp(
  '^($_printedNumber (?:cups?|tablespoons?)),? (?:and |& )?'
  '(?=$_printedNumber (?:cups?|tablespoons?|teaspoons?)\\b)',
);

/// A printed unit's spelling (lowercase, no dots; a plural "s" is cut by
/// [_respelled]) -> the unit spelled out. Capital T and small t are read by
/// case in [_respelled].
const Map<String, String> _printedUnits = {
  'tsp': 'teaspoon', 't': 'teaspoon', //
  'tbsp': 'tablespoon', 'tbs': 'tablespoon',
  'tbl': 'tablespoon', 'tblsp': 'tablespoon', 'c': 'cup',
  'oz': 'ounce', 'lb': 'pound',
  'g': 'gram',
  'gr': 'gram',
  'gramme': 'gram',
  'kg': 'kilogram',
  'kilo': 'kilogram', 'kilogramme': 'kilogram',
  'ml': 'milliliter', 'millilitre': 'milliliter',
  'l': 'liter', 'ltr': 'liter', 'litre': 'liter',
  'dl': 'deciliter', 'decilitre': 'deciliter',
  'cl': 'centiliter', 'centilitre': 'centiliter',
  'qt': 'quart', 'pt': 'pint',
  'gal': 'gallon', 'floz': 'fluid ounce',
  'dsp': 'dessertspoon',
};

/// The units [canonicalPrint] spells out (the printed spellings above and
/// the spelled-out names, any case): longest first.
const String _unitSpellings =
    '(fl\\.? ?oz|fluid ounces?|dessertspoons?|tablespoons?|teaspoons?'
    '|kilogrammes?|kilograms?|grammes?|grams?|millilit(?:er|re)s?'
    '|decilit(?:er|re)s?|centilit(?:er|re)s?|lit(?:er|re)s?|quarts?|pints?'
    '|gallons?|ounces?|pounds?|cups?|kilos?|tbsps?|tblsp|tbl|tbs|tsps?|ozs?'
    '|lbs?|kgs?|mls?|ltr|dl|cl|qts?|pts?|gals?|dsp|gr|g|l|c|t)';

/// [_unitSpellings], capturing nothing.
final String _unitWords = '(?:${_unitSpellings.substring(1)}';

/// The spelled-out units [canonicalPrint] writes.
const String _spelledUnits =
    '(?:fluid ounces?|dessertspoons?|tablespoons?|teaspoons?|kilograms?'
    '|grams?|milliliters?|deciliters?|centiliters?|liters?|quarts?|pints?'
    '|gallons?|ounces?|pounds?|cups?)';

/// One printed number: "1 1/2", "1/2", "1½", "1.5", "½", ".5".
final String _printedNumber =
    '(?:\\d+\\s+\\d+/\\d+|\\d+/\\d+|\\d+(?:\\.\\d+)?\\s?[$_frc]'
    '|\\d+(?:\\.\\d+)?|[$_frc]|\\.\\d+)';

/// A number, then a printed unit glued, spaced or hyphenated ("200g", "2
/// tbsp", "14.5-oz", "1 Cup", "8 oz.").
final RegExp _printedUnitRe = RegExp(
  '(?<![\\w.])($_printedNumber)(\\s?|-)$_unitSpellings(\\.)?'
  // No letter after it, an accented one either ("4 gâteaux"), and no
  // one-letter unit before a hyphened word ("2 T-bone steaks").
  '(?![\\w\u00C0-\u024F])(?!(?<= [a-z])-[a-z])',
  caseSensitive: false,
);

/// [_printedUnitRe]'s match respelled: "2 tablespoons", "200 grams",
/// "14.5-ounce" (a hyphenated size is singular and a weight: ATK prints
/// "(750-ml)"). The match itself when nothing changes.
String _respelled(Match m, {required bool step}) {
  final number = m[1]!, joiner = m[2]!, printed = m[3]!;
  final lower = printed.toLowerCase();
  final key = lower.replaceAll(RegExp(r'[. ]'), '');
  if (step && key.length == 1 && key != 'g') return m[0]!;
  // "water (45 C)" is a temperature.
  if (key == 'c' && (parseQuantity(number) ?? 0) >= 20) return m[0]!;
  final unit = printed == 'T'
      ? 'tablespoon'
      : _printedUnits[key] ??
            _printedUnits[key.replaceFirst(RegExp(r's$'), '')] ??
            lower.replaceFirst(RegExp(r's$'), '');
  final weight = const {'ounce', 'pound', 'gram', 'kilogram'}.contains(unit);
  if (joiner == '-' && !weight) return m[0]!;
  // Spelled out already: only its case (Title Case) is respelled.
  final spelled = lower == unit || lower == '${unit}s';
  final word = spelled
      ? lower
      : joiner == '-' || !_plural(number)
      ? unit
      : '${unit}s';
  final dot =
      step &&
          m[4] != null &&
          RegExp(r'^\s*(?:[A-Z]|$)').hasMatch(m.input.substring(m.end))
      ? '.'
      : '';
  final out = '$number${joiner == '-' ? '-' : ' '}$word$dot';
  return out == m[0]!.replaceFirst(RegExp(r'\.$'), dot) ? m[0]! : out;
}

/// Whether [number] counts more than one.
bool _plural(String number) {
  final ascii = _normalizeFractions(number).replaceAll(RegExp(r'\s+'), ' ');
  final value = parseQuantity(ascii);
  return value == null || value > 1;
}

/// A list bullet before the amount: "• ", "- ", "▢ ", "* ".
final RegExp _bulletRe = RegExp(r'^\s*(?:(?:[•▢□■◦●○·‣⁃*]|-(?=\s))\s*)+');

const Map<String, String> _numberWords = {
  'a': '1',
  'an': '1',
  'one': '1',
  'two': '2',
  'three': '3',
  'four': '4',
  'five': '5',
  'six': '6',
  'seven': '7',
  'eight': '8',
  'nine': '9',
  'ten': '10',
  'eleven': '11',
  'twelve': '12',
  'half a': '½',
  'half an': '½',
  'half': '½',
  'a quarter': '¼',
  'quarter': '¼',
};

/// A leading number word counts ("two zucchini", "four chicken breasts",
/// "one onion") unless the next word is one of the nouns a number joins
/// into a food's NAME: "five spice powder", "two percent milk", "seven
/// grain bread", "seven layer dip", "ten minute rice", "five alarm chili",
/// "one hundred percent …".
// ponytail: a closed list of name nouns; an unlisted name ("Three cheese
// tortellini") reads as a count. Add a noun when a source prints one.
const String _counted =
    '(?!\\s+(?:spice|percent|grain|layer|minute|alarm|hundred|thousand)\\b)';

const String _wordNumbers =
    'one|two|three|four|five|six|seven|eight|nine|ten|eleven|twelve';

/// A leading number word: "one onion", "half an onion", "ten cups", "two to
/// three tablespoons"; one to twelve unless the food's name owns it
/// ([_counted]); "a" or "an" only before a unit or a size ("a pinch of
/// salt", "a (14-ounce) can"), so "a few sprigs" keeps its words.
final RegExp _numberWordRe = RegExp(
  '^(half an?|(?:$_wordNumbers)$_counted'
  '|(?:half|a quarter|quarter)(?= $_unitWords\\b)'
  '|an?(?= (?:\\(|$_unitWords(?:\\.|\\b)'
  '|(?:(?:small|medium|large) )?$_countUnits\\b)))'
  '(?:( (?:to|or) )($_wordNumbers)\\b)?(?= )',
  caseSensitive: false,
);

/// Every count unit of the vocabulary ("can", "clove", "pinch"), plural too.
final String _countUnits =
    '(?:${[for (final def in _unitVocabulary)
      if (def.measure == Measure.count) RegExp.escape(def.canonical)].join('|')})(?:e?s)?';

/// "2x400g", "2 × 400 g": the count and its package size apart.
final RegExp _timesRe = RegExp('^(\\d+)\\s*[xX×]\\s*(?=[\\d$_frc.])');

/// "2 (14 oz) cans", "4 (24oz) jars", "1 (12–14lb) turkey": a size
/// abbreviated in parentheses after a count.
final RegExp _abbrSizeRe = RegExp(
  '(?<![\\w.])(\\d+) \\(($_printedNumber(?:(?:- to |–)$_printedNumber)?) ?'
  '(oz|lbs?|g|kg|pt|qt|ml|l)\\.?\\)',
  caseSensitive: false,
);

/// The size abbreviations [_abbrSizeRe] and [_containerSizeRe] spell out.
const Map<String, String> _sizeUnits = {
  'oz': 'ounce', 'lb': 'pound', 'lbs': 'pound', 'g': 'gram', //
  'kg': 'kilogram', 'pt': 'pint', 'qt': 'quart', 'ml': 'ml', 'l': 'liter',
};

/// "2 cans (15 oz) chickpeas": the size abbreviated after the container.
final RegExp _containerSizeRe = RegExp(
  '^(\\d+) ($_countUnits) \\(($_printedNumber(?:–$_printedNumber)?) ?'
  '(oz|lbs?|g|kg|pt|qt|ml|l)\\.?\\)',
  caseSensitive: false,
);

/// A word opening lower case, a short joining word aside: none in a Title
/// Case line.
final RegExp _lowerWordRe = RegExp(
  r'(?<![\w-])(?!(?:a|an|and|as|at|by|for|from|in|into|of|on|or|per|plus|the'
  r'|to|with)\b)[a-z]',
);

/// A word opening upper case, then lower case.
final RegExp _capitalWordRe = RegExp(r'(?<![\w-])[A-Z][a-z]');

/// "59 milliliters (¼ cup)", "907 grams (2 pounds)": the US measure first,
/// as ATK prints it.
final RegExp _metricFirstRe = RegExp(
  '^($_printedNumber(?:–$_printedNumber)? (?:grams?|kilograms?|milliliters?'
  '|liters?)) \\(($_printedNumber(?:–$_printedNumber)? (?:fluid ounces?'
  '|tablespoons?|teaspoons?|cups?|ounces?|pounds?|quarts?|pints?|gallons?))\\)',
);

/// "3 cloves of garlic", "3 cloves of fresh garlic" -> "3 garlic cloves",
/// "3 fresh garlic cloves", as ATK prints it.
final RegExp _cloveRe = RegExp(
  '^($_printedNumber(?:–$_printedNumber)? (?:(?:small|medium|large) )?)'
  'clove(s?) of ((?:\\w+ ){0,2}?garlic)\\b',
  caseSensitive: false,
);

/// "1 7 pounds roast" (from "1 7lb roast"): a weight right after a bare
/// count is the piece's size, hyphenated as ATK prints it ("1 7-pound").
final RegExp _countSizeRe = RegExp(
  // Not a mixed number's whole ("1 1/2 pounds").
  '^(\\d+) (?!\\d+/|[$_frc])($_printedNumber(?:–$_printedNumber)?) '
  '(ounces?|pounds?|grams?|kilograms?) ',
);

/// "1 to 2 tablespoons", "2 or 3 sprigs", "4 to 6 ounces/115 to 170
/// grams": the range ATK dashes.
final RegExp _rangeWordRe = RegExp(
  '(^|/\\s*)($_printedNumber) (?:to|or) (?=$_printedNumber[\\s(-])',
  caseSensitive: false,
);

/// "2 x 400 grams tins" -> "2 (400-gram) tins".
final RegExp _xPackageRe = RegExp(
  '^(\\d+) x ($_printedNumber(?:–$_printedNumber)?) ($_spelledUnits) ',
  caseSensitive: false,
);

/// Containers ATK does not print -> the vocabulary's. Not "pot": a food's
/// own word ("pot roast", "pot pie", "pot cheese").
const Map<String, String> _containers = {
  'tin': 'can', 'pack': 'package', 'sachet': 'packet', //
  'tub': 'container', 'carton': 'container', 'punnet': 'container',
  'pouch': 'package',
};

/// "2 (400-gram) tins", "1 sachet": the container in the vocabulary's word.
final RegExp _containerRe = RegExp(
  '^(\\d+ (?:\\([^)]*\\) |\\S+-(?:ounce|pound|gram|kilogram) )?)'
  '(${_containers.keys.join('|')})((?:e?s)?)\\b',
  caseSensitive: false,
);

final RegExp _tinRe = RegExp(r'(?<=\d )tin(s?)\b', caseSensitive: false);

/// "1 #2 can crushed pineapple", "2 No. 10 cans tomatoes", "1 #2 1/2 can
/// peaches": an old trade size of the can, never a count of the food ->
/// "1 can (#2) …".
final RegExp _canNumberRe = RegExp(
  r'^(\d+) ((?:#|No\.?)\s?\d+(?:\s?(?:½|1/2))?) (cans?)\b',
  caseSensitive: false,
);

/// "12-ounce bag chips", "400 grams can tomatoes", "5-pound chicken": one
/// piece's size, its count unprinted.
final RegExp _sizeFirstRe = RegExp(
  '^($_printedNumber)(?:- ?(ounce|pound|gram|kilogram) (?=[a-z])'
  '|[- ](ounces?|pounds?|grams?|kilograms?) (?=(?:'
  '${[for (final def in _unitVocabulary)
    if (_sizedContainers.contains(def.canonical)) def.canonical, ..._containers.keys].join('|')}) ))',
  caseSensitive: false,
);

/// The count units a bare size belongs to ([_sizeFirstRe]).
const Set<String> _sizedContainers = {
  'can', 'jar', 'package', 'packet', 'container', 'bottle', 'bag', 'box', //
};

/// "1 14.5-ounce can" -> "1 (14.5-ounce) can", "1 9- to 11-pound brisket"
/// -> "1 (9- to 11-pound) brisket", "1 6-pound beef tenderloin" -> "1
/// (6-pound) beef tenderloin": a piece's size in parentheses, as ATK prints
/// it on all but four lines ("1 4-pound boneless pork butt roast").
final RegExp _bareSizeRe = RegExp(
  '^(\\d+) ($_printedNumber(?:- to $_printedNumber)?-(?:ounce|pound|gram'
  '|kilogram)) ',
);

/// "4 (6-ounce) (170 grams) fillets" (from "Four 6 oz (170 g) fillets"): a
/// weight right after a piece's size is that size in another unit, never
/// the line's weight.
final RegExp _sizeTwinRe = RegExp(
  '^(\\d+ \\([^)]*-(?:ounce|pound|gram|kilogram)\\)) '
  '\\((?:about )?$_printedNumber(?:–$_printedNumber)? (?:grams?|kilograms?'
  '|ounces?|pounds?)\\) ',
);

/// "1 cup/240 milliliters milk" -> "1 cup (240 milliliters) milk". The first
/// amount may be a sum of cups and spoons, the second then the whole line's:
/// "1 cup plus 3 tablespoons/300 grams cold unsalted butter" -> "1 cup plus 3
/// tablespoons (300 grams) cold unsalted butter". Never a sum of weights: "3
/// pounds plus 2 ounces/1.42 kilograms" reads right as it stands, and no file
/// prints one.
final RegExp _slashDualRe = RegExp(
  '^($_printedNumber(?:–$_printedNumber)? $_spelledUnits'
  '|$_printedNumber $_cupSpoon plus $_printedNumber $_cupSpoon)\\s*/\\s*'
  '($_printedNumber(?:–$_printedNumber)? $_spelledUnits)\\b',
);

/// The other way round, a weight, a slash, a sum of cups and spoons: "19
/// grams/1 tablespoon plus ¼ teaspoon fine sea salt" -> "19 grams (1
/// tablespoon plus ¼ teaspoon) fine sea salt". Read before [_slashDualRe],
/// which would close the parenthesis at the "plus".
final RegExp _slashSumRe = RegExp(
  '^($_printedNumber (?:grams?|kilograms?|ounces?|pounds?))\\s*/\\s*'
  '($_printedNumber (?:cups?|tablespoons?) plus '
  '$_printedNumber (?:tablespoons?|teaspoons?))\\b',
);

/// The volumes a sum before or after a slash is made of.
const String _cupSpoon = '(?:cups?|tablespoons?|teaspoons?)';

/// "½ cup + 2 tablespoons", "2 eggs + 1 yolk": ATK's "plus".
// (?<!\s): one try a whitespace run, not one a space (quadratic on a
// 20,000-space line).
final RegExp _plusSignRe = RegExp('(?<!\\s)\\s*\\+\\s*(?=$_printedNumber)');

/// "2 cups of flour", "a pinch of salt" -> "2 cups flour", "1 pinch salt"
/// (a number first: ATK prints "Dash of hot sauce").
final RegExp _ofRe = RegExp(
  '^($_printedNumber(?:–$_printedNumber)? (?:\\([^)]*\\) )?'
  '(?:$_spelledUnits|$_countUnits)(?: plus $_printedNumber $_spelledUnits)?'
  '(?: \\([^)]*\\))?) of ',
  caseSensitive: false,
);

// --- vocabulary --------------------------------------------------------------

/// One entry in the unit vocabulary: the canonical (singular) spelling, its
/// measure classification, and accepted abbreviations.
class _UnitDef {
  const _UnitDef(this.canonical, this.measure, [this.aliases = const []]);

  /// Canonical singular spelling. May be multi-word (`fluid ounce`);
  /// plurals are handled by trailing-`s`/`es` stripping in [_matchUnit].
  final String canonical;

  final Measure measure;

  /// Accepted abbreviations, lowercase without dots (`oz`, `fl oz`) —
  /// [_matchUnit] strips dots before lookup.
  final List<String> aliases;
}

/// The single source of truth for unit knowledge. Primary-token matching,
/// measure classification, and the parenthetical-equivalent regexes
/// ([_weightUnitsRe]/[_volumeUnitsRe]) all derive from this table, so a
/// unit added here is recognized everywhere at once.
const List<_UnitDef> _unitVocabulary = [
  // Volume.
  _UnitDef('teaspoon', Measure.volume, ['tsp']),
  _UnitDef('tablespoon', Measure.volume, ['tbsp', 'tbs']),
  _UnitDef('cup', Measure.volume),
  _UnitDef('pint', Measure.volume),
  _UnitDef('quart', Measure.volume),
  _UnitDef('gallon', Measure.volume),
  _UnitDef('fluid ounce', Measure.volume, ['fl oz', 'fluid oz']),
  _UnitDef('milliliter', Measure.volume, ['ml']),
  _UnitDef('liter', Measure.volume, ['l']),
  // v153 (prints): metric and British spoons ([canonicalPrint] spells
  // them; one true size each in the server's volume table).
  _UnitDef('deciliter', Measure.volume),
  _UnitDef('centiliter', Measure.volume),
  _UnitDef('dessertspoon', Measure.volume),
  // Weight.
  _UnitDef('ounce', Measure.weight, ['oz']),
  _UnitDef('pound', Measure.weight, ['lb', 'lbs']),
  _UnitDef('gram', Measure.weight, ['g']),
  _UnitDef('kilogram', Measure.weight, ['kg']),
  // Containers and pieces — count units.
  _UnitDef('clove', Measure.count),
  _UnitDef('can', Measure.count),
  _UnitDef('jar', Measure.count),
  _UnitDef('package', Measure.count, ['pkg']),
  _UnitDef('packet', Measure.count),
  _UnitDef('container', Measure.count),
  _UnitDef('bottle', Measure.count),
  _UnitDef('bunch', Measure.count),
  _UnitDef('head', Measure.count),
  _UnitDef('sprig', Measure.count),
  _UnitDef('stalk', Measure.count),
  _UnitDef('stick', Measure.count),
  _UnitDef('slice', Measure.count),
  _UnitDef('strip', Measure.count),
  _UnitDef('piece', Measure.count),
  _UnitDef('pinch', Measure.count),
  _UnitDef('dash', Measure.count),
  _UnitDef('drop', Measure.count),
  _UnitDef('sheet', Measure.count),
  _UnitDef('ear', Measure.count),
  _UnitDef('rib', Measure.count),
  _UnitDef('fillet', Measure.count),
  _UnitDef('loaf', Measure.count),
  _UnitDef('envelope', Measure.count),
  _UnitDef('bag', Measure.count),
  _UnitDef('box', Measure.count),
  _UnitDef('block', Measure.count),
  _UnitDef('wedge', Measure.count),
  _UnitDef('round', Measure.count),
  _UnitDef('square', Measure.count),
  _UnitDef('recipe', Measure.count),
  _UnitDef('batch', Measure.count),
  _UnitDef('scoop', Measure.count),
  _UnitDef('handful', Measure.count),
];

/// Canonical spelling → definition.
final Map<String, _UnitDef> _unitByCanonical = {
  for (final def in _unitVocabulary) def.canonical: def,
};

/// Abbreviation → canonical spelling.
final Map<String, String> _aliasToCanonical = {
  for (final def in _unitVocabulary)
    for (final alias in def.aliases) alias: def.canonical,
};

/// Longest unit spelling in words (2: `fluid ounce`) — the window size for
/// primary-unit matching.
final int _maxUnitWords = _unitVocabulary
    .expand((def) => [def.canonical, ...def.aliases])
    .map((name) => name.split(' ').length)
    .reduce((a, b) => a > b ? a : b);

/// Every non-final word of a multi-word unit spelling (`fluid`, `fl`): a
/// token equal to one of these started a multi-word unit but failed to
/// finish it — unmistakably unit-like.
final Set<String> _multiWordUnitPrefixes = {
  for (final def in _unitVocabulary)
    for (final name in [def.canonical, ...def.aliases])
      ...(name.split(' ')..removeLast()),
};

/// Compound adjectives that are never the whole item — the comma after them
/// is part of the item (`bone-in, skin-on chicken`), not the item/prep
/// boundary.
const Set<String> _leadingAdjectives = {
  'boneless', 'bone-in', 'skinless', 'skin-on', 'low-fat', 'low-sodium', //
  'reduced-fat', 'reduced-sodium', 'part-skim', 'whole-wheat', 'extra-virgin',
  'full-fat', 'fat-free', 'no-salt-added', 'sugar-free', 'gluten-free',
};

// --- regexes ------------------------------------------------------------------

final String _frc = vulgarFractionChars;

/// One number in any corpus spelling: `1 3/4` | `3/4` | `1¾`/`1 ¾` |
/// `12`/`1.5` | `¾`. Mixed forms come first so alternation prefers them.
final String _numberPart =
    '(?:\\d+(?:\\.\\d+)?\\s+\\d+\\s*/\\s*\\d+'
    '|\\d+\\s*/\\s*\\d+'
    '|\\d+(?:\\.\\d+)?\\s?[$_frc]'
    '|\\d+(?:\\.\\d+)?'
    // A decimal with no leading zero: ".7 g instant yeast".
    '|\\.\\d+'
    '|[$_frc])';

/// Leading quantity: a number, optionally dash-joined to a second number
/// (`4–10`, `1½–2`). The lookahead requires whitespace, `(`, or end-of-line
/// next, so `8-ounce` (dash followed by letters) is never a range.
final RegExp _quantityRe = RegExp(
  '^\\s*($_numberPart(?:\\s*[-–—]\\s*$_numberPart)?)(?=[\\s(]|\$)',
);

final RegExp _leadingParenRe = RegExp(r'^\(([^)]*)\)\s*(.*)$');
final RegExp _whitespaceRe = RegExp(r'\s+');

/// [text] trimmed, each whitespace run one space — what
/// [parseIngredientLine] reads, and what a caller comparing its output with
/// a stored line normalises that line by (Run 055 Opus critic 3: the
/// editor read a stored "Salt  and pepper" as hand-curated).
String normalizeLineWhitespace(String text) =>
    text.trim().replaceAll(_whitespaceRe, ' ');

/// [line]'s every text — its raw, item, prep and each amount's quantity
/// and unit — through the ONE normaliser [parseIngredientLine] runs over a
/// raw before it parses ([normalizeLineWhitespace]): a stored line as the
/// parser would have written it from its raw (Run 056 O12: the editor
/// normalised the item and prep only, so a line stored before the parser
/// collapsed runs — quantity "1  1/2" — was still locked as hand-curated).
IngredientLine normalizeLineFields(IngredientLine line) {
  String? norm(String? text) =>
      text == null ? null : normalizeLineWhitespace(text);
  return IngredientLine(
    raw: normalizeLineWhitespace(line.raw),
    amounts: [
      for (final a in line.amounts)
        a.copyWith(
          quantity: normalizeLineWhitespace(a.quantity),
          unit: norm(a.unit),
        ),
    ],
    item: norm(line.item),
    prep: norm(line.prep),
  );
}

/// Case-sensitive on purpose (ports the extractor): `or` mid-item flags the
/// line, a capitalized `Or` would not.
final RegExp _orWordRe = RegExp(r'\bor\b');

final RegExp _multiSpaceRe = RegExp(r'\s{2,}');
final RegExp _edgeTrimRe = RegExp(r'^[ ,]+|[ ,]+$');
final RegExp _aboutRe = RegExp(r'^about\b', caseSensitive: false);
final RegExp _aboutPrefixRe = RegExp(r'^about\s+', caseSensitive: false);

/// `"about 4 cups"` → quantity `4`, unit tail `cups`.
final RegExp _measureStringRe = RegExp(r'^([\d/.\s]*?)\s*([A-Za-z].*)$');

/// Regex alternation over every spelling — canonical with optional plural
/// `s`, plus abbreviations — of the units classified as [measure]. Longest
/// spellings first so `grams` is never half-matched by the `g` abbreviation.
String _unitAlternation(Measure measure) {
  final spellings =
      <String>[
        for (final def in _unitVocabulary)
          if (def.measure == measure) ...[
            '${RegExp.escape(def.canonical)}s?',
            ...def.aliases.map(RegExp.escape),
          ],
      ]..sort(
        (a, b) => a.length != b.length ? b.length - a.length : a.compareTo(b),
      );
  return '(?:${spellings.join('|')})';
}

final String _weightUnitsRe = _unitAlternation(Measure.weight);
final String _volumeUnitsRe = _unitAlternation(Measure.volume);

/// A parenthetical equivalent: a number, a REQUIRED space, then a unit. The
/// space distinguishes `(8 ounces)` / `(½ cup)` from a hyphenated package
/// size `(8-ounce)` (which stays on the item).
String _parenMeasureRe(String units) =>
    '\\((?:about\\s+)?[0-9$_frc][0-9$_frc/.\\s]*?\\s+$units\\)';

final RegExp _parenWeightRe = RegExp(
  _parenMeasureRe(_weightUnitsRe),
  caseSensitive: false,
);
final RegExp _parenVolumeRe = RegExp(
  _parenMeasureRe(_volumeUnitsRe),
  caseSensitive: false,
);

/// Characters a leading measure may contain (digits, fractions, `/`, `.`,
/// `-`, space) when filling the counterpart of a parenthetical equivalent.
final String _fracCls = '[\\d$_frc/.\\- ]';

final RegExp _leadingVolumeRe = RegExp(
  '^\\s*($_fracCls*\\s*$_volumeUnitsRe)\\b',
  caseSensitive: false,
);
final RegExp _leadingWeightRe = RegExp(
  '^\\s*($_fracCls*\\s*$_weightUnitsRe)\\b',
  caseSensitive: false,
);
final RegExp _leadingParenGuardRe = RegExp('^\\s*$_fracCls*\\s*\\(');

// --- helpers ------------------------------------------------------------------

/// Replaces unicode vulgar fractions with ASCII, inserting a space when a
/// digit immediately precedes (`1½` → `1 1/2`).
String _normalizeFractions(String text) {
  final out = StringBuffer();
  var lastWasDigit = false;
  for (final rune in text.runes) {
    final ch = String.fromCharCode(rune);
    final ascii = vulgarFractionAscii[ch];
    if (ascii != null) {
      if (lastWasDigit) out.write(' ');
      out.write(ascii);
      lastWasDigit = false;
    } else {
      out.write(ch);
      lastWasDigit = ch.codeUnitAt(0) >= 0x30 && ch.codeUnitAt(0) <= 0x39;
    }
  }
  return out.toString();
}

/// Lowercases [text] and strips per-word leading/trailing dots
/// (`Fl. Oz.` → `fl oz`), collapsing whitespace.
String _normalizeUnitText(String text) {
  final words = <String>[];
  for (var word in text.toLowerCase().split(_whitespaceRe)) {
    while (word.startsWith('.')) {
      word = word.substring(1);
    }
    while (word.endsWith('.')) {
      word = word.substring(0, word.length - 1);
    }
    if (word.isNotEmpty) words.add(word);
  }
  return words.join(' ');
}

/// Resolves one exact spelling — canonical or abbreviation — to its
/// canonical unit, or null.
String? _lookupUnitSpelling(String spelling) {
  if (_unitByCanonical.containsKey(spelling)) return spelling;
  return _aliasToCanonical[spelling];
}

/// The canonical unit for [text] — one or more words (`cups`, `oz.`,
/// `fluid ounces`) — handling plural/abbreviation, or null.
String? _matchUnit(String text) {
  final t = _normalizeUnitText(text);
  if (t.isEmpty) return null;
  final direct = _lookupUnitSpelling(t);
  if (direct != null) return direct;
  if (t.endsWith('es')) {
    final match = _lookupUnitSpelling(t.substring(0, t.length - 2));
    if (match != null) return match; // pinches, dashes, boxes
  }
  if (t.endsWith('s')) {
    final match = _lookupUnitSpelling(t.substring(0, t.length - 1));
    if (match != null) return match; // cups, cloves, fluid ounces, ...
  }
  return null;
}

final RegExp _alphaWordRe = RegExp(r'^[a-z]+$');

/// Whether an unrecognized [token] sitting right after the quantity smells
/// like a unit the vocabulary is missing: the start of a multi-word unit
/// (`fluid` without a recognizable second word), a dotted abbreviation
/// (`T.`), or a one/two-letter token (`c`, `qt`). Real words (`large`,
/// `garlic`) don't qualify.
bool _looksUnitLike(String token) {
  final t = _normalizeUnitText(token);
  if (t.isEmpty || !_alphaWordRe.hasMatch(t)) return false;
  if (_multiWordUnitPrefixes.contains(t)) return true;
  if (token.contains('.')) return true;
  return t.length <= 2;
}

/// Canonical singular form of a unit (`ounces` → `ounce`); passes through
/// unchanged when not a recognized unit, null when empty.
String? _singularizeUnit(String? unit) {
  if (unit == null || unit.isEmpty) return null;
  return _matchUnit(unit) ?? unit;
}

/// Classifies a unit: null, unrecognized, and container/piece units (can,
/// clove, package, …) are counts.
Measure _measureOfUnit(String? unit) {
  final u = _singularizeUnit(unit);
  return _unitByCanonical[u]?.measure ?? Measure.count;
}

/// Splits on top-level commas only — commas inside parentheses stay put.
List<String> _splitClauses(String text) {
  final out = <String>[];
  var depth = 0;
  final current = StringBuffer();
  for (final rune in text.runes) {
    final ch = String.fromCharCode(rune);
    if (ch == '(') depth++;
    if (ch == ')' && depth > 0) depth--;
    if (ch == ',' && depth == 0) {
      out.add(current.toString().trim());
      current.clear();
    } else {
      current.write(ch);
    }
  }
  final tail = current.toString().trim();
  if (tail.isNotEmpty) out.add(tail);
  return out;
}

/// Splits a description into (item, prep): the boundary is the first
/// top-level comma *after* any leading compound-adjective clauses, so
/// `bone-in, skin-on chicken, trimmed` → (`bone-in, skin-on chicken`,
/// `trimmed`) and parenthetical lists are never torn apart.
({String? item, String? prep}) _splitItemPrep(String desc) {
  final clauses = _splitClauses(desc);
  if (clauses.isEmpty) return (item: null, prep: null);
  var i = 0;
  // A dual's parenthesis before the clause does not hide its adjective
  // ("4 pounds (1.8 kilograms) bone-in, skin-on chicken").
  while (i < clauses.length - 1 &&
      _leadingAdjectives.contains(
        clauses[i]
            .replaceFirstMapped(_leadingParenRe, (m) => m[2]!)
            .toLowerCase(),
      )) {
    i++;
  }
  final item = clauses.sublist(0, i + 1).join(', ').trim();
  final prep = clauses.sublist(i + 1).join(', ').trim();
  return (item: item.isEmpty ? null : item, prep: prep.isEmpty ? null : prep);
}

/// One measure recovered by [_extractMeasures]: its text and whether it came
/// from a parenthetical equivalent (as opposed to being filled in from the
/// line's leading measure).
typedef _MeasureText = ({String text, bool fromParen});

/// Detects a *dual* measurement on an ingredient line: (weight, volume,
/// parenthetical substrings to strip from item/prep). Only fires when the
/// line carries a parenthetical equivalent; single-measure lines and
/// `(8-ounce)` package sizes return no strips and are left untouched.
({_MeasureText? weight, _MeasureText? volume, List<String> strip})
_extractMeasures(String raw) {
  _MeasureText? weight;
  _MeasureText? volume;
  final strip = <String>[];
  final w = _parenWeightRe.firstMatch(raw);
  if (w != null) {
    final text = w.group(0)!;
    weight = (
      text: _normalizeFractions(text.substring(1, text.length - 1).trim()),
      fromParen: true,
    );
    strip.add(_normalizeFractions(text));
  }
  final v = _parenVolumeRe.firstMatch(raw);
  if (v != null) {
    final text = v.group(0)!;
    volume = (
      text: _normalizeFractions(text.substring(1, text.length - 1).trim()),
      fromParen: true,
    );
    strip.add(_normalizeFractions(text));
  }
  if (strip.isEmpty) {
    return (weight: null, volume: null, strip: const []);
  }
  // Fill the counterpart from the primary measure at the start of the line.
  if (volume == null) {
    final p = _leadingVolumeRe.firstMatch(raw);
    if (p != null) {
      volume = (
        text: _normalizeFractions(p.group(1)!.trim()),
        fromParen: false,
      );
    }
  }
  if (weight == null && !_leadingParenGuardRe.hasMatch(raw)) {
    final p = _leadingWeightRe.firstMatch(raw);
    if (p != null) {
      weight = (
        text: _normalizeFractions(p.group(1)!.trim()),
        fromParen: false,
      );
    }
  }
  return (weight: weight, volume: volume, strip: strip);
}

String? _stripSubstrings(String? text, List<String> subs) {
  if (text == null) return null;
  var out = text;
  for (final s in subs) {
    out = out.replaceAll(s, '');
  }
  out = out.replaceAll(_multiSpaceRe, ' ').replaceAll(_edgeTrimRe, '');
  return out.isEmpty ? null : out;
}

/// `"about 4 cups"` → (`4`, `cup`, approximate). The quantity may be null
/// (`Pinch` equivalents have none).
({String? quantity, String? unit, bool approximate}) _parseMeasureString(
  String s,
) {
  final normalized = _normalizeFractions(s).trim();
  final approximate = _aboutRe.hasMatch(normalized);
  final stripped = normalized.replaceFirst(_aboutPrefixRe, '');
  final m = _measureStringRe.firstMatch(stripped);
  if (m != null) {
    final q = m.group(1)!.trim();
    return (
      quantity: q.isEmpty ? null : q,
      unit: _singularizeUnit(m.group(2)!.trim()),
      approximate: approximate,
    );
  }
  return (
    quantity: stripped.isEmpty ? null : stripped,
    unit: null,
    approximate: approximate,
  );
}

/// Turns the primary (quantity/unit) plus optional weight/volume equivalents
/// into a normalized amounts list — the as-listed measure flagged primary,
/// parenthetical equivalents (even exact ones of the same measure:
/// `1 cup (240 ml)`) as secondaries. A null quantity (unit-only lines like
/// `Pinch salt`) becomes the empty string, matching the YAML codec's
/// convention for the non-nullable model field.
List<Amount> _buildAmounts(
  String? quantity,
  String? unit,
  _MeasureText? weight,
  _MeasureText? volume,
) {
  Measure? primaryMeasure;
  if (quantity != null || unit != null) {
    primaryMeasure = _measureOfUnit(unit);
  }
  var primaryApproximate = false;
  final secondary = <Amount>[];
  for (final (kind, measure) in [
    (Measure.weight, weight),
    (Measure.volume, volume),
  ]) {
    if (measure == null) continue;
    final equivalent = _parseMeasureString(measure.text);
    if (kind == primaryMeasure &&
        (!measure.fromParen || equivalent.approximate)) {
      // Two shapes restate the primary rather than adding information: the
      // counterpart filled in from the line's leading measure, and an
      // `about`-marked parenthetical of the same measure (a yield
      // restatement: `1 pint grape tomatoes, quartered (about 1½ cups)`) —
      // both fold into the primary, keeping only the approximation. An
      // *exact* same-measure parenthetical (`1 cup (240 ml) milk`) is a
      // real conversion and becomes a secondary amount below.
      if (equivalent.approximate) primaryApproximate = true;
      continue;
    }
    secondary.add(
      Amount(
        measure: kind,
        quantity: equivalent.quantity ?? '',
        unit: equivalent.unit,
        approximate: equivalent.approximate,
      ),
    );
  }
  return [
    if (primaryMeasure != null)
      Amount(
        measure: primaryMeasure,
        quantity: quantity ?? '',
        unit: unit,
        approximate: primaryApproximate,
        primary: true,
      ),
    ...secondary,
  ];
}
