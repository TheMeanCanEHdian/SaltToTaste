// Real corpus lines wrap across adjacent literals; the tables keep each
// corpus line verbatim, one literal per entry.
// ignore_for_file: lines_longer_than_80_chars

// Matcher v73 (batch M73 — flags and flavourings; matcherVersion 71;
// prep50 design_v2 §2 M73, decided under the 2026-10-07 standing
// authorization; zero requests; no step read): pD C3 makrut lime leaves and
// the Lapsang smoking tea join the zero-nutrient flavourings (matcher
// `isZeroNutrientFlavouring`, the normalized items as the corpus prints
// them); pD C4 the Dijon (326698) and porcini (168436) stand-ins say so and
// pE R-E4 the 8-inch lumpia sheet on SR 172802 says what it counts (engine
// `trimStandInFlagOf`, flag only) — and, by the orchestrator's ruling R1
// (2026-10-18), whole-grain mustard on 326698 says so too; critic F7
// "raspberries and/or
// blackberries" reads the cached raw raspberries (matcher `_rankAs`).
// Every computed row is the fresh compute of the WHOLE recipe (sections
// first) over recorded real FDC answers (FixtureProvider; the 5 searches
// these recipes ask added --from-db from snapshot 27, JSON-equal, 0 existing
// entries changed); the tables are generated from the fresh computes of
// this tree and of 4dbb551 (fix73/gen73.py): a row in `_reach` differs
// between them, every row in `_unmoved` is equal on both. The replay-row
// lists (`_dijon`, `_wholeGrain`, `_otherMustard`, `_porcini`, `_shiitake`,
// `_wrappers`) are every v72 replay row (rp43 on snapshot 27) on 326698,
// 168436 and 172802 — the counts 70 / 16 / 7 / 15 / 7 / 3 — each read here
// on its real corpus line. Synthesized inputs: none. Never the network.

import 'dart:convert';
import 'dart:io';

import 'package:logging/logging.dart';
import 'package:salt_server/src/config.dart';
import 'package:salt_server/src/db/salt_database.dart';
import 'package:salt_server/src/handlers/nutrition_handlers.dart';
import 'package:salt_server/src/nutrition/engine.dart';
import 'package:salt_server/src/nutrition/matcher.dart';
import 'package:salt_server/src/nutrition/nutrients.dart';
import 'package:salt_shared/salt_shared.dart';
import 'package:test/test.dart';

import 'support/corpus.dart';
import 'support/fdc_fixtures.dart';

const _source = 'atk-tv-2023';

/// (file, section title, position, raw, fdc id, description, confidence,
/// grams, status, hold, kcal, basis) — a row of the fresh compute.
typedef _Row = (
  String,
  String?,
  int,
  String,
  int?,
  String,
  String,
  String?,
  String,
  String?,
  String,
  String?,
);

/// (file, section title, position, raw) — a replay row's real line.
typedef _Line = (String, String?, int, String);

const _dijonFlag =
    'approximate (FDC holds no Dijon mustard — counted as prepared yellow '
    'mustard)';
// R1 (the orchestrator's ruling, 2026-10-18): §2's "no whole-grain record"
// read as no whole-grain MUSTARD record — the Dijon text's form.
const _wholeGrainFlag =
    'approximate (FDC holds no whole-grain mustard — counted as prepared '
    'yellow mustard)';
const _porciniFlag =
    'approximate (FDC holds no porcini — counted as dried shiitake)';
const _lumpiaFlag =
    "approximate (USDA SR 172802's 7-inch egg-roll wrapper, 32 g a sheet — "
    'FDC holds no 8-inch lumpia or spring-roll sheet and no label read '
    'prints a size (L49); the thin lumpia sheet likely weighs less)';

const _guayTiew =
    '0011-guay-tiew-tom-yum-goong-thai-hot-and-sour-noodle-soup-with-shrimp.yaml';
const _panang = '0551-panang-beef-curry.yaml';
const _spareribs = '0615-oven-barbecued-spareribs.yaml';
const _pannaCotta =
    '0926-buttermilk-vanilla-panna-cotta-with-berries-and-honey.yaml';
const _lumpia = '1194-lumpiang-shanghai-with-seasoned-vinegar.yaml';

/// Every recipe the tables hold, computed in this order.
const List<String> _files = [
  _guayTiew,
  _panang,
  _spareribs,
  _pannaCotta,
  _lumpia,
  '0508-shu-mai-steamed-chinese-dumplings.yaml',
  '0506-pork-and-cabbage-dumplingswor-tip.yaml',
  '0038-foolproof-vinaigrette.yaml',
  '0017-creamy-mushroom-soup.yaml',
  '0172-braised-turkey.yaml',
  '0198-crispy-pan-fried-pork-chops.yaml',
  '0603-grilled-stuffed-pork-tenderloin.yaml',
  '0050-brussels-sprout-salad-with-warm-mustard-vinaigrette.yaml',
  '0521-fried-rice-with-shrimp-pork-and-shiitakes.yaml',
];

/// [grams] of [fdcId]'s energy as the totals read it (its nutrient
/// sibling's where it has one).
double _ofFood(SaltDatabase db, int fdcId, double grams, IngredientLine line) {
  final sibling = nutrientSiblings[fdcId];
  final food = knownFood(db, sibling ?? fdcId, line: line)!;
  for (final number in nutrientDefs.first.fdcNumbers) {
    if (food.nutrientsPer100g[number] case final per100?) {
      return per100 * grams / 100;
    }
  }
  return kcalPer100g(food) * grams / 100;
}

/// The row's GROSS energy — the replay's column 17 (rp43 `contribution`):
/// a child row its child's batch energy × its share, a rendered row its
/// parts, nothing for a skipped, held, below-the-gate or record-less row.
double _kcal(SaltDatabase db, IngredientMatchRow r, IngredientLine line) {
  if (r.status == 'skipped') {
    return 0;
  }
  if (r.childRecipeId != null) {
    final n = db.nutritionFor(r.childRecipeId!);
    if (const {'choose_recipe', 'nested_recipe'}.contains(r.hold) ||
        r.childShare == null ||
        n == null) {
      return 0;
    }
    return (batchTotalsOf(n)['energy'] ?? 0) * r.childShare!;
  }
  final grams = r.grams;
  if (r.fdcId == null ||
      grams == null ||
      grams <= 0 ||
      (r.status == 'auto' &&
          (belowConfidenceGate(r.confidence) || r.hold != null)) ||
      noRecordHolds.contains(r.hold)) {
    return 0;
  }
  if (r.parts != null && r.gramSource != 'override') {
    return [
      for (final p in jsonDecode(r.parts!) as List)
        _ofFood(
          db,
          (p as Map)['fdc_id'] as int,
          (p['grams'] as num).toDouble(),
          line,
        ),
    ].fold(0, (n, k) => n + k);
  }
  return _ofFood(db, r.fdcId!, grams, line);
}

// GENERATED by fix73/genlists.py (R1: split by fix73/c3/genlists_r1.py) from the v72 replay rows (rp43 on snapshot 27): every row on the three records.
/// The 70 replay rows (v72) on Foundation 326698 whose line names Dijon — each gains the flag.
const List<_Line> _dijon = [
  ('0038-foolproof-vinaigrette.yaml', null, 3, '½ teaspoon Dijon mustard'),
  (
    '0039-spicy-salad-with-mustard-and-balsamic-vinaigrette.yaml',
    null,
    2,
    '1 tablespoon Dijon mustard',
  ),
  (
    '0041-salad-with-herbed-baked-goat-cheese-and-vinaigrette.yaml',
    null,
    3,
    '2 tablespoons Dijon mustard',
  ),
  (
    '0041-salad-with-herbed-baked-goat-cheese-and-vinaigrette.yaml',
    null,
    10,
    '1 tablespoon Dijon mustard',
  ),
  (
    '0042-almond-crusted-chicken-with-wilted-spinach-salad.yaml',
    null,
    5,
    '1 teaspoon Dijon mustard',
  ),
  ('0044-kale-caesar-salad.yaml', null, 10, '2 teaspoons Dijon mustard'),
  (
    '0055-american-potato-salad-with-hard-cooked-eggs-and-sweet-pickles.yaml',
    null,
    9,
    '2 teaspoons Dijon mustard',
  ),
  (
    '0056-austrian-style-potato-salad.yaml',
    null,
    9,
    '1 tablespoon Dijon mustard',
  ),
  ('0057-creamy-buttermilk-coleslaw.yaml', null, 9, '¼ teaspoon Dijon mustard'),
  (
    '0058-cool-and-creamy-macaroni-salad.yaml',
    null,
    6,
    '1 tablespoon Dijon mustard',
  ),
  (
    '0074-roast-chicken-with-warm-bread-salad.yaml',
    null,
    6,
    '1 teaspoon Dijon mustard',
  ),
  (
    '0088-slow-cooker-beer-braised-short-ribs.yaml',
    null,
    12,
    '3 tablespoons Dijon mustard',
  ),
  ('0092-simple-pot-au-feu.yaml', null, 8, '¼ cup Dijon mustard'),
  (
    '0117-nut-crusted-chicken-breasts-with-lemon-and-thyme.yaml',
    null,
    11,
    '2 teaspoons Dijon mustard',
  ),
  ('0122-chicken-kiev.yaml', null, 13, '1 teaspoon Dijon mustard'),
  (
    '0130-sweet-and-tangy-oven-barbecued-chicken.yaml',
    null,
    5,
    '2 tablespoons Dijon mustard',
  ),
  ('0138-glazed-roast-chicken.yaml', null, 11, '2 tablespoons Dijon mustard'),
  (
    '0145-high-roast-butterflied-chicken-with-potatoes.yaml',
    'Mustard-Garlic Butter with Thyme',
    1,
    '1 tablespoon Dijon mustard',
  ),
  ('0150-oven-fried-chicken.yaml', null, 10, '1 tablespoon Dijon mustard'),
  ('0170-herbed-roast-turkey.yaml', null, 12, '1 teaspoon Dijon mustard'),
  (
    '0193-pan-seared-flank-steak-with-mustard-chive-butter.yaml',
    null,
    6,
    '2 teaspoons Dijon mustard',
  ),
  (
    '0198-crispy-pan-fried-pork-chops.yaml',
    null,
    2,
    '2 tablespoons Dijon mustard',
  ),
  (
    '0203-skillet-barbecued-pork-chops.yaml',
    null,
    12,
    '2 tablespoons Dijon mustard',
  ),
  ('0204-cider-glazed-pork-chops.yaml', null, 3, '2 tablespoons Dijon mustard'),
  (
    '0206-crunchy-baked-pork-chops.yaml',
    null,
    12,
    '3 tablespoons Dijon mustard',
  ),
  ('0207-deviled-pork-chops.yaml', null, 3, '¼ cup Dijon mustard'),
  (
    '0215-horseradish-crusted-beef-tenderloin.yaml',
    null,
    12,
    '1½ teaspoons Dijon mustard',
  ),
  (
    '0229-roast-boneless-leg-of-lamb-with-garlic-herb-and-bread-crumb-crust.yaml',
    null,
    10,
    '1 tablespoon Dijon mustard',
  ),
  ('0237-milk-braised-pork-loin.yaml', null, 10, '1 teaspoon Dijon mustard'),
  ('0248-crispy-slow-roasted-pork-belly.yaml', null, 4, '⅔ cup Dijon mustard'),
  (
    '0251-glazed-spiral-sliced-ham.yaml',
    'Maple-Orange Glaze',
    3,
    '1 tablespoon Dijon mustard',
  ),
  (
    '0258-broiled-salmon-with-mustard-and-crisp-dilled-crust.yaml',
    null,
    6,
    '3 tablespoons Dijon mustard',
  ),
  (
    '0273-braised-halibut-with-leeks-and-mustard.yaml',
    null,
    4,
    '1 teaspoon Dijon mustard',
  ),
  (
    '0276-baked-sole-fillets-with-herbs-and-bread-crumbs.yaml',
    null,
    8,
    '1 tablespoon Dijon mustard',
  ),
  ('0287-easy-salmon-cakes.yaml', null, 6, '1 teaspoon Dijon mustard'),
  ('0289-best-crab-cakes.yaml', null, 10, '2 teaspoons Dijon mustard'),
  (
    '0290-crab-towers-with-avocado-and-gazpacho-salsas.yaml',
    null,
    3,
    '½ teaspoon Dijon mustard',
  ),
  ('0298-classic-chicken-salad.yaml', null, 4, '1 teaspoon Dijon mustard'),
  ('0298-classic-tuna-salad.yaml', null, 10, '¼ teaspoon Dijon mustard'),
  (
    '0299-grown-up-grilled-cheese-sandwiches-with-cheddar-and-shallot.yaml',
    null,
    5,
    '1 teaspoon Dijon mustard',
  ),
  (
    '0301-grown-up-stovetop-macaroni-and-cheese.yaml',
    null,
    4,
    '½ teaspoon Dijon mustard',
  ),
  ('0305-glazed-all-beef-meatloaf.yaml', null, 14, '1 teaspoon Dijon mustard'),
  (
    '0306-meatloaf-with-brown-sugarketchup-glaze.yaml',
    null,
    8,
    '2 teaspoons Dijon mustard',
  ),
  (
    '0307-turkey-meatloaf-with-ketchupbrown-sugar-glaze.yaml',
    null,
    10,
    '2 tablespoons Dijon mustard',
  ),
  ('0434-french-potato-salad.yaml', null, 5, '2 teaspoons Dijon mustard'),
  ('0434-salade-lyonnaise.yaml', null, 4, '4 teaspoons Dijon mustard'),
  (
    '0442-mushroom-and-leek-galette-with-gorgonzola.yaml',
    null,
    12,
    '1 tablespoon Dijon mustard',
  ),
  (
    '0448-french-style-stuffed-chicken-breasts.yaml',
    null,
    11,
    '1 teaspoon Dijon mustard',
  ),
  ('0450-chicken-bouillabaisse.yaml', null, 21, '2 teaspoons Dijon mustard'),
  ('0464-steak-diane.yaml', null, 7, '2 teaspoons Dijon mustard'),
  (
    '0467-pan-bagnat-provencal-tuna-sandwich.yaml',
    null,
    12,
    '2 tablespoons Dijon mustard',
  ),
  (
    '0591-grill-roasted-beef-short-ribs.yaml',
    'Mustard Glaze',
    0,
    '½ cup Dijon mustard',
  ),
  ('0598-grill-smoked-pork-chops.yaml', null, 4, '2 tablespoons Dijon mustard'),
  (
    '0601-grilled-glazed-pork-tenderloin-roast.yaml',
    'Miso Glaze',
    4,
    '2 teaspoons Dijon mustard',
  ),
  (
    '0606-smoked-pork-loin-with-dried-fruit-chutney.yaml',
    null,
    14,
    '1 tablespoon Dijon mustard',
  ),
  (
    '0609-barbecued-pulled-pork.yaml',
    'Mid–South Carolina Mustard Sauce',
    2,
    '6 tablespoons Dijon mustard',
  ),
  (
    '0612-sweet-and-tangy-grilled-country-style-pork-ribs.yaml',
    null,
    9,
    '2 tablespoons Dijon mustard',
  ),
  (
    '0626-grilled-glazed-boneless-skinless-chicken-breasts.yaml',
    'Honey-Mustard Glaze',
    2,
    '3 tablespoons Dijon mustard',
  ),
  (
    '0629-best-grilled-chicken-thighs.yaml',
    'Mustard-Tarragon Paste',
    0,
    '3 tablespoons Dijon mustard',
  ),
  (
    '0633-sweet-and-tangy-barbecued-chicken.yaml',
    null,
    11,
    '2 tablespoons Dijon mustard',
  ),
  (
    '0634-barbecued-pulled-chicken.yaml',
    null,
    12,
    '3 tablespoons Dijon mustard',
  ),
  (
    '0636-charcoal-grilled-barbecued-chicken-kebabs.yaml',
    null,
    4,
    '2 tablespoons Dijon mustard',
  ),
  (
    '0637-grilled-lemon-chicken-with-rosemary.yaml',
    null,
    6,
    '1½ teaspoons Dijon mustard',
  ),
  (
    '0647-grilled-tuna-steaks-with-vinaigrette.yaml',
    null,
    2,
    '2 tablespoons Dijon mustard',
  ),
  (
    '0654-grilled-shrimp-and-vegetable-kebabs.yaml',
    null,
    12,
    '¼ teaspoon Dijon mustard',
  ),
  ('0699-root-vegetable-gratin.yaml', null, 1, '1½ teaspoons Dijon mustard'),
  (
    '0703-boiled-potatoes-with-black-olive-tapenade.yaml',
    'Black Olive Tapenade',
    5,
    '2 teaspoons Dijon mustard',
  ),
  (
    '0731-curry-deviled-eggs-with-easy-peel-hard-cooked-eggs.yaml',
    null,
    4,
    '1 teaspoon Dijon mustard',
  ),
  (
    '1079-mustardy-apple-butterglazed-pork-chops.yaml',
    null,
    2,
    '1 tablespoon Dijon mustard',
  ),
  ('1129-beef-wellington.yaml', null, 2, '1 tablespoon Dijon mustard'),
];

