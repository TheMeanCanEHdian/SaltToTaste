import '../model/recipe.dart';
import 'ingredient_parser.dart';
import 'quantity.dart';

/// Unicode vulgar-fraction characters that appear in corpus servings strings
/// (e.g. `MAKES 1½ CUPS`), shared with [parseQuantity] so the two parsers
/// always agree on the fraction vocabulary.
final String _fractionChars = vulgarFractionChars;

/// A numeric token: digits with an optional trailing vulgar fraction
/// (`12`, `2½`), or a vulgar fraction alone (`¼`).
final String _num = '(?:\\d+[$_fractionChars]?|[$_fractionChars])';

/// Number words that actually occur in the corpus servings vocabulary
/// (`MAKES TWO 12-INCH PIZZAS`, `MAKES ABOUT FORTY 2½-INCH COOKIES`),
/// padded out to a contiguous one-to-twenty range plus the tens.
const Map<String, int> _numberWords = {
  'ONE': 1,
  'TWO': 2,
  'THREE': 3,
  'FOUR': 4,
  'FIVE': 5,
  'SIX': 6,
  'SEVEN': 7,
  'EIGHT': 8,
  'NINE': 9,
  'TEN': 10,
  'ELEVEN': 11,
  'TWELVE': 12,
  'THIRTEEN': 13,
  'FOURTEEN': 14,
  'FIFTEEN': 15,
  'SIXTEEN': 16,
  'SEVENTEEN': 17,
  'EIGHTEEN': 18,
  'NINETEEN': 19,
  'TWENTY': 20,
  'THIRTY': 30,
  'FORTY': 40,
  'FIFTY': 50,
  'SIXTY': 60,
};

/// `SERVES 6`, `SERVES 6 TO 8`, `SERVES 4-6`, `SERVES 4–6`,
/// `SERVES ABOUT 20`, `SERVING 6`, `ENOUGH TO SERVE 4 TO 6` — anywhere in
/// the string. Deliberately does not match the noun `SERVINGS` (handled by
/// [_servingsNoun]). A colon after the head word reads as the space does
/// ([_headGap]: `Serves: 4`, Run 095 U13).
final RegExp _servesRe = RegExp(
  '\\bSERV(?:ES|ING|E)\\b$_headGap(?:ABOUT\\s+)?($_num)'
  '(?:(?:\\s+TO\\s+|\\s*[–-]\\s*)($_num))?',
);

/// What follows a head word (`SERVES`, `MAKES`): whitespace, a colon read
/// as a space (Run 095 U13: `Serves: 4`, `Makes: 12 muffins` read no count).
const String _headGap = '[\\s:]+';

/// Strips leading/trailing punctuation from a whitespace token, keeping
/// letters, digits, vulgar fractions, and interior punctuation
/// (`'SERVINGS.'` → `'SERVINGS'`, `'(12'` → `'12'`, `'1-CUP'` unchanged).
final RegExp _tokenTrim = RegExp(
  '^[^0-9A-Z$_fractionChars]+|[^0-9A-Z$_fractionChars]+\$',
);

/// `MAKES [ABOUT] [ENOUGH FOR] <count> [TO <count>] [DOZEN] ...` where
/// `<count>` is a number (`24`, `1½`, `¼`) or a number word (`FORTY`).
final RegExp _makesRe = RegExp(
  '\\bMAKES$_headGap(?:ABOUT\\s+)?(?:ENOUGH\\s+FOR\\s+)?($_num|[A-Z]+)'
  '(?:\\s+TO\\s+($_num|[A-Z]+))?(\\s+DOZEN\\b)?',
);

/// Bare editor input: `4`, `4 TO 6`, `4-6`, `4–6`.
final RegExp _bareNumberRe = RegExp('^($_num)(?:\\s*(?:TO|–|-)\\s*($_num))?\$');

