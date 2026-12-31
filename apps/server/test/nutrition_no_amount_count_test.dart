// `no_amount_count` of the nutrition GET, on real corpus recipes computed
// over recorded FDC answers (FixtureProvider). The rule is the doc comment of
// `noAmountCountOf`; each test here holds one part of it. The three STATED
// synthesized inputs (a line's amounts cut, a line's basis changed, a line's
// text edited) are states no corpus recipe is in.
import 'dart:io';

import 'package:salt_server/src/db/salt_database.dart';
import 'package:salt_server/src/handlers/nutrition_handlers.dart';
import 'package:salt_server/src/nutrition/engine.dart';
import 'package:salt_shared/salt_shared.dart';
import 'package:test/test.dart';

import 'support/corpus.dart';
import 'support/fdc_fixtures.dart';

const _tortillaSoup = '0473-tortilla-soup.yaml';
const _paella = '0106-paella-on-the-grill.yaml';
const _potatoes = '0000-garlic-and-olive-oil-mashed-potatoes.yaml';
const _potRoast = '0083-pressure-cooker-pot-roast.yaml';
const _eggplant = '0407-eggplant-parmesan.yaml';
const _turkey =
    '0165-crisp-skin-high-roast-butterflied-turkey-with-sausage-dressing.yaml';
const _starter = '0799-sourdough-starter.yaml';
const _stuffedTurkey = '0159-julia-childs-stuffed-turkey-updated.yaml';
const _rainbowCake = '1201-rainbow-cake.yaml';
const _pastaSalad = '0061-italian-pasta-salad.yaml';

