/// Ingredient → FDC food matching: query normalization and candidate
/// ranking with a 0–1 confidence score.
library;

import 'package:meta/meta.dart';
import 'package:salt_server/src/nutrition/provider.dart';
import 'package:salt_shared/salt_shared.dart';

/// Words that describe handling/quality, not identity — dropped from the
/// search query so "unbleached all-purpose flour" still hits "Flour, wheat,
/// all-purpose". Deliberately small: over-stripping hurts more than it
/// helps ("unsalted", "brown", "dark" are identity and stay).
/// (Changed 2026-11-17, matcher v115: `unbleached` is still dropped from the
/// query and the key, but a line naming it ranks the unbleached record —
/// [namesUnbleached], a ranking token only.) (Changed 2026-11-17, matcher
/// v116: the item key still drops it; the DECISION key, `decisionKeyFor`,
/// carries it — "same kind only".)
const Set<String> _stopWords = {
  'fresh',
  'freshly',
  'optional',
  'preferably',
  'plus',
  'extra',
  'good-quality',
  'high-quality',
  'quality',
  'store-bought',
  'storebought',
  'homemade',
  'best',
  'favorite',
  'your',
  'assorted',
  'unbleached',
  'organic',
  // "1 dozen mussels" is mussels (Paella, 0105); the grams read the dozen.
  'dozen',
  // name-clean: words that praise the food without naming it ("220 g nice,
  // unsalted butter").
  'nice',
  'good',
  'beautiful',
  'lovely',
  // v154: "European-style" names how a butter is made, and USDA files no
  // butter by it (its one "European Style" record is a cocoa, SR 168774):
  // "European-style unsalted butter" (ATK 0758) and "salted European-style
  // butter" (Dessert Person) are butter, without or with salt. With the
  // word kept, FDC's recorded answers to both top with chunky peanut
  // butter at 0.70, above the gate; measured without the word, the ATK
  // line counts it (172469) and the Dessert Person line still counts
  // butter (173410), read by its core (engine.dart `_knownCore`).
  'european-style',
};

/// Preparation words — how the cook cuts/handles the food, never what it IS.
/// Dropped from the query so "minced fresh oregano" searches "oregano"
/// (otherwise "minced" hits "Ham, minced") and correct matches stop being
/// confidence-deflated by noise tokens. Deliberately CONSERVATIVE: anything
/// that could change the food's identity (raw/cooked/roasted/dried/ground)
/// stays out of this list. "leaves"/"cut" also stay out — dropping them turns
/// "bay leaves" into "bay".
const Set<String> _prepWords = {
  'minced',
  'chopped',
  'sliced',
  'diced',
  'grated',
  'shredded',
  'crushed',
  'crumbled',
  'halved',
  'quartered',
  'cored',
  'peeled',
  'seeded',
  'pitted',
  'trimmed',
  'sifted',
  'packed',
  'softened',
  'melted',
  'beaten',
  'cubed',
  'mashed',
  'thawed',
  'drained',
  'rinsed',
  'divided',
  'julienned',
  'shaved',
  'coarse',
  'coarsely',
  'fine',
  'finely',
  'thin',
  'thinly',
  'roughly',
  // "torn fresh basil" keyed 'torn basil' (checkpoint 5).
  'torn',
  // Size / vessel words: describe the piece bought, not the food. "small head
  // escarole" must search "escarole", not drag in "Beans, Dry, Small Red".
  // ("whole" stays — it's an FDC form, e.g. "whole milk", "whole wheat".)
  'small',
  'medium',
  'large',
  'head',
};

/// Items that are nutritionally (effectively) zero — matched locally so
/// they never cost an FDC request and never dilute the match ratio.
const Set<String> _waterLikeItems = {
  'water',
  'boiling water',
  'cold water',
  'warm water',
  'hot water',
  'ice water',
  'iced water',
  'tap water',
  // v44 (S6 a): rose-sangria's Simple Syrup, "5 ounces warm tap water".
  'warm tap water',
  'ice',
  'ice cubes',
  // v21: "3½ cups filtered water" (cold-brew coffee concentrate) counted
  // 385 g of "Water, tap" in check.
  'filtered water',
};

/// Kitchen-name → FDC-vocabulary synonyms applied word-by-word.
const Map<String, String> _synonyms = {
  'confectioners': 'powdered',
  "confectioners'": 'powdered',
  // FDC's house style for salt state.
  'unsalted': 'without salt',
  'salted': 'with salt',
  'scallions': 'green onions',
  'scallion': 'green onion',
  // FDC files semisweet bars under "Chocolate, dark, <n>%". Bittersweet is
  // its own item (v151, [_rankAs] 'bittersweet chocolate').
  'semisweet': 'dark',
};

/// Bumped whenever [normalizeItem], [itemKeyFor], the rewrite table or the
/// ranker changes what a line searches, how it is keyed, or how candidates
/// score. Folded into the nutrition staleness hash, so every computed recipe
/// becomes `stale` and the stale sweep re-resolves its engine rows (human
/// decisions are kept) — otherwise stored scores and picks stay frozen at the
/// matcher that wrote them, which the 2026-09-04 survey measured on every
/// computed recipe. Decision rows are re-keyed at boot from their item text
/// when this changes (services/decision_rekey.dart).
///
/// History: docs/MATCHER_HISTORY.md (v1–v78); from v79 on, docs/API.md's "matcher vNN" sections.
/// v79: matcher v84 (batch M82) — pieces and densities.
/// v80: matcher v85 (batch M83) — step readers.
/// v81: matcher v86 (batch M84) — two braised pairs and the marrow guard.
/// v82: matcher v87 (batch M85) — grated Parmesan on SR 170848.
/// v83: matcher v88 (batch M88) — the dredge's own figure (2706442 split).
/// v84: matcher v89 (batch M90) — printed densities over a record's own cup.
/// v85: matcher v90 (batch M86) — Foundation energy: 958 before 957.
/// v86: matcher v91 (batch M87) — the own-section rice route (two-word tail).
/// v87: matcher v92 (batch M89) — the grilled pizza's repeat multiplier.
/// v88: matcher v93 (batch M91) — doubanjiang on the miso record.
/// v89: matcher v94 (batch M92) — the braised turkey (roasted pairs, gated).
/// v90: matcher v95 (batch M93) — the C4 pan-fat share 3.71 % (two records).
/// v91: matcher v96 (batch M94) — the skimmed / poured-off browning fat
/// (FNDDS 2705972's oil per raw breast, 1.52 %).
/// v92: matcher v97 (batch M95) — the fries' uptake from FNDDS 2709458
/// (15 g oil per 119.89 g raw potato, 12.51 %; was SR 170698's derived 6.0).
/// v93: matcher v99 (batch M96) — the sweet-potato fries' uptake from FNDDS
/// 2709712 (10 g oil per 89.80 g raw sweet potato, 11.14 %; was the
/// potato's 12.51 % as a stand-in); FNDDS 2710048 (breaded) not read.
/// v94: matcher v100 (batch M97) — the uncoated shallow-fry reader (the
/// lifted-out pieces' film, FNDDS 2705972 as a stand-in) + the roux guard.
/// v95: matcher v101 (batch fix101) — the Run 073/074 fixes: a pick of a
/// move source kept as picked (migration 021), the 'used' basis naming every
/// printing step (nasi-goreng|9's text), two hash terms, the subsection caps.
/// v96: matcher v103 (batch fix103) — the Run 075/076 fixes: the Granny Smith
/// cup at v43 Y8's edible yield (176.9 g, was the gross 226.8 g; two rows),
/// one share predicate, every recipe's yield hashed, the hold's other record
/// (migration 022).
/// v97: matcher v104 (batch fix104) — the Run 077/078 fixes: the strawberries
/// cup at AH-102 item 2473's edible yield (133.24 g, was the gross 141.75 g;
/// one row), the cubed Granny Smith cup (132.68 g, the brown-betty print; the
/// stuffing section's row and its host's routed line), the reach of a
/// decision = the compute's, each reference line's resolved identity hashed.
/// v99: matcher v113 (batch M100) — record choice: rank-as and approximation
/// entries, the 'flavored' dock, the curry-leaf zero flavouring, the turkey
/// leg record in `ah102Records`.
/// v100: matcher v114 (batch M101) — egg parts, each on its own record (the
/// whole egg, the yolk, the white), every pair of two different parts.
/// v101: matcher v115 (batch M102) — a line naming `unbleached` ranks the
/// unbleached flour record ([namesUnbleached]).
/// v102: matcher v116 (batch M103) — the decision key of a line naming
/// `unbleached` carries the word ('unbleached all-purpose flour'): a person's
/// decision reaches the same kind only (`decisionKeyFor`); the boot re-key
/// moves the 172 corpus rows' stored key.
/// v103: matcher v117 (batch M104) — the strain and discard step readers: a
/// chile's strain head (`_strainHeadOf`), "transfer the … mixture" carries a
/// processor's lines to the pot (`_addsMixture`), a bone-in wing discarded by
/// name, and ground stock meat named again only in a bone-in part's sentence.
/// v104: matcher v118 (batch M105) — portion and density figures: a rustic
/// slice on its record's own bare-noun slice (SR 174913 29 g), fresh ginger
/// on its record's spoon (the 'ginger' density gone; 6 g an inch), gelatin
/// by the spoon at the corpus print (0.7190 g/mL), instant espresso / coffee
/// at the labels' 2.0 g a teaspoon, whole mint leaves on 173474's spoon.
/// v105: matcher v119 (batch M106) — shell and produce refuse: shrimp
/// "…, shells reserved" read as bought in the shell (`boughtInShell`, read
/// by `buysRefuse`), and AH-102 prep rows for kale, peas, iceberg,
/// asparagus, snap beans, tomatoes, mushrooms, radish, napa and mustard
/// greens (`produceYields`).
/// v106: matcher v120 (batch M107) — a counted piece beside a printed
/// volume: an onion, carrot, celery or jalapeño counted with no unit on a
/// `volumeSiblings` record whose line prints a volume weighs that volume on
/// the sibling's cup, as a counted garlic clove has since v84
/// (`_pieceVolumeOnSibling`, prep51's C3b re-opened).
/// v107: matcher v121 (batch M108) — measured step salt: an amount-less
/// salt seasoning line whose steps print its salt (R-H1 read with the form
/// `salt`, `measuredStepSalt`) and no medium takes is SR 173468 at those
/// grams, no longer the 0 g seasoning rule row (sodium only).
/// v108: matcher v122 (batch M109) — the spelling / record keys (turnip and
/// portobello mushroom cap each on one record, the bone-in turkey thigh a
/// skin move key, assertive greens as kale) and the rinsed cure: every line
/// of a cure a step applies to the food and a later sentence rinses off is
/// 0 g; a mixture scraped off the food is counted and flagged.
/// v109: matcher v123 (batch PB1) — Total Sugars from Foundation records:
/// `sugars` reads 269 then 269.3, and the cached details gain the 269.3 their
/// raw details publish (`tool/fdc_merge_numbers.dart`); sugars alone moves.
/// v110: matcher v124 (batch PB2a) — a negative published per-100 g amount
/// adds 0 to the label's totals (`recomputeTotals` → `add`); carbs alone
/// moves (the cached 606 / 605 merge is data, not code).
/// v115: matcher v134 (the Run 095/096 fix batch) — a rank and stored
/// weights move (a sized slice, a drained jar's volume, an alternative's
/// paren, a slash weight, country-style bread, a cut-size fragment), so
/// every stored row reads stale at the deploy.
/// v116: matcher v138 (the real-recipe known gaps) — stored weights move
/// (twelve step-printed salts the recipe eats, fava beans shelled, canned
/// butter beans drained), so every computed recipe reads stale at the deploy.
/// v117: matcher v139 (three leftovers of the known-gaps triage) — two
/// stored rows move (the panzanella's second step-printed salt, the
/// oil-packed tuna on the light-tuna record), so every computed recipe reads
/// stale at the deploy.
/// v132: matcher v156 (the name batch) — how a line's searched name is built:
/// 13 stored rows of the library move, 8 of them to another food (the first
/// food of a choice a table knows: cherry or grape tomatoes, Parmesan or
/// Pecorino Romano, …), 2 in confidence alone and 3 white-pepper lines to the
/// seasoning rule row, so every computed recipe reads stale at the deploy.
const int matcherVersion = 132;

/// [text] (lowercased) with each accented letter folded as [normalizeItem]
/// folds it (v41: the sub-recipe resolver's titles).
String foldAccents(String text) =>
    text.replaceAllMapped(_foldedChar, (m) => _folded[m[0]]!);

/// Letters FDC and the corpus both write plainly: 'jalapeño' searched as
/// 'jalape o' (the split treated ñ as punctuation) on 65 corpus lines.
const Map<String, String> _folded = {
  'á': 'a',
  'à': 'a',
  'â': 'a',
  'ä': 'a',
  'ã': 'a',
  'é': 'e',
  'è': 'e',
  'ê': 'e',
  'ë': 'e',
  'í': 'i',
  'ì': 'i',
  'î': 'i',
  'ï': 'i',
  'ó': 'o',
  'ò': 'o',
  'ô': 'o',
  'ö': 'o',
  'õ': 'o',
  'ú': 'u',
  'ù': 'u',
  'û': 'u',
  'ü': 'u',
  'ñ': 'n',
  'ç': 'c',
};

/// [text] with each "(…)" replaced by a space, as `\(.*?\)` replaces them
/// (a paren never spans a line break) — in one pass: the lazy run re-read
/// the rest of the text from every unclosed "(" (Run 055 S6: 5 ms for
/// 1,000 of them, 23 ms for 2,000, per call).
String _withoutParens(String text) {
  final out = StringBuffer();
  var from = 0;
  var open = text.indexOf('(');
  // The next line break at or after [open], looked up again only once
  // passed: each character is read once.
  var broken = -1;
  while (open >= 0) {
    normalizeSteps++;
    final close = text.indexOf(')', open);
    if (close < 0) {
      break;
    }
    if (broken < open) {
      broken = text.indexOf(_lineBreak, open);
      broken = broken < 0 ? text.length : broken;
    }
    if (broken < close) {
      // Every "(" before the break meets it before this ")".
      open = text.indexOf('(', broken);
      continue;
    }
    out
      ..write(text.substring(from, open))
      ..write(' ');
    from = close + 1;
    open = text.indexOf('(', from);
  }
  return (out..write(text.substring(from))).toString();
}

/// A plural mark glued to its word: "chile(s)", "tomato(es)".
final RegExp _pluralMark = RegExp(r'(?<=[a-z])\((e?s)\)');

/// A square- or curly-bracketed aside on one line.
final RegExp _otherBrackets = RegExp(r'\[[^\]\n]*\]|\{[^}\n]*\}');

/// The steps [normalizeItem]'s one-pass forms took since reset — each
/// "(" [_withoutParens] closes or skips, each number word
/// [_withoutAmounts] reads — what the tests pin their linearity by beside
/// a clock (Run 056 O20/S20: a 5 ms clock alone).
@visibleForTesting
int normalizeSteps = 0;

/// v156: "crushed red pepper" with no "flakes" after it is the dried flake,
/// not the vegetable ([normalizeItem] reads 'red pepper flakes'); "crushed red
/// pepper flakes" says so itself. Whatever stands before the words: "of crushed
/// red pepper", which the parser leaves of "Pinch of …", gets the name and key
/// of the measured line, and a brand keeps its word before the flakes. Not
/// when an "or" or "and" stands before them ("Aleppo pepper or crushed red
/// pepper"): there the added word changes what the whole name ranks by
/// (measured 2026-12-28 without this condition: of the 7 such lines of the two
/// NYT draws, 4 counted lines fall under the gate and none gains a counted
/// food).
final RegExp _crushedRedPepper = RegExp(
  r'\bcrushed\s+red\s+pepper\b(?!\s+flakes?\b)',
);

/// What `.` never matches: a line break.
final RegExp _lineBreak = RegExp('[\n\r  ]');

/// A character [_folded] folds, compiled once.
final RegExp _foldedChar = RegExp('[${_folded.keys.join()}]');

/// Prep words that name the PRODUCT when they precede these foods: a can of
/// crushed or diced tomatoes is a different food from a fresh one (FDC files
/// them apart), and stripping the word folded 51 canned lines into the
/// 9 fresh ones under one key. v151: fresh mozzarella too, a moister cheese
/// than the block the book shreds ([_rankAs]); fresh fettuccine, the
/// refrigerated noodle ([_queryRewrites]).
const Set<String> _formPhrases = {
  'crushed tomatoes',
  'diced tomatoes',
  'fresh mozzarella',
  'fresh whole-milk',
  'fresh fettuccine',
};

/// The FDC search query for an ingredient item: lowercased, accents folded,
/// parentheticals and stop-words removed, synonyms applied, whitespace
/// collapsed. Empty when nothing searchable remains.
String normalizeItem(String item) {
  var text = item.toLowerCase();
  text = text.replaceAllMapped(_foldedChar, (m) => _folded[m[0]]!);
  // name-clean: a "(s)" glued to a word is its plural, not an aside:
  // "Sweet potatoe(s)" searched 'sweet potatoe' (leaves won). Square and
  // curly brackets are asides as parentheses are ("[g 28]").
  text = text
      .replaceAllMapped(_pluralMark, (m) => m[1]!)
      .replaceAll(_otherBrackets, ' ');
  text = _withoutParens(text);
  // The grade of a curing salt is not an amount: "pink curing salt #1"
  // searched and keyed 'pink curing salt 1' (audit 3, A11).
  text = text.replaceAll(RegExp(r'(?<=curing salt)\s*#\s*\d+'), ' ');
  // Before the loop below drops "crushed" as a prep word.
  final flakes = _crushedRedPepper.firstMatch(text);
  if (flakes != null && !_joinedKey.hasMatch(text.substring(0, flakes.start))) {
    text = text.replaceRange(flakes.start, flakes.end, 'red pepper flakes');
  }
  final raw = text.split(RegExp('[^a-z0-9%-]+'));
  final words = <String>[];
  for (var i = 0; i < raw.length; i++) {
    final word = raw[i];
    final formWord =
        i + 1 < raw.length && _formPhrases.contains('$word ${raw[i + 1]}');
    if (word.isEmpty ||
        ((_stopWords.contains(word) || _prepWords.contains(word)) &&
            !formWord)) {
      continue;
    }
    // How a leaf is packed is not the food: "½ cup loosely packed fresh
    // cilantro leaves" kept 'loosely', half the query once the count noun
    // left it (audit 4: 10 herb lines fell into check).
    if (_packedAdverbs.contains(word) &&
        i + 1 < raw.length &&
        raw[i + 1] == 'packed') {
      continue;
    }
    // "very finely minced shallot" keyed 'very shallot' (checkpoint 5); a
    // very ripe banana is still a ripe one.
    if (word == 'very' &&
        i + 1 < raw.length &&
        _prepWords.contains(raw[i + 1])) {
      continue;
    }
    words.add(_synonyms[word] ?? word);
  }
  _dropLeadingLeaks(words);
  // Citrus first, so "zest plus 1 tablespoon juice from 1 lemon" still names
  // the fruit before the second amount is cut — the moved fruit does not
  // count as a food ahead of a leading amount ("plus 1 tablespoon juice from
  // 2 to 3 lemons" is lemon juice); and again after, per alternative, for
  // "juice from 1 lemon or 1 teaspoon champagne vinegar".
  final moved = _fruitFromTail(words);
  final lead = identical(moved, words) ? 0 : 1;
  final kept = _withoutAmounts(moved, lead: lead);
  final out = <String>[];
  var start = 0;
  for (var k = 0; k <= kept.length; k++) {
    if (k == kept.length || kept[k] == 'or') {
      out.addAll(_fruitFromTail(kept.sublist(start, k)));
      if (k < kept.length) {
        out.add('or');
      }
      start = k + 1;
    }
  }
  // A line the corpus split mid-phrase keeps its dangling connector: "1
  // teaspoon grated fresh lime zest and" (Sweet and Saucy Glazed Salmon)
  // keyed 'lime zest and' and missed the lime-zest rewrite (checkpoint 7).
  // A dangling "or" is the same artifact (v13; no corpus line ends in one).
  if (out.lastOrNull == 'and' || out.lastOrNull == 'or') {
    out.removeLast();
  }
  return out.join(' ');
}

/// What a dropped word leaves at the front of an item (checkpoint 5: 38
/// lines under 21 keys, split from their siblings): the connector of a
/// dropped alternative ("minced or grated fresh ginger" keyed 'or ginger';
/// "fresh or frozen cranberries" 'or frozen cranberry', its form word an
/// alternative too), a measure with no number ("1 small pinch saffron";
/// "Dash of hot sauce" parses 'dash' as its unit and leaves 'of'). ('dash',
/// 'pinches' and a doubled "or" were here too: none changed a key of the
/// library, refix round 1.)
void _dropLeadingLeaks(List<String> words) {
  // Counted first and removed once: a removeAt(0) per word is quadratic in
  // a run of them (Run 055 S6).
  var k = 0;
  while (words.length - k > 1) {
    final first = words[k];
    if (first == 'or' || first == 'and') {
      k++;
      if (words.length - k > 1 && _formWords.contains(words[k])) {
        k++;
      }
    } else if (_leadingMeasures.contains(first)) {
      k++;
    } else {
      break;
    }
  }
  words.removeRange(0, k);
}

/// A measure the parse left at the front of the item, with its "of".
const Set<String> _leadingMeasures = {'pinch', 'of'};

/// Adverbs of "packed" ([normalizeItem] drops them with it).
const Set<String> _packedAdverbs = {'loosely', 'lightly', 'tightly'};

/// Measure words a leaked second amount carries ("plus 2 tablespoons").
const Set<String> _amountUnits = {
  'teaspoon',
  'teaspoons',
  'tsp',
  'tablespoon',
  'tablespoons',
  'tbsp',
  'cup',
  'cups',
  'pint',
  'pints',
  'quart',
  'quarts',
  'gallon',
  'gallons',
  'ounce',
  'ounces',
  'oz',
  'pound',
  'pounds',
  'lb',
  'lbs',
  'gram',
  'grams',
  'liter',
  'liters',
  'ml',
  'pinch',
  'pinches',
  'dash',
  'dashes',
  // "cherries from 4 (24-ounce) jars", "from 2 (15-ounce) cans" (audit 3,
  // A11).
  'jar',
  'jars',
  'can',
  'cans',
};

/// Words left dangling by a cut: "thyme or", "cornstarch dissolved in",
/// "cherries from".
const Set<String> _cutConnectors = {'or', 'and', 'in', 'with', 'from'};

/// How the food was mixed, left before a cut: "cornstarch dissolved in 2
/// tablespoons water" searched 'cornstarch dissolved' although 'cornstarch'
/// is cached (audit 3, N8).
const Set<String> _cutParticiples = {
  'dissolved',
  'mixed',
  'whisked',
  'stirred',
  'combined',
};

/// A SECOND amount the corpus parse left in the item — "½ cup plus 2
/// tablespoons olive oil" keeps "plus 2 tablespoons olive oil", "thyme or ¼
/// teaspoon dried", "zest plus ½ cup juice" (the split turns "1/4" into
/// "1 4"). A number run followed by a measure word is dropped when it leads
/// the item (the first [lead] words — a fruit [_fruitFromTail] moved to the
/// front — do not count) or directly follows an "or" (B's own amount in
/// "masa harina or 3 tablespoons cornstarch": the amount goes, B stays), and
/// cuts the item when it follows a food (the rest names another amount of
/// the same or another food; a trailing "or"/"and"/"in"/"with" goes with
/// it).
/// Before this, 252 library lines searched and were keyed with the second
/// amount in them (153 queries, 70 once it is gone), and "2 teaspoon kosher
/// salt" matched pickles. A number followed by anything else stays: "85
/// percent lean", "2 percent milk", "egg 1 yolk".
List<String> _withoutAmounts(List<String> words, {int lead = 0}) {
  final digits = RegExp(r'^\d+$');
  final out = <String>[];
  var dropped = false;
  var i = 0;
  while (i < words.length) {
    var j = i;
    while (j < words.length && digits.hasMatch(words[j])) {
      normalizeSteps++;
      j++;
    }
    // One word may stand between the number and its measure: "plus 2
    // additional tablespoons" (audit 3, A11).
    final unit = j < words.length && words[j] == 'additional' ? j + 1 : j;
    if (j > i && unit < words.length && _amountUnits.contains(words[unit])) {
      dropped = true;
      i = unit + 1;
      if (out.length <= lead || out.last == 'or') {
        continue;
      }
      break;
    }
    // A number run with no measure after it stays whole: every later word
    // of the run ends at the same word, so none is a measure's either —
    // never re-walked from each of its words (Run 055 S6: quadratic, 140 ms
    // a pass over a legal 1,000-character line).
    final end = j > i ? j : i + 1;
    out.addAll(words.sublist(i, end));
    i = end;
  }
  while (dropped &&
      out.isNotEmpty &&
      (_cutConnectors.contains(out.last) ||
          _cutParticiples.contains(out.last))) {
    out.removeLast();
  }
  return out;
}

/// Citrus the corpus writes as "juice from 1 lemon" / "zest from 2 limes":
/// FDC names the fruit first ("Lemon juice, raw"), and the count is not part
/// of the food. 120 corpus lines; before this they searched 'juice from 1
/// lemon' (bottled concentrate won) under a key no other lemon-juice line
/// shared.
const Set<String> _citrus = {
  'lemon',
  'lime',
  'orange',
  'grapefruit',
  'tangerine',
  'clementine',
};

/// "<what> from (about) N (to M) <citrus>" → "<citrus> <what>", the fruit
/// named once. Anything else is returned unchanged.
List<String> _fruitFromTail(List<String> words) {
  final from = words.lastIndexOf('from');
  if (from < 1 || from == words.length - 1) {
    return words;
  }
  final tail = words.sublist(from + 1);
  final fruit = _keyWord(tail.last);
  if (!_citrus.contains(fruit)) {
    return words;
  }
  final countWords = tail.sublist(0, tail.length - 1);
  if (!countWords.every(
    (w) =>
        RegExp(r'^\d+$').hasMatch(w) || w == 'about' || w == 'to' || w == 'or',
  )) {
    return words;
  }
  final what = [
    for (final w in words.sublist(0, from))
      if (_keyWord(w) != fruit) w,
  ];
  return [fruit, ...what];
}

/// The key a human decision is stored and reused under (`ingredient_matches
/// .item_key`, `ingredient_decisions.item_key`): [normalizeItem] with every
/// word singular, so "1 onion" and "2 onions" — 66 such pairs, 2,036 corpus
/// lines — are one ingredient. Only the KEY: the FDC query keeps the line's
/// own words, so nothing cached is invalidated and ranking is unchanged.
/// Empty when nothing searchable remains. (Changed 2026-11-17, matcher v116:
/// the stored decision key is `decisionKeyFor`'s, which adds the kind word
/// `unbleached` to this key; this function is unchanged.)
String itemKeyFor(String item) => [
  for (final word in normalizeItem(item).split(' '))
    if (word.isNotEmpty) _keyWord(word),
].join(' ');

/// [word] in its decision-key form (singular), for tables keyed by word.
String keyWordOf(String word) => _keyWord(word);

/// Singular form for a decision key. Deliberately plain: a key only has to
/// be the SAME for both spellings, not a dictionary word ('cooky' is fine).
/// Guards keep singular words that end in s ('asparagus', 'molasses').
String _keyWord(String word) {
  if (word.length <= 3 ||
      word.endsWith('ss') ||
      word.endsWith('us') ||
      word.endsWith('is')) {
    return word;
  }
  if (word.endsWith('ies')) {
    return '${word.substring(0, word.length - 3)}y';
  }
  if (word.endsWith('ves')) {
    // leaves → leaf, halves → half, loaves → loaf; but 'olives', 'chives',
    // 'cloves' keep their v: strip the s only.
    const fToVes = {'leaves', 'halves', 'loaves', 'calves', 'knives'};
    return fToVes.contains(word)
        ? '${word.substring(0, word.length - 3)}f'
        : word.substring(0, word.length - 1);
  }
  if (word.endsWith('oes')) {
    return word.substring(0, word.length - 2);
  }
  if (word.endsWith('es')) {
    final stem = word.substring(0, word.length - 2);
    if (stem.endsWith('ss')) {
      return word; // molasses
    }
    final sibilant =
        stem.endsWith('s') ||
        stem.endsWith('x') ||
        stem.endsWith('z') ||
        stem.endsWith('ch') ||
        stem.endsWith('sh');
    return sibilant ? stem : word.substring(0, word.length - 1);
  }
  if (word.endsWith('s')) {
    return word.substring(0, word.length - 1);
  }
  return word;
}

/// Whether the normalized item is water/ice (skip FDC, contribute zeros).
bool isWaterLike(String normalizedItem) =>
    _waterLikeItems.contains(normalizedItem);

/// v37 (the class ruling, 2026-10-04 — the owner's "go with your
/// recommendations" on the planners' §3): whether [normalizedItem] is one
/// of the zero-nutrient flavourings the engine counts 0 g on no food. An
/// EXPLICIT item list, exact normalized items — the narrowest honest rule:
/// it reaches the 14 library lines the planners listed (liquid smoke ×5 —
/// one more, Indoor Pulled Chicken's, is held as a poured-away medium and
/// stays held — red and green food coloring, Ball Pickle Crisp, Angostura
/// bitters, vanilla bean ×5) and nothing else (census, snapshot 15); since
/// v64 and v73 18 library lines over the set's 9 members the corpus prints
/// (+ the gel food dye, the makrut lime leaves ×2, the Lapsang tea; the
/// v101 numbers 'vanilla beans' and 'makrut lime leaf' reach none). FDC
/// has no record of any of them; each sat on a wrong one ("Pectin,
/// liquid", "Soup, bean", "Cheese ball").
bool isZeroNutrientFlavouring(String normalizedItem) =>
    _zeroNutrientFlavourings.contains(normalizedItem);

