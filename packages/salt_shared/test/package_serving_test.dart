// The package serving reader (typed-in nutrition).
//
// Every print below is EXAMPLE INPUT, as a person types it, not a real
// package's: no corpus file holds a package's serving. The refusals are
// SYNTHESIZED.

import 'package:salt_shared/salt_shared.dart';
import 'package:test/test.dart';

/// [a] as "quantity unit".
String _say(Amount a) => '${a.quantity} ${a.unit}';

/// What [print] reads as: its weight, its measures, `mlAsGrams`; or null.
(String, List<String>, bool)? _read(String print) {
  final serving = parsePackageServing(print);
  return serving == null
      ? null
      : (
          _say(serving.weight),
          serving.measures.map(_say).toList(),
          serving.mlAsGrams,
        );
}

const _oneCan = ('355 milliliter', ['1 can', '355 milliliter'], true);

const _eightFluidOunces = (
  '240 milliliter',
  ['8 fluid ounce', '240 milliliter'],
  true,
);

void main() {
  // print -> its weight, its measures in order, and whether its milliliters are
  // read as grams.
  const reads = <String, (String, List<String>, bool)>{
    // One amount.
    '100 g': ('100 gram', [], false),
    '100g': ('100 gram', [], false),
    '250 mL': ('250 milliliter', ['250 milliliter'], true),
    '4 oz': ('4 ounce', [], false),
    '1 lb': ('1 pound', [], false),
    '0.5 kg': ('0.5 kilogram', [], false),
    // One amount and a parenthesis.
    '¼ tsp (0.6 g)': ('0.6 gram', ['1/4 teaspoon'], false),
    '1/4 tsp (0.6g)': ('0.6 gram', ['1/4 teaspoon'], false),
    '2/3 cup (55g)': ('55 gram', ['2/3 cup'], false),
    '1 cup(30g)': ('30 gram', ['1 cup'], false),
    '1 cup ( 30 g )': ('30 gram', ['1 cup'], false),
    '1 Tbsp (15 mL)': (
      '15 milliliter',
      ['1 tablespoon', '15 milliliter'],
      true,
    ),
    '28 g (1 oz)': ('28 gram', [], false),
    '1 oz (28 g)': ('28 gram', [], false),
    '1 lb (454 g)': ('454 gram', [], false),
    '1 kg (2.2 lb)': ('1 kilogram', [], false),
    '2 Tbsp (30 mL / 34 g)': (
      '34 gram',
      ['2 tablespoon', '30 milliliter'],
      false,
    ),
    '2 Tbsp (30 mL/34 g)': (
      '34 gram',
      ['2 tablespoon', '30 milliliter'],
      false,
    ),
    '2 Tbsp (30 mL, 34 g)': (
      '34 gram',
      ['2 tablespoon', '30 milliliter'],
      false,
    ),
    '2 Tbsp (30 mL; 34 g)': (
      '34 gram',
      ['2 tablespoon', '30 milliliter'],
      false,
    ),
    '1 oz (28 g / about 15 chips)': ('28 gram', ['15 chips'], false),
    '28 g (1 oz / 15 chips)': ('28 gram', ['15 chips'], false),
    '2 Tbsp (1 fl oz / 30 mL / 34 g)': (
      '34 gram',
      ['2 tablespoon', '1 fluid ounce', '30 milliliter'],
      false,
    ),
    '1 cup (8 fl oz, 240 mL, 245 g)': (
      '245 gram',
      ['1 cup', '8 fluid ounce', '240 milliliter'],
      false,
    ),
    '1 cup (8 fl oz; 240 mL; 245 g)': (
      '245 gram',
      ['1 cup', '8 fluid ounce', '240 milliliter'],
      false,
    ),
    '1 can (12 fl oz / 355 mL)': (
      '355 milliliter',
      ['1 can', '12 fluid ounce', '355 milliliter'],
      true,
    ),
    // Two amounts.
    '1 bar 40 g': ('40 gram', ['1 bar'], false),
    '30 g 2 Tbsp': ('30 gram', ['2 tablespoon'], false),
    '2 Tbsp, 30 g': ('30 gram', ['2 tablespoon'], false),
    '2 Tbsp ,30 g': ('30 gram', ['2 tablespoon'], false),
    '2 Tbsp; 30 g': ('30 gram', ['2 tablespoon'], false),
    '2 Tbsp / 30 g': ('30 gram', ['2 tablespoon'], false),
    '1 Tbsp/15 g': ('15 gram', ['1 tablespoon'], false),
    '1 Tbsp./15 g': ('15 gram', ['1 tablespoon'], false),
    '40 g, 1 bar': ('40 gram', ['1 bar'], false),
    // The other number forms.
    '1 1/2 cups (45 g)': ('45 gram', ['1 1/2 cup'], false),
    '1½ cups (45 g)': ('45 gram', ['1 1/2 cup'], false),
    '1 ½ cups (45 g)': ('45 gram', ['1 1/2 cup'], false),
    '1.5 cups (45 g)': ('45 gram', ['1.5 cup'], false),
    '1,5 oz': ('1.5 ounce', [], false),
    '0,6 g': ('0.6 gram', [], false),
    '1 tsp (4,5 g)': ('4.5 gram', ['1 teaspoon'], false),
    '0.25 g': ('0.25 gram', [], false),
    '¾ oz (21 g)': ('21 gram', [], false),
    '1/4 lb': ('1/4 pound', [], false),
    // A decimal comma, before any word and after any number of digits.
    '1,5 crackers (10 g)': ('10 gram', ['1.5 crackers'], false),
    '1,5 bars (60 g)': ('60 gram', ['1.5 bars'], false),
    '12,1 bar (40 g)': ('40 gram', ['12.1 bar'], false),
    '0,5 cup (30 g)': ('30 gram', ['0.5 cup'], false),
    '102,5 g': ('102.5 gram', [], false),
    '15 crackers (102,5 g)': ('102.5 gram', ['15 crackers'], false),
    '1,00 g': ('1.00 gram', [], false),
    // A decimal below one starts with its zero.
    '0.6 g': ('0.6 gram', [], false),
    '0.5 g': ('0.5 gram', [], false),
    '0,05 g': ('0.05 gram', [], false),
    '0.5 oz': ('0.5 ounce', [], false),
    '~0.5 oz': ('0.5 ounce', [], false),
    'about 0.25 cup (30 g)': ('30 gram', ['0.25 cup'], false),
    '1/8 tsp (0.6g)': ('0.6 gram', ['1/8 teaspoon'], false),
    '1 cup 0.5 g': ('0.5 gram', ['1 cup'], false),
    'approx.0.5 g': ('0.5 gram', [], false),
    // A zero alone before its fraction, and a zero after another digit.
    '0 ½ tin (30 g)': ('30 gram', ['0 1/2 can'], false),
    '0½ tin (30 g)': ('30 gram', ['0 1/2 can'], false),
    '0 1/2 cup (30 g)': ('30 gram', ['0 1/2 cup'], false),
    '10 g': ('10 gram', [], false),
    '105 g': ('105 gram', [], false),
    '1.05 g': ('1.05 gram', [], false),
    // The point is the word's, the comma cuts two amounts.
    'approx.5 g': ('5 gram', [], false),
    'approx.30 g': ('30 gram', [], false),
    'approx.25 cup (30 g)': ('30 gram', ['25 cup'], false),
    '1 cup ,5 g': ('5 gram', ['1 cup'], false),
    // A hyphen in a mixed number.
    '1-1/4 cups (58 g)': ('58 gram', ['1 1/4 cup'], false),
    '2-3/4 cups (60 g)': ('60 gram', ['2 3/4 cup'], false),
    '1-1/2 bars (60 g)': ('60 gram', ['1 1/2 bars'], false),
    '1-1/4 oz': ('1 1/4 ounce', [], false),
    '1-11/16 oz': ('1 11/16 ounce', [], false),
    '1-11/16 oz (48 g)': ('48 gram', [], false),
    '1 11/16 oz (48 g)': ('48 gram', [], false),
    '1-11/16 cups (48 g)': ('48 gram', ['1 11/16 cup'], false),
    // The other volumes.
    '1 tsp (5 mL)': ('5 milliliter', ['1 teaspoon', '5 milliliter'], true),
    '1 dessertspoon (10 mL)': (
      '10 milliliter',
      ['1 dessertspoon', '10 milliliter'],
      true,
    ),
    '1 fl oz (30 mL)': (
      '30 milliliter',
      ['1 fluid ounce', '30 milliliter'],
      true,
    ),
    '1 fl. oz. (30 mL)': (
      '30 milliliter',
      ['1 fluid ounce', '30 milliliter'],
      true,
    ),
    // Two words, for a fluid ounce only.
    '8 fl oz (240 mL)': _eightFluidOunces,
    '8 fl. oz. (240 mL)': _eightFluidOunces,
    '8 fl. oz (240 mL)': _eightFluidOunces,
    '8 fluid ounces (240 mL)': _eightFluidOunces,
    '8 fluid oz (240 mL)': _eightFluidOunces,
    '8 FL OZ (240 mL)': _eightFluidOunces,
    '1 pint (473 mL)': ('473 milliliter', ['1 pint', '473 milliliter'], true),
    '1 quart (946 mL)': ('946 milliliter', ['1 quart', '946 milliliter'], true),
    '1/2 gallon (1.9 L / 1893 mL)': (
      '1893 milliliter',
      ['1/2 gallon', '1.9 liter', '1893 milliliter'],
      true,
    ),
    '2 cl (20 mL)': ('20 milliliter', ['2 centiliter', '20 milliliter'], true),
    '2 dL (200 mL)': (
      '200 milliliter',
      ['2 deciliter', '200 milliliter'],
      true,
    ),
    '1 L (1000 mL)': ('1000 milliliter', ['1 liter', '1000 milliliter'], true),
    // Counts: a unit of the recipe parser by its name, whatever its letters.
    '1 slice (28 g)': ('28 gram', ['1 slice'], false),
    '2 slices (56 g)': ('56 gram', ['2 slice'], false),
    '1 package (85 g)': ('85 gram', ['1 package'], false),
    '1 pkg (40 g)': ('40 gram', ['1 package'], false),
    '1 pkg. (40 g)': ('40 gram', ['1 package'], false),
    '2 sachets (10 g)': ('10 gram', ['2 packet'], false),
    '3 pieces (30 g)': ('30 gram', ['3 piece'], false),
    '1 container (170 g)': ('170 gram', ['1 container'], false),
    '1 scoop (30 g)': ('30 gram', ['1 scoop'], false),
    // A container by the name "1 <word>" has, whatever the number.
    '1 pouch (250 g)': ('250 gram', ['1 package'], false),
    '½ pouch (125 g)': ('125 gram', ['1/2 package'], false),
    '1/2 pouch (125 g)': ('125 gram', ['1/2 package'], false),
    '0.5 pouch (125 g)': ('125 gram', ['0.5 package'], false),
    '½ tin (200 g)': ('200 gram', ['1/2 can'], false),
    '1/2 tub (150 g)': ('150 gram', ['1/2 container'], false),
    '1/2 sachet (4 g)': ('4 gram', ['1/2 packet'], false),
    '½ bar (20 g)': ('20 gram', ['1/2 bar'], false),
    // Any other noun as typed, a word written out: each vowel alone, and
    // the marks between letters.
    '5 crackers (30 g)': ('30 gram', ['5 crackers'], false),
    '2.5 cookies (30 g)': ('30 gram', ['2.5 cookies'], false),
    '1/2 pizza (140 g)': ('140 gram', ['1/2 pizza'], false),
    '1 egg (50 g)': ('50 gram', ['1 egg'], false),
    '1 roll (45 g)': ('45 gram', ['1 roll'], false),
    '1 bun (60 g)': ('60 gram', ['1 bun'], false),
    '1 fry (5 g)': ('5 gram', ['1 fry'], false),
    '1 thé (2 g)': ('2 gram', ['1 thé'], false),
    '1 crêpe (30 g)': ('30 gram', ['1 crêpe'], false),
    '1 œuf (50 g)': ('50 gram', ['1 œuf'], false),
    '1 K-Cup (12 g)': ('12 gram', ['1 K-Cup'], false),
    '1 K-cup (12 g)': ('12 gram', ['1 K-cup'], false),
    "1 l'éclair (60 g)": ('60 gram', ["1 l'éclair"], false),
    '1 l’éclair (60 g)': ('60 gram', ['1 l’éclair'], false),
    '1 oz-bar (28 g)': ('28 gram', ['1 oz-bar'], false),
    '1 serving (30 g)': ('30 gram', ['1 serving'], false),
    '1 portion (30 g)': ('30 gram', ['1 portion'], false),
    // Milliliters are the weight beside a first count of one or less, no
    // decimal.
    '1 can (355 mL)': _oneCan,
    '1 can, 355 mL': _oneCan,
    '1 can 355 mL': _oneCan,
    '½ can (177 mL)': ('177 milliliter', ['1/2 can', '177 milliliter'], true),
    '1/2 bottle (250 mL)': (
      '250 milliliter',
      ['1/2 bottle', '250 milliliter'],
      true,
    ),
    // Any count, anywhere, beside a printed weight.
    '0.5 can (177 mL / 180 g)': (
      '180 gram',
      ['0.5 can', '177 milliliter'],
      false,
    ),
    '12 cans (355 g)': ('355 gram', ['12 can'], false),
    '12 cans (355 mL / 360 g)': (
      '360 gram',
      ['12 can', '355 milliliter'],
      false,
    ),
    '10 drops (0.5 mL / 0.5 g)': (
      '0.5 gram',
      ['10 drop', '0.5 milliliter'],
      false,
    ),
    '355 mL (1 can / 360 g)': ('360 gram', ['355 milliliter', '1 can'], false),
    '30 mL (1 oz / 2 scoops)': ('1 ounce', ['30 milliliter', '2 scoop'], false),
    '1 cup (240 mL / 30 gramos / 30 g)': (
      '30 gram',
      ['1 cup', '240 milliliter', '30 gramos'],
      false,
    ),
    '1 cup (240 mL / 1 onza / 30 g)': (
      '30 gram',
      ['1 cup', '240 milliliter', '1 onza'],
      false,
    ),
    // "About", before any amount.
    'about 5 crackers (30 g)': ('30 gram', ['5 crackers'], false),
    'approx. 5 crackers (30 g)': ('30 gram', ['5 crackers'], false),
    'approx 5 crackers (30 g)': ('30 gram', ['5 crackers'], false),
    '~5 crackers (30 g)': ('30 gram', ['5 crackers'], false),
    '~ 5 crackers (30 g)': ('30 gram', ['5 crackers'], false),
    'About 12 chips (about 28 g)': ('28 gram', ['12 chips'], false),
    '1 cup (approx. 30 g)': ('30 gram', ['1 cup'], false),
    '1 cup about 30 g': ('30 gram', ['1 cup'], false),
    '12 chips Approx. 28 g': ('28 gram', ['12 chips'], false),
    // The digit straight after it.
    '1 bar about40 g': ('40 gram', ['1 bar'], false),
    '1 bar approx40 g': ('40 gram', ['1 bar'], false),
    '1 g about3 chips': ('1 gram', ['3 chips'], false),
    // Capitals.
    '1 T (15 g)': ('15 gram', ['1 tablespoon'], false),
    '1 t (5 g)': ('5 gram', ['1 teaspoon'], false),
    '1 TBSP (15 G)': ('15 gram', ['1 tablespoon'], false),
    '1 CUP (240 ML)': ('240 milliliter', ['1 cup', '240 milliliter'], true),
    '1 BAR (40 G)': ('40 gram', ['1 BAR'], false),
    // Every run of blanks is one blank: a no-break space (\u00a0), a tab and a
    // line break too, inside a mixed number and a fluid ounce too.
    '1  cup   (30  g)': ('30 gram', ['1 cup'], false),
    '1\u00a0cup\u00a0(30\u00a0g)': ('30 gram', ['1 cup'], false),
    '1\tcup\t(30\tg)': ('30 gram', ['1 cup'], false),
    '1 cup\n30 g': ('30 gram', ['1 cup'], false),
    '1 cup \r\n (30 g)': ('30 gram', ['1 cup'], false),
    '1\u00a01/2 cups (45 g)': ('45 gram', ['1 1/2 cup'], false),
    '1  ½ cups (45 g)': ('45 gram', ['1 1/2 cup'], false),
    '8 fl\u00a0 oz (240 mL)': _eightFluidOunces,
  };

  // The rule that refuses -> its prints.
  const refusals = <String, List<String>>{
    'a label, and words of the package or the food outside an amount': [
      'Serving size 1 cup (30 g)',
      'Serving Size: 2 Tbsp (30 g)',
      'Per 1 cup (30 g)',
      'Portion: 30 g',
      'Net Wt 170 g',
      '1 can (net wt 170 g)',
      '8 servings per container 2/3 cup (55 g)',
      '2/3 cup (55 g) 8 servings per container',
      '3 Tbsp (23 g) makes 1 cup',
      '3 Tbsp (23 g / makes 1 cup)',
      '1 cup (30 g) prepared',
      '1 bag (30 g) chips',
      '5 g (1 c. à café)',
      '5 large round crackers (30 g)',
      '1 Tbsp* (15 g)',
      '1 Tbsp (15 g)*',
      '1 cup (30 g).',
      '100 g,',
    ],
    'a second parenthesis, or one that does not close': [
      '3 cups (85 g) (4 Tbsp)',
      '2 Tbsp (30 mL) (34 g)',
      '1 cup (30 g) 1 oz',
      '(30 g)',
      '(1 cup) 30 g',
      '1 cup ((30 g))',
      '1 cup (30 g',
      '1 cup 30 g)',
      '1 cup ()',
      '1 cup (30 g /)',
    ],
    'square brackets': ['1 bar [40 g]', '[40 g]', '1 cup {30 g}'],
    'three amounts outside a parenthesis, or five amounts': [
      '1 cup, 240 mL, 245 g',
      '1 cup 240 mL 245 g',
      '2 Tbsp / 30 mL / 34 g',
      '1 cup, 240 mL (245 g)',
      '1 cup (8 fl oz / 240 mL / 245 g / 1 bowl)',
      '1 cup (8 fl oz, 240 mL, 245 g, 8.6 oz)',
    ],
    'another sign between two amounts, or none': [
      '1 bar.40 g',
      '1 Tbsp15 g',
      '1 cup = 30 g',
      '1 cup - 30 g',
      '1 cup: 30 g',
      '1 cup (30 g + 1 oz)',
    ],
    'a range': [
      '2-3 Tbsp (30 g)',
      '2–3 Tbsp (30 g)',
      '2 to 3 Tbsp (30 g)',
      '2-3 cookies (30 g)',
      '10-12 chips (28 g)',
      '1/2-3/4 cup (60 g)',
      '1 cup (30-35 g)',
    ],
    'a number that starts with its point or its comma': [
      '.6 g',
      '.25 g',
      '.125 g',
      '.0 g',
      '.5 oz',
      '~.5 oz',
      '.5 cup (30 g)',
      'about .25 cup (30 g)',
      '1/8 tsp (.6g)',
      '1 cup .5 g',
      '1 cup, .5 g',
      '.5 can (177 mL)',
      // The point after "about" is no decimal point.
      '15 chips (about.28 g)',
      '1 bar about.30 mL',
      '15 chips (approx..28 g)',
      ',5 oz',
      ',5 g',
      '. 5 g',
      '..6 g',
      '0..6 g',
      '1 .6 g',
      '1.5.6 g',
      '1 bar.5 g',
      '1 fl.5 g',
      '1/.5 cup (30 g)',
    ],
    'a zero before another digit at the start of a number': [
      '05 g',
      '007 g',
      '00.5 g',
      '05.5 g',
      '01 can (355 mL)',
      '00 ½ tin (30 g)',
      '01½ cups (45 g)',
      '01 1/2 cups (45 g)',
      '01/2 cup (30 g)',
      '1 cup (05 g)',
      '1 cup 05 g',
      '1 oz (28 g / 015 chips)',
      '12 eggs,086grams',
      // The point is the word's: 0.05 g as likely as 5 g.
      'approx.05 g',
      '2 Tbsp, approx.05 g',
      'about 05 g',
    ],
    'three decimals': [
      '1.125 oz',
      '1,125 crackers (10 g)',
      '15 crackers (1,025 g)',
      '0.028 kg',
      '1 tsp (0.625 g)',
      '0.333 cup (30 g)',
    ],
    'a thousands separator': ['1,000 g', '1.000 g', '1 000 g', '1,000.5 g'],
    'a spaced slash, or another sign in a fraction': [
      '1 / 2 cup (120 g)',
      '1/ 2 cup (120 g)',
      '1 /2 cup (120 g)',
      '1¼½ cups (45 g)',
      '½/2 cup (45 g)',
    ],
    'a hyphen in a mixed number with a blank beside it, a long dash, or a fraction character':
        [
          '1 -1/4 cups (58 g)',
          '1- 1/4 cups (58 g)',
          '1–1/4 cups (58 g)',
          '1-¼ cups (58 g)',
          '1--1/4 cups (58 g)',
        ],
    'a mark on a word, not between its letters': [
      '1 bar- (40 g)',
      '1 -bar (40 g)',
      "1 bar' (40 g)",
      '1 bar’ (40 g)',
      '1 cup- (900 g)',
      '1 c.u.p (30 g)',
      '1 fl.oz (30 mL)',
      '1 cup.. (30 g)',
    ],
    'no number, or no word after it': [
      'cup (30 g)',
      'g',
      'a cup (30 g)',
      'one bar (40 g)',
      '100',
      '1 (30 g)',
    ],
    'K1: zero, or a number the recipe parser reads otherwise': [
      '0 g',
      '0.0 g',
      '1 cup (0 g)',
      '0 cups (30 g)',
      '0/5 cup (30 g)',
      '99999999999999999999 g',
      '1/99999999999999999999 cup (30 g)',
      '99999999999999999999/99999999999999999999 cup (30 g)',
    ],
    'K2: a second word beside a weight': [
      '8 g protein',
      '1 cup (5 g fat)',
      '30 g dry',
      '1 bar (40 g net)',
      '4 oz cooked',
      '30 g serving',
      '2 pieces (15 g each)',
      '1 pound cake (30 g)',
      '2 heaping oz',
      '1 dry ounce (454 g)',
    ],
    'K2: a second word beside a volume': [
      '240 mL prepared',
      '½ cup dry (40 g)',
      '1 cup cooked (140 g)',
      '1 cup flour (120 g)',
      '1 cup (240 mL bottle)',
      '2 Tbsp mix (18 g)',
      '1 heaping Tbsp (20 g)',
      '2 level tsp (12 g)',
      '1 scant cup (30 g)',
      '1 each cup (30 g)',
      '1 metric cup (900 g)',
      '1 half cup (900 g)',
    ],
    'K2: a word before or after a fluid ounce, or "fl" before another word': [
      '1 US fl oz (30 mL)',
      '8 fl oz prepared (240 mL)',
      '1 fl cup (30 g)',
      '1 fl. cup (30 g)',
      '1 fluid cup (240 mL)',
      '1 fl can (355 mL)',
      '1 fl bar (30 g)',
      '1 fluid g',
    ],
    'K3: a second word beside a count': [
      '1 large egg (50 g)',
      '2 large eggs (100 g)',
      '1 medium apple (182 g)',
      '1 fun-size bar (17 g)',
      '1 dozen eggs (600 g)',
      '2 dozen cookies (240 g)',
      '1 half pizza (140 g)',
      '8 inch tortilla (49 g)',
      '100 calorie pack (20 g)',
      '1/3 second spray (0.25 g)',
      '2 slices bread (56 g)',
      '1 heaping scoop (30 g)',
      '1 tea bag (2 g)',
      '3 cookies total (30 g)',
      '2 cookies at 15 g',
      '2 pieces for 15 g',
      '1 packet makes 240 mL',
      '1 bar contains 40 g',
      '1 serving size 30 g',
      '8 per box (30 g)',
      '2 bars each (30 g)',
      '2 bread servings (60 g)',
    ],
    'K3: a noun not written out: under three letters, no vowel, or a dot': [
      '30 gm',
      '1 cup (30 gm)',
      '1 cup (240 mL / 30 gm)',
      '1 cup (30 grm)',
      '5 cc',
      '5 cc (5 g)',
      '500 mg',
      '500 mg (0.5 g)',
      '15 g (500 mg)',
      '500 mcg (1 g)',
      '3 pcs',
      '3 pcs (30 g)',
      '2 pc. (30 g)',
      '2 x',
      '2 x 15 g',
      '2 X (15 g)',
      '2 of (30 g)',
      '2 de (30 g)',
      '15 ea (30 g)',
      '1 Tb',
      '1 Tb (454 g)',
      '8 fl (240 g)',
      '1 ox (50 g)',
      // Three characters, two letters.
      '1 a-b (30 g)',
      "1 l'a (30 g)",
      '1 l’a (30 g)',
      // No vowel in ç and ñ.
      '3 pçs (30 g)',
      '3 ñññ (30 g)',
      '1 bar. (40 g)',
      '2 sec. (0.5 g)',
    ],
    'K3: a word that makes the number no count of the serving': [
      '8 per (30 g)',
      '8 PER (30 g)',
      '8 par (30 g)',
      '2 pour 30 g',
      '2 each 15 g',
      '2 Each (30 g)',
      '2 times 15 g',
      '2 and 15 g',
      '1 plus 15 g',
      '5 about (30 g)',
      '2 about 15 g',
      '1 approx (30 g)',
    ],
    'K3: servings other than one': [
      '8 servings (240 g)',
      '2 Servings (60 g)',
      '2 serving (60 g)',
      '2 portions (60 g)',
      '2 PORTION (60 g)',
      '½ serving (15 g)',
      '0.5 portion (15 g)',
      '240 g (8 servings)',
    ],
    'K4: two weights in grams or kilograms': [
      '30 g (30 g)',
      '30 g (0.03 kg)',
      '15 g, 30 g',
      '240 g (30 g)',
      '1 bar (40 g / 45 g)',
    ],
    'K4: two weights in ounces or pounds': [
      '1 oz, 1 oz',
      '1 lb (16 oz)',
      '1 can (15 oz / 14.5 oz)',
      '16 oz (1 oz)',
    ],
    'K4: a metric and an imperial weight that disagree': [
      '1 oz (40 g)',
      '16 oz (30 g)',
      '30 g (12 oz)',
      '1 lb (16 g)',
      '1 jar (12 oz / 32 g)',
    ],
    'K5: volumes that disagree': [
      '1 pint (240 mL)',
      '1 gal (240 mL)',
      '500 mL, 1 Tbsp',
      '1 Tbsp (500 mL)',
      '1 pint (2/3 cup / 88 g)',
      '12 fl oz (1 Tbsp / 15 mL)',
      '1 cup (240 mL / 1 quart)',
      // Each agrees with the first, not with the other.
      '1 cup (320 mL / 6 fl oz)',
      '1 cup (6 fl oz / 320 mL)',
      '190 mL (300 mL / 1 cup / 30 g)',
      '1 cup (300 mL / 190 mL / 30 g)',
      '3 Tbsp (60 mL / 7.5 tsp)',
    ],
    'K6: two counts': [
      '1 packet (12 chips / 30 g)',
      '1 container (2 scoops / 60 g)',
      '30 g (6 bars / 1 bar)',
      '1 box (10 bars, 400 g)',
      '2 bars (2 bars / 40 g)',
    ],
    'K7: a fraction of a metric unit': [
      '½ g',
      '1/2 g',
      '1 1/2 g',
      '1-1/4 g',
      '1 cup (7½ g)',
      '½ kg',
      '½ mL',
      '1/2 L (500 mL)',
      '½ L (500 mL)',
      '1 Tbsp (14 3/4 mL)',
      '2 1/2 cl (25 mL)',
      '½ dL (50 mL)',
    ],
    'K7: a fraction of 1 or more': [
      '8/1 cup (30 g)',
      '3/2 cups (45 g)',
      '1/1 cup (30 g)',
      '1 3/2 cups (75 g)',
      '4/2 bars (40 g)',
      '1/0 cup (30 g)',
    ],
    'K8: more weight than twice the volume of water': [
      '2 Tbsp (454 g)',
      '454 g, 2 Tbsp',
      '1 cup (500 g)',
      '1 Tbsp (100000 g)',
      '1 cup (2 lb)',
      '1 cup (200 mL / 450 g)',
      '200 mL (1 cup / 450 g)',
    ],
    'K9: no weight and no milliliters': [
      '1 cup',
      '5 crackers',
      '1 L',
      '25 cl',
      '2 Tbsp / 1 scoop',
      '1 pint (2 cups)',
      '1 cup (8 fl oz)',
    ],
    'K9: milliliters alone beside a count in decimals': [
      '0.5 can (177 mL)',
      '0,5 can (177 mL)',
      '1.00 can (355 mL)',
      '0.6 gramos (1 mL)',
    ],
    'K9: milliliters alone beside a count above one, or not the first amount': [
      '12 cans (355 mL)',
      '12 cans / 355 mL',
      '1.5 cans (355 mL)',
      '1½ cans (355 mL)',
      '10 drops (0.5 mL)',
      '5 crackers (30 mL)',
      '355 mL (1 can)',
      '355 mL, 1 can',
      '1 cup (1 can / 240 mL)',
      '1 cup (240 mL / 30 gramos)',
      '1 cup (240 mL / 1 onza)',
      '1 cup (240 mL / 100 calories)',
      '100 gramos (240 mL)',
    ],
    'K9: more than 100 kg': [
      '100001 g',
      '101 kg',
      '221 lb',
      '3528 oz',
      '101 L (101000 mL)',
    ],
  };

  // A wrong weight or a wrong measure in one of the earlier readers: taken
  // from the prints their checkers wrote, prints_collected.tsv of 2026-12-22
  // (not in the repository).
  const readWrongBefore = [
    '1 cup / servings per container 8 / 30 g',
    '1 bar / Servings per box 6 / 40 g',
    'Net Wt 16 oz. Servings per container 8 / 1 cup (30 g)',
    '(8 oz) Servings per container 8 / 1 cup (30 g)',
    'About 2 1 / 2 servings per container 1 cup (120 g)',
    'About eight servings per container 1 / 2 cup (55 g)',
    'Several servings per bag 1 / 4 cup (30 g)',
    '½ serving per packet 1 / 2 cup (55 g)',
    'Servings Per Container 8/1 cup (30 g)',
    'Servings Per Container 8 1/2 cup (55 g)',
    'Servings Per Container 8 ½ cup (55 g)',
    'Servings per loaf 8 1/2 slices (55 g)',
    'Serves 8 1/2 cup (55 g)',
    'Per Container about 8 1/2 cup (55 g)',
    'makes 1 cup / 2 Tbsp (30 g)',
    'Per jar 2 / 3 cup (120 g)',
    '1 cup, servings per container 8 / 30 g',
    '8 servings per bottle (500 mL), 1 Tbsp (15 mL)',
    '500 mL bottle, 1 Tbsp (15 mL)',
    '500 mL, 1 Tbsp (15 mL)',
    '32 fl oz (946 mL) / 1 cup (240 mL)',
    '1 L (1000 mL), 1 cup (240 mL)',
    '340 g jar, 2 Tbsp (30 mL)',
    '340 g, 2 Tbsp (30 mL)',
    '340 g / 2 Tbsp (30 mL)',
    '16 oz (454 g) 1 cup (240 mL)',
    '12 oz jar, 2 Tbsp (30 mL)',
    'NET WT 12 OZ (340g) Serving size 2 Tbsp (32 g)',
    '8 servings per box, 320 g total, 1 cup',
    '8 servings per container (240 g), 1 cup',
    '6 bars / 1 bar (40 g)',
    '12 cookies / 1 cookie (28 g)',
    '10 tortillas (1 tortilla) (49 g)',
    '8 cups / 1 cup (55 g)',
    '1 quart, 1 cup (240 mL)',
    '1.5 qt / 2/3 cup (88 g)',
    '300 g bag, 10 servings per bag',
    '440 g (8 servings), 1 cup',
    '440 g / 8 servings / 1 cup',
    '12 oz (8 servings), 2 Tbsp',
    '1 tub (454 g), 2 Tbsp',
    '2 servings (1/2 can each) (240 g)',
    '1 cookie (10 per bag, 300 g)',
    '1 cookie; 10 per bag; 300 g',
    '1 packet (8 packets per box) (320 g)',
    '1 packet / 8 per box / 320 g',
    '1/2 gallon, 1 cup (240 mL)',
    '64 fl oz / 8 fl oz (240 mL)',
    '1 pint / 2 Tbsp (30 g)',
    '1 pint (2/3 cup) (88 g)',
    '16 fl oz, 1 Tbsp (15 g)',
    '12 fl oz bottle (1 Tbsp / 15 mL)',
    '1 cup prepared (2 Tbsp mix) (18 g)',
    '1/2 cup cooked (1/4 cup dry) (45 g)',
    '1 cup (8 g protein)',
    '1 cup (240 mL / 8 g protein)',
    '1 cup (240 mL) 12 g sugar alcohol',
    '1 bottle (330 mL) 20 g whey',
    'Serving size.1 cup (30 g)',
    'Serving Size.2 cookies (28 g)',
    '8 servings per container.30 g (1 cup)',
    '8 servings per container.5 crackers (16 g)',
    'Drained weight 240 g, 1 cup',
    '300 g in bag, 1 cup',
    '300 g total, 1 cup',
    '1 cup (total 300 g)',
    '16 oz (454 g) Serving size 30 g',
    '16 oz (454 g)\nServing size 30 g',
    '1 jar (454 g) Serving size 32 g',
    '12 oz (340 g) one serving 30 g',
    '454 g (serving size 30 g)',
    '454 g (30 g serving)',
  ];

  // (the rule, the print at its bound, the first print past it).
  final bounds = [
    ('volumes, the second larger', '1 Tbsp (20.5 mL)', '1 Tbsp (20.51 mL)'),
    ('volumes, the second smaller', '1½ tsp (5.25 mL)', '1½ tsp (5.24 mL)'),
    (
      'volumes, the third by the second',
      '1 cup (300 mL / 224.63 mL / 30 g)',
      '1 cup (300 mL / 224.62 mL / 30 g)',
    ),
    ('weights, the grams heavier', '1 oz (38.3 g)', '1 oz (38.31 g)'),
    ('weights, the grams lighter', '1 oz (20.89 g)', '1 oz (20.88 g)'),
    ('twice the water', '1 Tbsp (30.5 g)', '1 Tbsp (30.51 g)'),
    ('100 kg in grams', '100000 g', '100001 g'),
    ('100 kg in kilograms', '100 kg', '100.01 kg'),
    ('100 kg in milliliters', '100000 mL', '100001 mL'),
    ('two decimals', '0.25 g', '0.255 g'),
    ('a fraction below one', '9/10 cup (30 g)', '10/10 cup (30 g)'),
    ('one serving', '1 serving (30 g)', '2 servings (30 g)'),
    ('one count beside milliliters', '1 can (355 mL)', '1 1/100 cans (355 mL)'),
    ('three letters', '1 egg (50 g)', '1 eg (50 g)'),
    // 120 and 121 characters, the blanks around them not counted, a run of
    // blanks between them counted whole.
    (
      '120 characters, most of them blanks',
      '1 cup${' ' * 109}(30 g)',
      '1 cup${' ' * 110}(30 g)',
    ),
    ('120 characters', ' 1 ${'a' * 111} (30 g) ', '1 ${'a' * 112} (30 g)'),
  ];

  group('reads', () {
    reads.forEach((print, expected) {
      test('"$print"', () {
        final (weight, measures, mlAsGrams) = expected;
        final got = _read(print);
        expect(got, isNotNull);
        expect(got!.$1, weight);
        expect(got.$2, measures);
        expect(got.$3, mlAsGrams);
      });
    });
  });

  group('refuses', () {
    refusals.forEach((rule, prints) {
      group(rule, () {
        for (final print in prints) {
          test('"$print"', () => expect(_read(print), isNull));
        }
      });
    });
    group('an empty text', () {
      for (final print in ['', ' ', ' \n\t ', '\u00a0']) {
        test('"$print"', () => expect(_read(print), isNull));
      }
    });
    group('what an earlier reader read wrongly', () {
      for (final print in readWrongBefore) {
        test('"$print"', () => expect(_read(print), isNull));
      }
    });
  });

  // The one vowel of a noun, each letter of the class alone; a consonant of
  // the same block is none.
  group('a noun written out', () {
    for (final vowel in 'aeiouyàáâãäåæèéêëìíîïòóôõöøùúûüýÿÉŸ'.split('')) {
      test('"1 b${vowel}b (30 g)" reads', () {
        expect(_read('1 b${vowel}b (30 g)')!.$2, ['1 b${vowel}b']);
      });
    }
    for (final consonant in 'çñðþßÇÑ'.split('')) {
      test('"1 b${consonant}b (30 g)" does not', () {
        expect(_read('1 b${consonant}b (30 g)'), isNull);
      });
    }
  });

  group('at the bound and past it:', () {
    for (final (rule, reads, refused) in bounds) {
      test(rule, () {
        expect(_read(reads), isNotNull, reason: reads);
        expect(_read(refused), isNull, reason: refused);
      });
    }
  });

  test('the text is kept trimmed, every volume and the count in its order, and '
      'the weight is the grams, else the ounces, else the milliliters', () {
    expect(parsePackageServing(' \n1 Cup (30 g) ')!.text, '1 Cup (30 g)');
    // Its own blanks as typed.
    expect(
      parsePackageServing('\t1  Cup\n(30\u00a0g)\n')!.text,
      '1  Cup\n(30\u00a0g)',
    );
    expect(_read('2 Tbsp (1 scoop / 30 mL / 30 g)')!.$2, [
      '2 tablespoon',
      '1 scoop',
      '30 milliliter',
    ]);
    for (final (print, weight) in [
      ('30 mL (1 oz / 28 g)', '28 gram'),
      ('30 mL (28 g / 1 oz)', '28 gram'),
      ('30 mL (1 oz)', '1 ounce'),
      ('1 oz (30 mL)', '1 ounce'),
      ('2 Tbsp (30 mL)', '30 milliliter'),
    ]) {
      expect(_read(print)!.$1, weight, reason: print);
    }
  });
}