/// Parses how many people a recipe **serves** from its verbatim servings
/// string (e.g. `SERVES 6 TO 8`).
///
/// Only an explicit serving statement counts. A bare yield — `MAKES 2
/// LOAVES`, `MAKES ENOUGH FOR ONE 9-INCH PIE`, `MAKES ABOUT 6 CUPS` — says
/// nothing about servings and returns null; two loaves is not "serves 2",
/// and a pie's worth of dough is not "serves 1". Callers that want the
/// yield's count (e.g. a nutrition serving-basis default) use
/// [parseYieldCount]; callers with nothing to show fall back to the
/// verbatim string.
///
/// Matching is case-insensitive:
///
/// * A `SERVES`/`SERVING`/`SERVE` clause anywhere in the string wins, so
///   `MAKES 18 TAMALES; SERVES 6 TO 8` yields 6–8. Ranges accept `TO`,
///   `-`, and `–` (`SERVES 4-6` yields 4–6). Only the first clause
///   counts: `SERVES 4 AS A MAIN COURSE OR 6 AS AN APPETIZER` yields 4.
/// * `... TWELVE 1-CUP SERVINGS` / `ABOUT 12 SERVINGS` / `4 TO 6 SERVINGS`
///   yield the count (or range) just before the noun.
/// * A bare number is editor input stating servings directly (`4`, `4-6`).
///
/// Returns null when [text] is null, blank, or states no serving count.
Serves? parseServings(String? text) {
  final normalized = _normalize(text);
  if (normalized == null) return null;

  return _servesClause(normalized) ??
      _servingsNoun(normalized) ??
      _bareNumber(normalized);
}

/// Parses a `MAKES ...` **yield** count — how many units the recipe makes,
/// which is NOT how many people it serves (`MAKES 2 LOAVES` → 2 loaves).
///
/// This is the editable default for a per-unit nutrition basis, never a
/// serving count: keep it out of anything that renders "serves N". Use
/// [parseServings] for servings.
///
/// Handles ranges (`MAKES 32 TO 40 PIECES` → 32–40), number words
/// (`MAKES TWO 12-INCH PIZZAS` → 2), `ENOUGH FOR` (`MAKES ENOUGH FOR ONE
/// 9-INCH PIE` → 1), and `DOZEN` as a ×12 multiplier (`MAKES 2 DOZEN
/// 2-INCH BROWNIES` → 24). Pure quantities of volume or weight return the
/// leading number (`MAKES ABOUT 4 CUPS` → 4). Fractional counts round to
/// the nearest integer with a floor of 1 (`MAKES 1½ CUPS` → 2).
///
/// A yield printed with no head word reads as one (web recipe cards:
/// `6 rolls`, `About 20 cookies`, `4 pizzas` — [_bareYield]).
///
/// Last, the count after "for" ([_forCount]: `Party for 2`).
///
/// Returns null when [text] is null, blank, or holds neither a `MAKES`
/// count, a first clause [_bareYield] reads as a count, nor a "for" count.
Serves? parseYieldCount(String? text) {
  final normalized = _normalize(text);
  if (normalized == null) return null;
  return _makesClause(normalized) ?? _bareYield(text!) ?? _forCount(normalized);
}

/// v154 S1: the count a servings text gives only after "for", read when no
/// `MAKES` clause and no [_bareYield] reads one (the 2026-12-18 exam: two
/// ChefSteps recipes divided by 1) — the first "for" before a number or a
/// number word, or a range: `Party for 2` 2, `About 200 g (3/4 cup) pumpkin
/// syrup (enough for 5 lattes)` 5, `Makes enough dough for 12 large buns or
/// 2 babkas` 12 (Dessert Person). No count when what follows is a measure
/// (the ingredient parser's volume or weight, as [_bareYield]: `Sauce,
/// enough for 3 cups of pasta`), an INCH in the count's own token or the
/// word after it (`Makes enough pastry for two 10-inch crusts`), or
/// [_forNoCount]. Not a [wholeYieldCount]: a child's share never reads it.
Serves? _forCount(String text) {
  final match = _forRe.firstMatch(text);
  if (match == null ||
      match[3]!.contains('INCH') ||
      _forNoCount.hasMatch(match[3]!)) {
    return null;
  }
  final measure = parseIngredientLine(
    '${match[1]}${match[3]}'.toLowerCase(),
  ).amounts.firstOrNull?.measure;
  return measure == Measure.volume || measure == Measure.weight
      ? null
      : _buildServes(match[1]!, match[2]);
}