const Set<String> _zeroNutrientFlavourings = {
  'liquid smoke',
  'red food coloring',
  'green food coloring',
  'ball pickle crisp',
  'angostura bitters',
  'vanilla bean',
  // v63 (M65 F8): the rainbow cake's amount-less "Gel food dye (red,
  // orange, …)" sat on "Fast foods, coleslaw" (0.033) — the food-coloring
  // precedent.
  'gel food dye',
  // v71 (M73, pD C3): FDC holds no lime leaf (the cached answer: 25
  // leaf records of 14 plants, none a lime leaf) — guay-tiew|3 and
  // panang-beef-curry|7 sat on "Drumstick leaves, raw" at 0. Panang eats
  // its few sliced leaves: counted 0, a stated gap.
  // The normalized item, as both corpus lines print it (plural; the key
  // singularizes, this set does not).
  'makrut lime leaves',
  // v71 (M73, pD C3): 0615's smoking tea, sprinkled under the rack and
  // never eaten (step 2) — the liquid-smoke precedent.
  'ground lapsang souchong tea leaves',
  // v101 (Run 073 S3, U8): each number of the two keys above — this set
  // does not singularize, so a person's "2 vanilla beans" / "1 makrut lime
  // leaf" fell through to the FDC ranking.
  'vanilla beans',
  'makrut lime leaf',
  // v113 (M100 L368): FDC holds no curry leaf (the cached 'curry leaves'
  // answer: other plants' leaves and curry DISHES) — palak-dal|9 showed
  // FNDDS 2706388 "Beef curry" below the gate, no grams. An eaten aromatic
  // leaf, the makrut precedent: counted 0, a stated gap. Both numbers.
  'curry leaves',
  'curry leaf',
};

/// v37 (Z14): whether [raw] is the tail of the line above that the corpus
/// split off — a line wholly in parentheses with nothing searchable ("(about
/// ¾ cup)", Hearty Minestrone: the celery's), or one with no amount that
/// opens on a cutting direction ([_continuingWords]: "lengthwise, seeded,
/// and sliced thin on bias", Bun Cha: the cucumber's) or, since v134 (Run
/// 095 U31), on a cut size ("⅜-inch dice and patted dry with paper towels",
/// Italian Pasta Salad: the mozzarella's). The corpus's only three (the
/// census in nutrition_v37_test.dart; two at v37, 2026-10-04). Any
/// lowercase amount-less opening was too wide: "littleneck clams, scrubbed"
/// is a food.
bool isContinuationFragment(
  String raw, {
  required bool hasAmounts,
  required String normalizedItem,
}) {
  final text = raw.trim();
  return (text.startsWith('(') &&
          text.endsWith(')') &&
          normalizedItem.isEmpty) ||
      (!hasAmounts &&
          (_continuingWords.contains(text.split(',').first) ||
              // U31: or a cut size — "⅜-inch dice and patted dry with paper
              // towels", Italian Pasta Salad: the mozzarella's.
              RegExp(r'^[\d½⅓⅔¼¾⅛⅜⅝⅞/]+-inch\b').hasMatch(text)));
}

/// The words a split line's tail opens on ([isContinuationFragment]): a
/// cutting direction no food is named by.
const Set<String> _continuingWords = {'lengthwise', 'crosswise'};

/// Equipment the corpus lists among the ingredients ("Wooden skewers", "2 cups
/// wood chips", "1 36-inch square cheesecloth", "disposable aluminum roasting
/// pan"): 55 library lines that FDC answered with crackers, cereal and
/// baking powder ("cheesecloth" counted 30 g of oat squares). Matched like
/// water — a confirmed zero, never searched. "pan" alone is deliberately
/// absent: "pan sauce", "giblet pan gravy" and "pan-seared steaks" are food.
const Set<String> _nonFoodWords = {
  'disposable',
  'aluminum',
  'cheesecloth',
  'skewer',
  'skewers',
  'twine',
  'parchment',
  'toothpick',
  'toothpicks',
  'charcoal',
};

/// Whether the normalized item names equipment, not food (skip FDC,
/// contribute zeros).
bool isNonFood(String normalizedItem) =>
    normalizedItem.split(' ').any(_nonFoodWords.contains) ||
    normalizedItem.contains('wood chips') ||
    normalizedItem.contains('wood chunks') ||
    // "1 large oven bag" searched french fries (audit 4: one detail fetch).
    normalizedItem.contains('oven bag') ||
    // "lollipop or popsicle sticks" counted 120 g of "Popsicle" at the gate
    // (checkpoint 5).
    normalizedItem.contains('popsicle stick') ||
    // "8 ounces banana leaf, cut into long strips" wraps the cochinita pibil
    // and is not eaten: it counted 193 kcal of banana (v21 plan §3).
    normalizedItem.contains('banana leaf') ||
    normalizedItem.contains('banana leaves') ||
    // v63 (M65 F4): "20 large dried corn husks" wrap the tamales — soaked,
    // filled, steamed and unwrapped, never eaten; it sat below the gate on
    // "Corn, dried (Navajo)" (167631, 0.3167). The banana-leaf class.
    normalizedItem.contains('corn husk');

/// Whether the matcher asks FDC for a line of this normalized item: one with
/// an item that is neither water-like nor equipment. The one test the
/// candidates, the line search and the matches GET's search keys share (v139
/// H: the GET reported an old cached search — and a dead "Search live" — for
/// lines the matcher never searches).
bool asksFdc(String normalizedItem) =>
    normalizedItem.isNotEmpty &&
    !isWaterLike(normalizedItem) &&
    !isNonFood(normalizedItem);

/// The words that say which salt or pepper a line means ([isSeasoningToTaste]).
/// A closed set: any other word may name another food ("cayenne pepper", "red
/// pepper", "garlic salt").
const Set<String> _seasoningQualities = {
  'table',
  'kosher',
  'sea',
  'flaky',
  'flake',
  'ground',
  'black',
  'white',
  'cracked',
};

/// What joins the parts of a seasoning line.
final RegExp _seasoningJoint = RegExp(' (?:and|or) ');

/// Whether an amount-less line of [normalizedItem] is seasoning to taste.
/// v156: it is when every part between "and" and "or" is only quality words
/// ([_seasoningQualities]) followed by salt or pepper.
///
/// Such a line contributes nothing measurable, and FDC's search for it returns
/// bell peppers and salted nuts: it is confirmed as a deliberate no-match
/// instead of sitting in the review queue forever. A line WITH an amount ("1
/// teaspoon table salt") is matched normally. v121 (M108, 2026-11-19): a salt
/// line whose steps MEASURE salt the dish keeps is a food row on SR 173468 at
/// those grams (engine.dart `measuredStepSalt`); the rule row stays for pepper
/// and for every other salt line.
///
/// v44 (S6 a) also under the corpus typo "back pepper" ("Ground back
/// pepper", mediterranean-chopped-salad's section) and with a purpose tail
/// ("Table salt for poaching eggs", "… for cooking pasta"): the seasoning
/// row, never a search for the purpose's words. v121 (M108, prep52 P9 E1):
/// also under the corpus typo "table alt" ("Table alt and pepper",
/// brazilian-shrimp-and-fish-stew-moqueca|8).
bool isSeasoningToTaste(String normalizedItem) =>
    _seasoningItem(normalizedItem).split(_seasoningJoint).every((part) {
      final words = part.split(' ');
      return const {'salt', 'pepper'}.contains(words.removeLast()) &&
          words.every(_seasoningQualities.contains);
    });

String _seasoningItem(String normalizedItem) => normalizedItem
    .replaceFirst(RegExp(r'\bback pepper$'), 'black pepper')
    .replaceFirst(RegExp(r'\btable alt\b'), 'table salt')
    .replaceFirst(RegExp(r' for .+$'), '');

/// v121 (M108, prep52 P9 E1): the salt a seasoning-to-taste item names —
/// its first part ('kosher salt' for "kosher salt and pepper"); null for a
/// line that names its pepper first, or any other item.
String? seasoningSaltOf(String normalizedItem) {
  final salt = _seasoningItem(normalizedItem).split(_seasoningJoint).first;
  return isSeasoningToTaste(normalizedItem) && salt.endsWith('salt')
      ? salt
      : null;
}

/// Phrases FDC's search cannot find under the recipe's words, rewritten to
/// the words FDC files them under. Keyed by the NORMALIZED item — exactly
/// as [normalizeItem] leaves it, prep words already gone — the value is the
/// query. Bare 'rye' is deliberately absent: in recipes it is a grain or a
/// bread (every corpus use); the spirit is 'rye whiskey'. Every target was
/// chosen from a recorded FDC answer (test/fixtures/fdc/searches.json).
///
/// Pepper: FDC's search for "black pepper", "pepper" or "red pepper flakes"
/// returns only the vegetables ("Peppers, sweet, green…"); the spice records
/// answer to "spices pepper …". Spirits: FDC has no brand liqueurs at all —
/// "grand marnier" found a candy bar — but clean generic entries for
/// liqueur, brandy, rum and whiskey.
const Map<String, String> _queryRewrites = {
  // pepper, the spice
  'pepper': 'spices pepper black',
  'black pepper': 'spices pepper black',
  'ground pepper': 'spices pepper black',
  'ground black pepper': 'spices pepper black',
  'cracked black pepper': 'spices pepper black',
  'black peppercorns': 'spices pepper black',
  'peppercorns': 'spices pepper black',
  'whole peppercorns': 'spices pepper black',
  'whole black peppercorns': 'spices pepper black',
  'cracked peppercorns': 'spices pepper black',
  'cracked black peppercorns': 'spices pepper black',
  'white pepper': 'spices pepper white',
  'ground white pepper': 'spices pepper white',
  'red pepper flakes': 'spices pepper red cayenne',
  'cayenne': 'spices pepper red cayenne',
  'cayenne pepper': 'spices pepper red cayenne',
  'ground cayenne pepper': 'spices pepper red cayenne',
  // orange liqueurs and liqueurs in general
  'grand marnier': 'liqueur',
  'cointreau': 'liqueur',
  'triple sec': 'liqueur',
  'orange liqueur': 'liqueur',
  'amaretto': 'liqueur',
  'kahlua': 'liqueur',
  'coffee liqueur': 'liqueur',
  // brandies
  'calvados': 'brandy',
  'cognac': 'brandy',
  'armagnac': 'brandy',
  'apple brandy': 'brandy',
  // rums
  'spiced rum': 'rum',
  'dark rum': 'rum',
  'light rum': 'rum',
  'white rum': 'rum',
  'gold rum': 'rum',
  // whiskeys
  'bourbon': 'whiskey',
  'bourbon whiskey': 'whiskey',
  'rye whiskey': 'whiskey',
  'scotch': 'whiskey',
  'scotch whisky': 'whiskey',
  'whisky': 'whiskey',
  // Design review D4 (2026-09-08), every target's answer recorded from live
  // FDC in the diagnostic cache: ground spices file under their seed; canned
  // tomatoes aside, FDC's spice records lead with "Spices, …".
  'ground cumin': 'cumin seeds',
  'ground coriander': 'coriander seeds',
  'ground fennel': 'fennel seeds',
  'cinnamon': 'ground cinnamon',
  'cinnamon stick': 'ground cinnamon',
  'cinnamon sticks': 'ground cinnamon',
  'whole cloves': 'ground cloves',
  'frozen phyllo': 'phyllo',
  'bay leaves': 'bay leaf',
  'parsley leaves': 'parsley',
  'vegetable oil for frying': 'vegetable oil',
  // v151 (lane a4): 'canola oil for frying' answered only FDC's industrial
  // partially hydrogenated frying oils (172360: 27 g trans a 100 g) — the
  // cooking oil is SR 172336 "Oil, canola". Reach: 1137|14.
  'canola oil for frying': 'canola oil',
  // 'bacon' alone returns bits, meatless and turkey bacon before pork.
  'bacon': 'pork cured bacon unprepared',
  // Every bare 'shrimp' answer is a dish (cocktail, scampi, fried).
  'shrimp': 'shrimp raw',
  'jumbo shrimp': 'shrimp raw',
  'shell-on shrimp': 'shrimp raw',
  // The size words the list above missed (checkpoint 7): each answer was
  // dishes, and "Shrimp, NFS" held 4 lines under the gate.
  'colossal shrimp': 'shrimp raw',
  'shell-on jumbo shrimp': 'shrimp raw',
  // FDC files sherry under dessert wine and lager under beer.
  'sherry': 'wine dessert dry',
  'dry sherry': 'wine dessert dry',
  // FDC has no vermouth record; its answer for 'dry vermouth' is junk. The
  // fortified dry wine it is closest to is the sherry target (recorded).
  'vermouth': 'wine dessert dry',
  'dry vermouth': 'wine dessert dry',
  'lager': 'beer',
  'mild lager': 'beer',
  'dijon mustard': 'mustard prepared',
  // Pasta shapes FDC does not know by name.
  'penne': 'pasta dry enriched',
  'campanelle': 'pasta dry enriched',
  'spaghettini': 'pasta dry enriched',
  'linguine': 'pasta dry enriched',
  'rigatoni': 'pasta dry enriched',
  'orecchiette': 'pasta dry enriched',
  'farfalle': 'pasta dry enriched',
  'ziti': 'pasta dry enriched',
  'fusilli': 'pasta dry enriched',
  'gemelli': 'pasta dry enriched',
  'cavatappi': 'pasta dry enriched',
  'bucatini': 'pasta dry enriched',
  'tagliatelle': 'pasta dry enriched',
  'fettuccine': 'pasta dry enriched',
  // v151 (lane a3): the refrigerated noodle ([_formPhrases]), as 'lo mein
  // noodles' below. Reach: 0363|4; "fresh or dried" keys 'fettuccine'.
  'fresh fettuccine': 'pasta fresh-refrigerated plain as purchased',
  'pappardelle': 'pasta dry enriched',
  'orzo': 'pasta dry enriched',
  'ditalini': 'pasta dry enriched',
  // Bare 'spaghetti' ranked Foundation "Pasta, dry, whole grain, spaghetti"
  // (2759000) first, a record with no energy and no macros; the cached
  // answer for the target ranks "Pasta, dry, enriched" (169736) at 1.00.
  'spaghetti': 'pasta dry enriched',
  // Sweep accuracy batch (2026-09-26). A bare animal is the whole bird:
  // 'turkey' ranked "Bologna, turkey" first (11 whole turkeys, +48,058 kcal)
  // and 'chicken' "Chicken spread"; FDC's answers hold no whole-bird record.
  // The cuts FDC files under the animal's name. Each target is pending ONE
  // live search (not in the recorded fixtures — pinned as such).
  'turkey': 'turkey whole meat and skin raw',
  'chicken': 'chicken broilers or fryers meat and skin raw',
  // The whole-bird class is this key, not bare 'chicken' (1 line): 26 lines
  // held 46,266 g on "School Lunch, chicken nuggets" (audit 3).
  'whole chicken': 'chicken broilers or fryers meat and skin raw',
  'whole chickens': 'chicken broilers or fryers meat and skin raw',
  'standing rib roast': 'beef rib whole raw',
  // The corpus writes steak tips, never bare 'sirloin tips' in a line FDC
  // answered: 8 lines counted "tri-tip … cooked, broiled" (audit 3).
  'sirloin tips': 'beef sirloin tip',
  'sirloin steak tips': 'beef sirloin tip',
  'sirloin steak tip': 'beef sirloin tip',
  'sirloin tip steaks': 'beef sirloin tip',
  'sirloin tip steak': 'beef sirloin tip',
  // Dishes and products that beat the ingredient (audit 1 rank 9): the
  // answer's own words cover "Egg sandwich on white bread", "Sweet potato
  // tots", "Blackeyed peas, from frozen", "Beverages, Clam and tomato juice",
  // "Tomato chili sauce", "Babyfood, juice, orange". Targets name FDC's raw
  // or plain record; 'short' is "short, curly pasta" cut at the comma.
  'white sandwich bread': 'bread white commercially prepared',
  'hearty white sandwich bread': 'bread white commercially prepared',
  'slice white sandwich bread': 'bread white commercially prepared',
  // "Veggie burger, on bun" counted for burger buns; FDC files the plain bun
  // as "Rolls, hamburger or hotdog, plain" (172796, in the recorded
  // 'hamburger rolls' answer).
  'burger buns': 'rolls hamburger or hotdog plain',
  'burger bun': 'rolls hamburger or hotdog plain',
  'hamburger buns': 'rolls hamburger or hotdog plain',
  'hamburger bun': 'rolls hamburger or hotdog plain',
  'sweet potatoes': 'sweet potato raw unprepared',
  'frozen peas': 'peas green frozen unprepared',
  'frozen baby peas': 'peas green frozen unprepared',
  'frozen petite peas': 'peas green frozen unprepared',
  'frozen green peas': 'peas green frozen unprepared',
  'clam juice': 'mollusks clam canned liquid',
  'bottle clam juice': 'mollusks clam canned liquid',
  'bottled clam juice': 'mollusks clam canned liquid',
  'tomato sauce': 'tomato products canned sauce',
  'canned tomato sauce': 'tomato products canned sauce',
  'simple tomato sauce': 'tomato products canned sauce',
  // "Rice and vermicelli mix, beef flavor" (4 lines); the recorded 'rice
  // noodles' answer ranks "Rice noodles, dry" (169742) first.
  'rice vermicelli': 'rice noodles',
  'orange juice': 'orange juice raw',
  'short': 'pasta dry enriched',
  'dark': 'chocolate dark',
  'romaine heart': 'lettuce romaine raw',
  'romaine hearts': 'lettuce romaine raw',
  'romaine lettuce heart': 'lettuce romaine raw',
  // A kind word the head noun hides (audit 2): the butt is not the loin,
  // cottage cheese is not ricotta, masa harina is the dry flour, lo mein
  // noodles are fresh egg pasta, not fried chow mein.
  'boneless pork butt roast': 'pork boston butt lean and fat',
  'boneless pork butt': 'pork boston butt lean and fat',
  'bone-in pork butt': 'pork boston butt lean and fat',
  '4-pound boneless pork butt roast': 'pork boston butt lean and fat',
  '5-pound boneless pork butt roast': 'pork boston butt lean and fat',
  'cottage cheese': 'cheese cottage creamed curd',
  'whole-milk cottage cheese': 'cheese cottage creamed curd',
  'whole-milk or 1 percent cottage cheese': 'cheese cottage creamed curd',
  // v148 (lane R2): milk lines that sat on FNDDS 2705387 "Milk, low fat
  // (1%)", a milk neither names — the first milk named, whole 2705385
  // (the cached 'whole milk' answer), and the 2 % 2705386 the library's
  // "¾ cup 2 percent milk" reads (the cached '2 percent milk' answer).
  // Reach: 3 library lines (0945|1, 0993|5, 1109|2).
  'whole or 2 percent low-fat milk': 'whole milk',
  '2 percent low-fat milk': '2 percent milk',
  'masa harina': 'corn flour masa harina',
  'lo mein noodles': 'pasta fresh-refrigerated plain as purchased',
  // Herbs FDC files under another word: 'dill' ranked "Pickles, cucumber,
  // dill" and 'mint' "Mint julep"; kosher salt is table salt to FDC.
  'dill': 'dill weed',
  'dill leaves': 'dill weed',
  'mint': 'spearmint',
  'mint leaves': 'spearmint',
  'kosher salt': 'salt table',
  // Wrong foods the grams fill-in would start counting (their volume lines
  // were held in no_grams only for want of grams): both coconut answers are
  // coconut water and cream, never the meat; 'baby back ribs' named no animal
  // and took beef back ribs; the orange liqueur took the coffee one.
  // The not-sweetened record: under 'nuts coconut meat dried' the CREAMED
  // one ranked first (audit 4); under this target the recorded answer ranks
  // "…dried (desiccated), not sweetened" first (pending one live search).
  'unsweetened coconut': 'nuts coconut meat dried not sweetened',
  'sweetened coconut': 'nuts coconut meat dried sweetened',
  // v154 (lane foods F1): unsweetened coconut flakes are dried coconut meat
  // not sweetened (SR 170170); FDC's answer to 'dried unsweetened coconut
  // flakes' ranks egg-white flakes above it, and its answer to 'unsweetened
  // coconut flakes' holds no not-sweetened record (wheat flakes, coconut
  // water). Reach on the four replay sets: 0 ATK rows; 6 Saffitz lines, in
  // doubt before.
  'unsweetened coconut flakes': 'nuts coconut meat dried not sweetened',
  'dried unsweetened coconut flakes': 'nuts coconut meat dried not sweetened',
  'baby back ribs': 'pork backribs raw',
  'orange-flavored liqueur': 'liqueur',
  // Compound heads (audit 3, N3): the head noun is the second word of
  // another food — "Almond butter", "Peanut butter", "Pie, coconut cream",
  // "Blackeye pea, dry", "Gelatin dessert", "Green beans … with butter".
  'butter': 'butter salted',
  // The normalizer spells 'salted' "with salt": the target re-searched from
  // the sheet must land on the same cache key.
  'butter with salt': 'butter salted',
  // v151 (lane a5): and "salted butter" keys 'with salt butter' — it read
  // its own answer's top, SR 173411 "Butter, whipped, with salt".
  'with salt butter': 'butter salted',
  'cream of coconut': 'coconut cream canned sweetened',
  'gelatin': 'gelatins dry powder unsweetened',
  'unflavored gelatin': 'gelatins dry powder unsweetened',
  'unflavored powdered gelatin': 'gelatins dry powder unsweetened',
  'powdered gelatin': 'gelatins dry powder unsweetened',
  'peas': 'peas green raw',
  'butter beans': 'lima beans',
  // Kind words (audit 3, N10): celery root is celeriac, not celery; a
  // coloured mustard seed is the seed ('mustard seeds' is recorded), not
  // prepared yellow mustard.
  'celery root': 'celeriac raw',
  // "Archway Home Style Cookies, Dutch Cocoa" counted 0.55 for Dutch cocoa:
  // a mixed-case brand gets past [_brandToken] (pinned); the recorded
  // 'dutch-processed cocoa powder' answer ranks the alkali cocoa first.
  'dutch-processed cocoa': 'dutch-processed cocoa powder',
  'yellow mustard seeds': 'mustard seeds',
  'brown mustard seeds': 'mustard seeds',
  // With the count noun gone, "lemon-lime soda" covered both alternatives
  // (0.54) and the amount-less line resolved on it at 0 g, out of review.
  'lemon or lime wedges': 'lemon wedges',
  // Audit 4 (checkpoint 4, snap6). Mixed chicken pieces are the whole bird:
  // "Chicken skin" crossed the gate at exactly 0.50 for skin-on pieces (4
  // lines, 6,577 g at 450 kcal/100 g) and fried skin-and-breading held the
  // rest; the target's answer is recorded (171447 first).
  'bone-in skin-on chicken pieces':
      'chicken broilers or fryers meat and skin raw',
  'bone-in chicken pieces': 'chicken broilers or fryers meat and skin raw',
  // "Yeast" (2710005) scores 0.37 under the alternative, 0.57 under the
  // recorded 'instant yeast' answer: 48 lines in check, 21 recipes blocked.
  'instant or rapid-rise yeast': 'instant yeast',
  // The raw bird, not FNDDS "Cornish game hen, cooked, skin eaten" (3 lines,
  // 8,165 g); its record 171507 leads the recorded 'cornish game hens'
  // answer under the target (pending one live search).
  'cornish game hens': 'chicken cornish game hens meat and skin raw',
  'whole cornish game hens': 'chicken cornish game hens meat and skin raw',
  // Cherry tomatoes are tomatoes: under their own words every record fell
  // below the gate once roma was docked (9 lines, 5,408 g). Under 'tomatoes'
  // roma won and has no volume portion (2 lines in no_grams); the recorded
  // 'ripe tomatoes' answer ranks 170457 first, whose portions include a cup
  // of cherry tomatoes (checkpoint 5).
  'cherry tomatoes': 'ripe tomatoes',
  // Curing salt is salt to FDC ("Pork, cured, salt pork" at 0.34).
  'pink curing salt': 'salt table',
  // Checkpoint 5. The desiccated coconut the joined comma segments name:
  // "Coconut water, unsweetened" counted 720 g for the macaroons (0831).
  // (Bare 'desiccated coconut' is no line's key: not here.)
  'unsweetened desiccated coconut': 'nuts coconut meat dried not sweetened',
  // Names FDC has no record under — each answer is recorded as [] — moved to
  // a recorded stand-in. Pancetta is an APPROXIMATION the user flagged:
  // cured unsmoked pork belly, counted as bacon (18 lines).
  'pancetta': 'pork cured bacon unprepared',
  'panko': 'bread crumbs',
  'stout': 'beer',
  'mezze rigatoni': 'pasta dry enriched',
  'tubetti': 'pasta dry enriched',
  'madeira': 'wine dessert dry',
  'sukang maasim': 'vinegar',
  // Checkpoint 6. FDC answers the country-style rib lines' own words with
  // COOKED records only ("…, boneless, cooked, broiled", 4 each): 7 raw
  // lines counted broiled meat at bought weight (0612 about 619 kcal a
  // serving over). The recorded answer for the 0352 phrase ranks the raw
  // record 167895 first — whose detail's refuse yield (0.65) the bone-in
  // line reads. (A cook-state dock beside a raw record of the same cut was
  // measured first: no answer of these lines holds one, 0 rows moved.)
  'boneless country-style pork ribs':
      'pork spareribs or country-style ribs or beef short ribs',
  'bone-in country-style pork ribs':
      'pork spareribs or country-style ribs or beef short ribs',
  // Variety words FDC files under another name (checkpoint 6: each answer
  // was all dishes tying at 0.465 — "Cheese, Monterey" for gorgonzola, "Rice
  // crackers" for arborio, veal for 90% lean ground sirloin). Every target's
  // answer is recorded and ranks the named record first.
  'gorgonzola cheese': 'blue cheese',
  'arborio rice': 'short-grain white rice',
  'valencia or arborio rice': 'short-grain white rice',
  '90 percent lean ground sirloin': '90 percent lean ground beef',
  'andouille sausage': 'smoked sausage',
  'kielbasa sausage': 'kielbasa',
  // APPROXIMATIONS the user accepted (like pancetta above): no whole
  // allspice — counted as "Spices, allspice, ground" (the answer's top was
  // "Berries, NFS"). (Asiago, counted as Parmesan, is a rank-as read of the
  // 'parmesan cheese' answer since v87 — [_rankAs].)
  'allspice berries': 'ground allspice',
  'whole allspice berries': 'ground allspice',
  // An APPROXIMATION the user accepted (like pancetta above): FDC has no
  // lime peel — its answer for 'lime zest' held none ("Lime, raw" won at
  // 0.485), and the ONE approved live search for 'lime peel raw' tied
  // "Lemon peel, raw" with "Orange peel, raw" at 0.637, so FDC's order
  // picked. Lime zest searches as lemon zest, whose answer ranks "Lemon
  // peel, raw" (167749) alone first (v11).
  'lime zest': 'lemon zest',
  // Checkpoint 7, each target's answer recorded and ranking the named record
  // first. A skin-on fillet's answer holds no raw salmon ("…king, with skin,
  // kippered, (Alaska Native)" held 9 lines at 0.473); the skinless
  // fillet's ranks "Fish, salmon, raw" first — the skin changes little.
  'skin-on salmon fillet': 'skinless salmon fillet',
  'skin-on salmon fillets': 'skinless salmon fillet',
  // "6 (6- to 8-ounce) center-cut skin-on salmon fillets" (Grill-Smoked
  // Salmon, 0646) kept its cut word and missed the entry above (v12 review).
  'center-cut skin-on salmon fillets': 'skinless salmon fillet',
  // FDC has no pepperoncini (its answer is []): a pickled hot pepper, whose
  // generic record "Peppers, hot, pickled" (2710095) leads this answer.
  'pepperoncini': 'pickled hot cherry peppers',
  // Oranges for juicing are oranges: "Orange Pineapple Juice Blend" took the
  // line at 0.90 once 'oranges' stemmed to 'orange' (v12).
  'juice oranges': 'oranges',
  // An APPROXIMATION (like pancetta above): FDC has no dried tangerine peel;
  // its answer for 'chen pi' is all cookies and pies at 0 — counted as
  // "Orange peel, raw". Dried peel counted on a RAW-peel record is about 3×
  // short per gram (the water it lost): flagged in docs/API.md, and a ruling
  // the user has not made yet.
  'chen pi': 'orange peel',
  // "1 medium, ripe avocado, diced medium" (0487) and "2 large, firm, ripe
  // bananas" (0959): the recorded plural and 'very ripe' answers rank
  // "Avocado, Hass, peeled, raw" and "Bananas, ripe and slightly ripe, raw"
  // first.
  // "Cookie, chocolate chip" counted for white chocolate chips (Low-Fat
  // Chocolate Mousse, 0933; Blondies): once coated records are composites
  // the cached 'white chocolate' answer ranks "Candies, white chocolate"
  // (167571) first (v13, Opus critic).
  'white chocolate chips': 'white chocolate',
  'ripe avocado': 'ripe avocados',
  'ripe bananas': 'very ripe bananas',
  // The raw halibut record 174200 leads no recorded answer: the cooked FNDDS
  // "Fish, halibut" (175 kcal / 100 g) took the skinless lines, and "Pepper
  // steak" the steaks. PENDING one live search (pendingSearches).
  'skinless halibut fillet': 'halibut atlantic and pacific raw',
  'skinless halibut fillets': 'halibut atlantic and pacific raw',
  'halibut steaks': 'halibut atlantic and pacific raw',
  // Checkpoint 8 (B2): keys in check whose right record leads a cached
  // answer — each target's answer is in snapshot 12's search cache and
  // ranks the named record first over the gate (pinned).
  'thick-cut bacon': 'pork cured bacon unprepared',
  'cilantro leaves and stems': 'cilantro',
  'cilantro leaves and tender stems': 'cilantro',
  // Fresh Thai chiles took the SUN-DRIED record; FDC's raw hot pepper
  // "Peppers, hot, raw" (2709798) leads only the cached 'jarred hot cherry
  // peppers' answer (0.52) — read by rank-as since v49 ([_rankAs]: 'thai
  // chile', 'thai chiles', 'green or red thai chiles', 'red thai chile'),
  // as 'thai' and 'green thai' read it, once that phrase became a rank-as
  // KEY (M2: a rank-as key is never a rewrite target).
  'elbow macaroni': 'pasta dry enriched',
  'no-boil lasagna noodles': 'pasta dry enriched',
  '80 percent lean ground chuck': '80 percent lean ground beef',
  'light or mild molasses': 'molasses',
  'oyster-flavored sauce': 'oyster sauce',
  // Shaoxing is a Chinese rice wine: "Wine, rice" (2710691).
  'shaoxing wine or dry sherry': 'dry sherry or chinese rice wine',
  // A mild dried chile, on "Peppers, hot chile, sun-dried" (168570).
  'dried new mexican chiles': 'mild dried chile',
  'flake sea salt': 'salt table',
  'sea salt': 'salt table',
  'whole grain mustard': 'mustard prepared',
  'whole-grain mustard': 'mustard prepared',
  // The tenderloin by its cut names: "Beef, tenderloin steak, raw".
  'beef tenderloin center-cut chateaubriand': 'beef tenderloin',
  'center-cut filet mignon': 'beef tenderloin',
  'center-cut filets mignons': 'beef tenderloin',
  'kale or collard greens': 'kale',
  'broccoli florets': 'broccoli',
  'stone-ground cornmeal': 'cornmeal',
  'baby back or loin back ribs': 'pork backribs raw',
  'ripe but firm bosc pears': 'bosc pear',
  'white baking chips': 'white chocolate',
  // Matcher v17 (checkpoint 8, approved live searches): names FDC spells
  // another way, whose right record sat under the gate in every cached
  // answer. Each target was searched live once (snapshot 13) and is
  // recorded; the pins read FDC's real answer.
  // FDC has no 'baguette': "Bread, French or Vienna" (2707610) scored 0.
  'baguette': 'french bread',
  'crusty baguette': 'french bread',
  // FDC spells it 'raab' ("Broccoli raab, raw", 170381, at 0.16).
  'broccoli rabe': 'broccoli raab',
  // Quick-cooking tapioca is the dry pearl (169717, at 0.44 ahead of the
  // puddings).
  'instant tapioca': 'tapioca pearl dry',
  'minute tapioca': 'tapioca pearl dry',
  // "Pork, fresh, spareribs, separable lean and fat, raw" (167853, 0.26).
  'st louis style spareribs': 'pork spareribs raw',
  'full racks pork spareribs': 'pork spareribs raw',
  // The arils are the fruit ("Pomegranates, raw" / "Pomegranate, raw").
  'pomegranate seeds': 'pomegranate raw',
  // The candy, never FNDDS "Chocolate milk, whole" (2705467, the DRINK, 83
  // kcal / 100 g) — "Candies, milk chocolate" (167587) ranked 20th under
  // 'milk chocolate'. ('milk chocolate chip' is deliberately NOT mapped to
  // 'milk chocolate', which lands on the drink.)
  'milk chocolate': 'milk chocolate candy',
  'milk chocolate chips': 'milk chocolate candy',
  // A fish steak, never "Pepper steak" (2706747, 0.47, 'steak' as the head
  // noun): "Fish, swordfish, raw" (173703) / "Fish, tuna, raw" (2706308).
  'skinless swordfish steaks': 'swordfish raw',
  'tuna steaks': 'tuna raw',
  // The dry powder (172195 / 170877 "Milk, dry, nonfat, regular, …"), not
  // cocoa (0.48); 'nonfat dry milk' would rank the RECONSTITUTED liquid.
  'nonfat dry milk powder': 'milk dry nonfat regular',
  // "Pumpkin, canned, without salt" (168450), not "Prune puree" (0.48);
  // 'canned pumpkin' ties the salted record.
  'pumpkin puree': 'pumpkin canned without salt',
  'unsweetened pumpkin puree': 'pumpkin canned without salt',
  // The spread, not "Nutella sandwich on wheat bread" (0.43).
  'nutella': 'chocolate hazelnut spread',
  // FDC spells it 'Waterchestnuts' (170066); the cached answer held only
  // "Jai, Monk's Food".
  'water chestnuts': 'waterchestnuts chinese raw',
  // "Milk, buttermilk, dried" (171274), not dried egg white or baobab.
  'dried buttermilk powder': 'milk buttermilk dried',
  'buttermilk powder': 'milk buttermilk dried',
  // Rewrites to answers already cached (no request). Boneless country-style
  // "spareribs" are the loin's country-style ribs (167895 first at 0.52),
  // not the sparerib record they sat on at 0.39.
  'boneless country-style pork spareribs':
      'pork spareribs or country-style ribs or beef short ribs',
  // 'whole' and 'skin-on' only lowered 171093 "Turkey, all classes, breast,
  // meat and skin, raw" (0.48, 0.43); the cached answer ranks it at 0.55.
  'whole bone-in turkey breast': 'bone-in turkey breast',
  'whole bone-in skin-on turkey breast': 'bone-in turkey breast',
  // (A fresh red Thai chile reads the raw hot pepper by rank-as since v49,
  // [_rankAs]. 'thai red chile' is NOT mapped: the piece table's 'thai
  // chile' misses it, so its count would read the record's 15 g whole
  // pepper.)
  // Granulated garlic is the dried powder, not "Garlic, raw" (1104647,
  // 0.55): the cached answer holds "Spices, garlic powder" (171325) alone.
  'granulated garlic': 'garlic powder',
  // v21 (the v21 plan §2–§3, every target an answer snapshot 13 holds,
  // ranked under the target's own words onto the named record; pinned in
  // test/nutrition_v21_test.dart). Queue tier a — the right food ranked
  // under the line's extra words ("firm tart apples", "ancho pods",
  // "king arthur bread flour"), or a wrong record in check ("pickling
  // cucumbers" on dill pickles, "fingerling potatoes" on potato bread,
  // "calasparra or bomba rice" on rice crackers). Flagged approximations
  // ([approximationRecords]): fingerling → red potato, spicy greens →
  // arugula, tapioca starch → tapioca pearl.
  '1 4-inch-thick deli ham': 'deli ham',
  '100 percent agave tequila': 'tequila',
  'cold vodka or tequila': 'vodka',
  'ancho or other mild chili powder': 'chili powder',
  'ancho pods': 'dried ancho chiles',
  'animal crackers': 'nabisco barnum s animal crackers or social tea biscuits',
  'commercial sazon': 'sazon',
  'bacon drippings or vegetable oil': 'vegetable oil',
  'bone-in skin-on split chicken breasts or 4 bone-in':
      'bone-in skin-on chicken breast halves',
  'bone-in split chicken breasts and or leg quarters':
      'bone-in chicken breasts',
  'broccoli crowns': 'broccoli',
  'calasparra or bomba rice': 'medium-grain rice',
  'cardamom seeds': 'ground cardamom',
  'green cardamom pods': 'cardamom pods',
  'inexpensive fruity medium-bodied red wine': 'red wine',
  'chinese sesame paste or tahini': 'tahini',
  'cold milk': 'milk',
  'ditalini pasta': 'pasta dry enriched',
  'dried shiitake mushroom caps': 'dried shiitake mushrooms',
  'fire-roasted diced tomatoes': 'diced tomatoes',
  'fire-roasted tomatoes': 'crushed tomatoes',
  'firm sweet apples': 'apples',
  'firm tart apples': 'apples',
  'sweet and tart apples': 'apples',
  'globe or italian eggplants': 'eggplant',
  'green or brown lentils': 'lentils',
  'israeli couscous': 'couscous',
  'king arthur bread flour': 'bread flour',
  'light or dark molasses': 'molasses',
  'mild or light molasses': 'molasses',
  'mexican oregano': 'dried oregano',
  'phyllo sheets': 'phyllo',
  'pickled jalapenos': 'pickled jalapeno chiles',
  'jarred jalapenos': 'pickled jalapeno chiles',
  'prewashed white quinoa': 'prewashed quinoa',
  'quick-cooking oats': 'quick oats',
  'red miso paste': 'white miso',
  'white miso paste': 'white miso',
  'red pepper fakes': 'spices pepper red cayenne',
  'red plums': 'plums',
  'skin-on haddock fillets': 'skinless haddock fillets',
  'strong coffee': 'brewed coffee',
  'tabasco or other hot sauce': 'hot pepper sauce',
  'thick-sliced soppressata or salami': 'salami',
  'toasted slivered almonds': 'slivered almonds',
  'vine-ripened tomato': 'ripe tomatoes',
  'white american cheese': 'american cheese',
  'whole pecans or walnuts': 'pecans',
  'whole rosemary leaves': 'rosemary',
  'fingerling potatoes': 'red potatoes',
  'pickling cucumbers': 'cucumbers',
  'lemongrass stalks': 'lemon grass stalks',
  'kettle-cooked potato chips': 'plain potato chips',
  'canela cinnamon': 'ground cinnamon',
  'chinese rice wine or dry sherry': 'dry sherry or chinese rice wine',
  'chinese rice cooking wine or dry sherry': 'dry sherry or chinese rice wine',
  'rice wine or dry sherry': 'dry sherry or chinese rice wine',
  'bird chiles': 'dried arbol chiles',
  'arbol chiles': 'dried arbol chiles',
  'whole dried red chiles': 'dried arbol chiles',
  'whole dried arbol chiles': 'dried arbol chiles',
  'dried de arbol chiles': 'dried arbol chiles',
  'basmati rice': 'long-grain white rice',
  'parsley leaves and tender stems': 'parsley',
  'parsley leaves and stems': 'parsley',
  'champagne vinegar': 'vinegar',
  'champagne vinegar or white wine vinegar': 'vinegar',
  'sake or dry vermouth': 'sake',
  'cauliflower florets': 'cauliflower',
  'mixed berries': 'berries',
  'spicy greens': 'arugula',
  'tamarind juice concentrate': 'tamarind paste',
  'curly-edged lasagna noodles': 'pasta dry enriched',
  'chinese noodles': 'pasta fresh-refrigerated plain as purchased',
  'chinese wheat noodles': 'pasta fresh-refrigerated plain as purchased',
  'white rice': 'long-grain white rice',
  'brown lentils': 'lentils',
  // The tapioca-pearl cup (169717, 152 g) for tapioca starch: the same
  // 358 kcal/100 g, a denser cup (J5, approved flagged).
  'tapioca starch': 'tapioca pearl dry',
  // v44 (S5 a, prep43 p2_spend §3): SECTION lines' queries rewritten onto
  // the cached answer the library's own lines already count — zero
  // requests; no main line normalizes to any of them (each pinned,
  // nutrition_v44_sections_test.dart).
  'loaf country bread with thick crust': 'italian bread',
  'slices sandwich bread': 'bread white commercially prepared',
  'ground celery seeds': 'celery seeds',
  'jasmine or long-grain white rice': 'long-grain white rice',
  'cilantro stems': 'cilantro',
  'espresso powder or instant coffee': 'instant espresso powder',
  'navel oranges': 'oranges',
  'sesame oil': 'toasted sesame oil',
  'ground fennel seeds': 'fennel seeds',
  // Rubbed sage is fluffier than ground: the record and its density are
  // ground sage's (flagged, [approximationRecords]).
  'rubbed sage': 'sage',
  'peanut butter': 'creamy peanut butter',
  // v148: "smooth" read SR 172470 "… without salt" (17 mg sodium a 100 g).
  // Reach: 1 library line (0058|3).
  'smooth peanut butter': 'creamy peanut butter',
  // v44 (S6 a): the corpus left the unit "fluid ounce(s)" in the item
  // (1155 Champagne Cocktail's Mimosa and Bellini); the paren's measure
  // weighs the line.
  'fluid ounces orange juice': 'orange juice raw',
  'fluid ounce orange liqueur': 'liqueur',
  // v46 (the owner's 2026-10-07 rulings A10 / A12, unflagged: the frozen
  // fruit is the same food): FDC answered "frozen cranberries" with juice
  // concentrates only and "frozen pineapple chunks" with the sweetened pack
  // only; the plain fruit's cached answer lands the raw record every main
  // line of it reads — 171722 "Cranberries, raw" at 0.92, 2346398
  // "Pineapple, raw" at 0.97.
  'frozen cranberries': 'cranberries',
  'frozen pineapple chunks': 'pineapple',
  // v147 (lane S4): 1082's "12 parsley stems, plus 3 tablespoons chopped
  // fresh parsley leaves" counts its leaves (the stems are removed, engine
  // `_discardedByName`) — on the plant's answer, as 'cilantro stems' above:
  // 2709796 "Parsley, raw" ranked 0.185 under its own words, 0.91 here
  // (the library replay: this line alone).
  'parsley stems': 'parsley',
};