/// The 16 replay rows (v72) on 326698 whose line names whole-grain mustard — each gains the R1 flag.
const List<_Line> _wholeGrain = [
  (
    '0050-brussels-sprout-salad-with-warm-mustard-vinaigrette.yaml',
    null,
    1,
    '1 tablespoon whole-grain mustard',
  ),
  (
    '0114-sauteed-chicken-cutlets-with-mustard-cider-sauce.yaml',
    null,
    7,
    '2 teaspoons whole grain mustard',
  ),
  (
    '0125-braised-chicken-with-mustard-and-herbs.yaml',
    null,
    12,
    '1½ tablespoons whole-grain mustard',
  ),
  (
    '0198-sauteed-pork-cutlets-with-mustard-cider-sauce.yaml',
    null,
    11,
    '2 teaspoons whole-grain mustard',
  ),
  (
    '0216-roast-beef-tenderloin-with-caramelized-onion-and-mushroom-stuffing.yaml',
    null,
    16,
    '1 tablespoon whole grain mustard',
  ),
  (
    '0235-maple-glazed-pork-tenderloin.yaml',
    null,
    12,
    '1 tablespoon whole grain mustard',
  ),
  (
    '0241-garlic-studded-roast-pork-loin.yaml',
    'Mustard–Shallot Sauce with Thyme',
    5,
    '¼ cup whole grain mustard',
  ),
  (
    '0246-slow-roasted-pork-shoulder-with-peach-sauce.yaml',
    null,
    9,
    '1 tablespoon whole-grain mustard',
  ),
  (
    '0261-herb-crusted-salmon.yaml',
    null,
    7,
    '1 tablespoon whole-grain mustard',
  ),
  (
    '0262-glazed-salmon.yaml',
    'Pomegranate-Balsamic Glaze',
    3,
    '1 tablespoon whole-grain mustard',
  ),
  (
    '0262-glazed-salmon.yaml',
    'Orange-Miso Glaze',
    4,
    '1 tablespoon whole-grain mustard',
  ),
  (
    '0262-glazed-salmon.yaml',
    'Soy-Mustard Glaze',
    4,
    '1 tablespoon whole-grain mustard',
  ),
  (
    '0315-pinto-beanbeet-burgers.yaml',
    null,
    8,
    '1 tablespoon whole-grain mustard',
  ),
  (
    '0454-french-style-chicken-and-stuffing-in-a-pot.yaml',
    null,
    6,
    '2 teaspoons whole-grain mustard',
  ),
  (
    '1077-turkey-thigh-confit-with-citrus-mustard-sauce.yaml',
    null,
    10,
    '2 tablespoons whole-grain mustard',
  ),
  (
    '1184-roasted-oysters-on-the-half-shell-with-mustard-butter.yaml',
    null,
    2,
    '1 tablespoon whole-grain mustard',
  ),
];

/// The 7 replay rows (v72) on 326698 that name neither — yellow mustard (6), boston-baked-beans' prepared brown (1): no flag.
const List<_Line> _otherMustard = [
  (
    '0129-indoor-pulled-chicken.yaml',
    'South Carolina Mustard Barbecue Sauce',
    0,
    '1 cup yellow mustard',
  ),
  (
    '0139-peruvian-roast-chicken-with-garlic-and-lime.yaml',
    'Spicy Mayonnaise',
    7,
    '1 teaspoon yellow mustard',
  ),
  (
    '0246-indoor-pulled-pork-with-sweet-and-tangy-barbecue-sauce.yaml',
    null,
    4,
    '¼ cup yellow mustard',
  ),
  (
    '0615-oven-barbecued-spareribs.yaml',
    null,
    0,
    '6 tablespoons yellow mustard',
  ),
  ('0632-jerk-chicken.yaml', null, 9, '2 tablespoons yellow mustard'),
  (
    '0641-grill-roasted-cornish-game-hens.yaml',
    'Barbecue Glaze',
    4,
    '1 tablespoon yellow mustard',
  ),
  (
    '0679-boston-baked-beans.yaml',
    null,
    6,
    '1½ tablespoons prepared brown mustard, such as Gulden’s',
  ),
];

/// The 15 replay rows (v72) on SR 168436 whose line names porcini — each gains the flag.
const List<_Line> _porcini = [
  (
    '0017-creamy-mushroom-soup.yaml',
    null,
    7,
    '½ ounce dried porcini mushrooms, rinsed well',
  ),
  (
    '0030-farmhouse-vegetable-and-barley-soup.yaml',
    null,
    0,
    '⅛ ounce dried porcini mushrooms, rinsed',
  ),
  (
    '0172-braised-turkey.yaml',
    null,
    11,
    '½ ounce dried porcini mushrooms, rinsed',
  ),
  (
    '0179-classic-green-bean-casserole.yaml',
    null,
    7,
    '½ ounce dried porcini mushrooms',
  ),
  (
    '0343-spaghetti-with-quick-mushroom-ragu.yaml',
    null,
    1,
    '1 ounce dried porcini mushrooms, rinsed',
  ),
  (
    '0350-beef-short-rib-ragu.yaml',
    null,
    1,
    '½ ounce dried porcini mushrooms, rinsed',
  ),
  (
    '0355-pasta-with-streamlined-bolognese-sauce.yaml',
    null,
    0,
    '½ ounce dried porcini mushrooms',
  ),
  (
    '0402-italian-wedding-soup.yaml',
    null,
    3,
    '¼ ounce dried porcini mushrooms, rinsed',
  ),
  (
    '0410-mushroom-risotto.yaml',
    null,
    5,
    '1 ounce dried porcini mushrooms, rinsed in a mesh strainer under running water',
  ),
  (
    '0415-better-chicken-marsala.yaml',
    null,
    2,
    '1 ounce dried porcini mushrooms, rinsed',
  ),
  (
    '0456-daube-provencal.yaml',
    null,
    0,
    '¾ ounce dried porcini mushrooms, rinsed',
  ),
  (
    '0457-beef-burgundy.yaml',
    null,
    8,
    '½ ounce dried porcini mushrooms, rinsed (optional)',
  ),
  (
    '0459-modern-beef-burgundy.yaml',
    null,
    18,
    '½ ounce dried porcini mushrooms, rinsed',
  ),
  (
    '0461-beef-en-cocotte-with-mushroom-sauce.yaml',
    null,
    5,
    '½ ounce dried porcini mushrooms, rehydrated, liquid strained and reserved, and mushrooms minced',
  ),
  (
    '0603-grilled-stuffed-pork-tenderloin.yaml',
    'Porcini and Artichoke Stuffing',
    0,
    '½ ounce dried porcini mushrooms, rinsed and minced',
  ),
];

/// The 7 replay rows (v72) on 168436 that do not (dried shiitake): no flag.
const List<_Line> _shiitake = [
  (
    '0000-italian-style-turkey-meatballs.yaml',
    null,
    1,
    '½ ounce dried shiitake mushrooms',
  ),
  (
    '0018-wild-rice-and-mushroom-soup.yaml',
    null,
    0,
    '¼ ounce dried shiitake mushrooms, rinsed',
  ),
  (
    '0498-best-vegetarian-chili.yaml',
    null,
    4,
    '½ ounce dried shiitake mushrooms, chopped coarse',
  ),
  (
    '0508-shu-mai-steamed-chinese-dumplings.yaml',
    null,
    5,
    '4 dried shiitake mushroom caps (about ¾ ounce), soaked in hot water for 30 minutes, squeezed dry, and cut into ¼-inch dice',
  ),
  (
    '0521-fried-rice-with-shrimp-pork-and-shiitakes.yaml',
    null,
    0,
    '½ ounce (5 to 6 medium) dried shiitake mushrooms',
  ),
  (
    '0542-mu-shu-pork.yaml',
    null,
    4,
    '1 ounce dried shiitake mushrooms, rinsed',
  ),
  (
    '1172-multicooker-hawaiian-oxtail-soup.yaml',
    null,
    7,
    '1 ounce dried whole shiitake mushrooms, stemmed and rinsed',
  ),
];

/// The 3 replay rows (v72) on SR 172802: the lumpia sheet flagged; shu-mai's egg roll wrappers and the gyoza not.
const List<_Line> _wrappers = [
  (
    '0506-pork-and-cabbage-dumplingswor-tip.yaml',
    null,
    16,
    '24 round gyoza wrappers',
  ),
  (
    '0508-shu-mai-steamed-chinese-dumplings.yaml',
    null,
    15,
    '1 (1 pound) package 5½-inch square egg roll wrappers',
  ),
  (
    '1194-lumpiang-shanghai-with-seasoned-vinegar.yaml',
    null,
    16,
    '18–20 (8-inch) square lumpia wrappers or spring roll wrappers',
  ),
];

// GENERATED by fix73/gen73.py (R1: re-run as fix73/c3/gen73_r1.py on this tree) from the fresh computes over the fixtures (this tree vs 4dbb551)
const List<_Row> _reach = [
  // v72: 168416 Drumstick leaves, raw, 264.00 g, auto; 6 × 44 g each
  (
    '0011-guay-tiew-tom-yum-goong-thai-hot-and-sour-noodle-soup-with-shrimp.yaml',
    null,
    3,
    '6 makrut lime leaves, torn if large',
    null,
    'Flavouring — no nutrients, counts as zero',
    '1.000000',
    '0.00',
    'confirmed',
    null,
    '0.00',
    'flavouring, no nutrients — counted as 0 g',
  ),
  // v72: 168416 Drumstick leaves, raw, 264.00 g, auto; 6 × 44 g each
  (
    '0551-panang-beef-curry.yaml',
    null,
    7,
    '6 makrut lime leaves, middle vein removed, sliced thin',
    null,
    'Flavouring — no nutrients, counts as zero',
    '1.000000',
    '0.00',
    'confirmed',
    null,
    '0.00',
    'flavouring, no nutrients — counted as 0 g',
  ),
  // v72: 168416 Drumstick leaves, raw, — g, auto;
  (
    '0615-oven-barbecued-spareribs.yaml',
    null,
    10,
    '¼ cup finely ground Lapsang Souchong tea leaves (from about 10 tea bags, or ½ cup loose tea leaves ground to a powder in a spice grinder)',
    null,
    'Flavouring — no nutrients, counts as zero',
    '1.000000',
    '0.00',
    'confirmed',
    null,
    '0.00',
    'flavouring, no nutrients — counted as 0 g',
  ),
  // v72: 2707997 Pie, berry, 0.00 g, auto; no amount on the line — counted as 0 g
  (
    '0926-buttermilk-vanilla-panna-cotta-with-berries-and-honey.yaml',
    null,
    7,
    'Fresh raspberries and/or blackberries',
    2709281,
    'Raspberries, raw',
    '1.000000',
    '0.00',
    'auto',
    null,
    '0.00',
    'no amount on the line — counted as 0 g',
  ),
  // v72: 172802 Wonton wrappers (includes egg roll wrapp, 608.00 g, auto; 18–20 · USDA per-item weight
  (
    '1194-lumpiang-shanghai-with-seasoned-vinegar.yaml',
    null,
    16,
    '18–20 (8-inch) square lumpia wrappers or spring roll wrappers',
    172802,
    'Wonton wrappers (includes egg roll wrappers)',
    '1.000000',
    '608.00',
    'auto',
    null,
    '1769.28',
    "18–20 · USDA per-item weight · approximate (USDA SR 172802's 7-inch egg-roll wrapper, 32 g a sheet — FDC holds no 8-inch lumpia or spring-roll sheet and no label read prints a size (L49); the thin lumpia sheet likely weighs less)",
  ),
  // v72: 326698 Mustard, prepared, yellow, 2.59 g, auto; 1/2 teaspoon ≈ 2 mL
  (
    '0038-foolproof-vinaigrette.yaml',
    null,
    3,
    '½ teaspoon Dijon mustard',
    326698,
    'Mustard, prepared, yellow',
    '0.983333',
    '2.59',
    'auto',
    null,
    '1.58',
    '1/2 teaspoon ≈ 2 mL · approximate (FDC holds no Dijon mustard — counted as prepared yellow mustard)',
  ),
  // v72: 168436 Mushrooms, shiitake, dried, 14.17 g, auto; from 1/2 ounce
  (
    '0017-creamy-mushroom-soup.yaml',
    null,
    7,
    '½ ounce dried porcini mushrooms, rinsed well',
    168436,
    'Mushrooms, shiitake, dried',
    '0.616667',
    '14.17',
    'auto',
    null,
    '41.96',
    'from 1/2 ounce · approximate (FDC holds no porcini — counted as dried shiitake)',
  ),
  // v72: 168436 Mushrooms, shiitake, dried, 14.17 g, auto; from 1/2 ounce
  (
    '0172-braised-turkey.yaml',
    null,
    11,
    '½ ounce dried porcini mushrooms, rinsed',
    168436,
    'Mushrooms, shiitake, dried',
    '0.616667',
    // RE-PIN (M83 batch, v85): was '14.17' … '41.96', 'from 1/2 ounce · …' —
    // B5: strained out by its own word "porcini" (the M73 flag kept, as a
    // record's stand-in flag is on every discarded row: pho|7's anise).
    '0.00',
    'auto',
    null,
    '0.00',
    'discarded in cooking — counted as 0 g · approximate (strained out and discarded — what it gives the liquid is not counted) · approximate (FDC holds no porcini — counted as dried shiitake)',
  ),
  // v72: 326698 Mustard, prepared, yellow, 5.96 g, auto; discarded in cooking — only the dip on the food counted · ap
  (
    '0198-crispy-pan-fried-pork-chops.yaml',
    null,
    2,
    '2 tablespoons Dijon mustard',
    326698,
    'Mustard, prepared, yellow',
    '0.983333',
    '5.96',
    'auto',
    null,
    '3.64',
    'discarded in cooking — only the dip on the food counted · approximate (FDC holds no Dijon mustard — counted as prepared yellow mustard) · approximation (dip: 1.17 g per g of the coat\'s carbohydrate — USDA FNDDS 2710785 "Breading or batter as ingredient in food": 15 g egg and 120 g water in 287 g at 40.1 g carbohydrate per 100 g; the dip\'s excess not counted)',
  ),
  // v72: 168436 Mushrooms, shiitake, dried, 14.17 g, auto; from 1/2 ounce
  (
    '0603-grilled-stuffed-pork-tenderloin.yaml',
    'Porcini and Artichoke Stuffing',
    0,
    '½ ounce dried porcini mushrooms, rinsed and minced',
    168436,
    'Mushrooms, shiitake, dried',
    '0.616667',
    '14.17',
    'auto',
    null,
    '41.96',
    'from 1/2 ounce · approximate (FDC holds no porcini — counted as dried shiitake)',
  ),
  // v72: 326698 Mustard, prepared, yellow, 15.53 g, auto; 1 tablespoon ≈ 15 mL
  (
    '0050-brussels-sprout-salad-with-warm-mustard-vinaigrette.yaml',
    null,
    1,
    '1 tablespoon whole-grain mustard',
    326698,
    'Mustard, prepared, yellow',
    '0.983333',
    '15.53',
    'auto',
    null,
    '9.47',
    '1 tablespoon ≈ 15 mL · approximate (FDC holds no whole-grain mustard — counted as prepared yellow mustard)',
  ),
];