/// What follows [_forRe]'s number when that number is no count: a typed
/// fraction after a space (`Rub for 2 1/2 pounds ribs`: the number is a
/// measure's whole part), or a time unit (hour, hr, minute, min, day, week,
/// month, singular or plural) after spaces, digits, dots or hyphens (`1
/// quart (keeps for 2 weeks)`).
final RegExp _forNoCount = RegExp(
  r'^(?:\s+\d+/\d|[\s.\d-]*(?:HOUR|HR|MINUTE|MIN|DAY|WEEK|MONTH)S?\b)',
);

final String _forNumber = '(?:$_num|(?:${_numberWords.keys.join('|')})\\b)';
final RegExp _forRe = RegExp(
  '\\bFOR\\s+($_forNumber)(?:(?:\\s+TO\\s+|\\s*[–-]\\s*)($_forNumber))?'
  '(\\S*(?:\\s+\\S+)?)',
);

/// The count of a yield printed with no `MAKES` (2026-12-17 outside test:
/// 7 of 50 web and ChefSteps recipes were divided by 1): its first clause
/// (up to a `,` or `;`) read as a `MAKES` clause — `6 rolls`, `About 36
/// dumpling wrappers`, `3 dozen cookies` — unless the ingredient parser
/// reads it as a MEASURE (`2.5 L`, `400 g`, `2 1/2 cups (around 685 g)`:
/// a batch, no count).
Serves? _bareYield(String text) {
  final clause = text.split(RegExp('[,;]')).first.trim();
  final measure = parseIngredientLine(
    clause.toLowerCase().replaceFirst(RegExp(r'^about\s+'), ''),
  ).amounts.firstOrNull?.measure;
  return measure == Measure.volume || measure == Measure.weight
      ? null
      : _makesClause('MAKES ${clause.toUpperCase()}');
}

/// The yield units a nutrition label may count by (YL1, the approved
/// per-loaf label): the singular the label prints → the plural the cookbook
/// prints. Not 'quart': "MAKES ABOUT 1 QUART" is a batch.
const Map<String, String> yieldUnitWords = {
  'loaf': 'loaves',
  'pizza': 'pizzas',
  'baguette': 'baguettes',
  'cup': 'cups',
  'jar': 'jars',
  'pound': 'pounds',
};

/// The yield clause of [servings]: the text up to its first `,` or `;`,
/// trimmed; null unless it starts with `MAKES ` (or `MAKES:`, [_headGap])
/// in any case.
String? yieldClauseOf(String? servings) {
  final clause = (servings ?? '').split(RegExp('[,;]')).first.trim();
  return _yieldHead.hasMatch(clause) ? clause : null;
}

final RegExp _yieldHead = RegExp('^MAKES$_headGap', caseSensitive: false);

/// The cookbook's yield words — the clause less `MAKES`, lower-cased
/// ("MAKES ABOUT 2 POUNDS (4 CUPS)" → "about 2 pounds (4 cups)"); null
/// without a clause.
String? yieldWordsOf(String? servings) =>
    yieldClauseOf(servings)?.replaceFirst(_yieldHead, '').trim().toLowerCase();

/// The unit the yield clause names: its first whitespace token equal to a
/// [yieldUnitWords] key or value, as the key ("FOUR 1-CUP JARS" → jar);
/// null when none.
String? yieldUnitOf(String? servings) {
  final clause = yieldClauseOf(servings)?.toLowerCase();
  if (clause == null) return null;
  for (final token in clause.split(RegExp(r'\s+'))) {
    for (final MapEntry(:key, :value) in yieldUnitWords.entries) {
      if (token == key || token == value) return key;
    }
  }
  return null;
}