/// The FDC search query for a normalized item: the item itself, unless a
/// [_queryRewrites] phrase applies. The item key (identity across recipes)
/// stays the normalized item; only what is sent to FDC — and so the search
/// cache key — changes.
String searchQueryFor(String normalizedItem) =>
    _queryRewrites[normalizedItem] ?? normalizedItem;

/// Rank-as items (v21): normalized item → (the CACHED answer the line reads,
/// the record's own words that rank it). For a right record that leads no
/// cached answer under any cached query's own words (crab lump, collards,
/// raw dry legumes, raw pork tenderloin…): the line reads an answer FDC
/// already gave — its own or another query's — ranked as if the record's
/// name had been searched. An answer already cached sends nothing; one not
/// yet stored is searched once under its own words, as any line's is (all
/// of them are cached in snapshot 13's library). Never a [_queryRewrites]
/// key or target: those are [leftAlternative] food nouns, and a fragment
/// key there ('thai') split "Thai or Italian basil leaves" into 225 g of
/// hot peppers (v21 plan). Each landing is pinned in
/// test/nutrition_v21_test.dart.
const Map<String, (String, String)> _rankAs = {
  // The "2 Thai, serrano, or jalapeño chiles" fragment: the record's whole
  // hot pepper (15 g each; a Thai chile is ~2 g — accepted, J6).
  'thai': ('jarred hot cherry peppers', 'jarred hot cherry peppers'),
  // One-word items the v21 plan wrote as rewrites, kept off the
  // [leftAlternative] food nouns: each reads its old target's answer under
  // the same words, so its line lands where the rewrite put it.
  'chianti': ('red wine', 'red wine'),
  'lemongrass': ('lemon grass stalks', 'lemon grass stalks'),
  'vermicelli': ('pasta dry enriched', 'pasta dry enriched'),
  // v154 (lane foods F2): yogurt with no other word is plain dairy yogurt,
  // the answer every "plain yogurt" line reads (Foundation 2259793
  // "Yogurt, plain, whole milk"); FDC's answer to 'yogurt' ranks SR 167722
  // "Tofu yogurt" first. Reach on the four replay sets: 0 ATK rows; 1
  // ChefSteps line.
  'yogurt': ('plain yogurt', 'plain yogurt'),
  // The v21 plan §2–§3 (each landing pinned): wrappers, crab lump,
  // collards, gai lan, raw snapper, the jams and jellies ('apple jelly'
  // reads the 'jalapeno jelly' answer: its own holds no jelly record), and
  // the counted wrong-food classes — dried legumes on FNDDS "from dried, fat
  // added", raw pork tenderloin, raw ground meats and livers, coleslaw mix
  // on dressed coleslaw. Flagged approximations ([approximationRecords]):
  // pinto and other dried beans → navy beans, All-Bran → bran flakes,
  // seven-grain hot cereal → whole wheat hot cereal.
  'round rice paper wrappers': ('round rice paper wrappers', 'rice paper'),
  'gyoza wrappers': (
    'gyoza wrappers',
    'wonton wrappers includes egg roll wrappers',
  ),
  'square lumpia wrappers or spring roll wrappers': (
    'square lumpia wrappers or spring roll wrappers',
    'wonton wrappers includes egg roll wrappers',
  ),
  'new england style hot dog buns': (
    'new england style hot dog buns',
    'roll white hot dog bun',
  ),
  // v122 (M109 R2): the weighed caps read the counted caps' answer and
  // words (below, v35), so both spellings of the key 'portobello mushroom
  // cap' land SR 169255 (was Foundation 2003598 by ('portobello
  // mushrooms', 'mushroom portabella')).
  'portobello mushroom caps': (
    'mushrooms portabella raw',
    'mushrooms portabella raw',
  ),
  'dried mint': ('dried mint', 'spearmint dried'),
  'snow peas': ('snow peas', 'peas edible-podded raw'),
  'sugar snap peas': ('sugar snap peas', 'peas edible-podded raw'),
  'snow peas or sugar snap peas': ('snow peas', 'peas edible-podded raw'),
  'cherry preserves': ('cherry preserves', 'jams and preserves'),
  'raspberry preserves': ('raspberry preserves', 'jams and preserves'),
  'red currant jelly': ('red currant jelly', 'jellies'),
  'jalapeno jelly': ('jalapeno jelly', 'jellies'),
  'red currant or apple jelly': ('red currant or apple jelly', 'jellies'),
  'apple jelly': ('jalapeno jelly', 'jellies'),
  // v122 (M109 R3): a MOVE key, as the chicken thighs are — both spellings
  // read ONE answer ranked onto the skin-on SR 171533 "…, meat and skin,
  // raw" (was 'turkey thigh meat only raw' for the singular alone), and a
  // line that discards the skin ("…, skinned, boned, …") moves to the
  // meat-only 174518 through engine.dart's `_skinlessRecords`.
  'bone-in turkey thigh': (
    'bone-in turkey thigh',
    'turkey thigh meat and skin raw',
  ),
  'bone-in turkey thighs': (
    'bone-in turkey thigh',
    'turkey thigh meat and skin raw',
  ),
  'mexican-style chorizo sausage': (
    'mexican-style chorizo sausage',
    'sausage pork chorizo raw',
  ),
  'lump crabmeat': ('lump crabmeat', 'crab lump'),
  'jumbo lump crabmeat': ('jumbo lump crabmeat', 'crab lump'),
  'lump or backfin atlantic blue crabmeat': (
    'lump or backfin atlantic blue crabmeat',
    'crab lump',
  ),
  'collard greens': ('collard greens', 'collards raw'),
  // v122 (M109 R4): "2 pounds assertive greens, such as kale, collards, or
  // mustard, …" (0685|1, on Foundation 2710823 "Asparagus, green, raw" at
  // 0.511667 before) on Foundation 323505 "Kale, raw", the first green the
  // line names, as the 'kale or collard greens' lines read the 'kale'
  // answer; a flagged stand-in ([approximationRecords]).
  'assertive greens': ('kale', 'kale'),
  'gai lan': ('gai lan', 'broccoli chinese raw'),
  'skinless red snapper fillets': (
    'skinless red snapper fillets',
    'snapper raw',
  ),
  'skin-on red snapper fillets': ('skin-on red snapper fillets', 'snapper raw'),
  '1-pound whole boneless shell sirloin steaks or whole flap meat steaks': (
    '1-pound whole boneless shell sirloin steaks or whole flap meat steaks',
    'beef top sirloin steak raw',
  ),
  'dried ladyfingers': ('dried ladyfingers', 'cookie ladyfinger'),
  'meaty smoked ham shank or 2 3 smoked ham hocks': (
    'meaty smoked ham shank or 2 3 smoked ham hocks',
    'pork ham hocks',
  ),
  'lightly with salt popcorn': ('lightly with salt popcorn', 'popcorn'),
  'frozen pea-carrot medley': (
    'frozen pea-carrot medley',
    'peas and carrots frozen',
  ),
  'medium-large onions': ('medium-large onions', 'onions'),
  'seven-grain hot cereal mix': ('seven-grain hot cereal mix', 'cereal'),
  'all-bran original cereal': ('all-bran original cereal', 'cereal bran'),
  'seltzer water': ('seltzer water', 'water carbonated'),
  'unflavored seltzer water or club soda': (
    'unflavored seltzer water or club soda',
    'water carbonated',
  ),
  'whole farro': ('whole farro', 'farro dry'),
  'pork tenderloin': (
    'pork tenderloin',
    'pork fresh loin tenderloin separable lean and fat raw',
  ),
  'pork tenderloins': (
    'pork tenderloins',
    'pork fresh loin tenderloin separable lean and fat raw',
  ),
  'chicken livers': ('chicken livers', 'chicken liver all classes raw'),
  'ground chicken': ('ground chicken', 'chicken ground raw'),
  'ground veal': ('ground veal', 'veal ground raw'),
  'hot italian sausage': ('hot italian sausage', 'sausage italian pork raw'),
  // v113 (M100 W2a): the sweet, mixed and link spellings on the same mild
  // raw pork record 171631 (290 kcal) — their own answers rank SR 172952
  // "Sausage, Italian, sweet, links" (149 kcal, a lean links product)
  // first; "sweet" and "mild" name the same fresh sausage. Unflagged. The
  // link numbers no corpus line prints are pinned as keys.
  'sweet italian sausage': ('hot italian sausage', 'sausage italian pork raw'),
  'sweet italian sausage link': (
    'hot italian sausage',
    'sausage italian pork raw',
  ),
  'sweet italian sausage links': (
    'hot italian sausage',
    'sausage italian pork raw',
  ),
  'hot italian sausage link': (
    'hot italian sausage',
    'sausage italian pork raw',
  ),
  'hot italian sausage links': (
    'hot italian sausage',
    'sausage italian pork raw',
  ),
  'hot or sweet italian sausage': (
    'hot italian sausage',
    'sausage italian pork raw',
  ),
  'sweet or hot italian sausage': (
    'hot italian sausage',
    'sausage italian pork raw',
  ),
  // v113 (M100 W2b): raw bulk sausage on SR 172934 "Pork sausage,
  // link/patty, unprepared" (288 kcal) — its own answer holds only the
  // COOKED turkey-and-pork blend 167694 and an FNDDS patty; 172934 is the
  // cached 'pork sausage' answer's only candidate with all five words.
  // Unflagged.
  'bulk pork sausage': ('pork sausage', 'pork sausage link patty unprepared'),
  // v113 (M100 W9a): raw cube steaks — their own answer holds the COOKED
  // FNDDS 2705826 "Beef, steak, cube" ("1 oz yields 20 g") and cooked round
  // records only, and no cached search ('cubed steak', 'beef cubed steak
  // raw', the L55 step) holds a raw cube steak. A stand-in by class, flagged
  // ([approximationRecords]): Foundation 2646173 "Beef, round, top round,
  // boneless, choice, raw" (958: 146.437 kcal), the only candidate of the
  // cached 'boneless long-cut beef shanks' answer with all five words. The
  // printed raw weight stays, so the fried-food readers' per-raw coat and
  // oil are unchanged.
  'cube steaks': (
    'boneless long-cut beef shanks',
    'beef round top round boneless raw',
  ),
  'cube steak': (
    'boneless long-cut beef shanks',
    'beef round top round boneless raw',
  ),
  // v113 (M100 W9b): the one bare 'ground beef' line ("…, preferably 80
  // percent lean ground chuck"; the steps brown it and keep the fat) on its
  // siblings' raw Foundation 2514744 (80 % lean), read as they read it (the
  // '80 percent lean ground chuck' rewrite's answer and words) — its own
  // answer ranks FNDDS 2705854 "Beef, ground" (a cooked dish record) first.
  // Unflagged.
  'ground beef': ('80 percent lean ground beef', '80 percent lean ground beef'),
  // v113 (M100 W7a): "low-fat yogurt cheese" (labne: low-fat yogurt
  // drained to half) on SR 170903 "Yogurt, Greek, plain, lowfat" (73 kcal),
  // the cached 'plain greek yogurt' answer's top under these words — its own
  // answer's head noun 'cheese' ranked low-fat CREAM cheese 169079 (208).
  // A strained yogurt for a strained yogurt; the degree differs, so flagged
  // ([approximationRecords]): true yogurt cheese is no USDA food.
  'low-fat yogurt cheese': ('plain greek yogurt', 'yogurt greek plain lowfat'),
  // v113 (M100 W7b): a STRAINED whole-milk yogurt on Foundation 2259794
  // "Yogurt, Greek, plain, whole milk" (the spanakopita sibling's landing),
  // not the unstrained 2259793 its own answer ranks first. Unflagged.
  'plain whole-milk strained yogurt': (
    'whole-milk greek yogurt',
    'whole-milk greek yogurt',
  ),
  // v113 (M100 W3, OQ1 ruled yes): FDC holds no freekeh (the cached
  // 'freekeh' answer is empty, 'cracked freekeh' holds cracked-wheat breads
  // only) — a stand-in by class, the crystallized-ginger precedent: dry
  // bulgur, SR 170688 "Bulgur, dry" (342 kcal), the cached 'medium-grind
  // bulgur' answer's top, weighed by its own cup (140 g); flagged
  // ([approximationRecords]): freekeh's cup is unpublished.
  'cracked freekeh': ('medium-grind bulgur', 'bulgur dry'),
  'freekeh': ('medium-grind bulgur', 'bulgur dry'),
  'dried black beans': ('black beans', 'beans black mature seeds raw'),
  'dried chickpeas': ('chickpeas', 'chickpeas mature seeds raw'),
  'dried white beans': ('navy beans', 'beans navy mature seeds raw'),
  'dried beans': ('navy beans', 'beans navy mature seeds raw'),
  'dried pinto beans': ('navy beans', 'beans navy mature seeds raw'),
  'coleslaw mix': ('red or green cabbage', 'cabbage raw'),
  // v30 (Q7, ruled 2026-10-01: meats and birds at gross weight, labelled
  // approximate): bone-in and whole cuts on their raw record, each the
  // named record of an answer snapshot 13 holds (q7_records.md
  // §AX_bone_in_parts). The weight stays the printed gross weight;
  // `buysRefuse` reads a published refuse yield (the Boston butt × 0.76) or
  // labels it approximate. Flagged approximations ([approximationRecords]):
  // flap meat → top sirloin (v113: the turkey leg quarters → the leg
  // record, below; their v30 thigh record is gone).
  '7-pound first-cut beef standing rib roast': (
    'beef rib whole raw',
    'beef rib whole ribs 6-12 separable lean and fat trimmed to 1 8 fat '
        'choice raw',
  ),
  'first-cut beef standing rib roast': (
    'beef rib whole raw',
    'beef rib whole ribs 6-12 separable lean and fat trimmed to 1 8 fat '
        'choice raw',
  ),
  'beef flap meat': (
    'sirloin steak tips or boneless beef short ribs',
    'beef top sirloin steak raw',
  ),
  'beef rib slabs': (
    'baby back ribs',
    'beef rib back ribs bone-in separable lean and fat choice raw',
  ),
  'bone-in boston butt roast': (
    'boneless pork butt roast',
    'pork fresh shoulder boston butt blade steaks separable lean and fat raw',
  ),
  'boneless pork butt roast with at least 1 4-inch-thick fat cap': (
    'boneless pork butt roast',
    'pork fresh shoulder boston butt blade steaks separable lean and fat raw',
  ),
  'bone-in chicken parts': (
    'chicken broilers or fryers meat and skin raw',
    'chicken broilers or fryers meat and skin raw',
  ),
  'bone-in skin-on chicken parts': (
    'chicken broilers or fryers meat and skin raw',
    'chicken broilers or fryers meat and skin raw',
  ),
  // v32 (the live step, detail 168226 read 2026-10-03): its portions are
  // 4 oz 113 g, roast 3,868 g, lb 453.6 g — NO refuse yield, so under the
  // ruling the bone-in ham counts at its printed gross weight, labelled
  // approximate (roast-fresh-ham|0, 3,628.74 g).
  'bone-in half ham with skin': (
    'meaty smoked ham shank or 2 3 smoked ham hocks',
    'pork fresh leg ham shank half separable lean and fat raw',
  ),
  'boneless long-cut beef shanks': (
    'boneless long-cut beef shanks',
    'beef shank crosscuts separable lean only trimmed to 1 4 fat choice raw',
  ),
  'butterflied leg of lamb': (
    'shank end boneless leg of lamb',
    'lamb leg shank half separable lean and fat trimmed to 1 4 fat choice raw',
  ),
  'shank end boneless leg of lamb': (
    'shank end boneless leg of lamb',
    'lamb leg shank half separable lean and fat trimmed to 1 4 fat choice raw',
  ),
  'cod or other thick whitefish fillets': (
    'cod',
    'fish cod atlantic wild caught raw',
  ),
  'flat-iron steaks': (
    'flat-iron steaks',
    'beef chuck shoulder clod top blade steak separable lean and fat '
        'trimmed to 0 fat choice raw',
  ),
  // v150: the bird the line names first is sold with a salted solution — SR
  // 172870, in the same cached answer (it read 171081, a plain turkey).
  // Reach: 0155|6.
  'frozen butterball or kosher turkey': (
    'turkey whole meat and skin raw',
    'turkey whole with added solution meat and skin raw',
  ),
  // A search hit with no cached detail (the 14 other salmon lines count on
  // it): a weight line needs none.
  'salmon steaks': ('salmon steaks', 'fish salmon raw'),
  'skin-on side of salmon': ('salmon steaks', 'fish salmon raw'),
  // v113 (M100 W6; changes the v30 ruling, rule f): both on FDC's leg
  // record 171493 "Turkey, all classes, leg, meat and skin, raw" — its
  // detail is cached since the v32 live step and the cached 'turkey leg
  // quarters' answer holds it; no 'turkey drumsticks and thighs' answer
  // does, so both read that one. The grams stay AH-102's (2595 / 2596,
  // [ah102Records]).
  'turkey drumsticks and thighs': (
    'turkey leg quarters',
    'turkey all classes leg meat and skin raw',
  ),
  'turkey leg quarters': (
    'turkey leg quarters',
    'turkey all classes leg meat and skin raw',
  ),
  // v32 (the live step, 2026-10-03): each target ranked first in an answer
  // snapshot 13 holds, enabled once its detail was read and its check held.
  // Leg quarters on the leg record (172378: leg with skin 344 g, drumstick
  // 111 g, thigh 185 g, back 49 g, 4 oz — no refuse yield, so the printed
  // gross weight, labelled approximate, under the ruling).
  'chicken leg quarters': (
    'chicken leg quarters',
    'chicken leg meat and skin raw',
  ),
  'bone-in chicken leg quarters': (
    'bone-in chicken leg quarters',
    'chicken leg meat and skin raw',
  ),
  // v139 (2026-12-10): ranked as the LIGHT tuna, 173708 (was the white,
  // 175157): the one library line's recipe was developed with Tonnino's
  // fillets in olive oil — yellowfin by retailer listings, and "white" is
  // albacore alone (docs/API.md "Matcher v139" names both sources) — and
  // 173708 publishes vitamin D and its own 'can (12.5 oz), drained'
  // 321 g. A person may still pick 175157 (it still weighs
  // drained: grams.dart `_drainedCanShares`).
  'oil-packed tuna': ('oil-packed tuna', 'tuna light canned in oil drained'),
  // 171903 publishes "cup (8 fl oz)" 253 g.
  'sweetened cranberry juice': (
    'cranberries',
    'cranberry juice cocktail bottled',
  ),
  // 170002 (the dehydrated flakes the cached 'onions' answer names)
  // publishes tbsp 5 g and ¼ cup 14 g.
  'dried onions': ('onions', 'onions dehydrated flakes'),
  // v35 (the owner's two requests, 2026-10-04): the counted portobellos on
  // SR 169255 "Mushrooms, portabella, raw", the first hit of the
  // 'mushrooms portabella raw' answer (2003598, the Foundation record the
  // v32 check read, publishes a racc portion only). Its '1 piece whole'
  // 84 g sizes them through the piece table (grams.dart). The weighed
  // 'portobello mushroom caps' line above kept its record until v122 (M109
  // R2: it reads this answer too).
  'portobello mushroom cap': (
    'mushrooms portabella raw',
    'mushrooms portabella raw',
  ),
  'portobello mushrooms': (
    'mushrooms portabella raw',
    'mushrooms portabella raw',
  ),
  // 168559 publishes cup 192 g, tbsp 12 g, slice, whole pimiento 66 g.
  'jarred pimentos': ('jarred pimentos', 'pimento canned'),
  // 169744 publishes cup 172 g; a flagged stand-in (khorasan for wheat
  // berries, [approximationRecords]).
  'cooked wheat berries': ('cooked wheat berries', 'wheat khorasan cooked'),
  // v31 (Q7, ruled 2026-10-03): the eight small groups, q7rules.py
  // verbatim (olives, sweet and fortified wines, extracts, chile powders,
  // Thai basil, meatloaf mix, fats, black vinegar) — each target named in an
  // answer snapshot 13 holds; a stand-in is flagged ([approximationRecords]).
  // Duck fat's confit line is a frying medium (engine.dart's
  // discardedMediumOf reads a `fat` head), never 1,230 g of it eaten.
  // olive
  'kalamata olives': ('oil-cured black olives', 'olives black'),
  'nicoise olives': ('oil-cured black olives', 'olives black'),
  // wine
  'ruby port': ('sherry', 'wine dessert sweet'),
  'cream sherry': ('sherry', 'wine dessert sweet'),
  'sweet marsala': ('sherry', 'wine dessert sweet'),
  'mirin or sweet sherry': ('sherry', 'wine dessert sweet'),
  'dry marsala': ('wine dessert dry', 'wine dessert dry'),
  'dry riesling': ('dry riesling', 'wine table white riesling'),
  'barolo wine': ('chianti', 'wine red'),
  'fluid ounces champagne': ('dry white wine', 'wine white'),
  'kirsch': ('brandy', 'brandy'),
  'peach schnapps': ('kirsch', 'liqueur'),
  // extract
  'almond extract': ('almond extract', 'vanilla extract'),
  'coconut extract': ('coconut extract', 'vanilla extract'),
  // chile
  'ancho chile powder': ('paprika', 'spices paprika'),
  'chipotle chile powder': (
    'spices pepper red cayenne',
    'spices pepper red or cayenne',
  ),
  'ground chipotle powder': (
    'spices pepper red cayenne',
    'spices pepper red or cayenne',
  ),
  'kashmiri chile powder': ('paprika', 'spices paprika'),
  'pul biber or ground dried aleppo pepper': ('paprika', 'spices paprika'),
  'aji amarillo chile paste': (
    'pickled jalapeno chiles',
    'sauce hot chile sriracha',
  ),
  // basil
  'thai basil leaves': ('basil leaves', 'basil raw'),
  'thai or italian basil leaves': ('basil leaves', 'basil raw'),
  // meatloaf
  'meatloaf mix': (
    '93 percent lean ground turkey',
    'beef ground 80 lean meat 20 fat raw',
  ),
  // fat
  'duck fat': ('duck fat', 'fat goose'),
  'chili oil': ('vegetable oil', 'vegetable oil nfs'),
  'vegetable oil more for cooking grate': (
    'vegetable oil',
    'vegetable oil nfs',
  ),
  // vinegar
  'chinese black vinegar': ('balsamic vinegar', 'vinegar balsamic'),
  // v31 (Q7): anchovy paste on its own line's record (2706232 "Fish,
  // anchovy"), weighed by ATK's printed equivalence (grams.dart, flagged).
  'anchovy paste': ('anchovy paste', 'fish anchovy'),
  // v31 (Q7 misc, ruled after every mapping was read, prep30/misc.md): the
  // planner's mappings; Cubanelle and the cornichon weigh their corpus
  // figure (grams.dart), instant espresso its siblings' figure (corrected
  // 2026-11-18, matcher v118, M105 S8b: was 0.43 g/mL, unsourced; now the
  // Branded labels' 2.0 g a teaspoon, 0.40578 g/mL).
  'anaheim chiles': ('cubanelle peppers', 'pepper banana'),
  'angel hair pasta': ('pasta dry enriched', 'pasta dry enriched'),
  'asian chili-garlic paste': (
    'pickled jalapeno chiles',
    'sauce hot chile sriracha',
  ),
  'broccolini': ('broccoli', 'broccoli'),
  'candied yams': ('candied yams', 'yam raw'),
  'chicory or escarole': (
    'escarole',
    'escarole cooked boiled drained no salt added',
  ),
  'ciabatta': (
    'sprigs thai or italian basil',
    'bread italian grecian armenian',
  ),
  'ciabatta bread': (
    'sprigs thai or italian basil',
    'bread italian grecian armenian',
  ),
  'cornichons': ('spicy pickled radishes', 'pickles dill'),
  'crusty bread': (
    'sprigs thai or italian basil',
    'bread italian grecian armenian',
  ),
  // U37: its own search's first hit is "Bread, lard, Puerto Rican style".
  'country-style bread': (
    'sprigs thai or italian basil',
    'bread italian grecian armenian',
  ),
  'rustic crusty bread': (
    'sprigs thai or italian basil',
    'bread italian grecian armenian',
  ),
  'cubanelle peppers': ('cubanelle peppers', 'pepper banana'),
  'cubanelle pepper': ('cubanelle peppers', 'pepper banana'),
  'dried pappardelle': ('pasta dry enriched', 'pasta dry enriched'),
  'dried red beans': ('red kidney beans', 'beans kidney red mature seeds raw'),
  // v152 (lane h): Frank's and unnamed hot sauce on SR 174527 "Sauce,
  // ready-to-serve, pepper or hot" (2,643 mg sodium a 100 g) in the cached
  // 'hot sauce' answer — the book's salty cayenne sauces (0672: "We used
  // Frank's RedHot … other hot sauces can be used"; 0286: Valentina,
  // Cholula or Tapatío); they counted FNDDS 2710093 "Hot pepper sauce"
  // (633 mg, Tabasco's), where "Tabasco or other hot sauce" and "hot
  // pepper sauce" stay. Reach: 30 rows (29 'hot sauce', 1 Frank's).
  'frank s redhot original sauce': (
    'hot sauce',
    'sauce ready-to-serve pepper or hot',
  ),
  'hot sauce': ('hot sauce', 'sauce ready-to-serve pepper or hot'),
  'fresno chiles': ('serrano or jalapeno chiles', 'peppers hot raw'),
  'gai choy': ('dry mustard', 'mustard greens'),
  'habanero chiles': ('serrano or jalapeno chiles', 'peppers hot raw'),
  'habanero chile': ('serrano or jalapeno chiles', 'peppers hot raw'),
  'instant espresso': (
    'instant espresso powder',
    'beverages coffee instant regular powder',
  ),
  'italian sub rolls': ('italian sub rolls', 'roll multigrain'),
  'jarred whole artichoke hearts in water': (
    'jarred whole artichoke hearts in water',
    'artichoke',
  ),
  'ketchup or chili sauce': ('ketchup', 'ketchup'),
  'lyle s golden syrup': ('light corn syrup', 'syrups corn light'),
  'mexican lager': ('beer', 'beer'),
  'mild-flavored lager': ('beer', 'beer'),
  // v87 (M85): ranked as the hard block, as Parmesan is (below).
  'montasio or aged asiago cheese': (
    'parmesan cheese',
    'cheese parmesan hard',
  ),
  'new mexican pods': ('ancho pods', 'peppers ancho dried'),
  'ouzo': ('brandy', 'brandy'),
  'pastis or pernod': ('brandy', 'brandy'),
  'palm sugar': ('palm sugar', 'sugar brown'),
  'penne rigate': ('pasta dry enriched', 'pasta dry enriched'),
  'preserved lemon': ('lemon or lime wedges', 'lemon peel raw'),
  'radishes with their greens': ('radishes', 'radish'),
  'sweet onion or 2 shallots': ('sweet onion or 2 shallots', 'shallots raw'),
  'thai red chile': ('serrano or jalapeno chiles', 'peppers hot raw'),
  'thai with salt preserved radish': (
    'dill or sweet pickles',
    'radishes pickled',
  ),
  // The chili-garlic SAUCE read "Garlic sauce" (683 kcal); it reads the
  // paste's sriracha (171186, the cached 'pickled jalapeno chiles' answer).
  'asian chili-garlic sauce': (
    'pickled jalapeno chiles',
    'sauce hot chile sriracha',
  ),
  // v32 (the live step, 2026-10-03): low-fat sour cream on 173443 "Sour
  // cream, light" (the cached 'sour cream' answer ranks it first under these
  // words; its detail carries energy, 136 kcal, and tablespoon 12 g, cup
  // 230 g).
  'low-fat sour cream': ('sour cream', 'sour cream light'),
  // v32 (the live step's check M4, met: "a '1 …' piece portion", 4 × it a
  // plausible bun): brioche buns on 2707682 "Brioche" (ranked 0.99 in the
  // line's own cached answer), sized by the piece figure 'brioche bun' 77 g
  // read from that detail's "1 piece" (grams.dart: the finder alone reads
  // "piece" as a dish serving, so the rule needs the figure).
  'brioche buns': ('brioche buns', 'brioche'),
  // v32 (Q7 chorizo, the owner's decision 2026-10-03): FDC has no
  // dry-cured chorizo — the live step's 'chorizo pork and beef' search
  // returned two taco salads, and 'chorizo' only FNDDS "Chorizo" (2706179)
  // and the fresh SR pork links (173859 raw, 746781 cooked). Spanish-style
  // chorizo counts on the cured Italian pork salami the cached 'salami'
  // answer names (174603), flagged. Both chorizo answers stay cached,
  // unused. Linguiça on its exact class.
  'spanish-style chorizo': ('salami', 'salami italian pork'),
  'spanish-style chorizo sausage': ('salami', 'salami italian pork'),
  'linguica sausage': ('smoked sausage', 'sausage smoked link sausage pork'),
  // v31 (Q6 (d), ruled 2026-10-03): star anise on anise seed, a flagged
  // approximation — FDC has no star anise record; each line's own cached
  // answer names 171316 (q6 §2). The pod's weight is the piece table's
  // reference 0.5 g.
  'star anise pods': ('star anise pods', 'spices anise seed'),
  'star anise pod': ('star anise pod', 'spices anise seed'),
  // v22 (F10): "1 sugar cube" (Champagne Cocktail) led its own answer with
  // "Beef, steak, cube" at 160 g; it is granulated sugar. The record
  // publishes no cube portion: since v37 a 'sugar cube' piece figure sizes
  // it (grams.dart, ATK's own cubes in the same recipe, flagged).
  'sugar cube': ('sugar', 'sugars granulated'),
  // v37 (the queue sweep, part 1 — the planners' zero-request rows, the
  // owner's "go with your recommendations", 2026-10-04). Z1: today's right
  // record, lifted: SR 169118 "Pears, raw" (its 'medium' 178 g). Under the
  // words 'pears raw' FNDDS 2709254 "Pear, raw" ties it at 1.0 ahead in the
  // answer's order — and has no cached detail; under 'pears' 169118 leads.
  'ripe firm pears': ('ripe firm pears', 'pears'),
  // Z2: the line's own answer names FNDDS 2706284 "Fish, salmon, raw", the
  // record all 15 other salmon-fillet lines count on; the printed "about 3½
  // pounds" is its weight (grams.dart's comma-clause reader).
  'whole side salmon fillet': ('whole side salmon fillet', 'fish salmon raw'),
  // Z3: the first-named food of each line on the record the library counts
  // it by — raisins (FNDDS 2709212, '1 cup' 160 g); mild cheddar on
  // Foundation 328637 "Cheese, cheddar" (the record of the library's other
  // cheddar lines; the line is weighed, 3 ounces); the orange's juice on SR
  // 169098 (the citrus juice-only ruling); orange zest strips on SR 169103
  // "Orange peel, raw", sized by the v31 strip figure.
  'raisins or other dried fruit': ('raisins', 'raisins'),
  'cheese or a combination of cheeses': ('cheddar cheese', 'cheese cheddar'),
  'orange juice and 3 strips zest': ('orange juice raw', 'orange juice raw'),
  'strips orange zest': ('orange peel', 'orange peel raw'),
  // Z4 (the owner's answer, 2026-10-04): canning and pickling salt is table
  // salt, COUNTED — the standing ruling zeroes only a rinsed or wiped salt,
  // and the pickles are drained "(do not rinse)".
  'canning and pickling salt': ('table salt', 'salt table'),
  // C: lines already accounted at 0 g (no amount, or a frying fat), each
  // moved onto its right record — the count does not change.
  'table alt and pepper': ('table alt and pepper', 'salt table'),
  'table salt and cayenne pepper': (
    'table salt and cayenne pepper',
    'salt table',
  ),
  // The line's own answer also holds FNDDS 2710186 "Olive oil", which takes
  // the row from 748608 (fat only, not macro-complete) as the same food;
  // the 'extra-virgin olive oil' answer — every other extra-virgin line's —
  // holds 748608 alone.
  'extra-virgin olive oil for frying': (
    'extra-virgin olive oil',
    'extra-virgin olive oil',
  ),
  'sprigs thai or italian basil': ('sprigs thai or italian basil', 'basil raw'),
  'white or red onion': ('white onion', 'onions white raw'),
  'whole sage leaves': ('whole sage leaves', 'spices sage ground'),
  'pickled jalapeno slices': ('jarred jalapenos', 'peppers jalapenos'),
  'mexican crema': ('sour cream', 'cream sour full fat'),
  // A lemon twist is the peel (SR 167749); no printed size, so it stays in
  // review with no grams — the food shown is right.
  'lemon twist': ('candied lemon peel', 'lemon peel raw'),
  // v37 S groups (the owner's "go with your recommendations", 2026-10-04):
  // foods FDC has no record of, each counted on a cached record as a
  // FLAGGED stand-in ([approximationRecords]; every target's detail cached
  // in snapshot 15, each landing ranked first under these words).
  // S1: mirin on the sweet dessert wine the owner approved for "mirin or
  // sweet sherry" (the same words); mirin is sweeter, energy under-read.
  'mirin': ('sherry', 'wine dessert sweet'),
  // S2: gochujang on sriracha — ATK's own substitute ("an equal amount of
  // sriracha can be substituted", Vegetable Bibimbap; Dakgangjeong;
  // Bulgogi); the paste line is the same food.
  'gochujang': ('pickled jalapeno chiles', 'sauce hot chile sriracha'),
  'gochujang paste': ('pickled jalapeno chiles', 'sauce hot chile sriracha'),
  // S3: doenjang on SR 172442 "Miso" — ATK: "substitute red or white miso
  // for the doenjang" (Bulgogi). Under these words SR ranks 1.0 ahead of
  // FNDDS 2707439 "Miso" (0.99, no cached detail), as the white-miso lines.
  'doenjang': ('white miso', 'miso'),
  // S4: galangal on fresh ginger root, ATK's substitute (Guay Tiew Tom Yum
  // Goong), sized by ginger's per-inch figure (grams.dart _perInch).
  'galangal': ('piece ginger', 'ginger root raw'),
  // S5: culantro on cilantro leaves — ATK: "If culantro (also called recao)
  // is unavailable, increase the cilantro" (Pastelón).
  'culantro': ('cilantro leaves', 'coriander cilantro leaves raw'),
  // S6: alcaparrado (manzanilla olives, pimiento, capers) on FNDDS
  // "Olives, green" ('1 cup' 135 g).
  'alcaparrado': ('green olives', 'olives green'),
  // S7 (the owner's answer): nonpareils on granulated sugar, weighed by
  // sugar's own portions — the beads' density is unsourced.
  'multicolored nonpareils': ('granulated sugar', 'sugars granulated'),
  // S8: five-spice powder on pumpkin pie spice (both cinnamon-led ground
  // blends; 'tsp' 1.7 g).
  'five-spice powder': ('five-spice powder', 'spices pumpkin pie spice'),
  'chinese five-spice powder': (
    'five-spice powder',
    'spices pumpkin pie spice',
  ),
  // S9: garam masala on curry powder (the coriander/cumin/pepper blends;
  // 'tsp' 2.0 g).
  'garam masala': ('curry powder', 'spices curry powder'),
  // S10: Sichuan and pink peppercorns on black pepper (the black-pepper
  // rewrite's own answer) — neither is a true pepper.
  'sichuan peppercorns': ('spices pepper black', 'spices pepper black'),
  'pink peppercorns': ('spices pepper black', 'spices pepper black'),
  // S11: canned chipotle in adobo on sriracha (the aji-amarillo and
  // chili-garlic precedent; 'tsp' 6.5 g). The count line ("1 chipotle
  // chile in adobo sauce") gets the food only: no sourced chile weight. A
  // rank-as item reaches every line of its key, held or not, as v31's
  // 'cornichons' reaches 0218's held "cornichons plus 1 teaspoon brine": the
  // held `second_food` lines whose first food is this item (0582 Tacos al
  // Carbon, 0482 Tinga de Pollo) take the stand-in for the dish they sat on
  // and stay held — no line-level exception keeps a wrong record on them.
  // v147 (lane S): the count line weighs 15 g a chile by the makers' labels
  // and the "plus … adobo sauce" lines add the sauce, unheld (grams.dart
  // `_pieceWeights`, `_plusPartOf`).
  'canned chipotle chile in adobo sauce': (
    'canned chipotle chile in adobo sauce',
    'sauce hot chile sriracha',
  ),
  'chipotle chile in adobo sauce': (
    'canned chipotle chile in adobo sauce',
    'sauce hot chile sriracha',
  ),
  // S12: white fish fillets on Atlantic cod (the record 'cod or other thick
  // whitefish fillets' reads; both recipes' notes name cod — 0265's first,
  // 0274's second after halibut) — never the "Fish, sucker" record they sat
  // on below the gate.
  'skinless white fish fillets': ('cod', 'fish cod atlantic wild caught raw'),
  // S13: mixed fresh herbs on fresh parsley ('tbsp' 3.8 g), not the brewed
  // chamomile tea they sat on.
  'herb': ('parsley', 'parsley fresh'),
  'herbs': ('parsley', 'parsley fresh'),
  // S14 (the owner's answer): crème fraîche on Foundation 2346386 "Cream,
  // heavy" (the closer fat level; FDC has no crème fraîche — the cached
  // answer holds crème brûlée and filled cookies), weighed at heavy cream's
  // 1.01 g/mL (grams.dart).
  'creme fraiche': ('heavy cream', 'cream heavy'),
  // v38 — the v37 request groups after the owner's live step (2026-10-04:
  // 21 details and 5 searches; the request table is in docs/API.md). Each
  // check was applied to the record's REAL portions; a rule is enabled only
  // where it passed, a failed one stays dry with the portions FDC published.
  // R01 bulgur on "Bulgur, dry" (170688 SR; check passed: 'cup' 140 g —
  // 2710820 publishes a 45 g racc only):
  'medium-grind bulgur': ('medium-grind bulgur', 'bulgur dry'),
  'medium-grain bulgur': ('medium-grain bulgur', 'bulgur dry'),
  'fine-grind bulgur': ('fine-grind bulgur', 'bulgur dry'),
  // R02 powdered pectin on 168821 "Pectin, unsweetened, dry mix" (it
  // publishes only 'package (1.75 oz)' 50 g — no tsp/tbsp/cup): dry until
  // v68, as the item's stray 'sugar' density key would have weighed the
  // powder. v68 (batch M70, pF F1; the owner's Q11): enabled, the grams
  // from the Sure-Jell label (grams.dart 'fruit pectin', 'sure-jell': ⅛
  // teaspoon = 0.5 g), the longer keys beating 'sugar'.
  'low- or no-sugar-needed fruit pectin': (
    'low- or no-sugar-needed fruit pectin',
    'pectin unsweetened dry mix',
  ),
  'sure-jell for low-sugar recipes': (
    'low- or no-sugar-needed fruit pectin',
    'pectin unsweetened dry mix',
  ),
  'sure-jell for less or no sugar needed recipes': (
    'low- or no-sugar-needed fruit pectin',
    'pectin unsweetened dry mix',
  ),
  // R03 diastatic malt powder IS malted barley flour (169740 SR "Barley
  // malt flour"; check passed: 'cup' 162 g):
  'diastatic malt powder': ('diastatic malt powder', 'barley malt flour'),
  // R04 fennel fronds STAY DRY: 2709779 FNDDS "Fennel bulb, raw" publishes
  // '1 fennel bulb' 235 g and 'Quantity not specified' 25 g — no tbsp/cup:
  // 'fennel fronds': ('fennel fronds', 'fennel bulb raw'),
  // R05 jarred Morellos (167769 'cup' 168 g), enabled in v63 (M65 F5) with
  // the reader that skips a container weight: grams.dart `_fromContainers`
  // weighs "8 cups … from 4 (24-ounce) jars" by its 8 cups, not one jar.
  'jarred morello cherries': (
    'dried sour cherries',
    'cherries sour canned water pack drained',
  ),
  // R06 xanthan gum (v147, lane G): its own cached answer's SR 169045
  // "Gums, seed gums (includes locust bean, guar)", a flagged stand-in by
  // class ([approximationRecords]), weighed at the labels' tablespoon
  // (grams.dart) — was FNDDS "Chewing gum" (0819|2):
  'xanthan gum': ('xanthan gum', 'gums seed gums includes locust bean guar'),
  // R07 (169415 SR, ranked 0.70; check passed: 'cup' 118 g):
  'roasted with salt pepitas': (
    'without salt pumpkin seeds or sunflower seeds',
    'seeds pumpkin and squash seed kernels roasted with salt added',
  ),
  // R08 Oreos (172718 SR, ranked 0.72 in the cached 'creme fraiche' answer;
  // check passed: '3 cookie' 36 g, 12 g a cookie — read through the piece
  // table's 'oreo cookies', grams.dart, as the finder reads one item only):
  'oreo cookies': (
    'creme fraiche',
    'cookies chocolate sandwich with creme filling regular',
  ),
  // R09 count lines on their SR/FNDDS record for its piece/leaf portion
  // (each key moves every line whose normalized item it is — 'turnip' is
  // the one count line; the library's "turnips" weight lines normalize to
  // 'turnips' and stay on 2747674, measured on snapshot 16). Turnip
  // (2709809 FNDDS "Turnip, raw" — it ties SR 170465 and leads the answer;
  // check passed: '1 whole' 120 g); romaine leaves (169247 SR; check
  // passed: 'leaf inner' 6 g, 'leaf outer' 28 g). STAY DRY: parsnips
  // (170417 publishes 'cup slices' 133 g only — no piece) and kiwis
  // (2709239 publishes '1 fruit' 75 g, '1 cup', '1 slice' — no 'large' for
  // "2 large kiwis"). "12 leaves red or green leaf lettuce" stays unwired
  // (168431 ranks 0.97 behind 2346390 under every set and was not fetched).
  // v147: the parsnips and the lettuce leaves weigh by `_pieceWeights`
  // (grams.dart), on the record they had.
  // 'parsnips': ('parsnips', 'parsnips raw'),
  // v122 (M109 R1): the count line reads the weighed lines' 'turnips'
  // answer under their words, so both spellings of the key 'turnip' land
  // Foundation 2747674 "Turnips, raw" (was 2709809 FNDDS "Turnip, raw" by
  // ('turnip', 'turnips raw')); its 120 g is the piece table's cross-record
  // 'turnip' row (grams.dart).
  'turnip': ('turnips', 'turnips'),
  'romaine lettuce leaves': (
    'romaine lettuce leaves',
    'lettuce cos or romaine raw',
  ),
  // 'kiwis': ('kiwis', 'kiwi fruit raw'),
  // R10 malted milk powder (v147, lane G): SR 173220 "Beverages, Malted
  // drink mix, natural, powder, dairy based." in the cached 'diastatic malt
  // powder' answer, weighed at Carnation's label (grams.dart) — was the
  // PREPARED chocolate drink 174867 (1150|2):
  'malted milk powder': (
    'diastatic malt powder',
    'beverages malted drink mix natural powder dairy based',
  ),
  // R11 nori / gim (v147, lane G): FNDDS 2709988 "Seaweed, dried", the
  // kombu line's record, in the cached 'dried ancho chiles' answer; a
  // sheet at the labels' 2.5 g (grams.dart) — 0061|1, 1094|0, unmatched:
  'nori': ('dried ancho chiles', 'seaweed dried'),
  'gim': ('dried ancho chiles', 'seaweed dried'),
  // R12 frisée on SR "Endive, raw" (search "endive raw" → 168412, its only
  // candidate; check passed: '½ cup, chopped' 25 g; the head line reads its
  // printed 6 ounces):
  'frisee': ('endive raw', 'endive raw'),
  // R13 cremini (search "mushrooms brown italian crimini raw" → 168434 SR
  // leads; check passed: 'piece whole' 20 g, read through the piece table's
  // 'cremini mushroom', grams.dart; the key moves all 19 cremini lines of
  // the library — 18 weight lines keep their grams):
  'cremini mushrooms': (
    'mushrooms brown italian crimini raw',
    'mushrooms brown italian crimini raw',
  ),
  // R14 ya cai, FLAGGED (sweetened; 169891 SR "Cabbage, mustard, salted";
  // check passed: 'cup' 128 g):
  'ya cai': ('salt', 'cabbage mustard salted'),
  // v39 (D1, the owner's ruling Q8, 2026-10-05): a can of coconut milk is
  // the canned cooking product, SR 170173 "Nuts, coconut milk, canned
  // (liquid expressed from grated meat and water)" (197 kcal; cup 226 g),
  // never FNDDS 2705413 "Coconut milk", the 31 kcal drink every one of these
  // lines sat on. 170173 leads the cached 'canned coconut milk' answer.
  // "regular or light" reads regular (no light canned record is cached).
  'coconut milk': (
    'canned coconut milk',
    'nuts coconut milk canned liquid expressed from grated meat and water',
  ),
  'unsweetened coconut milk': (
    'canned coconut milk',
    'nuts coconut milk canned liquid expressed from grated meat and water',
  ),
  'regular or light coconut milk': (
    'canned coconut milk',
    'nuts coconut milk canned liquid expressed from grated meat and water',
  ),
  // v40 (E2, plan Y2b — the live step's request 10): clams bought in the
  // shell by weight on SR 174214 "Mollusks, clam, mixed species, raw", the
  // record that publishes their shell yield ("lb (with shell), yield after
  // shell removed" 68 g; grams.dart `_shellYield`) — never FNDDS 2706338
  // "Clams, raw" (no shell portion), where all six sat held `in_shell`.
  // 174214 is a candidate of the cached 'littleneck clams' answer.
  'littleneck clams': ('littleneck clams', 'mollusks clam mixed species raw'),
  'littleneck or cherrystone clams': (
    'littleneck clams',
    'mollusks clam mixed species raw',
  ),
  'littleneck or manila clams': (
    'littleneck clams',
    'mollusks clam mixed species raw',
  ),
  'medium-size hard-shell clams': (
    'littleneck clams',
    'mollusks clam mixed species raw',
  ),
  // v44 (S5 a, p2_spend §3): section lines reading a cached answer — the
  // stand-in extensions of shipped groups under the record's words (port
  // and tawny port on Q7's ruby port, salt-cured olives on Q7's olives, the
  // star anise pods whose unit leaked into the item, the "green Thai,
  // serrano, or jalapeño" fragment on J6's 'thai'; flagged), and "read"
  // items ranked under their OWN words over a named cached answer.
  // One-word items read their rewrite target's answer under its words (M2:
  // a one-word rewrite key is a [leftAlternative] food noun).
  'shiitake': ('shiitake mushrooms', 'shiitake mushrooms'),
  'jalapenos': ('jalapeno chiles', 'jalapeno chiles'),
  'tawny port': ('sherry', 'wine dessert sweet'),
  'port': ('sherry', 'wine dessert sweet'),
  'lemon grass': ('lemon grass stalks', 'lemon grass stalks'),
  'salt-cured black olives': ('oil-cured black olives', 'olives black'),
  'pods star anise': ('star anise pods', 'spices anise seed'),
  'green thai': ('jarred hot cherry peppers', 'jarred hot cherry peppers'),
  'vegan mayonnaise': ('mayonnaise', 'vegan mayonnaise'),
  'pepitas': ('roasted with salt pepitas', 'pepitas'),
  'raw sunflower seeds': (
    'without salt pumpkin seeds or sunflower seeds',
    'raw sunflower seeds',
  ),
  'toasted sesame seeds': ('sesame seeds', 'toasted sesame seeds'),
  'white or cremini mushrooms': (
    'cremini or white mushrooms',
    'white or cremini mushrooms',
  ),
  // v44 (S6 a): the leaked "fluid ounce(s)" unit (the v31 champagne
  // precedent above): the schnapps' shipped rank-as; sparkling wine on the
  // champagne stand-in (S5 a: Mimosa, Bellini).
  'fluid ounce peach schnapps': ('kirsch', 'liqueur'),
  'fluid ounces sparkling wine': ('dry white wine', 'wine white'),
  // M1–M3 STAY WITH A PERSON — FDC has no record: "candied ginger" answered
  // tea, pickled and raw ginger, ground ginger, ginger ale (no candied or
  // crystallized ginger; never the raw root) — v76 (M79, Q9 (a)): its
  // cached answer also holds SR 167781 "Candied fruit" (index 22), the
  // stand-in by class 'crystallized ginger' now ranks as (below, flagged);
  // "freekeh" answered nothing;
  // "farro" answered only 2710828 "Farro, pearled, dry, raw" (a 45 g racc,
  // no cup) — not WHOLE farro, so the v21 'whole farro' entry above is
  // unchanged (the owner's label figure, Bob's Red Mill, is the way on).
  // v45 (option A spent, 2026-10-06 — p2_spend §4's checks): each line
  // reads its OWN cached answer (snapshot 20) under the words of the record
  // the check names; the ranker's own top under the line's words is never
  // asked. A6: the cola soft drink (FNDDS 2710541, not the Minute Maid
  // lemonade 171884 the brand word leads); A5: imitation sour cream (FNDDS
  // 2705617, flagged in [approximationRecords] — not the dairy fat-free
  // 173444); A1: the coconut-milk yogurt (FNDDS 2707569, not the dairy
  // 2259793). The corpus prints one line of each.
  'coca-cola': ('coca-cola', 'soft drink cola'),
  'dairy-free sour cream': ('dairy-free sour cream', 'sour cream imitation'),
  'unsweetened plain coconut milk yogurt': (
    'unsweetened plain coconut milk yogurt',
    'yogurt coconut milk',
  ),
  // v46 (option A part 2 — the owner's 2026-10-07 rulings on the answers
  // that failed their checks; zero requests): FLAGGED stand-ins on a cached
  // answer ([approximationRecords]), each ranked where that answer's own
  // main lines land it. A2: FDC has no mascarpone (the cached 'mascarpone
  // cheese' answer is 25 unrelated cheeses, 'mascarpone' answered nothing)
  // → Foundation 2346386 "Cream, heavy", as S14's crème fraîche above (all
  // three lines print a weight); A3: potato starch (answered gluten-free
  // breads only) → SR 169698 "Cornstarch"; A4: brown rice flour (withheld,
  // never asked) → 790214 "Flour, rice, white, unenriched", the plan's own
  // fallback — under 'white rice flour', as the record's own words tie it
  // with 169714 at 1.0. One-word 'mascarpone' is a rank-as key (as 'port'
  // is): M2 keeps one-word REWRITE keys only off the food nouns.
  'mascarpone cheese': ('heavy cream', 'cream heavy'),
  'mascarpone': ('heavy cream', 'cream heavy'),
  'potato starch': ('cornstarch', 'cornstarch'),
  'brown rice flour': ('white rice flour', 'white rice flour'),
  // v49 (M47 Q15 i): jarred hot cherry peppers ARE pickled — the line read
  // its own answer's raw "Peppers, hot, raw" (0.518, Na 1.7 mg); the
  // cached 'pickled hot cherry peppers' answer leads with FNDDS 2710095
  // "Peppers, hot, pickled" under its own words (pasta-frittata|3; not
  // flagged). A rank-as, not a rewrite: the phrase is the cached answer
  // the Thai chiles read, and a "Search live" on their rows asks
  // searchQueryFor(normalizeItem(candidates_query)) — as a rewrite key it
  // would re-ask the pickled answer (closer round 1, D3). The Thai chiles'
  // raw hot pepper (a rank-as key is never a rewrite target, M2) — the
  // same answer under the same words, so the same
  // landing. Q15 ii: herbes de
  // Provence (4 lines held `no_nutrients` on a dry bean, 747432 at 0.045)
  // on "Spices, thyme, dried" 170938, flagged — the blend is mostly dried
  // herbs and FDC publishes no blend. Q15 iii: frozen raspberries on FNDDS
  // 2709282 "Raspberries, frozen" (second in the cached 'raspberries'
  // answer; the food itself, unflagged). Q26: FDC has no halloumi (the
  // cached 'halloumi cheese' answer holds Monterey, paneer, spreads and
  // sandwiches) → its own top, FNDDS 2705720 "Cheese, Monterey", flagged —
  // the v46 A2 mascarpone ruling; the one-word 'halloumi' too.
  'jarred hot cherry peppers': (
    'pickled hot cherry peppers',
    'pickled hot cherry peppers',
  ),
  // v152 (lane h): jarred (brined) banana peppers read the same pickled
  // answer, FNDDS 2710095 "Peppers, hot, pickled" (1084|6; they counted raw
  // SR 169394, 13 mg sodium), flagged as pepperoncini is
  // ([approximationRecords]). Reach: 1 row.
  'jarred banana peppers': (
    'pickled hot cherry peppers',
    'pickled hot cherry peppers',
  ),
  'thai chile': ('jarred hot cherry peppers', 'jarred hot cherry peppers'),
  'thai chiles': ('jarred hot cherry peppers', 'jarred hot cherry peppers'),
  'green or red thai chiles': (
    'jarred hot cherry peppers',
    'jarred hot cherry peppers',
  ),
  'red thai chile': ('jarred hot cherry peppers', 'jarred hot cherry peppers'),
  'herbes de provence': ('dried thyme', 'spices thyme dried'),
  'frozen raspberries': ('raspberries', 'raspberries frozen'),
  // v71 (M73, critic F7, L221) [re-point → `alternative`]: the panna cotta's
  // amount-less "Fresh raspberries and/or blackberries" sat on FNDDS 2707997
  // "Pie, berry" (0, a wrong food at 0 g) — the cached 'raspberries' answer's
  // raw records (2709281 / 2346410 / 167755), the first named fruit.
  'raspberries and or blackberries': ('raspberries', 'raspberries raw'),
  'halloumi cheese': ('halloumi cheese', 'cheese monterey'),
  'halloumi': ('halloumi cheese', 'cheese monterey'),
  // v49 (M47 Q15 iv, the owner's 2026-10-07 ruling): the pasta e fagioli
  // line's own answer ranks the Foundation spaghetti record 2758998 (no
  // energy; its nutrient sibling) at 0.0125 under the line's words; the
  // same cached answer holds SR 169736 "Pasta, dry, enriched" (sixth) —
  // read under the record's own words, as the shape rewrites above land
  // 'ditalini' (the food itself, not flagged).
  'pasta such as ditalini': ('pasta such as ditalini', 'pasta dry enriched'),
  // v54 (batch M56, prep48 design_v2 §2 R1; the owner's 2026-10-08
  // decisions Q1 (a), Q2 (i) and Q5 (a) under the standing authorization):
  // meat at its own animal, cut and fat level — each target the named
  // cached answer's top under these words on snapshot 23, unflagged (the
  // line's own cut; brisket's printed ¼-inch cap says so in its basis,
  // [trimStandInFlagOf]). R1a: a top loin roast IS a strip roast (0221's
  // note; the title is Beef) — Foundation 2727572 "Beef, short loin (NY
  // strip steak), raw", the record the library's 'strip steaks' lines read
  // (it led with PORK 168314). R1c: boneless strip steaks on the same
  // whole-steak record (they read the Foundation LEAN-ONLY 746759 by its
  // +0.1 data-type bonus); before R2, which would move them to 173072.
  'boneless top loin roast': (
    'strip steaks',
    'beef short loin ny strip steak raw',
  ),
  'boneless strip steak': (
    'strip steaks',
    'beef short loin ny strip steak raw',
  ),
  'boneless strip steaks': (
    'strip steaks',
    'beef short loin ny strip steak raw',
  ),
  // R1b: the blade steak is beef in both recipes (the Thai stir-fry's
  // title; the chili's "We started with the beef") — 168707, the top blade
  // record carbonnade's line lands (they read PORK 167849).
  'blade steak': (
    'blade steak',
    'beef shoulder top blade steak boneless separable lean and fat trimmed '
        'to 0 fat choice raw',
  ),
  'blade steaks': (
    'blade steaks',
    'beef shoulder top blade steak boneless separable lean and fat trimmed '
        'to 0 fat choice raw',
  ),
  // R1d: FNDDS 2705851 "Beef, brisket" is a COOKED record ("1 oz yields
  // 20 g") counted on raw weights; every line is a flat cut → the raw flat
  // at 0" (R1d's default when no depth is printed, design Q2 (i); USDA
  // publishes the flat at 0" and 1/8").
  'beef brisket': (
    'beef brisket',
    'beef brisket flat half boneless separable lean and fat trimmed to 0 '
        'fat choice raw',
  ),
  // R1e (Q5 a): the center LOIN on Foundation 2646168 "Pork, loin,
  // boneless, raw" (they read SR 167889, the center RIB); all three read
  // the first key's answer (the third's own holds neither 2646168 nor
  // 168286 — only center-RIB records).
  'boneless center-cut pork loin roast': (
    'boneless center-cut pork loin roast',
    'pork loin boneless raw',
  ),
  'center-cut boneless pork loin roast': (
    'boneless center-cut pork loin roast',
    'pork loin boneless raw',
  ),
  'boneless center loin pork roast': (
    'boneless center-cut pork loin roast',
    'pork loin boneless raw',
  ),
  // v63 (batch M65, prep49 design_v2 §2 M65; zero requests). F7: the
  // library's one kombu line ("1 (4-inch) square piece kombu", nikujaga,
  // strained out at 0 g) showed "Cereal, oat squares" (0.1317) — the cached
  // 'dried mint' answer holds FNDDS 2709988 "Seaweed, dried" (0.99 under
  // these words; the ciabatta precedent reads another query's answer),
  // flagged: FNDDS's seaweed is not kelp-specific. F2 (the owner's Q14):
  // FDC holds no ricotta salata in the three data types (its own answer:
  // fresh ricottas only, 746766 at 0.195, below the gate) → SR 173420
  // "Cheese, feta", a flagged stand-in by class (salted, firm, crumbled);
  // its sodium and fat say so ([trimStandInFlagOf]).
  'square piece kombu': ('dried mint', 'seaweed dried'),
  'ricotta salata': ('feta cheese', 'cheese feta'),
  // v68 (batch M70, prep49 design_v2 §2 M70; zero requests). pF L1: yuca IS
  // cassava — the line's own answer ('yuca roots') led with LEEKS 2727584
  // (0.478, `no_nutrients`); the cached 'cassava raw' answer's one
  // candidate, SR 169985 "Cassava, raw" (its detail cached), unflagged.
  'yuca roots': ('cassava raw', 'cassava raw'),
  // Q13 G2: the Giblet Pan Gravy's "Reserved turkey giblets, …" (0154 §0),
  // matched only where its steps stir them back (engine
  // `hostWeighedGiblets`; any other reserved part stays the 0 g rule row):
  // SR 171083 "Turkey, whole, giblets, raw", a hit in the cached 'giblet
  // pan gravy' answer, priced on the hit (no detail is asked: a reserved
  // line buys no refuse).
  'reserved turkey giblets': ('giblet pan gravy', 'turkey whole giblets raw'),
  // pF F3: a Parmesan rind is the cheese — its own answer led with FNDDS
  // 2747676 "Watermelon, seedless, rind only, raw" (0.377: the head 'rind'
  // dominates); the same answer holds SR 170848 "Cheese, parmesan, hard"
  // (index 2, its detail cached). The steps discard it (engine
  // `_wholePieceHeads`): 0 g, counted.
  'parmesan cheese rind': ('parmesan cheese rind', 'cheese parmesan hard'),
  // v87 (batch M85, prep51 design_v2 §2 M85; zero requests; a record
  // choice, ALONE): grated Parmesan is the BLOCK grated by hand — the lines
  // print a block's weight ("1 ounce Parmesan cheese, grated (½ cup)", the
  // figure grams.dart `_printedHardCheese` weighs every volume by), so the
  // record is SR 170848 "Cheese, parmesan, hard" (392 kcal, 3.22 g
  // carbohydrate, 1,175 mg sodium), not Foundation 325036 "Cheese, parmesan,
  // grated" (421, 12.4 g, 1,750 mg), the RETAIL grated product the answer's
  // own words led to. 170848 is index 2 of the cached 'parmesan cheese'
  // answer (its detail cached); unflagged (it is the food). The accepted
  // Asiago approximation follows it ("as Parmesan"; [approximationRecords]):
  // its rewrite onto this answer became a rank-as read of it — a rank-as
  // key is never a rewrite target (M2, the v49 Thai chiles). [re-point →
  // `item`]
  'parmesan cheese': ('parmesan cheese', 'cheese parmesan hard'),
  'parmesan': ('parmesan cheese', 'cheese parmesan hard'),
  'asiago cheese': ('parmesan cheese', 'cheese parmesan hard'),
  // pF F6 (the owner's Q11: a label weighs a printed count, the composition
  // stays SR's): Hershey's Kisses ARE milk chocolate — the line's own
  // answer holds no milk-chocolate record (PAYDAY 170680 at 0 led); the
  // cached 'milk chocolate candy' answer's top, SR 167587 "Candies, milk
  // chocolate" (its detail cached), weighed by the label's piece (grams.dart
  // 'hershey s kisses').
  'hershey s kisses': ('milk chocolate candy', 'candies milk chocolate'),
  // v70 (batch M72, prep50 design_v2 §2 M72, pA R2; zero requests): cooked
  // white rice is FNDDS's plain cooked record — the line's own answer led
  // with 2708422 "Rice, white, cooked, glutinous" (0.6775), a variety the
  // line never prints; the same answer holds FNDDS 2708408 "Rice, white,
  // cooked, no added fat" (index 3, its detail cached: '1 cup, cooked'
  // 158 g). Unflagged (the record IS the food).
  'cold cooked white rice': (
    'cold cooked white rice',
    'rice white cooked no added fat',
  ),
  // v73 (batch M76, prep50 design_v2 §2 M76, the owner's Q4 (a); pD C2):
  // FDC holds no kasseri (its own answer: processed cheese food,
  // cream-cheese spreads, Monterey 2705720 at 0.465, below the gate) → SR
  // 170850 "Cheese, provolone", the top of the cached 'provolone cheese'
  // answer (its detail cached), the larger part of pastitsio's own printed
  // substitute (3 oz provolone with 1½ oz Pecorino Romano for 4 oz
  // kasseri); flagged ([approximationRecords], engine
  // `trimStandInFlagOf`). [re-point → `item`]
  'kasseri cheese': ('provolone cheese', 'cheese provolone'),
  // v76 (batch M79, prep50 design_v2 §2 M79, the orchestrator's Q9 (a) at
  // the planner's option A; L50 #1, #8): FDC holds no crystallized ginger —
  // the line's own answer leads with the raw root 169231 at 0.462, below the
  // gate; SR 167781 "Candied fruit" (its detail read at L50, no portion)
  // sits in the cached 'candied ginger' answer (index 22), never in the
  // line's own. A stand-in by class, flagged ([approximationRecords],
  // engine `trimStandInFlagOf`), weighed at a Branded label's ¼ cup (grams
  // `_densities`). Candied peel (Q9 (b)) is HELD: no printed volume of the
  // candied product. [re-point → `item`]
  'crystallized ginger': ('candied ginger', 'candied fruit'),
  // v76 (batch M79, prep50 design_v2 §2 M79, the orchestrator's Q10 (b′);
  // L50 #6): both rack lines (0228, 0622) — whose prep notes prefer
  // domestic lamb — read the cached 'lamb rib separable lean and fat choice
  // raw' answer (174321 ¼" HIT, 174377 ⅛" DETAIL, 172493 lean-only HIT): the
  // rank lands on 174321 (the depths are no words; FDC's order breaks the
  // tie) and engine `trimDepthRecords`' appended "trimmed" entry moves the
  // ⅛-inch 174377 first, its dry-heat pair read by engine `dryHeatKept`.
  // Their own 'racks of lamb' answer holds only imported racks (NZ 172641
  // first). [re-point → `item`]
  'racks of lamb': (
    'lamb rib separable lean and fat choice raw',
    'lamb rib separable lean and fat choice raw',
  ),
  // v93 (batch M91, prep51 design_v2 §1 Q7 (i) option (a), ruled by the
  // owner 2026-10-29; pE E2a): FDC holds no doubanjiang — the lines' own
  // answers (both spellings) hold chili stews and FNDDS 2710309 "Bean paste,
  // sweetened", no miso, and land SR 172110 "Chili with beans, microwavable
  // bowls" below the gate. A stand-in by class (a fermented bean paste;
  // mapo tofu's prep notes: "also known as doubanjiang or toban djan") on
  // the shipped doenjang form (S3): the cached 'white miso' answer (SR
  // 172442 "Miso" at index 1, its detail cached) ranked under 'miso';
  // flagged ([approximationRecords]). [re-point → `item`]
  'asian broad bean chili paste': ('white miso', 'miso'),
  'asian broad-bean chili paste': ('white miso', 'miso'),
  // v147 (lane M1): the line's own 'cornflakes' answer is empty; FNDDS
  // 2708453 "Cereal, corn flakes, plain" sits in the cached 'flake sea
  // salt' answer (its detail cached: '1 cup' 30 g). The record IS the
  // food, unflagged. Reach: 1 library line (crispy-pan-fried-pork-chops|4,
  // a coat layer of its breading). [re-point → `item`]
  'cornflakes': ('flake sea salt', 'cereal corn flakes plain'),
  // v147 (lane M2): FDC holds no ajwain (its answer is empty); pakoras'
  // prep note prints the substitute, "If ajwain is unavailable, substitute
  // dried thyme" — the kasseri "recipe's own substitute" form on the
  // herbes de provence entry's record (SR 170938), flagged
  // ([approximationRecords]). Reach: 2 library lines (1137|6, 1139|8 — by
  // the key alone: 1139's note calls the seed thyme-like and lets a cook
  // leave it out). [re-point → `item`]
  'ajwain': ('dried thyme', 'spices thyme dried'),
  // v147 (lane M6): mousse cake's amount-less "Shaved chocolate or cocoa
  // powder, for serving (optional)" sat on an instant decaf coffee (0, its
  // own answer holds only coffees) — the first food, SR 170271 "Chocolate,
  // dark, 45- 59% cacao solids", in the cached 'dark chocolate' answer the
  // library's dark chocolate lines read; still 0 g (no amount). Reach: 1
  // library line (0903|17). [re-point → `alternative`]
  'chocolate or cocoa powder': ('dark chocolate', 'dark chocolate'),
  // v148 (lane R1): plain "beef broth" sat on SR 172889 "Soup, beef broth,
  // less/reduced sodium, ready to serve" (225 mg sodium) — the regular SR
  // 171538 "Soup, beef broth or bouillon canned, ready-to-serve" (372 mg),
  // in the line's own cached answer, as plain chicken broth reads the
  // regular 174536. A printed "low-sodium beef broth" is another item and
  // stays. Reach: the 30 library rows of the key (16,403.4 g), each
  // weighed as before (density). [re-point → `item`]
  'beef broth': (
    'beef broth',
    'soup beef broth or bouillon canned ready-to-serve',
  ),
  // v148: "1 cup katsuobushi (bonito flakes)" (1172|2) had no food; its own
  // answer is empty. SR 175156 "Fish, tuna, fresh, skipjack, raw" is the fish
  // it is shaved from, in the cached 'tuna raw' answer; the line counts 0 g
  // (strained out, [_strainedHeads]). Reach: 1 library line.
  // [re-point → `item`]
  'katsuobushi': ('tuna raw', 'fish tuna fresh skipjack raw'),
  // v148: "¼ cup chunky peanut butter" (0519|2, 1192 gado-gado|5) sat on SR
  // 172460 "… vitamin and mineral fortified" (17.5 mg iron a 100 g) — FNDDS
  // 2707537 "Peanut butter" (1.74 mg), which the extra-crunchy jar (0823|7)
  // reads, in its cached answer. [re-point → `item`]
  'chunky peanut butter': ('extra-crunchy peanut butter', 'peanut butter'),
  // v148: "3 ounces low-fat mozzarella cheese" (0416|10) sat on SR 167735
  // "Cheese, mozzarella, low sodium" (16 mg sodium a 100 g); FDC holds no
  // low-fat one, and SR 170847 "Cheese, mozzarella, part skim milk" (619 mg,
  // 15.9 g fat against that record's 17.1) is the nearest, in the cached
  // 'part-skim mozzarella cheese' answer. Reach: 1 library line.
  // [re-point → `item`]
  'low-fat mozzarella cheese': (
    'part-skim mozzarella cheese',
    'cheese mozzarella part skim milk',
  ),
  // v148 (lane R3): "¾ cup skim milk plus 2 additional tablespoons" (0394|1)
  // sat on SR 170887 "Yogurt, plain, skim milk" — FNDDS 2705388 "Milk, fat
  // free (skim)" in the line's own cached answer. Reach: 1 library line;
  // its ¾ cup + 2 tablespoons now read the record's '1 cup' 244 g, 213.5 g.
  // [re-point → `item`]
  'skim milk': ('skim milk', 'milk fat free skim'),
  // v148 (lane R4): "2 (1½- to 1¾-pound) boneless shell sirloin steaks"
  // (0587 New Mexican chile rub |5) sat on SR 174707, the top sirloin CAP;
  // shell sirloin is the top sirloin butt (the recipe's prep note) —
  // Foundation 2727574 "Beef, top sirloin steak, raw" in the line's own
  // cached answer, ranked as the other shell-sirloin line (0190|1) is.
  // Reach: 1 library line (the same weight, 1,474.2 g).
  // [re-point → `item`]
  'boneless shell sirloin steaks': (
    'boneless shell sirloin steaks',
    'beef top sirloin steak raw',
  ),
  // v150 (lane R2): "2 pounds boneless beef steaks" (0186|0) sat on flank
  // 2646175, the cut its prep note says to avoid; the note's first cut,
  // strip — Foundation 2727572 "Beef, short loin (NY strip steak), raw",
  // the cached 'strip steaks' answer's top. One of the five cuts the note
  // allows: flagged ([approximationRecords]). Reach: 1 library line.
  'boneless beef steaks': (
    'strip steaks',
    'beef short loin ny strip steak raw',
  ),
  // v150 (lane R3): "8 ounces 50 percent light cheddar cheese" (0302|8) sat
  // on the full-fat Foundation 328637 — FNDDS 2705710 "Cheese, Cheddar,
  // reduced fat", in the line's own cached answer. Reach: 1 library line.
  '50 percent light cheddar cheese': (
    '50 percent light cheddar cheese',
    'cheese cheddar reduced fat',
  ),
  // v150 (lane R4): "½ cup channa dal (yellow split peas)" (0567|18), a dry
  // pulse the curry simmers until tender, sat on FNDDS 2707427 "Dal", a
  // cooked, salted dish — SR 172428 "Peas, green, split, mature seeds, raw"
  // (cup 196 g) in the cached 'green split peas' answer; green for yellow,
  // flagged ([approximationRecords]). Reach: 1 library line.
  'channa dal': ('green split peas', 'peas green split mature seeds raw'),
  // v150, v151: mozzarella sat on FNDDS 2705722 "Cheese, Mozzarella, NFS",
  // whose figures are part-skim 2705723's. A FRESH one counts on SR 170845
  // "Cheese, mozzarella, whole milk"; every other on SR 170846 "Cheese,
  // mozzarella, whole milk, low moisture", the cheese the book's notes ask
  // for ("be sure to use low-moisture, shrink-wrapped mozzarella", 0399;
  // "Use a block cheese, not fresh mozzarella", 0389; 0383), each in the
  // key's own cached answer. 'low-fat mozzarella cheese' stays on part-skim
  // 170847. Reach: 5 fresh rows, 18 others, each weighed as before.
  'fresh mozzarella cheese': (
    'mozzarella cheese',
    'cheese mozzarella whole milk',
  ),
  'fresh whole-milk mozzarella cheese': (
    'whole-milk mozzarella cheese',
    'cheese mozzarella whole milk',
  ),
  'mozzarella': ('mozzarella', 'cheese mozzarella whole milk low moisture'),
  'mozzarella cheese': (
    'mozzarella cheese',
    'cheese mozzarella whole milk low moisture',
  ),
  'whole milk mozzarella cheese': (
    'whole milk mozzarella cheese',
    'cheese mozzarella whole milk low moisture',
  ),
  'whole-milk mozzarella': (
    'whole-milk mozzarella',
    'cheese mozzarella whole milk low moisture',
  ),
  'whole-milk mozzarella cheese': (
    'whole-milk mozzarella cheese',
    'cheese mozzarella whole milk low moisture',
  ),
  // v150 (lane R6): the home-fried shells (0478|15; the subsection fries
  // corn tortillas and adds no salt) on SR 175067 "Taco shells, baked,
  // without added salt", not the salted 172800 — in the line's own cached
  // answer; each weighs its 'medium (approx 5" dia)' 13 g (was 172800's
  // 'shell' 12.9 g). Reach: 1 library line.
  'home-fried taco shells': (
    'home-fried taco shells',
    'taco shells baked without added salt',
  ),
  // v151 (lane a1): the library's goat cheese is the fresh log ("creamy
  // cheese rounds", 0041; crumbled, 0337, 1177), not FNDDS 2705716 "Cheese,
  // goat", whose figures are the semisoft 173433's — SR 173435 "Cheese,
  // goat, soft type" of the key's own cached answer. Reach: 3 library rows,
  // each weighed as before.
  'goat cheese': ('goat cheese', 'cheese goat soft type'),
  // v151 (lane c): a bittersweet bar — named alone or FIRST — is SR 170272
  // "Chocolate, dark, 60-69% cacao solids", in the cached 'dark chocolate'
  // answer: the book's bittersweet, wherever it prints one, is 60 % cacao
  // (Ghirardelli 60% Cacao Bittersweet; 0932's "about 60 percent", 0930's
  // "60 percent bittersweet"). Semisweet named first or alone, and "dark
  // chocolate", stay on SR 170271 (45-59 %); semisweet-first keeps its old
  // answer and words. No library line prints its own percentage. Reach: the
  // 44 library bittersweet lines; 40 move, 4 semisweet-first stay.
  'bittersweet chocolate': (
    'dark chocolate',
    'chocolate dark 60-69% cacao solids',
  ),
  'bittersweet or dark chocolate': (
    'dark chocolate',
    'chocolate dark 60-69% cacao solids',
  ),
  'bittersweet': ('dark chocolate', 'chocolate dark 60-69% cacao solids'),
  'dark or bittersweet chocolate': (
    'dark or dark chocolate',
    'dark or dark chocolate',
  ),
};