// GENERATED by fix73/gen73.py: every other row of the 14 recipes, equal on both trees (= v72)
const List<_Row> _unmoved = [
  (
    '0011-guay-tiew-tom-yum-goong-thai-hot-and-sour-noodle-soup-with-shrimp.yaml',
    null,
    0,
    '4 ounces rice vermicelli',
    169742,
    'Rice noodles, dry',
    '0.933333',
    '113.40',
    'auto',
    null,
    '412.77',
    'from 4 ounce',
  ),
  (
    '0011-guay-tiew-tom-yum-goong-thai-hot-and-sour-noodle-soup-with-shrimp.yaml',
    null,
    1,
    '2 lemongrass stalks, trimmed to bottom 6 inches',
    168573,
    'Lemon grass (citronella), raw',
    '0.920000',
    '0.00',
    'auto',
    null,
    '0.00',
    'discarded in cooking — counted as 0 g · approximate (strained out and discarded — what it gives the liquid is not counted)',
  ),
  (
    '0011-guay-tiew-tom-yum-goong-thai-hot-and-sour-noodle-soup-with-shrimp.yaml',
    null,
    2,
    '4 scallions, trimmed, white parts left whole, green parts cut into 1-inch lengths',
    2709794,
    'Onions, green, raw',
    '0.943333',
    '60.00',
    'auto',
    null,
    '19.20',
    '4 × 15 g each',
  ),
  (
    '0011-guay-tiew-tom-yum-goong-thai-hot-and-sour-noodle-soup-with-shrimp.yaml',
    null,
    4,
    '2 Thai chiles, stemmed (1 left whole, 1 sliced thin), divided, plus 2 Thai chiles, stemmed and sliced thin, for serving (optional)',
    2709798,
    'Peppers, hot, raw',
    '0.518333',
    // RE-PIN (Matcher v149, 2026-12-17): its "plus 2 Thai chiles … for serving"
    // counts, 2 × 2 g more — was '4.00', '1.36', '2 × 2 g each'.
    '8.00',
    'auto',
    null,
    '2.72',
    '2 × 2 g each + 2 Thai chiles',
  ),
  (
    '0011-guay-tiew-tom-yum-goong-thai-hot-and-sour-noodle-soup-with-shrimp.yaml',
    null,
    5,
    '1 (2-inch) piece fresh galangal, peeled and sliced into ¼-inch-thick rounds',
    169231,
    'Ginger root, raw',
    '1.000000',
    '0.00',
    'auto',
    null,
    '0.00',
    'discarded in cooking — counted as 0 g · approximate (strained out and discarded — what it gives the liquid is not counted) · approximation (counted as Ginger root, raw)',
  ),
  (
    '0011-guay-tiew-tom-yum-goong-thai-hot-and-sour-noodle-soup-with-shrimp.yaml',
    null,
    6,
    '8 cups chicken broth',
    174536,
    'Soup, chicken broth, ready-to-serve',
    '0.866667',
    '1892.70',
    'auto',
    null,
    '113.56',
    '8 cup ≈ 1893 mL',
  ),
  // RE-PIN (M90 batch, v89, sugar): was 12.57 g (the v89 replay's row).
  (
    '0011-guay-tiew-tom-yum-goong-thai-hot-and-sour-noodle-soup-with-shrimp.yaml',
    null,
    7,
    '1 tablespoon sugar, plus extra for seasoning',
    746784,
    'Sugars, granulated',
    '0.950000',
    '12.40',
    'auto',
    null,
    '47.75',
    '1 tablespoon ≈ 15 mL · approximate (ATK: 1 cup sugar = 7 ounces)',
  ),
  // RE-PIN (M106 batch, v119): guay-tiew-tom-yum-goong-thai-hot-and-sour-noodle-soup-with-shrimp|8 226.80 → 219.99 g (× 0.97) — was grams '226.80', kcal '75.52', basis 'from 8 ounce'.
  (
    '0011-guay-tiew-tom-yum-goong-thai-hot-and-sour-noodle-soup-with-shrimp.yaml',
    null,
    8,
    '8 ounces oyster mushrooms, trimmed and torn into 1-inch pieces',
    1999627,
    'Mushroom, oyster',
    '1.000000',
    '219.99',
    'auto',
    null,
    // RE-PIN (M86 batch, v90, 958: 1999627 mushroom): was 92.99.
    '73.26',
    'from 8 ounce × 0.97 edible · approximate (USDA AH-102 item 1507: mushrooms, raw, whole, good quality → trimmed 97 % (87–100))',
  ),
  (
    '0011-guay-tiew-tom-yum-goong-thai-hot-and-sour-noodle-soup-with-shrimp.yaml',
    null,
    9,
    '3 tablespoons fish sauce, plus extra for seasoning',
    2706457,
    'Fish sauce',
    '0.990000',
    '48.00',
    'auto',
    null,
    '16.80',
    '3 tablespoon · USDA portion',
  ),
  (
    '0011-guay-tiew-tom-yum-goong-thai-hot-and-sour-noodle-soup-with-shrimp.yaml',
    null,
    10,
    '1 pound extra-large shrimp (21 to 25 per pound), peeled, deveined, and tails removed',
    175179,
    'Crustaceans, shrimp, raw',
    '0.953333',
    '453.59',
    'auto',
    null,
    '385.55',
    'from 1 pound',
  ),
  (
    '0011-guay-tiew-tom-yum-goong-thai-hot-and-sour-noodle-soup-with-shrimp.yaml',
    null,
    11,
    '12 ounces cherry tomatoes, halved',
    170457,
    'Tomatoes, red, ripe, raw, year round average',
    '0.847143',
    '340.19',
    'auto',
    null,
    '61.23',
    'from 12 ounce',
  ),
  (
    '0011-guay-tiew-tom-yum-goong-thai-hot-and-sour-noodle-soup-with-shrimp.yaml',
    null,
    12,
    '2 tablespoons lime juice, plus extra for seasoning, plus lime wedges for serving',
    168156,
    'Lime juice, raw',
    '0.953333',
    '30.46',
    'auto',
    null,
    '7.62',
    '2 tablespoon ≈ 30 mL',
  ),
  (
    '0011-guay-tiew-tom-yum-goong-thai-hot-and-sour-noodle-soup-with-shrimp.yaml',
    null,
    13,
    '½ cup fresh cilantro leaves',
    169997,
    'Coriander (cilantro) leaves, raw',
    '0.870000',
    '8.00',
    'auto',
    null,
    '1.84',
    '1/2 cup · USDA portion',
  ),
  (
    '0011-guay-tiew-tom-yum-goong-thai-hot-and-sour-noodle-soup-with-shrimp.yaml',
    null,
    14,
    '¼ cup fresh Thai basil leaves, torn if large (optional)',
    2709780,
    'Basil, raw',
    '1.000000',
    '6.00',
    'auto',
    null,
    '1.38',
    '1/4 cup · USDA portion · approximation (counted as Basil, raw)',
  ),
  // RE-PIN (M90 batch, v89, brown sugar: its child moves): was 210.20 g (the v89 replay's row).
  (
    '0011-guay-tiew-tom-yum-goong-thai-hot-and-sour-noodle-soup-with-shrimp.yaml',
    null,
    15,
    '1 recipe Thai Chili Jam (Nam Prik Pao) (optional)(recipe follows)',
    null,
    '',
    '1.000000',
    '207.50',
    'auto',
    null,
    '445.45',
    'from the recipe Nam Prik Pao (Thai Chili Jam): 208 g, 445 kcal',
  ),
  (
    '0011-guay-tiew-tom-yum-goong-thai-hot-and-sour-noodle-soup-with-shrimp.yaml',
    'Nam Prik Pao (Thai Chili Jam)',
    0,
    '½ cup vegetable oil',
    2710180,
    'Vegetable oil, NFS',
    '0.923333',
    '28.00',
    'auto',
    null,
    '252.00',
    "only 2 tablespoons of it used (from step 3) — the rest counted as 0 g · approximate (the steps use 2 tablespoons of the reserved oil; the rest is not used here — the fried aromatics' oil not counted)",
  ),
  (
    '0011-guay-tiew-tom-yum-goong-thai-hot-and-sour-noodle-soup-with-shrimp.yaml',
    'Nam Prik Pao (Thai Chili Jam)',
    1,
    '2 large shallots, sliced thin',
    170499,
    'Shallots, raw',
    '0.920000',
    '60.00',
    'auto',
    null,
    '43.20',
    '2 × 30 g each',
  ),
  (
    '0011-guay-tiew-tom-yum-goong-thai-hot-and-sour-noodle-soup-with-shrimp.yaml',
    'Nam Prik Pao (Thai Chili Jam)',
    2,
    '4 large garlic cloves, sliced thin',
    1104647,
    'Garlic, raw',
    '0.970000',
    '12.00',
    'auto',
    null,
    '17.16',
    '4 × 3 g each',
  ),
  (
    '0011-guay-tiew-tom-yum-goong-thai-hot-and-sour-noodle-soup-with-shrimp.yaml',
    'Nam Prik Pao (Thai Chili Jam)',
    3,
    '10 dried arbol chiles, stemmed, halved lengthwise, and seeds reserved',
    168570,
    'Peppers, hot chile, sun-dried',
    '0.563333',
    '5.00',
    'auto',
    null,
    '16.20',
    '10 · USDA per-item weight',
  ),
  // RE-PIN (M90 batch, v89, brown sugar): was 27.50 g (the v89 replay's row).
  (
    '0011-guay-tiew-tom-yum-goong-thai-hot-and-sour-noodle-soup-with-shrimp.yaml',
    'Nam Prik Pao (Thai Chili Jam)',
    4,
    '2 tablespoons packed brown sugar',
    168833,
    'Sugars, brown',
    '1.000000',
    '24.81',
    'auto',
    null,
    '94.26',
    '2 tablespoon ≈ 30 mL · approximate (ATK: 1 cup packed brown sugar = 7 ounces)',
  ),
  (
    '0011-guay-tiew-tom-yum-goong-thai-hot-and-sour-noodle-soup-with-shrimp.yaml',
    'Nam Prik Pao (Thai Chili Jam)',
    5,
    '3 tablespoons lime juice, plus extra for seasoning (2 limes)',
    168156,
    'Lime juice, raw',
    '0.953333',
    '45.69',
    'auto',
    null,
    '11.42',
    '3 tablespoon ≈ 44 mL',
  ),
  (
    '0011-guay-tiew-tom-yum-goong-thai-hot-and-sour-noodle-soup-with-shrimp.yaml',
    'Nam Prik Pao (Thai Chili Jam)',
    6,
    '2 tablespoons fish sauce, plus extra for seasoning',
    2706457,
    'Fish sauce',
    '0.990000',
    '32.00',
    'auto',
    null,
    '11.20',
    '2 tablespoon · USDA portion',
  ),
  (
    '0551-panang-beef-curry.yaml',
    null,
    0,
    '2 pounds boneless beef short ribs, trimmed',
    170827,
    'Beef, chuck, short ribs, boneless, separable lean and fat, trimmed to 0" fat, choice, raw',
    '0.886667',
    '907.18',
    'auto',
    null,
    '2177.24',
    'from 2 pound',
  ),
  (
    '0551-panang-beef-curry.yaml',
    null,
    1,
    '2 tablespoons vegetable oil',
    2710180,
    'Vegetable oil, NFS',
    '0.923333',
    '28.00',
    'auto',
    null,
    '252.00',
    '2 tablespoon · USDA portion',
  ),
  (
    '0551-panang-beef-curry.yaml',
    null,
    2,
    '2–4 tablespoons Thai red curry paste',
    null,
    'No FoodData Central match',
    '0.000000',
    null,
    'unmatched',
    null,
    '0.00',
    null,
  ),
  (
    '0551-panang-beef-curry.yaml',
    null,
    3,
    '1 (14-ounce) can unsweetened coconut milk',
    170173,
    'Nuts, coconut milk, canned (liquid expressed from grated meat and water)',
    '1.000000',
    '396.89',
    'auto',
    null,
    '781.88',
    'from the printed weight',
  ),
  (
    '0551-panang-beef-curry.yaml',
    null,
    4,
    '4 teaspoons fish sauce',
    2706457,
    'Fish sauce',
    '0.990000',
    '23.66',
    'auto',
    null,
    '8.28',
    '4 teaspoon ≈ 20 mL',
  ),
  (
    '0551-panang-beef-curry.yaml',
    null,
    5,
    '2 teaspoons sugar',
    746784,
    'Sugars, granulated',
    '0.950000',
    '8.00',
    'auto',
    null,
    '30.80',
    '2 teaspoon · USDA portion',
  ),
  (
    '0551-panang-beef-curry.yaml',
    null,
    6,
    '1 Thai red chile, halved lengthwise (optional)',
    2709798,
    'Peppers, hot, raw',
    '1.000000',
    '15.00',
    'auto',
    null,
    '5.10',
    '1 · USDA per-item weight',
  ),
  (
    '0551-panang-beef-curry.yaml',
    null,
    8,
    '⅓ cup unsalted dry-roasted peanuts, chopped fine',
    173806,
    'Peanuts, all types, dry-roasted, without salt',
    '0.942857',
    '48.67',
    'auto',
    null,
    '285.67',
    '1/3 cup · USDA portion',
  ),
  (
    '0615-oven-barbecued-spareribs.yaml',
    null,
    0,
    '6 tablespoons yellow mustard',
    326698,
    'Mustard, prepared, yellow',
    '0.923333',
    '93.16',
    'auto',
    null,
    '56.83',
    '6 tablespoon ≈ 89 mL',
  ),
  (
    '0615-oven-barbecued-spareribs.yaml',
    null,
    1,
    '2 tablespoons ketchup',
    2709733,
    'Ketchup',
    '0.990000',
    '34.00',
    'auto',
    null,
    '37.06',
    '2 tablespoon · USDA portion',
  ),
  (
    '0615-oven-barbecued-spareribs.yaml',
    null,
    2,
    '3 garlic cloves, minced',
    1104647,
    'Garlic, raw',
    '0.970000',
    '9.00',
    'auto',
    null,
    '12.87',
    '3 × 3 g each',
  ),
  // RE-PIN (M90 batch, v89, brown sugar): was 41.26 g (the v89 replay's row).
  (
    '0615-oven-barbecued-spareribs.yaml',
    null,
    3,
    '3 tablespoons packed brown sugar',
    168833,
    'Sugars, brown',
    '1.000000',
    '37.21',
    'auto',
    null,
    '141.39',
    '3 tablespoon ≈ 44 mL · approximate (ATK: 1 cup packed brown sugar = 7 ounces)',
  ),
  (
    '0615-oven-barbecued-spareribs.yaml',
    null,
    4,
    '1½ tablespoons kosher salt',
    173468,
    'Salt, table',
    '1.000000',
    '13.50',
    'auto',
    null,
    '0.00',
    '1 1/2 tablespoon ≈ 22 mL · kosher salt at half table salt\'s weight by volume (the corpus\'s own "1 tablespoon kosher salt or 1½ teaspoons table salt"; USDA SR 173468 \'1 tsp\' 6.0 g)',
  ),
  (
    '0615-oven-barbecued-spareribs.yaml',
    null,
    5,
    '1 tablespoon sweet paprika',
    171329,
    'Spices, paprika',
    '0.900000',
    '6.95',
    'auto',
    null,
    '19.60',
    '1 tablespoon ≈ 15 mL',
  ),
  (
    '0615-oven-barbecued-spareribs.yaml',
    null,
    6,
    '1 tablespoon chili powder',
    171319,
    'Spices, chili powder',
    '0.933333',
    '8.13',
    'auto',
    null,
    '22.93',
    '1 tablespoon ≈ 15 mL',
  ),
  (
    '0615-oven-barbecued-spareribs.yaml',
    null,
    7,
    '2 teaspoons pepper',
    170931,
    'Spices, pepper, black',
    '1.000000',
    '4.60',
    'auto',
    null,
    '11.55',
    '2 teaspoon · USDA portion',
  ),
  (
    '0615-oven-barbecued-spareribs.yaml',
    null,
    8,
    '½ teaspoon cayenne pepper',
    170932,
    'Spices, pepper, red or cayenne',
    '1.000000',
    '0.90',
    'auto',
    null,
    '2.86',
    '1/2 teaspoon · USDA portion',
  ),
  (
    '0615-oven-barbecued-spareribs.yaml',
    null,
    9,
    '2 (2½- to 3-pound) racks St. Louis–style spareribs, trimmed, membrane removed, and each rack cut in half',
    167853,
    'Pork, fresh, spareribs, separable lean and fat, raw',
    '0.905714',
    '1446.96',
    'auto',
    null,
    '4008.07',
    '2 × 1247 g (printed 2½–3 lb, the midpoint) × 0.58 edible · approximate (USDA AH-102 item 1925: pork spareribs, raw → lean and fat meat 58 % (43–71; bones 42))',
  ),
  (
    '0615-oven-barbecued-spareribs.yaml',
    null,
    11,
    '½ cup apple juice',
    2709320,
    'Apple juice, 100%',
    '0.923333',
    '124.00',
    'auto',
    null,
    '59.52',
    '1/2 cup · USDA portion',
  ),
  (
    '0926-buttermilk-vanilla-panna-cotta-with-berries-and-honey.yaml',
    null,
    0,
    '½ cup (3½ ounces) sugar',
    746784,
    'Sugars, granulated',
    '0.950000',
    '99.22',
    'auto',
    null,
    '382.01',
    'from 3 1/2 ounce',
  ),
  (
    '0926-buttermilk-vanilla-panna-cotta-with-berries-and-honey.yaml',
    null,
    1,
    // RE-PIN (M105 batch, v118): buttermilk-vanilla-panna-cotta-with-berries-and-honey|1 on 169599 4.67 → 7.09 g (15.63 → 23.74 kcal), the replay's row — was '4.67', '2 teaspoon · USDA portion'; '15.63'.
    '2 teaspoons unflavored gelatin',
    169599,
    'Gelatins, dry powder, unsweetened',
    '1.000000',
    '7.09',
    'auto',
    null,
    '23.74',
    '2 teaspoon ≈ 10 mL · approximate (ATK: 2 teaspoons ≈ 1 packet; 1 package = ¼ ounce)',
  ),
  (
    '0926-buttermilk-vanilla-panna-cotta-with-berries-and-honey.yaml',
    null,
    2,
    'Pinch table salt',
    173468,
    'Salt, table',
    '1.000000',
    '0.40',
    'auto',
    null,
    '0.00',
    'pinch · USDA portion',
  ),
  (
    '0926-buttermilk-vanilla-panna-cotta-with-berries-and-honey.yaml',
    null,
    3,
    '2 cups heavy cream',
    2346386,
    'Cream, heavy',
    '1.000000',
    '477.91',
    'auto',
    null,
    // RE-PIN (M86 batch, v90, 958: 2346386 cream): was 1640.71.
    '1605.26',
    '2 cup ≈ 473 mL',
  ),
  (
    '0926-buttermilk-vanilla-panna-cotta-with-berries-and-honey.yaml',
    null,
    4,
    '1 vanilla bean',
    null,
    'Flavouring — no nutrients, counts as zero',
    '1.000000',
    '0.00',
    'confirmed',
    null,
    '0.00',
    'flavouring, no nutrients — counted as 0 g',
  ),
  (
    '0926-buttermilk-vanilla-panna-cotta-with-berries-and-honey.yaml',
    null,
    5,
    '2 cups buttermilk',
    2705393,
    'Buttermilk',
    '0.990000',
    '488.00',
    'auto',
    null,
    '209.84',
    '2 cup · USDA portion',
  ),
  (
    '0926-buttermilk-vanilla-panna-cotta-with-berries-and-honey.yaml',
    null,
    6,
    'Honey',
    169640,
    'Honey',
    '1.000000',
    '0.00',
    'auto',
    null,
    '0.00',
    'no amount on the line — counted as 0 g',
  ),
  (
    '1194-lumpiang-shanghai-with-seasoned-vinegar.yaml',
    null,
    0,
    '⅔ cup sukang maasim',
    2709351,
    'Vinegar',
    '0.990000',
    '160.00',
    'auto',
    null,
    '33.60',
    '2/3 cup · USDA portion',
  ),
  (
    '1194-lumpiang-shanghai-with-seasoned-vinegar.yaml',
    null,
    1,
    '1 tablespoon soy sauce',
    2707442,
    'Soy sauce',
    '0.990000',
    '16.00',
    'auto',
    null,
    '8.48',
    '1 tablespoon · USDA portion',
  ),
  (
    '1194-lumpiang-shanghai-with-seasoned-vinegar.yaml',
    null,
    2,
    '1½ teaspoons pepper',
    170931,
    'Spices, pepper, black',
    '1.000000',
    '3.45',
    'auto',
    null,
    '8.66',
    '1 1/2 teaspoon · USDA portion',
  ),
  (
    '1194-lumpiang-shanghai-with-seasoned-vinegar.yaml',
    null,
    3,
    '1 teaspoon sugar',
    746784,
    'Sugars, granulated',
    '0.950000',
    '4.00',
    'auto',
    null,
    '15.40',
    '1 teaspoon · USDA portion',
  ),
  (
    '1194-lumpiang-shanghai-with-seasoned-vinegar.yaml',
    null,
    4,
    '1 garlic clove, minced',
    1104647,
    'Garlic, raw',
    '0.970000',
    '3.00',
    'auto',
    null,
    '4.29',
    '1 × 3 g each',
  ),
  (
    '1194-lumpiang-shanghai-with-seasoned-vinegar.yaml',
    null,
    5,
    'Pinch table salt',
    173468,
    'Salt, table',
    '1.000000',
    '0.40',
    'auto',
    null,
    '0.00',
    'pinch · USDA portion',
  ),
  (
    '1194-lumpiang-shanghai-with-seasoned-vinegar.yaml',
    null,
    6,
    '½ cup chopped onion',
    790646,
    'Onions, yellow, raw',
    '0.936667',
    '80.00',
    'auto',
    null,
    '30.40',
    '1/2 cup · USDA portion of "Onions, raw"',
  ),
  (
    '1194-lumpiang-shanghai-with-seasoned-vinegar.yaml',
    null,
    7,
    '⅓ cup chopped carrot',
    2258586,
    'Carrots, mature, raw',
    '0.936667',
    '42.67',
    'auto',
    null,
    // RE-PIN (M86 batch, v90, 958: 2258586 carrots, 2346405 celery, 2514745
    // pork): was 20.48.
    '19.19',
    '1/3 cup · USDA portion of "Carrots, raw"',
  ),
  (
    '1194-lumpiang-shanghai-with-seasoned-vinegar.yaml',
    null,
    8,
    '⅓ cup chopped celery',
    2346405,
    'Celery, raw',
    '0.970000',
    '33.67',
    'auto',
    null,
    // RE-PIN (M86 batch, v90, 958: 2258586 carrots, 2346405 celery, 2514745
    // pork): was 5.62.
    '4.99',
    '1/3 cup · USDA portion of "Celery, raw"',
  ),
  (
    '1194-lumpiang-shanghai-with-seasoned-vinegar.yaml',
    null,
    9,
    '4 garlic cloves, peeled',
    1104647,
    'Garlic, raw',
    '0.970000',
    '12.00',
    'auto',
    null,
    '17.16',
    '4 × 3 g each',
  ),
  (
    '1194-lumpiang-shanghai-with-seasoned-vinegar.yaml',
    null,
    10,
    // RE-PIN (M105 batch, v118): lumpiang-shanghai-with-seasoned-vinegar|10 on 169231 4.00 → 3.00 g (3.20 → 2.40 kcal), the replay's row — was '4.00', '1 piece × 0.5 inch × 8 g per inch · approximate (ATK: a 1-inch piece fresh ginger ≈ 1 tablespoon)'; '3.20'.
    '1 (½-inch) piece ginger, peeled',
    169231,
    'Ginger root, raw',
    '0.886667',
    '3.00',
    'auto',
    null,
    '2.40',
    '1 piece × 0.5 inch × 6 g per inch · approximate (ATK: a 1-inch piece fresh ginger ≈ 1 tablespoon)',
  ),
  (
    '1194-lumpiang-shanghai-with-seasoned-vinegar.yaml',
    null,
    11,
    '1 large egg',
    748967,
    'Eggs, Grade A, Large, egg whole',
    '0.920000',
    '50.00',
    'auto',
    null,
    '74.00',
    '1 × 50 g each',
  ),
  (
    '1194-lumpiang-shanghai-with-seasoned-vinegar.yaml',
    null,
    12,
    '1 pound ground pork',
    2514745,
    'Pork, ground, raw',
    '1.000000',
    '453.59',
    'auto',
    null,
    // RE-PIN (M86 batch, v90, 958: 2258586 carrots, 2346405 celery, 2514745
    // pork): was 1034.19.
    '1056.87',
    'from 1 pound',
  ),
  (
    '1194-lumpiang-shanghai-with-seasoned-vinegar.yaml',
    null,
    13,
    '1 tablespoon soy sauce',
    2707442,
    'Soy sauce',
    '0.990000',
    '16.00',
    'auto',
    null,
    '8.48',
    '1 tablespoon · USDA portion',
  ),
  (
    '1194-lumpiang-shanghai-with-seasoned-vinegar.yaml',
    null,
    14,
    '1 teaspoon pepper',
    170931,
    'Spices, pepper, black',
    '1.000000',
    '2.30',
    'auto',
    null,
    '5.77',
    '1 teaspoon · USDA portion',
  ),
  (
    '1194-lumpiang-shanghai-with-seasoned-vinegar.yaml',
    null,
    15,
    '¼ teaspoon table salt',
    173468,
    'Salt, table',
    '1.000000',
    '1.50',
    'auto',
    null,
    '0.00',
    '1/4 teaspoon ≈ 1 mL',
  ),
  (
    '1194-lumpiang-shanghai-with-seasoned-vinegar.yaml',
    null,
    17,
    // RE-PIN (M105 batch, v118): lumpiang-shanghai-with-seasoned-vinegar|17 on 2710180 99.34 → 99.27 g (894.06 → 893.43 kcal), the replay's row — was '99.34'; '894.06'.
    '1½ quarts vegetable oil for frying',
    2710180,
    'Vegetable oil, NFS',
    '0.923333',
    '99.27',
    'auto',
    null,
    '893.43',
    "discarded in cooking — only the oil the fried food absorbs counted · approximation (frying oil absorbed: 7.62 % of the raw lumpia's weight — USDA FNDDS 2708702 recipe: 8 g oil per 104.99 g raw egg roll (no record for lumpia; read as Egg roll, with beef and/or pork))",
  ),
  (
    '0508-shu-mai-steamed-chinese-dumplings.yaml',
    null,
    0,
    '2 tablespoons soy sauce',
    2707442,
    'Soy sauce',
    '0.990000',
    '32.00',
    'auto',
    null,
    '16.96',
    '2 tablespoon · USDA portion',
  ),
  (
    '0508-shu-mai-steamed-chinese-dumplings.yaml',
    null,
    1,
    // RE-PIN (M105 batch, v118): shu-mai-steamed-chinese-dumplings|1 on 169599 1.17 → 1.77 g (3.91 → 5.94 kcal), the replay's row — was '1.17', '1/2 teaspoon · USDA portion'; '3.91'.
    '½ teaspoon unflavored powdered gelatin',
    169599,
    'Gelatins, dry powder, unsweetened',
    '1.000000',
    '1.77',
    'auto',
    null,
    '5.94',
    '1/2 teaspoon ≈ 2 mL · approximate (ATK: 2 teaspoons ≈ 1 packet; 1 package = ¼ ounce)',
  ),
  (
    '0508-shu-mai-steamed-chinese-dumplings.yaml',
    null,
    2,
    '1 pound boneless country-style pork spareribs, cut into 1-inch pieces',
    167895,
    'Pork, fresh, loin, country-style ribs, separable lean and fat, raw',
    '0.521429',
    '453.59',
    'auto',
    null,
    '857.29',
    'from 1 pound',
  ),
  (
    '0508-shu-mai-steamed-chinese-dumplings.yaml',
    null,
    3,
    '½ pound shrimp, peeled, deveined (see this page), tails removed, and halved lengthwise',
    175179,
    'Crustaceans, shrimp, raw',
    '0.953333',
    '226.80',
    'auto',
    null,
    '192.78',
    'from 1/2 pound',
  ),
  (
    '0508-shu-mai-steamed-chinese-dumplings.yaml',
    null,
    4,
    '¼ cup chopped water chestnuts',
    170066,
    'Waterchestnuts, chinese, (matai), raw',
    '0.970000',
    '31.00',
    'auto',
    null,
    '30.07',
    '1/4 cup · USDA portion',
  ),
  (
    '0508-shu-mai-steamed-chinese-dumplings.yaml',
    null,
    5,
    '4 dried shiitake mushroom caps (about ¾ ounce), soaked in hot water for 30 minutes, squeezed dry, and cut into ¼-inch dice',
    168436,
    'Mushrooms, shiitake, dried',
    '1.000000',
    '21.26',
    'auto',
    null,
    '62.94',
    'from 3/4 ounce',
  ),
  // RE-PIN (M90 batch, v89, cornstarch): was 15.97 g (the v89 replay's row).
  (
    '0508-shu-mai-steamed-chinese-dumplings.yaml',
    null,
    6,
    '2 tablespoons cornstarch',
    169698,
    'Cornstarch',
    '1.000000',
    '14.17',
    'auto',
    null,
    '54.01',
    '2 tablespoon ≈ 30 mL · approximate (ATK: 1 cup cornstarch = 4 ounces)',
  ),
  (
    '0508-shu-mai-steamed-chinese-dumplings.yaml',
    null,
    7,
    '2 tablespoons minced fresh cilantro leaves',
    169997,
    'Coriander (cilantro) leaves, raw',
    '0.870000',
    '2.00',
    'auto',
    null,
    '0.46',
    '2 tablespoon · USDA portion',
  ),
  (
    '0508-shu-mai-steamed-chinese-dumplings.yaml',
    null,
    8,
    '1 tablespoon toasted sesame oil',
    2710190,
    'Sesame oil',
    '0.673333',
    '14.00',
    'auto',
    null,
    '123.76',
    '1 tablespoon · USDA portion',
  ),
  (
    '0508-shu-mai-steamed-chinese-dumplings.yaml',
    null,
    9,
    '1 tablespoon dry sherry or Chinese rice cooking wine (Shaoxing)',
    175112,
    'Alcoholic beverage, wine, dessert, dry',
    '0.860000',
    '14.64',
    'auto',
    null,
    '22.25',
    '1 tablespoon ≈ 15 mL',
  ),
  (
    '0508-shu-mai-steamed-chinese-dumplings.yaml',
    null,
    10,
    '1 tablespoon rice wine vinegar',
    172240,
    'Vinegar, red wine',
    '0.586667',
    '14.93',
    'auto',
    null,
    '2.84',
    '1 tablespoon ≈ 15 mL',
  ),
  (
    '0508-shu-mai-steamed-chinese-dumplings.yaml',
    null,
    11,
    '2 teaspoons sugar',
    746784,
    'Sugars, granulated',
    '0.950000',
    '8.00',
    'auto',
    null,
    '30.80',
    '2 teaspoon · USDA portion',
  ),
  (
    '0508-shu-mai-steamed-chinese-dumplings.yaml',
    null,
    12,
    // RE-PIN (M105 batch, v118): shu-mai-steamed-chinese-dumplings|12 on 169231 5.32 → 4.00 g (4.26 → 3.20 kcal), the replay's row — was '5.32', '2 teaspoon ≈ 10 mL'; '4.26'.
    '2 teaspoons grated fresh ginger',
    169231,
    'Ginger root, raw',
    '0.886667',
    '4.00',
    'auto',
    null,
    '3.20',
    '2 teaspoon · USDA portion',
  ),
  (
    '0508-shu-mai-steamed-chinese-dumplings.yaml',
    null,
    13,
    '½ teaspoon table salt',
    173468,
    'Salt, table',
    '1.000000',
    '3.01',
    'auto',
    null,
    '0.00',
    '1/2 teaspoon ≈ 2 mL',
  ),
  (
    '0508-shu-mai-steamed-chinese-dumplings.yaml',
    null,
    14,
    '½ teaspoon ground black pepper',
    170931,
    'Spices, pepper, black',
    '1.000000',
    '1.16',
    'auto',
    null,
    '2.91',
    '1/2 teaspoon ≈ 2 mL',
  ),
  (
    '0508-shu-mai-steamed-chinese-dumplings.yaml',
    null,
    15,
    '1 (1 pound) package 5½-inch square egg roll wrappers',
    172802,
    'Wonton wrappers (includes egg roll wrappers)',
    '0.560000',
    '453.59',
    'auto',
    null,
    '1319.95',
    'from 1 pound',
  ),
  (
    '0508-shu-mai-steamed-chinese-dumplings.yaml',
    null,
    16,
    '¼ cup finely grated carrot (optional)',
    2258586,
    'Carrots, mature, raw',
    '0.936667',
    '27.50',
    'auto',
    null,
    // RE-PIN (M86 batch, v90, 958: 2258586 carrots): was 13.20.
    '12.37',
    '1/4 cup · USDA portion of "Carrots, raw"',
  ),
  (
    '0506-pork-and-cabbage-dumplingswor-tip.yaml',
    null,
    0,
    '¼ cup soy sauce',
    2707442,
    'Soy sauce',
    '0.990000',
    '68.61',
    'auto',
    null,
    '36.36',
    '1/4 cup ≈ 59 mL',
  ),
  (
    '0506-pork-and-cabbage-dumplingswor-tip.yaml',
    null,
    1,
    '2 tablespoons rice vinegar',
    2709351,
    'Vinegar',
    '0.565000',
    '30.00',
    'auto',
    null,
    '6.30',
    '2 tablespoon · USDA portion',
  ),
  (
    '0506-pork-and-cabbage-dumplingswor-tip.yaml',
    null,
    2,
    '2 tablespoons mirin or sweet sherry',
    2710692,
    'Wine, dessert, sweet',
    '0.990000',
    '29.28',
    'auto',
    null,
    '46.84',
    '2 tablespoon ≈ 30 mL · approximation (counted as Wine, dessert, sweet)',
  ),
  (
    '0506-pork-and-cabbage-dumplingswor-tip.yaml',
    null,
    3,
    '2 tablespoons water',
    null,
    'Water/ice — counts as zero',
    '1.000000',
    null,
    'confirmed',
    null,
    '0.00',
    null,
  ),
  (
    '0506-pork-and-cabbage-dumplingswor-tip.yaml',
    null,
    4,
    '1 teaspoon chili oil (optional)',
    2710180,
    'Vegetable oil, NFS',
    '0.990000',
    '4.53',
    'auto',
    null,
    '40.81',
    '1 teaspoon ≈ 5 mL · approximation (counted as Vegetable oil, NFS)',
  ),
  (
    '0506-pork-and-cabbage-dumplingswor-tip.yaml',
    null,
    5,
    '½ teaspoon toasted sesame oil',
    2710190,
    'Sesame oil',
    '0.673333',
    '2.27',
    'auto',
    null,
    '20.04',
    '1/2 teaspoon ≈ 2 mL',
  ),
  (
    '0506-pork-and-cabbage-dumplingswor-tip.yaml',
    null,
    6,
    '1 scallion, minced',
    2709794,
    'Onions, green, raw',
    '0.943333',
    '15.00',
    'auto',
    null,
    '4.80',
    '1 × 15 g each',
  ),
  // RE-PIN (M106 batch, v119): pork-and-cabbage-dumplingswor-tip|7 340.19 → 316.38 g (× 0.93) — was grams '340.19', kcal '54.43', basis 'from 12 ounce · nutrients of "Cabbage, chinese (pe-tsai), raw"'.
  (
    '0506-pork-and-cabbage-dumplingswor-tip.yaml',
    null,
    7,
    '12 ounces napa cabbage (½ medium head), cored and minced',
    2727583,
    'Cabbage, napa, leaf, destemmed, raw',
    '0.950000',
    '316.38',
    'auto',
    null,
    '50.62',
    'from 12 ounce × 0.93 edible · approximate (USDA AH-102 item 446: cabbage, Chinese, raw, retail pack → trimmed and cut for use 93 % (88–95)) · nutrients of "Cabbage, chinese (pe-tsai), raw"',
  ),
  (
    '0506-pork-and-cabbage-dumplingswor-tip.yaml',
    null,
    8,
    '¾ teaspoon table salt',
    173468,
    'Salt, table',
    '1.000000',
    '4.51',
    'auto',
    null,
    '0.00',
    '3/4 teaspoon ≈ 4 mL',
  ),
  (
    '0506-pork-and-cabbage-dumplingswor-tip.yaml',
    null,
    9,
    '12 ounces ground pork',
    2514745,
    'Pork, ground, raw',
    '1.000000',
    '340.19',
    'auto',
    null,
    // RE-PIN (M86 batch, v90, 958: 2514745 pork): was 775.64.
    '792.65',
    'from 12 ounce',
  ),
  (
    '0506-pork-and-cabbage-dumplingswor-tip.yaml',
    null,
    10,
    '4 scallions, minced',
    2709794,
    'Onions, green, raw',
    '0.943333',
    '60.00',
    'auto',
    null,
    '19.20',
    '4 × 15 g each',
  ),
  (
    '0506-pork-and-cabbage-dumplingswor-tip.yaml',
    null,
    11,
    '2 large egg whites, lightly beaten',
    747997,
    'Eggs, Grade A, Large, egg white',
    '0.950000',
    '66.00',
    'auto',
    null,
    '36.30',
    '2 × 33 g each',
  ),
  (
    '0506-pork-and-cabbage-dumplingswor-tip.yaml',
    null,
    12,
    '4 teaspoons soy sauce',
    2707442,
    'Soy sauce',
    '0.990000',
    '22.87',
    'auto',
    null,
    '12.12',
    '4 teaspoon ≈ 20 mL',
  ),
  (
    '0506-pork-and-cabbage-dumplingswor-tip.yaml',
    null,
    13,
    // RE-PIN (M105 batch, v118): pork-and-cabbage-dumplingswor-tip|13 on 169231 3.99 → 3.00 g (3.19 → 2.40 kcal), the replay's row — was '3.99', '1 1/2 teaspoon ≈ 7 mL'; '3.19'.
    '1½ teaspoons minced or grated fresh ginger',
    169231,
    'Ginger root, raw',
    '0.886667',
    '3.00',
    'auto',
    null,
    '2.40',
    '1 1/2 teaspoon · USDA portion',
  ),
  // RE-PIN (M82 batch, v84, C3a): was 3.00 g, 4.29 kcal (the v84 replay's row).
  (
    '0506-pork-and-cabbage-dumplingswor-tip.yaml',
    null,
    14,
    '1 medium garlic clove, minced or pressed through a garlic press (about 1 teaspoon)',
    1104647,
    'Garlic, raw',
    '0.970000',
    '2.80',
    'auto',
    null,
    '4.00',
    '1 teaspoon · USDA portion of "Garlic, raw"',
  ),
  (
    '0506-pork-and-cabbage-dumplingswor-tip.yaml',
    null,
    15,
    '⅛ teaspoon ground black pepper',
    170931,
    'Spices, pepper, black',
    '1.000000',
    '0.29',
    'auto',
    null,
    '0.73',
    '1/8 teaspoon ≈ 1 mL',
  ),
  (
    '0506-pork-and-cabbage-dumplingswor-tip.yaml',
    null,
    16,
    '24 round gyoza wrappers',
    172802,
    'Wonton wrappers (includes egg roll wrappers)',
    '1.000000',
    '192.00',
    'auto',
    null,
    '558.72',
    "24 round × 8.0 g each · approximate (FDC's 3½-inch square wonton wrapper, ATK's substitute)",
  ),
  (
    '0506-pork-and-cabbage-dumplingswor-tip.yaml',
    null,
    17,
    '4 teaspoons peanut or vegetable oil',
    2710187,
    'Peanut oil',
    '0.673333',
    '18.14',
    'auto',
    null,
    '163.25',
    '4 teaspoon ≈ 20 mL',
  ),
  (
    '0038-foolproof-vinaigrette.yaml',
    null,
    0,
    '1 tablespoon wine vinegar',
    172240,
    'Vinegar, red wine',
    '0.903333',
    '14.93',
    'auto',
    null,
    '2.84',
    '1 tablespoon ≈ 15 mL',
  ),
  (
    '0038-foolproof-vinaigrette.yaml',
    null,
    1,
    '1½ teaspoons very finely minced shallot',
    170499,
    'Shallots, raw',
    '0.920000',
    '5.00',
    'auto',
    null,
    '3.60',
    '1 1/2 teaspoon · USDA portion',
  ),
  (
    '0038-foolproof-vinaigrette.yaml',
    null,
    2,
    '½ teaspoon regular or light mayonnaise',
    2710204,
    'Mayonnaise, regular',
    '0.693333',
    '2.24',
    'auto',
    null,
    '15.25',
    '1/2 teaspoon ≈ 2 mL',
  ),
  (
    '0038-foolproof-vinaigrette.yaml',
    null,
    4,
    '⅛ teaspoon table salt',
    173468,
    'Salt, table',
    '1.000000',
    '0.75',
    'auto',
    null,
    '0.00',
    '1/8 teaspoon ≈ 1 mL',
  ),
  (
    '0038-foolproof-vinaigrette.yaml',
    null,
    5,
    'Ground black pepper',
    null,
    'Seasoning to taste — no measurable amount',
    '1.000000',
    null,
    'confirmed',
    null,
    '0.00',
    null,
  ),
  // RE-PIN (M82 batch, v84, C6a): was 40.81 g, 360.77 kcal (the v84 replay's row).
  (
    '0038-foolproof-vinaigrette.yaml',
    null,
    6,
    '3 tablespoons extra-virgin olive oil',
    748608,
    'Oil, olive, extra virgin',
    '1.000000',
    '40.23',
    'auto',
    null,
    // RE-PIN (M77 batch, v77): 748608 at SR 171413's 884 kcal — was '344.16'.
    '355.68',
    // RE-PIN (M77 batch, v77): the basis names 748608's nutrient sibling, SR 171413.
    '3 tablespoon · USDA portion · nutrients of "Oil, olive, salad or cooking"',
  ),
  (
    '0017-creamy-mushroom-soup.yaml',
    null,
    0,
    '6 tablespoons (¾ stick) unsalted butter',
    173430,
    'Butter, without salt',
    '1.000000',
    '85.08',
    'auto',
    null,
    '610.05',
    '6 tablespoon ≈ 89 mL',
  ),
  (
    '0017-creamy-mushroom-soup.yaml',
    null,
    1,
    '3 large shallots, minced (about ¾ cup)',
    170499,
    'Shallots, raw',
    '0.920000',
    '120.00',
    'auto',
    null,
    '86.40',
    '3/4 cup · USDA portion',
  ),
  // RE-PIN (M82 batch, v84, C3a): was 3.00 g, 4.29 kcal (the v84 replay's row).
  (
    '0017-creamy-mushroom-soup.yaml',
    null,
    2,
    '1 medium garlic clove, minced or pressed through a garlic press (about 1 teaspoon)',
    1104647,
    'Garlic, raw',
    '0.970000',
    '2.80',
    'auto',
    null,
    '4.00',
    '1 teaspoon · USDA portion of "Garlic, raw"',
  ),
  (
    '0017-creamy-mushroom-soup.yaml',
    null,
    3,
    '½ teaspoon freshly grated nutmeg',
    171326,
    'Spices, nutmeg, ground',
    '0.866667',
    '1.11',
    'auto',
    null,
    '5.82',
    '1/2 teaspoon ≈ 2 mL',
  ),
  (
    '0017-creamy-mushroom-soup.yaml',
    null,
    4,
    '2 pounds white mushrooms, wiped clean and sliced ¼ inch thick',
    1999629,
    'Mushrooms, white button',
    '0.983333',
    '907.18',
    'auto',
    null,
    // RE-PIN (M86 batch, v90, 958: 1999629 mushrooms, 2346386 cream, 1999628
    // mushrooms): was 283.04.
    '225.89',
    'from 2 pound',
  ),
  (
    '0017-creamy-mushroom-soup.yaml',
    null,
    5,
    '4 cups hot water',
    null,
    'Water/ice — counts as zero',
    '1.000000',
    null,
    'confirmed',
    null,
    '0.00',
    null,
  ),
  (
    '0017-creamy-mushroom-soup.yaml',
    null,
    6,
    '3½ cups low-sodium chicken broth',
    171609,
    'Soup, chicken broth, low sodium, canned',
    '0.873333',
    '828.06',
    'auto',
    null,
    '132.49',
    '3 1/2 cup ≈ 828 mL',
  ),
  (
    '0017-creamy-mushroom-soup.yaml',
    null,
    8,
    '⅓ cup Madeira or dry sherry',
    175112,
    'Alcoholic beverage, wine, dessert, dry',
    '0.860000',
    '78.07',
    'auto',
    null,
    '118.67',
    '1/3 cup ≈ 79 mL',
  ),
  (
    '0017-creamy-mushroom-soup.yaml',
    null,
    9,
    '1 cup heavy cream',
    2346386,
    'Cream, heavy',
    '1.000000',
    '238.95',
    'auto',
    null,
    // RE-PIN (M86 batch, v90, 958: 1999629 mushrooms, 2346386 cream, 1999628
    // mushrooms): was 820.35.
    '802.63',
    '1 cup ≈ 237 mL',
  ),
  (
    '0017-creamy-mushroom-soup.yaml',
    null,
    10,
    '2 teaspoons juice from 1 lemon',
    167747,
    'Lemon juice, raw',
    '0.953333',
    '10.15',
    'auto',
    null,
    '2.23',
    '2 teaspoon ≈ 10 mL',
  ),
  (
    '0017-creamy-mushroom-soup.yaml',
    null,
    11,
    'Table salt and ground black pepper',
    null,
    'Seasoning to taste — no measurable amount',
    '1.000000',
    null,
    'confirmed',
    null,
    '0.00',
    null,
  ),
  (
    '0017-creamy-mushroom-soup.yaml',
    null,
    12,
    '1 recipe Sautéed Wild Mushrooms, for garnish (recipe follows)',
    null,
    '',
    '1.000000',
    '255.20',
    'auto',
    null,
    // RE-PIN (M86 batch, v90, 958: 1999629 mushrooms, 2346386 cream, 1999628
    // mushrooms): was 303.37.
    '285.90',
    // RE-PIN (M86 batch, v90, 958: the child's 1999628 shiitake mushrooms): was
    // 303 kcal.
    'from the recipe Sautéed Wild Mushrooms: 255 g, 286 kcal',
  ),
  (
    '0017-creamy-mushroom-soup.yaml',
    'Sautéed Wild Mushrooms',
    0,
    '2 tablespoons unsalted butter',
    173430,
    'Butter, without salt',
    '1.000000',
    '28.36',
    'auto',
    null,
    '203.35',
    '2 tablespoon ≈ 30 mL',
  ),
  (
    '0017-creamy-mushroom-soup.yaml',
    'Sautéed Wild Mushrooms',
    1,
    '8 ounces shiitake, chanterelle, oyster, or cremini mushrooms, stems trimmed and discarded, mushrooms wiped clean and sliced thin',
    1999628,
    'Mushrooms, shiitake',
    '1.000000',
    '226.80',
    'auto',
    null,
    // RE-PIN (M86 batch, v90, 958: 1999629 mushrooms, 2346386 cream, 1999628
    // mushrooms): was 100.02.
    '82.55',
    'from 8 ounce',
  ),
  (
    '0017-creamy-mushroom-soup.yaml',
    'Sautéed Wild Mushrooms',
    2,
    'Table salt and ground black pepper',
    null,
    'Seasoning to taste — no measurable amount',
    '1.000000',
    null,
    'confirmed',
    null,
    '0.00',
    null,
  ),
  (
    '0172-braised-turkey.yaml',
    null,
    0,
    'Table salt and ground black pepper',
    null,
    'Seasoning to taste — no measurable amount',
    '1.000000',
    null,
    'confirmed',
    null,
    '0.00',
    null,
  ),
  (
    '0172-braised-turkey.yaml',
    null,
    1,
    '1 cup sugar',
    746784,
    'Sugars, granulated',
    '0.950000',
    '0.00',
    'auto',
    null,
    '0.00',
    'discarded in cooking — counted as 0 g',
  ),
  (
    '0172-braised-turkey.yaml',
    null,
    2,
    '1 (5- to 7-pound) whole bone-in, skin-on turkey breast, trimmed',
    171093,
    'Turkey, all classes, breast, meat and skin, raw',
    '0.545714',
    '1817.11',
    'auto',
    null,
    '2852.86',
    "from the printed weight (5–7 lb, the midpoint) × 0.67 edible · approximate (derived from USDA AH-102 items 2591 and 2593, fryer-roaster class: a breast sold with its upper back (rib) attached — the breast's meat and skin, 87 % (85–89) of its 33 of 43 parts, 66.8 %; the back is not counted)",
  ),
  // RE-PIN (M100 batch, v113, W6): on the leg record 171493 (was 171533, the flag dropped: they ARE the leg).
  (
    '0172-braised-turkey.yaml',
    null,
    3,
    '4 pounds turkey drumsticks and thighs, trimmed',
    171493,
    'Turkey, all classes, leg, meat and skin, raw',
    '1.000000',
    '1360.78',
    'auto',
    null,
    '1959.52',
    'from 4 pound × 0.75 edible · approximate (USDA AH-102 item 2596: turkey leg, raw, fryer-roaster class → meat and skin 75 % (70–79))',
  ),
  (
    '0172-braised-turkey.yaml',
    null,
    4,
    '3 medium onions, chopped medium',
    790646,
    'Onions, yellow, raw',
    '0.936667',
    '0.00',
    'auto',
    null,
    '0.00',
    'discarded in cooking — counted as 0 g · approximate (strained out and discarded — what it gives the liquid is not counted)',
  ),
  (
    '0172-braised-turkey.yaml',
    null,
    5,
    '3 medium celery ribs, chopped medium',
    2346405,
    'Celery, raw',
    '0.970000',
    '0.00',
    'auto',
    null,
    '0.00',
    'discarded in cooking — counted as 0 g · approximate (strained out and discarded — what it gives the liquid is not counted)',
  ),
  (
    '0172-braised-turkey.yaml',
    null,
    6,
    '2 medium carrots, peeled and chopped medium',
    2258586,
    'Carrots, mature, raw',
    '0.936667',
    '0.00',
    'auto',
    null,
    '0.00',
    'discarded in cooking — counted as 0 g · approximate (strained out and discarded — what it gives the liquid is not counted)',
  ),
  (
    '0172-braised-turkey.yaml',
    null,
    7,
    '6 medium garlic cloves, peeled and crushed',
    1104647,
    'Garlic, raw',
    '0.970000',
    '0.00',
    'auto',
    null,
    '0.00',
    'discarded in cooking — counted as 0 g · approximate (strained out and discarded — what it gives the liquid is not counted)',
  ),
  (
    '0172-braised-turkey.yaml',
    null,
    8,
    '2 bay leaves',
    170917,
    'Spices, bay leaf',
    '0.866667',
    '0.00',
    'auto',
    null,
    '0.00',
    'discarded in cooking — counted as 0 g · approximate (strained out and discarded — what it gives the liquid is not counted)',
  ),
  (
    '0172-braised-turkey.yaml',
    null,
    9,
    '6 sprigs fresh thyme',
    173470,
    'Thyme, fresh',
    '0.900000',
    '0.00',
    'auto',
    null,
    '0.00',
    'discarded in cooking — counted as 0 g · approximate (strained out and discarded — what it gives the liquid is not counted)',
  ),
  (
    '0172-braised-turkey.yaml',
    null,
    10,
    '6 sprigs fresh parsley',
    2709796,
    'Parsley, raw',
    '0.910000',
    '0.00',
    'auto',
    null,
    '0.00',
    'discarded in cooking — counted as 0 g · approximate (strained out and discarded — what it gives the liquid is not counted)',
  ),
  (
    '0172-braised-turkey.yaml',
    null,
    12,
    '4 tablespoons (½ stick) unsalted butter, melted',
    173430,
    'Butter, without salt',
    '1.000000',
    '56.72',
    'auto',
    null,
    '406.70',
    '4 tablespoon ≈ 59 mL',
  ),
  (
    '0172-braised-turkey.yaml',
    null,
    13,
    '4 cups low-sodium chicken broth',
    171609,
    'Soup, chicken broth, low sodium, canned',
    '0.873333',
    '946.35',
    'auto',
    null,
    '151.42',
    '4 cup ≈ 946 mL',
  ),
  (
    '0172-braised-turkey.yaml',
    null,
    14,
    '1 cup dry white wine',
    2710689,
    'Wine, white',
    '0.673333',
    '234.22',
    'auto',
    null,
    '192.06',
    '1 cup ≈ 237 mL',
  ),
  // RE-PIN (M82 batch, v84, C5a): was 22.62 g, 82.80 kcal (the v84 replay's row).
  (
    '0172-braised-turkey.yaml',
    null,
    15,
    // RE-PIN (M102 batch, v115): the v115 replay's row (braised-turkey|15,
    // 789951 26.58 g, 95.15 kcal): was record 789890, description 'ed,
    // bleached', kcal 97.27, confidence 0.950000.
    '3 tablespoons unbleached all-purpose flour',
    789951,
    'Flour, wheat, all-purpose, enriched, unbleached',
    '0.983333',
    '26.58',
    'auto',
    null,
    '95.15',
    '3 tablespoon ≈ 44 mL · approximate (ATK: 1 cup all-purpose flour = 5 ounces)',
  ),
  (
    '0172-braised-turkey.yaml',
    null,
    16,
    'Table salt and ground black pepper',
    null,
    'Seasoning to taste — no measurable amount',
    '1.000000',
    null,
    'confirmed',
    null,
    '0.00',
    null,
  ),
  (
    '0198-crispy-pan-fried-pork-chops.yaml',
    null,
    0,
    '⅔ cup cornstarch',
    169698,
    'Cornstarch',
    '1.000000',
    // RE-PIN (lane M, v147): the cornflakes share the coat budget (f .3236):
    // was 49.83 g, 189.85 kcal.
    '24.46',
    'auto',
    null,
    '93.19',
    "discarded in cooking — only the coat on the food counted · approximation (coat: 5.73 g carbohydrate per 100 g of the raw pork — USDA FNDDS 2705975 recipe: 15 g breading per 104.76 g raw chicken breast (no record for pork; read as Chicken breast, fried, coated, prepared skinless, coating eaten, from raw); the dredge's excess not counted)",
  ),
  // RE-PIN (M82 batch, v84, C3a): was 46.82 g, 20.13 kcal (the v84 replay's row).
  (
    '0198-crispy-pan-fried-pork-chops.yaml',
    null,
    1,
    '1 cup buttermilk',
    2705393,
    'Buttermilk',
    '0.990000',
    '46.85',
    'auto',
    null,
    '20.15',
    'discarded in cooking — only the dip on the food counted · approximation (dip: 1.17 g per g of the coat\'s carbohydrate — USDA FNDDS 2710785 "Breading or batter as ingredient in food": 15 g egg and 120 g water in 287 g at 40.1 g carbohydrate per 100 g; the dip\'s excess not counted)',
  ),
  // RE-PIN (M82 batch, v84, C3a): was 0.58 g, 0.83 kcal (the v84 replay's row).
  (
    '0198-crispy-pan-fried-pork-chops.yaml',
    null,
    3,
    '1 medium garlic clove, minced or pressed through a garlic press (about 1 teaspoon)',
    1104647,
    'Garlic, raw',
    '0.970000',
    '0.54',
    'auto',
    null,
    '0.77',
    'discarded in cooking — only the dip on the food counted · approximation (dip: 1.17 g per g of the coat\'s carbohydrate — USDA FNDDS 2710785 "Breading or batter as ingredient in food": 15 g egg and 120 g water in 287 g at 40.1 g carbohydrate per 100 g; the dip\'s excess not counted)',
  ),
  (
    '0198-crispy-pan-fried-pork-chops.yaml',
    null,
    4,
    '3 cups cornflakes',
    // RE-PIN (lane M, v147): on FNDDS 2708453 (matcher `_rankAs`), a part of
    // the coat budget: was the no-match row (null, 0.00 kcal).
    2708453,
    'Cereal, corn flakes, plain',
    '0.990000',
    '29.13',
    'auto',
    null,
    '106.32',
    "discarded in cooking — only the coat on the food counted · approximation (coat: 5.73 g carbohydrate per 100 g of the raw pork — USDA FNDDS 2705975 recipe: 15 g breading per 104.76 g raw chicken breast (no record for pork; read as Chicken breast, fried, coated, prepared skinless, coating eaten, from raw); the dredge's excess not counted)",
  ),
  // RE-PIN (since v143, 2026-12-15, lane S, the owner's ruling "The flour's
  // share"): step 1's ½ teaspoon is the cornflake crumbs' station — no
  // longer lost, it counts at the crumbs' share under the coat's note
  // (1.98 g) (was the 0 g `confirmed` rule row). RE-PIN (lane M, v147): the
  // crumbs' share is f .3236 with the cornflakes counted: was 1.98.
  (
    '0198-crispy-pan-fried-pork-chops.yaml',
    null,
    5,
    'Table salt and ground black pepper',
    173468,
    'Salt, table',
    '1.000000',
    '0.97',
    'auto',
    null,
    '0.00',
    "discarded in cooking — only the coat on the food counted · approximation (coat: 5.73 g carbohydrate per 100 g of the raw pork — USDA FNDDS 2705975 recipe: 15 g breading per 104.76 g raw chicken breast (no record for pork; read as Chicken breast, fried, coated, prepared skinless, coating eaten, from raw); the dredge's excess not counted)",
  ),
  (
    '0198-crispy-pan-fried-pork-chops.yaml',
    null,
    6,
    '8 (3- to 4-ounce) boneless pork chops, ½ to ¾ inch thick, trimmed',
    167839,
    'Pork, fresh, loin, top loin (chops), boneless, separable lean and fat, raw',
    '0.880000',
    '793.79',
    'auto',
    null,
    '1230.37',
    '8 × 99 g (printed 3–4 oz, the midpoint)',
  ),
  (
    '0198-crispy-pan-fried-pork-chops.yaml',
    null,
    7,
    '⅔ cup vegetable oil',
    2710180,
    'Vegetable oil, NFS',
    '0.923333',
    '53.02',
    'auto',
    null,
    '477.18',
    "discarded in cooking — only the oil the fried food absorbs counted · approximation (frying oil absorbed: 6.68 % of the raw pork's weight — USDA FNDDS 2705975 recipe: 7 g oil per 104.76 g raw chicken breast (no record for pork; read as Chicken breast, fried, coated, prepared skinless, coating eaten, from raw))",
  ),
  (
    '0198-crispy-pan-fried-pork-chops.yaml',
    null,
    8,
    'Lemon wedges, for serving',
    2709168,
    'Lemon, raw',
    '0.910000',
    '0.00',
    'auto',
    null,
    '0.00',
    'no amount on the line — counted as 0 g',
  ),
  // RE-PIN (M90 batch, v89, brown sugar): was 18.34 g (the v89 replay's row).
  (
    '0603-grilled-stuffed-pork-tenderloin.yaml',
    null,
    0,
    '4 teaspoons packed dark brown sugar',
    168833,
    'Sugars, brown',
    '0.683333',
    '16.54',
    'auto',
    null,
    '62.84',
    '4 teaspoon ≈ 20 mL · approximate (ATK: 1 cup packed brown sugar = 7 ounces)',
  ),
  // RE-PIN (M108 batch, v121): grilled-stuffed-pork-tenderloin|1 — the replay's row, its step salt on SR 173468
  // (was the 0 g `confirmed` seasoning rule row).
  (
    '0603-grilled-stuffed-pork-tenderloin.yaml',
    null,
    1,
    'Salt and pepper',
    173468,
    'Salt, table',
    '1.000000',
    '6.01',
    'auto',
    null,
    '0.00',
    'from step 1: 1 teaspoon (no amount on the line)',
  ),
  (
    '0603-grilled-stuffed-pork-tenderloin.yaml',
    null,
    2,
    '2 (1¼- to 1½-pound) pork tenderloins, trimmed',
    168312,
    'Pork, fresh, loin, tenderloin, separable lean and fat, raw',
    '1.000000',
    '1247.38',
    'auto',
    null,
    '1496.85',
    '2 × 624 g (printed 1¼–1½ lb, the midpoint)',
  ),
  (
    '0603-grilled-stuffed-pork-tenderloin.yaml',
    null,
    3,
    '1 recipe stuffing (recipes follow)',
    null,
    '',
    '1.000000',
    '0.00',
    'auto',
    'choose_recipe',
    '0.00',
    'a sub-recipe — counted as 0 g',
  ),
  (
    '0603-grilled-stuffed-pork-tenderloin.yaml',
    null,
    4,
    '1 cup baby spinach',
    1999632,
    'Spinach, baby',
    '1.000000',
    '30.00',
    'auto',
    null,
    // RE-PIN (M86 batch, v90, 958: 1999632 spinach, 2346392 nuts): was 7.98.
    '6.22',
    '1 cup · USDA portion of "Spinach, raw"',
  ),
  (
    '0603-grilled-stuffed-pork-tenderloin.yaml',
    null,
    5,
    '2 tablespoons olive oil',
    2710186,
    'Olive oil',
    '0.990000',
    '28.00',
    'auto',
    null,
    '252.00',
    '2 tablespoon · USDA portion',
  ),
  (
    '0603-grilled-stuffed-pork-tenderloin.yaml',
    'Olive and Sun-Dried Tomato Stuffing',
    0,
    '½ cup pitted kalamata olives',
    2710090,
    'Olives, black',
    '0.990000',
    '67.50',
    'auto',
    null,
    '78.30',
    '1/2 cup · USDA portion · approximation (counted as Olives, black)',
  ),
  (
    '0603-grilled-stuffed-pork-tenderloin.yaml',
    'Olive and Sun-Dried Tomato Stuffing',
    1,
    '½ cup oil-packed sun-dried tomatoes, rinsed and chopped coarse',
    169384,
    'Tomatoes, sun-dried, packed in oil, drained',
    '0.942857',
    '55.00',
    'auto',
    null,
    '117.15',
    '1/2 cup · USDA portion',
  ),
  (
    '0603-grilled-stuffed-pork-tenderloin.yaml',
    'Olive and Sun-Dried Tomato Stuffing',
    2,
    '4 anchovy fillets, rinsed',
    2706232,
    'Fish, anchovy',
    '0.890000',
    '16.00',
    'auto',
    null,
    '33.60',
    '4 · USDA per-item weight',
  ),
  (
    '0603-grilled-stuffed-pork-tenderloin.yaml',
    'Olive and Sun-Dried Tomato Stuffing',
    3,
    '2 garlic cloves, minced',
    1104647,
    'Garlic, raw',
    '0.970000',
    '6.00',
    'auto',
    null,
    '8.58',
    '2 × 3 g each',
  ),
  (
    '0603-grilled-stuffed-pork-tenderloin.yaml',
    'Olive and Sun-Dried Tomato Stuffing',
    4,
    '1 teaspoon minced fresh thyme',
    173470,
    'Thyme, fresh',
    '0.900000',
    '0.80',
    'auto',
    null,
    '0.81',
    '1 teaspoon · USDA portion',
  ),
  (
    '0603-grilled-stuffed-pork-tenderloin.yaml',
    'Olive and Sun-Dried Tomato Stuffing',
    5,
    '1 teaspoon grated lemon zest',
    167749,
    'Lemon peel, raw',
    '0.886667',
    '2.00',
    'auto',
    null,
    '0.94',
    '1 teaspoon · USDA portion',
  ),
  (
    '0603-grilled-stuffed-pork-tenderloin.yaml',
    'Olive and Sun-Dried Tomato Stuffing',
    6,
    'Salt and pepper',
    null,
    'Seasoning to taste — no measurable amount',
    '1.000000',
    null,
    'confirmed',
    null,
    '0.00',
    null,
  ),
  (
    '0603-grilled-stuffed-pork-tenderloin.yaml',
    'Porcini and Artichoke Stuffing',
    1,
    '3 ounces frozen artichoke hearts, thawed and patted dry (¾ cup)',
    168387,
    'Artichokes, (globe or french), frozen, unprepared',
    '0.563333',
    '85.05',
    'auto',
    null,
    '32.32',
    'from 3 ounce',
  ),
  // RE-PIN (M85 batch, v87): SR 170848 "Cheese, parmesan, hard" at 1.0 (was
  // 325036 at 0.983333, 119.35 kcal; the v87 replay's row).
  (
    '0603-grilled-stuffed-pork-tenderloin.yaml',
    'Porcini and Artichoke Stuffing',
    2,
    '1 ounce Parmesan cheese, grated (½ cup)',
    170848,
    'Cheese, parmesan, hard',
    '1.000000',
    '28.35',
    'auto',
    null,
    '111.13',
    'from 1 ounce',
  ),
  (
    '0603-grilled-stuffed-pork-tenderloin.yaml',
    'Porcini and Artichoke Stuffing',
    3,
    '¼ cup oil-packed sun-dried tomatoes, rinsed and chopped coarse',
    169384,
    'Tomatoes, sun-dried, packed in oil, drained',
    '0.942857',
    '27.50',
    'auto',
    null,
    '58.58',
    '1/4 cup · USDA portion',
  ),
  (
    '0603-grilled-stuffed-pork-tenderloin.yaml',
    'Porcini and Artichoke Stuffing',
    4,
    '¼ cup fresh parsley leaves',
    2709796,
    'Parsley, raw',
    '0.910000',
    '15.00',
    'auto',
    null,
    '5.40',
    '1/4 cup · USDA portion',
  ),
  (
    '0603-grilled-stuffed-pork-tenderloin.yaml',
    'Porcini and Artichoke Stuffing',
    5,
    '2 tablespoons pine nuts, toasted',
    2346392,
    'Nuts, pine nuts, raw',
    '1.000000',
    '16.27',
    'auto',
    null,
    // RE-PIN (M86 batch, v90, 958: 1999632 spinach, 2346392 nuts): was 112.07.
    '104.59',
    '2 tablespoon ≈ 30 mL',
  ),
  (
    '0603-grilled-stuffed-pork-tenderloin.yaml',
    'Porcini and Artichoke Stuffing',
    6,
    '2 garlic cloves, minced',
    1104647,
    'Garlic, raw',
    '0.970000',
    '6.00',
    'auto',
    null,
    '8.58',
    '2 × 3 g each',
  ),
  (
    '0603-grilled-stuffed-pork-tenderloin.yaml',
    'Porcini and Artichoke Stuffing',
    7,
    '1 teaspoon grated lemon zest plus 2 teaspoons juice',
    167747,
    'Lemon juice, raw',
    '0.953333',
    '10.15',
    'auto',
    null,
    '2.23',
    '2 teaspoon ≈ 10 mL · juice only (the zest is dropped)',
  ),
  (
    '0603-grilled-stuffed-pork-tenderloin.yaml',
    'Porcini and Artichoke Stuffing',
    8,
    'Salt and pepper',
    null,
    'Seasoning to taste — no measurable amount',
    '1.000000',
    null,
    'confirmed',
    null,
    '0.00',
    null,
  ),
  (
    '0050-brussels-sprout-salad-with-warm-mustard-vinaigrette.yaml',
    null,
    0,
    '5 tablespoons white wine vinegar',
    172240,
    'Vinegar, red wine',
    '0.586667',
    '74.67',
    'auto',
    null,
    '14.19',
    '5 tablespoon ≈ 74 mL',
  ),
  (
    '0050-brussels-sprout-salad-with-warm-mustard-vinaigrette.yaml',
    null,
    2,
    '1 teaspoon sugar',
    746784,
    'Sugars, granulated',
    '0.950000',
    '4.00',
    'auto',
    null,
    '15.40',
    '1 teaspoon · USDA portion',
  ),
  // RE-PIN (M108 batch, v121): brussels-sprout-salad-with-warm-mustard-vinaigrette|3 — the replay's row, its step salt on SR 173468
  // (was the 0 g `confirmed` seasoning rule row).
  (
    '0050-brussels-sprout-salad-with-warm-mustard-vinaigrette.yaml',
    null,
    3,
    'Table salt and pepper',
    173468,
    'Salt, table',
    '1.000000',
    '1.50',
    'auto',
    null,
    '0.00',
    'from step 1: ¼ teaspoon (no amount on the line)',
  ),
  (
    '0050-brussels-sprout-salad-with-warm-mustard-vinaigrette.yaml',
    null,
    4,
    '1 shallot, halved through root end and sliced thin crosswise',
    170499,
    'Shallots, raw',
    '0.920000',
    '30.00',
    'auto',
    null,
    '21.60',
    '1 × 30 g each',
  ),
  (
    '0050-brussels-sprout-salad-with-warm-mustard-vinaigrette.yaml',
    null,
    5,
    '¼ cup dried apricots, chopped',
    2709197,
    'Apricot, dried',
    '0.990000',
    '40.00',
    'auto',
    null,
    '96.40',
    '1/4 cup · USDA portion',
  ),
  (
    '0050-brussels-sprout-salad-with-warm-mustard-vinaigrette.yaml',
    null,
    6,
    '5 tablespoons vegetable oil',
    2710180,
    'Vegetable oil, NFS',
    '0.923333',
    '70.00',
    'auto',
    null,
    '630.00',
    '5 tablespoon · USDA portion',
  ),
  (
    '0050-brussels-sprout-salad-with-warm-mustard-vinaigrette.yaml',
    null,
    7,
    '⅓ cup shelled pistachios, chopped',
    2515379,
    'Nuts, pistachio nuts, raw',
    '0.511667',
    '41.00',
    'auto',
    null,
    // RE-PIN (M86 batch, v90, 958: 2515379 nuts, 2685575 brussels sprouts): was
    // 245.17.
    '229.88',
    '1/3 cup · USDA portion of "Nuts, pistachio nuts, dry roasted, without salt added"',
  ),
  (
    '0050-brussels-sprout-salad-with-warm-mustard-vinaigrette.yaml',
    null,
    8,
    '1½ pounds Brussels sprouts, trimmed, halved, and sliced thin',
    2685575,
    'Brussels sprouts, raw',
    '1.000000',
    '612.35',
    'auto',
    null,
    // RE-PIN (M86 batch, v90, 958: 2515379 nuts, 2685575 brussels sprouts): was
    // 364.35.
    '298.83',
    'from 1 1/2 pound × 0.90 edible · approximate (USDA AH-102 item 423: Brussels sprouts, raw, untrimmed, good quality → trimmed, ready to cook 90 % (88–92; outer leaves 10))',
  ),
  (
    '0050-brussels-sprout-salad-with-warm-mustard-vinaigrette.yaml',
    null,
    9,
    '1½ ounces (1½ cups) watercress, chopped',
    170068,
    'Watercress, raw',
    '0.920000',
    '42.52',
    'auto',
    null,
    '4.68',
    'from 1 1/2 ounce',
  ),
  (
    '0050-brussels-sprout-salad-with-warm-mustard-vinaigrette.yaml',
    null,
    10,
    '4 ounces ricotta salata, shaved into thin strips using vegetable peeler',
    173420,
    'Cheese, feta',
    '1.000000',
    '113.40',
    'auto',
    null,
    '300.50',
    "from 4 ounce · approximation (counted as Cheese, feta) · approximate (FDC holds no ricotta salata — a stand-in by class; feta's sodium (1,139 mg per 100 g) and fat (21.49 g per 100 g) counted)",
  ),
  (
    '0521-fried-rice-with-shrimp-pork-and-shiitakes.yaml',
    null,
    0,
    '½ ounce (5 to 6 medium) dried shiitake mushrooms',
    168436,
    'Mushrooms, shiitake, dried',
    '1.000000',
    '14.17',
    'auto',
    null,
    '41.96',
    'from 1/2 ounce',
  ),
  (
    '0521-fried-rice-with-shrimp-pork-and-shiitakes.yaml',
    null,
    1,
    '¼ cup oyster-flavored sauce',
    2707150,
    'Oyster sauce',
    '0.990000',
    '64.00',
    'auto',
    null,
    '32.64',
    '1/4 cup · USDA portion',
  ),
  (
    '0521-fried-rice-with-shrimp-pork-and-shiitakes.yaml',
    null,
    2,
    '1 tablespoon soy sauce',
    2707442,
    'Soy sauce',
    '0.990000',
    '16.00',
    'auto',
    null,
    '8.48',
    '1 tablespoon · USDA portion',
  ),
  (
    '0521-fried-rice-with-shrimp-pork-and-shiitakes.yaml',
    null,
    3,
    '3 tablespoons plus 1½ teaspoons peanut or vegetable oil',
    2710187,
    'Peanut oil',
    '0.673333',
    '48.80',
    'auto',
    null,
    '439.22',
    '3 tablespoon · USDA portion + 1½ teaspoons peanut or vegetable oil',
  ),
  (
    '0521-fried-rice-with-shrimp-pork-and-shiitakes.yaml',
    null,
    4,
    '2 large eggs, lightly beaten',
    748967,
    'Eggs, Grade A, Large, egg whole',
    '0.920000',
    '100.00',
    'auto',
    null,
    '148.00',
    '2 × 50 g each',
  ),
  (
    '0521-fried-rice-with-shrimp-pork-and-shiitakes.yaml',
    null,
    5,
    '8 ounces small shrimp (51 to 60 per pound), peeled and deveined (see this page)',
    175179,
    'Crustaceans, shrimp, raw',
    '0.953333',
    '226.80',
    'auto',
    null,
    '192.78',
    'from 8 ounce',
  ),
  (
    '0521-fried-rice-with-shrimp-pork-and-shiitakes.yaml',
    null,
    6,
    '1 cup frozen peas, thawed',
    170016,
    "Peas, green, frozen, unprepared (Includes foods for USDA's Food Distribution Program)",
    '0.880000',
    '134.00',
    'auto',
    null,
    '103.18',
    '1 cup · USDA portion',
  ),
  (
    '0521-fried-rice-with-shrimp-pork-and-shiitakes.yaml',
    null,
    7,
    '8 ounces sliced smoked ham, cut into ½-inch pieces',
    174611,
    'Ham, honey, smoked, cooked',
    '0.840000',
    '226.80',
    'auto',
    null,
    '276.69',
    'from 8 ounce',
  ),
  // RE-PIN (M82 batch, v84, C3a): was 6.00 g, 8.58 kcal (the v84 replay's row).
  (
    '0521-fried-rice-with-shrimp-pork-and-shiitakes.yaml',
    null,
    8,
    '2 medium garlic cloves, minced or pressed through a garlic press (about 2 teaspoons)',
    1104647,
    'Garlic, raw',
    '0.970000',
    '5.60',
    'auto',
    null,
    '8.01',
    '2 teaspoon · USDA portion of "Garlic, raw"',
  ),
  // RE-PIN (M87 batch, v91, Q1 (b′)): the line names its own "Basic White
  // Rice" (the two words both end in, at its printed yield) — a `recipe` row
  // at 1.0: was 2708408 'Rice, white, cooked, no added fat' 0.990000,
  // 790.00 g, 1019.10 kcal, '5 cup · USDA portion'.
  (
    '0521-fried-rice-with-shrimp-pork-and-shiitakes.yaml',
    null,
    9,
    '5 cups cold cooked white rice, large clumps broken up with fingers',
    null,
    '',
    '1.000000',
    '402.20',
    'auto',
    null,
    '1486.68',
    'from the recipe Basic White Rice: 402 g, 1,487 kcal',
  ),
  (
    '0521-fried-rice-with-shrimp-pork-and-shiitakes.yaml',
    null,
    10,
    '1 cup bean sprouts',
    2709768,
    'Bean sprouts, raw',
    '0.943333',
    '90.00',
    'auto',
    null,
    '27.00',
    '1 cup · USDA portion',
  ),
  (
    '0521-fried-rice-with-shrimp-pork-and-shiitakes.yaml',
    null,
    11,
    '5 scallions, sliced thin',
    2709794,
    'Onions, green, raw',
    '0.943333',
    '75.00',
    'auto',
    null,
    '24.00',
    '5 × 15 g each',
  ),
];

