// Matcher v153, lane links: lines that call for another recipe, and
// yields printed with no MAKES.
//   L1 the marks: a bare "(this page)" anywhere in the first alternative,
//      and "recipe below" as "recipe follows" ([isSubRecipeReference]).
//   L2 the name stops at the first " or " ([referenceItemOf]).
//   L3 a line naming one of the recipe's own ingredient groups is the 0 g
//      rule row `own_group`, ACCOUNTED: no label line, never partial.
//   L4 a marked name no title equals reads the longest library title of 2+
//      words that opens it — never over another recipe's section of exactly
//      that name — and the host's own source first.
//   L5 a counted line over a whole-count yield reads its share.
//   L6 a yield with no MAKES: the detail page (no serves), the basis and
//      the label header agree with the MAKES clause.
// And the titles a prep note names ([noteNamedTitles]; reader step 2, rule N),
// on documents of the extraction's final format cut down, their files named.
// Valid inputs are real: ATK corpus recipes, and single lines or servings
// strings of the 2026-12-17 test recipes quoted as lines (Saffitz,
// Lagerstrom, ChefSteps). "3 dozen cookies" is the brief's own string. STATED
// SYNTHESIZED: L3's recipe holds the quoted reference line and one quoted
// line of its "Italian Dressing" group; L4 stores a copy of 0329 under a
// second source (the ATK corpus holds no title in two sources).
// Corpus-backed: the corpus is read inside test bodies only (skipIfNoCorpus).
// ignore_for_file: lines_longer_than_80_chars
import 'package:salt_server/src/db/salt_database.dart';
import 'package:salt_server/src/nutrition/engine.dart';
import 'package:salt_server/src/services/nutrition_composite.dart';
import 'package:salt_shared/salt_shared.dart';
import 'package:test/test.dart';

import 'nutrition_writepath_test.dart' as wp;
import 'support/corpus.dart';
import 'support/fdc_fixtures.dart';

// dessert-person-2020-0097-apple-and-concord-grape-crumble-pie|10.
const _crumble = 'All-Purpose Crumble Topping, Buckwheat Variation (this page)';
// lagerstrom-italian-deli-pasta-salad|9 and |14 (its "Italian Dressing").
const _dressing =
    '150 g Italian dressing, plus additional as needed, recipe below';
const _garlic = '5 g garlic';
// dessert-person-2020-0091-apple-tart|6.
const _roughPuff =
    '½ recipe Rough Puff Pastry (this page) or 1 sheet thawed frozen store-bought puff pastry';
// dessert-person-2020-0299-…-flatbread…|9 and its child's yield.
const _pieces =
    '8 pieces Soft and Pillowy Flatbread dough (this page), prepared through the second rise';
const _eight = 'Makes eight 7- to 8-inch flatbreads ①';
// 0394-pepperoni-pan-pizza, a real line; 0383 has a section of its name.
const _sauce = '1½ cups Quick Tomato Sauce for Pizza (this page)';
const _pepperoni = '0394-pepperoni-pan-pizza.yaml';
const _quick = '0329-quick-tomato-sauce.yaml';
const _thin = '0383-crisp-thin-crust-pizza.yaml';

Recipe _recipe(List<IngredientGroup> groups, {String? servings}) => Recipe(
  id: 'r',
  title: 'r',
  slug: 'r',
  source: const RecipeSource(name: 'Test', type: 'book'),
  servings: servings,
  ingredients: groups,
);

Recipe _final(String yaml) => RecipeYamlCodec.decode(yaml).recipe;