/// v49 (M47 Q23 (a)): items FDC holds no record of in the three datasets it
/// searches — every cached answer read (prep47 P6 §6a/§6c): curry dishes,
/// "Curry sauce" and curry powder for the pastes, bay leaf and poultry
/// seasoning for Old Bay. Each lands `no_match` with NO record shown, never
/// its answer's top below the gate ("Beef curry" 2706388, "Spices, poultry
/// seasoning" 171331), and the compute sends no search for it: a VETO LIST
/// keyed on the normalized item.
const Set<String> noFdcRecordItems = {
  'red curry paste',
  'thai red curry paste',
  'old bay seasoning',
  // v147 (lane M5): items whose cached answers (each read) hold no right
  // food — they sat on a wrong one: ground sumac on "Flaxseed, ground"
  // (1070|17), biber salçası on "Sausage, Italian, pork, mild, raw"
  // (1111|9), candied cherries on "Candies, TWIZZLERS CHERRY BITES"
  // (1163|12), ground espresso beans on "Fast foods, nachos, …" (0905|1),
  // shrimp paste on "Shrimp, NFS" (1193|3). Normalized items, as the
  // corpus prints them (this set does not singularize).
  'ground sumac',
  'mild biber salcas',
  'candied cherries',
  'ground espresso beans',
  'shrimp paste',
};