/// The yield's count when it is ONE whole number: [parseYieldCount]'s
/// MAKES match with no range and no vulgar fraction in its count
/// ("MAKES 2 LOAVES" 2, "MAKES ENOUGH FOR ONE 9-INCH PIE" 1); null for
/// "MAKES 1½ CUPS", "MAKES 2½ TO 3 CUPS", "MAKES 1 TO 16 EGGS", and for a
/// count word that is no number ("MAKES A LOAF").
int? wholeYieldCount(String? servings) {
  final normalized = _normalize(servings);
  if (normalized == null) return null;
  final match = _makesRe.firstMatch(normalized);
  if (match == null ||
      match.group(2) != null ||
      RegExp('[$_fractionChars]').hasMatch(match.group(1)!)) {
    return null;
  }
  // M113 RULE A: a digit count continued as a typed fraction, range or
  // decimal ("MAKES 3 1/2 CUPS", "MAKES 2 - 3 CUPS", "MAKES 1.5 CUPS").
  final countEnd = match.end - (match.group(3)?.length ?? 0);
  if (RegExp(r'^\d+$').hasMatch(match.group(1)!) &&
      _countContinued.matchAsPrefix(normalized, countEnd) != null) {
    return null;
  }
  return (_makesClause(normalized) ?? _bareYield(servings!))?.min;
}

/// What continues a digit count as a hand-typed fraction, range or decimal
/// (M113 RULE A), read at the count's end: a dash (any of three, spaced or
/// not) before a digit or a vulgar fraction ("MAKES 2-½ CUPS", what
/// autocorrect makes of "2-1/2"), a slash before a digit, a decimal point, a
/// mixed number, or a space and a vulgar fraction. A fraction that follows a
/// space and is followed directly by a hyphen is a SIZE ("MAKES 4 1/2-CUP
/// JARS" is four jars) and continues nothing.
final RegExp _countContinued = RegExp(
  '\\s*[-–—]\\s*[\\d$_fractionChars]|\\.\\d|\\s*/\\s*\\d'
  '|\\s+\\d+\\s*/\\s*\\d+(?![-\\d])|\\s+[$_fractionChars](?!-)',
);

/// Trims and upper-cases [text]; null for null/blank.
String? _normalize(String? text) {
  if (text == null) return null;
  final normalized = text.trim().toUpperCase();
  return normalized.isEmpty ? null : normalized;
}

Serves? _servesClause(String text) {
  final match = _servesRe.firstMatch(text);
  if (match == null) return null;
  return _buildServes(match.group(1)!, match.group(2));
}

/// `... TWELVE 1-CUP SERVINGS`, `ABOUT 12 SERVINGS`, `4 TO 6 SERVINGS`:
/// scans tokens for the noun `SERVINGS` and reads the count (number, range,
/// or number word) at most one descriptor token before it. A token scan is
/// used instead of a regex because a greedy word alternative would let a
/// non-count word (`ABOUT`) consume the span holding the real count.
Serves? _servingsNoun(String text) {
  final tokens = text.split(RegExp(r'\s+'));
  for (var i = 1; i < tokens.length; i++) {
    if (_cleanToken(tokens[i]) != 'SERVINGS') continue;
    for (var back = 1; back <= 2; back++) {
      final serves = _countEndingAt(tokens, i - back);
      if (serves != null) return serves;
    }
  }
  return null;
}

