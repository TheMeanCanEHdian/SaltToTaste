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

For the baseline the matcher was frozen at v151, the live version then. Nothing was fixed while that test ran.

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
6. **Better fixing.** Typed-in nutrition first, then a way for a person to say how much of a line is eaten (the owner, 2026-12-22), then suggestions of similar foods that show how each would change the label. A suggestion is never applied by itself. Mockups come first.
7. **Owner's answers of 2026-12-17.** Build the ones that pass the bar: Confirm keeps the note, "A or B" lines, typed bacon weights, shortening and Nutella, pickle brine, oxtails.

Trimming moved behind the fixes: the baseline shows that missing general ability costs far more than leftover special rules.

## Progress

- **2026-12-17, step 2, first batch: Matcher v153 (built; live since 2026-12-22).** The rules are in docs/API.md under "Matcher v153". It covers three of the causes above: extra words in a food's name, lines that call for another recipe, and frying oil with no amount. It also reads servings printed without "makes" ("About 20 cookies") and the amounts other sites print ("200g", "1 tbsp", "Flour - 200 g"). On the 50 studied recipes from the new sources, 34 labels are now within 15 % of the readers' calories (23 before) and 22 are complete (9 before). The 12 ATK recipes stay at 11. In the ATK library 54 labels move. These recipes were studied while the rules were written, so this is not the score. Step 3 is.
- Not done yet in step 2: food that is only partly eaten (the third cause), pieces with no weight ("1 each Pork spareribs, rack"), and the right words finding the wrong USDA record (raw pork belly, halibut and chuck steak counted on records for cooked, salted food; "salted European-style butter" counted as peanut butter was settled by v154, below).
- **2026-12-18, step 3, first part: the exam.** 42 recipes that neither version had seen and that nobody had studied: 6 from the ATK book, 24 from ChefSteps and 6 from each Saffitz book. Blind readers wrote the answer key before either version ran. Judges then settled every disagreement without knowing which version was which. The live version (v151) and v153 were scored the same way.

  | Measure | v151 (live) | v153 |
  |---|---|---|
  | Label calories within 15 % | 22 of 42 | 24 of 42 |
  | The same, per serving | 21 | 23 |
  | Label complete | 10 | 17 |
  | Label sodium within 25 % | 18 of 41 | 25 of 41 |
  | Lines the label gets wrong (judged), of 419 | 80 | 70 |
  | of those: left out of the totals, and the label asks for a review | 49 | 38 |
  | left out, and printed as "Served with … — not counted" | 1 | 1 |
  | counted (2 of them as 0 g), with an approximation note | 8 | 5 |
  | counted (2 of them as 0 g), with no caution | 22 | 26 |

  The last five rows were counted again on 2026-12-18 by what the app shows a person; two readers did it independently and gave every line the same class but one. The first count (84 and 73 wrong, 35 and 36 "not flagged") read each line's own row. It called wrong three lines the label gets right in both versions: the label takes off the alcohol cooked away from a wine and a rum, and fills an egg white's sodium from a sibling record. In v151 it also called wrong a pan oil with no amount that counts as 0 g (one reader keeps that line as wrong: 81). And its "not flagged" included lines the label leaves out without a low confidence. The approximation note is on the label itself for 3 of v151's 8 lines and for none of v153's 5; for the others it is only in the review sheet, under the line ("amount: … approximation …"), in the group "Counted — looks good", which opens collapsed when another line needs attention.

  The audit of the 308 lines both versions agreed on adds 4 (v151) and 5 (v153) lines that are wrong on the label, all counted: 2 and 3 with a note inside the line, 2 and 2 with no caution.

  Calories within 15 %, by source: ATK 6 of 6 for both versions; ChefSteps 10 of 24 for both; *Dessert Person* 5, then 6 of 6; *What's for Dessert* 1, then 2 of 6.

  **Reading it.** The target is 80 % of recipes. v153 reaches 57 %, v151 52 %. The gain on the studied recipes (23 to 34 of 50) carried over only in small part on calories: one recipe (the palmiers, by its "(this page)" line). The floating islands crossed the line by 1.4 points by counting more of a poaching milk that is thrown away. It carried over on complete labels and on sodium: 12 "Diamond Crystal kosher salt" lines are counted instead of doubted (7 in the scored recipes, 5 in the recipes they call for), and one more "(this page)" line finds its recipe. That gives 6 of the 7 new complete labels and all 7 new sodium passes. The seventh complete label (the duck breast) comes from the wrong Maldon match below, and one of the 7 scored salt lines (floating islands) is counted wrongly. ChefSteps barely moved: one wrong line fewer (the porchetta's parsley), and one more complete label, but that one (the duck breast) is complete only because its wrong Maldon salt line is now counted.

  Two lines got worse, both now counted without a flag: "Salt, Maldon flake" (wheat-flake cereal, confidence 0.32 to 0.86) and the floating islands' Diamond Crystal salt, which is counted whole (581 mg) although most of it is thrown out with the poaching liquid (102 mg eaten). That label's sodium goes from 34 % under to 49 % over. Two more lines lost a caution while getting better: the doughs that the sour cherry pie and the tarte tropézienne call for (their salt is now counted; their calories moved by under 15 kcal). v151 printed "(approximation)" beside them because the dough's own label was partial; in v153 that label is complete, the line is counted plainly, and what is still wrong on it is the scraps trimmed off. That is the whole difference between 22 and 26.

  What is still wrong in v153, largest effect on calories first:

  | Cause | Wrong lines | Counted with no caution | Example |
  |---|---|---|---|
  | The right words find the wrong USDA record | 17 | 11 | raw pork belly, halibut and chuck steak counted on records for cooked, salted food; canned coconut milk counted as the drink |
  | A line that calls for another recipe is not counted | 7 | 0 | "All-Purpose Shortcake Dough (this page)" left out, and the label says so |
  | Extra words spoil the food match | 17 | 1 | "1 square-shaped loaf brioche bread" doubted (28 lines in v151, 29 by the second reader; 2 of them, the doughs, are still wrong in v153 as partly eaten) |
  | A partly eaten food is counted whole or not at all | 17 | 11 | a whole pineapple counted with its skin and core; the oil left in a sous-vide bag |
  | No weight, or a wrong one, for a piece or an odd unit | 4 | 2 | "0 as needed Kosher salt (1.6% of pork weight …)" counted as none; 12 fingerling potatoes at 213 g each, with a note inside the line |
  | USDA has no such food | 7 | 0 | mascarpone counted as heavy cream, with a note inside the line |
  | The amount was cut wrongly | 1 | 1 | "0.3 gram Pumpkin pie spice … per latte" not multiplied by the lattes |

  Both versions divide 5 ChefSteps recipes by 1. Three have their count in the yield field the import drops (on hold below), the stock among them; it also prints "2 liters (2 quarts)". Two print a servings text that is not read: "Party for 2", "(enough for 5 lattes)".

  **What it would take.** Worked out at label level, recipe by recipe, by one reader; a second classed the lines that decide a label again before seeing the first's classes and redid the ceiling, and a third redid the rest of the arithmetic. Of the 18 labels v153 has outside 15 %, 15 would pass with the lines of one cause right, and 3 need two causes. Seven recipes, all ChefSteps, stay outside 15 % because of a line that both readers say no rule can settle: a share printed nowhere (the oil left in a sous-vide bag, what a stock draws from its bones, the fat a pork belly renders), a food USDA does not have (tonic syrup in two recipes, a "pork middle"), or a recipe the library does not hold (a bread the import refused). So rules alone could bring at most 35 of the 42 within 15 %, and 31 without the rules that wait on the owner; the target of 80 % is 34. By the first reader's classes it is 33, and by the second's, once it took out three lines the scouts turned down, 32 (30 and 28 without the rules that wait on the owner). They differ on five lines that decide a label: the second reader counts glucose syrup as USDA's light corn syrup (which the owner ruled out on 2026-12-18: glucose syrup stays flagged, below) and one fingerling at the 440 g for about 12 that another ChefSteps recipe prints, and, after reading the scouts, it takes out three lines whose rule the scouts turned down as seen in one recipe or one source only (a shortcake dough named by half its title, a loaf of brioche, a strained pumpkin juice). Rules alone reach the target barely if at all, and only if every rule that could exist were built and worked and the owner allowed the ones that wait on a ruling.

  Six scouts sized a general rule or a flag for each cause. The ones they recommend, applied together, bring 25 of the 42 within 15 % (three gained, the macaroon bars, the corn muffins and the sundaes; two lost, the floating islands and the almond butter banana bread), and 27 if the owner lets two of the flags be rules (yams as sweet potatoes, a ChefSteps line naming a library title read as a link). The sundaes' pass rests on a judge's 50 % edible share of the pineapple, not a USDA figure: without it, 24 and 26. Several cure a line and worsen its label, because today's errors cancel: the floating islands pass today only so. Of the 21 they recommend, 15 move no label of the library. The edible shares of pared produce would touch up to 37 labels (an upper bound; the shares are not read yet). Counting only the printed used part (the owner's ruling 5) moves the recipes it was ruled for, by amounts not measured yet. Flagging the sous-vide bag oil takes one library label down 19 % and makes it partial. The Survey-record flag takes one line out of one label, and the poaching and mapped-core rules move three labels by under 1 kcal a serving. In today's app the only mark that asks a person to review a line, a doubt under the 0.5 gate or a hold, also takes the line out of the totals. A counted line can carry only an approximation note, which asks for no review.

  These 42 recipes have now been read, so they are study material too. The next score needs recipes nobody has looked at.