/// The (rank words, cached answer) a rank-as item reads ([_rankAs]), in
/// `lineSearchFor`'s shape; null for any other item.
({String query, String answer})? rankAsFor(String normalizedItem) {
  final entry = _rankAs[normalizedItem];
  return entry == null ? null : (query: entry.$2, answer: entry.$1);
}

/// v156: the table entry whose key stands INSIDE [name], a name that is no key
/// itself: the largest key whose words all stand in the name, when every other
/// word only describes or is already said by the entry's target ("dried
/// cavatappi pasta" is 'cavatappi', whose target says dry and pasta). Null
/// when two largest keys answer differently, when the name joins foods, or
/// when it holds a product's own prep word ([_formPhrases]). Read only for a
/// line in doubt (engine `_keySearchOf`).
({String query, String answer})? tableKeyIn(String name) {
  if (_queryRewrites.containsKey(name) ||
      _rankAs.containsKey(name) ||
      _joinedName.hasMatch(name) ||
      _formPhrases.any(name.contains)) {
    return null;
  }
  final words = name.split(' ');
  final set = {...words.map(_setWord)};
  final rest = {
    for (final word in words)
      if (!_stopWords.contains(word) &&
          !_prepWords.contains(word) &&
          !_qualifierWords.contains(word) &&
          !_describes(word))
        _setWord(word),
  };
  var size = 0;
  final found = <({String query, String answer})>{};
  for (final (key, search) in _keySets) {
    if (key.length < size ||
        !set.containsAll(key) ||
        !rest
            .difference(key)
            .every(search.query.split(' ').map(_setWord).contains)) {
      continue;
    }
    if (key.length > size) {
      size = key.length;
      found.clear();
    }
    found.add(search);
  }
  return found.length == 1 ? found.single : null;
}

