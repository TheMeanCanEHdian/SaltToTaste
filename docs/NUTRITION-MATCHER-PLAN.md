# Nutrition matcher: the plan

Draft of 2026-12-17, for the owner to edit.

## Goal

Give any recipe, from any source, the best nutrition label we can from USDA data. Say plainly what we are not sure of, and make the rest quick for a person to fix.

It does not have to be perfect on one library. Until now the matcher has been built and checked only on the America's Test Kitchen (ATK) book, and the recent work has become too specific to it.

## What it does

1. **Finds the food.** Each ingredient line is matched to a USDA FoodData Central record.
2. **Finds the weight.** USDA data is per gram, so "2 cups" or "3 cloves" has to become grams. A weight printed on the line always wins.
3. **Reads how the food is used.** Only a short list of common effects:
   - brines, marinades and soaking liquids that are thrown away
   - fat that is poured off
   - solids that are strained out
   - frying oil, counted only as far as it is absorbed
   - ingredients that are only partly used
4. **Adds it up.** Servings, and recipes used inside other recipes.
5. **Says what it does not know.** A line is counted, counted as approximate, or left out with the label marked incomplete. Each line shows where its number came from.
6. **Lets a person fix it.** Pick another food, type a weight, type in nutrition from a package, choose a recipe, or skip the line. A fix can be applied to that ingredient in every recipe, and it survives recalculation.
7. **Flags what deserves a look**, in order of its effect on the label.

Parts 1 to 5 exist. In part 6, typing in nutrition does not exist yet. Part 7 exists but is weak: of the 131 foods corrected in v146 to v151, 13 had been flagged as poor matches.

## The bar for a new rule

A rule goes in only if it passes all three:

- **It is general.** It describes a kind of food, a USDA record or a common cooking step. It is not one recipe's wording or one line's entry.
- **It shows up more than once.** It helps recipes from at least two sources, or it is a plain fact about a food, such as the weight of a cup of flour.
- **It matters.** It moves a label by an amount a person would notice.

Anything else is flagged, and a person fixes it in the app. If the matcher is unsure, it flags instead of guessing.

## The test

For the baseline the matcher was frozen at v151, the live version. Nothing was fixed while that test ran.

| Source | Recipes | Why |
|---|---|---|
| ATK book | 12 | The control. The matcher was built on these, so this is its best case. |
| ChefSteps | 18 | Never tried. Mostly weights in grams, modern techniques. |
| *Dessert Person* (Saffitz) | 10 | Never tried. Baking, both cups and grams printed. |
| *What's for Dessert* (Saffitz) | 10 | Same. |
| Brian Lagerstrom | 12 | Never tried. Everyday web recipes, recovered from an earlier session's records. |

Recipes are drawn at random with a fixed seed, spread over each source's chapters or courses. They stay on this Mac, outside the repository and the live library.

**How it is scored.** Readers first write down the right food, weight and use for every line, without seeing the matcher's answer. The two are then compared, and a separate reader settles each disagreement.

| Measure | Target |
|---|---|
| Label calories within 15 % of the readers' figure | 80 % of recipes |
| Lines with the right food, weighted by calories | 90 % |
| Lines with the right weight (within 15 %), weighted by calories | 90 % |
| Lines whose use in the steps is read correctly | 95 % |
| Wrong lines that were flagged | 50 % |

The targets were set before the first run. They are a proposal; change them if they are too loose or too strict.

**A second check needs no judgement.** The Saffitz books print both cups and grams on hundreds of lines. The grams are hidden, the matcher converts the cups, and its answer is compared with the printed grams.

## The baseline (2026-12-17, matcher v151)

62 recipes, 804 ingredient lines. Where the matcher and the blind readers disagreed on a line, a judge settled it.

| Measure | Target | ATK (12 recipes) | The four new sources (50) |
|---|---|---|---|
| Label calories within 15 % | 80 % | 92 % | **46 %** |
| Right food, weighted by calories | 90 % | 100 % | 87 % |
| Right weight, weighted by calories | 90 % | 96 % | 84 % |
| Use in the steps read correctly | 95 % | 92 % | 93 % |
| Wrong lines that were flagged | 50 % | 0 of 12 | 51 % (78 of 153) |

