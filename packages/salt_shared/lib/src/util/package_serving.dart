import '../model/recipe.dart';
import 'ingredient_parser.dart';
import 'quantity.dart';

/// The `data_type` of a food a person typed from its package (typed-in
/// nutrition, 2026-12-22): the words the app's source chip prints, beside
/// USDA's `Foundation` and `SR Legacy`.
const String typedFoodDataType = 'Typed from a package';

/// A package's printed serving size, read by [parsePackageServing]: amounts,
/// never grams — the server turns them into grams with the same unit tables
/// it weighs a recipe line with.
class PackageServing {
  /// Builds a serving from its parts.
  const PackageServing(this.text, this.weight, this.measures);

  /// The serving as printed, trimmed.
  final String text;

  /// The printed weight; with none, the printed milliliters ([mlAsGrams]).
  final Amount weight;

  /// Every volume and the count, in the print's order: the milliliters too
  /// where they are the [weight]. A count names its noun in `unit` ("1 bar"
  /// → bar, "5 crackers" → crackers), a container by the name the recipe
  /// parser gives it on a line ("½ pouch" → package).
  final List<Amount> measures;

  /// Whether [weight] is a volume, 1 mL read as 1 g (the owner's answer of
  /// 2026-12-22).
  bool get mlAsGrams => weight.measure == Measure.volume;
}

/// Reads a package's serving size, or null when [text] is not one.
///
/// The whole text is ONE serving said in up to four amounts, and nothing
/// else: one amount ("100 g"), one amount and a parenthesis of others ("¼ tsp
/// (0.6 g)", "2 Tbsp (30 mL / 34 g)", "1 oz (28 g / about 15 chips)"), or two
/// amounts ("1 bar 40 g", "2 Tbsp, 30 g"). An amount is one number and ONE
/// word: its unit, or the noun of what is counted (a fluid ounce is "fl oz").
/// A text with anything more — a label, a second word beside a number, a
/// second parenthesis, a range — is refused, never guessed at: a refusal
/// costs a retype of the serving alone, a wrong reading a wrong label.
///
/// The amounts must be one serving: one weight (in grams, in ounces, or in
/// both where they agree), volumes that agree, one count at most, and no more
/// weight than twice the volume's water and half a gram. The serving weighs
/// its grams or kilograms, else its ounces or pounds, else its milliliters
/// ([PackageServing.mlAsGrams]), these only where it names no count or
/// starts with a count of one or less that is no decimal; with none of them
/// it is refused, and so is more than 120 characters or 100 kg. docs/API.md,
/// the PUT's `typed_food.serving`, says this for the API's reader.
///
/// Each amount is named by the recipe parser ([parseIngredientLine]), whose
/// answer is checked, not trusted: the tests on `read.item`, on the two
/// words of a fluid ounce, on [_milliliters] and on the measure of a
/// container's name hold nothing back today, and stand against a change of
/// that parser.
PackageServing? parsePackageServing(String text) {
  final trimmed = text.trim();
  // The length first: a pattern's time grows with the text.
  if (trimmed.length > 120) return null;
  final shape = _shape.firstMatch(normalizeLineWhitespace(trimmed));
  if (shape == null) return null;
  Amount? metric;
  Amount? imperial;
  Amount? count;
  final measures = <Amount>[];
  for (var group = 1; group < shape.groupCount; group += 2) {
    final typed = shape[group];
    if (typed == null) continue;
    final word = shape[group + 1]!;
    // The number as the recipe parser reads every size of it: "102,5" with
    // its point, "1-11/16" with its blank.
    final number = typed.replaceAll(',', '.').replaceAll('-', ' ');
    final read = parseIngredientLine('$number $word');
    final amount = read.amounts.singleOrNull;
    // A zero, or a number the recipe parser reads otherwise.
    if (amount == null || (parseQuantity(amount.quantity) ?? 0) <= 0) {
      return null;
    }
    // Two words are a fluid ounce, nothing else.
    if (word.contains(' ') && amount.unit != 'fluid ounce') return null;
    // "8/1 cup" is a count of servings and a cup, no fraction; and no package
    // prints a fraction of a gram or of a milliliter.
    final fraction = _fraction.firstMatch(number);
    final decimal = fraction == null && !number.contains(_vulgar);
    if (fraction != null &&
        int.parse(fraction[1]!) >= int.parse(fraction[2]!)) {
      return null;
    }
    switch (amount.measure) {
      case Measure.weight when read.item == null:
        if (_metric.contains(amount.unit)) {
          if (metric != null || !decimal) return null;
          metric = amount;
        } else {
          if (imperial != null) return null;
          imperial = amount;
        }
      case Measure.volume
          when read.item == null && _milliliters.containsKey(amount.unit):
        if (_metric.contains(amount.unit) && !decimal) return null;
        measures.add(amount);
      case Measure.count:
        final said = word.toLowerCase();
        // A noun is a word written out: "30 gm" and "5 cc" are amounts in a
        // unit the recipe parser lacks, and "2 x 15 g" counts no serving. "2
        // each 15 g" does not either, and "8 servings (240 g)" is eight.
        if (count != null ||
            amount.unit == null && !_writtenOut.hasMatch(word) ||
            _notANoun.contains(said) ||
            _servings.contains(said) && parseQuantity(amount.quantity) != 1) {
          return null;
        }
        // The parser names some containers after a whole number only ("1
        // pouch" is a package, "½ pouch" a pouch): the serving's is named as
        // a recipe line's "1 pouch" is, or the two never pair. Else the noun
        // as typed.
        final named = parseIngredientLine('1 $word').amounts.singleOrNull;
        count = amount.copyWith(
          unit:
              amount.unit ??
              (named?.measure == Measure.count ? named?.unit : null) ??
              word,
        );
        measures.add(count);
      default:
        return null;
    }
  }
  double ml(Amount a) => parseQuantity(a.quantity)! * _milliliters[a.unit]!;
  double grams(Amount a) => parseQuantity(a.quantity)! * _grams[a.unit]!;
  // One amount said in two units: they differ by their rounding, never by
  // more than a third and half a gram or a milliliter ("1 Tbsp (20 mL)",
  // "⅛ tsp (1 mL)", "1 oz (30 g)").
  bool one(double a, double b) => a <= b * 4 / 3 + 0.5 && b <= a * 4 / 3 + 0.5;
  final volumes = [
    for (final a in measures)
      if (a.measure == Measure.volume) ml(a),
  ];
  if (volumes.any((v) => volumes.any((w) => !one(v, w)))) return null;
  if (metric != null &&
      imperial != null &&
      !one(grams(metric), grams(imperial))) {
    return null;
  }
  final weight =
      metric ??
      imperial ??
      measures.where((a) => a.unit == 'milliliter').firstOrNull;
  if (weight == null) return null;
  // Milliliters are the weight only of a serving that names no count, or
  // that starts with a count of one or less, no decimal ("1 can (355 mL)",
  // "½ bottle (250 mL)"): in "1 cup (240 mL / 30 gramos)" and in "0.6 gramos
  // (1 mL)" the count is a weight in a unit the recipe parser lacks. With no
  // weight printed, [measures] holds every amount.
  if (weight.measure == Measure.volume &&
      count != null &&
      (!identical(measures.first, count) ||
          count.quantity.contains('.') ||
          parseQuantity(count.quantity)! > 1)) {
    return null;
  }
  final weighs = grams(weight);
  // No food weighs twice its volume of water: "2 Tbsp (454 g)" is the jar.
  if (weighs > 100000 || volumes.any((v) => weighs > 2 * v + 0.5)) return null;
  return PackageServing(trimmed, weight, measures);
}