/// Every table key as the set of its words, with the search it names.
final List<(Set<String>, ({String query, String answer}))> _keySets = [
  for (final MapEntry(:key, :value) in _queryRewrites.entries)
    if (!_joinedKey.hasMatch(key))
      ({...key.split(' ').map(_setWord)}, (query: value, answer: value)),
  for (final MapEntry(:key, :value) in _rankAs.entries)
    if (!_joinedKey.hasMatch(key))
      ({...key.split(' ').map(_setWord)}, (query: value.$2, answer: value.$1)),
];

/// A word as [tableKeyIn] compares it: number apart, and "dried" as FDC's
/// "dry".
String _setWord(String word) => word == 'dried' ? 'dry' : _keyWord(word);

final RegExp _joinedKey = RegExp(r'\b(?:or|and)\b');
final RegExp _joinedName = RegExp(r'\b(?:or|and|with|without|in)\b');

/// The rank-as items ([_rankAs]), for the tests.
@visibleForTesting
Iterable<String> get rankAsKeys => _rankAs.keys;

/// The first alternative of an "A or B" item (the second when A is a
/// [_standIns] substitute), searched alone in place of the whole phrase —
/// whose extra words empty FDC's strict search and pull the ranker's
/// coverage down ("brandy or dry sherry" matched Brandy at 0.10, "madeira
/// or dry sherry" matched dry lentils). Null when the item should be
/// searched as written.
///
/// Narrow on purpose: A must already be a known query — [isCached] (a stored
/// FDC answer) or a rewrite phrase. And a one-word A before a longer B is
/// usually an adjective sharing B's noun ("green or brown lentils", "chicken or
/// vegetable broth", "light or dark brown sugar": 'chicken', 'dark' and
/// 'light' are all cached queries), so it splits only when the rewrite table
/// names it — a key or a target, i.e. a food noun ("brandy", "calvados",
/// "parsley").
String? leftAlternative(
  String normalizedItem,
  bool Function(String query) isCached,
) {
  final words = normalizedItem.split(' ');
  final or = words.indexOf('or');
  if (or < 1 || or == words.length - 1) {
    return null;
  }
  final left = words.sublist(0, or).join(' ');
  // A stand-in is the last resort, never the line's food: "dry vermouth or
  // dry white wine" is the white wine FDC knows (B, under the same test).
  if (_standIns.contains(left)) {
    final right = words.sublist(or + 1).join(' ');
    return _queryRewrites.containsKey(right) || isCached(right) ? right : null;
  }
  final rewrite =
      _queryRewrites.containsKey(left) || _queryRewrites.containsValue(left);
  // An animal is a rewrite key ('chicken' is the whole bird) but before a
  // longer B it is the adjective: "chicken or vegetable broth"; so are
  // 'dill' ("dill or sweet pickles") and 'dark' ("dark or light brown
  // sugar").
  // A second "or" makes a list of foods, never an adjective: "crushed
  // saltines (about 16) or quick oatmeal or 1⅓ cups fresh bread crumbs"
  // (Meatloaf with Brown Sugar-Ketchup Glaze, 0306) is the saltines, which
  // read 192 g of dry bread crumbs by the salt density (Run 045) — but an
  // animal or an adjective stays one before a list too: "chicken or beef or
  // vegetable broth" is broth, never a raw whole chicken (Run 047).
  if (or == 1 &&
      words.length - or - 1 > 1 &&
      (_animals.contains(left) ||
          _adjectiveKeys.contains(left) ||
          (!rewrite && !words.skip(or + 1).contains('or')))) {
    return null;
  }
  return rewrite || isCached(left) ? left : null;
}

/// name-clean: the words of a printed [item] that name the FOOD, cut by
/// word class and grammar (never by product): a tail of examples, notes,
/// a preference or purpose ("such as …", "see …", "for …"), a
/// participle with its place or tool ("grated on large holes of …"); a
/// run of Capitalized names inside a lowercase phrase ("Diamond Crystal",
/// "Morton", "Pink Lady", "Noah's Mill", "Dijon", "Arborio or
/// Carnaroli"); a count grade "21/25" (a lean/fat "85/15" reads "85
/// percent lean", the corpus's own words); a hyphenated description
/// ([_describes]); a qualifier of age, ripeness, texture or
/// choice ([_qualifierWords]); a shape noun after the food ("peach
/// chunks"). An item left with no food word reads on to the next comma
/// segment of [raw] ("Pink Lady or any sweet-tart, firm baking apples").
/// Alternatives the cut makes equal are one ("kosher salt or kosher
/// salt"). Returns the normalized cut, or null when it changes nothing.
/// Only `lineSearchFor` reads it, and only for a line its own words leave
/// in doubt or whose core the matcher maps (engine `_knownCore`): the key,
/// the grams and every rule keep [normalizeItem]'s.
///
/// v156 ([choice]): a name that offers a choice is cut to its first food
/// ([_firstFood]); without it only two capitalized names are ([_twoNames]).
String? coreItemOf(String item, {String raw = '', bool choice = false}) {
  String cut(String text) {
    var t = _withoutParens(
      text.replaceAllMapped(_pluralMark, (m) => m[1]!),
    ).replaceFirst(_coreTail, ' ');
    t = t.replaceAllMapped(_gradeMark, (m) {
      final a = int.parse(m[1]!);
      final b = int.parse(m[2]!);
      // A kitchen fraction (1/4, 7/8) is an amount; a grade is never one.
      if (a < b && a < 10) {
        return m[0]!;
      }
      return a + b == 100 && a > b ? ' $a percent lean ' : ' ';
    });
    final words = t.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
    // An all-capitals word is an abbreviation ("BBQ"), not a name.
    bool capital(String w) =>
        RegExp(r'^[^A-Za-z]*[A-Z]').hasMatch(w) && RegExp('[a-z]').hasMatch(w);
    bool longWord(String w) => w.replaceAll(RegExp('[^A-Za-z]'), '').length > 3;
    // A Title Case item says nothing by its capitals.
    final titled = words.where(longWord).every(capital);
    // A name run that reaches the last word is the food's own name ("All-
    // Purpose Flaky Pastry Dough", "Grand Marnier"): kept. So is one that
    // reaches a last word that only says its form ("Old Bay seasoning",
    // "kimchi Bibimbap sauce").
    var lastName = words.length;
    final last = words.isEmpty ? '' : words.last.toLowerCase();
    if (_identityTails.contains(last) ||
        const {'seasoning', 'cereal'}.contains(last)) {
      lastName--;
    }
    while (lastName > 0 && capital(words[lastName - 1])) {
      lastName--;
    }
    final kept = <String>[];
    for (var i = 0; i < words.length; i++) {
      final w = words[i];
      final lower = w.toLowerCase().replaceAll(RegExp(r'[^a-z%-]'), '');
      if (!titled && capital(w) && i < lastName) {
        // The first word is a name only beside another capital ("Diamond
        // Crystal", "Arborio or Carnaroli"); alone it is sentence case.
        var j = i + 1;
        while (j < words.length && _cutConnectors.contains(words[j])) {
          j++;
        }
        if (i > 0 || (j < words.length && capital(words[j]))) {
          continue;
        }
      }
      // A modifier is dropped wherever it stands: one left last ("or any
      // sweet-tart") names no food, and the item reads on.
      if (_qualifierWords.contains(lower) || _describes(lower)) {
        continue;
      }
      // Last only: "strip steak", "filet mignon" are cuts, not shapes. In a
      // Title Case name it is part of the name ("Ultimate Chicken Bouillon
      // Cubes").
      if (!titled &&
          kept.isNotEmpty &&
          i == words.length - 1 &&
          _shapeNouns.contains(lower)) {
        continue;
      }
      kept.add(w);
    }
    while (kept.isNotEmpty &&
        RegExp(r'^(?:and|or|and/or)$').hasMatch(kept.last.toLowerCase())) {
      kept.removeLast();
    }
    return kept.join(' ');
  }

  bool namesFood(String text) => normalizeItem(
    text,
  ).split(' ').any((w) => w.isNotEmpty && !_cutConnectors.contains(w));
  // Two names before one food are its alternatives, and the first is the
  // one cooked ("Arborio or Carnaroli rice" reads "Arborio rice").
  var text = cut(item.replaceFirstMapped(_twoNames, (m) => m[1]!));
  // A cut that names no food offers no choice of foods: it reads on below.
  if (choice && namesFood(text)) {
    final food = _firstFood(item);
    final first = food == null ? '' : cut(food);
    final kept = normalizeItem(text).split(' ');
    // A first food this cut drops is a brand or a variety, not a food
    // ("Diamond Crystal or Morton kosher salt"), unless a table names it.
    if (headNounOf(normalizeItem(first)) != null &&
        (_tableNames(normalizeItem(first)) ||
            normalizeItem(first).split(' ').any(kept.contains))) {
      text = first;
    }
  }
  if (!namesFood(text)) {
    final at = raw.indexOf(item);
    if (at < 0) {
      return null;
    }
    final rest = raw
        .substring(at + item.length)
        .replaceFirst(
          RegExp(r'^\s*,\s*'),
          '',
        );
    final next = rest.split(',').first;
    text = cut('$item $next');
    if (!namesFood(text)) {
      return null;
    }
  }
  var core = normalizeItem(text);
  // Alternatives that end in the same food are that food: "kosher salt or
  // kosher salt", "a pinch kosher salt or kosher salt".
  final alternatives = core.split(' or ');
  final shortest = alternatives.reduce((a, b) => a.length <= b.length ? a : b);
  if (alternatives.every((a) => a == shortest || a.endsWith(' $shortest'))) {
    core = shortest;
  }
  // Two foods joined by "and" are not one food ("Butter and sugar for the
  // pan" is not "Cookie, butter or sugar").
  if (core.split(' ').contains('and')) {
    return null;
  }
  // v154: a cut that drops the item's first word, when a comma follows that
  // word directly, gives no core, and the line reads its own words: an item
  // written in USDA's own order, "Food, descriptor", names its food there
  // ("Salt, Maldon flake" was cut to 'flake', read as the first of two
  // capitalized names, and counted "Cereal, wheat flakes"). A cut that keeps
  // that word keeps its core ("bone-in, skin-on chicken pieces"). Reach: 1
  // of the 18,326 lines (section lines included) of the four replay sets.
  // v156: a first word that only describes ([_onlyDescribes]) is no such
  // food, and the next is asked ("peeled, deveined jumbo shrimp").
  final segments = item.split(',');
  final food = segments
      .take(segments.length - 1)
      .map((segment) => segment.trimLeft())
      .takeWhile((segment) => RegExp(r'^\S+$').hasMatch(segment))
      .where((word) => !_onlyDescribes(word))
      .firstOrNull;
  if (food != null && !core.split(' ').contains(normalizeItem(food))) {
    return null;
  }
  return core.isEmpty || core == normalizeItem(item) ? null : core;
}

/// v156: the first food of a printed [item] that offers a choice, on its own
/// words, where the commas still stand: "mint, basil or cilantro leaves" is
/// mint, "hazelnuts, walnuts or pecans" hazelnuts ([_firstOfPieces]). Null
/// when [item] offers no choice, or its first food is a stand-in
/// ([_standIns]).
String? _firstFood(String item) => _firstOfPieces(_choicePieces(item));

/// The foods a printed [item] offers a choice of, in its order and its own
/// words: "medium red or white onion" is medium red onion and white onion.
/// Empty when it names fewer than two.
///
/// Each food is read as the first one is ([_firstOfPieces], on the pieces from
/// its own on), so a one-word food takes the words of the next longer one; the
/// last stands as printed, and so does a stand-in ([_standIns]). A piece that
/// makes no guess ("slivered or sliced almonds") is left out. A later food
/// loses the amount it opens with ("2–3 smoked ham hocks"), unless the first
/// opens with a number too ("85 or 93 percent lean ground turkey"). A name
/// said twice ([normalizeItem]) stands once.
List<String> choiceFoodsOf(String item) {
  final printed = _choicePieces(item);
  if (printed.length < 2) {
    return const [];
  }
  final numbered = _opensNumber.hasMatch(normalizeItem(printed.first));
  final pieces = [
    printed.first,
    for (final piece in printed.skip(1))
      if (numbered) piece else piece.split(' ').skipWhile(_ofAmount).join(' '),
  ].where((piece) => normalizeItem(piece).isNotEmpty).toList();
  final foods = <String, String>{};
  for (final (i, piece) in pieces.indexed) {
    final food =
        i == pieces.length - 1 || _standIns.contains(normalizeItem(piece))
        ? piece
        : _firstOfPieces(pieces.sublist(i));
    if (food != null) {
      foods.putIfAbsent(normalizeItem(food), () => food);
    }
  }
  return foods.length < 2 ? const [] : foods.values.toList();
}

/// The pieces of a printed [item] between its commas and its "or", without
/// asides, tail ([_coreTail]) and qualifiers ([_qualifierWords]); a piece that
/// names nothing is dropped. Empty when [item] says no "or".
List<String> _choicePieces(String item) {
  final text = _withoutParens(
    item.replaceAllMapped(_pluralMark, (m) => m[1]!),
  ).replaceFirst(_coreTail, ' ').trim().split(RegExp(r'\s+')).join(' ');
  if (!_orWord.hasMatch(text)) {
    return const [];
  }
  return [
    for (final part in text.split(_choiceJoint))
      [
        for (final word in part.split(' '))
          if (!_qualifierWords.contains(word.toLowerCase())) word,
      ].join(' '),
  ].where((food) => normalizeItem(food).isNotEmpty).toList();
}

/// The first of [foods] ([_choicePieces]) on its own words. A lone singular
/// first word no table knows — and an animal, or an adjective a table names
/// ([_adjectiveKeys]) — takes the words the next longer food has after its own
/// first word: "black or pinto beans" is black beans. Null for fewer than two
/// foods, for a stand-in ([_standIns]) and where no guess is made.
String? _firstOfPieces(List<String> foods) {
  if (foods.length < 2) {
    return null;
  }
  bool long(String food) => normalizeItem(food).contains(' ');
  final first = foods.first;
  final name = normalizeItem(first);
  if (_standIns.contains(name)) {
    return null;
  }
  if (long(first) ||
      _keyWord(name) != name ||
      _tableNames(name) &&
          !_animals.contains(name) &&
          !_adjectiveKeys.contains(name)) {
    return first;
  }
  final next = foods.skip(1).where(long).firstOrNull;
  if (next == null) {
    // No longer food to take words from. One that is longer only in print may
    // be what the first word describes ("cherry or other small tomatoes",
    // "slivered or sliced almonds"): no guess is made.
    return foods.skip(1).any((food) => food.contains(' ')) ? null : first;
  }
  final longer = next
      .split(' ')
      .where((word) => normalizeItem(word).isNotEmpty)
      // Its own amount, a range too, is no word of it ("cumin or 1 teaspoon
      // caraway seeds"), unless two numbers are the choice ("85 or 93 percent
      // lean").
      .skipWhile((word) => !_opensNumber.hasMatch(name) && _ofAmount(word));
  // A longer food that is the first one described, or a product of it, lends
  // it nothing ("salt or kosher salt", "garlic or garlic paste"); neither does
  // one that goes on to a second amount ("epazote or 8 to 10 sprigs cilantro
  // plus 1 sprig oregano"). No word is said twice ("lime or Key lime juice").
  bool said(String word) => _keyWord(normalizeItem(word)) == name;
  return longer.isEmpty ||
          said(longer.first) ||
          said(longer.last) ||
          longer.skip(1).any(_opensNumber.hasMatch)
      ? first
      : [first, ...longer.skip(1).where((word) => !said(word))].join(' ');
}

/// What opens with a number (or a sign): no word of a food's name.
final RegExp _opensNumber = RegExp('^[^A-Za-z]');

/// Whether [word] is part of an amount a food opens with ("8 to 10", "about 1
/// teaspoon").
bool _ofAmount(String word) =>
    _opensNumber.hasMatch(word) ||
    const {'to', 'about'}.contains(word.toLowerCase()) ||
    _amountUnits.contains(word.toLowerCase());

/// Whether a table names the food [name]: a rewrite phrase or a rank-as item.
bool _tableNames(String name) =>
    _queryRewrites.containsKey(name) ||
    _queryRewrites.containsValue(name) ||
    _rankAs.containsKey(name);

final RegExp _orWord = RegExp(r'\bor\b', caseSensitive: false);

/// What stands between two foods of a choice: "or", "and/or", a comma (runs
/// of spaces are one space there).
final RegExp _choiceJoint = RegExp(
  ' ?,? (?:and/)?or | ?, ?',
  caseSensitive: false,
);

/// Whether a printed [word] is only prep or describing ("peeled", "jumbo",
/// "flat-leaf"), never a food.
bool _onlyDescribes(String word) {
  final normalized = normalizeItem(word);
  return normalized.isEmpty ||
      _qualifierWords.contains(normalized) ||
      _describes(normalized);
}

/// A tail that names no part of the food: examples, notes, substitutes, a
/// purpose, or a participle with its place or tool.
final RegExp _coreTail = RegExp(
  r'\b(?:such as|i like|see|preferably|for)\b.*$|'
  r'\b[a-z]{2,}ed\s+(?:on|onto|into|over|at|to|until|by|under|through|'
  r'with\s+(?:the|a|an))\b.*$',
  caseSensitive: false,
);

/// Two capitalized names joined by "or" before the food they share.
final RegExp _twoNames = RegExp(
  r'^(\p{Lu}\p{Ll}+) or \p{Lu}\p{Ll}+(?= \p{Ll})',
  unicode: true,
);

/// "21/25", "85/15": a printed grade, never an amount of the food.
final RegExp _gradeMark = RegExp(r'\b(\d+)/(\d+)\b');

/// Whether [word] is a hyphenated compound that describes the piece, not
/// the food: one of its two parts a size, cut, texture, quality, taste or
/// count word ("flat-leaf", "medium-large", "firm-ripe", "coarse-ground",
/// "sweet-tart", "extra-virgin"). A compound of foods, fats, processes or
/// parts stays: "whole-milk", "chocolate-hazelnut",
/// "freeze-dried", "sun-dried", "bone-in", "all-purpose", "low-sodium".
bool _describes(String word) {
  final parts = word.split('-');
  return parts.length == 2 &&
      parts.every((p) => p.isNotEmpty) &&
      parts.any(
        (p) =>
            (_prepWords.contains(p) && !p.endsWith('ed')) ||
            _stopWords.contains(p) ||
            _qualifierWords.contains(p) ||
            _countNouns.contains(p) ||
            _tasteWords.contains(p),
      );
}

/// Taste words, which a hyphen pairs to describe a variety ("sweet-tart");
/// v156: and two that a hyphen pairs to say how a food tastes or was handled
/// ("neutral-flavored", "well-stirred").
const Set<String> _tasteWords = {
  'sweet',
  'tart',
  'sour',
  'tangy',
  'neutral',
  'well',
};

/// Qualifiers of age, ripeness, texture, size, cleaning and choice, and the
/// articles: how good or how ready the food is, never which food.
const Set<String> _qualifierWords = {
  'aged',
  'ripe',
  'firm',
  'grainy',
  'any',
  'other',
  // Articles: "a pinch of …", "and a lemon wedge".
  'a',
  'an',
  'the',
  // The joint of two qualifiers: "ripe but firm".
  'but',
  // v154 (lane records R2): a fat level that names the food's default
  // record (USDA's canned coconut milk 170173 is the full-fat product;
  // its cut reads the ruled 'unsweetened coconut milk'). Reach on v153's
  // caches: the coconut-milk lines of 5 Saffitz recipes, 0 ATK rows.
  'full-fat',
  // v156: how a piece was cleaned, how big it is, how it breaks, how it was
  // grown. Never "shelled": [_describes] reads this list inside a hyphen pair
  // too, and "hard-shelled clams" are bought IN the shell.
  'deveined',
  'jumbo',
  'flaky',
  'heirloom',
};

/// Shape nouns: the piece a food is cut or sold in, after the food.
const Set<String> _shapeNouns = {
  'chunk',
  'chunks',
  'cube',
  'cubes',
  'piece',
  'pieces',
  'slice',
  'slices',
  'strip',
  'strips',
  'filet',
  'filets',
  'fillet',
  'fillets',
  'dice',
};

/// Rewrite keys that are also adjectives before a longer alternative.
const Set<String> _adjectiveKeys = {'dill', 'dark'};

/// Rewrite keys whose target is a SUBSTITUTE for a food FDC has no record
/// of (vermouth reads as the dry sherry target): the key alone searches it,
/// but an "A or B" line takes B.
const Set<String> _standIns = {'vermouth', 'dry vermouth'};

/// A ranked candidate.
class RankedCandidate {
  /// Pairs a candidate with its score.
  const RankedCandidate({
    required this.candidate,
    required this.confidence,
    this.docked = false,
  });

  /// The FDC search hit.
  final FdcCandidate candidate;

  /// 0–1; ≥ 0.75 reads as high, ≥ 0.5 medium, else low.
  final double confidence;

  /// Whether the ranker docked this record as a wrong food — no head noun,
  /// a dish/composite/analog, a brand, another animal. The engine's
  /// macro-complete fallback never steps down to such a record: "Black bean
  /// salad" (#2) counted for black beans because #1 lacked macros.
  final bool docked;
}

/// The ranker's stem of [word] — both the query's and every record's words
/// go through it. "-es" comes off only after s, x, ch, sh or o (peaches,
/// radishes, tomatoes, mixes; 'cheeses' stems 'chees', which keeps "Classic
/// Grilled Cheese Sandwiches" off a seven-layer salad); any other plural
/// loses its "s" alone — a z too: 'glazes' is 'glaze', not 'glaz' (v13
/// refix 2: no corpus line has a "-zes" plural to earn the strip); the
/// "-es" rule stemmed 'whites' to 'whit' against the record's 'white', and
/// 26 "egg whites" lines sat at 0.415 on the right record (checkpoint 7).
String _singular(String word) {
  if (word.length > 3 && word.endsWith('ies')) {
    return '${word.substring(0, word.length - 3)}y';
  }
  if (word.length > 3 && RegExp(r'(s|x|ch|sh|o)es$').hasMatch(word)) {
    return word.substring(0, word.length - 2);
  }
  if (word.length > 2 && word.endsWith('s')) {
    return word.substring(0, word.length - 1);
  }
  return word;
}

/// "93 percent lean" as FDC writes it ("93% lean"): the split kept {93,
/// percent} against the record's {93%}, so the fat level never matched and
/// the Foundation 80/20 record won (audit 1: 5 lines).
final RegExp _percent = RegExp(r'(\d+) percent\b');

Set<String> _tokens(String text) => {
  for (final word
      in text
          .toLowerCase()
          .replaceAllMapped(_percent, (m) => '${m[1]}%')
          .split(RegExp('[^a-z0-9%]+')))
    if (word.length > 1) _singular(word),
};

/// Description tokens that mark a MODIFIED form of a food — penalized
/// unless the query itself asks for them, so "large eggs" prefers
/// "egg, whole" over "egg white", and "espresso powder" prefers regular
/// coffee over decaffeinated.
const Set<String> _modifiedFormTokens = {
  'low',
  'light',
  'white',
  'yolk',
  'decaffeinated',
  'dried',
  'dehydrated',
  'powdered',
  'canned',
  'frozen',
  'cooked',
  'roasted',
  'toasted',
  'sweetened',
  'fat-free',
  // "2 percent milk" is fluid milk: evaporated 2% out-scored it on the SR
  // nudge once the fat level matched (sweep accuracy batch).
  'evaporated',
  'kippered',
  'smoked',
  'nonfat',
  'lowfat',
  'reduced',
  // Prepared-product forms: recipes call for the ingredient, not the
  // ready-to-drink/ready-to-pour product built from it.
  'beverage',
  'mix',
  'syrup',
  'drink',
  'prepared',
  // "Rice, white, long-grain, precooked or instant" took 'long-grain or
  // basmati rice' once brown was docked (audit 4).
  'instant',
  // v113 (M100 S14′): plain 'tortilla chips' tied FNDDS 2708204 "Tortilla
  // chips, flavored" with 2708202 "Tortilla chips, plain" at 0.923 and took
  // the flavored one by FDC's order. The dock is query-gated: a query
  // holding the token 'flavored' exempts the record. No corpus line ENDS in
  // 'flavored'; the gelatin and oyster-sauce lines rank under their
  // [_queryRewrites], which do not hold the word ('unflavored' is another
  // token).
  'flavored',
};

/// Added meat qualifiers a generic query didn't ask for: "sausage"/"bacon"
/// default to pork, not "Sausage, turkey" / "Bacon, turkey"; a deli/luncheon
/// cut is not the raw ingredient ("chicken breast" wants the raw cut, not
/// "Lunchmeat, chicken breast"). Query-gated, so "turkey bacon"/"chicken
/// sausage"/"deli ham" still match. ("bits" is deliberately NOT here:
/// penalizing it surfaced Canadian bacon — leaner and further from real bacon
/// than the crumbled-bacon "Bacon bits".)
///
/// Docked HARDER than a plain off-form ([_modifiedFormTokens], -0.06): the
/// wrong MEAT is a bigger error than the wrong cook-state, and at -0.06 it lost
/// to it — "breakfast sausage" matched a raw TURKEY link (which also took the
/// +0.02 raw-form bonus) over the real pre-COOKED beef breakfast sausage
/// (docked -0.06 for "cooked"). The species dock must outweigh that ~0.08 form
/// swing so meat type wins. Still light enough that a turkey/chicken match with
/// no better option merely falls toward the review gate, not off a cliff.
const Set<String> _offMeatTokens = {
  'turkey',
  'chicken',
  'lunchmeat',
  'luncheon',
  'deli',
  'blood',
};

/// A food processed into a DIFFERENT staple — "almonds" is not "almond FLOUR",
/// "Dijon mustard" is not "mustard OIL", "rice" is not "rice FLOUR". A base-
/// form change is a much bigger error than an off-form ([_modifiedFormTokens]),
/// so it takes a heavier penalty — enough to reliably demote it below the whole
/// food. Applied only when the query itself did not ask for the form.
const Set<String> _baseFormChangeTokens = {
  // "Prune puree" out-ranked the dried prunes once 'prunes' stemmed to
  // 'prune' (v12, 3 lines; 2 counted 96 g for 58 g).
  'puree',
  'flour',
  'oil',
  'juice',
  'sauce',
  'paste',
  'meal',
  'butter',
};

/// Reconstitutable-concentrate markers. A bouillon CUBE, broth GRANULE, or
/// juice CONCENTRATE is a fundamentally different food from the ready-to-use
/// liquid a recipe asks for — and because grams are then estimated from the
/// recipe's VOLUME, matching "8 cups chicken broth" to dry cubes overstates
/// calories 10-50×. So a candidate whose description carries one of these takes
/// the heavy base-form-class penalty, unless the query itself names the form
/// ("beef bouillon" still matches bouillon).
///
/// Matched as SUBSTRINGS, not tokens, on purpose: the ranker's plural stemmer
/// mangles the very words at issue ("cubes" → "cub", "granules" → "granul"), so
/// a token-set check would silently miss them. Substrings also fold the
/// singular/plural/-ed variants (cube/cubes/cubed) into one marker.
///
/// Deliberately excludes dry/dried/powder/powdered/condensed/instant: those
/// correctly describe foods that ONLY exist concentrated (cocoa powder,
/// gelatin, dry milk, condensed milk), and penalizing them would sink the one
/// correct match below the review gate. The distinction rides on these narrow
/// reconstitution nouns, not on "dry".
const Set<String> _concentrateMarkers = {
  'cube',
  'bouillon',
  'concentrate',
  'granule',
};

/// Meat-analog markers. An IMITATION/vegetarian version is a fundamentally
/// different food from the meat a recipe asks for ("Bacon, meatless" is soy;
/// "Hot dog, vegetarian" is not a beef frank). Whole-word, query-gated, so a
/// query that itself names the analog ("vegetarian sausage") still matches it.
const Set<String> _meatAnalogMarkers = {
  'meatless',
  'vegetarian',
  'vegan',
  'imitation',
  'substitute',
  'analog',
  'analogue',
};

/// Prepared-dish / composite markers. A raw ingredient must not match a
/// finished dish or beverage built from it ("ginger" → "Tea, ginger",
/// "shrimp" → "Shrimp cocktail", "chicken" → "Chicken cacciatore"). Whole-word
/// and query-gated ("curry powder", "shrimp salad" still match).
///
/// Deliberately EXCLUDES words that FDC also uses to file real INGREDIENTS,
/// found by an adversarial live-FDC sweep:
///  - `soup`/`salad` — broths are "Soup, X broth", mayo is "Salad dressing";
///  - `pie` — "Pie crust" covers graham-cracker/cookie crusts and tart shells;
///  - `wonton` — "Wonton wrappers" is FDC's entry for egg-roll/gyoza wrappers;
///  - `dip` — tzatziki/queso/baba ganoush are filed "X dip";
///  - `sandwich` — sandwich cookies (Oreos) are "Cookies, sandwich";
///  - `adobo` — "chipotle in adobo" is a common ingredient.
/// (`tea` is kept: ginger→"Tea, ginger" is common and correctable to Ginger
/// root; the rare matcha/hibiscus whose ONLY match is tea-filed just fall to
/// the review gate — an honest gap, not a wrong number.)
const Set<String> _dishMarkers = {
  'cocktail',
  'scampi',
  'fajita',
  'teriyaki',
  'creole',
  'stroganoff',
  'croquette',
  'burrito',
  'quesadilla',
  'enchilada',
  'tamale',
  'risotto',
  'pilaf',
  'quiche',
  'souffle',
  'frittata',
  'omelet',
  'cacciatore',
  'parmigiana',
  'scallopini',
  'marsala',
  'gratin',
  'tempura',
  'lasagna',
  'tea',
  'pizza',
  'taco',
  'gumbo',
  'chowder',
  'bisque',
  'casserole',
  'stew',
  'curry',
  'pudding',
  'toast',
  'chips',
  'nugget',
  'fritter',
  'dumpling',
  'paella',
  'jambalaya',
  // A "... breakfast biscuit" is a sandwich, not the meat: "breakfast sausage"
  // otherwise matched "Sausage, egg and cheese breakfast biscuit" over the real
  // sausage. Query-gated, so a recipe that asks for "biscuit(s)" still matches.
  'biscuit',
  // "Lomi salmon" is a Hawaiian salmon-and-tomato salad: it tied "Fish,
  // salmon, raw" on coverage and won on precision for skinless salmon
  // fillets once 'skinless' was credited (checkpoint 6). ("Salmon salad",
  // the next tie, is a salad NAMED for the food: [rankCandidates].)
  'lomi',
};

