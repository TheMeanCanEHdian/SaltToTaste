/// The door of `RecipeYamlCodec.decode` for the extraction's final format: one
/// group per rule, each case a real recipe's document cut down to a few keys
/// (the file is named above it). The whole folders are read by
/// `final_format_test.dart`.
library;

import 'package:salt_shared/salt_shared.dart';
import 'package:test/test.dart';

Recipe _decode(String yaml) => RecipeYamlCodec.decode(yaml).recipe;

void main() {
  group('a guide', () {
    // dp/recipes/0022-how-to-form-a-log-of-cookie-dough.yaml
    test('is refused by a type of its own, a FormatException', () {
      const guide = '''
id: dessert-person-2020-0022-how-to-form-a-log-of-cookie-dough
kind: guide
title: HOW TO FORM A LOG OF COOKIE DOUGH
slug: how-to-form-a-log-of-cookie-dough
source: {name: Dessert Person, type: epub}
servings: null
ingredients: []
steps: []
''';
      expect(
        () => RecipeYamlCodec.decode(guide),
        throwsA(
          isA<GuideDocumentException>().having(
            (e) => e,
            'also a',
            isA<FormatException>(),
          ),
        ),
      );
    });
  });

  group('pictures', () {
    // atk/recipes/0096-best-chicken-stew.yaml
    const stew = '''
id: atk-tv-2023-0096-best-chicken-stew
kind: recipe
title: Best Chicken Stew
slug: best-chicken-stew
source: {name: The Complete America's Test Kitchen TV Show Cookbook 2001–2023, type: epub}
techniques:
- heading: BUILDING A RICH, FLAVORFUL GRAVY
  description: null
  steps:
  - number: 1
    image:
      path: images/5d8d31e2e7c44865.jpg
      sha256: 5d8d31e2e7c448650f0778fa4ccd35efaa85354fa88bef60d2048413fd08c025
    caption: Brown chopped bacon, then sear halved wings in rendered fat to develop meaty depth. Set bacon and wings aside.
images:
  hero:
    path: images/684826ab493fae6f.jpg
    sha256: 684826ab493fae6f06292bad5f726bd7e7282c35e9832e0d1c16dd3264a003c0
''';

    test('the main picture and a technique step\'s are their paths', () {
      final recipe = _decode(stew);
      expect(recipe.images.hero, 'images/684826ab493fae6f.jpg');
      expect(
        recipe.techniques.single.steps.single.image,
        'images/5d8d31e2e7c44865.jpg',
      );
    });

    test('a record without a path is no picture, not an error', () {
      // The same document with its two `path:` lines taken out: the format
      // allows such a record, no file has one.
      final recipe = _decode(
        stew.replaceAll(RegExp(r'^ +path: .*\n', multiLine: true), ''),
      );
      expect(recipe.images.hero, isNull);
      expect(recipe.techniques.single.steps.single.image, isNull);
    });
  });

  group('notes', () {
    // atk/recipes/0224-braised-brisket-with-pomegranate-cumin-and-cilantro.yaml
    const brisket = '''
id: atk-tv-2023-0224-braised-brisket-with-pomegranate-cumin-and-cilantro
kind: recipe
title: Braised Brisket with Pomegranate, Cumin, and Cilantro
slug: braised-brisket-with-pomegranate-cumin-and-cilantro
source: {name: The Complete America's Test Kitchen TV Show Cookbook 2001–2023, type: epub}
callouts:
- label: null
  role: prep_note
  text: This recipe requires salting the brisket for at least 16 hours; if you have time, you can salt it for up to 48 hours.
- label: TO MAKE AHEAD
  role: make_ahead
  text: Follow recipe through step 6 and let sauce and brisket cool completely.
''';
    const salting =
        'This recipe requires salting the brisket for at least 16 hours; if '
        'you have time, you can salt it for up to 48 hours.';

    test('every callout with a role, in print order, a blank line between; '
        'a colon after the heading', () {
      expect(
        _decode(brisket).prepNotes,
        '$salting\n\nTO MAKE AHEAD: Follow recipe through step 6 and let '
        'sauce and brisket cool completely.',
      );
    });

    test('a note the document has is kept', () {
      // No final-format file has both; the note is this recipe's own.
      expect(_decode('${brisket}prep_notes: $salting\n').prepNotes, salting);
    });

    // wfd/recipes/0039-roasted-red-plum-and-biscoff-icebox-cake.yaml
    test('label and lead head the text; no colon after a full stop', () {
      final recipe = _decode('''
id: whats-for-dessert-2022-0039-roasted-red-plum-and-biscoff-icebox-cake
title: Roasted Red Plum & Biscoff Icebox Cake
slug: roasted-red-plum-and-biscoff-icebox-cake
source: {name: What's for Dessert, type: epub}
callouts:
- label: Can I…
  role: make_ahead
  lead: Make it ahead? Yes.
  text: The icebox cake, covered and refrigerated, will keep for up to 3 days but is best served by the second day.
''');
      expect(
        recipe.prepNotes,
        'Can I… Make it ahead? Yes. The icebox cake, covered and '
        'refrigerated, will keep for up to 3 days but is best served by the '
        'second day.',
      );
    });

    // dp/recipes/0163-peanut-butter-and-concord-grape-sandwich-cookies.yaml
    test("a sub-section's callouts are its own note", () {
      final recipe = _decode('''
id: dessert-person-2020-0163-peanut-butter-and-concord-grape-sandwich-cookies
title: Peanut Butter and Concord Grape Sandwich Cookies
slug: peanut-butter-and-concord-grape-sandwich-cookies
source: {name: Dessert Person, type: epub}
subsections:
- title: Concord Grape Jam
  kind: component
  callouts:
  - label: Do Ahead
    role: make_ahead
    text: The jam, refrigerated, will keep up to 1 month.
''');
      expect(recipe.prepNotes, isNull);
      expect(
        recipe.subsections.single.prepNotes,
        'Do Ahead: The jam, refrigerated, will keep up to 1 month.',
      );
    });

    // nyt/recipes/1026566-fondant-potatoes.yaml
    test('a callout without a role is not a note', () {
      final recipe = _decode('''
id: nyt-cooking-1026566
title: Fondant Potatoes
slug: fondant-potatoes
source: {name: NYT Cooking, type: website}
callouts:
- label: Tip
  text: For maximum flavor, use a homemade or high-quality store bought broth for this recipe.
''');
      expect(recipe.prepNotes, isNull);
    });
  });

  group('marks', () {
    // nyt/recipes/761573017-toffee.yaml and
    // nyt/recipes/1027220-strawberry-cheesecake-ice-cream.yaml
    test('a space stays where a letter or an opening bracket follows', () {
      expect(
        _decode('''
id: nyt-cooking-761573017
title: Toffee
slug: toffee
source: {name: NYT Cooking, type: website}
background: You can also chop it finely and fold it into these butterscotch chocolate chip cookies [@1](or another favorite cookie or brownie dough) and it’ll be the star of the show.
''').background,
        'You can also chop it finely and fold it into these butterscotch '
        'chocolate chip cookies (or another favorite cookie or brownie '
        'dough) and it’ll be the star of the show.',
      );
      expect(
        _decode('''
id: nyt-cooking-1027220
title: Strawberry Cheesecake Ice Cream
slug: strawberry-cheesecake-ice-cream
source: {name: NYT Cooking, type: website}
background: This dessert starts with a vanilla ice cream base [@1]that gets its texture and stability from cream cheese.
''').background,
        'This dessert starts with a vanilla ice cream base that gets its '
        'texture and stability from cream cheese.',
      );
    });

    // dp/recipes/0163-peanut-butter-and-concord-grape-sandwich-cookies.yaml
    // and dp/recipes/0071-goat-cheese-cake-with-honey-and-figs.yaml
    test('cut with the space before it, at an end, a start and in a text', () {
      expect(
        _decode('''
id: dessert-person-2020-0163-peanut-butter-and-concord-grape-sandwich-cookies
title: Peanut Butter and Concord Grape Sandwich Cookies
slug: peanut-butter-and-concord-grape-sandwich-cookies
source: {name: Dessert Person, type: epub}
servings: Makes about 30 sandwich cookies [^2]
''').servings,
        'Makes about 30 sandwich cookies',
      );
      final steps = _decode('''
id: dessert-person-2020-0071-goat-cheese-cake-with-honey-and-figs
title: Goat Cheese Cake with Honey and Figs
slug: goat-cheese-cake-with-honey-and-figs
source: {name: Dessert Person, type: epub}
steps:
- number: 1
  label: Preheat the oven
  text: Tightly wrap the outside of the springform pan in a double layer of foil. [^2] Set the pan aside.
- number: 7
  label: Arrange the figs on top
  text: '[^4] Before serving, remove the cheesecake from the refrigerator.'
''').steps;
      expect(
        steps.first.text,
        'Tightly wrap the outside of the springform pan in a double layer of '
        'foil. Set the pan aside.',
      );
      expect(
        steps.last.text,
        'Before serving, remove the cheesecake from the refrigerator.',
      );
    });

    // atk/recipes/0859-marbled-blueberry-bundt-cake.yaml
    test("cut from a sub-section's note, which its callouts give", () {
      final recipe = _decode('''
id: atk-tv-2023-0859-marbled-blueberry-bundt-cake
title: Marbled Blueberry Bundt Cake
slug: marbled-blueberry-bundt-cake
source: {name: The Complete America's Test Kitchen TV Show Cookbook 2001–2023, type: epub}
subsections:
- title: Lemon Glaze
  kind: component
  callouts:
  - label: null
    role: prep_note
    text: This glaze can be used with Marbled Blueberry Bundt Cake[@1] or another Bundt cake.
''');
      expect(
        recipe.subsections.single.prepNotes,
        'This glaze can be used with Marbled Blueberry Bundt Cake or '
        'another Bundt cake.',
      );
    });
  });

  group('steps without a text', () {
    // chefsteps/recipes/french-country-bread-in-one-day.yaml, entries 3, 25,
    // 26, 37 and 39.
    const bread = '''
id: chefsteps-french-country-bread-in-one-day
kind: recipe
title: French Country Bread in One Day
slug: french-country-bread-in-one-day
source: {name: ChefSteps, type: website}
steps:
- {number: 3, kind: unnumbered, label: Step 3, text: ''}
- number: 25
  kind: step
  label: Time to transfer the dough!
  text: All this is much easier if you make a makeshift pizza peel.
- {number: 26, kind: unnumbered, label: Place the baking paper on the dough, text: ''}
- {number: 37, kind: unnumbered, label: Step 37, text: ''}
- number: 39
  kind: unnumbered
  label: Have extra time?
  text: For a more developed interior or crumb—as well as crust development—bake on the third day.
''';
    const kept = [
      RecipeStep(
        number: 1,
        label: 'Time to transfer the dough!',
        text: 'All this is much easier if you make a makeshift pizza peel.',
      ),
      RecipeStep(
        number: 2,
        label: 'Place the baking paper on the dough',
        text: '',
      ),
      RecipeStep(
        number: 3,
        label: 'Have extra time?',
        text:
            'For a more developed interior or crumb—as well as crust '
            'development—bake on the third day.',
      ),
    ];

    test('a heading stays, a counter is left out, the numbers count on', () {
      expect(_decode(bread).steps, kept);
    });

    test('a heading-only entry without the key `text` has an empty text', () {
      // The same document with its `text: ''` taken out: no file has that.
      expect(_decode(bread.replaceAll(", text: ''", '')).steps, kept);
    });

    test("a sub-section's steps too", () {
      // The same steps put into a sub-section: no file has such entries there.
      final steps = bread.substring(bread.indexOf('steps:'));
      final document = bread.replaceFirst(
        steps,
        'subsections:\n- title: Bread\n  kind: component\n'
        '  ${steps.trimRight().replaceAll('\n', '\n  ')}\n',
      );
      expect(_decode(document).subsections.single.steps, kept);
    });

    test('without the key `kind` an empty step is left as it is', () {
      final steps = _decode(
        bread.replaceAll(RegExp(' kind: (unnumbered|step)(,|(?=\n))'), ''),
      ).steps;
      expect([for (final s in steps) s.number], [3, 25, 26, 37, 39]);
      expect(steps.first.label, 'Step 3');
      expect(steps.first.text, isEmpty);
    });

    // chefsteps/recipes/lemon-beurre-blanc-sous-vide-sauce.yaml, entries 1
    // to 3.
    test('an entry with no heading is left out', () {
      final steps = _decode('''
id: chefsteps-lemon-beurre-blanc-sous-vide-sauce
title: Lemon Beurre Blanc Sous Vide Sauce
slug: lemon-beurre-blanc-sous-vide-sauce
source: {name: ChefSteps, type: website}
steps:
- {number: 1, kind: unnumbered, label: Make this meal with this sauce, text: ''}
- {number: 2, kind: unnumbered, label: null, text: ''}
- {number: 3, kind: step, label: Cook the vegetables, text: Set a small saucepan on medium-high heat.}
''').steps;
      expect(
        [for (final s in steps) (s.number, s.label)],
        [(1, 'Make this meal with this sauce'), (2, 'Cook the vegetables')],
      );
    });

    // chefsteps/recipes/the-ultimate-grilled-salmon.yaml, entry 13.
    test('a heading that begins with "Step" is no counter', () {
      final step = _decode('''
id: chefsteps-the-ultimate-grilled-salmon
title: The Ultimate Grilled Salmon Steak
slug: the-ultimate-grilled-salmon
source: {name: ChefSteps, type: website}
steps:
- {number: 13, kind: unnumbered, label: Step into our kitchen, text: ''}
''').steps.single;
      expect(step.label, 'Step into our kitchen');
      expect(step.number, 13, reason: 'nothing was left out');
    });

    // chefsteps/recipes/banana-bonbons.yaml, entry 1.
    test('the marks of a heading are cut', () {
      final step = _decode('''
id: chefsteps-banana-bonbons
title: Banana Bonbons
slug: banana-bonbons
source: {name: ChefSteps, type: website}
steps:
- {number: 1, kind: step, label: 'Prepare a batch of our Banana Juice[@1]', text: ''}
''').steps.single;
      expect(step.label, 'Prepare a batch of our Banana Juice');
    });
  });

  group('the heading over a run of steps', () {
    // nyt/recipes/796657047-danish-butter-cookies.yaml: every step, its text
    // cut to its first words.
    const cookies = '''
id: nyt-cooking-796657047
title: Danish Butter Cookies
slug: danish-butter-cookies
source: {name: NYT Cooking, type: website}
steps:
- {number: 1, kind: step, heading: MAKE THE DOUGH, label: null, text: In a stand mixer fitted with the paddle attachment}
- {number: 2, kind: step, heading: MAKE THE DOUGH, label: null, text: Beat in the egg}
- {number: 3, kind: step, heading: MAKE THE DOUGH, label: null, text: Decide which of the three cookie shapes you are going to make}
- {number: 4, kind: step, heading: TO SHAPE WREATHS, label: null, text: Heat the oven to 375 degrees}
- {number: 5, kind: step, heading: TO SHAPE WREATHS, label: null, text: Insert a ½-inch “open star” tip}
- {number: 6, kind: step, heading: TO SHAPE PRETZELS, label: null, text: Transfer the dough to an airtight container}
- {number: 7, kind: step, heading: TO SHAPE PRETZELS, label: null, text: Once the dough is chilled}
- {number: 8, kind: step, heading: TO SHAPE PRETZELS, label: null, text: On a very lightly floured surface}
- {number: 9, kind: step, heading: TO SHAPE SLICE-AND-BAKE DISCS, label: null, text: Transfer the dough to an airtight container}
- {number: 10, kind: step, heading: TO SHAPE SLICE-AND-BAKE DISCS, label: null, text: Once chilled}
- {number: 11, kind: step, heading: TO SHAPE SLICE-AND-BAKE DISCS, label: null, text: When you’re ready to bake the cookies}
- {number: 12, kind: step, heading: TO SHAPE SLICE-AND-BAKE DISCS, label: null, text: Use a sharp knife}
- {number: 13, kind: step, heading: BAKE THE COOKIES, label: null, text: Bake at 375 degrees}
''';
    Map<int, String?> labels(String yaml) => {
      for (final step in _decode(yaml).steps)
        if (step.label != null) step.number: step.label,
    };
    const five = {
      1: 'MAKE THE DOUGH',
      4: 'TO SHAPE WREATHS',
      6: 'TO SHAPE PRETZELS',
      9: 'TO SHAPE SLICE-AND-BAKE DISCS',
      13: 'BAKE THE COOKIES',
    };

    test('is the label of the first step of each run, of no other', () {
      expect(_decode(cookies).steps, hasLength(13));
      expect(labels(cookies), five);
    });

    test('the exported document holds the label and no `heading`, and decodes '
        'to the same recipe', () {
      final recipe = _decode(cookies);
      final exported = RecipeYamlCodec.encode(recipe);
      expect(exported, contains('label: TO SHAPE WREATHS'));
      expect(exported, isNot(contains('heading:')));
      expect(_decode(exported), recipe);
    });

    test('after a step without a heading the same heading stands again', () {
      // The same document with the heading of step 2 taken out: in every file
      // a run is whole.
      final cut = cookies.replaceFirst(
        '{number: 2, kind: step, heading: MAKE THE DOUGH,',
        '{number: 2, kind: step,',
      );
      expect(cut, isNot(cookies));
      expect(labels(cut), {...five, 3: 'MAKE THE DOUGH'});
    });

    test('a run is read over the entries that stay', () {
      // The same document with the text of step 4 taken out (no file has
      // such an entry in a run): without words it is left out, and the
      // heading stands over the step after it.
      final cut = cookies.replaceFirst('Heat the oven to 375 degrees', "''");
      expect(cut, isNot(cookies));
      expect(labels(cut), {
        1: 'MAKE THE DOUGH',
        4: 'TO SHAPE WREATHS',
        5: 'TO SHAPE PRETZELS',
        8: 'TO SHAPE SLICE-AND-BAKE DISCS',
        12: 'BAKE THE COOKIES',
      });
      expect(_decode(cut).steps[3].text, startsWith('Insert a ½-inch'));
    });

    test("a sub-section's steps too", () {
      // The same steps put into a sub-section: no file has a heading there.
      final steps = cookies.substring(cookies.indexOf('steps:'));
      final document = cookies.replaceFirst(
        steps,
        'subsections:\n- title: Danish Butter Cookies\n  kind: component\n'
        '  ${steps.trimRight().replaceAll('\n', '\n  ')}\n',
      );
      expect({
        for (final step in _decode(document).subsections.single.steps!)
          if (step.label != null) step.number: step.label,
      }, five);
    });

    // wfd/recipes/0331-all-purpose-flaky-pastry-dough.yaml, entries 7 to 10.
    test('a step with a label of its own keeps it: What’s for Dessert', () {
      expect(
        labels('''
id: whats-for-dessert-2022-0331-all-purpose-flaky-pastry-dough
title: All-Purpose Flaky Pastry Dough
slug: all-purpose-flaky-pastry-dough
source: {name: What's for Dessert, type: epub}
steps:
- {number: 7, label: WRAP AND CHILL, text: Wrap each piece in plastic or reusable food wrap}
- {number: 8, heading: ROLLING OUT CHILLED PASTRY DOUGH, label: SOFTEN THE DOUGH SLIGHTLY, text: Remove the cold pastry dough from the refrigerator}
- {number: 9, heading: ROLLING OUT CHILLED PASTRY DOUGH, label: BEAT THE DOUGH TO MAKE IT PLIABLE, text: Use a rolling pin to beat the dough evenly}
- {number: 10, heading: ROLLING OUT CHILLED PASTRY DOUGH, label: ROLL OUT THE DOUGH, text: Dust underneath and on top of the dough with more flour}
'''),
        {
          7: 'WRAP AND CHILL',
          8: 'SOFTEN THE DOUGH SLIGHTLY',
          9: 'BEAT THE DOUGH TO MAKE IT PLIABLE',
          10: 'ROLL OUT THE DOUGH',
        },
      );
    });

    // atk/recipes/1129-beef-wellington.yaml, entries 1 to 6, 15 and 16.
    test('a step with a label of its own keeps it, and the run’s next step '
        'does not get the heading: ATK', () {
      expect(
        labels('''
id: atk-tv-2023-1129-beef-wellington
title: Beef Wellington
slug: beef-wellington
source: {name: The Complete America's Test Kitchen TV Show Cookbook 2001–2023, type: epub}
steps:
- {number: 1, heading: 'DAY ONE: PREP COMPONENTS', label: FOR THE BEEF, text: Sprinkle all sides of beef evenly with salt.}
- {number: 2, heading: 'DAY ONE: PREP COMPONENTS', label: FOR THE PASTRY, text: Using stand mixer fitted with paddle}
- {number: 3, heading: 'DAY ONE: PREP COMPONENTS', label: FOR THE DUXELLES, text: Process shallots and garlic in food processor}
- {number: 4, heading: 'DAY ONE: PREP COMPONENTS', label: null, text: Melt butter in 12-inch nonstick skillet over medium-low heat.}
- {number: 5, heading: 'DAY TWO: ASSEMBLE', label: TO ASSEMBLE, text: Overlap 2 to 3 pieces of plastic on counter}
- {number: 6, heading: 'DAY TWO: ASSEMBLE', label: null, text: Unwrap beef and pat dry with paper towels.}
- {number: 15, heading: 'DAY THREE: BAKE AND SERVE', label: null, text: Adjust oven rack to lower-middle position}
- {number: 16, heading: 'DAY THREE: BAKE AND SERVE', label: TO SERVE, text: Slide large metal spatula under roast to loosen from sheet.}
'''),
        {
          1: 'FOR THE BEEF',
          2: 'FOR THE PASTRY',
          3: 'FOR THE DUXELLES',
          5: 'TO ASSEMBLE',
          15: 'DAY THREE: BAKE AND SERVE',
          16: 'TO SERVE',
        },
      );
    });

    // nyt/recipes/782497793-frozen-strawberry-fluff.yaml, entries 2 to 4.
    test('an empty heading is nothing', () {
      final steps = _decode('''
id: nyt-cooking-782497793
title: Frozen Strawberry Fluff
slug: frozen-strawberry-fluff
source: {name: NYT Cooking, type: website}
steps:
- {number: 2, kind: step, label: null, text: In a medium heatproof bowl}
- {number: 3, kind: step, heading: '', label: null, text: Transfer the foamy egg whites to a food processor}
- {number: 4, kind: step, heading: '', label: null, text: Serve immediately in chilled glasses or bowls.}
''').steps;
      expect([for (final s in steps) s.label], [null, null, null]);
    });
  });

  group('prep and cook minutes', () {
    // nyt/recipes/1025452-sweet-and-sour-cauliflower.yaml
    String cauliflower(String times) =>
        '''
id: nyt-cooking-1025452
title: Sweet and Sour Cauliflower
slug: sweet-and-sour-cauliflower
source: {name: NYT Cooking, type: website}
times: {$times}
''';

    test('`prepTime` and `cookTime` are the prep and cook minutes', () {
      expect(
        _decode(cauliflower('total: 30, prepTime: 10, cookTime: 20')).times,
        const RecipeTimes(prep: 10, cook: 20, total: 30),
      );
    });

    test('minutes the document has are kept', () {
      // No file writes both keys; the numbers are this recipe's own, `prep`
      // holding its cook minutes.
      expect(
        _decode(cauliflower('prep: 20, prepTime: 10, cookTime: 20')).times,
        const RecipeTimes(prep: 20, cook: 20),
      );
    });

    // nyt/recipes/1025759-microwave-bacon.yaml
    test('a 0 fills nothing', () {
      expect(
        _decode('''
id: nyt-cooking-1025759
title: Microwave Bacon
slug: microwave-bacon
source: {name: NYT Cooking, type: website}
times: {total: 5, prepTime: 0, cookTime: 5}
''').times,
        const RecipeTimes(cook: 5, total: 5),
      );
    });

    test("a document in the library's own format is untouched", () {
      final document = RecipeYamlCodec.encode(
        _decode(cauliflower('prep: 10, cook: 20, total: 30')),
      );
      expect(document, contains('times:\n  prep: 10\n  cook: 20\n  total: 30'));
      expect(RecipeYamlCodec.encode(_decode(document)), document);
    });
  });

  // dp/recipes/0278-caramelized-endive-galette.yaml
  test('an amount with `plus` is dropped, the others stay', () {
    final recipe = _decode('''
id: dessert-person-2020-0278-caramelized-endive-galette
title: Caramelized Endive Galette
slug: caramelized-endive-galette
source: {name: Dessert Person, type: epub}
ingredients:
- group: null
  items:
  - raw: 6 large Belgian endive (1 lb 13 oz / 822g)
    amounts:
    - {measure: count, quantity: '6', unit: null, approximate: false, primary: true}
    - measure: weight
      quantity: '1'
      unit: pound
      approximate: false
      primary: false
      plus:
      - {quantity: '13', unit: ounce}
    - {measure: weight, quantity: '822', unit: gram, approximate: false, primary: false}
    item: large Belgian endive
    prep: null
''');
    expect(recipe.ingredients.single.items.single.amounts, const [
      Amount(measure: Measure.count, quantity: '6', primary: true),
      Amount(measure: Measure.weight, quantity: '822', unit: 'gram'),
    ]);
  });

  // dp/recipes/0038-almond-butter-banana-bread.yaml
  test('a circled digit is cut on a line with `footnote_numbers` only', () {
    String document({required bool numbered}) => '''
id: dessert-person-2020-0038-almond-butter-banana-bread
title: Almond Butter Banana Bread
slug: almond-butter-banana-bread
source: {name: Dessert Person, type: epub}
ingredients:
- group: null
  items:
  - raw: 1⅓ cups all-purpose flour ③ (6.1 oz / 173g)
    amounts: []
    item: all-purpose flour
    prep: null
${numbered ? '    footnote_numbers:\n    - 3\n' : ''}''';
    String raw({required bool numbered}) => _decode(
      document(numbered: numbered),
    ).ingredients.single.items.single.raw;

    expect(raw(numbered: true), '1⅓ cups all-purpose flour (6.1 oz / 173g)');
    // The same line without the key, which no file has.
    expect(raw(numbered: false), '1⅓ cups all-purpose flour ③ (6.1 oz / 173g)');
  });
}