// atk/recipes/0977-classic-apple-pie.yaml
const _pie = '''
id: atk-tv-2023-0977-classic-apple-pie
kind: recipe
title: Classic Apple Pie
slug: classic-apple-pie
source: {name: The Complete America's Test Kitchen TV Show Cookbook 2001–2023, type: epub}
servings: SERVES 8
callouts:
- label: null
  role: prep_note
  text: You can use All-Butter Double-Crust Pie Dough[@1], Basic Double-Crust Pie Dough[@2], or Foolproof Double-Crust Pie Dough[@3] for this pie. The pie is best eaten when cooled to room temperature, or even the next day. Serve with vanilla ice cream or lightly sweetened whipped cream.
ingredients:
- group: null
  items:
  - raw: 1 recipe double-crust pie dough
    amounts:
    - {measure: count, quantity: '1', unit: recipe, approximate: false, primary: true}
    item: double-crust pie dough
    prep: null
''';
// atk/recipes/0973-all-butter-double-crust-pie-dough.yaml
const _dough = '''
id: atk-tv-2023-0973-all-butter-double-crust-pie-dough
kind: recipe
title: All-Butter Double-Crust Pie Dough
slug: all-butter-double-crust-pie-dough
source: {name: The Complete America's Test Kitchen TV Show Cookbook 2001–2023, type: epub}
servings: MAKES ENOUGH FOR ONE 9-INCH PIE
ingredients:
- group: null
  items:
  - raw: 3 tablespoons sour cream
    amounts:
    - {measure: volume, quantity: '3', unit: tablespoon, approximate: false, primary: true}
    item: sour cream
    prep: null
''';
// chefsteps/recipes/eclairs.yaml
const _eclairs = '''
id: chefsteps-eclairs
kind: recipe
title: Perfect Éclairs
slug: eclairs
source: {name: ChefSteps, type: website}
servings: 12 éclairs
callouts:
- label: Before we begin
  role: prep_note
  text: 'Pâte à choux and pastry cream: This recipe requires one full batch of our pâte à choux recipe[@1], prepared through Step 5, and one full batch of pastry cream[@2].'
ingredients:
- group: null
  items:
  - raw: 1 recipe Pastry Cream (see “Before we begin” note)
    amounts:
    - {measure: count, quantity: '1', unit: recipe, approximate: false, primary: true}
    item: Pastry Cream
    prep: (see “Before we begin” note)
''';
// chefsteps/recipes/pastry-cream.yaml
const _cream = '''
id: chefsteps-pastry-cream
kind: recipe
title: Pastry Cream
slug: pastry-cream
source: {name: ChefSteps, type: website}
servings: 2 1/2 cups (around 685 g)
ingredients:
- group: null
  items:
  - raw: 380 gram Whole milk
    amounts:
    - {measure: weight, quantity: '380', unit: gram, approximate: false, primary: true}
    item: Whole milk
    prep: null
''';
// dp/recipes/0321-pastry-cream.yaml
const _dpCream = '''
id: dessert-person-2020-0321-pastry-cream
kind: recipe
title: Pastry Cream
slug: pastry-cream
source: {name: Dessert Person, type: epub}
servings: Makes about 2½ cups
ingredients:
- group: null
  items:
  - raw: ½ teaspoon Diamond Crystal kosher salt
    amounts:
    - {measure: volume, quantity: 1/2, unit: teaspoon, approximate: false, primary: true}
    item: Diamond Crystal kosher salt
    prep: null
''';
// chefsteps/recipes/clam-chowder-au-craquelin.yaml
const _chowder = '''
id: chefsteps-clam-chowder-au-craquelin
kind: recipe
title: Clam Chowder au Craquelin
slug: clam-chowder-au-craquelin
source: {name: ChefSteps, type: website}
callouts:
- label: Before we begin
  role: prep_note
  text: 'Choux au craquelin: For the chowder “bread bowls” we used a savory, onion-y riff on choux au craquelin. See the step below for instructions for making a sweet onion choux dough.'
ingredients:
- group: null
  items:
  - raw: 12 each Choux au Craquelin (see “Before we begin” note)
    amounts:
    - {measure: count, quantity: '12', unit: null, approximate: false, primary: true}
    item: Choux au Craquelin
    prep: (see “Before we begin” note)
''';
// chefsteps/recipes/choux-au-craquelin.yaml
const _choux = '''
id: chefsteps-choux-au-craquelin
kind: recipe
title: Choux au Craquelin
slug: choux-au-craquelin
source: {name: ChefSteps, type: website}
servings: 12 choux au craquelin; 12 servings
ingredients:
- group: null
  items:
  - raw: 100 gram Light brown sugar
    amounts:
    - {measure: weight, quantity: '100', unit: gram, approximate: false, primary: true}
    item: Light brown sugar
    prep: null
''';
// atk/recipes/1158-choux-au-craquelin.yaml
const _atkChoux = '''
id: atk-tv-2023-1158-choux-au-craquelin
kind: recipe
title: Choux au Craquelin
slug: choux-au-craquelin
source: {name: The Complete America's Test Kitchen TV Show Cookbook 2001–2023, type: epub}
servings: MAKES 24 CHOUX
ingredients:
- group: PASTRY CREAM
  items:
  - raw: 2½ cups whole milk, divided
    amounts:
    - {measure: volume, quantity: 2 1/2, unit: cup, approximate: false, primary: true}
    item: whole milk
    prep: divided
''';