/// Reads a count that ends at [tokens]`[j]`: a range token (`4-6`), a plain
/// number or number word, or the upper bound of an `X TO Y` phrase.
Serves? _countEndingAt(List<String> tokens, int j) {
  if (j < 0) return null;
  final token = _cleanToken(tokens[j]);
  if (token == 'TO') return null;

  final range = _bareNumberRe.firstMatch(token);
  if (range != null && range.group(2) != null) {
    return _buildServes(range.group(1)!, range.group(2));
  }

  final value = _tokenValue(token);
  if (value == null) return null;

  // `4 TO 6 SERVINGS` — token j is the upper bound.
  if (j >= 2 && _cleanToken(tokens[j - 1]) == 'TO') {
    final lower = _tokenValue(_cleanToken(tokens[j - 2]));
    if (lower != null) return _servesFromValues(lower, value);
  }
  return _servesFromValues(value, null);
}

String _cleanToken(String token) => token.replaceAll(_tokenTrim, '');

Serves? _makesClause(String text) {
  final match = _makesRe.firstMatch(text);
  if (match == null) return null;
  final multiplier = match.group(3) == null ? 1 : 12;
  return _buildServes(match.group(1)!, match.group(2), multiplier: multiplier);
}

Serves? _bareNumber(String text) {
  final match = _bareNumberRe.firstMatch(text);
  if (match == null) return null;
  return _buildServes(match.group(1)!, match.group(2));
}

Serves? _buildServes(String minToken, String? maxToken, {int multiplier = 1}) {
  final minValue = _tokenValue(minToken);
  if (minValue == null) return null;
  double? maxValue;
  if (maxToken != null) {
    maxValue = _tokenValue(maxToken);
    if (maxValue == null) return null;
  }
  return _servesFromValues(minValue, maxValue, multiplier: multiplier);
}

/// Builds a [Serves] from raw numeric values, applying [multiplier] (e.g.
/// DOZEN ×12) BEFORE rounding so `1½ DOZEN` yields 18, not 24.
Serves _servesFromValues(
  double minValue,
  double? maxValue, {
  int multiplier = 1,
}) {
  final min = _count(minValue * multiplier);
  final max = _count((maxValue ?? minValue) * multiplier);
  return min <= max ? Serves(min: min, max: max) : Serves(min: max, max: min);
}

/// Resolves a token to a numeric value: a number word or a parseable number.
double? _tokenValue(String token) {
  final word = _numberWords[token];
  if (word != null) return word.toDouble();
  return parseQuantity(token);
}

/// Rounds a yield value to a whole count, never below 1.
int _count(double value) {
  final rounded = value.round();
  return rounded < 1 ? 1 : rounded;
}

/// mL per volume unit and g per weight unit — the server's unit tables
/// (grams.dart), for [parseShare]'s one-family division.
const Map<String, double> _shareMl = {
  'teaspoon': 4.92892,
  'tablespoon': 14.7868,
  'fluid ounce': 29.5735,
  'cup': 236.588,
  'pint': 473.176,
  'quart': 946.353,
  'gallon': 3785.41,
  'milliliter': 1,
  'liter': 1000,
};
const Map<String, double> _shareG = {
  'ounce': 28.3495,
  'pound': 453.592,
  'gram': 1,
  'kilogram': 1000,
};

/// A yield's measure: `MAKES [ABOUT] q [TO q] UNIT` (the upper bound of a
/// range — the standing range ruling). Unrounded, unlike [parseYieldCount].
final RegExp _yieldMeasure = RegExp(
  '\\bMAKES$_headGap(?:ABOUT\\s+)?($_num)(?:\\s+TO\\s+($_num))?\\s+'
  '(TEASPOONS?|TABLESPOONS?|CUPS?|PINTS?|QUARTS?|GALLONS?|OUNCES?|POUNDS?|'
  'GRAMS?)\\b',
);