/// USER ANSWER #6 SWITCH (variety dock). True (the recommended default)
/// docks a record [_varietyDock] for each variety word the query does not
/// name, so an unqualified 'onion'/'carrot' takes the generic or yellow/
/// mature record: Foundation's +0.10 nudge made "Onions, red, raw" beat
/// "Onions, raw" (audit 1: onion→red 94, carrot→baby 53, cremini→beech 8).
/// Known cost: 4 cherry-tomato lines fall from roma (0.53) into check and
/// 'long-grain or basmati rice' moves to instant rice. False turns it off.
const bool varietyDockOn = true;

/// Variety words a generic ingredient does not mean. 'yellow' is left out:
/// it sent cornmeal to "Cornmeal, blue (Navajo)". 'imported': "Beef,
/// Australian, imported, grass-fed, ground, 85% lean" beat the generic 85%
/// record for '85 percent lean ground beef' (audit 4: 13 lines).
/// ('australian' too moved only two lamb lines' scores.)
const Set<String> _varietyWords = {
  'red',
  'baby',
  'brown',
  'roma',
  'beech',
  'imported',
};

/// The variety a food means unqualified, never docked: rice is white rice
/// (checkpoint 5: 0005, 0062 and 0709 counted brown rice).
const Map<String, String> _defaultVariety = {'rice': 'white'};

/// The variety dock: small, a tiebreak between records of the same food.
const double _varietyDock = 0.03;

/// Legumes FDC files dry, raw, NFS and canned apart.
const Set<String> _legumes = {'bean', 'chickpea', 'lentil', 'pea', 'garbanzo'};

/// Whether [raw], a line of the legume [normalizedItem], names a can or jar:
/// the canned record's word ([rankCandidates]). Legumes only — on every can
/// line it sent canned pumpkin puree to "Tomato, puree, canned" and jarred
/// baby food, pistachios and artichoke hearts into check (replay).
bool namesCannedLegume(String raw, String normalizedItem) =>
    normalizedItem
        .split(' or ')
        .any((item) => _legumes.contains(headNounOf(item))) &&
    RegExp(
      r'\b(cans?|canned|jars?|jarred)\b',
    ).hasMatch(canonicalPrint(raw).toLowerCase());

/// Whether [raw] names the whole word `unbleached`: the unbleached record's
/// word ([rankCandidates]), ranked but never searched — the word stays a
/// [_stopWords] member, so the item key ([itemKeyFor]), query, cache and
/// density are untouched; the DECISION key carries it (`decisionKeyFor`,
/// changed 2026-11-17, matcher v116: "same kind only").
/// v115 (M102, prep52 P4): 172 lines' "unbleached all-purpose flour" tied
/// Foundation 789890 "…, enriched, bleached" with 789951 "…, enriched,
/// unbleached" and FDC's order picked the bleached record.
bool namesUnbleached(String raw) =>
    RegExp(r'\bunbleached\b').hasMatch(raw.toLowerCase());

/// Whether a bone-in bird cut is skin-on though the line does
/// not say so — how it is sold unless skinned. "1 (6- to 7-pound) whole
/// bone-in turkey breast" read FDC's class word 'whole' in "Turkey, whole,
/// breast, meat only, raw" over "…breast, meat and skin, raw" (audit 3, A9:
/// 2 lines, 6,350 g). A named cut only: mixed "chicken parts"/"pieces"
/// then ranked a cooked "NS as to part, rotisserie" record into the totals.
bool impliesSkinOn(String raw, String normalizedItem) =>
    normalizedItem.contains('bone-in') &&
    _birdCuts.contains(headNounOf(normalizedItem)) &&
    !removesSkin(raw);

/// Whether [raw] says the skin comes off ("4 whole chicken legs, separated
/// into drumsticks and thighs and skin removed"): [rankCandidates] docks a
/// "meat and skin" record for it.
bool removesSkin(String raw) => RegExp(
  'skinless|skinned|skin removed|without skin|remove(d)? (the )?skin',
).hasMatch(raw.toLowerCase());

/// The bird cuts sold skin-on: [impliesSkinOn]. ponytail: no bone-in veal
/// breast or lamb leg is in the corpus; gate on the animal if one appears.
const Set<String> _birdCuts = {'breast', 'thigh', 'leg', 'drumstick', 'wing'};

/// A cooking a record was analysed after, docked when the line names none:
/// 40 counted lines took a cooked record for a raw one ("tri-tip … cooked,
/// broiled", "country-style ribs … broiled", beans "from dried, fat
/// added"; audit 3, N2). 'cooked' itself is a modified form already.
/// ('braised' was here: it changed no line of the library, audit 4 P9.)
const Set<String> _cookStateTokens = {'broiled', 'roasted'};

/// FNDDS's own cook state: "Cornish game hen, cooked, skin eaten" (audit 4:
/// 3 hens counted at 2,722 g each on it), "Escarole, cooked". An SR or
/// branded "pre-cooked" sausage is a product form, not a cooking.
const String _fnddsCooked = 'cooked';

/// Words that say the line's food is already cooked.
const Set<String> _cookingWords = {
  'cooked',
  'broiled',
  'braised',
  'roasted',
  'grilled',
  'baked',
  'fried',
  'boiled',
  'steamed',
  'poached',
  'smoked',
  'toasted',
  'stewed',
  'sauteed',
  'seared',
  'rotisserie',
  'leftover',
  'barbecued',
};

/// The cook-state dock.
const double _cookStateDock = 0.10;

/// Description tokens for the plain/whole form — a small tiebreak bonus.
const Set<String> _plainFormTokens = {'whole', 'raw', 'regular'};

/// Whole words of [text], lowercased, no stemming — for marker sets that must
/// match "tea" without also matching "steak" (a substring check would).
Set<String> _words(String text) =>
    text.toLowerCase().split(RegExp('[^a-z]+')).toSet();

/// Words that say how an ingredient comes, never what it is. Dropped when
/// looking for the head noun. The conjunctions are here because
/// 'half-and-half' would otherwise have the head 'and' (21 corpus lines).
const Set<String> _formWords = {
  'ground',
  'whole',
  'dry',
  'dried',
  'fresh',
  'frozen',
  'ripe',
  'firm',
  'mild',
  'large',
  'small',
  'medium',
  'chopped',
  'and',
  'or',
  'plus',
  // Prepositions a hyphen split leaves behind ('bone-in' → 'in').
  'in',
  'on',
  'with',
  'without',
  // Measurement units a trailing "or ¼ teaspoon dried" leaves as the last
  // word (14 corpus lines).
  'teaspoon',
  'teaspoons',
  'tablespoon',
  'tablespoons',
  'cup',
  'cups',
  'ounce',
  'ounces',
  'pound',
  'pounds',
  'inch',
  'inches',
  'quart',
  'quarts',
  'pint',
  'pints',
  // FDC's own form words, met on REWRITTEN queries ('shrimp raw', 'pasta
  // dry enriched', 'wine dessert dry', 'pork cured bacon unprepared').
  'raw',
  'enriched',
  'prepared',
  'unprepared',
  'cured',
  'dessert',
};

/// Count nouns, BOTH numbers: 'garlic clove' and 'garlic cloves' must both
/// give the head 'garlic' (a plural-only list docked 'Garlic, raw' on 93
/// corpus lines).
const Set<String> _countNouns = {
  'leaf',
  'leaves',
  'wedge',
  'wedges',
  'clove',
  'cloves',
  'sprig',
  'sprigs',
  'stalk',
  'stalks',
  'fillet',
  'fillets',
  'piece',
  'pieces',
  'half',
  'halves',
  'slice',
  'slices',
  'stick',
  'sticks',
  'head',
  'heads',
  'ear',
  'ears',
  'bunch',
  'bunches',
  // "cardamom pods": the head is the spice (checkpoint 5: 'pod' was the
  // head, and "Drumstick pods" won the cardamom line). (Singular 'pod'
  // moved only a confidence that stays in check, refix round 1.)
  'pods',
};

/// Whether [word] counts pieces of a food ('sprig', 'leaves', 'cloves')
/// rather than naming one.
bool isCountNoun(String word) => _countNouns.contains(word);

/// Compound identities whose LAST word names the form: 'anchovy paste',
/// 'celery root', 'tomato sauce' — the head is the word before.
const Set<String> _identityTails = {
  'paste',
  'sauce',
  'root',
  'dough',
  'zest',
  'thread',
  'threads',
  'mix',
  'spray',
  // Rewritten spice queries: 'cumin seeds' names cumin.
  'seed',
  'seeds',
  // 'romaine heart' is romaine, not the organ "Heart" (audit 1); artichoke
  // hearts and hearts of palm name the plant the same way.
  'heart',
  'hearts',
  // 'crab meat', 'beef flap meat': the word before names the food. As the
  // head, 'meat' let "Meat loaf made with beef" count for flap meat.
  'meat',
};

/// The corpus says chile; FDC says pepper.
const Map<String, String> _headSynonyms = {
  'chile': 'pepper',
  'chili': 'pepper',
  'chily': 'pepper',
};

Set<String> _keyTokens(String text) => {
  for (final word in text.toLowerCase().split(RegExp('[^a-z0-9%]+')))
    if (word.length > 1) _keyWord(word),
};

/// Whether [description] carries [head]. The key stemmer turns 'cookies'
/// into 'cooky' but leaves 'cookie' alone, so an -ies head also matches its
/// -ie spelling (cookies/cookie, brownies/brownie). A negated head does not
/// count: "Chili hot dog, no bun" is not a bun.
bool _carriesHead(String description, String head) {
  // A dish names the ingredient after "with" ("Soup, vegetable with beef
  // broth"): only the words before it name the record's own food (audit 1:
  // 34 lines, none right lost). (" on " was cut too; it changed no line of
  // the library, audit 4 P9.)
  var own = description.toLowerCase();
  final at = own.indexOf(' with ');
  if (at > 0) {
    own = own.substring(0, at);
  }
  final words = [
    for (final word in own.split(RegExp('[^a-z0-9%]+')))
      if (word.length > 1) _keyWord(word),
  ];
  final ie = head.endsWith('y')
      ? '${head.substring(0, head.length - 1)}ie'
      : head;
  for (var i = 0; i < words.length; i++) {
    if (words[i] != head && words[i] != ie) {
      continue;
    }
    if (i > 0 && (words[i - 1] == 'no' || words[i - 1] == 'without')) {
      continue;
    }
    return true;
  }
  return false;
}

/// Whether [description] is the LEAVES of [head] ("Sweet potato leaves,
/// raw") on a line that does not ask for leaves: the plant, not the food.
bool _leavesOf(String description, String head, String queryLower) {
  if (RegExp(r'\blea(f|ves)\b').hasMatch(queryLower)) {
    return false;
  }
  final words = description.toLowerCase().split(RegExp('[^a-z0-9%]+'));
  for (var i = 0; i + 1 < words.length; i++) {
    if (_keyWord(words[i]) == head &&
        (words[i + 1] == 'leaves' || words[i + 1] == 'leaf')) {
      return true;
    }
  }
  return false;
}

/// The word that names the food in [query] (the FDC search query), in its
/// key form — or null when nothing identifies one. A trailing " for …"
/// clause and an "or … recipe …" cross-reference are cut (never a plain
/// "or": 'instant or rapid-rise yeast' needs its last alternative); form,
/// prep and stop words and count nouns are dropped; the last survivor is
/// the head, stepping back over an identity tail ('anchovy paste' →
/// anchovy). A modified-form word ('yolk', 'white') is never the identity.
///
/// Measured over all 13,614 corpus lines (design review D4): 484 distinct
/// heads, 261 lines with none; the risky heads a literal "last token" rule
/// produced (paste 106, chil 48, whit 29, and 21, lim 8) all go to zero.
String? headNounOf(String query) {
  var text = query;
  // A trailing purpose: "table salt for cooking pasta".
  final purpose = text.indexOf(' for ');
  if (purpose > 0) {
    text = text.substring(0, purpose);
  }
  final parts = text.split(' or ');
  while (parts.length > 1 && parts.last.contains('recipe')) {
    parts.removeLast();
  }
  text = parts.join(' or ');
  final words = text.split(RegExp('[^a-z0-9%]+'));
  final kept = <String>[];
  for (var i = 0; i < words.length; i++) {
    final w = words[i];
    // "with skin", "without salt": the preposition and its object are how
    // the food comes, never the food ('ham with skin'; 'thai with salt
    // preserved radish' — normalizeItem spells "salted" that way).
    if (w == 'with' || w == 'without') {
      i++;
      continue;
    }
    if (w.length < 2 ||
        _formWords.contains(w) ||
        _prepWords.contains(w) ||
        _stopWords.contains(w)) {
      continue;
    }
    // 'rib' counts celery (72 corpus lines); on a cut it IS the food
    // ('short ribs', 'country-style pork ribs', 'baby back ribs' — 25).
    final celeryRib =
        (w == 'rib' || w == 'ribs') && i > 0 && words[i - 1] == 'celery';
    if (_countNouns.contains(w) || celeryRib) {
      continue;
    }
    kept.add(w);
  }
  if (kept.isEmpty) {
    return null;
  }
  // The last survivor names the food — stepping back over a form tail
  // ('anchovy paste' → anchovy) and over a modified-form word when a food
  // word precedes it ('spices pepper white' → pepper; 'egg yolk' → egg).
  // A lone modified-form word ('yolks') names no identity.
  while (kept.length > 1 &&
      (_identityTails.contains(kept.last) ||
          _modifiedFormTokens.contains(_keyWord(kept.last)))) {
    kept.removeLast();
  }
  final head = _keyWord(kept.last);
  if (_modifiedFormTokens.contains(head)) {
    return null;
  }
  return _headSynonyms[head] ?? head;
}

/// name-clean: whether [description] names [query]'s head noun as its
/// food: the last word of one of its comma segments ("Fish, anchovy",
/// "Cheese, mozzarella"), a word before the query's own last word ("Soy
/// sauce"), or the word FDC writes before its "seed", "root" or "nuts"
/// ("Spices, cumin seed" for "ground cumin"), never a word that only
/// qualifies another ("Rice crackers", "Balsam-pear (bitter gourd)").
bool namesHeadAsFood(String query, String description) {
  final head = headNounOf(query);
  final tail = _keyWord(query.split(' ').last);
  return head != null &&
      _segments(description).any((segment) {
        final keys = [
          for (final w in segment.split(RegExp('[^a-z0-9%]+')))
            if (w.isNotEmpty) _keyWord(w),
        ];
        final at = keys.lastIndexOf(head);
        return at >= 0 &&
            (at == keys.length - 1 ||
                keys.last == tail ||
                at == keys.length - 2 &&
                    const {'seed', 'root', 'nut'}.contains(keys.last));
      });
}

/// Whether any of [candidates] names the ingredient's head noun. False means
/// the search answer holds no record of the food at all — a list that is
/// hopeless, not mis-ranked (37 of 878 diagnostic lines): the sheet says so
/// instead of offering the top junk record.
bool candidatesNameIngredient(String query, List<FdcCandidate> candidates) {
  final head = headNounOf(query);
  if (head == null) {
    return true;
  }
  return candidates.any((c) => _carriesHead(c.description, head));
}

/// Composite records — a dish or a product built from the food, never the
/// food. Only the markers MEASURED to change a chosen food on the 878-line
/// diagnostic set, both numbers (the older dish list is unstemmed, which is
/// why 'nugget' never docked "chicken nuggets"). Not 'bits' (FDC files
/// Canadian bacon under it), not 'pie'/'cookie' (they would dock "Pie
/// Crust, Cookie-type, Graham Cracker" — pinned).
const Set<String> _compositeMarkers = {
  'sandwich',
  'sandwiches',
  'cake',
  'cakes',
  'roll',
  'rolls',
  'bun',
  'buns',
  'nugget',
  'nuggets',
  'mock',
  'dressing',
  'dressings',
  'topping',
  'toppings',
  'candy',
  'candies',
  // Products built from the food (audit 1): "Baby Toddler prunes",
  // "Babyfood, juice, orange", "Sweet potato tots", "Mint julep".
  'toddler',
  'babyfood',
  'tots',
  'julep',
  // "Sweet Potato puffs, frozen" (refix round 2, beside the tots).
  'puffs',
  // "Refried beans, canned (pinto)" out-ranked the canned pinto beans once a
  // can on the line named 'canned' (audit 3, N1).
  'refried',
  // "Turkey and gravy, frozen" counted 9,979 g for a whole frozen turkey
  // (0155) once the connectors stopped costing it precision (refix round 1).
  'gravy',
  // "Olive tapenade" took 4 niçoise olive lines from "Olives, black" once
  // 'olives' stemmed to 'olive' (v12).
  'tapenade',
  // A food coated in the line's food is a product of it: "Pretzels, hard,
  // white chocolate coated" ranked 0.87 over "Candies, white chocolate" for
  // '6 ounces white chocolate' (Triple-Chocolate Mousse Cake), and a
  // chocolate-coated granola bar 0.87 for milk chocolate chips (v13; no
  // other cached top pick moves).
  'coated',
};

/// FDC's class first segments ([rankCandidates]): a filing, not the food.
const Set<String> _classSegments = {'spices', 'beverages'};

const List<String> _compositePhrases = [
  'school lunch',
  'with meat',
  // A traditional food of one programme: "Caribou, bone marrow, raw (Alaska
  // Native)" counted 680 g for "1½ pounds marrow bones" once 'bones' stemmed
  // to 'bone' (v12); "…salmon, king, with skin, kippered, (Alaska Native)"
  // held 9 skin-on salmon lines.
  'alaska native',
];

/// "not sweetened": the word after "not" is what the record is NOT.
final RegExp _negated = RegExp(r'\bnot\s+([a-z0-9%]+)');

/// Animals a record is filed under. A query that names one never wants a
/// record that names only a different one: 'turkey drumsticks and thighs'
/// counted 3,629 g of "Chicken, skin (drumsticks and thighs)" at 0.54. In
/// the ranker's token form (`_tokens` stems plurals).
const Set<String> _animals = {
  'chicken',
  'turkey',
  'beef',
  'pork',
  'lamb',
  'veal',
  'duck',
  'salmon',
  'tuna',
  'cod',
  'halibut',
  'trout',
  'tilapia',
  'haddock',
  'swordfish',
  'catfish',
  'anchovy',
};

/// The species-mismatch dock: a wrong animal is a wrong food, and it must
/// outweigh a shared cut word ('thigh', 'roast', 'tip'). Measured (audit 1,
/// P8 replay): exactly the 2 turkey drumstick/thigh lines left counted.
const double _speciesDock = 0.30;

/// The dock for a boneless record on a bone-in line (or a meat-only one on a
/// bone-in or skin-on line): the off-meat magnitude — the right animal, the
/// wrong cut.
const double _cutDock = 0.12;

/// The dock for a wrong-food record (analog, dish, composite): −0.25 left
/// "School Lunch, chicken nuggets" counted for 'whole chicken' at 0.627;
/// −0.40 puts it at 0.477. Measured: only those lines differ.
const double _wrongFoodDock = 0.40;

/// A token FDC writes with three or more capitals in a row is a brand
/// (SWANSON, POPEYES, REAL LEMON — and McDONALD'S, McFLURRY, whose lowercase
/// 'c' defeated an all-caps rule) unless the query names it. "USDA's" is a
/// programme note and NFS/NS are "not further specified", never brands.
final RegExp _brandToken = RegExp("[A-Za-z'&-]*[A-Z]{3,}[A-Za-z'&-]*");
const Set<String> _notBrands = {'NFS', 'NS'};

/// The brand tokens of [description] the query [queryLower] does not name.
List<String> brandTokensOf(String description, {String queryLower = ''}) => [
  for (final m in _brandToken.allMatches(description))
    if (!m[0]!.startsWith('USDA') &&
        !_notBrands.contains(m[0]) &&
        !queryLower.contains(m[0]!.toLowerCase()))
      m[0]!,
];

/// USER ANSWER #5 SWITCH (dried-for-fresh). Dropping count nouns from the
/// ranker's query ([rankCandidates]) also lifts a DRIED herb record over the
/// gate for a fresh line — 'oregano leaves' → "Spices, oregano, dried" (11
/// lines in audit 1: oregano 4, sage 4, tarragon 2, marjoram 1). False (the
/// default until the user answers) keeps the count noun in the query for a
/// dried record the line does not ask for, so those lines stay in `check`,
/// and the engine holds any fresh line an engine pick put on a dried or
/// ground spice ([freshHoldOf], `hold: dried_for_fresh`) — 'fresh oregano'
/// keys 'oregano', has no count noun, and A5's portion density would count
/// it on the dried record (25 lines, audit 3). True accepts both.
const bool allowDriedForFresh = false;

/// The hold a fresh [raw] takes on [description]: `cured_for_fresh` for a
/// cured record (a preserved meat — the 0249 fresh ham), `dried_for_fresh`
/// for a dried or ground one; null when the line is not fresh or the record
/// is (checkpoint 5: the ham was held under the herb's label).
String? freshHoldOf(String raw, String description) {
  final record = description.toLowerCase();
  if (!_asksFresh(raw)) {
    return null;
  }
  if (record.contains(RegExp(r'\bcured\b'))) {
    return 'cured_for_fresh';
  }
  if (freshHerbOnSpiceRecord(description)) {
    return null;
  }
  return record.contains(RegExp(r'\bdried\b')) ||
          (record.startsWith('spices,') &&
              record.contains(RegExp(r'\bground\b')))
      ? 'dried_for_fresh'
      : null;
}

/// Whether [raw] asks for a fresh food: "fresh", not "fresh grated" or
/// "fresh ground" (there the ground spice is the food).
bool _asksFresh(String raw) =>
    RegExp(r'\bfresh\b(?!\s+(grated|ground))').hasMatch(raw.toLowerCase());

/// The flagged APPROXIMATIONS the user accepted (docs/API.md): each
/// approximation rewrite's or rank-as item's normalized item
/// ([_queryRewrites], [_rankAs]) → the record
/// that rewrite's answer leads to (snapshot 11, every such line): pancetta
/// counted as bacon, Asiago as Parmesan, whole allspice berries as ground
/// allspice, lime zest as lemon peel, chen pi as orange peel, pepperoncini
/// as "Peppers, hot, pickled". A line on another record (a person's pick of
/// another record, "pancetta or bacon", which reads the whole phrase) is not
/// one; a person's confirm or pick of THIS record is — the record relation
/// is the approximation, whoever chose it (Run 046).
const Map<String, int> approximationRecords = {
  'pancetta': 168277,
  'asiago cheese': 170848,
  'allspice berries': 171315,
  'whole allspice berries': 171315,
  'lime zest': 167749,
  'chen pi': 169103,
  'pepperoncini': 2710095,
  'jarred banana peppers': 2710095,
  // v21 (J2/J5, approved as a group — each line is one veto): pinto, small
  // white and unnamed dried beans as navy beans, spicy greens as arugula
  // (the first green the line names), All-Bran as bran flakes, seven-grain
  // hot cereal as whole wheat hot cereal, fingerlings as red potatoes,
  // tapioca starch on the tapioca-pearl cup.
  'dried pinto beans': 173745,
  'dried beans': 173745,
  'dried white beans': 173745,
  'spicy greens': 169387,
  // v122 (M109 R4): assertive greens as kale (the first green the line
  // names).
  'assertive greens': 323505,
  'all-bran original cereal': 2708456,
  'seven-grain hot cereal mix': 171667,
  'fingerling potatoes': 2346402,
  'tapioca starch': 169717,
  // v30 (Q7 bone-in parts, ruled): flap meat (bottom sirloin) as top
  // sirloin. (Changed 2026-11-16, matcher v113, M100 W6: the turkey leg
  // quarters count on the leg record 171493, whose detail is now cached —
  // flagged, a quarter carries a back portion the leg record does not
  // describe; the drumsticks and thighs ARE the leg, unflagged.)
  'beef flap meat': 2727574,
  'turkey leg quarters': 171493,
  // v113 (M100 W9a; [_rankAs]): raw cube steak on raw top round.
  'cube steaks': 2646173,
  'cube steak': 2646173,
  // v113 (M100 W7a; [_rankAs]): yogurt cheese on strained low-fat yogurt.
  'low-fat yogurt cheese': 170903,
  // v113 (M100 W3; [_rankAs]): freekeh on dry bulgur.
  'cracked freekeh': 170688,
  'freekeh': 170688,
  // v32 (the live step: detail 169744 read, cup 172 g): cooked wheat
  // berries as cooked khorasan wheat.
  'cooked wheat berries': 169744,
  // v31 (Q7 groups, misc, anchovy paste, chorizo; ruled 2026-10-03).
  'kalamata olives': 2710090,
  'nicoise olives': 2710090,
  'ruby port': 2710692,
  'cream sherry': 2710692,
  'sweet marsala': 2710692,
  'mirin or sweet sherry': 2710692,
  'dry marsala': 175112,
  'fluid ounces champagne': 2710689,
  'kirsch': 2710699,
  'peach schnapps': 2710623,
  'almond extract': 173471,
  'coconut extract': 173471,
  'ancho chile powder': 171329,
  'chipotle chile powder': 170932,
  'ground chipotle powder': 170932,
  'kashmiri chile powder': 171329,
  'pul biber or ground dried aleppo pepper': 171329,
  'aji amarillo chile paste': 171186,
  'thai basil leaves': 2709780,
  'thai or italian basil leaves': 2709780,
  'meatloaf mix': 2514744,
  'duck fat': 173572,
  'chili oil': 2710180,
  'chinese black vinegar': 172241,
  'anchovy paste': 2706232,
  'anaheim chiles': 169394,
  'asian chili-garlic paste': 171186,
  'broccolini': 747447,
  'candied yams': 170071,
  'chicory or escarole': 168413,
  'cornichons': 2710078,
  'cubanelle peppers': 169394,
  'cubanelle pepper': 169394,
  'dried red beans': 173744,
  'italian sub rolls': 2707782,
  'jarred whole artichoke hearts in water': 2709766,
  'lyle s golden syrup': 168837,
  'montasio or aged asiago cheese': 170848,
  'new mexican pods': 169396,
  'ouzo': 2710699,
  'pastis or pernod': 2710699,
  'palm sugar': 2710260,
  'preserved lemon': 167749,
  'thai with salt preserved radish': 2710099,
  'asian chili-garlic sauce': 171186,
  'spanish-style chorizo': 174603,
  'spanish-style chorizo sausage': 174603,
  // v31 (Q6 (d)): star anise counted as anise seed.
  'star anise pods': 171316,
  'star anise pod': 171316,
  // v37 (C): Thai basil on basil, as 'thai or italian basil leaves'; Mexican
  // crema on full-fat sour cream (the 'crema mexicana or sour cream'
  // landing). Both lines are 0 g (no amount).
  'sprigs thai or italian basil': 2709780,
  'mexican crema': 2346387,
  // v37 S groups: the flagged stand-ins ([_rankAs]).
  'mirin': 2710692,
  'gochujang': 171186,
  'gochujang paste': 171186,
  'doenjang': 172442,
  'galangal': 169231,
  'culantro': 169997,
  'alcaparrado': 2710089,
  'multicolored nonpareils': 746784,
  'five-spice powder': 171332,
  'chinese five-spice powder': 171332,
  'garam masala': 170924,
  'sichuan peppercorns': 170931,
  'pink peppercorns': 170931,
  'canned chipotle chile in adobo sauce': 171186,
  'chipotle chile in adobo sauce': 171186,
  'skinless white fish fillets': 2684444,
  'herb': 170416,
  'herbs': 170416,
  'creme fraiche': 2346386,
  // v38: ya cai on salted mustard cabbage (its check passed; the request
  // table is in docs/API.md). Dry with their rank-as items (checks failed):
  // 'fennel fronds': 2709779,
  // v147 (lane G): xanthan gum on seed gums ([_rankAs]); whole farro on
  // the pearled record its own cached answer leads with (neither that
  // answer nor the cached 'farro' one holds another farro).
  'xanthan gum': 169045,
  'whole farro': 2710828,
  // v63 (M65 F5): R05 enabled ([_rankAs]).
  'jarred morello cherries': 167769,
  'ya cai': 169891,
  // v44 (S5 a / S6 a): the section stand-ins.
  'tawny port': 2710692,
  'port': 2710692,
  'salt-cured black olives': 2710090,
  'pods star anise': 171316,
  'rubbed sage': 170935,
  'fluid ounce peach schnapps': 2710623,
  'fluid ounces sparkling wine': 2710689,
  // v45 (A5): dairy-free sour cream on imitation sour cream ([_rankAs]).
  'dairy-free sour cream': 2705617,
  // v46 (the owner's 2026-10-07 rulings): A2 mascarpone on heavy cream, A3
  // potato starch on cornstarch, A4 brown rice flour on white rice flour
  // ([_rankAs]); A9 nutritional yeast stays on its own answer's top, FNDDS
  // 2710005 "Yeast" (0.565, counted) — the record unchanged, now flagged.
  'mascarpone cheese': 2346386,
  'mascarpone': 2346386,
  'potato starch': 169698,
  'brown rice flour': 790214,
  'nutritional yeast': 2710005,
  // v49 (M47 Q15 ii, Q26; [_rankAs]).
  'herbes de provence': 170938,
  'halloumi cheese': 2705720,
  'halloumi': 2705720,
  // v63 (M65 F7, F2/Q14; [_rankAs]): kombu on FNDDS "Seaweed, dried" (not
  // kelp-specific); ricotta salata on feta.
  'square piece kombu': 2709988,
  'ricotta salata': 173420,
  // v73 (M76, Q4 (a); [_rankAs]): kasseri on provolone.
  'kasseri cheese': 170850,
  // v76 (M79, Q9 (a); [_rankAs]): crystallized ginger on candied fruit.
  'crystallized ginger': 167781,
  // v93 (M91, Q7 (i) (a); [_rankAs]): doubanjiang on miso.
  'asian broad bean chili paste': 172442,
  'asian broad-bean chili paste': 172442,
  // v147 (lane M2; [_rankAs]): ajwain on dried thyme, the recipe's own
  // substitute.
  'ajwain': 170938,
  // v150 (lane R; [_rankAs]): unnamed boneless steaks on strip, the prep
  // note's first cut; yellow channa dal on dry green split peas.
  'boneless beef steaks': 2727572,
  'channa dal': 172428,
};