- **2026-12-18, step 2, second batch: Matcher v154 (built; live since 2026-12-22).** The rules are in docs/API.md under "Matcher v154". It takes the causes from the table above that a general rule can settle without new wording on screen. The right words finding the wrong record: canned coconut milk is no longer counted as the drink, unsweetened dried coconut and coconut flakes no longer as coconut water or left in doubt, "European-style" butter no longer as peanut butter, plain "yogurt" no longer as tofu yogurt. Also: rhubarb stalks get calories (USDA's record for the stalk lists none), and "Salt, Maldon flake" is flagged again instead of counted as cereal. Servings: "Party for 2" and "(enough for 5 lattes)" are read. Pieces: a sweet potato weighs 130 g, and a fingerling potato no longer takes a full-size potato's 213 g (it has no weight, and the label says so). In the ATK library no label moves. On the studied recipes 36 of 50 labels are within 15 % of the readers' calories (34 in v153), and on the 42 recipes of the exam above 26 (24 in v153): the macaroon bars and the corn muffins came in, and none went out (on the studied recipes, the lime coconut custards and the sweet potatoes came in, and none went out). Both sets were studied while the rules were written, so neither is the score.
- Tried in this batch and left out, because the measurements went against them: moving raw meat and fish off the USDA records for cooked, salted food (2 of its 4 moves picked a wrong record), not counting a liquid that food is poached in (it reached one library recipe, and 7 of the 18 test cases a checker made by editing real recipes came out worse, such as a poaching liquid later boiled down into a sauce), and three spellings of chile flakes (under 2 kcal a serving). Percent-of-weight salt ("1.6% of pork weight") was left for the owner, who chose on 2026-12-18 to show such a line as matched with no amount found, the label incomplete, in words the app already has; that was built in the next batch, v155, and is not shipped (the owner's answer of 2026-12-22, below).
- **The owner's answers of 2026-12-18** (each is quoted in docs/IMPLEMENTATION.md, "Matcher v154"). Yams stay on USDA's yam, glucose syrup stays flagged for a person to pick, and oil sealed in a sous-vide bag keeps counting whole; each is left as a known limit. To build next: a salt amount printed as a percent of another food's weight shows as matched with no amount found; frying oil the matcher cannot size still counts as 0 g but is marked approximate, and the label stays complete; a line made from the recipe's own ingredient group says so in the review sheet. Mockups for typed-in nutrition and for a mark on lines that are counted but deserve a look are drawn alongside the next rules. One deploy carries v153 and v154, after the second exam; the owner gives the go then, once that score is reported. Not built, by the orchestrator's call under the bar above: a ChefSteps line that names a library title with no marker read as a link (one source prints it, and the import drops the source's own link). (On 2026-12-22 the owner dropped the salt line and the own-group sentence. See below.)
- **2026-12-18, step 3, second part: the second exam.** 42 more recipes that nobody had studied: 6 from the ATK book, 24 from ChefSteps and 6 from each Saffitz book. They were drawn at random with a fixed seed, and blind readers wrote the answer key before v154 was built. v151 and v153 were run on them that night, but no version's answers were compared with the key until v154 had been committed. While checking that night's run the orchestrator saw seven of the ChefSteps recipes' names with their label status and calories a serving, and no ingredient line or key figure; none of it went into a brief. Each version was run on a fresh import of the recipes, and judges settled every disagreement without knowing which version was which.

  | Measure | v151 (live) | v153 | v154 |
  |---|---|---|---|
  | Label calories within 15 % | 22 of 42 | 23 of 42 | 23 of 42 |
  | The same, per serving | 20 | 22 | 22 |
  | Label complete | 11 | 22 | 22 |
  | Label sodium within 25 % | 19 of 41 | 27 of 41 | 27 of 41 |
  | Lines the label gets wrong (judged), of 442 | 118 | 104 | 104 |
  | of those: left out of the totals, and the label asks for a review | 57 | 42 | 42 |
  | counted, with an approximation note | 5 | 5 | 5 |
  | counted (4 of them as 0 g), with no caution | 56 | 57 | 57 |

  No line here is left out with a "Served with … — not counted" note, so the first exam's row for that is not shown.

  **v154 changed nothing here.** Its answers are the same as v153's on every line and every label of these recipes (the two runs' outputs are equal byte for byte). The wordings its rules were written for (coconut, "European-style" butter, the word "yogurt" alone, rhubarb, Maldon salt, fingerlings, "Party for 2") are not in these recipes' ingredient lines or servings texts. Some that are (unsalted and unsweetened foods, full-fat cream cheese, a sweet potato given by weight, foods printed name first such as "Butter, cubed and chilled", and "for" in a servings text such as "for two 10-inch crusts") get the same answer as in v153. Its gains above, 34 to 36 of the 50 studied recipes and 24 to 26 of the first exam's 42, were on recipes that had been studied while its rules were written. On recipes nobody had studied it gained none.

  v153's gain is the one the first exam showed. Complete labels double and sodium passes go from 19 to 27. Most of that is one rule: "Diamond Crystal kosher salt" lines (13 of them) are now counted instead of doubted. Every one of the 8 new sodium passes has such a line, and 9 of the 11 new complete labels come from one alone. Calories gain one recipe, the pull-apart rolls, whose flour is now weighed from its "(1 lb 8.4 oz / 693g)". No label is lost on any measure. Two things got worse without crossing a line. The peach melba tart went from 20 % under and marked partial to 51 % over and marked complete. Its pastry is now linked and its peaches are no longer doubted. With them counted, what every version counts whole shows: the sugar and wine of a poaching syrup of which a quarter cup is used, and the whole pastry cream where 1½ to 2 cups are spread. The pastry's trimmings and the peaches' pits and skins add most of the rest. And because 11 more labels are complete, fewer labels ask for a review: of the wrong lines counted with no caution, 30 now sit on a label that asks for none, where v151 had 12 (one reader's count).

  The table's sodium row and its last four rows are after the checks. A refuting read of the judges changed one thing: the baked egg patties' eaten share, which the key put at 80 % and the recipe's printed pan and patty sizes put at 60 to 79 %. That takes one sodium pass from every version (20 and 28 as first judged). The lines were counted again by what the app shows a person, by two readers working apart. They agree on v153's 104 and on 57 and 42 left out; one counts v151's wrong lines as 119. They split the counted lines differently: one takes out of the last row the four lines counted as 0 g, which the review sheet shows as "counts as zero", and two salt lines whose entry in the review sheet says part of the salt is not counted (51 with no caution in v153, 50 in v151). The audit of the 314 lines every version agreed on adds 6 lines that are wrong on the label in each version, all counted: 5 with no caution, 1 with a note inside the line.

  Calories within 15 %, by source: ATK 5 of 6 for every version; ChefSteps 8 of 24 for every version; *Dessert Person* 4, then 5 of 6; *What's for Dessert* 5 of 6 for every version.

  What is wrong in v153 and v154, by the judges' cause:

  | Cause | Wrong lines | Counted with no caution |
  |---|---|---|
  | A partly eaten food is counted whole or not at all | 48 | 40 |
  | A food that is thrown away is counted | 11 | 8 |
  | Extra words spoil the food match | 10 | 2 |
  | USDA has no such food | 10 | 1 |
  | The right words find the wrong USDA record | 8 | 2 |
  | A line that calls for another recipe is not counted | 8 | 0 |
  | No weight, or a wrong one, for a piece or an odd unit | 7 | 2 |
  | A brine or cure the food only partly takes up | 2 | 2 |

  **Reading it.** The target is 80 % of recipes within 15 % on calories. v153 and v154 reach 55 %, v151 52 %. The two Saffitz books and the ATK book together are at 15 of 18; ChefSteps is at 8 of 24, and 16 of the 19 labels outside 15 % are ChefSteps. What is wrong has changed since the first exam. There the cause with the largest effect on calories was the right words finding the wrong record, and partly eaten food was 17 of the 70 wrong lines. Here 61 of the 104 wrong lines, and 50 of the 57 counted with no caution, are about what the steps do with a food: only part of a sauce, syrup or batter is served, a part is trimmed off, strained out, poured off or rinsed off, a coating only partly sticks, or some is brushed on and the rest left. 51 of these lines are counted whole, 2 salt lines that are rinsed or drained are counted with too much of the salt taken off, and 8 are left out. Lines with the wrong food are mostly caught: of the 36 lines wrong by their name, their record, a missing USDA food or a missing link, 5 are counted with no caution. Of the 60 lines that decide a label's calories, 36 are counted with no caution, and on 9 of the 19 labels outside 15 % no deciding line is marked for review.

  **What the planned steps reach on these 42 recipes.** Counted from the lines by one reader and again by a second, as arithmetic on the stored labels (no rule was run), on the table as first judged:

  | Step | Lines | Labels | Labels it would bring within 15 % (calories) or 25 % (sodium), or make complete |
  |---|---|---|---|
  | Edible shares of pared and trimmed food (USDA's handbook figures) | 4 | 4 | calories 2; one of them, the quince tart, by 0.03 point and on the readers' share, not a USDA figure |
  | Counting only the part the recipe says is used (the owner's ruling 5 of 2026-12-17) | 32 | 6 | calories 1 and sodium 1 where the recipe prints the share (one recipe); 3 and 3 if a person enters the shares the other recipes do not print |
  | A salt amount printed as a percent of a weight | 0 | 0 | none: no such line |
  | Typed-in nutrition for a food USDA lacks | 12 | 8 | calories 1, sodium 1, complete 3 |
  | The "please check" mark as first drawn (a substitute food worth 10 % or more of the label's calories) | 2 | 2 | no figure; the one wrong line it marks, the broth's sage, already has an approximation note, and it marks none of the wrong lines counted with no caution |

  All of them together would bring calories from 23 to 29 of 42, sodium from 28 to 32 of 41 and complete labels from 22 to 25, if a person enters the shares the zucchini and peach melba recipes do not print; on printed shares alone, calories reach 27 and sodium 30. No one can type in what a stock draws from its bones, so that line is left as it is. These start from the table as first judged; after the correction to the egg patties, sodium goes from 27 to 31, or to 29 on printed shares alone. Of the 19 labels outside 15 % on calories, 13 would pass with one cause's lines right by one reader's causes (one of the 13 by a food the owner has ruled stays flagged, glucose syrup), 5 need two causes and 1 needs three. Setting right only the partly eaten lines would bring in 8 and lose 1: the brown chicken stock passes today only because two errors cancel. Of the 42 partly eaten lines that decide a label, 17 print how much is used, but only one recipe's 4 lines print enough to work out the share. Most of the other 25 (trimmings, scraps, coatings, fat poured off) print no share at all, so no rule can read one; a person can estimate it.

  These 42 recipes have now been read, so they are study material too. Both exams together are 84 recipes with a settled answer for every line.
- **What the second exam changes (the orchestrator's reading, put to the owner).** v154's rules, written from the misses of studied recipes, brought 2 more of those recipes within 15 % in each studied set and none of these; v153's salt rule carried over because the same wording recurs. The orchestrator proposes, for the owner to decide: count a rule's reach on the 84 exam recipes before building it, hold it to the bar above on that count, and score each batch on freshly drawn recipes. Since most of the wrong lines counted with no caution are about how much of a food is eaten, and most print no share, it also proposes that a mark on counted lines whose use the steps put in doubt, and a way for a person to say how much is eaten, come ahead of more rules for names and records. (The owner adopted this on 2026-12-22, without the mark, which the next bullet takes out. See below.)
- **2026-12-18: the mark proposed above was measured, and it does not hold.** Before the owner decides on the mark proposed above, three ways of finding such lines were tried. Each was written by someone who saw one exam only and scored by someone else on the other exam: the words of the steps (strain, trim, discard), the make-up of the recipe (a brine, a cure, a poaching liquid, an egg wash, "for brushing"), and a wider form of the cues the matcher already reads when it leaves out part of a food (herbs strained out of a sauce). Nothing was changed in the app or the matcher. The first exam was taken as v153 reads it; the second reads the same under v153 and v154.

  **What it found.** The two exams hold 61 lines that are wrong because of what the steps do with a food and are counted with no caution: 11 in the first exam and 50 in the second (the 50 of the 57 above; the second exam's "61 of the 104" above is a different count, which also takes in lines left out of the label). On the exam each was not written from, the three together marked 4 of them, which carry about 2½ % of the calories those 61 lines are off by. Their other marks fell on 3 lines that are right, on 2 lines the matcher already leaves out of the label, and on 1 line nobody judged. Every other way of finding more marked lines in one source's recipes only on the exam it was written from (a poaching liquid, a brine, a cure, a sous-vide bag, a printed served amount, the vegetables and spices strained out of a stock, trimmed dough), or marked at least as many right lines as wrong ones ("strain" and "brush" in the ATK library, "remaining" on its writer's own exam). Its writer dropped each of them, except the brine, cure and poaching liquid: the make-up writer kept those, though by its own note each rests on one recipe of the exam it saw. One cue is general and mostly right, an egg beaten only for brushing (21 library labels). But the whole egg line is 18 to 131 calories a batch, a few calories a serving, of which only the part left in the bowl is wrong. It catches none of the 61 lines on the exam it was not written from, and the refuting read judged it not worth a mark of its own.

  **The test was weaker than planned.** Each exam's 6 ATK recipes are also in the library, and its 12 Saffitz recipes in a copy of the two Saffitz books, both of which the writers were allowed to read, so only the 24 ChefSteps recipes of each exam were unseen. Without the cues one source alone supports, the only line still caught is a zucchini, and for the wrong reason: it is marked for its trimmed stem ends, while what makes it wrong is that only part of its sauce is served.

  **What the three left unmarked.** Of the 61 lines, 47 are marked by none of the three as their writers left them (some were reached by a dropped cue, on the exam it was written from): pastry, dough or a baked custard cut to shape (14 lines in 7 recipes of three sources), a sauce or batter of which a printed amount is served (12, in two ChefSteps recipes), fat left in a bag or pan or poured off (6, in 5 recipes of two sources), what is strained out of a stock (6, in two ChefSteps recipes) and 9 others. The first two kinds hold about three quarters of the calories these 47 lines are off by. Two writers each tried a cue for trimmed dough and dropped it, because on the exam they saw it marked lines in one source's recipes only. One of them also read its marks in the ATK library: 10 pies, of which, by that writer's reading, about nine tenths is eaten.

  **What follows.** The orchestrator takes the mark out of its proposal above: no general mark for use is proposed. The rest of that proposal is unchanged. Two narrower things remain, neither proposed here: a mark for dough and pastry cut to shape, and, for the sauces and batters whose served amount is printed, the step the owner has already ruled for (ruling 5 of 2026-12-17: count only the part the recipe says is used), which on these lines would read an amount printed in grams. Under the proposal above, which the owner adopted on 2026-12-22, each is counted on the 84 exam recipes before it is built and scored on recipes nobody has read.

  The "please check" mark as first drawn marks only a counted substitute food that already carries an approximation note, so it cannot reach any of the 83 wrong lines the two exams count with no caution (26 in the first, 57 in the second; the 61 above are among them). In the two exams as v153 reads them it marks 4 lines, 3 of them wrong; as v154 reads them, 3 lines, 2 of them wrong, because v154 no longer counts the fingerling potatoes it marked. It would not mark the oil in a sous-vide bag either, which the orchestrator had left to this mark and to the panel where a person picks another food or types the grams, when the owner answered about that oil on 2026-12-18. It was drawn to show a person the substitute foods behind much of a label's calories, and most of its marks in the exams fall on lines that are wrong; the recommendation rests on how few lines it marks (4 in the 84 recipes as v153 reads them, 3 as v154 does) and on its reaching none of the lines this bullet is about. The orchestrator recommends to the owner not to build it; the owner decides. Its mockup, which the owner asked for on 2026-12-18 and which "Next" listed then, goes to the owner with this recommendation. (The owner answered on 2026-12-22: not built. See below.)
- **2026-12-18: the small batch from the owner's answers (Matcher v155), counted before it was built.** Three of the owner's answers of 2026-12-18 each asked for a small change. This time each was counted first, on the ATK library, the two Saffitz books, the studied recipes and both exams as v154 computes them, by the one who built it and again by a second checker.

  | Change | Lines it reaches | Recipes | Sources | What happened |
  |---|---|---|---|---|
  | Frying oil the matcher cannot size is marked approximate | 4 | 4 | 4 (one line in the library) | built and committed |
  | A salt amount printed as a percent on its line shows "no amount found" | 1 | 1 | 1 (ChefSteps) | built, checked, held |
  | The same, with the percent printed only in the steps (also in the owner's answer) | 2 | 2 | 1 (ChefSteps); with the library's fresh bulk sausage, whose steps say "Multiply weight of pork by 0.015", 3 lines in 3 recipes of 2 sources | not built: it needs a new way of reading the steps |
  | A line that names a group of its own recipe's ingredients ("Italian dressing, recipe below") says those lines are counted | 1 | 1 | 1 (Lagerstrom) | built, checked, held |

  Each of the four frying-oil lines still counts 0 g and its label does not change; after "discarded in cooking — counted as 0 g" each now adds "approximate (frying oil: what the fried food absorbs is not counted — no USDA figure for it)". Nothing the app keeps changes, only the words shown, so no label has to be worked out again for it at the deploy. The one library line is a confit fat, which the matcher has long read as a frying oil; the new words fit it loosely, and that is written down as a known limit.

  The two held changes each reach one recipe of one source, which is under the bar above: a rule must help recipes from at least two sources, or be a plain fact about a food, and neither is. None of the three changes that were built passes the bar's third test either (it moves a label by an amount a person would notice): the frying-oil words move no number; they went in because they reach four sources. The salt line is the porchetta's, whose label is already incomplete for another line. The other held change's sentence, "Made from this recipe's own lines — counted there", would sit just under a badge that says "not counted", on one line of Lagerstrom's pasta salad. The owner ruled for both before their reach was counted. The orchestrator recommends not shipping them; the owner decides. Both are ready if the owner wants them. (The owner answered on 2026-12-22: neither ships. See below.)
- **2026-12-22: the owner's answers.** Ten questions, asked one at a time; the ones about a rule or a mark said how many lines it reaches. The answers are quoted in docs/IMPLEMENTATION.md.

  **What is not shipped or built.** The two held changes above are not shipped. A salt amount printed as a percent of another food's weight stays a known limit, and reading it from the steps is not built. The line that names its recipe's own ingredient group keeps "not counted" with no extra sentence. Oil sealed in a sous-vide bag keeps counting whole; the library has such a recipe too, which makes 4 lines in 4 recipes of two sources, and a person can type the grams eaten. The "please check" mark is not built; its mockup stays in the repo as a record (docs/mockups/please-check.html).

  **Typed-in nutrition is approved** (docs/mockups/typed-nutrition.html, design A with one addition). A person types a food's figures from its package into a form inside the panel where a line is fixed. The addition: the panel's search also lists the foods typed before, above USDA's, so a line that spells the food differently can reuse one; the same ingredient in a later recipe takes it by itself. There is no new tab. A line the package does not print is left empty and counts as unknown, like a USDA food that lists no figure (the serving size and Calories must be filled); "not a significant source" is typed as 0. A label that includes a typed food says so: "Computed from USDA FoodData Central and figures typed from package labels". A serving the package prints by volume only is accepted, 1 mL read as 1 g, and said so: "mL read as grams" (the mockup draws the words in the form, under the serving size).

  **The way of working proposed above is adopted.** A rule's reach is counted on the 84 exam recipes before it is built and is held to the bar above, and every finished batch is scored on freshly drawn recipes. After typed-in nutrition, the next mockup is a way for a person to say how much of a line is eaten, ahead of more rules for names and records.
- **2026-12-22: v153, v154 and v155 are live.** One deploy on the owner's go, of the server and the app. Every label was recomputed: 1,198 recipes, none failed, two USDA requests. The live library equals what the batches computed: the food, the grams and the status of every ingredient row, and every label. v155's new words were read on their one row in the live app. Against v151, which it replaced, the stored figures of 54 of the 1,342 labels moved: calories a serving by 10 kcal or more on 4 (2 recipes, and 2 sauces or glazes counted as a whole batch), sodium by 100 mg or more on 9 (4 recipes, and 5 sauces, glazes or butters counted as a whole batch). No label moved between complete and incomplete; 113 are incomplete, as before. The record is in docs/IMPLEMENTATION.md.
- **2026-12-23: typed-in nutrition is built; it is not deployed.** A person can type a food's figures from its package in the panel where a line is fixed, and the foods typed before are offered in that panel's list and search, as approved on 2026-12-22. While the figures are typed the form says, on most lines, what the line will count. A line the package cannot weigh waits for an amount instead of counting a part; one that only follows its ingredient's decision keeps its USDA match, where it has one. With no typed food stored, no label of the library moves: the replay of the whole library equals the v155 set. The build was reviewed twice by two fleets and fixed after each; what was knowingly left is in docs/KNOWN-GAPS.md: section 5 (114 lines), 17 test gaps in section 3 and 7 layout lines in section 4. The record is in docs/IMPLEMENTATION.md.
- **2026-12-24: the form's two wordings are built; not deployed.** The owner answered the three small wordings on 2026-12-24: the Serving size box has a new grey hint, the form says when it can't read a serving size, and the words for a pinch stay as built. With them the form keeps its cursor where its columns change, and Tab goes from box to box in it, in the Recipe review queue too. docs/KNOWN-GAPS.md gains 14 lines for it: section 5 is 122 lines, and of the typed lines 18 are test gaps in section 3 and 12 layout lines in section 4. The record is in docs/IMPLEMENTATION.md.
- **2026-12-24: typed-in nutrition and its form's wordings are deployed.** The live build is 428d499, the server and the app, with the new table for typed foods (migration 025), still empty. No label was recomputed and none moved: every label equals the v155 reference. The first part of step 6 is done; nobody has typed a food on the live library yet. The record is in docs/IMPLEMENTATION.md.
- **2026-12-24: the keyboard batch is built; not deployed.** The owner asked for it after the deploy ("Build both"): in the Recipe review queue a line chosen with Enter, Space or a click has the cursor in its pane, one press of Tab from the pane's first stop (a clicked line that waits for its amount can have it in its amount box, as before), and the typed-food form's Name and Serving size ask a phone's keyboard for "Next". The app only; no word on screen changed; matcherVersion 131. What it costs and what is left is in docs/KNOWN-GAPS.md (9 new lines marked "keys (2026-12-24)", and 3 older ones reworded); the record is in docs/IMPLEMENTATION.md.
- **2026-12-24: the keyboard batch is deployed.** The live build is 36e0f96; only the app changed (the server was rebuilt from the same sources). No label was recomputed and none moved: every label equals the v155 reference. The record is in docs/IMPLEMENTATION.md.
- **2026-12-27: a way to say how much of a line is eaten is built (deployed the same day: the next bullet).** Under the amount box of the panel where a line is fixed, a person presses All, ⅞, ¾, ½, ¼ or ⅛, as approved on 2026-12-26 (docs/mockups/eaten-part.html, option A: one press, one line at a time, also on the 58 lines the app holds as poured away). The line then counts that part of its weight and says so: "about ½ eaten — only that part counted"; "All" takes the part off again (on a line held as poured away it counts the whole line). A part of a coated or fried food takes the same part of its coat, its dip and its frying oil. With no part stored, no label of the library moves: the replay of the whole library equals the v155 set. The build was reviewed three times by two fleets. After the third review only the fault in what "All" leaves was fixed; everything else it found is written down in docs/KNOWN-GAPS.md: section 6 (45 lines) and 4 test gaps in section 3. A deploy builds the server and the app and runs two migrations (026 and 027). The record is in docs/IMPLEMENTATION.md.
- **2026-12-27: the eaten part is deployed.** The live build is 605532a: the server and the app, and migrations 026 and 027 ran on the live library (`user_version` 27). No part is stored yet, and no label was recomputed or moved: every label equals the v155 set and none reads stale. The six choices were looked at once on the live server, on one line of one recipe; none was pressed. Pressing one on a real line is the owner's to do. The record is in docs/IMPLEMENTATION.md.
- **2026-12-27: the reach of the edible-shares rule was counted on the 84 exam recipes; the orchestrator recommends not building it.** The rule as counted: where a line names a food as bought and a part of it is cut away and not eaten (a peel, a core, a pit, a shell, a bone), count only the edible share, by a USDA figure (Agriculture Handbook 102, or the USDA record's own yield). Two counters went through the 84 scored recipes, blind to each other, one starting from the settled answers and one from the lines. A verifier then went back to the data for every line either of them had put among those the rule sets right, spoils or cannot mend without another share, and for every label either said would cross. No rule was run, and both exams had been read and judged before, so this is a count of reach, not a test. The baseline is each exam's stored v154 replay (matcherVersion 131); neither exam has been replayed with the engine after v155.

  | | First exam (42) | Second exam (42) | Both (84) |
  |---|---|---|---|
  | Lines a USDA figure sets right (the right food, and a weight within 15 % of the settled one; the sundaes' pineapple still counts 19 % too many calories) | 3 | 3 | 6, in 6 recipes of 4 sources |
  | Lines it moves nearer but leaves wrong | 1 | 0 | 1 (the yam puree's yams: the food itself is the wrong one) |
  | Lines it would spoil | 0 | 4 | 4, in 2 recipes of 1 source |
  | Lines it may spoil; this cannot be told without the rule's wording | 2 | 2 | 4, in 2 recipes of 1 source |
  | Lines that need a share only the recipe or a reader gives | 3 | 1 | 4, in 4 recipes of 3 sources |
  | Labels within 15 % on calories, today → with the rule | 26 → 28 | 23 → 25 | 49 → 53 |

  **Reading it.** Four labels come within 15 % and none is lost: the pineapple sundaes (+17.56 % → +2.74 %), the yam puree (+19.30 % → +8.53 %), the butterball chicken (+70.43 % → +6.54 %) and the quince tart (+18.04 % → +14.96 %). Two of the four are weak. The quince tart ends 0.04 point inside the line, on a handbook figure marked "limited data" (.61; at .62 the label stays outside). The yam puree comes in because the share offsets a wrong food: its yams stay 25 % over, and with the food set right and no share the label would stand at +4.7 %. Three of the six lines set right can be disputed: the shrimp are shell-on only by the judge's word, the clams count 0 kcal today, because the matcher has no shell share for their USDA record and holds the line back, so the share would also have to lift that hold, and the peaches are pared after they are poached. Without those three the count is 3 lines and the same four labels, the yam puree's among them, which comes in by the line that stays wrong.

  The four lines the rule would spoil carry weights from which the settled answers take nothing off for the cut. Three are one pot pie's: "150 gram Parsnips, peeled" is read as 150 g of peeled parsnip, and the recipe does not say which it means. The fourth is 920 g of zucchini: a step trims the stem ends, but the pieces it then uses add up to the whole 920 g. A rule that reads a cut word on the line or in the steps would take a share off a weight that is right today on 4 lines, and perhaps on 4 more. Of the 6 lines set right it would reach 4: the chicken and the clams are bought with their bones or shells, and the recipes do not say to cut those away (of the bones, the chicken's steps take out only the wishbone).

  **The recommendation, for the owner to overrule: do not build it.** On this count the rule passes the bar's three tests. What speaks against it is the sentence under the bar: if the matcher is unsure, it flags instead of guessing. Here it cannot tell a weight as bought from a pared one. A person can bring such a line nearer with one press ("How much of this line is eaten?", deployed the same day), or type its weight.

  **What is kept from the count.** The largest gain, the chicken's, needs no new rule. The engine already counts a whole chicken at its USDA record's yield, and a whole turkey at the handbook's. By the verifier's reading of the code it misses this line only because the name comes first ("Chicken, whole"), where the engine looks for "whole chicken"; this was not run. By a reading of the code, also not run, two places in the engine look for that word order. The one asked first would have to read the other order too; by itself it would already give this line the same share, named as chicken parts' and marked approximate. Counted by the orchestrator, and again by one reader of this bullet before the commit: 12 of the 899 ChefSteps recipe files on disk write a bird that way. 11 of them buy a whole bird (9 a chicken, 2 a turkey), and 1 says "Chicken, whole or pieces", which would have to stay as it is. No line of the library is written that way, and no recipe file on disk of the other sources (Lagerstrom and the two Saffitz books). It is one source's wording and would move no label of the library, so it is not built alone: it is noted for the next batch of rules.

  **The earlier row.** The row for the second exam in the table further up ("Edible shares of pared and trimmed food", 4 lines, 4 labels, calories 2) was a list of four lines. This count finds 3 lines there and the same two labels crossing. The short ribs drop out: their share was a reader's 10 %, and none of the handbook's rows for raw beef is for fat trimmed off a boneless cut. The quince share is a USDA figure after all (the handbook's item 2139), where the row says it is not. The row lists no line the rule would spoil; this count finds 4 in that exam.
- **2026-12-27: suggestions of similar foods were measured before a mockup was drawn; the mockup is put to the owner, and nothing is built.** The third part of step 6 is "suggestions of similar foods that show how each would change the label". What the app holds for it was mapped first. The panel where a person fixes a line already lists up to 8 USDA foods for the line, each with its name, its source and a name score, and no calories. The server holds calories per 100 g for practically every one of them without a new USDA request. Nothing says what a pick would do to the label before it is saved. Then it was counted, on the 84 exam recipes, what those lists could do: a probe listed, for each of the 861 scored lines, the foods the app would show (the verifier got the same lists from what the app itself would send, on all 861 lines); two counters went through them, blind to each other; a verifier decided each of the 98 lines in question (the 83 wrong on the food and the 15 for which none was found). No rule was run and no USDA request was made. Both exams had been read before, so this is a count, not a test. The baseline is each exam's stored v154 replay (matcherVersion 131).

  | | First exam | Second exam | Both |
  |---|---|---|---|
  | Lines wrong on the food: the judges' / more found in the audit of the agreeing lines | 38 / 9 | 29 / 7 | 67 / 16, together 83 |
  | A right food is among the 8 shown | 10 / 4 | 6 / 0 | 16 / 4, together 20 |
  | A right food is only further down the cached answer, which is not shown | 4 / 0 | 4 / 0 | 8 |
  | Nothing right in the line's own cached answer | 24 / 5 | 19 / 7 | 55 |
  | Lines for which the app found no food | 7 | 8 | 15 |
  | Labels within 15 % on calories, today → with every right shown food picked | 26 → 25 | 23 → 23 | 49 → 48 |

  **Reading it.** These 83 lines are not the 83 of the paragraph on the "please check" mark further up: those are counted with no caution and wrong in any way; of these, all wrong on the food, 57 count nothing today. "Right" is the verifier's decision: the settled answer's own USDA record (14 of the 20), or a food of the same kind within about 10 % of its calories (6). Picking every right food that is shown brings no label within 15 % and takes one outside: the burnt ends' pork belly, where today's wrong record lands near the truth by chance. That none comes inside depends on refusing look-alikes: the cane syrup in the list, taken for glucose syrup, would bring two labels inside. This assumes a person who knows which row is right; whether a person would was not measured. With the rest of the cached answer shown as well, at most 3 labels would come inside: two by one food (corn syrup for glucose syrup) and the yam puree, against the owner's answer of 2026-12-18 ("Keep USDA's yam"). Of the 70 lines with nothing right in the answer (the 55 and the 15), 32 need a food typed from a package or a known figure, 13 another recipe, 11 a search by hand, and 14 something else (8 of them nothing, because 0 is true).

  On the lines nobody called wrong, the label's move on every row (option C below) would be loud on about one in five: of 473 such lines that count and have another listed food with a figure, every other listed food would move the label by less than 2 % on 207, and at least one would move it by more than 15 % on 91. A cue that the three best-ranked foods differ by more than 25 % in calories marks 19 of the 23 wrong counted lines it can look at, and 199 of the 425 that nobody called wrong. It is not proposed as a flag.

  **What follows (the orchestrator's reading, put to the owner).** A list of similar foods made by the app from what it already holds cannot do much. What a person lacks is the figures to judge the foods already listed and the ones they search for by hand. The mockup docs/mockups/similar-foods.html draws three options on two real exam lines. A: each food row says its calories per 100 g (recommended; no new word on screen, no new USDA request, no matcher rule). B: A, and one sentence, after a pick and before Save, on what the line and the label would become. C: the label's move on every row, the plan's sentence taken literally (not recommended). It ends with two questions for the owner. Nothing is built before the owner answers. The owner answered the same day; what was built is the next bullet.
- **2026-12-27: each USDA food row of the fix panel says its calories per 100 g (built; deployed the same day: the next bullet).** The owner's two answers on the mockup docs/mockups/similar-foods.html, the same day: "A only (Recommended)" and "Calories only (Recommended)". In the panel where a person fixes a line's food, each USDA food, among the line's listed foods and among the results of a search by hand, now ends its small grey text with "N kcal per 100 g", in words the app already had; a food for which the app knows no figure has none on its row. Where the name and the grey text do not fit on one line, the grey text goes under the name. The figure is the one the totals would count for that food, by one rule for the row and for the line's own food. The app makes no list of similar foods, says nothing about the label after a pick (option B) and shows no label move per row (option C). No matcher rule, no migration, no new USDA request; matcherVersion 131, unchanged. The server and the app both change, so a deploy builds both; it needs the owner's go. What the build leaves is in docs/KNOWN-GAPS.md, the six lines tagged "kcal row". With it each of the three parts of step 6 has its build, the third as the owner chose it (option A), not as the step words it. Two faults of the matcher, older than this build, are not mended here (the first was already seen in the measurement before the mockup, the second was found by a check of this build): a food whose USDA record is incomplete is counted far too low when it is picked (shallots, green onion and leeks among 15 foods), and a food that an older stored answer lists without calories is counted as 0 when it is picked, with no new request to USDA. They are noted for the next batch of rules, whose reach is counted first.
- **2026-12-27: the food rows' calories are deployed.** The live build is aaecb54: the server and the app, with no migration (`user_version` stays 27). No label was recomputed or moved: every label equals the v155 set and none reads stale. The rows were looked at once on the live server, on one line of one recipe and in one search by hand, which the library's stored search answered; no food was picked. The record is in docs/IMPLEMENTATION.md.
- **Next.** The next batch of general rules, from what steps 2 and 7 still leave, without the edible-shares rule, which the orchestrator, after the count of 2026-12-27, recommends not building, for the owner to overrule. Before any further rule is built, its reach is counted on all 84 exam recipes, the lines it would spoil included.

## On hold

- The batch first scoped from the owner's answers of 2026-12-17 (it was called v153 then; the name went to the first batch of this plan).
- The fixes that serve one or two recipes: pistachio gelato, salt pork, corn fritters, and the buffalo wings' dressing.
- Counting only the part used for sauces, crepes and pastry trimmings, unless other sources need it too.
- Importer changes (owner, 2026-12-17: the matcher comes first). 437 ChefSteps files are refused, 435 for a step with no text. The import also drops ChefSteps' separate yield field.

v152 (hot sauce, jarred peppers and a few weights) was already being built. It ships inside Matcher v153.