void main() {
  test('L1: a bare "(this page)" after a comma and "recipe below" mark a '
      'reference; a technique’s "(see this page)" after a comma does not', () {
    expect(isSubRecipeReference(_crumble), isTrue);
    expect(isSubRecipeReference(_dressing), isTrue);
    // 0042-almond-crusted-chicken-with-wilted-spinach-salad (the neighbour).
    expect(
      isSubRecipeReference(
        '2 medium oranges, peel and pith removed (see this page), quartered and sliced ¼ inch thick',
      ),
      isFalse,
    );
  });

  test('L2: the name is the first alternative, before its comma', () {
    expect(referenceItemOf(wp.lineOf(_roughPuff)), 'rough puff pastry');
    expect(referenceItemOf(wp.lineOf(_crumble)), 'all purpose crumble topping');
    expect(referenceItemOf(wp.lineOf(_sauce)), 'quick tomato sauce for pizza');
  });

  test('L3: "… Italian dressing … recipe below" over the card\'s own '
      '"Italian Dressing" group is the 0 g rule row own_group, accounted: the '
      'label complete, no partial and no served-with line; without the group '
      'it is no own_group', () async {
    final db = wp.tempDb();
    final recipe = _recipe([
      IngredientGroup(group: 'Pasta Salad', items: [wp.lineOf(_dressing)]),
      IngredientGroup(group: 'Italian Dressing', items: [wp.lineOf(_garlic)]),
    ]);
    wp.saveRecipe(db, recipe);
    expect(
      resolveReference(db, recipe, wp.lineOf(_dressing), ResolverMemo(db)).kind,
      ReferenceKind.ownGroup,
    );
    await matchAndCompute(
      db,
      FixtureProvider(pending: pendingSearches),
      recipe,
    );
    final rows = db.ingredientMatchesFor('r');
    final row = rows.singleWhere((r) => r.position == 0);
    expect(
      (row.status, row.fdcId, row.grams, row.description),
      ('confirmed', null, 0.0, subRecipeNote),
    );
    final n = db.nutritionFor('r')!;
    expect((n.status, n.matchedCount, n.totalCount), ('complete', 2, 2));
    final summary = referenceSummary(db, recipe, rows, ResolverMemo(db));
    expect([...summary.partial, ...summary.servedWith], isEmpty);
    expect(
      referenceChildJson(
        db,
        recipe,
        0,
        wp.lineOf(_dressing),
        row,
        ResolverMemo(db),
        slim: true,
      ),
      allOf(
        containsPair('state', 'not_routed'),
        containsPair('reason', 'own_group'),
      ),
    );
    final alone = _recipe([
      IngredientGroup(group: 'Pasta Salad', items: [wp.lineOf(_dressing)]),
    ]);
    expect(
      resolveReference(db, alone, wp.lineOf(_dressing), ResolverMemo(db)).kind,
      isNot(ReferenceKind.ownGroup),
    );
  });

  test('L5: "8 pieces … Flatbread dough" of "Makes eight … flatbreads" is the '
      'whole batch (8 ÷ 8); of a measured yield ("MAKES ABOUT 3 CUPS", 0329) '
      'no share reads', () {
    final line = wp.lineOf(_pieces);
    Recipe child(String servings) => Recipe(
      id: 'c',
      title: 'Soft and Pillowy Flatbread',
      slug: 'c',
      source: const RecipeSource(name: 'Test', type: 'book'),
      servings: servings,
    );
    final host = _recipe([
      IngredientGroup(items: [line]),
    ]);
    expect(routeShareOf(host, line, child(_eight)), 1.0);
    expect(routeShareOf(host, line, child('MAKES ABOUT 3 CUPS')), isNull);
    // 0478|15 prints no unit: eight taco shells are a count of food.
    expect(
      routeShareOf(
        host,
        wp.lineOf('8 Home-Fried Taco Shells (recipe follows)'),
        child(_eight),
      ),
      isNull,
    );
  });

  test('L6: a yield with no MAKES — no serves (the detail page prints it '
      'verbatim as the Yield), the basis and the label header as the MAKES '
      'clause; a measure ("2.5 L") is one batch', () {
    (Serves?, int, String, String?) read(String servings) {
      final basis = defaultServingBasisOf(
        _recipe(const [], servings: servings),
      );
      return (
        parseServings(servings),
        basis,
        basisKindOf(basis, servings: servings),
        basisUnitOf(basis, servings: servings),
      );
    }

    // chefsteps-chocolate-chip-cookies, lagerstrom-easiest-cinnamon-rolls,
    // the brief's "3 dozen cookies", chefsteps-cherry-cola.
    expect(read('About 20 cookies'), (null, 20, 'per_serving', null));
    expect(read('About 20 cookies'), read('MAKES ABOUT 20 COOKIES'));
    expect(read('6 rolls'), (null, 6, 'per_serving', null));
    expect(read('3 dozen cookies'), (null, 36, 'per_serving', null));
    expect(read('2.5 L'), (null, 1, 'per_batch', 'batch'));
  });

  group('N: the recipe a prep note names', () {
    void store(SaltDatabase db, Recipe r, String source) {
      db
        ..upsertSource(slug: source, name: source, type: 'book')
        ..upsertRecipe(r, sourceSlug: source, contentHash: contentHashOf(r));
    }

    ReferenceResolution first(SaltDatabase db, Recipe host) => resolveReference(
      db,
      host,
      nutritionLines(host).first,
      ResolverMemo(db),
    );

    test('0977 Classic Apple Pie’s "1 recipe double-crust pie dough" routes '
        'to 0973, which its note names with no "this page"; the hash moves '
        'when 0973 comes into the library', () {
      final db = wp.tempDb();
      final pie = _final(_pie);
      expect(pie.prepNotes, isNot(contains('this page')));
      store(db, pie, 'atk');
      final without = ingredientsHashOf(pie, ResolverMemo(db));
      store(db, _final(_dough), 'atk');
      final found = first(db, pie);
      expect(
        (found.kind, found.childId, found.share),
        (
          ReferenceKind.routed,
          'atk-tv-2023-0973-all-butter-double-crust-pie-dough',
          1.0,
        ),
      );
      expect(ingredientsHashOf(pie, ResolverMemo(db)), isNot(without));
    });

    test('of two sources’ recipes of the title, the host’s own: ChefSteps’ '
        'éclairs on its Pastry Cream, not Dessert Person’s', () {
      // The library lists titles by recipe id, where ChefSteps' stands first
      // as well: the next test is the one the source alone decides.
      final db = wp.tempDb();
      final eclairs = _final(_eclairs);
      store(db, _final(_dpCream), 'dp');
      store(db, _final(_cream), 'chefsteps');
      store(db, eclairs, 'chefsteps');
      final found = first(db, eclairs);
      expect(
        (found.kind, found.childId, found.named),
        (ReferenceKind.routed, 'chefsteps-pastry-cream', 1),
      );
    });

    test('… and ChefSteps’ clam chowder on its Choux au Craquelin, not '
        'ATK’s, whose id sorts first', () {
      // The resolver asked directly: the line has no mark of a recipe, so a
      // compute does not ask it ([isReferenceIn] is false).
      final db = wp.tempDb();
      final chowder = _final(_chowder);
      store(db, _final(_atkChoux), 'atk');
      store(db, _final(_choux), 'chefsteps');
      store(db, chowder, 'chefsteps');
      final found = first(db, chowder);
      expect((found.childId, found.named), ('chefsteps-choux-au-craquelin', 1));
    });
  });

  group(
    'L4: the title that opens the name, the host’s source first',
    skip: skipIfNoCorpus,
    () {
      test('0394|"Quick Tomato Sauce for Pizza (this page)" routes to Quick '
          'Tomato Sauce (0329) alone; to 0383’s section of exactly its name '
          'when 0383 is there; to the copy of its own source over another '
          'source’s', () {
        final db = wp.tempDb()
          ..upsertSource(slug: 'atk', name: 'ATK', type: 'epub');
        void store(Recipe r, String source) => db.upsertRecipe(
          r,
          sourceSlug: source,
          contentHash: contentHashOf(r),
        );
        final host = loadCorpusRecipe(_pepperoni);
        final quick = loadCorpusRecipe(_quick);
        store(host, 'src');
        store(quick, 'atk');
        final line = nutritionLines(host).singleWhere((l) => l.raw == _sauce);
        ReferenceResolution resolve() =>
            resolveReference(db, host, line, ResolverMemo(db));
        expect(
          (resolve().kind, resolve().childId),
          (ReferenceKind.routed, quick.id),
        );
        // The host's own source first: a copy of 0329 in the host's source
        // (its id sorts after 0329's).
        final copy = quick.copyWith(id: 'zz-quick', slug: 'zz-quick');
        store(copy, 'src');
        expect(resolve().childId, 'zz-quick');
        // 0383's section "Quick Tomato Sauce for Pizza" is the name exactly.
        store(loadCorpusRecipe(_thin), 'atk');
        expect(resolve().section?.title, 'Quick Tomato Sauce for Pizza');
      });

      test('a prep note’s titles too: 0977 Classic Apple Pie’s note names '
          'All-Butter Double-Crust Pie Dough (0973) for "1 recipe '
          'double-crust pie dough" — the copy of the host’s own source first '
          '(STATED SYNTHESIZED: a copy of 0973 under the host’s source; v153 '
          'gate, mut_engine)', () {
        final db = wp.tempDb()
          ..upsertSource(slug: 'atk', name: 'ATK', type: 'epub');
        void store(Recipe r, String source) => db.upsertRecipe(
          r,
          sourceSlug: source,
          contentHash: contentHashOf(r),
        );
        final host = loadCorpusRecipe('0977-classic-apple-pie.yaml');
        final dough = loadCorpusRecipe(
          '0973-all-butter-double-crust-pie-dough.yaml',
        );
        store(host, 'src');
        store(dough, 'atk');
        final line = nutritionLines(host).first;
        expect(line.raw, '1 recipe double-crust pie dough');
        String first() => noteNamedTitles(
          host,
          referenceItemOf(line),
          ResolverMemo(db),
        ).first.id;
        expect(first(), dough.id);
        store(dough.copyWith(id: 'zz-dough', slug: 'zz-dough'), 'src');
        expect(first(), 'zz-dough');
      });
    },
  );

  group(
    'L3b: a line in its OWN group of its name (v153 gate, mut_engine)',
    skip: skipIfNoCorpus,
    () {
      test('0249 Roast Fresh Ham|"1 recipe glaze (recipes follow)" stands in '
          'its GLAZE group: it is no own_group line', () {
        final db = wp.tempDb();
        final host = loadCorpusRecipe('0249-roast-fresh-ham.yaml');
        db.upsertRecipe(
          host,
          sourceSlug: 'src',
          contentHash: contentHashOf(host),
        );
        final line = nutritionLines(
          host,
        ).singleWhere((l) => l.raw == '1 recipe glaze (recipes follow)');
        expect(
          resolveReference(db, host, line, ResolverMemo(db)).kind,
          isNot(ReferenceKind.ownGroup),
        );
      });
    },
  );
}