/// Whether the food [fdcId] ([description]) on the line [raw], whose
/// normalized item is [item], is a flagged approximation: the record an
/// approximation rewrite led to ([approximationRecords]), or a fresh herb
/// line on its dried spice record ([freshHerbOnSpiceRecord]). The matches
/// body's `gram_basis` says the first as "· approximation (counted as …)";
/// a fresh herb's basis says "· approximate (dried herb record for a fresh
/// herb)" instead (`gramBasisFor` reads it first).
bool isApproximation({
  required String item,
  required String raw,
  required int? fdcId,
  required String? description,
}) =>
    fdcId != null &&
    (approximationRecords[item] == fdcId ||
        (description != null && freshHerbLine(raw, description)));

/// Whether the line [raw] asks for a fresh herb and [description] is that
/// herb's dried spice record ([freshHerbOnSpiceRecord]): the engine sizes
/// the line as the user ruled on 2026-09-28 (Q2) and its basis says "·
/// approximate (dried herb record for a fresh herb)".
bool freshHerbLine(String raw, String description) =>
    _asksFresh(raw) && freshHerbOnSpiceRecord(description);

/// Fresh herbs FDC has no fresh record of — no cached answer holds one
/// (snapshot 11: every answer for oregano, sage, tarragon, marjoram and
/// chervil, 'leaves' or not, holds only the "Spices," record).
const Set<String> _herbsWithoutFreshRecord = {
  'oregano',
  'sage',
  'tarragon',
  'marjoram',
  'chervil',
};

/// Whether [description] is the "Spices, X, dried" (or ground) record of a
/// herb in [_herbsWithoutFreshRecord] — the only records any cached answer
/// files such a herb second in (so reading the class and the form changed
/// no line of the library: removed, v13 refix). A fresh line of one COUNTS
/// on it: a flagged APPROXIMATION the user ruled on 2026-09-28 (docs/API.md)
/// — the dried leaf is several times as nutrient-dense per gram as the
/// fresh one, and the fresh volume is sized by the dried record's own
/// portions (a sprig 0 g, a leaf count no grams). A line offering the dried
/// form ("1 tablespoon minced fresh oregano or 1 teaspoon dried",
/// albóndigas) is never held either. v12 held 57 such rows `dried_for_fresh`.
bool freshHerbOnSpiceRecord(String description) {
  final segments = description.toLowerCase().split(',');
  return segments.length > 1 &&
      _herbsWithoutFreshRecord.contains(segments[1].trim());
}

/// The query tokens a candidate is scored against: [tokens] less its count
/// nouns (and 'rib' after celery) when another token remains. A count noun
/// is how the food is counted, never the food, yet it cost the coverage of
/// every record — "Thyme, fresh" scored 0.48 for 'thyme leaves' and 'lemon
/// wedges' held "Lemon, raw" at 0.49 (audit 2: 199 right check lines).
///
/// A fish fillet keeps 'fillet' when the line names no species ('white fish
/// fillets'): without it 'white' alone lifted "Fish, sucker, white, raw" —
/// one freshwater species — from check to counted (2 lines, refix round 2).
///
/// Nor may the cap leave only a dish word: 'curry leaves' as 'curry' scored
/// every curry dish 0.89 (audit 4). ('half' stays a count noun: kept, it
/// sent breast halves and spiral-sliced half hams to check; the fresh half
/// ham it lifted onto a cured record is held by [freshHoldOf].)
///
/// A count noun that IS an alternative's food stays: the spice of "ground
/// cloves or allspice" (0241), whose 'ground cloves' names nothing else
/// ([headNounOf] finds no head in it). Dropped, the whole phrase covered
/// allspice fully and counted the second alternative (checkpoint 5 review,
/// once 'or' stopped costing coverage).
Set<String> _countedTokens(Set<String> tokens, String query) {
  final named = {
    for (final alternative in query.split(' or '))
      if (alternative.contains(' ') && headNounOf(alternative) == null)
        ..._tokens(alternative),
  };
  final drop = {
    for (final noun in _countNouns)
      if (!named.contains(_singular(noun))) _singular(noun),
    if (tokens.contains('celery')) 'rib',
  };
  if (tokens.contains('fish')) {
    drop.remove(_singular('fillet'));
  }
  final kept = tokens.difference(drop);
  final dishOnly = kept.every(
    (token) => _dishMarkers.any((marker) => _singular(marker) == token),
  );
  // An empty set is dish-only too: a query of count nouns alone ("3 cloves",
  // typed) keeps its tokens — the coverage would divide by zero.
  return dishOnly ? tokens : kept;
}

/// USER QUESTION SWITCH (connector tokens, checkpoint 5 — measured apart).
/// True (the audit's recommendation) drops 'or' and 'and' from the query's
/// and every record's tokens: 'or' capped every "A or B" line and credited
/// FDC's own "X or Y" descriptions ("canola or vegetable oil" counted a
/// Spanish rice mix "…canola/vegetable oil blend or…"), and the 'and' of
/// "lean and fat" cost that record precision against "lean only" (68 lines
/// flip to lean and fat — the user may veto that list). False scores them
/// as words, as before.
const bool connectorTokensDropped = true;

/// The connector words [connectorTokensDropped] drops.
const Set<String> _connectorTokens = {'or', 'and'};

/// Coverage-only synonyms, in the ranker's stem form: the corpus's word
/// covers the one FDC files it under. (A 'chil' entry for the old stem of
/// 'chiles' went with it: v12 stems the plural to 'chile'.)
/// ('chili' and 'chily' were measured too: neither moved a recorded answer
/// of the library, so they are not here.)
/// Measured on the checkpoint-5 gate band: 45 right chile lines sat at
/// 0.495, and lemon zest scored "Lemon, raw" over "Lemon peel, raw".
/// (cremini → crimini was measured too: it raised 19 counted cremini lines
/// from 0.525 to 0.95 and moved no food, bucket or gram, so it is not here.)
const Map<String, String> _coverageSynonyms = {
  'chile': 'pepper',
  'zest': 'peel',
  // V8 is FDC's "Tomato and vegetable juice, 100%": once 'juices' stemmed
  // to 'juice' (v12), "Beverages, V8 V-FUSION Juices, Tropical" took the two
  // V8 juice lines (0028, 0286) at 0.48 with no grams.
  'v8': 'vegetable',
};

/// Qualifiers FDC's ground-spice records never carry ("Spices, paprika" is
/// sweet, smoked or hot): not counted against a 'Spices,' record. Never
/// globally — smoked is a fish's identity, sweet a potato's. ('hungarian'
/// and 'spanish' moved no recorded answer of the library.)
final Set<String> _spiceQualifiers = {
  for (final word in const ['smoked', 'sweet', 'ground', 'hot'])
    _singular(word),
};

/// Variety and descriptor words no FDC record of the food carries, measured
/// one at a time on the gate band with 0 wrong lines counted: not counted
/// against coverage when uncovered and not the head ('red plums' is plums).
/// 'skinless' (checkpoint 6) only once "Lomi salmon" is a dish
/// ([_dishMarkers]); not 'whole' (it moved egg yolks).
final Set<String> _noCreditWords = {
  for (final word in const [
    'skinless',
    'english',
    'plum',
    'slivered',
    'thread',
    'pecorino',
    'littleneck',
    'ripe',
    'prewashed',
    'mcintosh',
    'pearl',
    'seedless',
    'unseasoned',
  ])
    _singular(word),
};

/// The [_noCreditWords] that name a VARIETY of the food: credited only on a
/// record that names no variety of its own — every word it adds is plain
/// ([_plainVarietyTokens]). FDC files Fuji and Gala apples but no McIntosh:
/// 'mcintosh' left the denominator of "Apples, fuji, with skin, raw" too,
/// and 1005's McIntosh apples counted as Fuji at 0.91 (checkpoint 5
/// review).
final Set<String> _noCreditVarieties = {
  for (final word in const ['mcintosh', 'english', 'littleneck'])
    _singular(word),
};

/// The words a record may add and still name no variety of its own.
final Set<String> _plainVarietyTokens = {
  for (final word in const [
    ..._plainFormTokens,
    'with',
    'without',
    'skin',
    'peel',
    'peeled',
    'fresh',
    'nfs',
  ])
    _singular(word),
};

/// The words of a HOT pepper record, which alone take the chile → pepper
/// credit ([_coverageSynonyms]): FNDDS files sweet bell peppers without
/// 'sweet' — "Peppers, red, cooked" (2709977) took the credit over "Peppers,
/// hot chile, sun-dried" for a Thai red chile (0551, 0053, 0523, 0547;
/// checkpoint 5 review).
final Set<String> _hotPepperTokens = {
  for (final word in const [
    'hot',
    'chili',
    'chile',
    'chilies',
    'chiles',
    'jalapeno',
    'jalapenos',
    'serrano',
    'poblano',
    'ancho',
    'chipotle',
    'habanero',
    'cayenne',
    'guajillo',
    'pasilla',
    'arbol',
  ])
    _singular(word),
};

/// The comma segments of [description], lowercased.
Iterable<String> _segments(String description) =>
    description.toLowerCase().split(',').map((segment) => segment.trim());

/// The cut an imported record names: its first segment after 'imported'
/// that is not a descriptor ("Lamb, New Zealand, imported, fore-shank, …" →
/// 'fore-shank'). 'imported' is docked only when a domestic record in the
/// same answer files that cut: the 85% ground beef has one, but no domestic
/// fore-shank exists, and the dock sent 1192's lamb shanks to a leg roast
/// (checkpoint 5).
String? _importedCut(String description) {
  final segments = _segments(description).toList();
  final at = segments.indexOf('imported');
  for (final segment in at < 0 ? const <String>[] : segments.skip(at + 1)) {
    if (!const {'grass-fed', 'fresh', 'frozen'}.contains(segment)) {
      return segment;
    }
  }
  return null;
}

/// Ranks [candidates] against the normalized [query].
///
/// Score = token overlap between the query and the candidate description
/// (how much of the query the description covers, discounted by how much
/// extra specificity the description adds), plus a data-type nudge
/// (Foundation is the highest-quality analysis set), a full-coverage
/// bonus, and modified-form tiebreaks (see [_modifiedFormTokens]).
List<RankedCandidate> rankCandidates(
  String query,
  List<FdcCandidate> candidates, {
  bool canned = false,
  bool skinOn = false,
  bool skinless = false,
  bool unbleached = false,
  bool dropConnectors = connectorTokensDropped,
}) {
  Set<String> tokensOf(String text) => dropConnectors
      ? _tokens(text).difference(_connectorTokens)
      : _tokens(text);
  // A can or jar on the line is the canned record's word, ranked but never
  // searched: 7 canned-bean lines counted dry or raw beans (audit 3, N1).
  // A bone-in bird cut is sold skin-on ([impliesSkinOn]), ranked the same way.
  final allTokens = {
    ...tokensOf(query),
    if (canned) 'canned',
    if (skinOn) 'skin',
    // v115 (M102): [namesUnbleached], ranked the same way.
    if (unbleached) 'unbleached',
  };
  final cooked = allTokens.any(_cookingWords.contains);
  if (allTokens.isEmpty || candidates.isEmpty) {
    return const [];
  }
  final countedTokens = _countedTokens(allTokens, query);
  final head = headNounOf(query);
  final queryWords = _words(query);
  // The cuts some record files WITHOUT 'imported' ([_importedCut]).
  final domesticSegments = {
    for (final candidate in candidates)
      if (!_tokens(candidate.description).contains('imported'))
        ..._segments(candidate.description),
  };
  // Whether some record files the head in its FIRST segment ("Oysters,
  // raw"): then a [_varietyHosts] record naming it only later is a variety
  // of the host food, not the food.
  final headFiledFirst =
      head != null &&
      candidates.any(
        (c) => _keyTokens(c.description.split(',').first).contains(head),
      );
  final ranked = <RankedCandidate>[];
  for (final candidate in candidates) {
    final descriptionTokens = tokensOf(candidate.description);
    if (descriptionTokens.isEmpty) {
      continue;
    }
    // A fresh herb FDC has no fresh record of counts on its dried spice
    // ([freshHerbOnSpiceRecord]): its count noun goes, as for any record.
    final queryTokens =
        !allowDriedForFresh &&
            descriptionTokens.contains('dried') &&
            !allTokens.contains('dried') &&
            !freshHerbOnSpiceRecord(candidate.description)
        ? allTokens
        : countedTokens;
    // A negated word covers nothing the query names: "…dried (desiccated),
    // not sweetened" counted for 'sweetened coconut'. It still weighs on
    // precision, so a record gains nothing from what it is not.
    final negated = {
      for (final match in _negated.allMatches(
        candidate.description.toLowerCase(),
      ))
        _singular(match[1]!),
    };
    // FDC's "Spices," and "Beverages," are its classes, not the food: once
    // v12 stemmed them 'spice' and 'beverage' (not 'spic', 'beverag'), the
    // class covered "five-spice powder" ("Spices, chili powder" counted for
    // it, 10 lines) and took the ready-to-drink dock ([_modifiedFormTokens])
    // on "Beverages, coffee, instant, regular, powder". A later segment's
    // word ("Spices, pumpkin pie spice") is the food's own, and a query
    // naming the class ('spices pepper black', a rewrite target) keeps it.
    final segments = candidate.description.toLowerCase().split(',');
    final first = segments.first.trim();
    final classWord =
        _classSegments.contains(first) &&
            !queryWords.contains(first) &&
            !_tokens(segments.skip(1).join(',')).contains(_singular(first))
        ? _singular(first)
        : null;
    final own = descriptionTokens.difference({...negated, ?classWord});
    // Coverage credits (checkpoint 5): a word FDC files under another word
    // covers it ([_coverageSynonyms]); a word no record of the food carries
    // leaves the denominator when uncovered and not the head — a qualifier
    // on a 'Spices,' record ([_spiceQualifiers]) or a variety or descriptor
    // word ([_noCreditWords]). Precision stays the LITERAL overlap.
    // A sweet record takes no synonym credit — a sweet pepper is no chile:
    // the credit lifted "whole dried red chile" onto "Peppers, sweet, red,
    // freeze-dried" (0525, 0545; judged wrong). The chile credit goes to a
    // hot pepper record only: FNDDS's sweet bell peppers do not say sweet.
    bool synonymCovers(String token) {
      final synonym = _coverageSynonyms[token];
      return synonym != null &&
          own.contains(synonym) &&
          !own.contains('sweet') &&
          (synonym != 'pepper' || own.any(_hotPepperTokens.contains));
    }

    // v154: a query's "un-X" is covered by a record's "not X":
    // "unsweetened" coconut is SR 170170 "Nuts, coconut meat, dried
    // (desiccated), not sweetened". Reach: 6 lines of the other sources'
    // recipes, none of the ATK library.
    final covered = {
      for (final token in queryTokens)
        if (own.contains(token) ||
            synonymCovers(token) ||
            (token.startsWith('un') && negated.contains(token.substring(2))))
          token,
    };
    final spice = candidate.description.toLowerCase().startsWith('spices,');
    // A credited word leaves the denominator only of a record of the food:
    // one that carries the head ("Tofu, raw, firm" covered 'firm' of 'firm
    // mcintosh apples' and overtook "Apple, raw", checkpoint 5 review) — and,
    // for a variety word, names no variety of its own.
    final ofTheFood =
        covered.isNotEmpty &&
        (head == null || _carriesHead(candidate.description, head));
    final ownVariety = own.any(
      (token) =>
          !queryTokens.contains(token) &&
          token != head &&
          !_plainVarietyTokens.contains(token),
    );
    // Nor on a line that names no species ('skinless white fish fillets':
    // 'white' alone covers "Fish, sucker, white, raw"), as for 'fillet'
    // ([_countedTokens]).
    final uncredited = !ofTheFood || head == 'fish'
        ? 0
        : queryTokens
              .where(
                (token) =>
                    !covered.contains(token) &&
                    token != head &&
                    ((_noCreditWords.contains(token) &&
                            !(ownVariety &&
                                _noCreditVarieties.contains(token))) ||
                        (spice && _spiceQualifiers.contains(token))),
              )
              .length;
    final coverage = covered.length / (queryTokens.length - uncredited);
    final precision =
        queryTokens.intersection(own).length / descriptionTokens.length;
    var score = 0.65 * coverage + 0.2 * precision;
    if (coverage == 1) {
      score += 0.1;
    }
    score += switch (candidate.dataType) {
      'Foundation' => 0.1,
      'SR Legacy' => 0.05,
      // FNDDS values are recipe-CALCULATED, not directly analyzed, so it sits
      // just below SR Legacy for raw single ingredients — but it's the right
      // (and often only) layer for cooked/composite lines ("chicken broth",
      // "escarole, cooked"), so it wins there on the name match alone.
      'Survey (FNDDS)' => 0.04,
      _ => 0.0,
    };
    for (final token in descriptionTokens) {
      if (queryTokens.contains(token) || token == classWord) {
        continue;
      }
      if (_baseFormChangeTokens.contains(token)) {
        score -= 0.25;
      } else if (_offMeatTokens.contains(token)) {
        score -= 0.12;
      } else if (_modifiedFormTokens.contains(token) &&
          // 'white' is an egg's part; on rice, onions or cornmeal it is a
          // variety ([_varietyDock] below): as a modified form it sent '1
          // cup long-grain rice' (0005) to brown rice (checkpoint 5).
          (token != 'white' || descriptionTokens.contains('egg'))) {
        score -= 0.06;
      }
    }
    // An unasked 'liquid' docks as a modified form only as the record's own
    // FORM, a description segment of its own: "Baking chocolate,
    // unsweetened, liquid" (472 kcal) tied the squares (642) at 0.90 under
    // 'unsweetened chocolate' and won (10 lines, v17). Never FDC's canned
    // wording, "solids and liquids" or "(liquid expressed …)".
    if (!queryTokens.contains('liquid') &&
        candidate.description
            .toLowerCase()
            .split(',')
            .any((segment) => segment.trim() == 'liquid')) {
      score -= 0.06;
    }
    // Reconstitutable-concentrate penalty (substring, query-gated). One dock is
    // enough — "bouillon cubes" is a single concept, not two errors.
    final descriptionLower = candidate.description.toLowerCase();
    final queryLower = query.toLowerCase();
    for (final marker in _concentrateMarkers) {
      if (descriptionLower.contains(marker) && !queryLower.contains(marker)) {
        score -= 0.25;
        break;
      }
    }
    // Meat-analog / prepared-dish penalty (whole-word, query-gated). A recipe's
    // raw ingredient is not a soy analog or a finished dish built from it. One
    // dock, base-form magnitude — a wrong food, not a modified form.
    final descriptionWords = _words(candidate.description);
    // 'sandwich' never docks a sandwich COOKIE: FDC files Oreos as
    // "Cookie, chocolate sandwich" (recorded 2026-09-08).
    final cookieRecord =
        descriptionWords.contains('cookie') ||
        descriptionWords.contains('cookies');
    // A marker the query itself names (any number: 'buns' names 'bun') is
    // the food, not a dish — and FDC files buns under "Rolls, hamburger…",
    // so bun and roll gate each other.
    final queryKeys = _keyTokens(query);
    bool queryNames(String marker) {
      final key = _keyWord(marker);
      if (queryWords.contains(marker) || queryKeys.contains(key)) {
        return true;
      }
      // 'carrot baby food' names FDC's "Babyfood, …" and "Baby Toddler …".
      if ((key == 'babyfood' || key == 'toddler') &&
          queryLower.contains('baby food')) {
        return true;
      }
      return (key == 'bun' && queryKeys.contains('roll')) ||
          (key == 'roll' && queryKeys.contains('bun'));
    }

    final wrongFood =
        _meatAnalogMarkers
            .followedBy(_dishMarkers)
            .followedBy(_compositeMarkers)
            .any(
              (marker) =>
                  descriptionWords.contains(marker) &&
                  !queryNames(marker) &&
                  !(cookieRecord && marker.startsWith('sandwich')),
            ) ||
        _compositePhrases.any(
          (phrase) =>
              descriptionLower.contains(phrase) && !queryLower.contains(phrase),
        ) ||
        // A salad named for the food — "Salmon salad", "Egg salad" — is a
        // dish of it; 'salad' alone is no marker ("Salad dressing,
        // mayonnaise" is mayonnaise). (Sparing a query that says 'salad'
        // changed no recorded answer: removed, refix round 2.)
        (head != null &&
            RegExp(
              '\\b${RegExp.escape(head)}s? salad\\b',
            ).hasMatch(descriptionLower));
    var docked = wrongFood;
    if (wrongFood) {
      score -= _wrongFoodDock;
    }
    if (descriptionTokens.any(_plainFormTokens.contains)) {
      score += 0.02;
    }
    // "Dry roasted" is how nuts are sold, not a cooking the line skipped.
    if (!cooked &&
        !RegExp('dry[- ]roasted').hasMatch(descriptionLower) &&
        (descriptionTokens.any(_cookStateTokens.contains) ||
            (candidate.dataType == 'Survey (FNDDS)' &&
                descriptionTokens.contains(_fnddsCooked)) ||
            descriptionLower.contains('from dried'))) {
      score -= _cookStateDock;
    }
    if (varietyDockOn) {
      for (final token in descriptionTokens) {
        if ((_varietyWords.contains(token) ||
                (token == 'white' && !descriptionTokens.contains('egg'))) &&
            !queryTokens.contains(token) &&
            _defaultVariety[head] != token &&
            (token != 'imported' ||
                domesticSegments.contains(
                  _importedCut(candidate.description),
                ))) {
          score -= _varietyDock;
        }
      }
    }
    // A bone-in cut is not the boneless record: the ranker read 'bone-in'
    // as the form word 'in', so "Chicken, thigh, boneless, skinless, raw"
    // counted for bone-in thighs (audit 1: 7 lines). "Meat only" is neither
    // bone-in nor skin-on: 2 whole bone-in turkey breasts (6,350 g) counted
    // on "Turkey, whole, breast, meat only, raw" (audit 3, A9). (A skin-on
    // line on a skinless record changed no line of the library, audit 4.)
    if ((queryLower.contains('bone-in') &&
            descriptionWords.contains('boneless')) ||
        ((queryLower.contains('bone-in') || queryLower.contains('skin-on')) &&
            !skinless &&
            descriptionLower.contains('meat only')) ||
        // A skinned line is not "meat and skin" ([removesSkin]): once the
        // connectors stopped costing precision, "whole chicken legs … skin
        // removed" (0150) tied with and took the skin-on leg (refix round 1).
        // A line that names the skin ("skin-on thighs, … skin removed",
        // 0461) keeps its skin-on pick.
        (skinless &&
            !allTokens.contains('skin') &&
            descriptionLower.contains('meat and skin'))) {
      score -= _cutDock;
    }
    final queryAnimals = queryTokens.intersection(_animals);
    if (queryAnimals.isNotEmpty &&
        descriptionTokens.intersection(queryAnimals).isEmpty &&
        descriptionTokens.any(_animals.contains)) {
      score -= _speciesDock;
      docked = true;
    }
    // The ingredient's head noun must be in the record. Docked uniformly
    // even when NO candidate carries it: that is exactly what stops 156 g of
    // "Lentils, dry" counting for 'dry sherry'. Never excludes a candidate —
    // the sheet still shows the top one, held in `check`.
    if (head != null &&
        (!_carriesHead(candidate.description, head) ||
            _leavesOf(candidate.description, head, queryLower) ||
            _hostVariety(candidate.description, head, headFiledFirst))) {
      score -= 0.30;
      docked = true;
    }
    // A brand the query did not name — a wrong food's worth: at −0.25 a
    // McFlurry "with OREO cookies" still counted at 0.63 for 'oreo cookies'.
    // Safe only WITH the head-noun dock: alone it handed "Soup, SWANSON,
    // beef broth" to a beef-and-mushroom soup.
    if (brandTokensOf(
      candidate.description,
      queryLower: queryLower,
    ).isNotEmpty) {
      score -= _wrongFoodDock;
      docked = true;
    }
    ranked.add(
      RankedCandidate(
        candidate: candidate,
        confidence: score.clamp(0.0, 1.0),
        docked: docked,
      ),
    );
  }
  // Two kinds of exact tie are broken toward the plainer record: the cut's
  // lean-and-fat record over "lean only" (the user's default for an
  // unqualified cut — 6 country-style rib lines tie 167895 with 168305 at
  // 0.5214, above the gate), and the record naming fewer cookings
  // ("Kielbasa, fully cooked, unheated" over
  // "…, grilled" at 0.79, 3 lines). v11, both fleets. Any other exact tie
  // still falls to FDC's order: 310 of the 1,818 cached
  // answers change their top pick when reversed ("bell pepper" green or
  // yellow at 0.97), a known ceiling. (Sparing a line that says "lean" or
  // names a cooking from either tie-break moved no line of the library and
  // no top pick of the recorded answers but the unsearched "90 percent lean
  // ground sirloin": removed, refix round 2.)
  int tieRank(RankedCandidate r) {
    final words = _words(r.candidate.description);
    return (words.contains('only') && words.contains('lean') ? 1 : 0) +
        words.where(_cookingWords.contains).length;
  }

  ranked.sort((a, b) {
    final byScore = b.confidence.compareTo(a.confidence);
    return byScore != 0 ? byScore : tieRank(a).compareTo(tieRank(b));
  });
  return ranked;
}

/// Foods FDC files varieties of under a food noun of their own: "Mushroom,
/// oyster" and "Mushroom, king oyster" are mushrooms. '24 oysters …' (1184,
/// Roasted Oysters on the Half Shell) ranked "Mushroom, oyster" 0.95 over
/// "Oysters, raw" 0.91 (v12 review, both fleets: the v12 entry claimed this
/// dock but never wrote it). A general rule — any record whose first
/// segment is another noun — moved other cached top picks; this set moves
/// only the oysters answer's (measured on the 1,859 answers of snapshot 11).
const Set<String> _varietyHosts = {'mushroom'};

/// Whether [description] is a [_varietyHosts] record ("Mushroom, oyster")
/// naming [head] only past its first segment while another record of the
/// answer files [head] first ([headFiledFirst]).
bool _hostVariety(String description, String head, bool headFiledFirst) {
  if (!headFiledFirst) {
    return false;
  }
  final first = _keyTokens(description.split(',').first);
  return first.any(_varietyHosts.contains) && !first.contains(head);
}

/// Words a macro-complete record lower in the ranking may add to the top
/// pick and still be the same food: a form, never another food.
///
/// ('regular', 'whole', 'plain' and 'dry' were here too: none changed a line
/// of the library, audit 4 P9.)
const Set<String> _fallbackFormTokens = {'nfs', 'raw', 'mature', 'seed'};

/// Whether [candidate] may stand in for the top pick [top] (which lacks
/// macros) on [query]: every word it adds beyond the top pick and the query
/// is a form word. The docked flag caught none of the 11 wrong stand-ins
/// ("Cabbage, napa, cooked", "Black bean salad", "Watermelon, rind") — none
/// was docked (audit 3).
bool sameFoodAsTop(String query, String top, String candidate) {
  // FDC's parentheticals are notes ("(Includes foods for USDA's Food
  // Distribution Program)", "(0% moisture)"), not the food.
  String own(String text) => text.replaceAll(RegExp(r'\([^)]*\)'), ' ');
  return _tokens(own(candidate))
      .difference(_tokens(own(top)))
      .difference(_tokens(query))
      .every(
        (token) => _fallbackFormTokens.any((form) => _singular(form) == token),
      );
}

/// The rewrite table's keys. Every key must be a normalized item exactly as
/// [normalizeItem] produces it — a key the normalizer would rewrite first is
/// dead (pinned by a test): 'crushed red pepper' once sat in the table while
/// the line normalized to 'red pepper' and searched the vegetable.
@visibleForTesting
Iterable<String> get queryRewriteKeys => _queryRewrites.keys;

/// Whether the records tied at the top of a core's answer (the engine's
/// `lineSearchFor`) are one food as far as the label goes: their energy per
/// 100 g within 15 % of each other
/// (salt's two records, 0 and 0; not "Olives, black" 115 and "Olives,
/// green" 145 for Castelvetrano olives). A spread within 15 % still lifts
/// the first: Biscoff reads "Cookies, fortune" (378) beside gingersnaps
/// (416) and molasses cookies (430).
/// Energy as the totals count it: published (208, else 958, else 957), else
/// 4/9/4 of protein (203), fat (204, else 298) and carbohydrate (205).
/// v156 ([silent]): a record that publishes none of those (a Foundation record
/// of minerals only: "Pasta, dry, enriched, spaghetti") has no voice in it. For
/// a line in doubt only (engine `_coreLifts`): without it such a record counts
/// 0, and a line already counted keeps the food it has ("extra-crunchy peanut
/// butter"). A record that carries no figures at all counts 0 either way.
bool agreeOnEnergy(List<FdcCandidate> records, {bool silent = false}) {
  final kcal = [
    for (final r in records)
      if (r.nutrientsPer100g case final n?) ...[
        if (!silent ||
            const [
              '208',
              '958',
              '957',
              '203',
              '204',
              '298',
              '205',
            ].any(n.containsKey))
          n['208'] ??
              n['958'] ??
              n['957'] ??
              4 * (n['203'] ?? 0) +
                  9 * (n['204'] ?? n['298'] ?? 0) +
                  4 * (n['205'] ?? 0),
      ] else
        0.0,
  ];
  if (kcal.length < 2) {
    return true;
  }
  final high = kcal.reduce((a, b) => a > b ? a : b);
  final low = kcal.reduce((a, b) => a < b ? a : b);
  return high - low <= 0.15 * high;
}