/// A yield's measure ([_yieldMeasure]): the quantity (a range's upper
/// bound) and the unit, singular ("MAKES ABOUT 1½ CUPS" → 1.5 cup); null
/// when the yield names none ("MAKES ENOUGH FOR ONE 9-INCH PIE") — the
/// units a share of the child may be written in besides `recipe` (v41).
/// Null too for a quantity that is not finite and above 0 ("MAKES 0 CUPS":
/// a share over it divides to Infinity — v104 U3, the [validShare] shape).
({double quantity, String unit})? yieldMeasureOf(String? servings) {
  final match = _yieldMeasure.firstMatch(servings?.toUpperCase() ?? '');
  final quantity = match == null
      ? null
      : parseQuantity(match.group(2) ?? match.group(1)!);
  return quantity == null || !quantity.isFinite || quantity <= 0
      ? null
      : (
          quantity: quantity,
          unit: match!.group(3)!.toLowerCase().replaceFirst(RegExp(r's$'), ''),
        );
}

/// "(½ recipe" on a reference line: the share it writes itself — v106 U2:
/// a vulgar fraction ([_num]), an ASCII fraction ("(1/2 recipe", the
/// corpus's own `item:` spelling of 0184|3; "(1 1/2 recipes") or a decimal
/// ("(0.5 recipe"). [_num] itself (SERVES / MAKES) is untouched. v107
/// U2: the ASCII fraction spaced as [parseQuantity]'s own grammar reads it
/// (`\s*/\s*`: "(1 / 2 recipe" is ½, was the whole batch). v108 V7: a
/// whole number, a space, a vulgar fraction ("(1 ½ recipes") as
/// [parseQuantity] reads it (1.5 — was neither read nor written: the
/// amount's share), and any case, as [_shareToken] ("(½ Recipe").
final RegExp _recipeShare = RegExp(
  '\\(\\s*($_num|\\d+\\s+[$_fractionChars]|(?:\\d+\\s+)?\\d+\\s*/\\s*\\d+|'
  '\\d+\\.\\d+)\\s+recipes?\\b',
  caseSensitive: false,
);

/// v106 U2: any numeric-looking token written as a share ("(1e9 recipes",
/// "(1-2 recipes") — [writesShare]'s second class: written, read or not.
/// v107 U2: it STARTS with a digit or a fraction (or ".5" — v106's pinned
/// written "(.5 recipe" kept), a space before "recipe",
/// any case — "(2-recipe batch" and "(-recipe follows" are no written
/// share (an amount's share reads), "(1E9 recipes" is one. v109 W7 (Run
/// 087 S3): a SPACED mixed number ("(1 ½", "(2 1/2") and a range after a
/// number — a hyphen, an en dash or "to" between two such tokens ("(1 ½-2
/// recipes)", "(1 ½ to 2 recipes)", "(1–2 recipes)") — are written shares
/// too: one [_recipeShare] cannot read whole is no share, never the
/// amount's. Linear per line (closer 1 D1): the range's FIRST number reads
/// its tokens WITHOUT '-' ([_shareNumber]'s `hyphen: false`) — with the
/// hyphen in both the token class and the separator, a "(1-1-…" run split
/// at every '-' and rescanned the rest (quadratic: 1,017 characters × 100
/// took 1.5 s). A bare "a-b" is still one token of the full class, so
/// every spelling above reads as it did; only a range whose first number
/// itself holds a hyphen ("(1-1 to 2 recipes") is no longer written.
final RegExp _shareToken = RegExp(
  '\\(\\s*(?:${_shareNumber(hyphen: false)}(?:\\s*[-–]\\s*|\\s+to\\s+))?'
  '${_shareNumber(hyphen: true)}\\s+recipes?\\b',
  caseSensitive: false,
);

/// [_shareToken]'s numeric-looking token (v107 U2: it STARTS with a digit
/// or a fraction, or ".5"), with an optional spaced second token — a mixed
/// number's fraction (v109 W7); [hyphen] whether '-' is in its class.
String _shareNumber({required bool hyphen}) {
  final token =
      '(?:[0-9$_fractionChars]|\\.\\d)'
      '[0-9$_fractionChars.,/e+${hyphen ? '-' : ''}]*';
  return '(?:$token(?:\\s+$token)?)';
}