Also measured:

- **Servings.** 10 of the 50 new recipes were divided by the wrong number, all of them by 1 ("About 20 cookies", "6 rolls").
- **Cups to grams.** With the printed grams hidden in both Saffitz books, 1,138 of 1,172 lines got a weight, and 90 % of those were within 15 % of the printed figure.
- **Import.** 437 of 1,336 ChefSteps files are refused, 435 of them because a step has no text.
- Sodium was judged line by line but not scored as a label yet.

What goes wrong, by its effect on the labels of all five sources:

| Cause | Wrong lines | Example |
|---|---|---|
| A line that calls for another recipe is not counted | 12 | "Kouign-amann dough (this page)" |
| Extra words spoil the food match | 53 | "ripe peach chunks" became frozen pineapple. On 33 of the 53 the food was right but doubted, 16 of them "Diamond Crystal kosher salt". |
| A partly eaten food is counted whole or not at all | 27 | sugar in a poaching syrup |
| No weight for a piece or an odd unit | 11 | "1 each Pork spareribs, rack" |
| A food is wrongly read as thrown away, or kept | 5 | milk counted as 0 g because a vanilla pod is discarded |
| The right words find the wrong USDA record | 16 | "40% milk chocolate" became chocolate milk |
| Frying oil absorbed is not counted | 4 | doughnuts |

If the first two were fixed, 36 of the 50 new recipes would be within 15 % (72 %, from 23). Fixing the third and fourth as well gives 42 (84 %). These are estimates: each wrong line is replaced by the judge's figure.

These 50 recipes have now been studied, so they can no longer prove anything. The next score comes from recipes nobody has looked at.

## Order of work

1. **Baseline.** Done, see above.
2. **Fix what recurs**, under the bar above: food names with extra words, links to other recipes, servings, odd units, and partly used food.
3. **Test again** on recipes nobody has looked at, from the same sources. Then on a couple of new sources.
4. **Trim.** Switch existing rules off one at a time against the ATK library and the test recipes. Remove the ones that change nothing worth having.
5. **Better flags.** Add sanity checks: an implausible serving, one line that dominates the label, likely matches that disagree widely. Rank flags by effect on calories and sodium.
6. **Better fixing.** Typed-in nutrition first, then suggestions of similar foods that show how each would change the label. A suggestion is never applied by itself. Mockups come first.
7. **Owner's answers of 2026-12-17.** Build the ones that pass the bar: Confirm keeps the note, "A or B" lines, typed bacon weights, shortening and Nutella, pickle brine, oxtails.

Trimming moved behind the fixes: the baseline shows that missing general ability costs far more than leftover special rules.

## Progress