/// A number as a package prints one: "1 1/2", "1-1/2", "1/4", "1¼", "¼",
/// "0.6", "0,6", "30". No range; no point or comma first (in "about.28 g"
/// the point is no decimal point), and no zero before another digit
/// ("approx.05 g" is no 5 g); one or two decimals: "1,000" and "1.000" do not say whether they
/// are one or a thousand.
final String _number =
    '(?!0\\d)(?:\\d+[ -]\\d+/\\d+|\\d+/\\d+|\\d+ ?[$vulgarFractionChars]'
    '|[$vulgarFractionChars]|\\d+(?:[.,]\\d{1,2})?)';

/// The one word after a number: its unit or a count's noun, letters with a
/// hyphen or an apostrophe between them only, and a dot after them or not.
/// Two words only where the first is "fl", "fl." or "fluid".
const String _words = r"(?:fl(?:uid|\.)? )?\p{L}+(?:['’-]\p{L}+)*\.?";

/// An amount: its number and its word, "about" before it or not.
final String _one = '(?:(?:about|approx\\.?|~) ?)?($_number) ?($_words)';

/// The whole text, each run of blanks one blank: an amount, then a
/// parenthesis of one to three more, or one more after a comma, a slash, a
/// semicolon or a blank. Its groups are the amounts, a number and its word.
final RegExp _shape = RegExp(
  '^$_one(?: ?\\( ?$_one(?: ?[/,;] ?$_one)?(?: ?[/,;] ?$_one)? ?\\)'
  '| ?[,/;] ?$_one| $_one)?\$',
  unicode: true,
  caseSensitive: false,
);

final RegExp _fraction = RegExp(r'(\d+)/(\d+)$');

final RegExp _vulgar = RegExp('[$vulgarFractionChars]');

/// A word of three letters or more, one of them a vowel (y and the accented
/// vowels of western Europe too), and no dot.
final RegExp _writtenOut = RegExp(
  r"^(?=.*[aeiouyà-æè-ïò-öø-ýÿ])(?:['’-]?\p{L}){3,}$",
  unicode: true,
  caseSensitive: false,
);

/// Written-out words that make a number something else than a count of the
/// serving.
const Set<String> _notANoun = {
  'per',
  'par',
  'pour',
  'each',
  'times',
  'and',
  'plus',
  'about',
  'approx',
};

const Set<String> _servings = {'serving', 'servings', 'portion', 'portions'};

/// The metric units, whose amounts a package prints in decimals.
const Set<String> _metric = {
  'gram',
  'kilogram',
  'milliliter',
  'centiliter',
  'deciliter',
  'liter',
};

/// The grams in each unit [PackageServing.weight] may have (1 mL read as 1 g).
const Map<String, num> _grams = {
  'gram': 1,
  'milliliter': 1,
  'kilogram': 1000,
  'ounce': 28.35,
  'pound': 453.6,
};

/// A label's milliliters in each volume a serving is printed in.
const Map<String, num> _milliliters = {
  'milliliter': 1,
  'centiliter': 10,
  'deciliter': 100,
  'liter': 1000,
  'teaspoon': 5,
  'dessertspoon': 10,
  'tablespoon': 15,
  'fluid ounce': 30,
  'cup': 240,
  'pint': 480,
  'quart': 960,
  'gallon': 3840,
};