// GENERATED by fix73/gen73.py: (file, section, status, the v72 status, per serving, batch energy) — this tree; every
// total but the status equal on both trees
const List<(String, String?, String, String, String, String)> _totals = [
  // RE-PIN (M90 batch, v89): the six keys' prints in its rows — was 404.60, 1618.39.
  // RE-PIN (M106 batch, v119): guay-tiew-tom-yum-goong-thai-hot-and-sour-noodle-soup-with-shrimp|8 226.80 → 219.99 g (× 0.97) — was 397.51, 1590.03.
  (
    '0011-guay-tiew-tom-yum-goong-thai-hot-and-sour-noodle-soup-with-shrimp.yaml',
    null,
    'complete',
    'partial',
    // RE-PIN (M86 batch, v90, 958: 1999627 mushroom): was 401.87.
    // RE-PIN (Matcher v149, 2026-12-17): the chiles "for serving" — was
    // 396.94, 1587.77.
    '397.28',
    // RE-PIN (M86 batch, v90, 958: 1999627 mushroom): was 1607.50.
    '1589.13',
  ),
  // RE-PIN (M90 batch, v89): the six keys' prints in its rows — was 455.70, 455.70.
  (
    '0011-guay-tiew-tom-yum-goong-thai-hot-and-sour-noodle-soup-with-shrimp.yaml',
    'Nam Prik Pao (Thai Chili Jam)',
    'complete',
    'complete',
    '445.45',
    '445.45',
  ),
  (
    '0551-panang-beef-curry.yaml',
    null,
    'partial',
    'partial',
    '590.16',
    '3540.97',
  ),
  // RE-PIN (M90 batch, v89): the six keys' prints in its rows — was 1097.02, 4388.06.
  (
    '0615-oven-barbecued-spareribs.yaml',
    null,
    'complete',
    'partial',
    '1093.17',
    '4372.69',
  ),
  (
    '0926-buttermilk-vanilla-panna-cotta-with-berries-and-honey.yaml',
    null,
    'complete',
    'complete',
    // RE-PIN (M86 batch, v90, 958: 2346386 cream): was 281.02.
    // RE-PIN (M105 batch, v118): buttermilk-vanilla-panna-cotta|1 gelatin at the corpus packet (0.7190 g/mL), 4.67 → 7.09 g (+8.11 kcal ÷ 8) — was '276.59'.
    '277.61',
    // RE-PIN (M86 batch, v90, 958: 2346386 cream): was 2248.19.
    // RE-PIN (M105 batch, v118): buttermilk-vanilla-panna-cotta|1 gelatin, +8.11 kcal — was '2212.74'.
    '2220.85',
  ),
  (
    '1194-lumpiang-shanghai-with-seasoned-vinegar.yaml',
    null,
    'complete',
    'complete',
    // RE-PIN (M86 batch, v90, 958: 2258586 carrots, 2346405 celery, 2514745
    // pork): was 655.51.
    // RE-PIN (M105 batch, v118): lumpiang-shanghai|10 ginger 4.00 → 3.00 g and |17's uptake 99.34 → 99.27 g — was '658.97'.
    '658.73',
    // RE-PIN (M86 batch, v90, 958: 2258586 carrots, 2346405 celery, 2514745
    // pork): was 3933.07.
    // RE-PIN (M105 batch, v118): lumpiang-shanghai|10 ginger 4.00 → 3.00 g
    // and |17's uptake 99.34 → 99.27 g: was '3953.84'.
    '3952.41',
  ),
  // RE-PIN (M90 batch, v89): the six keys' prints in its rows — was 68.57, 2742.91.
  (
    '0508-shu-mai-steamed-chinese-dumplings.yaml',
    null,
    'complete',
    'complete',
    // RE-PIN (M86 batch, v90, 958: 2258586 carrots): was 68.40.
    // RE-PIN (M105 batch, v118): shu-mai|1 gelatin at the corpus packet, 1.17
    // → 1.77 g (+2.03 kcal), and |12 ginger on 169231's own tsp, 5.32 → 4.00
    // g (−1.06): was '68.38', '2735.25'.
    '68.41',
    // RE-PIN (M86 batch, v90, 958: 2258586 carrots): was 2736.08.
    '2736.22',
  ),
  // RE-PIN (M82 batch, v84): was 74.29, 1783.03 (the replay 74.33 → 74.32).
  // RE-PIN (M106 batch, v119): pork-and-cabbage-dumplingswor-tip|7 340.19 → 316.38 g (× 0.93) — was 74.96, 1798.96.
  (
    '0506-pork-and-cabbage-dumplingswor-tip.yaml',
    null,
    'complete',
    'complete',
    // RE-PIN (M86 batch, v90, 958: 2514745 pork): was 74.28.
    // RE-PIN (M105 batch, v118): its |13 ginger on 169231's own tsp, 3.99 →
    // 3.00 g (−0.79 kcal): was '74.99', '1799.76'.
    '74.80',
    // RE-PIN (M86 batch, v90, 958: 2514745 pork): was 1782.75.
    '1795.15',
  ),
  // RE-PIN (M82 batch, v84): was 384.04, 384.04 (the replay 384.04 → 378.94).
  (
    '0038-foolproof-vinaigrette.yaml',
    null,
    'complete',
    'complete',
    // RE-PIN (M77 batch, v77): the EVOO rows at SR 171413's 884 kcal (|6, 3 tablespoons) — was 367.43
    // and 367.43 (M73 moved neither).
    '378.94',
    '378.94',
  ),
  // RE-PIN (M82 batch, v84, C3a): was 399.41, 2396.43 (the replay 399.43 →
  // 399.38: its |2 garlic clove at its printed teaspoon).
  (
    '0017-creamy-mushroom-soup.yaml',
    null,
    'complete',
    'complete',
    // RE-PIN (M86 batch, v90, 958: 1999629 mushrooms, 2346386 cream, 1999628
    // mushrooms): was 399.36.
    '383.97',
    // RE-PIN (M86 batch, v90, 958: 1999629 mushrooms, 2346386 cream, 1999628
    // mushrooms): was 2396.15.
    '2303.81',
  ),
  (
    '0017-creamy-mushroom-soup.yaml',
    'Sautéed Wild Mushrooms',
    'complete',
    'complete',
    // RE-PIN (M86 batch, v90, 958: 1999628 shiitake mushrooms): was 303.37,
    // 303.37.
    '285.90',
    '285.90',
  ),
  // RE-PIN (M82 batch, v84): was 578.50, 5785.01 (the replay 578.50 → 579.95).
  // RE-PIN (M83 batch, v85): was 579.95, 5799.48 — B5: the porcini |11
  // strained out, −41.96 kcal a batch (the replay 579.95 → 575.75).
  // RE-PIN (M92 batch, v94): was 575.75, 5757.53 — Q8 (b″): |2 and |3 on the
  // roasted turkey pairs, −396.83 kcal a batch (the replay 575.75 → 536.07).
  // RE-PIN (M100 batch, v113, W6): was 536.07, 5360.70 — |3 on the leg record
  // 171493 (no [braisedKept] key: its −163.40 deduction gone; the row
  // −231.33), −67.94 a batch (the replay 536.07 → 529.28).
  (
    '0172-braised-turkey.yaml',
    null,
    'complete',
    'complete',
    // RE-PIN (M102 batch, v115): the unbleached flour rows on 789951 (the v115
    // replay): was 529.28.
    '529.06',
    // RE-PIN (M102 batch, v115): the unbleached flour rows on 789951 (this
    // test's compute): was 5292.76.
    '5290.64',
  ),
  // RE-PIN (M82 batch, v84): was 480.50, 1922.00 (the replay 480.50 → 480.49).
  // RE-PIN (lane M, v147): the cornflakes counted — complete: was partial,
  // 480.49, 1921.95 (the v147 replay: 482.90).
  (
    '0198-crispy-pan-fried-pork-chops.yaml',
    null,
    'complete',
    'partial',
    '482.90',
    '1931.62',
  ),
  // RE-PIN (M90 batch, v89): the six keys' prints in its rows — was 304.42, 1826.51.
  (
    '0603-grilled-stuffed-pork-tenderloin.yaml',
    null,
    'partial',
    'partial',
    // RE-PIN (M86 batch, v90, 958: 1999632 spinach, 2346392 nuts): was 303.28.
    '302.99',
    // RE-PIN (M86 batch, v90, 958: 1999632 spinach, 2346392 nuts): was 1819.68.
    '1817.91',
  ),
  (
    '0603-grilled-stuffed-pork-tenderloin.yaml',
    'Olive and Sun-Dried Tomato Stuffing',
    'complete',
    'complete',
    '239.38',
    '239.38',
  ),
  (
    '0603-grilled-stuffed-pork-tenderloin.yaml',
    'Porcini and Artichoke Stuffing',
    'complete',
    'complete',
    // RE-PIN (M85 batch, v87): was 380.49 / 380.49 — |2's Parmesan on SR
    // 170848 (the v87 replay's section batch kcal 380.49 → 372.26).
    // RE-PIN (M86 batch, v90, 958: |5 2346392 pine nuts): was 372.26,
    // 372.26.
    '364.78',
    '364.78',
  ),
  (
    '0050-brussels-sprout-salad-with-warm-mustard-vinaigrette.yaml',
    null,
    'complete',
    'complete',
    // RE-PIN (M86 batch, v90, 958: 2515379 nuts, 2685575 brussels sprouts): was
    // 283.63.
    '270.16',
    // RE-PIN (M86 batch, v90, 958: 2515379 nuts, 2685575 brussels sprouts): was
    // 1701.76.
    '1620.95',
  ),
  // RE-PIN (M82 batch, v84): was 580.41, 2321.62 (the replay 580.41 → 580.26).
  // RE-PIN (M87 batch, v91, Q1 (b′)): |9 routed to its own Basic White Rice
  // (+467.58; the replay 580.26 → 697.16): was 580.26, 2321.05.
  (
    '0521-fried-rice-with-shrimp-pork-and-shiitakes.yaml',
    null,
    'complete',
    'complete',
    '697.16',
    '2788.63',
  ),
];