void main() {
  group('no_amount_count', skip: skipIfNoCorpus, () {
    late SaltDatabase db;
    // Tortilla Soup's two searches no fixture records, answered as no hits:
    // the crema still finds its sour cream; the epazote sprigs stay unmatched.
    final provider = FixtureProvider(
      pending: const {
        'crema mexicana or sour cream',
        'epazote or 8 to 10 sprigs cilantro 1 sprig oregano',
      },
    );

    setUp(() {
      final dir = Directory.systemTemp.createTempSync('salt-no-amount');
      addTearDown(() => dir.deleteSync(recursive: true));
      db = SaltDatabase.open('${dir.path}/salt.db');
      addTearDown(db.dispose);
      db.upsertSource(slug: 'src', name: 'ATK', type: 'book');
    });

    void store(Recipe recipe) => db.upsertRecipe(
      recipe,
      sourceSlug: 'src',
      contentHash: contentHashOf(recipe),
    );

    Future<Recipe> computed(Recipe recipe) async {
      store(recipe);
      await matchAndCompute(db, provider, recipe);
      return recipe;
    }

    Map<String, Object?> body(Recipe recipe) =>
        nutritionBody(db, recipe, forAdmin: false);

    /// The row of [recipe]'s line printed [raw]: grams and amount basis.
    (double?, String?) rowOf(Recipe recipe, String raw) {
      final row = db
          .ingredientMatchesFor(recipe.id)
          .firstWhere((row) => row.raw == raw);
      return (row.grams, row.gramSource);
    }

    /// [recipe] with its line printed [raw] changed by [edit].
    Recipe edited(
      Recipe recipe,
      String raw,
      IngredientLine Function(IngredientLine line) edit,
    ) => recipe.copyWith(
      ingredients: [
        for (final group in recipe.ingredients)
          group.copyWith(
            items: [
              for (final line in group.items)
                if (line.raw == raw) edit(line) else line,
            ],
          ),
      ],
    );

    for (final (file, count, why) in [
      (_tortillaSoup, 7, 'one salt line to taste and six foods'),
      (
        _paella,
        1,
        'the lemon wedges; its "Salt and pepper" is weighed from the steps',
      ),
      (_potatoes, 0, 'every line gives an amount, and the key is sent'),
      (_eggplant, 2, '"Table salt and ground black pepper" stands twice'),
    ]) {
      test('$file: $count — $why', () async {
        final recipe = await computed(loadCorpusRecipe(file));
        expect(body(recipe), containsPair('no_amount_count', count));
      });
    }

    // Four rule rows other than the one `noAmountCountOf` names, each on a real
    // line without an amount: the count is that of the recipe's other lines.
    for (final (file, count, raw, note) in [
      (_starter, 0, 'Water, room temperature', 'Water/ice — counts as zero'),
      (
        _stuffedTurkey,
        1,
        'Wooden skewers',
        'Equipment — not food, counts as zero',
      ),
      (
        _rainbowCake,
        0,
        'Gel food dye (red, orange, yellow, green, blue, and purple)',
        'Flavouring — no nutrients, counts as zero',
      ),
      (
        _pastaSalad,
        1,
        '⅜-inch dice and patted dry with paper towels',
        'Continues the line above — counted with it',
      ),
    ]) {
      test('$file: $count — "$raw" is out ("$note")', () async {
        final recipe = await computed(loadCorpusRecipe(file));
        final row = db
            .ingredientMatchesFor(recipe.id)
            .singleWhere((row) => row.raw == raw);
        expect(row.description, note);
        expect(nutritionLines(recipe)[row.position].amounts, isEmpty);
        expect(body(recipe)['no_amount_count'], count);
      });
    }

    test('$_potRoast: 1, the salt and pepper — "1 sprig fresh thyme" has the '
        'same amount basis and prints an amount', () async {
      const sprig = '1 sprig fresh thyme';
      final recipe = await computed(loadCorpusRecipe(_potRoast));
      expect(rowOf(recipe, sprig), (0.0, 'unmeasured'));
      expect(body(recipe)['no_amount_count'], 1);

      // Synthesized: the sprig line stored with no amounts, its text still
      // printing one, as an import that could not read it leaves a line. The
      // engine reads the amount off the text, so the count does too.
      final unread = edited(
        recipe,
        sprig,
        (line) => IngredientLine(raw: line.raw, item: line.item),
      );
      await computed(unread);
      expect(rowOf(unread, sprig), (0.0, 'unmeasured'));
      expect(body(unread)['no_amount_count'], 1);
    });

    test('$_turkey: 0 — the salt and pepper of its Turkey Gravy is that '
        "section's own", () async {
      final recipe = loadCorpusRecipe(_turkey);
      store(recipe);
      final gravy = routeRecipeOf(db, recipe, 'Turkey Gravy');
      await matchAndCompute(db, provider, gravy);
      await matchAndCompute(db, provider, recipe);
      expect(body(gravy)['no_amount_count'], 1);
      expect(body(recipe)['no_amount_count'], 0);
    });

    test('a line a person skipped is out: $_paella without its lemon '
        'wedges', () async {
      final recipe = await computed(loadCorpusRecipe(_paella));
      final lines = nutritionLines(recipe);
      await applyMatchOverride(
        db,
        provider,
        recipe,
        lines.indexWhere((line) => line.raw == 'Lemon wedges'),
        {'skipped': true},
      );
      expect(rowOf(recipe, 'Lemon wedges'), (0.0, 'unmeasured'));
      expect(body(recipe)['no_amount_count'], 0);
    });

    test('a line at 0 g for another reason is out: $_paella with its lemon '
        'wedges poured away (synthesized: no library line without an amount '
        'is thrown away whole)', () async {
      final recipe = await computed(loadCorpusRecipe(_paella));
      final rows = db.ingredientMatchesFor(recipe.id);
      expect(noAmountCountOf(recipe, rows), 1);
      expect(
        noAmountCountOf(recipe, [
          for (final row in rows)
            if (row.raw == 'Lemon wedges')
              row.copyWith(gramSource: 'discarded')
            else
              row,
        ]),
        0,
      );
    });

    test("a stored row whose text is no longer the line's is out until the "
        'next compute: $_paella, its lemon wedges edited (synthesized) to '
        'lime wedges', () async {
      final recipe = await computed(loadCorpusRecipe(_paella));
      final lime = edited(
        recipe,
        'Lemon wedges',
        (_) => const IngredientLine(raw: 'Lime wedges', item: 'lime wedges'),
      );
      store(lime);
      expect(body(lime)['status'], 'stale');
      expect(body(lime)['no_amount_count'], 0);
      await matchAndCompute(db, provider, lime);
      expect(body(lime)['no_amount_count'], 1);
    });
  });
}