/// The share of a child recipe a reference line counts (v41, sub-recipe
/// routing): its own "(½ recipe" wins ("¼ cup Sauce Base (½ recipe; recipe
/// follows)"); an amount in the unit `recipe` is its quantity ("1 recipe" =
/// 1); else the line's first amount over the child's MAKES measure
/// ([childServings]) in one unit family — "1 cup" of "MAKES ABOUT 1½ CUPS"
/// is ⅔, "4 ounces" of "MAKES ABOUT 8 OUNCES" ½. Null when no share reads
/// ("1 cup" of "MAKES ENOUGH FOR 4 PIZZAS", a count of "SERVES 4").
double? parseShare(String raw, List<Amount> amounts, String? childServings) =>
    shareReaderOf(raw, amounts)(childServings);

/// Whether [raw] writes its own share — the "(½ recipe" [parseShare]'s
/// written arm reads, valid or not (v104 U4: an out-of-range written share
/// is no share, never the whole batch of an amount-less line). v106 U2: a
/// numeric-looking token too ([_shareToken]) — one [_recipeShare] cannot
/// read is no share ([shareReaderOf]), never the whole batch.
bool writesShare(String raw) =>
    _namesRecipe(raw) &&
    (_recipeShare.hasMatch(raw) || _shareToken.hasMatch(raw));

/// The native gate of the share regexes (v108 V7: any case, as the regexes
/// — "(2 Recipes; see below)" was the amount's share).
bool _namesRecipe(String raw) => raw.toLowerCase().contains('recipe');

/// A child share every reader may store (v103 U1): finite, above 0, at
/// most 100 recipes — the match-override PUT's own bound, spelled once. The
/// three arms of [shareReaderOf] and the PUT read this one predicate; a
/// share outside it reads as no share (the row is `not_routed` `no_share`).
bool validShare(double? s) => s != null && s.isFinite && s > 0 && s <= 100;

/// [parseShare] for ONE line read against many children (v73 closer 3, M76
/// verify3 D1 — RULE C: the server tests a line against every own section's
/// yield): the line's own reads — its written "(½ recipe" over [raw], a
/// `recipe` amount — done once; the returned function reads only the
/// child's servings. ([_recipeShare] matches only where [raw] holds the
/// word "recipe": a raw without it skips the regex, 15 → 2 µs on a
/// 1,000-character line.)
double? Function(String? childServings) shareReaderOf(
  String raw,
  List<Amount> amounts,
) {
  final written = _namesRecipe(raw) ? _recipeShare.firstMatch(raw) : null;
  if (written != null) {
    final share = parseQuantity(written.group(1)!);
    return (_) => validShare(share) ? share : null;
  }
  if (writesShare(raw)) {
    return (_) => null;
  }
  for (final amount in amounts) {
    if (amount.unit == 'recipe' || amount.unit == 'recipes') {
      final share = parseQuantity(amount.quantity);
      return (_) => validShare(share) ? share : null;
    }
  }
  return (childServings) {
    final yieldMatch = _yieldMeasure.firstMatch(
      childServings?.toUpperCase() ?? '',
    );
    if (yieldMatch == null) {
      return null;
    }
    final yieldQuantity = parseQuantity(
      yieldMatch.group(2) ?? yieldMatch.group(1)!,
    );
    final yieldUnit = yieldMatch
        .group(3)!
        .toLowerCase()
        .replaceFirst(RegExp(r's$'), '');
    final table = _shareMl.containsKey(yieldUnit) ? _shareMl : _shareG;
    for (final amount in amounts) {
      final unit = table[amount.unit?.toLowerCase()];
      final quantity = parseQuantity(amount.quantity);
      if (unit != null && quantity != null && yieldQuantity != null) {
        final share = quantity * unit / (yieldQuantity * table[yieldUnit]!);
        // v101 (Run 074 critic, U6): a 0 yield divides to Infinity;
        // v103 U1: every arm reads the one predicate.
        return validShare(share) ? share : null;
      }
    }
    return null;
  };
}