// The flavourings' negatives: real normalized items of corpus lines (thai
// basil leaves 6 lines, goan-pork-vindaloo|6's loose black tea), pinned real
// by the census test. RE-PIN (M100 batch, v113, L368): palak-dal|9's 'curry
// leaves' left the list — a zero flavouring since v113 (pinned isTrue in
// the C3 test below and in nutrition_v113_test.dart).
const _leafAndTeaNegatives = [
  'thai basil leaves',
  'loose black tea',
];

void main() {
  test('pD C3: the two flavourings are the NORMALIZED items the corpus '
      'lines print (plural) — the decision keys (singular) are not', () {
    expect(isZeroNutrientFlavouring('makrut lime leaves'), isTrue);
    // RE-PIN (M100 batch, v113, L368): was isFalse (a negative below) — the
    // curry leaves are a zero flavouring, both numbers.
    expect(isZeroNutrientFlavouring('curry leaves'), isTrue);
    expect(
      isZeroNutrientFlavouring('ground lapsang souchong tea leaves'),
      isTrue,
    );
    // RE-PIN (fix101 batch, v101, Run 073 S3 / U8): was isFalse — the
    // singular is listed too (a person's "1 makrut lime leaf" fell through
    // to the FDC ranking); the tea's singular stays unlisted (no ruling).
    expect(isZeroNutrientFlavouring('makrut lime leaf'), isTrue);
    expect(
      isZeroNutrientFlavouring('ground lapsang souchong tea leaf'),
      isFalse,
    );
    // The class stays explicit: no word match reaches another leaf or tea
    // (each a corpus line's normalized item — the census pins it).
    for (final item in _leafAndTeaNegatives) {
      expect(isZeroNutrientFlavouring(item), isFalse, reason: item);
    }
  });

  test('pD C4 / R1 / pE R-E4: the stand-in arms over every v72 replay row '
      'on 326698, 168436 and 172802 — 70 Dijon, 16 whole-grain and 15 '
      'porcini lines flagged, the 7 other mustards, the 7 shiitake lines, '
      'shu-mai and the gyoza not; one lumpia sheet flagged', () {
    expect(
      [
        _dijon,
        _wholeGrain,
        _otherMustard,
        _porcini,
        _shiitake,
        _wrappers,
      ].map((l) => l.length),
      [70, 16, 7, 15, 7, 3],
    );
    for (final (file, _, position, raw) in _dijon) {
      expect(
        trimStandInFlagOf(raw, 326698),
        _dijonFlag,
        reason: '$file|$position',
      );
      // The arm is the record's: SR 172234 (the other prepared-yellow hit
      // in the cached 'mustard prepared' answer) says nothing.
      expect(trimStandInFlagOf(raw, 172234), isNull, reason: '$file|$position');
    }
    // R1: the whole-grain lines carry their own text (the Dijon arm reads
    // none of them); the arm is the record's too — no row sits on 172234.
    for (final (file, _, position, raw) in _wholeGrain) {
      expect(
        trimStandInFlagOf(raw, 326698),
        _wholeGrainFlag,
        reason: '$file|$position',
      );
      expect(trimStandInFlagOf(raw, 172234), isNull, reason: '$file|$position');
    }
    // Yellow mustard (the record's own food) and the prepared brown.
    for (final (file, _, position, raw) in _otherMustard) {
      expect(trimStandInFlagOf(raw, 326698), isNull, reason: '$file|$position');
    }
    for (final (file, _, position, raw) in _porcini) {
      expect(
        trimStandInFlagOf(raw, 168436),
        _porciniFlag,
        reason: '$file|$position',
      );
    }
    for (final (file, _, position, raw) in _shiitake) {
      expect(trimStandInFlagOf(raw, 168436), isNull, reason: '$file|$position');
    }
    expect(
      [for (final (_, _, _, raw) in _wrappers) trimStandInFlagOf(raw, 172802)],
      [null, null, _lumpiaFlag],
    );
  });

  test('F7: the berries read the cached raspberries answer ranked as raw '
      'raspberries; the frozen ones keep their own rank-as', () {
    expect(rankAsFor('raspberries and or blackberries'), (
      query: 'raspberries raw',
      answer: 'raspberries',
    ));
    expect(rankAsFor('frozen raspberries'), (
      query: 'raspberries frozen',
      answer: 'raspberries',
    ));
  });

  group('matcher v73 (batch M73)', skip: skipIfNoCorpus, () {
    late Directory tempDir;
    late SaltDatabase db;
    late FixtureProvider provider;
    final recipes = <String, Recipe>{};

    Future<Recipe> compute(Recipe recipe) async {
      db.upsertRecipe(recipe, sourceSlug: _source, contentHash: recipe.id);
      final stored = db.recipeByIdOrSlug(recipe.id)!.recipe;
      for (final key in sectionChildKeysOf(db, stored, ResolverMemo(db))) {
        expect(
          await matchAndCompute(
            db,
            provider,
            nutritionRecipeOf(db, key)!.recipe,
          ),
          isNull,
        );
      }
      expect(await matchAndCompute(db, provider, stored), isNull);
      return db.recipeByIdOrSlug(recipe.id)!.recipe;
    }

    setUpAll(() async {
      tempDir = Directory.systemTemp.createTempSync('salt-v73-');
      final config = ServerConfig(
        dataDir: tempDir.path,
        logLevel: Level.WARNING,
        trustProxy: false,
      );
      db = SaltDatabase.open(config.dbPath)
        ..upsertSource(slug: _source, name: 'ATK', type: 'epub');
      provider = FixtureProvider(pending: {...pendingSearches});
      for (final file in _files) {
        recipes[file] = await compute(loadCorpusRecipe(file));
      }
      expect({
        for (final (file, _, _, _, _, _, _, _, _, _, _, _) in [
          ..._reach,
          ..._unmoved,
        ])
          file,
      }, _files.toSet());
    });

    tearDownAll(() {
      db.dispose();
      tempDir.deleteSync(recursive: true);
    });

    Recipe recipeIn(String file, String? section) => section == null
        ? recipes[file]!
        : nutritionRecipeOf(
            db,
            sectionKeyOf(recipes[file]!.id, section),
          )!.recipe;

    IngredientMatchRow rowIn(String file, int position, {String? section}) => db
        .ingredientMatchesFor(recipeIn(file, section).id)
        .singleWhere((m) => m.position == position);

    String? basisIn(String file, int position, {String? section}) =>
        gramBasisFor(
          db,
          nutritionLines(recipeIn(file, section))[position],
          rowIn(file, position, section: section),
          recipe: recipeIn(file, section),
        );

    void expectRows(List<_Row> rows) {
      for (final (
            file,
            section,
            position,
            raw,
            fdcId,
            description,
            confidence,
            grams,
            status,
            hold,
            kcal,
            basis,
          )
          in rows) {
        final line = nutritionLines(recipeIn(file, section))[position];
        final row = rowIn(file, position, section: section);
        final reason = '$file|${section ?? ''}|$position';
        expect(line.raw, raw, reason: reason);
        expect(row.fdcId, fdcId, reason: reason);
        expect(row.description ?? '', description, reason: reason);
        expect(row.confidence.toStringAsFixed(6), confidence, reason: reason);
        expect(row.grams?.toStringAsFixed(2), grams, reason: reason);
        expect(row.status, status, reason: reason);
        expect(row.hold, hold, reason: reason);
        expect(_kcal(db, row, line).toStringAsFixed(2), kcal, reason: reason);
        expect(
          basisIn(file, position, section: section),
          basis,
          reason: reason,
        );
      }
    }

    test('M73 reaches exactly its rows here (3 flavouring rule rows, 7 '
        'flagged — brussels|1 whole-grain by R1 —, the berries re-recorded; '
        'every kcal unchanged)', () {
      expect(_reach, hasLength(11));
      expectRows(_reach);
    });

    test('every other row of these recipes equals v72', () {
      expect(_unmoved, hasLength(188));
      expectRows(_unmoved);
    });

    test('the totals: per serving and batch energy unchanged everywhere; '
        'guay-tiew and the spareribs partial → complete, nothing else', () {
      expect(_totals, hasLength(18));
      for (final (file, section, status, v72Status, perServing, energy)
          in _totals) {
        final n = db.nutritionFor(recipeIn(file, section).id)!;
        final reason = '$file|${section ?? ''}';
        expect(
          (
            n.status,
            n.caloriesPerServing?.toStringAsFixed(2) ?? '',
            (batchTotalsOf(n)['energy'] ?? 0).toStringAsFixed(2),
          ),
          (status, perServing, energy),
          reason: reason,
        );
        // RE-PIN (lane M, v147): the pork chops' status moved since (the
        // cornflakes counted).
        expect(
          status != v72Status,
          section == null &&
              {
                _guayTiew,
                _spareribs,
                '0198-crispy-pan-fried-pork-chops.yaml',
              }.contains(file),
          reason: reason,
        );
      }
    });

    test('the named rows: the three flavourings (0 g, no food, the rule '
        'row), one Dijon, one whole-grain and one porcini tuple, '
        'braised-turkey|11 (v85: strained out), the lumpia basis, the berries on '
        'raw raspberries at 0 g', () {
      for (final (file, position) in [
        (_guayTiew, 3),
        (_panang, 7),
        (_spareribs, 10),
      ]) {
        final row = rowIn(file, position);
        expect(
          (row.fdcId, row.description, row.grams, row.gramSource, row.status),
          (null, engineRuleNotes[5], 0.0, 'unmeasured', 'confirmed'),
          reason: '$file|$position',
        );
        expect(
          basisIn(file, position),
          'flavouring, no nutrients — counted as 0 g',
        );
      }
      expect(db.nutritionFor(recipes[_guayTiew]!.id)!.status, 'complete');
      expect(db.nutritionFor(recipes[_spareribs]!.id)!.status, 'complete');
      // Panang eats its sliced leaves (no FDC record — a stated gap); it
      // stays partial on its unmatched curry paste |2.
      expect(db.nutritionFor(recipes[_panang]!.id)!.status, 'partial');
      expect(
        basisIn('0038-foolproof-vinaigrette.yaml', 3),
        '1/2 teaspoon ≈ 2 mL · $_dijonFlag',
      );
      // R1: brussels|1 was M73's whole-grain negative; it joins the flag.
      expect(
        basisIn(
          '0050-brussels-sprout-salad-with-warm-mustard-vinaigrette.yaml',
          1,
        ),
        '1 tablespoon ≈ 15 mL · $_wholeGrainFlag',
      );
      expect(
        basisIn('0017-creamy-mushroom-soup.yaml', 7),
        'from 1/2 ounce · $_porciniFlag',
      );
      // RE-PIN (M83 batch, v85): was (168436, '14.17', 'weight') and 'from
      // 1/2 ounce · …' — B5: strained out by its own word "porcini".
      final turkey = rowIn('0172-braised-turkey.yaml', 11);
      expect(
        (turkey.fdcId, turkey.grams?.toStringAsFixed(2), turkey.gramSource),
        (168436, '0.00', 'discarded'),
      );
      expect(
        basisIn('0172-braised-turkey.yaml', 11),
        'discarded in cooking — counted as 0 g · approximate (strained out '
        'and discarded — what it gives the liquid is not counted) · '
        '$_porciniFlag',
      );
      expect(
        basisIn(_lumpia, 16),
        '18–20 · USDA per-item weight · $_lumpiaFlag',
      );
      expect(rowIn(_lumpia, 16).grams, 608.0);
      final berries = rowIn(_pannaCotta, 7);
      expect(
        (berries.fdcId, berries.description, berries.grams, berries.gramSource),
        (2709281, 'Raspberries, raw', 0.0, 'unmeasured'),
      );
      expect(db.nutritionFor(recipes[_pannaCotta]!.id)!.status, 'complete');
    });

    test('the negatives: shu-mai|15 and the gyoza row, the shiitake row, '
        "a Dijon dip's flag after its dip basis", () {
      expect(
        basisIn('0508-shu-mai-steamed-chinese-dumplings.yaml', 15),
        'from 1 pound',
      );
      expect(
        basisIn('0506-pork-and-cabbage-dumplingswor-tip.yaml', 16),
        "24 round × 8.0 g each · approximate (FDC's 3½-inch square wonton "
        "wrapper, ATK's substitute)",
      );
      expect(
        basisIn('0521-fried-rice-with-shrimp-pork-and-shiitakes.yaml', 0),
        'from 1/2 ounce',
      );
      expect(
        basisIn('0198-crispy-pan-fried-pork-chops.yaml', 2),
        startsWith(
          'discarded in cooking — only the dip on the food counted · '
          '$_dijonFlag · approximation (dip:',
        ),
      );
    });

    test('the replay lists are the real corpus lines, and the census: '
        'exactly three lines carry the new flavourings and one the berries '
        'rank-as key, and every flavouring negative is a real corpus item '
        '(sections included)', () {
      for (final (file, section, position, raw) in [
        ..._dijon,
        ..._wholeGrain,
        ..._otherMustard,
        ..._porcini,
        ..._shiitake,
        ..._wrappers,
      ]) {
        final r = loadCorpusRecipe(file);
        final rec = section == null
            ? r
            : sectionRecipeOf(
                r,
                r.subsections.singleWhere((s) => s.title == section),
              );
        expect(
          nutritionLines(rec)[position].raw,
          raw,
          reason: '$file|$position',
        );
      }
      final files =
          Directory(corpusRecipesDir)
              .listSync()
              .map((f) => f.uri.pathSegments.last)
              .where((f) => f.endsWith('.yaml'))
              .toList()
            ..sort();
      final flavourings = <String>[];
      final berries = <String>[];
      final negatives = <String>{};
      for (final file in files) {
        final r = loadCorpusRecipe(file);
        for (final (label, rec) in [
          (file, r),
          for (final sub in r.subsections.where((s) => s.title != null))
            ('$file|${sub.title}', sectionRecipeOf(r, sub)),
        ]) {
          for (final (position, line) in nutritionLines(rec).indexed) {
            final item = normalizeItem(lineItemOf(weighedLine(rec, line)));
            if (const {
              'makrut lime leaves',
              'ground lapsang souchong tea leaves',
            }.contains(item)) {
              flavourings.add('$label|$position');
            }
            if (item == 'raspberries and or blackberries') {
              berries.add('$label|$position');
            }
            if (_leafAndTeaNegatives.contains(item)) negatives.add(item);
          }
        }
      }
      expect(flavourings, ['$_guayTiew|3', '$_panang|7', '$_spareribs|10']);
      expect(berries, ['$_pannaCotta|7']);
      expect(negatives, _leafAndTeaNegatives.toSet());
    });

    test('the matches GET shows each reach basis', () async {
      for (final (file, section, position, _, _, _, _, _, _, _, _, basis)
          in _reach) {
        final items =
            (await matchesBody(
                  db,
                  provider,
                  recipeIn(file, section),
                ))['items']!
                as List<Map<String, Object?>>;
        final match = items[position]['match'] as Map<String, Object?>?;
        expect(match?['gram_basis'], basis, reason: '$file|$position');
      }
    });

    test('a recompute writes nothing — rows and totals (each recipe and its '
        'sections)', () {
      for (final file in _files) {
        final recipe = recipes[file]!;
        for (final id in [
          recipe.id,
          ...sectionChildKeysOf(db, recipe, ResolverMemo(db)),
        ]) {
          final stored = nutritionRecipeOf(db, id)!.recipe;
          List<(int, double?, String?, String?)> rows() => [
            for (final r in db.ingredientMatchesFor(id))
              (r.position, r.grams, r.hold, r.updatedAt),
          ];
          expect(recomputeTotals(db, stored), isTrue, reason: id);
          final before = rows();
          final totals = batchTotalsOf(db.nutritionFor(id)!);
          expect(recomputeTotals(db, stored), isTrue, reason: id);
          expect(rows(), before, reason: id);
          expect(batchTotalsOf(db.nutritionFor(id)!), totals, reason: id);
        }
      }
    });
  });
}