- **2026-12-17, step 2, first batch: Matcher v153 (built, not deployed).** The rules are in docs/API.md under "Matcher v153". It covers three of the causes above: extra words in a food's name, lines that call for another recipe, and frying oil with no amount. It also reads servings printed without "makes" ("About 20 cookies") and the amounts other sites print ("200g", "1 tbsp", "Flour - 200 g"). On the 50 studied recipes from the new sources, 34 labels are now within 15 % of the readers' calories (23 before) and 22 are complete (9 before). The 12 ATK recipes stay at 11. In the ATK library 54 labels move. These recipes were studied while the rules were written, so this is not the score. Step 3 is.
- Not done yet in step 2: food that is only partly eaten (the third cause), pieces with no weight ("1 each Pork spareribs, rack"), and the right words finding the wrong USDA record ("salted European-style butter" counted as peanut butter).
- **2026-12-18, step 3, first part: the exam.** 42 recipes that neither version had seen and that nobody had studied: 6 from the ATK book, 24 from ChefSteps and 6 from each Saffitz book. Blind readers wrote the answer key before either version ran. Judges then settled every disagreement without knowing which version was which. The live version (v151) and v153 were scored the same way.

  | Measure | v151 (live) | v153 |
  |---|---|---|
  | Label calories within 15 % | 22 of 42 | 24 of 42 |
  | The same, per serving | 21 | 23 |
  | Label complete | 10 | 17 |
  | Label sodium within 25 % | 18 of 41 | 25 of 41 |
  | Wrong lines (judged), of 419 | 84 | 73 |
  | Wrong lines (judged) that were not flagged | 35 | 36 |

  The audit of the 308 lines both builds agreed on found 8 more wrong lines in each build (7 not flagged in v151, 8 in v153).

  Calories within 15 %, by source: ATK 6 of 6 for both versions; ChefSteps 10 of 24 for both; *Dessert Person* 5, then 6 of 6; *What's for Dessert* 1, then 2 of 6.

  **Reading it.** The target is 80 % of recipes. v153 reaches 57 %, v151 52 %. The gain on the studied recipes (23 to 34 of 50) carried over only in small part on calories: one recipe (the palmiers, by its "(this page)" line). The floating islands crossed the line by 1.4 points by counting more of a poaching milk that is thrown away. It carried over on complete labels and on sodium: 12 "Diamond Crystal kosher salt" lines are counted instead of doubted (7 in the scored recipes, 5 in the recipes they call for), and one more "(this page)" line finds its recipe. That gives 6 of the 7 new complete labels and all 7 new sodium passes. The seventh complete label (the duck breast) comes from the wrong Maldon match below, and one of the 7 scored salt lines (floating islands) is counted wrongly. ChefSteps barely moved: one wrong line fewer (the porchetta's parsley), and one more complete label, but that one (the duck breast) is complete only because its wrong Maldon salt line is now counted.

  Two lines got worse, both now counted without a flag: "Salt, Maldon flake" (wheat-flake cereal, confidence 0.32 to 0.86) and the floating islands' Diamond Crystal salt, which is counted whole (581 mg) although most of it is thrown out with the poaching liquid (102 mg eaten). That label's sodium goes from 34 % under to 49 % over.

  What is still wrong in v153, largest effect on calories first:

  | Cause | Wrong lines | Not flagged | Example |
  |---|---|---|---|
  | The right words find the wrong USDA record | 18 | 12 | raw pork belly, halibut and chuck steak counted on records for cooked, salted food; canned coconut milk counted as the drink |
  | A line that calls for another recipe is not counted | 7 | 2 | "All-Purpose Shortcake Dough (this page)" counted as 0 g |
  | Extra words spoil the food match | 17 | 1 | "1 square-shaped loaf brioche bread" doubted (29 lines in v151) |
  | A partly eaten food is counted whole or not at all | 19 | 16 | a whole pineapple counted with its skin and core; the oil left in a sous-vide bag |
  | No weight, or a wrong one, for a piece or an odd unit | 4 | 3 | 12 fingerling potatoes at 213 g each; "0 as needed Kosher salt (1.6% of pork weight …)" counted as none |
  | USDA has no such food | 7 | 1 | mascarpone counted as heavy cream |
  | The amount was cut wrongly | 1 | 1 | "0.3 gram Pumpkin pie spice … per latte" not multiplied by the lattes |

  Both versions divide 5 ChefSteps recipes by 1. Three have their count in the yield field the import drops (on hold below), the stock among them; it also prints "2 liters (2 quarts)". Two print a servings text that is not read: "Party for 2", "(enough for 5 lattes)".

  These 42 recipes have now been read, so they are study material too. The next score needs recipes nobody has looked at.

## On hold

- The batch first scoped from the owner's answers of 2026-12-17 (it was called v153 then; the name went to the first batch of this plan).
- The fixes that serve one or two recipes: pistachio gelato, salt pork, corn fritters, and the buffalo wings' dressing.
- Counting only the part used for sauces, crepes and pastry trimmings, unless other sources need it too.
- Importer changes (owner, 2026-12-17: the matcher comes first). 437 ChefSteps files are refused, 435 for a step with no text. The import also drops ChefSteps' separate yield field.

v152 (hot sauce, jarred peppers and a few weights) was already being built. It ships inside Matcher v153.
